import AppKit

/// Where the engine writes text: an IMK client in production, an NSTextView in the playground.
@MainActor
protocol TextSink: AnyObject {
    func insert(_ text: String)
    func setMarked(_ text: NSAttributedString, caret: Int)
    func caretRect() -> NSRect
    /// The caret as a word is about to begin, before anything is put in the line.
    func wordBegins() -> NSRect
    func markedAttributes() -> [NSAttributedString.Key: Any]
    /// Up to `count` characters just before the caret (or the text being composed), read from
    /// the document; nil when the app doesn't share it.
    func textBeforeCaret(_ count: Int) -> String?
    /// For 描红 (see InlineComposer): where the text being composed stands, as the field tells it.
    func inlineAnswers(_ text: String, start: NSRect?, window: NSRect?) -> InlineAnswers
    /// The window the field is in, given a point in it, and where that window is later on.
    func pageWindow(at point: CGPoint) -> PageWindow?
    func pageFrame(of id: CGWindowID) -> NSRect?
    /// What comes after the caret.
    func following() -> InlineFollowing
    /// Where the next line of writing stands below the caret's, when the field tells it.
    func nextLine() -> NSRect?
    /// The size of the type at the caret, when the field tells it.
    func fontSize() -> CGFloat?
    /// How far past its answers the last character may reach.
    var slack: CGFloat { get }
    /// It draws a line of its own under text being composed.
    var underlines: Bool { get }
    /// Attributes that leave the composed text as plain as the rest.
    func plainAttributes() -> [NSAttributedString.Key: Any]
    /// All it answers, in numbers, for the log.
    func inventory(length: Int) -> String
}

/// A sink that can't be asked anything gets the candidate bar.
extension TextSink {
    func wordBegins() -> NSRect { caretRect() }
    func inlineAnswers(_ text: String, start: NSRect?, window: NSRect?) -> InlineAnswers { InlineAnswers() }
    func pageWindow(at point: CGPoint) -> PageWindow? { PageWindow.at(point) }
    func pageFrame(of id: CGWindowID) -> NSRect? { PageWindow.frame(of: id) }
    func following() -> InlineFollowing { .unknown }
    func nextLine() -> NSRect? { nil }
    func fontSize() -> CGFloat? { nil }
    var slack: CGFloat { 0 }
    var underlines: Bool { false }
    func plainAttributes() -> [NSAttributedString.Key: Any] { markedAttributes() }
    func inventory(length: Int) -> String { "" }
}

/// Per-client input logic: feeds keys to a Rime session and reflects the result in the sink and panel.
@MainActor
final class InputEngine {
    weak var sink: TextSink? {
        // Another text field: whatever Luma knew about the text before the caret is gone.
        didSet { if sink !== oldValue { context.reset() } }
    }

    /// Bundle identifier of the active client app, used for per-app AI privacy exclusions.
    var clientBundleID: String?

    private var session: RimeSessionId = 0
    private var lastFlags: NSEvent.ModifierFlags = []
    private var hasMarked = false
    private var lastAscii: Bool?
    private var resetObserver: NSObjectProtocol?
    private var settingsObserver: NSObjectProtocol?
    /// Settings the session carries changed since they were last applied.
    private var optionsStale = true
    private var lastDeployingNotice = Date.distantPast

    /// Luma's own record of the text before the caret, for apps that don't share theirs.
    private var context = TypingContext()
    /// The text before the caret as the current input began, from the document or Luma's record.
    private var compositionContext: String?

    /// Where the word being typed is shown. Decided afresh for each word: 描红 if it's chosen and the
    /// field can carry it, else the candidate bar.
    private(set) var face = LumaStyle.bar
    private lazy var inline: InlineComposer = {
        let composer = InlineComposer()
        composer.refused = { [weak self] why in self?.fallBack(why) }
        composer.restated = { [weak self] in self?.restate(.choose) }
        return composer
    }()
    /// What the last key did, for 描红's sense of whether the hand is writing or choosing.
    private var cause = InlineComposer.Cause.type
    private var lastInput = ""

