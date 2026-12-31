import AppKit
import XCTest
@testable import Sightline

/// What the diff pane shows must match what git reports: no hidden changes, and overview marks that line up.
final class DiffDisplayTests: XCTestCase {
    // MARK: Overview / geometry

    /// `count` context lines with ten lines added after line 266, like a real settings file.
    private func document(count: Int, text: (Int) -> String) -> DiffDocument {
        var raw = "@@ -1,\(count) +1,\(count + 10) @@\n"
        for i in 0..<count {
            if i == 266 { for j in 0..<10 { raw += "+  added \(j)\n" } }
            raw += " " + text(i) + "\n"
        }
        return DiffDocument.build(from: raw, path: "a.ts", rowLimit: nil)
    }

    @MainActor
    func testDocumentHeightIsExactBeforeLayout() throws {
        // Mixed scripts pull in fallback fonts with taller lines; rows must stay in step anyway.
        let doc = document(count: 1_369) { String(repeating: "word ", count: $0 % 40) + ($0 % 3 == 0 ? " 日本 🎮 ภาษาไทย ཨོཾ" : "") }
        let column = DiffColumn()
        column.scrollView.frame = NSRect(x: 0, y: 0, width: 400, height: 1100)
        column.show(doc.right)
        column.scrollView.layoutSubtreeIfNeeded()
        let height = column.textView.frame.height
        XCTAssertEqual(height, column.contentHeight)

        let layoutManager = try XCTUnwrap(column.textView.layoutManager)
        layoutManager.ensureLayout(for: try XCTUnwrap(column.textView.textContainer))
        XCTAssertEqual(column.textView.frame.height, height, "laying out the rest must not move anything")
        for row in [0, 266, 1_000, 1_378] {
            let glyph = layoutManager.glyphIndexForCharacter(at: doc.right.rowStarts[row])
            let y = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + DiffColumn.inset
            XCTAssertEqual(y, DiffColumn.y(ofRow: row), accuracy: 0.5, "row \(row)")
        }
    }

    /// The reported bug: a change on screen must have its mark inside the overview's visible box.
    @MainActor
    func testMarkIsInsideVisibleBoxAtTheSameRelativePosition() {
        let doc = document(count: 960) { "line \($0)" }
        let column = DiffColumn()
        column.scrollView.frame = NSRect(x: 0, y: 0, width: 400, height: 1100)
        column.show(doc.right)
        column.scroll(toY: DiffColumn.y(ofRow: 234))
        let geometry = column.overviewGeometry
        let mark = DiffOverviewRuler.runs(doc.right.kinds, kind: .added, color: .green, lane: 2)[0]
        let box = geometry.visibleBox(rulerHeight: 1100)
        let span = geometry.span(of: mark, rulerHeight: 1100)
        XCTAssertGreaterThanOrEqual(span.y, box.y)
        XCTAssertLessThanOrEqual(span.y + span.height, box.y + box.height)
        let onScreen = (DiffColumn.y(ofRow: 266) - geometry.visibleY) / geometry.visibleHeight
        XCTAssertEqual((span.y - box.y) / box.height, onScreen, accuracy: 0.01)
    }

    @MainActor
    func testShortFileMarksSitBesideTheirLines() {
        let geometry = DiffOverviewRuler.Geometry(contentHeight: 308, visibleY: 0, visibleHeight: 1100)
        let span = geometry.span(of: .init(start: 10, end: 12, color: .green, lane: 0), rulerHeight: 1100)
        XCTAssertEqual(span.y, DiffColumn.y(ofRow: 10), accuracy: 0.01)
        XCTAssertEqual(span.height, 2 * DiffStyle.rowHeight, accuracy: 0.01)
        XCTAssertFalse(geometry.showsVisibleBox)
    }

    @MainActor
    func testNewFileResetsHorizontalScroll() throws {
        let view = SplitDiffView(frame: NSRect(x: 0, y: 0, width: 800, height: 400))
        view.layoutSubtreeIfNeeded()
        let wide = document(count: 300) { _ in String(repeating: "x", count: 500) }
        view.show(wide, resetScroll: true)
        let scrollViews = view.subviews.compactMap { $0 as? NSScrollView }
        XCTAssertEqual(scrollViews.count, 2)
        scrollViews.forEach { $0.contentView.scroll(to: NSPoint(x: 1_000, y: 0)) }
        view.show(document(count: 300) { "l\($0)" }, resetScroll: true)
        view.layoutSubtreeIfNeeded()
        for scrollView in scrollViews {
            // The text starts right where the gutter ends: not scrolled away, not hidden under it.
            let textStart = scrollView.convert(NSPoint.zero, from: scrollView.documentView).x
            XCTAssertEqual(textStart, try XCTUnwrap(scrollView.verticalRulerView).frame.maxX, accuracy: 1)
        }
        // Short lines: backgrounds still reach the pane's edge, also after it gets wider.
        for width in [800.0, 1_200.0] {
            view.setFrameSize(NSSize(width: width, height: 400))
            view.layoutSubtreeIfNeeded()
            for scrollView in scrollViews {
                let text = try XCTUnwrap(scrollView.documentView)
                XCTAssertGreaterThanOrEqual(scrollView.convert(text.bounds, from: text).maxX, scrollView.bounds.maxX - 1)
            }
        }
    }

