import AppKit

/// The candidate bar as a face: Rime's page of candidates, with the model's readings in a lane after
/// them, and the letters in the page's line. What it shows and in which order is CandidateArrangement's;
/// what it looks like, CandidatePanel's.
@MainActor
final class BarFace: Face {
    private unowned let engine: InputEngine
    private var panel: CandidatePanel { .shared }

    private typealias Entry = CandidateArrangement.Entry

    /// Everything on the panel, in order: the candidates, then the AI lane at the end of the bar.
    private var entries: [Entry] = []
    /// Where the AI lane begins in `entries` (its count when there is none).
    private var laneStart = 0
    /// The keys that take the AI lane's words: digits the select keys leave free.
    private var laneKeys: [String] = ["8", "9", "0"]
    /// The panel's order differs from Rime's, or holds suggestions: keys go by the panel.
    private var arranged = false
    /// The model's.
    private var readings: [String] = []
    /// The highlighted suggestion, while the highlight is on one Rime doesn't have.
    private var highlightedReading: Int?
    /// The user moved the highlight; until then it stays on the first entry, so Space takes it.
    private var highlightTouched = false
    private var arrangedFor = ""
    /// The panel entry the next commit is picked from, when it isn't the highlighted one.
    private var pick: Int?

    init(_ engine: InputEngine) { self.engine = engine }

    var vertical: Bool { LumaSettings.layout == .vertical }
    var standing: String? { highlightedReading.flatMap { readings[safe: $0] } }

    func begin(caret: NSRect?) {}

    // MARK: - Showing

    func show(_ input: Composition, news: Bool) {
        guard let sink = engine.sink else { return }
        defer { if !news { pick = nil } }
        let st = input.state
        if !news {
            let (text, caret) = Syllables.respace(st.preedit, caret: st.caret)
            sink.setMarked(NSAttributedString(string: text, attributes: sink.markedAttributes()), caret: caret)
        }
        guard !st.candidates.isEmpty else { return leave() }

        // By the keys typed: the preedit changes as the highlight moves onto a correction.
        if st.input + "#\(st.pageNo)" != arrangedFor {
            arrangedFor = st.input + "#\(st.pageNo)"
            highlightTouched = false
            highlightedReading = nil
        }
        laneKeys = CandidateArrangement.laneKeys(selectKeys: st.selectKeys, pageSize: max(1, st.pageSize))
        let page = CandidateArrangement.Page(texts: st.candidates.map(\.text), firstComposed: st.candidates.first?.composed ?? false,
                                             pageNo: st.pageNo, caretAtEnd: input.caretAtEnd, pageSize: max(1, st.pageSize))
        let (list, lane) = CandidateArrangement.arrange(page, suggestions: input.suggestions, habit: input.habit)
        entries = list + lane
        laneStart = list.count
        readings = input.suggestions?.texts ?? []
        arranged = entries != st.candidates.indices.map(Entry.rime) || input.suggestions != nil

        var highlighted = st.highlighted
        if !highlightTouched, let first = entries.first {
            switch first {
            case .ai(let k):
                highlightedReading = k
            case .rime(let i):
                highlightedReading = nil
                if i != highlighted {
                    engine.highlight(st.pageNo * st.pageSize + i)
                    highlighted = i
                }
            }
        }
        if let k = highlightedReading, !entries.contains(.ai(k)) { highlightedReading = nil }

        let labels = st.candidates.map(\.label)
        let laneTexts = Set(lane.compactMap { if case .ai(let k) = $0 { readings[safe: k] } else { nil } })
        var shown = st
        shown.candidates = entries.enumerated().map { n, entry in
            var item: RimeCandidateItem
            switch entry {
            case .rime(let i): item = st.candidates[i]
            case .ai(let k): item = RimeCandidateItem(text: readings[k], comment: "", label: "", ai: true)
            }
            // The model's agreeing shows on a reading once: in the lane if it's there, else where it stands.
            // Not on the first, which is the one to be taken anyway and has been looked at already.
            if n > 0, n < laneStart, case .rime = entry, readings.contains(item.text), !laneTexts.contains(item.text) { item.seconded = true }
            let label = CandidateArrangement.label(at: n, laneStart: laneStart, laneKeys: laneKeys, pageLabels: labels)
            return RimeCandidateItem(text: item.text, comment: item.comment, label: label,
                                     corrected: item.corrected, ai: item.ai, seconded: item.seconded, composed: item.composed)
        }
        shown.highlighted = highlightedReading.flatMap { entries.firstIndex(of: .ai($0)) }
            ?? entries.firstIndex(of: .rime(highlighted)) ?? 0
        panel.show(shown, pending: input.asking, lane: entries.count > laneStart ? laneStart : nil, near: sink.caretRect(), for: self,
                   onSelect: { [weak self] in self?.choose($0) }, onPage: { [weak self] in self?.engine.turnPage($0) })
    }

