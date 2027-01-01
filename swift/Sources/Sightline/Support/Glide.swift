import AppKit

/// For `bench/load.sh` (`-glide YES`): scrolls the open diff or file for 5 seconds, one step a frame, and prints the
/// microseconds between frames. The Blood app has the same (`--glide`).
@MainActor
final class Glide: NSObject {
    static let shared = Glide()
    private var link: CADisplayLink?
    private var clip: NSClipView?
    private var times: [Double] = []

    func startIfAsked() {
        guard UserDefaults.standard.bool(forKey: "glide") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { MainActor.assumeIsolated { self.begin() } }
    }

    private func begin() {
        guard let content = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 400 })?.contentView else { return }
        // The widest text view belongs to the open file or the diff; the diff's other side follows it.
        guard let text = scrollViews(in: content).filter({ $0.documentView is NSTextView })
            .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return }
        clip = text.contentView
        print("glide begin"); fflush(stdout)
        link = text.displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    private func scrollViews(in view: NSView) -> [NSScrollView] {
        view.subviews.flatMap { ($0 as? NSScrollView).map { [$0] } ?? scrollViews(in: $0) }
    }

    @objc private func step() {
        guard let clip, let scroll = clip.enclosingScrollView else { return }
        times.append(CACurrentMediaTime())
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: clip.bounds.minY + 40))
        scroll.reflectScrolledClipView(clip)
        guard times.last! - times[0] >= 5 else { return }
        link?.invalidate()
        let gaps = zip(times.dropFirst(), times).map { String(Int(($0 - $1) * 1e6)) }
        // Covered windows are not drawn, so a run only counts when this one could be seen.
        let seen = scroll.window?.occlusionState.contains(.visible) == true ? times.count - 1 : 0
        print("glide end \(Int(clip.bounds.minY)) \(seen) \(gaps.joined(separator: " "))"); fflush(stdout)
    }
}
