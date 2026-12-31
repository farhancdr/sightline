import AppKit

extension NSAttributedString.Key {
    /// Full-width line background, painted by `DiffLayoutManager`.
    static let diffLineBackground = NSAttributedString.Key("SightlineDiffLineBackground")
    /// Hatched filler row (the other side has lines here), painted by `DiffLayoutManager`.
    static let diffFiller = NSAttributedString.Key("SightlineDiffFiller")
}

enum DiffRowKind: Sendable {
    case context, removed, added, filler, separator
}

/// One rendered column of a diff (left/right in side-by-side, or the single inline column).
struct DiffSide: @unchecked Sendable {
    let text: NSAttributedString
    /// Gutter label per row (line number(s), or "" for fillers).
    let labels: [String]
    let kinds: [DiffRowKind]
    /// UTF-16 offset where each row starts in `text`.
    let rowStarts: [Int]
    /// File line number per row for "path:line" references (nil for fillers/separators).
    /// Split: that side's numbers. Inline: new-file number, or old for removed lines.
    let numbers: [Int?]

    static let empty = DiffSide(text: NSAttributedString(), labels: [], kinds: [], rowStarts: [], numbers: [])
}

/// A parsed, rendered diff in both layouts. Built off the main thread.
struct DiffDocument: @unchecked Sendable {
    let id = UUID()
    let left: DiffSide
    let right: DiffSide
    let inline: DiffSide
    /// Rows where a change block starts (side-by-side rows / inline rows).
    let changeRows: [Int]
    let inlineChangeRows: [Int]
    let additions: Int
    let deletions: Int
    let isBinary: Bool
    let isEmpty: Bool
    let isTruncated: Bool
    let message: String?

    /// Whole file added or deleted: one side would be entirely filler.
    var isOneSided: Bool {
        message == nil && (left.kinds.allSatisfy { $0 == .filler } || right.kinds.allSatisfy { $0 == .filler })
    }

    static let defaultRowLimit = 50_000
    /// Context requested from git: effectively "whole file", like VS Code's diff editor.
    static let fullContext = 1_000_000
    /// Unchanged lines kept on each side of a change once a file is over the row limit.
    static let collapsedContext = 200

    static func message(_ text: String) -> DiffDocument {
        DiffDocument(
            left: .empty, right: .empty, inline: .empty, changeRows: [], inlineChangeRows: [],
            additions: 0, deletions: 0, isBinary: false, isEmpty: true, isTruncated: false, message: text
        )
    }

