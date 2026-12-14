import AppKit
import QuartzCore

/// Drives hand-made animations from the display's own refresh, through a display link on a view
/// of the window being animated, so every frame on screen gets exactly one step, timed for the
/// moment it is shown. A 60 Hz Timer drifts against the display: now and then a frame gets two
/// steps or none, a hitch you can feel even when nothing is slow.
@MainActor
final class FrameClock: NSObject {
    private weak var view: NSView?
    private var link: CADisplayLink?
    private var tracks: [String: Track] = [:]
    private var nextID = 0

    private struct Track {
        let id: Int
        /// When the track's first frame went up; its steps count from there.
        var start: Double?
        /// Seconds since the first frame, and when this frame will be shown (CACurrentMediaTime's clock).
        let step: (Double, Double) -> Bool
    }

    init(view: NSView) {
        self.view = view
    }

    /// Calls `step` once a frame with the seconds since the track's first frame (as of when this
    /// frame will be shown), until it returns false. Starting a track by a name already running
    /// replaces it.
    func run(_ name: String, step: @escaping (Double) -> Bool) {
        add(name) { elapsed, _ in step(elapsed) }
    }

    /// Like `run`, but steps by when each frame will be shown, for animations kept on their own clock.
    func runShowing(_ name: String, step: @escaping (Double) -> Bool) {
        add(name) { _, shown in step(shown) }
    }

    private func add(_ name: String, step: @escaping (Double, Double) -> Bool) {
        nextID += 1
        tracks[name] = Track(id: nextID, start: nil, step: step)
        if link == nil, let view {
            let link = view.displayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        link?.isPaused = false
    }

    func stop(_ name: String) {
        tracks[name] = nil
        if tracks.isEmpty { link?.isPaused = true }
    }

    func isRunning(_ name: String) -> Bool { tracks[name] != nil }

    @objc private func tick(_ link: CADisplayLink) {
        for name in Array(tracks.keys) {
            guard var track = tracks[name] else { continue }
            if track.start == nil {
                track.start = link.timestamp
                tracks[name] = track
            }
            let keepGoing = track.step(link.targetTimestamp - track.start!, link.targetTimestamp)
            // (The step may have started this track over, or stopped it.)
            if !keepGoing, tracks[name]?.id == track.id { tracks[name] = nil }
        }
        if tracks.isEmpty { link.isPaused = true }
    }
}
