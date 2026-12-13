import AppKit

/// Release notes as the update prompt shows them: in the reader's language only (the notes pair
/// each 中文 line with its English one), up to where the install instructions begin, with
/// Markdown's bold and code spans styled instead of shown as asterisks and backticks.
enum ReleaseNotes {
    struct Line: Equatable {
        var text: String
        var bullet = false
        /// The headline: the first line, above the bullets.
        var lead = false
    }

    static func lines(_ notes: String, chinese: Bool) -> [Line] {
        var all: [Line] = []
        var kept: [Line] = []
        for raw in notes.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            // What follows is how to install (the auto-update note, the get.sh line, the checksum).
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("SHA-256") || trimmed.contains("自动更新")
                || trimmed.localizedCaseInsensitiveContains("update themselves") { break }
            guard !trimmed.isEmpty else { continue }
            let marked = trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ")
            // An indented line under a bullet is that bullet in the other language.
            let bullet = marked || raw.first == " "
            let line = Line(text: marked ? String(trimmed.dropFirst(2)) : trimmed, bullet: bullet)
            all.append(line)
            if isChinese(line.text) == chinese { kept.append(line) }
        }
        var lines = kept.isEmpty ? all : kept  // not bilingual: show it as it is
        if let first = lines.indices.first, !lines[first].bullet { lines[first].lead = true }
        return lines
    }

    /// Mostly Chinese: one character carries about as much as three Latin letters, so an English
    /// line naming 柔光 or 流光 still counts as English.
    static func isChinese(_ text: String) -> Bool {
        let han = text.unicodeScalars.filter { $0.properties.isIdeographic }.count
        let latin = text.unicodeScalars.filter { $0.isASCII && $0.properties.isAlphabetic }.count
        return han > 0 && han * 3 >= latin
    }

    static func attributed(_ notes: String, chinese: Bool) -> NSAttributedString {
        let body = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize + 1)
        let out = NSMutableAttributedString()
        for (i, line) in lines(notes, chinese: chinese).enumerated() {
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = line.lead ? 8 : 5
            paragraph.lineSpacing = 1.5
            let font = line.lead ? NSFont.systemFont(ofSize: body.pointSize, weight: .semibold) : body
            var text = inline(line.text, font: font)
            if line.bullet {
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 12)]
                paragraph.headIndent = 12
                let mark = NSMutableAttributedString(string: "•\t", attributes: [.font: font, .foregroundColor: NSColor.tertiaryLabelColor])
                mark.append(text)
                text = mark
            }
            let range = NSRange(location: 0, length: text.length)
            let styled = NSMutableAttributedString(attributedString: text)
            styled.addAttribute(.paragraphStyle, value: paragraph, range: range)
            if i > 0 { out.append(NSAttributedString(string: "\n")) }
            out.append(styled)
        }
        return out
    }

    /// One line's Markdown: **bold** and `code`, with links and the rest as plain text.
    private static func inline(_ text: String, font: NSFont) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        }
        let out = NSMutableAttributedString()
        for run in parsed.runs {
            let piece = String(parsed[run.range].characters)
            var runFont = font
            var color = NSColor.labelColor
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.stronglyEmphasized) { runFont = NSFont.systemFont(ofSize: font.pointSize, weight: .semibold) }
                if intent.contains(.code) {
                    runFont = NSFont.monospacedSystemFont(ofSize: font.pointSize - 1, weight: .regular)
                    color = .secondaryLabelColor
                }
            }
            out.append(NSAttributedString(string: piece, attributes: [.font: runFont, .foregroundColor: color]))
        }
        return out
    }
}