    static func build(from raw: String, path: String, rowLimit: Int?) -> DiffDocument {
        var parser = DiffParser(rowLimit: rowLimit ?? Int.max)
        parser.parse(raw)
        let overLimit = parser.truncated
        if overLimit {
            // Cutting the tail would hide every change past the limit: fold unchanged stretches instead.
            parser = DiffParser(rowLimit: rowLimit ?? Int.max, contextLimit: collapsedContext)
            parser.parse(raw)
        }
        if parser.isBinary { return .message("Binary file changed") }
        if parser.split.isEmpty { return .message(parser.emptyReason) }

        let language = Language.detect(path: path)
        let width = String(max(parser.maxLineNumber, 1)).count

        var leftLines: [RenderLine] = []
        var rightLines: [RenderLine] = []
        for row in parser.split {
            switch row {
            case let .pair(left, right):
                leftLines.append(RenderLine(cell: left, fallback: .filler))
                rightLines.append(RenderLine(cell: right, fallback: .filler))
            case let .separator(text):
                leftLines.append(RenderLine(text: text, kind: .separator, label: "", number: nil))
                rightLines.append(RenderLine(text: text, kind: .separator, label: "", number: nil))
            }
        }
        // Character-level emphasis for removed/added pairs on the same row.
        var leftEmphasis: [Int: NSRange] = [:]
        var rightEmphasis: [Int: NSRange] = [:]
        for (index, row) in parser.split.enumerated() {
            guard case let .pair(left?, right?) = row, left.kind == .removed, right.kind == .added,
                  let (a, b) = changedRanges(left.text, right.text) else { continue }
            leftEmphasis[index] = a
            rightEmphasis[index] = b
        }

        var inlineLines: [RenderLine] = []
        for row in parser.inline {
            switch row {
            case let .line(old, new, text, kind):
                let label = pad(old, width) + " " + pad(new, width)
                inlineLines.append(RenderLine(text: text, kind: kind, label: label, number: new ?? old))
            case let .separator(text):
                inlineLines.append(RenderLine(text: text, kind: .separator, label: "", number: nil))
            }
        }
        var inlineEmphasis: [Int: NSRange] = [:]
        for (removedRow, addedRow) in parser.inlinePairs {
            guard let (a, b) = changedRanges(inlineLines[removedRow].text, inlineLines[addedRow].text) else { continue }
            inlineEmphasis[removedRow] = a
            inlineEmphasis[addedRow] = b
        }

        return DiffDocument(
            left: render(leftLines, language: language, emphasis: leftEmphasis),
            right: render(rightLines, language: language, emphasis: rightEmphasis),
            inline: render(inlineLines, language: language, emphasis: inlineEmphasis),
            changeRows: parser.changeRows,
            inlineChangeRows: parser.inlineChangeRows,
            additions: parser.additions,
            deletions: parser.deletions,
            isBinary: false,
            isEmpty: false,
            isTruncated: overLimit,
            message: nil
        )
    }

    // MARK: Rendering

    private struct RenderLine {
        let text: String
        let kind: DiffRowKind
        let label: String
        let number: Int?

        init(text: String, kind: DiffRowKind, label: String, number: Int?) {
            self.text = text
            self.kind = kind
            self.label = label
            self.number = number
        }

        init(cell: DiffParser.Cell?, fallback: DiffRowKind) {
            if let cell {
                self.init(text: cell.text, kind: cell.kind, label: String(cell.number), number: cell.number)
            } else {
                self.init(text: "", kind: fallback, label: "", number: nil)
            }
        }
    }

    private static func render(_ lines: [RenderLine], language: Language, emphasis: [Int: NSRange]) -> DiffSide {
        var string = ""
        var starts: [Int] = []
        starts.reserveCapacity(lines.count)
        var offset = 0
        for line in lines {
            starts.append(offset)
            string += line.text
            string += "\n"
            offset += line.text.utf16.count + 1
        }

        let storage = NSTextStorage(string: string)
        let full = NSRange(location: 0, length: storage.length)
        storage.addAttributes([
            .font: DiffStyle.font, .foregroundColor: SyntaxTheme.text, .paragraphStyle: DiffStyle.paragraph,
        ], range: full)
        if storage.length <= SyntaxHighlighter.maxHighlightLength {
            let tokens = SyntaxHighlighter.tokens(for: string, language: language)
            SyntaxHighlighter.apply(tokens, to: storage, font: DiffStyle.font, boldFont: DiffStyle.boldFont)
        }

        for (row, line) in lines.enumerated() {
            let range = NSRange(location: starts[row], length: line.text.utf16.count + 1)
            switch line.kind {
            case .removed:
                storage.addAttribute(.diffLineBackground, value: DiffStyle.removedLine, range: range)
            case .added:
                storage.addAttribute(.diffLineBackground, value: DiffStyle.addedLine, range: range)
            case .filler:
                storage.addAttribute(.diffFiller, value: true, range: range)
            case .separator:
                storage.addAttributes([
                    .diffLineBackground: DiffStyle.separatorLine,
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .font: DiffStyle.font,
                ], range: range)
            case .context:
                break
            }
            if let word = emphasis[row], word.length > 0 {
                let color = line.kind == .removed ? DiffStyle.removedWord : DiffStyle.addedWord
                storage.addAttribute(
                    .backgroundColor, value: color,
                    range: NSRange(location: starts[row] + word.location, length: word.length)
                )
            }
        }
        return DiffSide(
            text: storage, labels: lines.map(\.label), kinds: lines.map(\.kind), rowStarts: starts,
            numbers: lines.map(\.number)
        )
    }

