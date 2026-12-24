import CoreGraphics

/// What there is to choose from in 描红, and what the keys that choose do. Three rules, and all else
/// follows from them:
///
///   - What stands coloured in the line is what Space writes. It's number 1.
///   - The others beside it have the numbers that can be seen: 2, 3, 4 …, whichever few are up. A number
///     never means something out of sight, and never changes while it's in sight.
///   - Looking (↓ ↑) changes only what's beside the word. Trying (→ ←) changes the word.
///
/// Rime's pages don't come into it: its candidates are one list here, shown a few at a time, as many as
/// there's room for. What has been shown stays as it was: news of the model's only joins at the end.
///
/// Pure, so the rules can be tested, and played with in Settings.
struct InlineChoices {
    struct Reading: Equatable {
        /// Rime's, by its place among all of its candidates; or the model's.
        enum Source: Equatable { case rime(Int), model }
        var text: String
        var source: Source

        var isModels: Bool { source == .model }
    }

    /// The word that stands in the line to begin with.
    let lead: Reading
    /// The line shows letters (the caret is among them, to mend them), so the lead is with the others.
    var apart = false
    /// The model's readings, but for the lead.
    private(set) var models: [String] = []
    /// It has been asked, or will be, and hasn't answered.
    private(set) var awaited = false
    /// It has been asked at all, or its reading was known.
    private var consulted = false

    /// Rime's candidates as far as they're known, in its order, and more of them.
    private var own: [Reading]
    private var ended = false
    private let more: (_ from: Int, _ count: Int) -> [String]

    /// The first row has a place at its end that was kept for the model's.
    private var open = false

    /// The rows laid out so far. The one in sight, and the reading the word has been changed to, if any.
    private(set) var rows: [[Reading]] = []
    private(set) var row = 0
    private(set) var tried: Reading?
    /// What the keys that pick are called, from the first on.
    var labels = (1...9).map(String.init)

    /// `own`: the first of Rime's candidates; `more` gives those from a place on.
    init(_ own: [String], lead: Lead, suggestions: [String] = [], awaited: Bool = false, apart: Bool = false,
         more: @escaping (_ from: Int, _ count: Int) -> [String] = { _, _ in [] }) {
        self.own = own.enumerated().map { Reading(text: $1, source: .rime($0)) }
        switch lead {
        case .rime(let i): self.lead = Reading(text: own.indices.contains(i) ? own[i] : "", source: .rime(i))
        case .model: self.lead = Reading(text: suggestions.first ?? "", source: .model)
        }
        self.more = more
        self.apart = apart
        hear(suggestions, awaited: awaited)
    }

    // MARK: What stands where

    /// The word in the line: what Space writes.
    var word: Reading { tried ?? lead }
    /// What's in sight beside it, in order.
    var sight: [Reading] { rows.indices.contains(row) ? rows[row] : [] }
    /// Whether there are others before those in sight, or after them.
    var before: Bool { row > 0 }
    var after: Bool { row < rows.count - 1 || next != nil }

    /// A place's number is 1 for the lead and goes on from 2 beside it, on every row alike.
    func number(of reading: Reading) -> Int? {
        if reading.text == lead.text { return 1 }
        return sight.filter { $0.text != lead.text }.firstIndex { $0.text == reading.text }.map { $0 + 2 }
    }

    func label(of reading: Reading) -> String { number(of: reading).flatMap { labels.indices.contains($0 - 1) ? labels[$0 - 1] : nil } ?? "" }

    /// The first few of what's still to be shown, to see whether there's room for them.
    func coming(_ count: Int) -> [Reading] {
        let mine = own.filter { !isShown($0.text) }
        guard let best, !mine.prefix(count).contains(where: { $0.text == best.text }) else { return Array(mine.prefix(count)) }
        return Array(mine.prefix(count - 1)) + [best]
    }

    /// The model has a better reading than any in the first row, and it's further on.
    var bestIsAfter: Bool { row == 0 && !apart && models.first.map { !isShown($0) } ?? false }

    /// The model came to this one too, though it's Rime's. (Not said of the lead, which is to be taken anyway.)
    func seconded(_ reading: Reading) -> Bool { !reading.isModels && models.contains(reading.text) }

    /// The place kept for the model's reading, while it's awaited, has this number.
    var kept: Int? { open && awaited && row == 0 ? sight.count + 2 : nil }

