// Starts a program and says how long it takes until everything it started is quiet, seen from outside, so the same
// clock serves both apps.   usage: load <seconds to keep it open afterwards> <program> [argument...]
// Counts the program, the git commands it ran, and the web processes that draw its Mermaid diagrams.
// Prints: loaded ms, CPU ms, peak MB, MB at the end, web processes seen
import Darwin
import Foundation

typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
typealias Responsible = @convention(c) (pid_t) -> pid_t
let here = UnsafeMutableRawPointer(bitPattern: -2)
let disclaim = unsafeBitCast(dlsym(here, "responsibility_spawnattrs_setdisclaim"), to: Disclaim.self)
let responsible = unsafeBitCast(dlsym(here, "responsibility_get_pid_responsible_for_pid"), to: Responsible.self)
var timebase = mach_timebase_info(); mach_timebase_info(&timebase)

func usage(_ pid: pid_t) -> (cpu: Double, mb: Double)? {
    var r = rusage_info_v4()
    let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
    guard ok == 0 else { return nil }
    let ticks = r.ri_user_time + r.ri_system_time + r.ri_child_user_time + r.ri_child_system_time
    return (Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1e6, Double(r.ri_phys_footprint) / 1_048_576)
}

let a = CommandLine.arguments
var attributes: posix_spawnattr_t?; posix_spawnattr_init(&attributes); _ = disclaim(&attributes, 1)
var files: posix_spawn_file_actions_t?; posix_spawn_file_actions_init(&files)
for fd: Int32 in [1, 2] { posix_spawn_file_actions_addopen(&files, fd, "/dev/null", O_WRONLY, 0) }
var argv = a.dropFirst(2).map { strdup($0) } + [nil]
var app: pid_t = 0
let began = DispatchTime.now().uptimeNanoseconds
guard posix_spawn(&app, a[2], &files, &attributes, &argv, environ) == 0 else { fatalError("can't start \(a[2])") }
func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6 }

var web: Set<pid_t> = [], gone = 0.0, last: [pid_t: Double] = [:], peak = 0.0
var pids = [pid_t](repeating: 0, count: 8192)
/// CPU ms and MB of everything together. A process that ended keeps what it had used.
func total() -> (Double, Double) {
    let n = Int(proc_listallpids(&pids, Int32(pids.count * 4)))
    for p in pids[0..<max(0, n)] where p != app && last[p] == nil && responsible(p) == app {
        var name = [CChar](repeating: 0, count: 256); proc_name(p, &name, 256)
        if String(cString: name).hasPrefix("com.apple.WebKit") { web.insert(p) }
    }
    var mb = 0.0
    for p in web.union([app]) { if let u = usage(p) { last[p] = u.cpu; mb += u.mb } }
    return (last.values.reduce(0, +), mb)
}

// Loaded: the end of the last tenth of a second in which it used over 10% of a core, once 2.5 quiet seconds have passed.
var loaded = 0.0, cpu = 0.0, mark = (0.0, 0.0), end = 0.0
while now() < 60_000 {
    let t = now(); (cpu, end) = total(); peak = max(peak, end)
    if t - mark.0 >= 100 { if cpu - mark.1 > (t - mark.0) / 10 { loaded = t }; mark = (t, cpu) }
    if loaded > 0, t - loaded > 2_500 { break }
    usleep(10_000)
}
let spent = cpu, until = now() + (Double(a[1]) ?? 0) * 1000
while now() < until { end = total().1; peak = max(peak, end); usleep(100_000) }
guard waitpid(app, nil, WNOHANG) == 0 else { fatalError("it quit early") }
print(String(format: "%.0f\t%.0f\t%.0f\t%.0f\t%d", loaded, spent, peak, end, web.count))
kill(app, SIGTERM); usleep(500_000); kill(app, SIGKILL)