    /// Common prefix/suffix trim → the changed middle of each line (UTF-16 ranges).
    static func changedRanges(_ a: String, _ b: String) -> (NSRange, NSRange)? {
        let x = Array(a.utf16)
        let y = Array(b.utf16)
        let shortest = min(x.count, y.count)
        var prefix = 0
        while prefix < shortest, x[prefix] == y[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < shortest - prefix, x[x.count - 1 - suffix] == y[y.count - 1 - suffix] { suffix += 1 }
        guard prefix + suffix > 0 else { return nil } // whole line differs: line color is enough
        return (
            NSRange(location: prefix, length: x.count - prefix - suffix),
            NSRange(location: prefix, length: y.count - prefix - suffix)
        )
    }

    private static func pad(_ number: Int?, _ width: Int) -> String {
        guard let number else { return String(repeating: " ", count: width) }
        let text = String(number)
        return String(repeating: " ", count: max(0, width - text.count)) + text
    }
}

enum DiffStyle {
    static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let boldFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
    /// Every row has exactly this height (fallback fonts for emoji/CJK included), so row ↔ y is plain
    /// arithmetic and the two columns can't drift apart.
    static let rowHeight = ceil(NSLayoutManager().defaultLineHeight(for: font))
    static let paragraph: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = rowHeight
        style.maximumLineHeight = rowHeight
        return style
    }()
    // GitHub diff colors (Primer diffBlob.*): line / changed-word / gutter, light and dark.
    static let removedLine = Palette.color(0xFFEBE9, 0xF85149, darkAlpha: 0.10)
    static let addedLine = Palette.color(0xDAFBE1, 0x2EA043, darkAlpha: 0.15)
    static let removedWord = Palette.color(0xFF8182, 0xF85149, lightAlpha: 0.40, darkAlpha: 0.40)
    static let addedWord = Palette.color(0xACEEBB, 0x2EA043, darkAlpha: 0.40)
    static let separatorLine = Palette.color(0xDDF4FF, 0x388BFD, darkAlpha: 0.10)
    static let removedGutter = Palette.color(0xFFCECB, 0xF85149, darkAlpha: 0.30)
    static let addedGutter = Palette.color(0xACEEBB, 0x3FB950, darkAlpha: 0.30)
    static let hatch = Palette.color(0x000000, 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.08)
}

/// Unified diff → aligned side-by-side rows + inline rows.
struct DiffParser {
    struct Cell {
        let number: Int
        var text: String
        let kind: DiffRowKind
        var hasCR = false
        var noNewline = false
    }

    enum SplitRow {
        case pair(Cell?, Cell?)
        case separator(String)
    }

    enum InlineRow {
        case line(old: Int?, new: Int?, text: String, kind: DiffRowKind)
        case separator(String)
    }

    let rowLimit: Int
    /// Longer unchanged runs keep this many lines at each end and fold the rest (nil: keep everything).
    let contextLimit: Int?
    private(set) var split: [SplitRow] = []
    private(set) var inline: [InlineRow] = []
    private(set) var inlinePairs: [(Int, Int)] = []
    private(set) var changeRows: [Int] = []
    private(set) var inlineChangeRows: [Int] = []
    private(set) var additions = 0
    private(set) var deletions = 0
    private(set) var maxLineNumber = 0
    private(set) var isBinary = false
    private(set) var truncated = false

    private var oldLine = 0
    private var newLine = 0
    private var removed: [Cell] = []
    private var added: [Cell] = []
    private var pendingContext: [(old: Int, new: Int, text: String)] = []

    // Extended headers, to explain a diff that has no lines.
    private var oldMode: String?
    private var newMode: String?
    private var renamedFrom: String?
    private var isNewFile = false
    private var isDeletedFile = false

