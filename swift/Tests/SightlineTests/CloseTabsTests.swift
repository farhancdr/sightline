import AppKit
import SwiftUI
import XCTest
@testable import Sightline

/// ⌘W pressed repeatedly must empty the tab bar, whichever repos the tabs belong to.
@MainActor
final class CloseTabsTests: XCTestCase {
    func testRepeatedCloseEmptiesTheBarAndKeepsEditorFocus() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sightline-close-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: root) }
        for name in ["alpha", "beta"] {
            try FileManager.default.createDirectory(atPath: "\(root)/\(name)", withIntermediateDirectories: true)
            _ = try await Git.run(["init", "-q"], in: "\(root)/\(name)")
            for file in ["one.txt", "two.txt"] {
                try "\(name)\n".write(toFile: "\(root)/\(name)/\(file)", atomically: true, encoding: .utf8)
            }
        }
        func waitFor(_ condition: () -> Bool) async {
            for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
        }
        let store = AppStore.shared
        await store.open(root: root)
        store.closeAllTabs()
        let alpha = try XCTUnwrap(store.repos.first { $0.name == "alpha" })
        let beta = try XCTUnwrap(store.repos.first { $0.name == "beta" })
        for repo in [alpha, beta] {
            store.selectRepo(repo.id)
            for file in ["one.txt", "two.txt"] {
                store.openInEditor(repoRelativePath: file, preview: false)
                await waitFor { store.editor?.path == repo.path + "/" + file }
            }
        }
        XCTAssertEqual(store.tabList.paths.count, 4)
        store.panel = .files

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 880),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: ContentView(store: store))
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); store.closeAllTabs() }
        await waitFor { store.editor?.controller?.textView.window === window }
        window.makeFirstResponder(try XCTUnwrap(store.editor?.controller?.textView))

        for remaining in [3, 2, 1] {
            store.closeCurrent()
            XCTAssertEqual(store.tabList.paths.count, remaining)
            XCTAssertNotNil(store.tabList.active, "\(remaining) tabs left but none is active")
            await waitFor { window.firstResponder === store.editor?.controller?.textView }
            XCTAssertTrue(window.firstResponder === store.editor?.controller?.textView, "editor lost focus with \(remaining) left")
        }
        XCTAssertEqual(store.selectedRepoID, alpha.id, "the active tab belongs to the selected repo")
        store.closeCurrent()
        XCTAssertTrue(store.tabList.isEmpty)

        // Focus elsewhere (e.g. the explorer) stays there.
        for file in ["one.txt", "two.txt"] {
            store.openInEditor(repoRelativePath: file, preview: false)
            await waitFor { store.editor?.path == alpha.path + "/" + file }
        }
        window.makeFirstResponder(nil)
        store.closeCurrent()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertFalse(window.firstResponder is NSTextView)

        // Browsing a repo without tabs: ⌘W first shows a remaining tab, then closes it.
        store.selectRepo(beta.id)
        XCTAssertNil(store.tabList.active)
        store.closeCurrent()
        XCTAssertEqual(store.tabList.paths.count, 1)
        XCTAssertNotNil(store.tabList.active)
        store.closeCurrent()
        XCTAssertTrue(store.tabList.isEmpty)
    }
}

/// `[id].tsx` is a file name, not a glob: acting on it must leave `i.tsx` alone.
final class LiteralPathTests: XCTestCase {
    func testStagingAndDiscardTouchOnlyTheNamedFile() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sightline-glob-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = dir.path
        func write(_ text: String) throws {
            for name in ["[id].tsx", "i.tsx"] {
                try text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
        }
        func staged() async throws -> [String] { try await GitCommands.status(repo).files(in: .staged).map(\.path).sorted() }
        let route = FileChange(path: "[id].tsx", originalPath: nil, area: .staged, code: "M")
        for args in [["init", "-q"], ["config", "user.email", "t@example.com"], ["config", "user.name", "T"]] {
            _ = try await Git.run(args, in: repo)
        }
        try write("1\n")
        try await GitCommands.stage(repo, paths: ["[id].tsx"])
        var names = try await staged()
        XCTAssertEqual(names, ["[id].tsx"])

        // Before the first commit unstaging goes through `git rm --cached`.
        try await GitCommands.stageAll(repo)
        try await GitCommands.unstage(repo, files: [route])
        names = try await staged()
        XCTAssertEqual(names, ["i.tsx"])

        try await GitCommands.stageAll(repo)
        try await GitCommands.commit(repo, message: "init", noVerify: true)
        try write("2\n")
        try await GitCommands.stageAll(repo)
        try await GitCommands.unstage(repo, files: [route])
        names = try await staged()
        XCTAssertEqual(names, ["i.tsx"])

        try await GitCommands.unstage(repo, files: [FileChange(path: "i.tsx", originalPath: nil, area: .staged, code: "M")])
        try await GitCommands.discard(repo, paths: ["[id].tsx"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("[id].tsx"), encoding: .utf8), "1\n")
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("i.tsx"), encoding: .utf8), "2\n", "discard lost another file's edits")

        // File history too.
        _ = try await Git.run(["commit", "-qam", "only i.tsx"], in: repo)
        let subjects = try await GitCommands.log(repo, paths: ["[id].tsx"]).map(\.subject)
        XCTAssertEqual(subjects, ["init"])
    }
}
