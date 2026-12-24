import Foundation

/// The small reading line above the candidates: tone-marked pinyin for the highlighted
/// candidate, followed by the raw syllables it doesn't cover yet. Syllables a typo correction
/// changed are flagged so the panel can tint them.
struct PinyinHeader: Equatable {
    struct Syllable: Equatable {
        var text: String
        var corrected = false
    }

    var lead: [Syllable] = []
    var rest = ""

    static func make(preedit: String, candidate: String, corrected: String? = nil) -> PinyinHeader {
        // Rime shows already-selected segments as Hanzi at the front; keep only the raw syllables.
        // When a shorter candidate is highlighted, Rime leaves the uncovered tail as one chunk
        // ("qizhenhao"), so re-split every chunk into syllables.
        let raw = preedit
            .split(whereSeparator: { $0 == " " || $0 == "'" })
            .map(String.init)
            .filter { $0.unicodeScalars.allSatisfy { $0.isASCII || $0 == "ü" } }
            .flatMap(Syllables.split)

        let hanzi = candidate.unicodeScalars.filter { $0.properties.isIdeographic }
        guard !hanzi.isEmpty, hanzi.count == candidate.unicodeScalars.count else {
            return PinyinHeader(rest: raw.joined(separator: " "))
        }

        // For a correction, what the word really reads takes the place of what was typed.
        let intended = corrected?.split(separator: " ").map(String.init)
        let toned = tonedSyllables(candidate)
        var lead: [Syllable] = []
        for (i, syllable) in toned.enumerated() {
            let typed = i < raw.count ? raw[i] : nil
            let reading = intended.flatMap { i < $0.count ? $0[i] : nil } ?? typed
            var fixed = false
            if let typed, let intended, i < intended.count {
                let a = plain(intended[i]), b = plain(typed)
                fixed = !(a == b || (i == raw.count - 1 && a.hasPrefix(b)))
            }
            let text: String
            if let reading, !plain(syllable).hasPrefix(plain(reading)) {
                text = reading  // polyphone the transform got wrong; trust the reading
            } else {
                text = syllable
            }
            lead.append(Syllable(text: text, corrected: fixed))
        }
        let rest = raw.count > toned.count ? raw[toned.count...].joined(separator: " ") : ""
        return PinyinHeader(lead: lead, rest: rest)
    }

    private static let cacheLock = NSLock()
    private static var cache: [String: [String]] = [:]

    private static func tonedSyllables(_ text: String) -> [String] {
        if let hit = cacheLock.withLock({ cache[text] }) { return hit }
        let s = NSMutableString(string: text)
        CFStringTransform(s, nil, kCFStringTransformMandarinLatin, false)
        var parts = (s as String).split(separator: " ").map(String.init)
        if parts.count != text.count {
            // Whole-phrase transform merged or split syllables; fall back to per-character.
            parts = text.map { ch -> String in
                let one = NSMutableString(string: String(ch))
                CFStringTransform(one, nil, kCFStringTransformMandarinLatin, false)
                return one as String
            }
        }
        cacheLock.withLock {
            if cache.count > 2000 { cache.removeAll() }
            cache[text] = parts
        }
        return parts
    }

    private static func plain(_ s: String) -> String {
        (s.applyingTransform(.stripDiacritics, reverse: false) ?? s)
            .lowercased()
            .replacingOccurrences(of: "v", with: "u")
    }
}
