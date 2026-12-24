import Foundation

/// Pinyin syllables, pre-extracted at build time into `syllables.txt` (~410 entries, ~2 KB)
/// with fallback to `cn_dicts/8105.dict.yaml`, and warmed up off the main thread at launch.
enum Syllables {
    private static let table: (all: Set<String>, prefixes: Set<String>, open: Set<String>) = {
        let all = loadAll()
        var prefixes = Set<String>(), open = Set<String>()
        prefixes.reserveCapacity(all.count * 4)
        for syllable in all {
            for n in 1...syllable.count { prefixes.insert(String(syllable.prefix(n))) }
            for n in 1..<max(syllable.count, 1) { open.insert(String(syllable.prefix(n))) }
        }
        return (all, prefixes, open)
    }()

    private static func loadAll() -> Set<String> {
        let compact = LumaPaths.shared + "/syllables.txt"
        if let text = try? String(contentsOfFile: compact, encoding: .utf8) {
            let items = text.split(separator: "\n").map(String.init)
            if !items.isEmpty { return Set(items) }
        }
        let path = LumaPaths.shared + "/cn_dicts/8105.dict.yaml"
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        var set = Set<String>()
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: "\t")
            if fields.count >= 2, !line.hasPrefix("#") { set.insert(String(fields[1])) }
        }
        return set
    }

    /// Loads the syllable table on a background queue so the first keystroke never blocks on disk I/O.
    static func warmUp() {
        DispatchQueue.global(qos: .userInitiated).async { _ = table.all.count }
    }

    static func isWhole(_ syllable: String) -> Bool { table.all.contains(syllable) }

    /// Whether a longer syllable begins with this one ("gu": gua, guang).
    static func canGrow(_ syllable: String) -> Bool { table.open.contains(syllable) }

    /// Re-spaces collapsed chunks in a preedit ("jin tian qizhenhao" → "jin tian qi zhen hao"),
    /// moving a UTF-16 caret along with the inserted spaces.
    static func respace(_ preedit: String, caret: Int) -> (String, Int) {
        var out = ""
        var newCaret = caret
        var consumed = 0  // UTF-16 units of the original preedit already copied
        var chunk = ""
        func flush() {
            guard !chunk.isEmpty else { return }
            let pieces = chunk.unicodeScalars.allSatisfy({ $0.isASCII }) ? split(chunk) : [chunk]
            var offset = 0
            for (i, piece) in pieces.enumerated() {
                if i > 0 {
                    out += " "
                    if caret > consumed + offset { newCaret += 1 }
                }
                out += piece
                offset += piece.utf16.count
            }
            consumed += chunk.utf16.count
            chunk = ""
        }
        for ch in preedit {
            if ch == " " || ch == "'" {
                flush()
                out.append(ch)
                consumed += 1
            } else {
                chunk.append(ch)
            }
        }
        flush()
        return (out, newCaret)
    }

    /// Splits a chunk into the fewest whole syllables, letting the last piece be a syllable
    /// still being typed. Returns the chunk unchanged when no split fits.
    static func split(_ chunk: String) -> [String] {
        let all = table.all
        let prefixes = table.prefixes
        let lower = chunk.lowercased()
        guard !all.isEmpty, chunk.count > 1, !all.contains(lower) else { return [chunk] }
        let chars = Array(chunk)
        let n = chars.count
        // best[i]: fewest pieces covering chars[i...]
        var best = [[String]?](repeating: nil, count: n + 1)
        best[n] = []
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: min(n, i + 6), to: i, by: -1) {
                let piece = String(chars[i..<j])
                let key = piece.lowercased()
                guard all.contains(key) || (j == n && prefixes.contains(key)), let tail = best[j] else { continue }
                if best[i] == nil || tail.count + 1 < best[i]!.count { best[i] = [piece] + tail }
            }
        }
        return best[0] ?? [chunk]
    }
}