    func leave() {
        (entries, readings) = ([], [])
        laneStart = 0
        arranged = false
        highlightedReading = nil
        (highlightTouched, arrangedFor) = (false, "")
        panel.hide(for: self)
    }

    // MARK: - Choosing

    /// While the page is arranged differently from Rime's, select keys pick by the panel's
    /// numbering, Space takes what the panel highlights, and ←/→ walk the panel's order.
    func key(_ sym: Int32, _ flags: NSEvent.ModifierFlags, _ input: Composition) -> Bool? {
        if (Key.left...Key.down).contains(sym) { highlightTouched = true }
        guard flags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        let st = input.state
        let numbered = KeyMap.character(sym).flatMap {
            CandidateArrangement.entry(forKey: $0, selectKeys: st.selectKeys, laneKeys: laneKeys, laneStart: laneStart, count: entries.count)
        }
        // Which entry a commit from this key comes from, for its light to fly from (Space and the rest
        // take the highlighted one).
        pick = sym == Key.tab ? laneStart : numbered
        guard arranged else { return nil }
        switch sym {
        case Key.tab:  // the lane's first word
            guard entries.count > laneStart else { return nil }
            choose(laneStart)
            return true
        case Key.space:
            if let k = highlightedReading, let index = entries.firstIndex(of: .ai(k)) {
                choose(index)
                return true
            }
            engine.noteChoice(st.candidates[safe: st.highlighted]?.text)
            return nil  // Rime takes its highlighted candidate
        case vertical ? Key.up : Key.left: return step(-1, st)
        case vertical ? Key.down : Key.right: return step(1, st)
        default:
            guard let numbered else { return nil }
            choose(numbered)
            return true
        }
    }

    private func step(_ way: Int, _ st: RimeState) -> Bool? {
        let current = highlightedReading.flatMap { entries.firstIndex(of: .ai($0)) } ?? entries.firstIndex(of: .rime(st.highlighted)) ?? 0
        let target = current + way
        guard entries.indices.contains(target) else {
            highlightedReading = nil
            return nil  // past the ends: Rime turns the page
        }
        switch entries[target] {
        case .ai(let k):
            highlightedReading = k
        case .rime(let i):
            highlightedReading = nil
            engine.highlight(st.pageNo * st.pageSize + i)
        }
        show(engine.composition, news: true)
        return true
    }

    /// Picks the panel's `index`th entry, which may be an AI suggestion rather than Rime's.
    private func choose(_ index: Int) {
        pick = index
        let st = engine.composition.state, first = st.pageNo * st.pageSize
        switch entries[safe: index] {
        case .ai(let k):
            // A word Rime also has goes through Rime, so its dictionary learns it.
            guard let text = readings[safe: k] else { return }
            if let i = st.candidates.firstIndex(where: { $0.text == text }) { engine.take(first + i) } else { engine.write(text) }
        case .rime(let i): engine.take(first + i)
        case nil: engine.take(first + index)
        }
    }

    // MARK: - The word written

    func wrote(_ text: String, quiet: Bool) {
        defer { pick = nil }
        guard !quiet, let sink = engine.sink else { return }
        panel.land(text, pick: pick, at: sink.caretRect(), for: self)
        // The app is asked where its caret is a few times over the next moments, while the word's
        // light is in the air: right after the text goes in, many haven't laid it out yet.
        for delay in [0.05, 0.14, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let sink = self.engine.sink else { return }
                self.panel.refineLanding(for: self) { sink.caretRect() }
            }
        }
    }

    // MARK: - Signs

    func sign(chinese: Bool, near caret: NSRect) -> Bool {
        panel.toast(chinese: chinese, near: caret)
        return true
    }

    func say(_ text: String, near caret: NSRect) -> Bool {
        panel.status(text, near: caret)
        return true
    }
}