    /// The model has answered (or has been asked). What's in sight stays; its reading joins at the end of the
    /// first row when that's next laid out (see `lay`).
    mutating func hear(_ suggestions: [String], awaited: Bool) {
        models = suggestions.filter { $0 != lead.text }
        self.awaited = awaited
        consulted = consulted || awaited || !suggestions.isEmpty
    }

    // MARK: Rows

    /// What a row may hold: so much, each reading being so wide; so many of Rime's; and room at the end of
    /// the first for the model's, whether or not that has come.
    struct Fit {
        var room: CGFloat, gap: CGFloat, most = 4, reserve: CGFloat = 0
        var width: (Reading) -> CGFloat
    }

    private func isShown(_ text: String) -> Bool { text == lead.text && !apart || rows.contains { $0.contains { $0.text == text } } }

    /// The first reading that has not been shown.
    private var next: Reading? { own.first { !isShown($0.text) } ?? best }
    /// The model's best that has not been shown. In a row it's shown as the model's even when Rime has it
    /// too, further on. (It's taken from Rime then, which learns it.)
    private var best: Reading? { models.first { !isShown($0) }.map { Reading(text: $0, source: .model) } }

    /// Lays out the row in sight if it hasn't been.
    mutating func lay(_ fit: Fit) {
        while rows.count <= row {
            fetch(beyond: fit.most + 2)
            let made = make(fit)
            guard !made.isEmpty else { row = max(0, rows.count - 1); break }
            if rows.isEmpty { open = awaited && !apart }
            rows.append(made)
            fetch(beyond: 1)  // (whether there's another after it)
        }
        // The model has answered: its best goes where the place was kept, unless it's in sight already. Then
        // it's the next of Rime's, so that no gap is left there.
        guard row == 0, open, !awaited else { return }
        open = false
        func joins(_ reading: Reading?) -> Bool {
            guard let reading, width(rows[0], fit) + fit.gap + fit.width(reading) <= fit.room else { return false }
            rows[0].append(reading)
            return true
        }
        if let best, best.text == models.first { _ = joins(best) } else if rows.count == 1 { _ = joins(next) }
    }

    private func width(_ row: [Reading], _ fit: Fit) -> CGFloat {
        row.reduce(0) { $0 + fit.width($1) } + fit.gap * CGFloat(max(0, row.count - 1))
    }

    private func make(_ fit: Fit) -> [Reading] {
        /// As many of Rime's as there's room for with `kept` left over at the end; one at least.
        func take(_ kept: CGFloat, without skipped: String? = nil) -> [Reading] {
            var out: [Reading] = [], at: CGFloat = 0
            for reading in own where !isShown(reading.text) && reading.text != skipped && out.count < fit.most + (apart && rows.isEmpty ? 1 : 0) {
                let to = at + (at > 0 ? fit.gap : 0) + fit.width(reading)
                guard out.isEmpty || to + (kept > 0 ? fit.gap + kept : 0) <= fit.room else { break }
                out.append(reading)
                at = to
            }
            return out
        }
        // The model's best goes last, unless it's among them already.
        let all = take(0)
        guard !apart else { return all }
        guard let best else { return rows.isEmpty && awaited ? take(fit.reserve) : all }
        guard !all.contains(where: { $0.text == best.text }) else { return all }
        let some = take(fit.width(best), without: best.text)
        if some.isEmpty || width(some, fit) + fit.gap + fit.width(best) <= fit.room { return some + [best] }
        return rows.isEmpty ? all : [best]  // (too long to go with another: the next row is its own)
    }

    /// Sees to it that `count` of Rime's not shown yet are known, if there are so many.
    private mutating func fetch(beyond count: Int) {
        while !ended, own.filter({ !isShown($0.text) }).count < count {
            let new = more(own.count, 12)
            ended = new.count < 12
            own += new.enumerated().map { Reading(text: $1, source: .rime(own.count + $0)) }
        }
    }

    /// Where Rime has a reading, if it does.
    func place(of reading: Reading) -> Int? {
        if case .rime(let i) = reading.source { return i }
        return own.firstIndex { $0.text == reading.text }
    }

    // MARK: Keys

    /// What a key does here.
    enum Act: Equatable {
        /// Show the next few, or those before; or change the word to the next, or the one before.
        case look(Int), step(Int)
        /// The word as it first stood, and what was beside it then.
        case restart
        /// Write the word; or this one.
        case word, write(Reading)
        /// Leave the word and go back among its letters.
        case letters
        /// Nothing: it means something here, but there's nothing for it to do.
        case nothing
    }

