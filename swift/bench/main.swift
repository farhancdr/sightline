// Times the SwiftUI app's own code (swift/Sources/Sightline) on the shared inputs. See run.sh.
import AppKit
let dir = CommandLine.arguments[2]
func bytes(_ n: String) -> Data { try! Data(contentsOf: URL(fileURLWithPath: dir + "/" + n)) }
func text(_ d: Data) -> String { String(decoding: d, as: UTF8.self) }
let limit = DiffDocument.defaultRowLimit
func parse(_ d: Data) -> DiffParser {
    let raw = text(d)
    var p = DiffParser(rowLimit: limit); p.parse(raw)
    if p.truncated { p = DiffParser(rowLimit: limit, contextLimit: DiffDocument.collapsedContext); p.parse(raw) }
    return p
}
/// The changed-character step of `DiffDocument.build`, so both sides do the same work.
func emphasis(_ p: DiffParser) -> Int {
    var n = 0
    for row in p.split { if case let .pair(l?, r?) = row, l.kind == .removed, r.kind == .added, DiffDocument.changedRanges(l.text, r.text) != nil { n += 1 } }
    return n
}
func time(_ name: String, _ body: () async -> Int) async {
    var t: [Double] = []; var check = 0; let began = DispatchTime.now().uptimeNanoseconds
    while t.count < 5 || (DispatchTime.now().uptimeNanoseconds - began < 1_500_000_000 && t.count < 400) {
        let s = DispatchTime.now().uptimeNanoseconds; check = await body()
        t.append(Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6)
    }
    t.sort(); print("\(name)\t\(String(format: "%.3f", t[t.count / 2]))\t\(String(format: "%.3f", t[0]))\t\(check)")
}
func kind(_ k: DiffRowKind) -> String { switch k { case .context: "c"; case .removed: "r"; case .added: "a"; case .filler: "."; case .separator: "s" } }
let repo = Repo(path: "/w", relativePath: "")
func dump() async {
    var o = ""
    for f in try! FileManager.default.contentsOfDirectory(atPath: dir).filter({ $0.hasSuffix(".diff") }).sorted() {
        let p = parse(bytes(f)); o += "== \(f) +\(p.additions) -\(p.deletions) \(p.changeRows) \(p.inlineChangeRows)\n"
        if p.isBinary { o += "Binary file changed\n"; continue }
        if p.split.isEmpty { o += p.emptyReason + "\n"; continue }
        for row in p.split {
            switch row {
            case let .separator(t): o += "s \(t)\n"
            case let .pair(l, r):
                var em: (String, String) = ("", "")
                if let l, let r, l.kind == .removed, r.kind == .added, let (a, b) = DiffDocument.changedRanges(l.text, r.text) {
                    em = ((l.text as NSString).substring(with: a), (r.text as NSString).substring(with: b))
                }
                o += "\(kind(l?.kind ?? .filler)) \(l?.number ?? 0) \(l?.text ?? "") [\(em.0)] | \(kind(r?.kind ?? .filler)) \(r?.number ?? 0) \(r?.text ?? "") [\(em.1)]\n"
            }
        }
        for row in p.inline {
            switch row {
            case let .separator(t): o += "is \(t)\n"
            case let .line(a, b, t, k): o += "i\(kind(k)) \(a ?? 0) \(b ?? 0) \(t)\n"
            }
        }
    }
    let s = StatusParser.parse(text(bytes("status.txt")))
    o += "status \(s.headLabel) \(s.ahead) \(s.behind) \(s.changedCount)\n"
    for a in [ChangeArea.staged, .unstaged] { for f in s.sectionFiles(a) { o += "\(f.code) \(f.path)\n" } }
    for c in LogParser.parse(text(bytes("log.txt"))) { o += "\(c.sha) \(c.subject)\n" }
    let e = text(bytes("paths.txt")).split(separator: "\0").map { QuickOpenEntry(repo: repo, repoRelativePath: String($0)) }
    // Ties are ordered differently (Swift's sort isn't stable), so compare scores.
    for q in ["userserv", "cfg", "idxts", "zzzz"] { let k = Array(q.utf8); for h in FileIndex.search(q, in: e) { o += "\(q) \(FileIndex.score(k, h)!) \(h.displayPath.count)\n" } }
    for r in RepoScanner.scan(root: dir + "/workspace") { o += "repo \(r.relativePath)\n" }
    try! o.write(toFile: CommandLine.arguments[3], atomically: true, encoding: .utf8)
}
if CommandLine.arguments[1] == "dump" { await dump(); exit(0) }
for n in ["medium", "large", "huge"] {
    let d = bytes("\(n).ts.diff")
    await time("diff rows, \(n)") { let p = parse(d); return p.split.count + (emphasis(p) >= 0 ? 0 : 1) }
    await time("diff rows + colors, \(n)") { DiffDocument.build(from: text(d), path: "x.ts", rowLimit: limit).left.kinds.count }
}
let st = bytes("status.txt"), lg = bytes("log.txt"), pt = bytes("paths.txt")
await time("git status parse, 5,000 files") { StatusParser.parse(text(st)).files.count }
await time("git log parse, 5,000 commits") { LogParser.parse(text(lg)).count }
await time("quick open index, 50,000 files") { text(pt).split(separator: "\0").map { QuickOpenEntry(repo: repo, repoRelativePath: String($0)) }.count }
let entries = text(pt).split(separator: "\0").map { QuickOpenEntry(repo: repo, repoRelativePath: String($0)) }
await time("quick open search, name match") { FileIndex.search("userserv", in: entries).count }
await time("quick open search, fuzzy") { FileIndex.search("cfgidx", in: entries).count }
let repos = RepoScanner.scan(root: dir + "/workspace")
await time("find repos on disk, 48 repos") { RepoScanner.scan(root: dir + "/workspace").count }
_ = Git.loginShellPath
await time("git status of all 48 repos") {
    await withTaskGroup(of: Int.self) { g in
        var next = 0, n = 0
        func add() { if next < repos.count { let p = repos[next].path; next += 1; g.addTask { (try? await GitCommands.status(p))?.files.count ?? 0 } } }
        for _ in 0..<8 { add() }
        while let c = await g.next() { n += c; add() }
        return n
    }
}
let big = RepoScanner.scan(root: dir + "/big"); var look = WorkspaceSearchOptions(); look.allRepos = true
for (name, q) in [("common word", "getOrder"), ("rare name", "storeRetry59"), ("no match", "zzqqzz")] {
    await time("search in files, \(big.count) repos, \(name)") { await WorkspaceSearch.search(q, options: look, repos: big, root: dir + "/big").matchCount }
}
var u = rusage(); getrusage(RUSAGE_SELF, &u); print("peak memory MB\t\(u.ru_maxrss / 1_048_576)")
