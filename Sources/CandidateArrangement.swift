import Foundation

/// The model's readings of the pinyin being typed, or a reading the user picked before.
struct AISuggestions: Equatable {
    let pinyin: String
    let texts: [String]
    /// Known the moment the key was pressed (remembered, or asked before), not arriving while
    /// the candidates are up, so it may decide which word leads.
    let atHand: Bool
    /// Picked before for this pinyin, so it leads, without asking the model.
    let remembered: Bool
    /// The model was sure of its first reading.
    let sure: Bool
    /// The model saw the text before the caret.
    let withContext: Bool
}

/// How the panel orders, numbers and picks what it shows. Pure: everything it weighs is passed in,
/// so the rules can be tested without Rime, a model or a text field.
enum CandidateArrangement {
    /// A panel entry: Rime's candidate by its index on the page, or an AI suggestion by its index
    /// among the suggestions.
    enum Entry: Equatable { case rime(Int), ai(Int) }

    /// What the arrangement needs to know of Rime's page.
    struct Page: Equatable {
        var texts: [String]
        /// Rime assembled its first candidate from pieces rather than finding it as a word.
        var firstComposed = false
        var pageNo = 0
        /// The caret is at the end of the input (moved back, the user is editing).
        var caretAtEnd = true
        var pageSize = 7
    }

    /// Readings among the first few candidates are in plain sight: they are marked there, not given a lane entry.
    static let inSight = 3
    static let maxLaneItems = 3
    static let digits = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]

    /// Lays out the first page so that nothing the user has seen moves. Only what is known the
    /// moment a key is pressed may reorder the candidates, and then only by lifting one word to
    /// the front, the one Space will take:
    ///   1. an AI suggestion the user picked before for this pinyin;
    ///   2. a word the user usually picks after the text before the caret (`habit`);
    ///   3. the model's first reading, already at hand (asked before with the same text before
    ///      the caret), when Rime only assembled its first choice from pieces or the model was
    ///      sure of it from the text before;
    ///   4. otherwise Rime's own first choice.
    /// Everything else stays in Rime's order. The model's other readings, and every reading that
    /// arrives while the candidates are up, go to the lane at the end of the bar, where they push
    /// nothing aside; a reading Rime already has is just marked where it stands.
    ///
    /// A first choice of Rime's own making that the model's has taken the place of goes to the end: nothing
    /// is likelier to be wrong, and it's as long as the whole input.
    static func arrange(_ page: Page, suggestions: AISuggestions?, habit: Int?) -> (list: [Entry], lane: [Entry]) {
        let order = page.texts.indices.map(Entry.rime)
        guard page.pageNo == 0, page.caretAtEnd, !page.texts.isEmpty else { return (order, []) }

        let readings: [Entry] = suggestions?.texts.enumerated().map { k, text in
            page.texts.firstIndex(of: text).map(Entry.rime) ?? .ai(k)
        } ?? []

        var leader = Entry.rime(0)
        if let s = suggestions, s.atHand, let first = readings.first {
            if s.remembered {
                leader = first
            } else if habit == nil, first != .rime(0), page.firstComposed || (s.sure && s.withContext) {
                leader = first
            }
        }
        if let habit, page.texts.indices.contains(habit), leader == .rime(0), suggestions?.remembered != true {
            leader = .rime(habit)
        }

        var rest = order.filter { $0 != leader }
        if page.firstComposed, leader != .rime(0), let s = suggestions, readings.first == leader, s.atHand {
            rest = Array(rest.dropFirst().prefix(page.pageSize - 2)) + [.rime(0)]
        }
        let list = Array(([leader] + rest).prefix(page.pageSize))
        let lane = readings.enumerated().compactMap { k, entry -> Entry? in
            guard entry != leader else { return nil }
            if let at = list.firstIndex(of: entry), at < inSight { return nil }
            return .ai(k)
        }
        return (list, Array(lane.prefix(maxLaneItems)))
    }

    /// The keys that take the lane's words: digits the page's own select keys leave free, so they
    /// never clash (8, 9 and 0 when seven candidates are numbered 1–7).
    static func laneKeys(selectKeys: [String], pageSize: Int) -> [String] {
        let taken = Set(selectKeys.prefix(pageSize))
        return Array(digits.filter { !taken.contains($0) }.prefix(maxLaneItems))
    }

    /// The panel entry a select key or lane key picks, if any.
    static func entry(forKey key: String, selectKeys: [String], laneKeys: [String], laneStart: Int, count: Int) -> Int? {
        if let k = laneKeys.firstIndex(of: key) {
            let index = laneStart + k
            return index < count ? index : nil
        }
        if let position = selectKeys.firstIndex(of: key), position < laneStart { return position }
        return nil
    }

    /// The label shown on the panel's `n`th entry: the page position's own label (as Rime gives
    /// it, custom select keys and labels included) for candidates, the lane key for the lane.
    static func label(at n: Int, laneStart: Int, laneKeys: [String], pageLabels: [String]) -> String {
        guard n >= laneStart else { return pageLabels[safe: n] ?? String((n + 1) % 10) }
        let offset = n - laneStart
        return laneKeys[safe: offset] ?? (offset == 0 ? "⇥" : "")
    }
}
