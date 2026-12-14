import AppKit

/// A standalone window that drives the same engine and panel without installing the input method.
/// `--playground` lets you type; `--demo` also auto-types a short script; `--still` sets up a
/// backdrop and freezes on one state for screenshots, printing the rect to capture.
@MainActor
final class Playground: NSObject, NSApplicationDelegate {
    private let autoplay: Bool
    private let still = CommandLine.arguments.contains("--still") || FrameProbe.enabled
    private var window: NSWindow!
    private var textView: PlaygroundTextView!

    init(autoplay: Bool) {
        self.autoplay = autoplay
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if still {
            setUpStill()
        } else {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 420),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
            window.title = "Luma Playground"
            let scroll = makeTextArea(frame: window.contentLayoutRect, fontSize: 22)
            scroll.autoresizingMask = [.width, .height]
            window.contentView = scroll
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(textView)
        NSApp.activate(ignoringOtherApps: true)

        if CommandLine.arguments.contains("--check-updates") {
            Task { await Updater.shared.check(userInitiated: true) }
        }
        if CommandLine.arguments.contains("--ai-settings") {
            AISettingsWindow.shared.show()
        }
        if FrameProbe.enabled {
            FrameProbe.shared.start(on: window.contentView!)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.play(Self.measureScript) }
        } else if still {
            // `--type <pinyin>` freezes on any input instead of the default scene; `--toast en|zh` on
            // the 中 / A switch (one Shift leaves Chinese; a second, once that toast is gone, returns).
            let toast = LumaSettings.argument("--toast").map { ($0 == "zh" ? [Step.shift, .pause(1.4)] : []) + [.shift, .pause(0.4), .capture] }
            // `--film <dir>` films the panel, frame by frame, as a word is taken (see film).
            let filming = LumaSettings.argument("--film").map { _ in
                (ProcessInfo.processInfo.environment["LUMA_FILM_WARM"] != nil ? [Step.type("nihao"), .pause(0.8), .key(49), .pause(1.0)] : []) + [Step.type(LumaSettings.argument("--type") ?? "tianqi"), .pause(1.0), .film(0.55), .key(49), .pause(1.5)]
            }
            let script = filming ?? toast ?? LumaSettings.argument("--type").map { [Step.type($0), .pause(1.0), .capture] } ?? Self.stillScript
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.play(script) }
        } else if autoplay {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.play(Self.script) }
        }
    }

    /// Captures the panel's window as drawn, as often as the screen refreshes, for `seconds`, then
    /// writes the frames to the `--film` folder as PNGs (with the time each was taken) and quits.
    private func film(for seconds: Double) {
        guard let dir = LumaSettings.argument("--film"), let panel = CandidatePanel.shared.contentView?.window else { return }
        let start = Date()
        var frames: [(Double, CGImage)] = []
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { timer in
            let elapsed = Date().timeIntervalSince(start)
            if let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(panel.windowNumber),
                                                   [.boundsIgnoreFraming, .bestResolution]) {
                frames.append((elapsed, image))
            }
            guard elapsed > seconds else { return }
            timer.invalidate()
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for (i, (time, image)) in frames.enumerated() {
                let rep = NSBitmapImageRep(cgImage: image)
                let path = (dir as NSString).appendingPathComponent(String(format: "%03d-%04.0fms.png", i, time * 1000))
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            print("filmed \(frames.count) frames to \(dir)")
            exit(0)
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func makeTextArea(frame: NSRect, fontSize: CGFloat) -> NSScrollView {
        let scroll = NSScrollView(frame: frame)
        scroll.hasVerticalScroller = !still
        scroll.drawsBackground = false
        textView = PlaygroundTextView(frame: scroll.bounds)
        textView.autoresizingMask = [.width]
        textView.font = .systemFont(ofSize: fontSize)
        textView.textContainerInset = NSSize(width: 26, height: 30)
        scroll.documentView = textView
        return scroll
    }

    /// A wallpaper-like backdrop with a translucent document card, so the panel's material has
    /// something to show through.
    private func setUpStill() {
        let vertical = LumaSettings.layout == .vertical
        let size = NSSize(width: 820, height: vertical ? 440 : 330)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        let backdrop = NSHostingView(rootView: Backdrop())
        backdrop.frame = container.bounds
        backdrop.autoresizingMask = [.width, .height]
        container.addSubview(backdrop)
        window.contentView = container

        let card = NSVisualEffectView(frame: NSRect(x: 34, y: size.height - 52 - 128, width: size.width - 68, height: 128))
        card.material = .contentBackground
        card.blendingMode = .withinWindow
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 14
        card.layer?.masksToBounds = true
        let scroll = makeTextArea(frame: card.bounds, fontSize: 21)
        textView.drawsBackground = false
        card.addSubview(scroll)
        container.addSubview(card)
        textView.string = "好的设计，"
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        window.center()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private enum Step { case type(String), key(UInt16), shift, pause(Double), capture, phase(String), report, film(Double) }

    /// `--measure`: three rounds of the panel appearing, taking keys, moving its selection and
    /// going away, timed frame by frame (see FrameProbe).
    private static let measureScript: [Step] = (1...4).flatMap { round -> [Step] in [
        Step.phase("appear\(round)"), .type("n"), .pause(0.4),
        .phase("typing\(round)"), .type("ihao"), .pause(0.4),
        .phase("select\(round)"), .key(124), .pause(0.5), .key(124), .pause(0.5), .key(124), .pause(0.5), .key(123), .pause(0.5), .key(123), .pause(0.5), .key(123), .pause(0.5),
        .phase("dismiss\(round)"), .key(53), .pause(0.5),
        .phase("idle"), .pause(0.3), .type("shijie"), .pause(0.4),
        .phase("commit\(round)"), .key(49), .pause(0.9),
        .phase("idle"), .pause(0.3),
    ] } + [.report]

    private static let script: [Step] = [
        .type("nihao"), .pause(0.5), .key(49), .pause(0.4),
        .type("shijie"), .pause(0.4), .key(124), .pause(0.35), .key(124), .pause(0.35), .key(123), .pause(0.35), .key(123), .pause(0.5), .key(49), .pause(0.4),
        .type("jintiantianqizhenhao"), .pause(0.6), .type("="), .pause(0.7), .type("-"), .pause(0.6), .key(49), .pause(0.4),
        .type("woxiangzuoyigeshurufa"), .pause(0.6), .key(49), .pause(0.5),
        .shift, .pause(0.6), .type(" hello"), .pause(0.6), .shift, .pause(0.8),
    ]

    private static let stillScript: [Step] = [
        .type("jintiantianqizhenhao"), .pause(0.3), .key(LumaSettings.layout == .vertical ? 125 : 124), .pause(0.9), .capture,
    ]

    private func play(_ steps: [Step]) {
        guard let step = steps.first else { return }
        let rest = Array(steps.dropFirst())
        switch step {
        case .pause(let seconds):
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { self.play(rest) }
        case .capture:
            // screencapture -R wants top-left-origin coordinates.
            let f = window.frame
            let top = (NSScreen.screens.first?.frame.height ?? 0) - f.maxY
            FileHandle.standardError.write("CAPTURE \(Int(f.minX)),\(Int(top)),\(Int(f.width)),\(Int(f.height))\n".data(using: .utf8)!)
            if ProcessInfo.processInfo.environment["LUMA_DUMP_LAYERS"] != nil {
                CandidatePanel.shared.model.reveal = 0.5
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    FileHandle.standardError.write(("LAYERS\n" + FrameProbe.checkLayers() + "\n").data(using: .utf8)!)
                    exit(0)
                }
            }
            if ProcessInfo.processInfo.environment["LUMA_DUMP_LAYOUT"] != nil {
                let m = CandidatePanel.shared.model
                let cells = m.cellFrames.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value.integral)" }
                FileHandle.standardError.write("LAYOUT bar \(m.barSize) content \(m.contentSize) cells \(cells)\n".data(using: .utf8)!)
            }
        case .phase(let name):
            FrameProbe.shared.phase = name
            play(rest)
        case .film(let seconds):
            film(for: seconds)
            play(rest)
        case .report:
            FileHandle.standardError.write((FrameProbe.shared.report() + "\n").data(using: .utf8)!)
            exit(0)
        case .shift:
            send(type: .flagsChanged, flags: .shift, keyCode: 56)
            send(type: .flagsChanged, flags: [], keyCode: 56)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.play(rest) }
        case .key(let code):
            send(chars: "", keyCode: code)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.play(rest) }
        case .type(let text):
            guard let first = text.first else { play(rest); return }
            send(chars: String(first), keyCode: 0xffff)
            let remaining = String(text.dropFirst())
            DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 0.07...0.14)) {
                self.play(remaining.isEmpty ? rest : [.type(remaining)] + rest)
            }
        }
    }

    private func send(type: NSEvent.EventType = .keyDown, flags: NSEvent.ModifierFlags = [], chars: String = "", keyCode: UInt16) {
        if FrameProbe.enabled { FrameProbe.shared.noteKey() }
        guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil,
                                           characters: chars, charactersIgnoringModifiers: chars,
                                           isARepeat: false, keyCode: keyCode) else { return }
        if type == .flagsChanged { textView.flagsChanged(with: event) } else { textView.keyDown(with: event) }
    }
}

