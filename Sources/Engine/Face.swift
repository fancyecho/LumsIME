import AppKit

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

/// The input as it stands, and what there is to say about it: all a face has to go on.
struct Composition {
    /// As Rime has it, with the page of candidates that's up there.
    var state = RimeState()
    var suggestions: AISuggestions?
    /// The model is being asked right now.
    var asking = false
    /// The model has been or will be asked about this input, and hasn't answered.
    var awaited = false
    /// The candidate (by its place on the page) the user usually picks after the text before the caret.
    var habit: Int?

    /// Not when it has been moved back among the letters, to mend them.
    var caretAtEnd: Bool { state.caret >= state.preedit.utf16.count }
}

/// Which word leads, the one Space will take: a candidate of Rime's, or the model's best reading. The same
/// whichever way the words are shown.
enum Lead: Equatable {
    case rime(Int), model

    /// Only what is known the moment a key is pressed may decide it:
    ///   1. an AI suggestion the user picked before for this pinyin;
    ///   2. a word the user usually picks after the text before the caret (`habit`);
    ///   3. the model's first reading, already at hand (asked before with the same text before
    ///      the caret), when Rime only assembled its first choice from pieces or the model was
    ///      sure of it from the text before;
    ///   4. otherwise Rime's own first choice.
    static func of(_ texts: [String], firstComposed: Bool, suggestions: AISuggestions?, habit: Int?) -> Lead {
        let first = suggestions?.texts.first.map { text in texts.firstIndex(of: text).map(Lead.rime) ?? .model }
        var leader = Lead.rime(0)
        if let s = suggestions, s.atHand, let first {
            if s.remembered {
                leader = first
            } else if habit == nil, first != .rime(0), firstComposed || (s.sure && s.withContext) {
                leader = first
            }
        }
        if let habit, texts.indices.contains(habit), leader == .rime(0), suggestions?.remembered != true {
            leader = .rime(habit)
        }
        return leader
    }
}

/// One way of showing the word being typed and choosing from what it could be: the candidate bar, or
/// 描红. The engine turns keys into input, keeps what Rime and the model make of it, and writes the
/// outcome; a face shows that and says what the keys that choose do. The two know nothing of each
/// other (scripts/check_split.sh sees to it), so either can be worked on alone.
@MainActor
protocol Face: AnyObject {
    /// Its candidates stand one under another.
    var vertical: Bool { get }
    /// The word Space would take, when it's a reading of the model's that Rime doesn't have; nil when it's
    /// the candidate Rime has highlighted.
    var standing: String? { get }
    /// An input begins. `caret`: where, asked before anything is put in the line; nil when something
    /// has just been written, and the field can't have caught up.
    func begin(caret: NSRect?)
    /// Shows the input after a key; `news`: nothing was typed, there's something new to say about it.
    func show(_ input: Composition, news: Bool)
    /// A key while something is being composed: whether it's dealt with, or nil for Rime to have it.
    func key(_ sym: Int32, _ flags: NSEvent.ModifierFlags, _ input: Composition) -> Bool?
    /// `text` has gone into the page. `quiet`: not because the user chose it (focus is leaving).
    func wrote(_ text: String, quiet: Bool)
    /// Nothing is being composed any more: whatever is still up comes down.
    func leave()
    /// Says at `caret` which mode it is now (中 or A), or something about Luma itself. False: it can't.
    func sign(chinese: Bool, near caret: NSRect) -> Bool
    func say(_ text: String, near caret: NSRect) -> Bool
}

extension NSRect {
    /// A caret at a place there is, as far as can be told: some fields answer with nothing.
    @MainActor var isOnScreen: Bool {
        origin != .zero && NSScreen.screens.contains { $0.frame.insetBy(dx: -2, dy: -2).contains(origin) }
    }
}