    init() {
        resetObserver = NotificationCenter.default.addObserver(
            forName: Rime.willResetNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleRimeReset() }
        }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: LumaSettings.didChangeNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.optionsStale = true }
        }
    }

    deinit {
        for observer in [resetObserver, settingsObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func handleRimeReset() {
        assistTask?.cancel()
        assistPinyin = nil
        suggestions = nil
        assistPending = false
        if hasMarked {
            sink?.setMarked(NSAttributedString(string: ""), caret: 0)
            hasMarked = false
        }
        session = 0
        entries = []
        laneStart = 0
        arranged = false
        aiHighlight = nil
        endInline()
        CandidatePanel.shared.hide(for: self)
    }

    func close() {
        endInline()
        if session != 0 { Rime.shared.destroy(session) }
        session = 0
        assistTask?.cancel()
        for observer in [resetObserver, settingsObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(observer)
        }
        resetObserver = nil
        settingsObserver = nil
    }

    private func ensureSession() -> Bool {
        guard Rime.shared.isReady else { return false }
        if !Rime.shared.exists(session) {
            session = Rime.shared.createSession()
            applyOptions()
            // Apps the user wants in English start there; Shift still switches as usual.
            if let app = clientBundleID, LumaSettings.englishApps.contains(app) {
                Rime.shared.setOption(session, "ascii_mode", true)
            }
        }
        return session != 0
    }

    /// Hands the session the settings it carries.
    func applyOptions() {
        guard Rime.shared.exists(session) else { return }
        Rime.shared.setOption(session, "luma_typo_off", !LumaSettings.typoCorrection)
        Rime.shared.setOption(session, "emoji", LumaSettings.emoji)
        Rime.shared.setOption(session, "ascii_punct", !LumaSettings.chinesePunctuation)
        let isHorizontal = !vertical
        Rime.shared.setOption(session, "_horizontal", isHorizontal)
        Rime.shared.setOption(session, "_linear", isHorizontal)
        optionsStale = false
    }

    /// The candidates stand one under another. (描红's stand in a line, whatever the bar does.)
    private var vertical: Bool { LumaSettings.layout == .vertical && face == .bar }

    /// A text field came into focus. If its mode (中 or A) isn't the one last on screen, say so at
    /// the caret, so typing never starts in the wrong one unawares.
    func activated() {
        guard ensureSession() else { return }
        let ascii = Rime.shared.state(session).isAscii
        lastAscii = ascii
        guard LumaSettings.showModeOnFocus, let sink else { return }
        CandidatePanel.shared.focused(chinese: !ascii, for: self) { [weak sink] in sink?.caretRect() ?? .zero }
    }

    /// What Luma's own record says comes before the caret (for tests).
    var typingContext: String { context.current }

    func handle(_ event: NSEvent) -> Bool {
        // A click in the text may put the caret anywhere: what was before it is no longer known.
        // The click itself belongs to the app.
        if event.type == .leftMouseDown {
            context.reset()
            return false
        }
        // While the dictionaries are being built, or the engine is down, keys go to the app as
        // they are: say why there are no candidates rather than type letters silently.
        if !Rime.shared.isReady {
            if event.type == .keyDown,
               let ch = event.characters, ch.count == 1, ch.first!.isASCII, ch.first!.isLetter,
               event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               Date().timeIntervalSince(lastDeployingNotice) > 2.5,
               let sink {
                lastDeployingNotice = Date()
                CandidatePanel.shared.status(L10n.t("status.deploying", fallback: "正在准备词库…"), near: sink.caretRect())
            }
            return false
        }
        guard ensureSession() else { return false }
        if optionsStale { applyOptions() }  // toggled from the menu or Preferences window
        switch event.type {
        case .keyDown: return keyDown(event)
        case .flagsChanged: flagsChanged(event); return false
        default: return false
        }
    }

    /// A letter was typed with Shift held, so releasing Shift must not toggle 中/英.
    private var shiftUsedForLetter = false

    private func keyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let before = Rime.shared.state(session)
        let composing = before.isComposing
        // Shift + letter with nothing being composed types the capital straight into the text,
        // like any keyboard. (rime-ice would otherwise open an English word menu for it.) While
        // composing, Rime keeps it so mixed input like "wo" + "I" still works.
        if flags.intersection([.shift, .control, .option, .command]) == .shift,
           let ch = event.characters, ch.count == 1, ch.first!.isASCII, ch.first!.isUppercase, !composing {
            shiftUsedForLetter = true
            context.append(ch)
            return false  // the app inserts the letter itself
        }
        // Option + key types the layout's symbol (Option+[ “, Option+Shift+[ ”, Option+3 £ …);
        // that belongs to the app. Commit what's being composed first, as punctuation does,
        // so the symbol lands after it instead of replacing the pinyin. Option + an arrow, Home,
        // End or the like moves the caret by words or lines: the same goes for it, except that
        // what came before the caret is no longer known.
        if flags.contains(.option), flags.isDisjoint(with: [.command, .control]), let ch = event.characters {
            let moves = ch.unicodeScalars.first.map(KeyMap.isFunctionKey) ?? false
            if moves || KeyMap.isText(ch) {
                if composing {
                    Rime.shared.commitComposition(session)
                    refresh()
                }
                if moves { context.reset() } else { context.append(ch) }
                return false
            }
        }
        guard let sym = KeyMap.keysym(for: event) else { return false }
        if composing && (0xff51...0xff54).contains(sym) { highlightTouched = true }  // ←↑→↓
        // Which panel entry a commit from this key comes from, for its light to fly from (Space
        // and the rest take the highlighted one).
        if composing && flags.isDisjoint(with: [.command, .control, .option]) {
            if sym == 0xff09 {
                pick = laneStart
            } else if let key = Self.character(sym) {
                pick = CandidateArrangement.entry(forKey: key, selectKeys: before.selectKeys, laneKeys: currentLaneKeys,
                                                  laneStart: laneStart, count: entries.count)
            } else {
                pick = nil
            }
        }
        // 描红 shows a page of candidates a few at a time: the keys that turn pages go through those first.
        if face == .inline, composing, flags.isDisjoint(with: [.command, .control, .option, .shift]), let way = Self.turning(sym), inline.turn(way) {
            return true
        }
        if flags.isDisjoint(with: [.command, .control, .option]), let handled = routeAroundArrangement(sym, before) {
            return handled
        }
        let handled = Rime.shared.processKey(session, sym, KeyMap.mask(flags))
        refresh()
        if !composing && !handled { followPassthrough(event, sym, flags) }
        // Command shortcuts always belong to the app; Rime only sees them so a held Shift won't toggle modes.
        return flags.contains(.command) ? false : handled
    }

    /// Keeps Luma's record of the text in step with a key that went straight to the app.
    private func followPassthrough(_ event: NSEvent, _ sym: Int32, _ flags: NSEvent.ModifierFlags) {
        guard flags.isDisjoint(with: [.command, .control]) else { return context.reset() }  // a shortcut can change anything
        switch sym {
        case 0xff08:  // BackSpace; with Option it takes a whole word
            if flags.contains(.option) { context.reset() } else { context.deleteBackward() }
        case 0xff0d, 0xff8d: context.append("\n")  // Return, Enter
        case 0xff09, 0xff50...0xff57, 0xffff: context.reset()  // Tab, Home, arrows, Page Up/Down, End, Delete
        case 0xff1b: break  // Escape
        default:
            if let ch = event.characters, KeyMap.isText(ch) { context.append(ch) }
        }
    }

    private func flagsChanged(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let changed = flags.symmetricDifference(lastFlags)
        lastFlags = flags
        guard let (sym, flag) = KeyMap.modifier(event.keyCode) else { return }
        let mask = KeyMap.mask(flags)
        if flag == .capsLock {
            _ = Rime.shared.processKey(session, sym, mask)
            _ = Rime.shared.processKey(session, sym, mask | RimeMask.release)
        } else {
            guard changed.contains(flag) else { return }
            let pressed = flags.contains(flag)
            if flag == .shift && pressed { shiftUsedForLetter = false }
            // Rime never saw the capitals typed with Shift held, so it would take this release
            // for a lone Shift tap and switch to English; skip it.
            if flag == .shift && !pressed && shiftUsedForLetter {
                shiftUsedForLetter = false
                return
            }
            _ = Rime.shared.processKey(session, sym, mask | (pressed ? 0 : RimeMask.release))
        }
        refresh()
    }

    func select(_ index: Int) {
        guard ensureSession() else { return }
        Rime.shared.selectOnPage(session, index)
        refresh()
    }

    func turnPage(_ delta: Int) {
        guard ensureSession(), delta != 0 else { return }
        if face == .inline, inline.turn(delta) { return }
        let sym: Int32 = delta > 0 ? 0xff56 : 0xff55  // Page_Down / Page_Up
        _ = Rime.shared.processKey(session, sym, 0)
        refresh()
    }

    /// The panel entry the next commit is picked from, when it isn't the highlighted one.
    private var pick: Int?
    /// The next commit isn't the user choosing a word (focus is leaving): no light flies.
    private var quietCommit = false

    /// Picks the panel's `index`th entry, which may be an AI suggestion rather than Rime's.
    private func choose(_ index: Int) {
        pick = index
        guard entries.indices.contains(index) else { return select(index) }
        let st = Rime.shared.state(session)
        switch entries[index] {
        case .ai(let k):
            // A word Rime also has goes through Rime, so its dictionary learns it.
            if let text = suggestions?.texts[safe: k], let i = st.candidates.firstIndex(where: { $0.text == text }) {
                noteChoice(text)
                select(i)
            } else {
                commitSuggestion(k)
            }
        case .rime(let i):
            noteChoice(st.candidates[safe: i]?.text)
            select(i)
        }
    }

    /// Commits whatever is being composed, e.g. when focus leaves the text field.
    func commitPending() {
        guard Rime.shared.exists(session), Rime.shared.state(session).isComposing else {
            endInline()
            CandidatePanel.shared.hide(for: self)
            return
        }
        quietCommit = true
        Rime.shared.commitComposition(session)
        refresh()
    }

    func refresh() {
        guard let sink else { return }
        defer {
            pick = nil
            quietCommit = false
        }
        var wrote = false
        if let text = Rime.shared.consumeCommit(session) {
            wrote = true
            LumaSettings.debugLog("  commit [\(text)]")
            sink.insert(text)
            hasMarked = false
            didCommit(text)
            if face == .inline {
                quietCommit ? inline.end(clearing: true) : self.wrote()
            } else if !quietCommit {
                CandidatePanel.shared.land(text, pick: pick, at: sink.caretRect(), for: self)
                followLanding()
            }
        }

        let st = Rime.shared.state(session)
        if st.isComposing {
            // Read before the marked text goes in, so the caret is still where the input began.
            if compositionContext == nil {
                compositionContext = sink.textBeforeCaret(TypingContext.limit) ?? context.current
                if !st.isAscii, !AISettings.isExcluded(clientBundleID) { AIAssist.shared.warmUp() }
                chooseFace(sink, caret: wrote ? nil : sink.wordBegins())
            }
            if face == .bar { markLetters(st) }  // (描红 marks the word itself, once the page is arranged)
            hasMarked = true
        } else {
            compositionContext = nil
            endInline()
            if hasMarked {
                sink.setMarked(NSAttributedString(string: ""), caret: 0)
                hasMarked = false
            }
        }

        followAssist(st)
        showPanel(st)

        if let last = lastAscii, last != st.isAscii {
            CandidatePanel.shared.toast(chinese: !st.isAscii, near: sink.caretRect())
        }
        lastAscii = st.isAscii
    }

    private func markLetters(_ st: RimeState) {
        guard let sink else { return }
        let (text, caret) = Syllables.respace(st.preedit, caret: st.caret)
        sink.setMarked(NSAttributedString(string: text, attributes: sink.markedAttributes()), caret: caret)
    }

    // MARK: - 描红

    /// A word begins: 描红 if the user wants it and it stands a chance here. The field then has the
    /// last word (see InlineComposer).
    private func chooseFace(_ sink: TextSink, caret: NSRect?) {
        let wanted = LumaSettings.style == .inline && PageLayers.works && !NSWorkspace.shared.isVoiceOverEnabled
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency && InlineApps.shared.worthTrying(clientBundleID)
        setFace(wanted ? .inline : .bar)
        guard wanted else { return }
        lastInput = ""
        inline.begin(in: sink, app: clientBundleID, caret: caret)
        CandidatePanel.shared.hide(for: self)
    }

    private func setFace(_ next: LumaStyle) {
        guard face != next else { return }
        face = next
        if LumaSettings.layout == .vertical { applyOptions() }
    }

    /// This field can't carry it: the word goes on in the candidate bar, letters in the line, as if it
    /// had begun there.
    private func fallBack(_ why: InlineRefusal) {
        guard face == .inline, Rime.shared.exists(session) else { return }
        InlineApps.shared.note(why, in: clientBundleID)
        setFace(.bar)
        let st = Rime.shared.state(session)
        guard st.isComposing else { return }
        markLetters(st)
        showPanel(st)
    }

    /// Shows the same input again, as the hand rests or chooses.
    private func restate(_ cause: InlineComposer.Cause) {
        guard face == .inline, Rime.shared.exists(session) else { return }
        self.cause = cause
        let st = Rime.shared.state(session)
        if st.isComposing { showPanel(st) }
        self.cause = .type
    }

    private func wrote() {
        if inline.works { InlineApps.shared.note(nil, in: clientBundleID) }
        inline.written()
        // Part of the input is still being composed: it goes on from here as a word of its own.
        if let sink, Rime.shared.state(session).isComposing { inline.begin(in: sink, app: clientBundleID, caret: nil) }
    }

    private func endInline() {
        guard face == .inline else { return }
        if hasMarked { inline.end(clearing: true) }
        setFace(.bar)
    }

    /// What this key did to the input, as 描红 needs to know it.
    private func effect(_ st: RimeState) -> InlineComposer.Cause {
        defer { lastInput = st.input }
        if cause == .same { return .same }
        if cause == .choose || st.pageNo > 0 || highlightTouched { return .choose }
        if st.input == lastInput { return .choose }
        return st.input.count < lastInput.count ? .delete : .type
    }

    /// Asks the app where its caret is a few times over the next moments, while the committed
    /// word's light is in the air: right after the text goes in, many apps haven't laid it out yet.
    private func followLanding() {
        for delay in [0.05, 0.14, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let sink = self.sink else { return }
                CandidatePanel.shared.refineLanding(for: self) { sink.caretRect() }
            }
        }
    }

    /// Something reached the text: learn from it and remember it as what comes before the caret.
    private func didCommit(_ text: String) {
        if LumaSettings.learnHabits { HabitMemory.shared.record(text, after: compositionContext ?? context.current) }
        context.append(text)
    }

    // MARK: - Arranging the page

    private typealias Entry = CandidateArrangement.Entry

    /// Everything on the panel, in order: the candidates, then the AI lane at the end of the bar.
    private var entries: [Entry] = []
    /// Where the AI lane begins in `entries` (its count when there is none).
    private var laneStart = 0
    /// Active page size reported by Rime (respects user's `menu/page_size`).
    private var currentPageSize = 7
    /// The keys that take the AI lane's words: digits the select keys leave free.
    private var currentLaneKeys: [String] = ["8", "9", "0"]
    /// The panel's order differs from Rime's, or holds suggestions: keys go by the panel.
    private var arranged = false
    /// The highlighted suggestion, while the highlight is on one Rime doesn't have.
    private var aiHighlight: Int?
    /// The user moved the highlight; until then it stays on the first entry, so Space takes it.
    private var highlightTouched = false
    private var arrangedFor = ""

    private func showPanel(_ st: RimeState) {
        guard let sink else { return }
        let panel = CandidatePanel.shared
        guard !st.candidates.isEmpty else {
            entries = []
            laneStart = 0
            arranged = false
            aiHighlight = nil
            if face == .inline, st.isComposing {
                inline.show(st, page: st, lead: nil, cause: effect(st), pick: { _ in })
            } else {
                panel.hide(for: self)
            }
            return
        }
        currentPageSize = max(1, st.pageSize)
        currentLaneKeys = CandidateArrangement.laneKeys(selectKeys: st.selectKeys, pageSize: currentPageSize)

        // By the keys typed: the preedit changes as the highlight moves onto a correction.
        if st.input + "#\(st.pageNo)" != arrangedFor {
            arrangedFor = st.input + "#\(st.pageNo)"
            highlightTouched = false
            aiHighlight = nil
        }
        let (list, lane) = arrange(st)
        let entries = list + lane
        self.entries = entries
        laneStart = list.count
        arranged = entries != st.candidates.indices.map(Entry.rime) || suggestions != nil

        var highlighted = st.highlighted
        if !highlightTouched, let first = entries.first {
            switch first {
            case .ai(let k):
                aiHighlight = k
            case .rime(let i):
                aiHighlight = nil
                if i != highlighted {
                    Rime.shared.highlightOnPage(session, i)
                    highlighted = i
                }
            }
        }
        if let k = aiHighlight, !entries.contains(.ai(k)) { aiHighlight = nil }

        let pageLabels = st.candidates.map(\.label)
        let laneTexts = Set(lane.compactMap { if case .ai(let k) = $0 { suggestions?.texts[safe: k] } else { nil } })
        var page = st
        page.candidates = entries.enumerated().map { n, entry in
            var item: RimeCandidateItem
            switch entry {
            case .rime(let i): item = st.candidates[i]
            case .ai(let k): item = RimeCandidateItem(text: suggestions!.texts[k], comment: "", label: "", ai: true)
            }
            // The model's agreeing shows on a reading once: in the lane if it's there, else where it stands.
            // Not on the first, which is the one to be taken anyway and has been looked at already.
            if n > 0, n < laneStart, case .rime = entry, suggestions?.texts.contains(item.text) == true, !laneTexts.contains(item.text) { item.seconded = true }
            let label = CandidateArrangement.label(at: n, laneStart: laneStart, laneKeys: currentLaneKeys, pageLabels: pageLabels)
            return RimeCandidateItem(text: item.text, comment: item.comment, label: label,
                                     corrected: item.corrected, ai: item.ai, seconded: item.seconded, composed: item.composed)
        }
        page.highlighted = aiHighlight.flatMap { entries.firstIndex(of: .ai($0)) }
            ?? entries.firstIndex(of: .rime(highlighted)) ?? 0
        if face == .inline {
            // (Highlighting another candidate changes what Rime has in the line.)
            inline.show(Rime.shared.state(session), page: page, lead: page.candidates[safe: page.highlighted]?.text,
                        whole: aiHighlight != nil, lane: laneStart, awaits: assistPinyin != nil && suggestions?.atHand != true, cause: effect(st)) { [weak self] entry in
                switch entry {
                case .word(let index): self?.choose(index)
                case .page(let delta): self?.turnPage(delta)
                }
            }
            return
        }
        panel.show(page, pending: assistPending, lane: entries.count > laneStart ? laneStart : nil,
                   near: sink.caretRect(), for: self,
                   onSelect: { [weak self] index in self?.choose(index) },
                   onPage: { [weak self] delta in self?.turnPage(delta) })
    }

    /// The panel's order for this page (see CandidateArrangement.arrange).
    private func arrange(_ st: RimeState) -> (list: [Entry], lane: [Entry]) {
        let page = CandidateArrangement.Page(texts: st.candidates.map(\.text), firstComposed: st.candidates.first?.composed ?? false,
                                             pageNo: st.pageNo, caretAtEnd: st.caret >= st.preedit.utf16.count,
                                             pageSize: currentPageSize)
        let weighsHabits = LumaSettings.learnHabits && page.pageNo == 0 && page.caretAtEnd
        let habit = weighsHabits ? compositionContext.flatMap { HabitMemory.shared.pick(page.texts, after: $0) } : nil
        return CandidateArrangement.arrange(page, suggestions: suggestions, habit: habit)
    }

    /// The character a printable keysym types.
    private static func character(_ sym: Int32) -> String? {
        (0x21...0x7e).contains(sym) ? String(UnicodeScalar(UInt8(sym))) : nil
    }

    /// Which way a key turns the pages: - and =, Page Up and Page Down.
    private static func turning(_ sym: Int32) -> Int? {
        switch sym {
        case 0x3d, 0xff56: return 1
        case 0x2d, 0xff55: return -1
        default: return nil
        }
    }

    /// While the page is arranged differently from Rime's, select keys pick by the panel's
    /// numbering, Space takes what the panel highlights, and ←/→ walk the panel's order.
    /// Returns nil for keys Rime should handle as usual.
    private func routeAroundArrangement(_ sym: Int32, _ st: RimeState) -> Bool? {
        guard arranged else { return nil }
        switch sym {
        case 0xff09:  // Tab: the lane's first word
            guard entries.count > laneStart else { return nil }
            choose(laneStart)
            return true
        case 0x20:  // Space
            if let k = aiHighlight, let index = entries.firstIndex(of: .ai(k)) {
                choose(index)
                return true
            }
            noteChoice(st.candidates[safe: st.highlighted]?.text)
            return nil  // Rime takes its highlighted candidate
        case 0xff51, 0xff53, 0xff52, 0xff54:  // Left/Right (horizontal) or Up/Down (vertical)
            let isStep = vertical ? (sym == 0xff52 || sym == 0xff54) : (sym == 0xff51 || sym == 0xff53)
            guard isStep else { return nil }
            let step = (sym == 0xff53 || sym == 0xff54) ? 1 : -1
            let current = aiHighlight.flatMap { entries.firstIndex(of: .ai($0)) }
                ?? entries.firstIndex(of: .rime(st.highlighted)) ?? 0
            let target = current + step
            guard entries.indices.contains(target) else {
                aiHighlight = nil
                return nil  // past the ends: Rime turns the page
            }
            switch entries[target] {
            case .ai(let k):
                aiHighlight = k
            case .rime(let i):
                aiHighlight = nil
                Rime.shared.highlightOnPage(session, i)
            }
            showPanel(Rime.shared.state(session))
            return true
        default:  // a select key or lane key
            guard let key = Self.character(sym),
                  let index = CandidateArrangement.entry(forKey: key, selectKeys: st.selectKeys, laneKeys: currentLaneKeys,
                                                         laneStart: laneStart, count: entries.count) else { return nil }
            choose(index)
            return true
        }
    }

    // MARK: - AI assist

    private var assistPinyin: String?
    private var suggestions: AISuggestions?
    private var assistPending = false
    private var assistTask: Task<Void, Never>?

    /// The text before the caret the model may see, if the user allows it.
    private var assistContext: String? {
        guard AISettings.useContext, let text = compositionContext, !text.isEmpty else { return nil }
        return text
    }

    /// The pinyin worth asking about: plain letters with nothing picked yet and the caret at the
    /// end (moved back, the user is editing). Four letters or more on their own; with text
    /// before the caret to go on, a single syllable is enough.
    private func assistable(_ st: RimeState) -> String? {
        guard AISettings.config != nil, !AISettings.isExcluded(clientBundleID),
              st.isComposing, !st.isAscii, st.caret >= st.preedit.utf16.count else { return nil }
        let letters = st.preedit.filter { $0 != " " && $0 != "'" }
        guard letters.allSatisfy({ $0.isASCII && $0.isLetter }),
              letters.count >= (assistContext == nil ? 4 : 2) else { return nil }
        return letters.lowercased()
    }

    /// Starts over whenever the pinyin changes: a remembered word or a recent answer shows at
    /// once; otherwise the model is asked after a short pause in typing (longer for short
    /// pinyin, which is often still being typed), and its answer is dropped if the pinyin has
    /// moved on by the time it arrives.
    private func followAssist(_ st: RimeState) {
        let pinyin = assistable(st)
        guard pinyin != assistPinyin else { return }
        assistTask?.cancel()
        assistPinyin = pinyin
        suggestions = nil
        assistPending = false
        guard let pinyin else { return }

        // A remembered pick leads straight away when there's nothing before the caret to weigh
        // it against. With text before, the same pinyin may mean something else, so the model
        // decides, told what the user picked before.
        let context = assistContext
        let remembered = pinyin.count >= 4 ? AIMemory.shared.lookup(pinyin) : nil
        if let remembered, context == nil {
            suggestions = AISuggestions(pinyin: pinyin, texts: [remembered], atHand: true, remembered: true, sure: true, withContext: false)
            return
        }
        if let answer = AIAssist.shared.cached(pinyin, context: context) {
            take(answer, for: pinyin, atHand: true)
            return
        }
        let hints = st.candidates.prefix(5).map(\.text)
        assistTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(pinyin.count < 4 ? 500 : 300))
            guard !Task.isCancelled, let self else { return }
            self.assistPending = true
            self.showNews()
            let answer = try? await AIAssist.shared.suggest(pinyin, hints: hints, picked: remembered, context: context)
            guard !Task.isCancelled, self.assistPinyin == pinyin else { return }
            self.assistPending = false
            if let answer { self.take(answer, for: pinyin, atHand: false) }
            self.showNews()
        }
    }

    /// Shows the same candidates with what the model has to say about them.
    private func showNews() {
        cause = .same
        showPanel(Rime.shared.state(session))
        cause = .type
    }

    private func take(_ answer: AIAnswer, for pinyin: String, atHand: Bool) {
        guard !answer.texts.isEmpty else { return }
        suggestions = AISuggestions(pinyin: pinyin, texts: answer.texts, atHand: atHand, remembered: false,
                                  sure: answer.sure, withContext: answer.context != nil)
    }

    /// Keeps the memory honest: picking a reading of long pinyin strengthens it, passing over a
    /// remembered one wears it down.
    private func noteChoice(_ text: String?) {
        guard let s = suggestions, let text, s.pinyin.count >= 4 else { return }
        if s.texts.contains(text) {
            AIMemory.shared.remember(s.pinyin, text)
        } else if s.remembered, let remembered = s.texts.first {
            AIMemory.shared.wearDown(s.pinyin, remembered)
        }
    }

    private func commitSuggestion(_ k: Int) {
        guard let s = suggestions, let text = s.texts[safe: k], let sink else { return }
        noteChoice(text)
        Rime.shared.clearComposition(session)
        LumaSettings.debugLog("  commit [\(text)] (AI)")
        sink.insert(text)
        hasMarked = false
        didCommit(text)
        if face == .inline {
            wrote()
        } else {
            CandidatePanel.shared.land(text, pick: pick, at: sink.caretRect(), for: self)
            followLanding()
        }
        refresh()
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
