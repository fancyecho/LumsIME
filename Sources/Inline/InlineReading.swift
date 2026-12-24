import Foundation

/// What 描红 puts in the line for one state of the input: each piece with how sure it is.
struct InlineLine: Equatable {
    struct Piece: Equatable {
        var text: String
        /// 1: it stands. Less: it may still change with the next key, and is shown paler.
        var sure: Double
    }

    /// Chosen already, for the beginning of the input: written, so it keeps the page's own ink.
    var fixed = ""
    var pieces: [Piece] = []
    /// The letters of the syllable being typed, shown small after the caret; empty when there's
    /// nothing to add to what stands in the line.
    var letters = ""
    /// UTF-16 offset of the caret, when it isn't after everything.
    var caret: Int?
    /// The words would read otherwise by now, but the syllable that says so is still being typed, so
    /// what stood stays and the syllable shows as its letters. Not what Space writes: not for long.
    var held = false

    var text: String { fixed + pieces.map(\.text).joined() }
}

/// Reads Rime's state as a line of writing. It remembers what stood in the line a key ago, so that
/// letters which don't make a syllable yet leave the words before them alone: a consonant by itself
/// says nothing about them, and half a syllable says the wrong thing (现在, on its way through "xian
/// za", is 闲杂 for one key). What stands is read again when the syllable has closed.
struct InlineReader {
    private struct Stood {
        var input = "", fixed = "", text = ""

        /// The letters typed since, when `input` only goes on from it.
        func since(_ input: String, fixed: String) -> String? {
            fixed == self.fixed && input.count > self.input.count && input.hasPrefix(self.input) ? String(input.dropFirst(self.input.count)) : nil
        }
    }

    private var stood: Stood?
    /// What stood when the syllable being typed was begun.
    private var before: Stood? = Stood()
    /// What the words came to with that syllable still open, for when it closes.
    private var held: Stood?

    static let consonants: Set<String> = ["b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h", "j", "q", "x", "r", "z", "c", "s",
                                          "y", "w", "zh", "ch", "sh"]

    mutating func reset() { (stood, before, held) = (nil, Stood(), nil) }

    /// - `lead`: the word Space would take; `whole`: it stands for everything typed, though Rime
    ///   doesn't know it (an AI suggestion).
    /// - `settled`: the hand rests, or is choosing. Everything shows as it would be written.
    /// - `holds`: whether an open syllable may keep what stood from changing (see `InlineLine.held`).
    mutating func read(_ st: RimeState, lead: String?, whole: Bool = false, settled: Bool, holds: Bool = true) -> InlineLine {
        let preedit = st.preedit as NSString
        guard let lead, !lead.isEmpty, st.caret >= preedit.length else {
            // Nothing to choose from (letters Rime can't read, English), or the caret has gone back
            // among the letters to mend them: the letters themselves.
            let (text, caret) = Syllables.respace(st.preedit, caret: st.caret)
            reset()
            return InlineLine(pieces: [.init(text: text, sure: 1)], caret: caret < text.utf16.count ? caret : nil)
        }
        let segment = NSIntersectionRange(st.segment, NSRange(location: 0, length: preedit.length))
        let fixed = preedit.substring(to: segment.location)
        let typed = preedit.substring(with: segment), tail = whole ? "" : preedit.substring(from: NSMaxRange(segment))
        guard tail.isEmpty else {
            // The word covers only the beginning: the letters it leaves follow it as letters.
            let rest = Syllables.respace(tail.trimmingCharacters(in: .whitespaces), caret: 0).0
            return InlineLine(fixed: fixed, pieces: [.init(text: lead, sure: 1), .init(text: " " + rest, sure: 1)])
        }
        let syllables = Syllables.respace(typed, caret: 0).0.split(whereSeparator: { $0 == " " || $0 == "'" }).map(String.init)
        let last = syllables.last?.lowercased() ?? ""
        let characters = Array(lead)
        let now = Stood(input: st.input, fixed: fixed, text: lead)
        guard !settled else {
            (stood, held) = (now, nil)
            return InlineLine(fixed: fixed, pieces: [.init(text: lead, sure: 1)])
        }
        if Self.consonants.contains(last) {
            // One consonant is a letter, not a guess. The syllable before it has closed: what the words
            // came to with it now stands.
            for closed in [held, stood, before].compactMap({ $0 }) where !closed.text.isEmpty {
                guard let loose = closed.since(st.input, fixed: fixed) else { continue }
                (stood, before, held) = (closed, closed, nil)
                return InlineLine(fixed: fixed, pieces: Self.pieces(Array(closed.text), open: false) + [.init(text: loose, sure: 1)])
            }
            if characters.count == syllables.count, characters.allSatisfy(\.isHan) {
                // Consonants all the way back ("yg") are an abbreviation: letters, until the hand rests.
                let loose = syllables.reversed().prefix { Self.consonants.contains($0.lowercased()) }.count
                return InlineLine(fixed: fixed, pieces: Self.pieces(characters.dropLast(loose), open: false)
                                  + [.init(text: syllables.suffix(loose).joined(), sure: 1)])
            }
        }
        if !holds { before = nil }  // (shown as it is, it isn't taken back)
        // (Two characters for one syllable, 这家底啊 for "zhejiadia", is half of it read as another.)
        if !whole, let (from, letters) = open(st.input, fixed: fixed), !from.text.isEmpty,
           !lead.hasPrefix(from.text) || characters.count > from.text.count + 1 {
            (stood, before, held) = (from, from, now)
            return InlineLine(fixed: fixed, pieces: Self.pieces(Array(from.text), open: false) + [.init(text: Self.shown(letters), sure: 1)], held: true)
        }
        (stood, held) = (now, nil)
        guard characters.count == syllables.count else {
            return InlineLine(fixed: fixed, pieces: [.init(text: lead, sure: 1)], letters: Self.shown(last))
        }
        return InlineLine(fixed: fixed, pieces: Self.pieces(characters, open: Syllables.canGrow(last)), letters: Self.shown(last))
    }

    /// The syllable being typed, if more letters could still belong to it, and what stood before it. By
    /// the letters typed and not by Rime's division of them, which a guess at a typo changes too.
    private func open(_ input: String, fixed: String) -> (from: Stood, letters: String)? {
        guard let before, let letters = before.since(input, fixed: fixed) else { return nil }
        if Syllables.canGrow(letters) { return (before, letters) }
        // A syllable that begins with a vowel has no consonant to announce it.
        guard !Syllables.isWhole(letters), let stood, let next = stood.since(input, fixed: fixed),
              "aeo".contains(next.prefix(1)), Syllables.canGrow(next) else { return nil }
        return (stood, next)
    }

    /// How sure the last character is while its syllable may still grow, and once it's whole: paler than
    /// what stands, but never so pale that the one character worth checking is the hardest to read.
    static let growing = 0.72, whole = 0.88

    /// The last character is the paler one: those before it stand while it's being typed.
    static func pieces(_ characters: some BidirectionalCollection<Character>, open: Bool) -> [InlineLine.Piece] {
        guard let last = characters.last else { return [] }
        let firm = String(characters.dropLast())
        return (firm.isEmpty ? [] : [.init(text: firm, sure: 1)]) + [.init(text: String(last), sure: open ? growing : whole)]
    }

    private static func shown(_ letters: String) -> String { letters.replacingOccurrences(of: "v", with: "ü") }
}
