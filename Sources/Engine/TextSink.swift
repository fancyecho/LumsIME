import AppKit

/// Where the engine writes text: an IMK client in production, an NSTextView in the playground.
@MainActor
protocol TextSink: AnyObject {
    func insert(_ text: String)
    func setMarked(_ text: NSAttributedString, caret: Int)
    func caretRect() -> NSRect
    /// The caret as a word is about to begin, before anything is put in the line.
    func wordBegins() -> NSRect
    func markedAttributes() -> [NSAttributedString.Key: Any]
    /// Up to `count` characters just before the caret (or the text being composed), read from
    /// the document; nil when the app doesn't share it.
    func textBeforeCaret(_ count: Int) -> String?
    /// For 描红 (see InlineComposer): where the text being composed stands, as the field tells it.
    func inlineAnswers(_ text: String, start: NSRect?, window: NSRect?) -> InlineAnswers
    /// The window the field is in, given a point in it, and where that window is later on.
    func pageWindow(at point: CGPoint) -> PageWindow?
    func pageFrame(of id: CGWindowID) -> NSRect?
    /// What comes after the caret.
    func following() -> InlineFollowing
    /// Where the next line of writing stands below the caret's, when the field tells it.
    func nextLine() -> NSRect?
    /// The size of the type at the caret, when the field tells it.
    func fontSize() -> CGFloat?
    /// How far past its answers the last character may reach.
    var slack: CGFloat { get }
    /// It draws a line of its own under text being composed.
    var underlines: Bool { get }
    /// Attributes that leave the composed text as plain as the rest.
    func plainAttributes() -> [NSAttributedString.Key: Any]
    /// All it answers, in numbers, for the log.
    func inventory(length: Int) -> String
}

/// A sink that can't be asked anything gets the candidate bar.
extension TextSink {
    func wordBegins() -> NSRect { caretRect() }
    func inlineAnswers(_ text: String, start: NSRect?, window: NSRect?) -> InlineAnswers { InlineAnswers() }
    func pageWindow(at point: CGPoint) -> PageWindow? { PageWindow.at(point) }
    func pageFrame(of id: CGWindowID) -> NSRect? { PageWindow.frame(of: id) }
    func following() -> InlineFollowing { .unknown }
    func nextLine() -> NSRect? { nil }
    func fontSize() -> CGFloat? { nil }
    var slack: CGFloat { 0 }
    var underlines: Bool { false }
    func plainAttributes() -> [NSAttributedString.Key: Any] { markedAttributes() }
    func inventory(length: Int) -> String { "" }
}