    // MARK: Selection

    @MainActor
    func testDiffFollowsRepoSwitchAndStaging() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sightline-sel-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: root) }
        for name in ["alpha", "beta"] {
            try FileManager.default.createDirectory(atPath: "\(root)/\(name)", withIntermediateDirectories: true)
            _ = try await Git.run(["init", "-q"], in: "\(root)/\(name)")
            try "\(name)\n".write(toFile: "\(root)/\(name)/file.txt", atomically: true, encoding: .utf8)
        }
        func waitFor(_ condition: () -> Bool) async {
            for _ in 0..<150 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
        }
        let store = AppStore.shared
        await store.open(root: root)
        let alpha = try XCTUnwrap(store.repos.first { $0.name == "alpha" })
        let beta = try XCTUnwrap(store.repos.first { $0.name == "beta" })
        store.selectRepo(alpha.id)
        await store.refresh(alpha.id)
        await store.refresh(beta.id)
        store.selectedFileID = "untracked:file.txt"
        await waitFor { store.diff != nil }
        XCTAssertEqual(store.diff?.right.text.string, "alpha\n")

        // Same file id in the other repo, within one view update.
        store.selectRepo(beta.id)
        store.selectedFileID = "untracked:file.txt"
        await waitFor { store.diff != nil }
        XCTAssertEqual(store.diff?.right.text.string, "beta\n")

        // A refresh without changes keeps the document (and with it the scroll position and selection).
        let shown = store.diff?.id
        await store.refresh(beta.id)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(store.diff?.id, shown)

        // Staging moves the entry to another section; the diff stays on the file.
        try await GitCommands.stage(beta.path, paths: ["file.txt"])
        await store.refresh(beta.id)
        await waitFor { store.diffFileID == "staged:file.txt" }
        XCTAssertEqual(store.selectedFileID, "staged:file.txt")
        XCTAssertEqual(store.diff?.right.text.string, "beta\n")
        store.selectedFileID = nil
        XCTAssertNil(store.diff)
    }

    // MARK: Parsing

    func testCRLFFileShowsItsChanges() {
        let doc = DiffDocument.build(from: "@@ -1,3 +1,3 @@\n a\r\n-b\r\n+c\r\n d\r\n", path: "a.ts", rowLimit: nil)
        XCTAssertEqual(doc.left.kinds, [.context, .removed, .context])
        XCTAssertEqual(doc.right.text.string, "a\nc\nd\n")
        XCTAssertEqual([doc.additions, doc.deletions], [1, 1])
    }

    func testLineEndingOnlyChangesAreVisible() {
        let crlf = DiffDocument.build(from: "@@ -1 +1 @@\n-a\r\n+a\n", path: "a.ts", rowLimit: nil)
        XCTAssertEqual(crlf.left.text.string, "a␍\n")
        XCTAssertEqual(crlf.right.text.string, "a\n")
        let eof = DiffDocument.build(from: "@@ -1 +1 @@\n-a\n\\ No newline at end of file\n+a\n", path: "a.ts", rowLimit: nil)
        XCTAssertEqual(eof.left.text.string, "a  ⊘ No newline at end of file\n")
        XCTAssertEqual(eof.right.text.string, "a\n")
    }

    /// Characters TextKit breaks lines at must not add rows, and a combining mark must not hide the "+".
    @MainActor
    func testOneGitLineIsOneRow() throws {
        let raw = "@@ -1,2 +1,4 @@\n a\u{2028}b\u{0C}c\rd\u{85}e\n+\u{301}x\n+“quoted” é\n z\n"
        let doc = DiffDocument.build(from: raw, path: "a.txt", rowLimit: nil)
        XCTAssertEqual(doc.right.kinds, [.context, .added, .added, .context])
        XCTAssertTrue(doc.right.text.string.contains("“quoted” é"))
        let column = DiffColumn()
        column.show(doc.right)
        let layoutManager = try XCTUnwrap(column.textView.layoutManager)
        var fragments = 0
        layoutManager.enumerateLineFragments(forGlyphRange: layoutManager.glyphRange(for: column.textView.textContainer!)) { _, _, _, _, _ in fragments += 1 }
        XCTAssertEqual(fragments, 4)
    }

    /// Lock files: a change past the row limit used to be cut off, leaving a diff without changes.
    func testChangesPastTheRowLimitAreShown() {
        var raw = "@@ -1,3000 +1,3001 @@\n"
        for i in 1...3_000 {
            raw += " l\(i)\n"
            if i == 2_900 { raw += "+late\n" }
        }
        let doc = DiffDocument.build(from: raw, path: "a.lock", rowLimit: 1_000)
        XCTAssertTrue(doc.isTruncated)
        XCTAssertEqual(doc.additions, 1)
        XCTAssertEqual(doc.changeRows.count, 1)
        XCTAssertEqual(doc.right.kinds[doc.changeRows[0]], .added)
        XCTAssertEqual(doc.right.numbers[doc.changeRows[0]], 2_901)
        XCTAssertTrue(doc.right.text.string.contains("⋯ 2500 unchanged lines"))
        XCTAssertEqual(doc.left.kinds.count, doc.right.kinds.count)

        // Still too long after folding: rows are cut, totals aren't.
        let added = "@@ -0,0 +1,5000 @@\n" + (1...5_000).map { "+l\($0)\n" }.joined()
        let cut = DiffDocument.build(from: added, path: "a.txt", rowLimit: 1_000)
        XCTAssertEqual(cut.additions, 5_000)
        XCTAssertEqual(cut.right.kinds.count, 1_001)
        XCTAssertEqual(cut.right.kinds.last, .separator)
    }

    func testDiffsWithoutLinesExplainThemselves() {
        func message(_ raw: String) -> String? { DiffDocument.build(from: raw, path: "x", rowLimit: nil).message }
        XCTAssertEqual(message("diff --git a/x b/x\nold mode 100644\nnew mode 100755\n"), "File mode changed from 100644 to 100755")
        XCTAssertEqual(message("diff --git a/o b/x\nsimilarity index 100%\nrename from o\nrename to x\n"), "Renamed from o, no content changes")
        XCTAssertEqual(message("diff --git a/x b/x\nnew file mode 100644\nindex 0000000..e69de29\n"), "New empty file")
    }

    // MARK: Real git

    func testGitCasesThatShowedNothing() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("sightline-diff-\(UUID().uuidString)")
        try fm.createDirectory(at: dir.appendingPathComponent("nested"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let repo = dir.path
        func write(_ text: String, _ name: String) throws {
            try text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        func document(_ path: String, _ area: ChangeArea = .unstaged) async throws -> DiffDocument {
            let raw = try await GitCommands.diff(repo, file: FileChange(path: path, originalPath: nil, area: area, code: "M"))
            return DiffDocument.build(from: raw, path: path, rowLimit: nil)
        }
        for args in [["init", "-q"], ["config", "user.email", "t@example.com"], ["config", "user.name", "T"],
                     ["config", "core.autocrlf", "false"], ["config", "diff.suppressBlankEmpty", "true"]] {
            _ = try await Git.run(args, in: repo)
        }
        try write("*.lock -diff\n", ".gitattributes")
        try write("a\r\n\r\nb\r\n", "crlf.txt")
        try write("1\n", "[id].tsx")
        try write("1\n", "i.tsx")
        try write("1\n", "x.lock")
        _ = try await Git.run(["add", "."], in: repo)
        _ = try await Git.run(["commit", "-q", "-m", "init"], in: repo)

        try write("a\r\n\r\nc\r\n", "crlf.txt")
        let crlf = try await document("crlf.txt")
        XCTAssertEqual(crlf.right.kinds, [.context, .context, .added])

        // Bracketed route names are literal, not globs that pull in another file's changes.
        try write("2\n", "[id].tsx")
        try write("2\n", "i.tsx")
        let route = try await document("[id].tsx")
        XCTAssertEqual([route.additions, route.deletions], [1, 1])

        // `-diff` lock files are still text.
        try write("2\n", "x.lock")
        let lock = try await document("x.lock")
        XCTAssertNil(lock.message)
        XCTAssertEqual(lock.additions, 1)

        // Untracked nested repo: an explanation, not "no changes".
        _ = try await Git.run(["init", "-q"], in: repo + "/nested")
        try write("x\n", "nested/x.txt")
        let status = try await GitCommands.status(repo)
        let nested = try XCTUnwrap(status.files.first { $0.path == "nested/" })
        do {
            _ = try await GitCommands.diff(repo, file: nested)
            XCTFail("expected an explanation")
        } catch {
            XCTAssertTrue(error.localizedDescription.hasPrefix("Nested Git repository"))
        }

        // Untracked symlink to a folder shows its target, as git would store it.
        try fm.createSymbolicLink(atPath: repo + "/link", withDestinationPath: "nested")
        let link = try await document("link", .untracked)
        XCTAssertEqual(link.right.text.string, "nested\n")
        do {
            _ = try await document("missing.txt", .untracked)
            XCTFail("git's error must surface")
        } catch {}
    }
}
