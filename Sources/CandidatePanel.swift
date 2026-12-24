import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class PanelModel {
    enum Mode { case candidates, toast, status }

    var mode: Mode = .candidates
    var statusText = ""
    var glow = LumaSettings.glow
    var vertical = LumaSettings.layout == .vertical
    var showPinyin = LumaSettings.showPinyin
    var textSize = LumaSettings.textSize
    var glass = LumaSettings.glass
    var candidates: [RimeCandidateItem] = []
    var highlighted = 0
    var hovered: Int? = nil
    /// Bumped only when the selection moves within an unchanged list, so the highlight
    /// glides on arrow keys but tracks the text exactly while typing.
    var moveToken = 0
    /// Which way the selection last moved: 1 right/down, -1 left/up.
    var moveDirection: CGFloat = 1
    var pageNo = 0
    var pageDirection: CGFloat = 1
    var hasPrev = false
    var hasNext = false
    var header = PinyinHeader()
    /// AI assist is waiting on the model for this input.
    var aiPending = false
    /// Where the AI lane begins among `candidates`: the model's words at the end of the bar,
    /// taken with Tab. nil when there are none.
    var laneStart: Int?
    /// The lane didn't fit before the screen's edge: just its spark shows, Tab still takes it.
    var laneCompact = false
    var laneWidth: CGFloat = 0
    /// AI assist is thinking, with nothing from it on the bar yet.
    var thinking: Bool { aiPending && laneStart == nil }
    /// What says so among the page arrows. (A cat that's always there says it where it is, and
    /// the pinyin line has a spark of its own.)
    enum ThinkingMark { case none, cat, spark }
    var thinkingMark: ThinkingMark {
        guard thinking else { return .none }
        switch cat {
        case .always: return .none
        case .thinking: return .cat
        case .off: return showPinyin ? .none : .spark
        }
    }
    /// What VoiceOver says for entry `index`: its number and word.
    func spoken(_ index: Int) -> String {
        guard candidates.indices.contains(index) else { return "" }
        let item = candidates[index]
        return [item.label, item.text, item.ai ? "AI" : ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
    var toastChinese = true
    var visible = false
    /// The window has settled on screen, so the content may animate. Until then every change lands
    /// at once: an animation begun as the window is ordered in can leave SwiftUI waiting on a frame
    /// that never comes, and the panel stays up with nothing drawn until it is ordered in again.
    var live = false
    /// How far in the panel has come, 0 to 1: it rises a little and settles as it fades in. Set
    /// frame by frame with `reveal`, never by a SwiftUI animation, so even a panel that gets no
    /// animation frames is drawn (just a touch small). Held at 1 under Reduce Motion.
    var entry: CGFloat = 1
    /// How much of the panel shows, 0 to 1: its fade. The window itself stays fully opaque while
    /// it's up. Faded as a whole, the window is drawn offscreen and the glass, its tone and the
    /// ink, which all blend with the page behind, find nothing there to blend with: on a light
    /// page the panel came up as a grey, shadow-like box before the glass, and went the same way.
    /// Faded here instead, layer by layer, everything keeps meeting the page as it fades.
    var reveal: CGFloat = 1
    var flipped = false
    var contentSize: CGSize = .zero {
        didSet { if contentSize != oldValue { onResize?() } }
    }
    @ObservationIgnored var onResize: (() -> Void)?
    var barSize: CGSize = .zero
    var barGrowing = false
    var reduceMotion = false
    /// Characters of the first candidate that the last key set right (more of the sentence made
    /// the sentence maker reread what came before), with what each was before, and how far the
    /// change has come, 0 to 1.
    var revised: [Int: Character] = [:]
    var reviseProgress: CGFloat = 1
    /// When the cat shows, and how far it has peeked up, 0 to 1.
    var cat = LumaSettings.cat
    var catRise: CGFloat = 0
    /// Where each cell is on the window's canvas (top left at zero), for a landing to start from.
    /// Not observed: it is read only when a word is committed.
    @ObservationIgnored var cellFrames: [Int: CGRect] = [:]
    @ObservationIgnored var onSelect: ((Int) -> Void)?
    @ObservationIgnored var onPage: ((Int) -> Void)?
    /// Where the pointer was when the candidates last changed. The words shift under a pointer
    /// left resting there (hidden while typing), and that's no reason to light one up: hover
    /// counts only once the mouse has moved.
    @ObservationIgnored var pointerAtUpdate: NSPoint = .zero
}

/// A borderless, non-activating panel that floats next to the text caret.
///
/// The window is a fixed, oversized transparent canvas; the SwiftUI content inside it animates its
/// own size, so width changes and the highlight glide smoothly instead of the window snapping.
@MainActor
final class CandidatePanel {
    static let shared = CandidatePanel()
    static let margin: CGFloat = 44
    /// Keeps the panel off the screen while tests type (see InlineCheck).
    static var silent = false

    let model = PanelModel()
    private let window: NSPanel
    private var canvas: NSSize
    private var hideWork: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    private var glideWork: DispatchWorkItem?
    private var returnWork: DispatchWorkItem?
    private var liveWork: DispatchWorkItem?
    /// Steps the fade, a correction coming into focus and the cat, one step
    /// to each frame the display shows (see FrameClock).
    private lazy var clock = FrameClock(view: window.contentView!)
    /// Brings an animation to its end if the display never steps it (a window the system is slow
    /// to show), so nothing is left part way, by track name.
    private var safeties: [String: DispatchWorkItem] = [:]
    private var drawnCheck: DispatchWorkItem?
    /// The first candidate as last shown, and the keys it was shown for, to tell when a key has
    /// set right characters already on screen.
    private var lastHero: (input: String, text: String)?
    /// When the panel last went down: back within moments, the cat is already up.
    private var lastDismissed = Date.distantPast
    /// The light of a committed word, on its way into the text (a window of its own).
    private let lander = Lander()

    /// The engine whose candidates are up. Every text field and app has its own engine but they
    /// share this panel; only the one showing candidates may take them down, so a field being left
    /// or a client activated in the background can't hide what's being typed elsewhere.
    private weak var owner: AnyObject?
    /// The owner wants its candidates on screen: shown and not hidden since.
    private var wanted = false
    private var lastCaret = NSRect.zero
    /// Where the bar's left edge was put for the word being typed, and the caret it was put by.
    /// While the word goes on it stays there, moving only left, and only when the candidates
    /// themselves would run off the screen; the AI lane never moves it.
    private var anchor: (caretX: CGFloat, x: CGFloat)?
    private var laneTexts: [String] = []
    /// When the window was last ordered in, so a fresh window gets time to report it's on screen.
    private var orderedIn = Date.distantPast

    /// The window's content view, for FrameProbe's layer check.
    var contentView: NSView? { window.contentView }

    private static func canvasSize(vertical: Bool, textSize: LumaTextSize) -> NSSize {
        let base = vertical ? NSSize(width: 520, height: 480) : NSSize(width: 1280, height: 196)
        return NSSize(width: ceil(base.width * textSize.scale), height: ceil(base.height * textSize.scale))
    }

    private init() {
        canvas = Self.canvasSize(vertical: model.vertical, textSize: model.textSize)
        window = NSPanel(contentRect: NSRect(origin: .zero, size: canvas),
                         styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // Above full-screen apps, like Squirrel. (Don't set isFloatingPanel: it resets the level.)
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        // Not sticky: an ordered-out window comes back on whichever Space is active, so the panel
        // appears on the desktop being typed in. A sticky window can stay tied to the Spaces that
        // existed when it was created.
        window.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true

        let host = NSHostingView(rootView: PanelRoot(model: model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: canvas)
        window.contentView = host
        model.onResize = { [weak self] in self?.contentResized() }

        // A two-finger swipe or the scroll wheel over the bar turns its pages.
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.scrolled(event) == true } ? nil : event
        }

        // Switching desktops takes the panel down at once, so it never lingers on the old one.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        }
    }

    /// How far the current trackpad gesture has gone toward the next page turn.
    private var scrollTravel: CGFloat = 0

    /// Pages by the scroll over the bar, the way content scrolls: up or left (fingers moving up
    /// or left, with natural scrolling) for the next page. A trackpad turns a page every so far
    /// along a gesture, not on the glide after the fingers lift; a wheel turns one per notch.
    /// Returns whether the scroll was the bar's.
    private func scrolled(_ event: NSEvent) -> Bool {
        guard event.window === window, model.mode == .candidates, model.visible, wanted else { return false }
        guard event.momentumPhase.isEmpty else { return true }
        if event.phase == .began || event.phase == .mayBegin { scrollTravel = 0 }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        let delta = abs(dx) > abs(dy) ? dx : dy
        guard delta != 0 else { return true }
        let step: Int
        if event.hasPreciseScrollingDeltas {
            scrollTravel += delta
            guard abs(scrollTravel) >= 40 else { return true }
            step = scrollTravel < 0 ? 1 : -1
            scrollTravel = 0
        } else {
            step = delta < 0 ? 1 : -1
        }
        if step > 0 ? model.hasNext : model.hasPrev { model.onPage?(step) }
        return true
    }

    private func updateCanvasSize() {
        let next = Self.canvasSize(vertical: model.vertical, textSize: model.textSize)
        guard canvas != next else { return }
        canvas = next
        var frame = window.frame
        frame.size = next
        window.setFrame(frame, display: false)
        window.contentView?.frame = NSRect(origin: .zero, size: next)
        model.barSize = .zero
        model.contentSize = .zero
    }

    private func dropFromScreen() {
        hideWork?.cancel()
        toastWork?.cancel()
        glideWork?.cancel()
        returnWork?.cancel()
        liveWork?.cancel()
        endTrack("fade")
        stopRevise()
        lander.stop()
        model.visible = false
        model.live = false
        model.hovered = nil
        lastDismissed = Date()
        window.orderOut(nil)
        window.alphaValue = 0
        setReveal(0)
        restCat()
    }

    /// A desktop switch (or a full-screen app coming or going) mid-word used to leave the panel down
    /// until the next key. Bring the candidates back on the new desktop once the switch settles,
    /// unless the input ended meanwhile.
    private func spaceChanged() {
        let composing = wanted && model.mode == .candidates && !model.candidates.isEmpty
        LumaSettings.debugLog("panel: desktop changed\(composing ? ", candidates up: bringing them back" : "")")
        dropFromScreen()
        guard composing else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.wanted, !self.model.visible else { return }
            self.present(near: self.lastCaret)
        }
        returnWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func setGlow(_ glow: LumaGlow) {
        LumaSettings.glow = glow
        model.glow = glow
    }

    func setLayout(_ layout: LumaLayout) {
        LumaSettings.layout = layout
        model.vertical = layout == .vertical
        anchor = nil
        updateCanvasSize()
        if wanted && model.visible { place(near: lastCaret) }
    }

    func setShowPinyin(_ show: Bool) {
        LumaSettings.showPinyin = show
        model.showPinyin = show
    }

    func setGlass(_ glass: LumaGlass) {
        LumaSettings.glass = glass
        model.glass = glass
    }

    func setTextSize(_ size: LumaTextSize) {
        LumaSettings.textSize = size
        model.textSize = size
        anchor = nil
        updateCanvasSize()
        if wanted && model.visible { place(near: lastCaret) }
    }

    func setCat(_ cat: LumaCat) {
        LumaSettings.cat = cat
        model.cat = cat
        endTrack("cat")
        model.catRise = cat == .always ? 1 : 0
        catUp = false
    }

    /// A word went into the text: the light under it flies from the bar to where the text landed,
    /// and plays its flourish if it carries a feeling. `pick` is the panel entry it was picked
    /// from, if not the highlighted one (a number key, a click); `caret` is the caret after it.
    func land(_ text: String, pick: Int?, at caret: NSRect, for owner: AnyObject) {
        flown = nil
        let index = pick ?? model.highlighted
        guard self.owner === owner, model.mode == .candidates, model.visible, window.isVisible, !model.reduceMotion,
              text.unicodeScalars.contains(where: { !$0.isASCII }),
              let cell = model.cellFrames[index], model.candidates.indices.contains(index) else { return }
        let mood = LumaSettings.moments ? Mood.of(text).flatMap { MomentMemory.mayPlay($0) ? $0 : nil } : nil
        // With the light off, a flourish still plays; with neither, nothing does.
        guard LumaSettings.landingLight || mood != nil else { return }
        let frame = window.frame
        let from = CGRect(x: frame.minX + cell.minX, y: frame.maxY - cell.maxY, width: cell.width, height: cell.height)
        let estimate = plausible(lastCaret)
            ? NSRect(x: lastCaret.minX + CGFloat(text.count) * max(12, lastCaret.height * 0.82), y: lastCaret.minY,
                     width: 1, height: lastCaret.height)
            : nil
        var target = caret
        if !plausible(target) || abs(target.minX - lastCaret.minX) < 0.5 {
            guard let estimate else { return }
            target = estimate
        } else if let estimate, abs(target.midY - lastCaret.midY) < max(4, target.height / 2),
                  target.minX - lastCaret.minX < (estimate.minX - lastCaret.minX) * 0.7 {
            target = estimate
        }
        let sameLine = plausible(lastCaret) && abs(lastCaret.midY - target.midY) < max(4, target.height / 2)
            && target.minX > lastCaret.minX
        let isDark = window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let color: Color = {
            switch model.glow {
            case .flow:
                return Spectrum.color(at: Date().timeIntervalSinceReferenceDate / Spectrum.period, lightness: 0.72, chroma: 0.17)
            case .soft:
                return isDark ? Color(hex: 0x9BC4FF) : Color(hex: 0xF5B82E)
            case .off:
                return LumenStyle.accent
            }
        }()
        let id = lander.fly(from: from, to: CGPoint(x: target.minX, y: target.midY), caretHeight: min(max(target.height, 14), 40),
                            textStart: sameLine ? lastCaret.minX : nil, color: color, mood: mood, flies: LumaSettings.landingLight)
        flown = (id, ObjectIdentifier(owner), plausible(lastCaret) ? lastCaret : nil, plausible(caret) ? caret.minX : nil, CACurrentMediaTime())
        LumaSettings.debugLog("land: \(text.count) chars from x \(Int(lastCaret.minX)), caret said x \(Int(caret.minX)) y \(Int(caret.midY))"
                              + ", estimate x \(estimate.map { Int($0.minX) } ?? -1) → heading x \(Int(target.minX))")
    }

    private var flown: (id: Double, owner: ObjectIdentifier, start: NSRect?, said: CGFloat?, at: Double)?

    func refineLanding(for owner: AnyObject, caret: () -> NSRect) {
        guard let f = flown, f.owner == ObjectIdentifier(owner), self.owner === owner else { return }
        let elapsed = CACurrentMediaTime() - f.at
        guard elapsed < 0.5 else { return }
        let now = caret()
        guard plausible(now) else { return }
        if let start = f.start {
            guard abs(now.midY - start.midY) < max(4, start.height / 2), now.minX > start.minX + 0.5 else { return }
        }
        if let said = f.said, abs(now.minX - said) < 0.5, elapsed < 0.25 { return }
        LumaSettings.debugLog(String(format: "land: caret at %.2fs x %d", CACurrentMediaTime() - f.at, Int(now.minX)))
        lander.retarget(f.id, to: CGPoint(x: now.minX, y: now.midY))
    }

    func show(_ st: RimeState, pending: Bool = false, lane: Int? = nil, near caret: NSRect, for owner: AnyObject,
              onSelect: @escaping (Int) -> Void, onPage: @escaping (Int) -> Void = { _ in }) {
        hideWork?.cancel()
        toastWork?.cancel()
        glideWork?.cancel()
        returnWork?.cancel()
        let continuing = wanted && self.owner === owner
        let caret = !plausible(caret) && continuing && plausible(lastCaret) ? lastCaret : caret
        if !continuing { anchor = nil }
        self.owner = owner
        wanted = true
        lastCaret = caret
        model.onSelect = onSelect
        model.onPage = onPage
        model.pointerAtUpdate = NSEvent.mouseLocation
        if st.pageNo != model.pageNo {
            model.pageDirection = st.pageNo > model.pageNo ? 1 : -1
            model.hovered = nil
        } else if st.candidates == model.candidates, st.highlighted != model.highlighted, model.visible {
            model.moveDirection = st.highlighted > model.highlighted ? 1 : -1
            model.moveToken &+= 1
        } else if st.candidates != model.candidates {
            model.hovered = nil
        }
        noteRevision(st, continuing: continuing)
        model.mode = .candidates
        model.candidates = st.candidates
        model.highlighted = st.highlighted
        model.pageNo = st.pageNo
        model.hasPrev = st.pageNo > 0
        model.hasNext = !st.isLastPage
        model.aiPending = pending
        let texts = lane.map { st.candidates[$0...].map(\.text) } ?? []
        if texts != laneTexts {
            laneTexts = texts
            model.laneCompact = false
            if lane == nil { model.laneWidth = 0 }
        }
        model.laneStart = lane
        followThinking()
        let selected = st.candidates.indices.contains(st.highlighted) ? st.candidates[st.highlighted] : nil
        model.header = PinyinHeader.make(preedit: st.preedit, candidate: selected?.text ?? "",
                                         corrected: selected?.corrected)
        present(near: caret)
        narrate()
    }

    private var narrateWork: DispatchWorkItem?
    private var narrated = ""

    /// Tells VoiceOver which word Space would take: at once as the selection moves, and after a
    /// breath while typing, so each key doesn't cut the last word short.
    private func narrate() {
        narrateWork?.cancel()
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        let words = model.spoken(model.highlighted)
        guard words != narrated, !words.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.narrated = words
            self?.say(words)
        }
        narrateWork = work
        let moved = model.moveToken != narratedMove
        narratedMove = model.moveToken
        DispatchQueue.main.asyncAfter(deadline: .now() + (moved ? 0 : 0.35), execute: work)
    }

    private var narratedMove = 0

    private func say(_ words: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Takes the candidates down, if `owner` is the engine that put them up.
    func hide(for owner: AnyObject) {
        guard model.mode == .candidates else { return }
        guard self.owner == nil || self.owner === owner else {
            LumaSettings.debugLog("panel: hide from another engine ignored")
            return
        }
        wanted = false
        anchor = nil
        returnWork?.cancel()
        narrateWork?.cancel()
        narrated = ""
        dismiss()
    }

    /// The mode (中 or A) last shown on screen, by the switch or by focusing a field.
    private var shownChinese: Bool?
    private var focusWork: DispatchWorkItem?

    /// A text field came into focus in `chinese` mode. When that's not the mode last on screen,
    /// the switch shows at its caret, once the app has put the caret there.
    func focused(chinese: Bool, for owner: AnyObject, caret: @escaping () -> NSRect) {
        focusWork?.cancel()
        guard let shown = shownChinese else { return shownChinese = chinese }
        guard shown != chinese else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !(self.wanted && self.owner !== owner) else { return }
            let rect = caret()
            // No caret to show it at (a field that won't say where it is): not at the mouse.
            guard self.plausible(rect) else { return }
            self.toast(chinese: chinese, near: rect)
        }
        focusWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// Briefly shows the 中 / A switch at the caret, the lens gliding over to the new mode.
    func toast(chinese: Bool, near caret: NSRect) {
        shownChinese = chinese
        if model.mode == .candidates && model.visible { return }
        hideWork?.cancel()
        toastWork?.cancel()
        glideWork?.cancel()
        model.mode = .toast
        model.toastChinese = model.reduceMotion ? chinese : !chinese
        model.visible = false
        present(near: caret)
        say(chinese ? L10n.t("toast.chinese", fallback: "中文") : L10n.t("toast.english", fallback: "英文"))
        if !model.reduceMotion {
            let glide = DispatchWorkItem { [weak self] in
                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { self?.model.toastChinese = chinese }
            }
            glideWork = glide
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleTime + 0.06, execute: glide)
        }
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    /// Briefly shows a calm status pill (e.g. while dictionaries are deploying on first launch).
    func status(_ text: String, near caret: NSRect) {
        if model.mode == .candidates && model.visible { return }
        hideWork?.cancel()
        toastWork?.cancel()
        glideWork?.cancel()
        model.mode = .status
        model.statusText = text
        model.visible = false
        present(near: caret)
        say(text)
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    private func present(near caret: NSRect) {
        guard !Self.silent else { return }
        model.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let target = screen(for: caret)
        if window.isVisible {
            let otherDesktop = !window.isOnActiveSpace
            let otherDisplay = window.screen != nil && target != nil && window.screen != target
            let unseen = Date().timeIntervalSince(orderedIn) > 0.4 && !window.occlusionState.contains(.visible)
            if otherDesktop || otherDisplay || unseen {
                LumaSettings.debugLog("panel: up but not on screen (desktop \(otherDesktop), display \(otherDisplay), unseen \(unseen)): ordering in again")
                dropFromScreen()
            }
        }
        place(near: caret)
        LumaSettings.debugLog("panel: at caret \(caret.integral) → window \(window.frame.origin), display \(target?.frame ?? .zero)"
                              + "\(plausible(caret) ? "" : " (caret unusable: by the mouse)"), up \(window.isVisible), seen \(window.occlusionState.contains(.visible))")
        if LumaSettings.debugging { checkDrawn(after: 0.35) }
        guard !model.visible || !window.isVisible else { return }
        let fresh = !window.isVisible
        if fresh {
            window.alphaValue = 0
            setReveal(0)
        }
        window.orderFrontRegardless()
        orderedIn = Date()
        if model.mode == .candidates { peekCat() }
        model.visible = true
        fade(to: 1, over: Self.entryTime, showingWindow: fresh)
        settle()
    }

    private static let entryTime = 0.2
    /// Going away: a little longer than it was (0.12 s, easing in), easing out, so its last
    /// frames thin out instead of dropping a third of the panel each.
    private static let exitTime = 0.16
    private static let settleTime = 0.22

    private func settle(tries: Int = 0) {
        liveWork?.cancel()
        guard !model.live else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.visible, self.window.isVisible else { return }
            if self.window.occlusionState.contains(.visible) {
                self.model.live = true
            } else if tries < 10 {
                self.settle(tries: tries + 1)
            } else {
                LumaSettings.debugLog("panel: up but never reported seen: left without animation")
            }
        }
        liveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (tries == 0 ? Self.settleTime : 0.1), execute: work)
    }

    /// Fades the panel (and its rise into place with it) to `target`, easing out either way: quick
    /// to answer, gentle to land. With `showingWindow`, the window, just ordered in, comes up at
    /// full opacity on the first frame with the panel in it still clear, and the fade starts on
    /// the next. Each frame shown moves it on by at most a frame and a bit: a frame the main
    /// thread missed (committing a word, say) makes the fade a touch longer rather than making it
    /// jump. Faded out, the window goes.
    private func fade(to target: CGFloat, over duration: TimeInterval, showingWindow: Bool = false) {
        endTrack("fade")
        let from = showingWindow ? 0 : model.reveal
        guard showingWindow || (duration > 0 && from != target) else { return land(target) }
        var windowUp = !showingWindow
        var last = 0.0, progress = 0.0
        track("fade", lasting: duration + 0.1, finish: { [weak self] in self?.land(target) }) { [weak self] elapsed in
            guard let self else { return false }
            let frame = elapsed - last
            last = elapsed
            if !windowUp {
                self.window.alphaValue = 1
                windowUp = true
                return true
            }
            progress += min(frame, 1.25 / 60)
            let t = duration > 0 ? min(1, progress / duration) : 1
            guard t < 1 else {
                self.land(target)
                return false
            }
            self.setReveal(from + (target - from) * (1 - (1 - t) * (1 - t)))
            return true
        }
    }

    private func setReveal(_ reveal: CGFloat) {
        model.reveal = reveal
        model.entry = model.reduceMotion ? 1 : reveal
    }

    /// The fade's end: all the way in, or out and the window gone.
    private func land(_ reveal: CGFloat) {
        setReveal(reveal)
        if reveal > 0 {
            window.alphaValue = 1
        } else if !model.visible {
            window.alphaValue = 0
            window.orderOut(nil)
            model.live = false
            restCat()
        }
    }

    /// Runs `step` on the frame clock as track `name`, making sure `finish` runs if the display
    /// hasn't stepped it to its end a moment after it should have.
    private func track(_ name: String, lasting: TimeInterval, finish: @escaping () -> Void,
                       step: @escaping (Double) -> Bool) {
        safeties[name]?.cancel()
        let safety = DispatchWorkItem { [weak self] in
            guard let self, self.clock.isRunning(name) else { return }
            self.clock.stop(name)
            finish()
        }
        safeties[name] = safety
        DispatchQueue.main.asyncAfter(deadline: .now() + lasting + 0.3, execute: safety)
        clock.run(name, step: step)
    }

    private func endTrack(_ name: String) {
        clock.stop(name)
        safeties.removeValue(forKey: name)?.cancel()
    }

    private func noteRevision(_ st: RimeState, continuing: Bool) {
        let hero = st.pageNo == 0 ? st.candidates.first?.text : nil
        let last = continuing ? lastHero : nil
        lastHero = hero.map { (st.input, $0) }
        guard let hero, let last, model.live, !model.reduceMotion else { return stopRevise() }
        let old = Array(last.text), new = Array(hero)
        if st.input.count > last.input.count, st.input.hasPrefix(last.input), old != new {
            let settled = min(new.count > old.count ? old.count : old.count - 1, new.count)
            let changed = (0..<max(0, settled)).filter { old[$0] != new[$0] }
            if !changed.isEmpty, changed.count <= max(1, min(3, old.count / 2)), changed.allSatisfy({ new[$0].isHan }) {
                model.revised = Dictionary(uniqueKeysWithValues: changed.map { ($0, old[$0]) })
                return startRevise()
            }
        }
        let still = model.revised.filter { i, _ in i < new.count && i < old.count && new[i] == old[i] }
        if still.isEmpty { stopRevise() } else { model.revised = still }
    }

    private func startRevise() {
        model.reviseProgress = 0
        track("revise", lasting: 0.65, finish: { [weak self] in self?.stopRevise() }) { [weak self] elapsed in
            guard let self else { return false }
            let t = elapsed / 0.65
            guard t < 1 else {
                self.stopRevise()
                return false
            }
            self.model.reviseProgress = t
            return true
        }
    }

    private func stopRevise() {
        endTrack("revise")
        if !model.revised.isEmpty { model.revised = [:] }
        model.reviseProgress = 1
    }

    /// The panel has just come up: a cat that's always there peeks up a moment after it, unless it
    /// was there a moment ago; one that only thinks starts out of sight.
    private func peekCat() {
        guard model.cat == .always else {
            if !catUp {
                endTrack("cat")
                model.catRise = 0
            }
            return
        }
        endTrack("cat")
        guard !model.reduceMotion, Date().timeIntervalSince(lastDismissed) > 6 else {
            model.catRise = 1
            return
        }
        model.catRise = 0
        raiseCat(after: 0.28)
    }

    /// The cat that comes up to think is up, or on its way.
    private var catUp = false

    /// Brings it up when AI assist starts thinking, and down again when it's done.
    private func followThinking() {
        guard model.cat == .thinking, model.thinking != catUp else { return }
        catUp = model.thinking
        endTrack("cat")
        if model.reduceMotion {
            model.catRise = catUp ? 1 : 0
        } else if catUp {
            raiseCat()
        } else {
            let from = model.catRise
            track("cat", lasting: 0.16, finish: { [weak self] in self?.model.catRise = 0 }) { [weak self] elapsed in
                guard let self else { return false }
                let t = min(1, elapsed / 0.16)
                self.model.catRise = from * (1 - t * t)
                return t < 1
            }
        }
    }

    /// The panel is gone: a cat that was thinking goes with it, so it isn't still up, ducking away,
    /// when the panel next appears.
    private func restCat() {
        guard model.cat == .thinking else { return }
        endTrack("cat")
        catUp = false
        model.catRise = 0
    }

    /// Up over the edge, a little past its height, and settled.
    private func raiseCat(after delay: Double = 0) {
        let from = model.catRise
        track("cat", lasting: delay + 0.42, finish: { [weak self] in self?.model.catRise = 1 }) { [weak self] elapsed in
            guard let self else { return false }
            let t = (elapsed - delay) / 0.42
            guard t > 0 else { return true }
            guard t < 1 else {
                self.model.catRise = 1
                return false
            }
            let c = 1.9, u = t - 1
            self.model.catRise = from + (1 - from) * (1 + (c + 1) * u * u * u + c * u * u)
            return true
        }
    }

    private func checkDrawn(after delay: TimeInterval, again: Bool = false) {
        drawnCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.visible, self.window.isVisible else { return }
            guard let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(self.window.windowNumber),
                                                      [.boundsIgnoreFraming, .nominalResolution]),
                  let data = image.dataProvider?.data, let pixels = CFDataGetBytePtr(data) else {
                return LumaSettings.debugLog("panel: drawn? (no capture)")
            }
            var opaque = 0
            let row = image.bytesPerRow, step = image.bitsPerPixel / 8
            for y in stride(from: 0, to: image.height, by: 3) {
                for x in stride(from: 0, to: image.width, by: 3) where pixels[y * row + x * step + 3] > 40 { opaque += 1 }
            }
            guard opaque <= 20 else { return LumaSettings.debugLog("panel: drawn (\(opaque))\(again ? " on a second look" : "")") }
            LumaSettings.debugLog("panel: \(again ? "still " : "")NOTHING DRAWN while up (\(opaque)), alpha \(self.window.alphaValue), "
                                  + "live \(self.model.live), seen \(self.window.occlusionState.contains(.visible)), "
                                  + String(format: "%.2fs after ordering in", Date().timeIntervalSince(self.orderedIn)))
            if !again { self.checkDrawn(after: 0.3, again: true) }
        }
        drawnCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func dismiss() {
        guard model.visible || window.isVisible else { return }
        liveWork?.cancel()
        stopRevise()
        model.visible = false
        model.live = false
        model.hovered = nil
        lastDismissed = Date()
        fade(to: 0, over: Self.exitTime)  // which takes the window down at its end
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.model.visible, self.window.isVisible else { return }
            self.land(0)
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.exitTime + 0.3, execute: work)
    }

    private func plausible(_ caret: NSRect) -> Bool {
        caret.origin != .zero && NSScreen.screens.contains { $0.frame.insetBy(dx: -2, dy: -2).contains(caret.origin) }
    }

    private func caretOrMouse(_ caret: NSRect) -> NSRect {
        guard !plausible(caret) else { return caret }
        let mouse = NSEvent.mouseLocation
        return NSRect(x: mouse.x, y: mouse.y - 18, width: 0, height: 18)
    }

    private func screen(for caret: NSRect) -> NSScreen? {
        let rect = caretOrMouse(caret)
        return NSScreen.screens.first { $0.frame.contains(rect.origin) } ?? NSScreen.main
    }

    private func contentResized() {
        guard model.mode == .candidates, wanted, let visible = window.screen?.visibleFrame else { return }
        let right = window.frame.minX + Self.margin + model.contentSize.width
        if right > visible.maxX - 2 {
            if !model.vertical && model.laneStart != nil && !model.laneCompact {
                model.laneCompact = true
            } else {
                place(near: lastCaret)
            }
            return
        }
        // In vertical mode, also re-check vertical flip if the card grew taller than expected.
        if model.vertical && !model.flipped {
            let bottom = window.frame.maxY - Self.margin - model.contentSize.height
            if bottom < visible.minY { place(near: lastCaret) }
        }
    }

    private func place(near caret: NSRect) {
        let rect = caretOrMouse(caret)
        guard let visible = screen(for: caret)?.visibleFrame else { return }

        let fallback = model.vertical ? CGSize(width: 210, height: 260) : CGSize(width: 420, height: 70)
        let measured = model.contentSize == .zero ? fallback : model.contentSize
        let defaultBarHeight: CGFloat = model.vertical
            ? CGFloat(max(model.candidates.count, 5)) * 32 + (model.showPinyin ? 48 : 34)
            : (model.showPinyin ? 62 : 46)
        let barHeight = model.barSize.height > 0 ? model.barSize.height : defaultBarHeight * model.textSize.scale
        let size = model.mode == .candidates ? CGSize(width: max(measured.width, model.vertical ? 176 : 200), height: barHeight) : measured
        let gap: CGFloat = 6
        let margin = Self.margin

        var x = rect.minX - 12
        if model.mode == .candidates, let anchor, abs(anchor.caretX - rect.minX) < 1 { x = anchor.x }
        let lane = !model.vertical && model.laneStart != nil && !model.laneCompact ? model.laneWidth : 0
        x = min(x, visible.maxX - (size.width - lane) - 4)
        x = max(x, visible.minX + 4)
        if model.mode == .candidates { anchor = (rect.minX, x) }

        let fitsBelow = rect.minY - gap - size.height >= visible.minY
        model.flipped = !fitsBelow
        let y = fitsBelow
            ? rect.minY - gap + margin - canvas.height
            : rect.maxY + gap - margin
        window.setFrameOrigin(NSPoint(x: x - margin, y: y))
    }
}
