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

    var text: String { fixed + pieces.map(\.text).joined() }
}

/// Reads Rime's state as a line of writing. It remembers what stood in the line a key ago, so a
/// consonant by itself, which says nothing about the words before it, doesn't change them.
struct InlineReader {
    private var stood: (input: String, fixed: String, text: String)?

    static let consonants: Set<String> = ["b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h", "j", "q", "x", "r", "z", "c", "s",
                                          "y", "w", "zh", "ch", "sh"]

    mutating func reset() { stood = nil }

    /// - `lead`: the word Space would take; `whole`: it stands for everything typed, though Rime
    ///   doesn't know it (an AI suggestion).
    /// - `settled`: the hand rests, or is choosing. Everything shows as it would be written.
    mutating func read(_ st: RimeState, lead: String?, whole: Bool = false, settled: Bool) -> InlineLine {
        let preedit = st.preedit as NSString
        guard let lead, !lead.isEmpty, st.caret >= preedit.length else {
            // Nothing to choose from (letters Rime can't read, English), or the caret has gone back
            // among the letters to mend them: the letters themselves.
            let (text, caret) = Syllables.respace(st.preedit, caret: st.caret)
            stood = nil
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
        guard !settled else {
            stood = (st.input, fixed, lead)
            return InlineLine(fixed: fixed, pieces: [.init(text: lead, sure: 1)])
        }
        if Self.consonants.contains(last) {
            // One consonant is a letter, not a guess.
            var kept = ""
            if let stood, stood.fixed == fixed, st.input.hasPrefix(stood.input) {
                kept = stood.text
                let loose = String(st.input.dropFirst(stood.input.count))
                return InlineLine(fixed: fixed, pieces: Self.pieces(Array(kept), open: false) + [.init(text: loose, sure: 1)])
            }
            if characters.count == syllables.count, characters.allSatisfy(\.isHan) {
                // Consonants all the way back ("yg") are an abbreviation: letters, until the hand rests.
                let loose = syllables.reversed().prefix { Self.consonants.contains($0.lowercased()) }.count
                kept = String(characters.dropLast(loose))
                return InlineLine(fixed: fixed, pieces: Self.pieces(Array(kept), open: false)
                                  + [.init(text: syllables.suffix(loose).joined(), sure: 1)])
            }
        }
        stood = (st.input, fixed, lead)
        guard characters.count == syllables.count else {
            return InlineLine(fixed: fixed, pieces: [.init(text: lead, sure: 1)], letters: Self.shown(last))
        }
        return InlineLine(fixed: fixed, pieces: Self.pieces(characters, open: Syllables.canGrow(last)), letters: Self.shown(last))
    }

    /// The nearer to the caret, the paler: the last character while its syllable may still grow, and
    /// the one before it, whose neighbour is still open.
    static func pieces(_ characters: [Character], open: Bool) -> [InlineLine.Piece] {
        guard let last = characters.last else { return [] }
        var out: [InlineLine.Piece] = []
        let firm = characters.dropLast(open ? 2 : 1)
        if !firm.isEmpty { out.append(.init(text: String(firm), sure: 1)) }
        if open, characters.count > 1 { out.append(.init(text: String(characters[characters.count - 2]), sure: 0.86)) }
        out.append(.init(text: String(last), sure: open ? 0.56 : 0.8))
        return out
    }

    private static func shown(_ letters: String) -> String { letters.replacingOccurrences(of: "v", with: "ü") }
}
