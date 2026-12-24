import Foundation

/// How the candidate bar orders, numbers and picks what it shows. Pure: everything it weighs is passed in,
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
    static let digits = RimeState.digits

    /// Lays out the first page so that nothing the user has seen moves. One word may be lifted to the
    /// front, the one Space will take (see Lead); everything else stays in Rime's order. The model's
    /// other readings, and every reading that arrives while the candidates are up, go to the lane at
    /// the end of the bar, where they push nothing aside; a reading Rime already has is just marked
    /// where it stands.
    ///
    /// A first choice of Rime's own making that the model's has taken the place of goes to the end: nothing
    /// is likelier to be wrong, and it's as long as the whole input.
    static func arrange(_ page: Page, suggestions: AISuggestions?, habit: Int?) -> (list: [Entry], lane: [Entry]) {
        let order = page.texts.indices.map(Entry.rime)
        guard page.pageNo == 0, page.caretAtEnd, !page.texts.isEmpty else { return (order, []) }

        let readings: [Entry] = suggestions?.texts.enumerated().map { k, text in
            page.texts.firstIndex(of: text).map(Entry.rime) ?? .ai(k)
        } ?? []

        let leader: Entry
        switch Lead.of(page.texts, firstComposed: page.firstComposed, suggestions: suggestions, habit: habit) {
        case .rime(let i): leader = .rime(i)
        case .model: leader = .ai(0)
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