final class PlaygroundTextView: NSTextView, TextSink {
    private let engine = InputEngine()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        engine.sink = self
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        engine.sink = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func keyDown(with event: NSEvent) {
        if !engine.handle(event) { super.keyDown(with: event) }
    }

    override func flagsChanged(with event: NSEvent) {
        _ = engine.handle(event)
        super.flagsChanged(with: event)
    }

    override func resignFirstResponder() -> Bool {
        engine.commitPending()
        return super.resignFirstResponder()
    }

    func insert(_ text: String) {
        insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func setMarked(_ text: NSAttributedString, caret: Int) {
        setMarkedText(text, selectedRange: NSRange(location: caret, length: 0),
                      replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func caretRect() -> NSRect {
        let range = hasMarkedText() ? markedRange() : selectedRange()
        return firstRect(forCharacterRange: NSRange(location: range.location, length: 0), actualRange: nil)
    }

    func textBeforeCaret(_ count: Int) -> String? {
        let end = hasMarkedText() ? markedRange().location : selectedRange().location
        let text = (string as NSString).substring(to: min(end, (string as NSString).length))
        return text.isEmpty ? nil : String(text.suffix(count))
    }

    func markedAttributes() -> [NSAttributedString.Key: Any] {
        [.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: NSColor.controlAccentColor]
    }
}

import SwiftUI

private struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            Color(hex: dark ? 0x0A0A12 : 0xF3EEE8)
            blob(dark ? 0x3B2B70 : 0xFFD6BD, at: UnitPoint(x: 0.12, y: 0.0), size: 520)
            blob(dark ? 0x0D5361 : 0xC4E4FF, at: UnitPoint(x: 0.95, y: 1.0), size: 560)
            blob(dark ? 0x6D2A4D : 0xE6D2FF, at: UnitPoint(x: 0.75, y: 0.1), size: 420)
        }
        .ignoresSafeArea()
    }

