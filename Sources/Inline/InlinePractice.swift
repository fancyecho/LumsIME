import Foundation

/// A word to try 描红's keys on, without a text field or Rime. The keys go through InlineChoices as they do
/// when typing, so what the guide shows is what happens.
struct InlinePractice {
    static let before = "他守着一句", letters = "shi yan"
    private static let words = ["实验", "试验", "食盐", "失言", "石岩", "时延", "试演", "十堰", "视岩", "石砚", "适宴", "石燕", "世", "是", "时", "事", "十", "使", "式", "室", "试"]
    private static let model = "誓言"

    private(set) var choices = Self.fresh
    var stand = InlineNotes.Stand()
    /// What has been written for it, until it begins again.
    private(set) var written: String?
    /// The caret is among the letters, this far in.
    private(set) var caret: Int?

    private static var fresh: InlineChoices {
        InlineChoices(Array(words.prefix(7)), lead: .rime(0), suggestions: [model]) { from, count in Array(words.dropFirst(from).prefix(count)) }
    }

    /// What stands in the line.
    var line: String { written ?? (caret == nil ? choices.word.text : Self.letters) }

    mutating func again() { self = InlinePractice() }

    /// The other readings, laid out by the page.
    mutating func notes(at place: InlineNotes.Place, pick: @escaping (InlineNotes.Entry) -> Void) -> InlineNotes? {
        guard written == nil, caret == nil else { return nil }
        return .readings(&choices, &stand, at: place, pick: pick)
    }

    /// Presses a key, and says what it did; nil: nothing here goes by it.
    mutating func press(_ sym: Int32, ink: LumaInk) -> String? {
        if written != nil { again() }
        let red = ink.word, blue = ink.models
        if let caret {
            switch sym {
            case Key.left:
                self.caret = max(0, caret - 1)
                return L10n.t("practice.caret", fallback: "光标在拼音里：⌫ 删字母，补上对的，再按 → 出来")
            case Key.right:
                self.caret = caret + 1 < Self.letters.count ? caret + 1 : nil
                return self.caret == nil ? L10n.f("practice.out", fallback: "出来了，%@还是原来那个", red) : L10n.t("practice.caret", fallback: "光标在拼音里：⌫ 删字母，补上对的，再按 → 出来")
            case Key.escape: break
            default: return nil
            }
        }
        switch sym {
        case Key.enter, Key.keypadEnter:
            write(Self.letters.replacingOccurrences(of: " ", with: ""))
            return L10n.t("practice.return", fallback: "写下了字母本身")
        case Key.escape:
            again()
            return L10n.t("practice.escape", fallback: "不写了，什么都没留下（这里替你重新打了一遍）")
        default: break
        }
        let was = choices
        switch choices.act(sym) {
        case nil: return nil
        case .nothing: return L10n.f("practice.nothing", fallback: "眼前没有 %@ 号，所以什么也不写", KeyMap.character(sym) ?? "")
        case .word:
            write(choices.word.text)
            return L10n.f("practice.word", fallback: "写下了「%@」", was.word.text)
        case .write(let reading):
            write(reading.text)
            return reading.isModels ? L10n.f("practice.model", fallback: "写下了「%1$@」：%2$@的，是 AI 的读法", reading.text, blue)
                : L10n.f("practice.word", fallback: "写下了「%@」", reading.text)
        case .letters:
            caret = Self.letters.count - 1
            return L10n.f("practice.letters", fallback: "%@已经是最初那个，再往左就进了拼音，可以改字母", red)
        case .step(let way):
            guard choices.step(way) else { return L10n.t("practice.last", fallback: "后面没有了") }
            return L10n.f("practice.step", fallback: "%1$@换成了「%2$@」，按空格就写下它", red, choices.word.text)
        case .restart, .look:
            let looked = { if case .look(let way) = $0 { return way } else { return 0 } }(choices.act(sym))
            guard looked == 0 ? choices.restart() : choices.look(looked) else {
                return looked > 0 ? L10n.t("practice.last", fallback: "后面没有了") : L10n.t("practice.first", fallback: "已经是第一排了")
            }
            if choices.word != was.word { return L10n.f("practice.back", fallback: "%1$@变回最初的「%2$@」", red, choices.word.text) }
            return L10n.f("practice.look", fallback: "旁边换了一排，%@没动；编号还是从 2 数起", red)
        }
    }

    private mutating func write(_ text: String) { written = text }
}