    init(rowLimit: Int, contextLimit: Int? = nil) {
        self.rowLimit = rowLimit
        self.contextLimit = contextLimit
    }

    /// Why git listed the file although there are no changed lines to show.
    var emptyReason: String {
        if isNewFile { return "New empty file" }
        if isDeletedFile { return "Empty file deleted" }
        if let renamedFrom { return "Renamed from \(renamedFrom), no content changes" }
        if let oldMode, let newMode { return "File mode changed from \(oldMode) to \(newMode)" }
        return "No line changes. Only line endings or file metadata may differ."
    }

    mutating func parse(_ raw: String) {
        var inHunk = false
        // Bytes, not Characters: "\r\n" is a single Character, so splitting a String on "\n" leaves a CRLF
        // file as one line (and a combining mark after "+" would hide the "+").
        for bytes in raw.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
            if !truncated, rowCount >= rowLimit { truncated = true }
            if bytes.starts(with: "@@".utf8) {
                endBlock()
                let (oldStart, newStart) = Self.hunkStarts(Substring(bytes))
                let hidden = oldStart - max(oldLine, 1)
                if !truncated, hidden > 0 || (!split.isEmpty && hidden >= 0) {
                    appendSeparator(hidden > 0 ? Self.unchanged(hidden) : "⋯")
                }
                oldLine = oldStart
                newLine = newStart
                inHunk = true
                continue
            }
            if bytes.starts(with: "diff ".utf8) {
                endBlock()
                inHunk = false
                continue
            }
            guard inHunk else {
                parseHeader(String(Substring(bytes)))
                continue
            }
            let first = bytes.first
            if truncated {
                // Keep the +/− totals right even though the rows aren't shown.
                if first == UInt8(ascii: "+") { additions += 1 }
                if first == UInt8(ascii: "-") { deletions += 1 }
                continue
            }
            let hasCR = bytes.last == UInt8(ascii: "\r")
            let text = Self.displayText(hasCR ? bytes.dropFirst().dropLast() : bytes.dropFirst())
            switch first {
            case UInt8(ascii: "+"):
                emitContext()
                added.append(Cell(number: newLine, text: text, kind: .added, hasCR: hasCR))
                newLine += 1
                additions += 1
            case UInt8(ascii: "-"):
                emitContext()
                removed.append(Cell(number: oldLine, text: text, kind: .removed, hasCR: hasCR))
                oldLine += 1
                deletions += 1
            case UInt8(ascii: "\\"): // "\ No newline at end of file": about the line just before it
                if !added.isEmpty {
                    added[added.count - 1].noNewline = true
                } else if !removed.isEmpty {
                    removed[removed.count - 1].noNewline = true
                }
                continue
            case nil:
                continue // trailing empty split element
            default:
                flush()
                if contextLimit == nil {
                    appendContext(old: oldLine, new: newLine, text: text)
                } else {
                    pendingContext.append((oldLine, newLine, text))
                }
                oldLine += 1
                newLine += 1
            }
            maxLineNumber = max(maxLineNumber, oldLine, newLine)
        }
        endBlock()
        if truncated, contextLimit != nil { appendSeparator("⋯ Rest of the diff not shown") }
    }

    private var rowCount: Int { split.count + max(removed.count, added.count) }

    private mutating func parseHeader(_ line: String) {
        func value(_ prefix: String) -> String? {
            line.hasPrefix(prefix) ? String(line.dropFirst(prefix.count)) : nil
        }
        if line.hasPrefix("Binary files ") { isBinary = true }
        if let mode = value("old mode ") { oldMode = mode }
        if let mode = value("new mode ") { newMode = mode }
        if let path = value("rename from ") { renamedFrom = path }
        if line.hasPrefix("new file mode ") { isNewFile = true }
        if line.hasPrefix("deleted file mode ") { isDeletedFile = true }
    }

    /// Line text with characters TextKit would break the row at (lone CR, form feed, U+2028…) made visible:
    /// one git line must stay one row or everything below it shifts.
    private static func displayText(_ bytes: Substring.UTF8View) -> String {
        let text = String(Substring(bytes))
        // 0xC2 0x85 = U+0085, 0xE2 0x80 = U+2028/9 (and other punctuation; the map below decides).
        guard text.utf8.contains(where: { (0x0B...0x0D).contains($0) || $0 == 0xC2 || $0 == 0xE2 }) else { return text }
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0B: result.append("␋")
            case 0x0C: result.append("␌")
            case 0x0D: result.append("␍")
            case 0x85, 0x2028, 0x2029: result.append("␤")
            default: result.append(scalar)
            }
        }
        return String(result)
    }

    private static func unchanged(_ count: Int) -> String { "⋯ \(count) unchanged line\(count == 1 ? "" : "s")" }

    private mutating func appendSeparator(_ text: String) {
        split.append(.separator(text))
        inline.append(.separator(text))
    }

    private mutating func appendContext(old: Int, new: Int, text: String) {
        split.append(.pair(Cell(number: old, text: text, kind: .context), Cell(number: new, text: text, kind: .context)))
        inline.append(.line(old: old, new: new, text: text, kind: .context))
    }

    /// Emits buffered unchanged lines, folding the middle of a long run.
    private mutating func emitContext() {
        guard let limit = contextLimit, !pendingContext.isEmpty else { return }
        let lines = pendingContext
        pendingContext.removeAll()
        let hidden = lines.count - 2 * limit
        guard hidden > 1 else {
            for line in lines { appendContext(old: line.old, new: line.new, text: line.text) }
            return
        }
        for line in lines.prefix(limit) { appendContext(old: line.old, new: line.new, text: line.text) }
        appendSeparator(Self.unchanged(hidden))
        for line in lines.suffix(limit) { appendContext(old: line.old, new: line.new, text: line.text) }
    }

    private mutating func endBlock() {
        flush()
        emitContext()
    }

    /// Lines that differ only in their ending look identical; spell the difference out.
    private mutating func markInvisibleDifferences() {
        for index in 0..<min(removed.count, added.count) where removed[index].text == added[index].text {
            if removed[index].hasCR != added[index].hasCR {
                if removed[index].hasCR { removed[index].text += "␍" } else { added[index].text += "␍" }
            }
            if removed[index].noNewline != added[index].noNewline {
                let note = "  ⊘ No newline at end of file"
                if removed[index].noNewline { removed[index].text += note } else { added[index].text += note }
            }
        }
    }

    /// Emits a pending block of removed/added lines, pairing them row by row.
    private mutating func flush() {
        guard !removed.isEmpty || !added.isEmpty else { return }
        markInvisibleDifferences()
        changeRows.append(split.count)
        inlineChangeRows.append(inline.count)
        for index in 0..<max(removed.count, added.count) {
            split.append(.pair(index < removed.count ? removed[index] : nil, index < added.count ? added[index] : nil))
        }
        let removedStart = inline.count
        for cell in removed { inline.append(.line(old: cell.number, new: nil, text: cell.text, kind: .removed)) }
        let addedStart = inline.count
        for cell in added { inline.append(.line(old: nil, new: cell.number, text: cell.text, kind: .added)) }
        for index in 0..<min(removed.count, added.count) {
            inlinePairs.append((removedStart + index, addedStart + index))
        }
        removed.removeAll()
        added.removeAll()
    }

    /// "@@ -12,7 +12,9 @@" → (12, 12)
    static func hunkStarts(_ line: Substring) -> (Int, Int) {
        let parts = line.split(separator: " ")
        func start(_ index: Int) -> Int {
            guard parts.count > index else { return 0 }
            let digits = parts[index].dropFirst().split(separator: ",").first ?? ""
            return Int(digits) ?? 0
        }
        return (start(1), start(2))
    }
}