    /// What the key `sym` does, or nil if it isn't one for choosing. `keys`: those that pick the first, the
    /// second and so on. `pinyin`: the input is nothing else; in others (v1, cC1+2) figures and signs are part of it.
    /// `unseen`: the others have only just come up, and the key was on its way before they could be read.
    func act(_ sym: Int32, shift: Bool = false, keys: [String] = RimeState.digits, pinyin: Bool = true, unseen: Bool = false) -> Act? {
        switch sym {
        case Key.down, Key.pageDown: return .look(1)
        case Key.up, Key.pageUp: return .look(-1)
        case Key.equal where !shift && pinyin: return .look(1)
        case Key.minus where !shift && pinyin: return .look(-1)
        case Key.space where !shift: return .word
        // Among the letters, these are the caret's.
        case Key.right where !shift && !apart: return .step(1)
        case Key.left where !shift && !apart: return tried == nil && row == 0 ? .letters : .step(-1)
        case Key.home where !shift && !apart: return tried == nil && row == 0 ? nil : .restart
        case Key.tab where !shift:
            // The model's reading. While it's still being asked, or has none, nothing: what Tab does isn't to
            // depend on whether the answer has come yet.
            return models1st.map(Act.write) ?? (consulted ? .nothing : nil)
        default:
            // A number that none in sight has does nothing: it isn't to write what can't be seen.
            guard pinyin, let key = KeyMap.character(sym), let at = keys.firstIndex(of: key) else { return nil }
            return reading(at + 1, unseen: unseen).map(Act.write) ?? .nothing
        }
    }

    /// The reading with this number. Before the others have come into sight, by their order.
    func reading(_ number: Int, unseen: Bool = false) -> Reading? {
        guard number > 1 else { return number == 1 ? lead : nil }
        guard !rows.isEmpty, !unseen else { return own.filter { $0.text != lead.text }.dropFirst(number - 2).first }
        return sight.filter { $0.text != lead.text }.dropFirst(number - 2).first
    }

    /// The model's: the first of its in sight, or else its best.
    var models1st: Reading? { sight.first { $0.isModels || seconded($0) } ?? best }

    /// Shows the next few, or those before; before the first, back to the word as it stood. False when there
    /// is nowhere to go.
    mutating func look(_ way: Int) -> Bool {
        if way > 0 {
            guard !rows.isEmpty, after else { return false }
            row += 1
            return true
        }
        if row > 0 { row -= 1; return true }
        guard tried != nil else { return false }
        tried = nil
        return true
    }

    /// Changes the word to the next reading, or the one before. False when there is none that way.
    mutating func step(_ way: Int) -> Bool {
        let seen = tried.flatMap { one in sight.firstIndex { $0.text == one.text } }
        if way > 0 {
            if let first = sight.first(where: { $0.text != lead.text }), seen == nil {
                tried = first  // into those in sight
            } else if let seen, seen + 1 < sight.count {
                tried = sight[seen + 1]
            } else if rows.indices.contains(row + 1) {
                row += 1
                tried = sight.first
            } else if let next = own.first(where: { !isShown($0.text) && $0.text != lead.text }) ?? best {
                row = rows.count
                tried = next
            } else {
                return false
            }
            return true
        }
        guard let now = tried else {
            guard row > 0 else { return false }
            row = 0  // (looking further on: back to where the word is)
            return true
        }
        guard let seen else {
            row = rows.firstIndex { $0.contains { $0.text == now.text } } ?? 0
            return true
        }
        if seen > 0 {
            tried = sight[seen - 1].text == lead.text ? nil : sight[seen - 1]
        } else if row > 0 {
            row -= 1
            tried = sight.last
        } else {
            tried = nil
        }
        return true
    }

    /// Back to the beginning, as it first stood. False if that's where it is.
    mutating func restart() -> Bool {
        guard tried != nil || row > 0 else { return false }
        (tried, row) = (nil, 0)
        return true
    }

    /// Rime's highlight has moved by a key of its own (one the user has bound): the word goes with it.
    mutating func follow(_ place: Int) {
        guard let text = own.first(where: { $0.source == .rime(place) })?.text ?? more(place, 1).first else { return }
        tried = text == lead.text ? nil : Reading(text: text, source: .rime(place))
        if let at = rows.firstIndex(where: { $0.contains { $0.text == text } }) { row = at }
    }
}