    private func blob(_ hex: UInt32, at point: UnitPoint, size: CGFloat) -> some View {
        RadialGradient(colors: [Color(hex: hex), Color(hex: hex, opacity: 0)], center: point, startRadius: 0, endRadius: size)
    }
}

/// `--preview-lens`: a word taken from a short bar, frame by frame at 60 Hz: its drop of glass
/// swelling and bursting, the ripple running over the other words (see GlassDrop).
struct LensPreview: View {
    static let frames = [0, 2, 4, 6, 7, 8, 10, 12, 14, 17, 20, 24]
    static let words = ["天气", "天启", "田七", "田契", "田齐", "天"]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Self.frames, id: \.self) { frame in
                HStack(spacing: 8) {
                    Text("\(frame * 1000 / 60) ms").font(.system(size: 9).monospacedDigit()).frame(width: 40, alignment: .trailing)
                    row(time: Double(frame) / 60)
                }
            }
        }
        .padding(12)
        .background(Color(white: 0.55))
    }

    private static let cell = CGSize(width: 62, height: 32), inset: CGFloat = 6

    private func row(time: Double) -> some View {
        let drop = CommitDrop()
        drop.index = 0
        drop.time = time
        drop.origin = CGPoint(x: Self.inset + Self.cell.width / 2, y: Self.inset + Self.cell.height / 2)
        drop.reach = Double(Self.cell.width) * Double(Self.words.count - 1) + Double(Self.cell.width) / 2
        let reveal = 1 - CandidatePanel.FadeCurve.easeInOut.progress(min(1, max(0, time - GlassDrop.fadeDelay) / GlassDrop.fadeTime))
        return HStack(spacing: 0) {
            ForEach(Self.words.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(i + 1)").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                    Text(Self.words[i]).font(.system(size: 15))
                        .modifier(DropSwell(drop: drop, index: i, vertical: false))
                        .modifier(Magnify(lens: 0, index: i, vertical: false))
                }
                .frame(width: Self.cell.width, height: Self.cell.height)
                .modifier(GlassRipple(drop: drop, index: i))
            }
        }
        .foregroundStyle(Color.black)
        .padding(Self.inset)
        .background(alignment: .topLeading) {
            DropLight(drop: drop, index: 0) { level in
                RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.9 * level))
                    .frame(width: Self.cell.width, height: Self.cell.height)
            }
            .padding(Self.inset)
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.86).opacity(reveal)))
        .opacity(0.25 + 0.75 * reveal)
        .coordinateSpace(.named(PanelRoot.space))
    }
}
