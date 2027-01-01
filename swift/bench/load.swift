// Starts a program and says how long it takes until everything it started is quiet, seen from outside, so the same
// clock serves both apps.   usage: load <seconds to keep it open afterwards> <program> [argument...]
// Counts the program, the git commands it ran, and the web processes that draw its Mermaid diagrams.
// usage: load glide <program> [argument...]   (a program that scrolls itself and prints how: Glide.swift, main.blood)
// Prints: frames a second, % of frames that came late, slowest frame ms, CPU % of a core for the app and for macOS's
// window server, GPU % for both, points scrolled, frames a second that could be seen (0: the window was covered).
// The window server's numbers are what it did on top of showing the same window standing still.
// Prints without glide: loaded ms, CPU ms, peak MB, MB at the end, web processes seen
import Darwin
import Foundation
import IOKit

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

/// Nanoseconds of GPU time that macOS has counted for a process, named as "pid 12," or ", WindowServer".
func gpu(_ name: String) -> Double {
    var found: io_iterator_t = 0, sum = 0.0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &found) == 0 else { return 0 }
    while case let device = IOIteratorNext(found), device != 0 {
        var children: io_iterator_t = 0; IORegistryEntryGetChildIterator(device, kIOServicePlane, &children)
        while case let c = IOIteratorNext(children), c != 0 {
            let who = IORegistryEntryCreateCFProperty(c, "IOUserClientCreator" as CFString, nil, 0)?.takeRetainedValue() as? String
            if who?.contains(name) == true, let use = IORegistryEntryCreateCFProperty(c, "AppUsage" as CFString, nil, 0)?.takeRetainedValue() as? [[String: Any]] {
                sum += use.reduce(0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.doubleValue ?? 0) }
            }
            IOObjectRelease(c)
        }
        IOObjectRelease(children); IOObjectRelease(device)
    }
    IOObjectRelease(found); return sum
}
/// CPU ms the window server has used. It belongs to another user, so only `ps` may tell.
func windowServerCPU() -> Double {
    let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-axo", "time=,comm="]; p.standardOutput = out
    try! p.run(); let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
    guard let line = text.split(separator: "\n").first(where: { $0.hasSuffix("/WindowServer") }) else { return 0 }
    return line.split(separator: " ")[0].split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) } * 1000
}

let a = CommandLine.arguments
let gliding = a[1] == "glide"
let pipe = Pipe()
var attributes: posix_spawnattr_t?; posix_spawnattr_init(&attributes); _ = disclaim(&attributes, 1)
var files: posix_spawn_file_actions_t?; posix_spawn_file_actions_init(&files)
if gliding { posix_spawn_file_actions_adddup2(&files, pipe.fileHandleForWriting.fileDescriptor, 1) }
for fd: Int32 in gliding ? [2] : [1, 2] { posix_spawn_file_actions_addopen(&files, fd, "/dev/null", O_WRONLY, 0) }
var argv = a.dropFirst(2).map { strdup($0) } + [nil]
var app: pid_t = 0
let began = DispatchTime.now().uptimeNanoseconds
guard posix_spawn(&app, a[2], &files, &attributes, &argv, environ) == 0 else { fatalError("can't start \(a[2])") }
func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6 }

if gliding {
    try! pipe.fileHandleForWriting.close()
    DispatchQueue.global().asyncAfter(deadline: .now() + 40) { kill(app, SIGKILL); fatalError("it never scrolled") }
    let server = ", WindowServer", me = "pid \(app),"
    var text = "", c0 = 0.0, a0 = 0.0, s0 = 0.0, w0 = 0.0, t1 = 0.0
    while !text.contains("glide end") || !text.hasSuffix("\n") {
        text += String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
        if t1 == 0, text.contains("glide begin") { w0 = windowServerCPU(); t1 = now(); c0 = usage(app)!.cpu; a0 = gpu(me); s0 = gpu(server) }
    }
    let ms = now() - t1, cpu = (usage(app)!.cpu - c0) / ms, mine = (gpu(me) - a0) / 1e6 / ms, drawing = (gpu(server) - s0) / 1e6 / ms
    let serving = (windowServerCPU() - w0) / ms
    // The same window standing still for 3 seconds: what the window server does anyway.
    usleep(1_000_000)
    let w1 = windowServerCPU(), t2 = now(), s1 = gpu(server); usleep(3_000_000)
    let idle = now() - t2, still = (gpu(server) - s1) / 1e6 / idle, resting = (windowServerCPU() - w1) / idle
    let words = text.split(separator: "\n").last!.split(separator: " "), gaps = words.dropFirst(4).compactMap { Double($0) }
    let whole = gaps.reduce(0, +) / 1e6, late = gaps.filter { $0 > 12_500 }.count
    print(String(format: "%.1f\t%.1f\t%.1f\t%.0f\t%.0f\t%.1f\t%.1f\t%@\t%.1f", Double(gaps.count) / whole, Double(late) * 100 / Double(gaps.count), gaps.max()! / 1000, cpu * 100, (serving - resting) * 100, mine * 100, (drawing - still) * 100, String(words[2]), (Double(words[3]) ?? 0) / whole))
    kill(app, SIGTERM); usleep(500_000); kill(app, SIGKILL); exit(0)
}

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
