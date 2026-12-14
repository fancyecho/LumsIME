import AppKit
import QuartzCore

/// Frame timing for `--measure` (in the playground): what each display frame showed while the
/// panel appeared, took keys, moved its selection and went away, and how often the heavy views
/// were rebuilt. It reads timing only; nothing is captured from the screen.
@MainActor
final class FrameProbe: NSObject {
    static let shared = FrameProbe()
    static let enabled = CommandLine.arguments.contains("--measure")

    /// View bodies evaluated, by name (counted only under `--measure`).
    private(set) static var bodies: [String: Int] = [:]
    static func count(_ name: String) {
        if enabled { bodies[name, default: 0] += 1 }
    }

    struct Sample {
        let phase: String
        let time: Double
        let alpha: CGFloat
        let entry: CGFloat
        let bodies: [String: Int]
    }

    var phase = "idle"
    private var samples: [Sample] = []
    /// When each scripted key went in, to tell a frame missed taking a key from one missed mid-motion.
    private var keys: [Double] = []
    func noteKey() { keys.append(CACurrentMediaTime()) }
    private var link: CADisplayLink?
    private var refresh: Double = 1.0 / 60

    func start(on view: NSView) {
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        refresh = max(link.targetTimestamp - link.timestamp, 1.0 / 240)
        let panel = CandidatePanel.shared
        samples.append(Sample(phase: phase, time: link.timestamp, alpha: panel.model.reveal, entry: panel.model.entry,
                              bodies: Self.bodies))
    }

    /// `LUMA_DUMP_LAYERS`: with the panel half faded, every layer that dims it, and whether any of
    /// them would draw what blends with the page into a group of its own first (an offscreen pass
    /// where the blend finds nothing behind it).
    static func checkLayers() -> String {
        let panel = CandidatePanel.shared
        guard let root = panel.contentView?.layer else { return "no layers" }
        var lines: [String] = []
        var blending = 0, grouped = 0
        func blends(_ layer: CALayer) -> Int {
            let own = (layer.compositingFilter != nil || String(describing: type(of: layer)).contains("Backdrop")) ? 1 : 0
            return own + (layer.sublayers ?? []).reduce(0) { $0 + blends($1) }
        }
        func walk(_ layer: CALayer, _ path: String) {
            let name = String(describing: type(of: layer))
            if layer.compositingFilter != nil || name.contains("Backdrop") { blending += 1 }
            if layer.opacity < 0.99 {
                let inside = blends(layer)
                let leaf = (layer.sublayers ?? []).isEmpty
                let groups = !leaf && layer.allowsGroupOpacity && inside > 0
                if groups { grouped += 1 }
                lines.append(String(format: "  opacity %.2f  %@  group %@  blending layers inside %d%@", layer.opacity, name,
                                    layer.allowsGroupOpacity ? "on" : "off", inside, groups ? "  ← GROUPS BLENDS" : ""))
            }
            for (i, sub) in (layer.sublayers ?? []).enumerated() { walk(sub, path + "/\(i)") }
        }
        walk(root, "")
        // Every layer that blends with the page, by how much of it shows (its opacity times every
        // layer's above it): all at 0.5 means the whole panel fades together.
        var effective: [String: Int] = [:]
        func reach(_ layer: CALayer, _ above: Float) {
            let shown = above * layer.opacity
            let name = String(describing: type(of: layer))
            if layer.compositingFilter != nil || name.contains("Backdrop") {
                effective[String(format: "%.2f %@", shown, name.contains("Backdrop") ? "(backdrop)" : "")] = (effective[String(format: "%.2f %@", shown, name.contains("Backdrop") ? "(backdrop)" : "")] ?? 0) + 1
            }
            for sub in layer.sublayers ?? [] { reach(sub, shown) }
        }
        reach(root, 1)
        lines.append("blending layers by the share of them that shows: " + effective.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: ", "))
        let dimmed = lines.count - 1
        let share = lines.removeLast()
        return (lines.prefix(40) + [share, "layers that blend with the page: \(blending); dimmed layers: \(dimmed); dimmed groups holding blends: \(grouped)"]).joined(separator: "\n")
    }

    /// Per phase: frames, frames the main thread missed, the longest gap, frames where a fade in
    /// progress didn't move (or jumped twice its step), and bodies rebuilt per frame.
    func report() -> String {
        link?.invalidate()
        var lines = [String(format: "display %.0f Hz", 1 / refresh)]
        var order: [String] = []
        for s in samples where !order.contains(s.phase) { order.append(s.phase) }
        for phase in order where phase != "idle" {  // (idle includes typing the next word)
            let runs = samples.enumerated().filter { $0.element.phase == phase }
            guard runs.count > 1 else { continue }
            var missed = 0, longest = 0.0, stalls = 0, leaps = 0, fadeFrames = 0, atKey = 0
            for (i, s) in runs where i > 0 {
                let prev = samples[i - 1]
                let gap = s.time - prev.time
                longest = max(longest, gap)
                if gap > refresh * 1.5 {
                    let count = Int((gap / refresh).rounded()) - 1
                    missed += count
                    // Within a frame or two of a key: the work of taking it, not a hitch in motion.
                    if keys.contains(where: { $0 >= prev.time - 0.005 && $0 <= s.time }) { atKey += count }
                }
                let fading = (prev.alpha > 0.001 && prev.alpha < 0.999) || (s.alpha > 0.001 && s.alpha < 0.999)
                if fading {
                    fadeFrames += 1
                    let step = abs(s.alpha - prev.alpha)
                    if step < 0.0005 { stalls += 1 }
                    if step > 0.22 { leaps += 1 }
                }
            }
            let first = runs.first!.element.bodies, last = runs.last!.element.bodies
            let rebuilt = last.keys.sorted().map { "\($0) \(last[$0, default: 0] - first[$0, default: 0])" }.joined(separator: ", ")
            lines.append("\(phase.padding(toLength: 8, withPad: " ", startingAt: 0)) frames \(runs.count)  missed \(missed) (at a key \(atKey))  "
                         + String(format: "longest %.1f ms", longest * 1000)
                         + "  fade frames \(fadeFrames) (stalled \(stalls), leapt \(leaps))  bodies: \(rebuilt)")
        }
        return lines.joined(separator: "\n")
    }
}
