import AppKit

/// 描红: what stands in the line, and whether a field's answers can be believed. The numbers are what
/// real fields answered (AppKit, WebKit, Electron 43, Qt as its source has it).
@MainActor
func inlineTests(_ check: (@autoclosure () -> Bool, String) -> Void) {
    let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
    func answers(_ marked: Int?, _ runs: [(CGFloat, CGFloat, CGFloat, CGFloat, Range<Int>)], last: NSRect? = nil, start: NSRect? = nil, window: NSRect? = nil) -> InlineAnswers {
        InlineAnswers(marked: marked, runs: runs.map { .init(rect: NSRect(x: $0.0, y: $0.1, width: $0.2, height: $0.3), range: $0.4) }, last: last, start: start,
                      window: window, screens: [screen])
    }
    func edges(_ marked: Int?, _ places: [(CGFloat, CGFloat, CGFloat)], start: NSRect? = nil, em: CGFloat? = nil, type: CGFloat? = nil) -> InlineAnswers {
        InlineAnswers(marked: marked, edges: places.enumerated().map { .init(rect: NSRect(x: $1.0, y: $1.1, width: 1, height: $1.2), at: $0) }, start: start,
                      type: type, em: em, screens: [screen])
    }
    func verdict(_ text: String, _ a: InlineAnswers) -> String {
        switch InlineFit.judge(text, a) {
        case .success(let g): return "\(g.source)"
        case .failure(let refusal): return refusal.why.rawValue
        }
    }
    let start = NSRect(x: 100, y: 500, width: 0, height: 20)
    check(verdict("月光", answers(2, [(100, 500, 33, 20, 0..<2)], last: NSRect(x: 117, y: 500, width: 16, height: 20), start: start)) == "asked", "fit: a web field")
    check(verdict("月光", answers(2, [(92, 709, 47, 33, 0..<2)], last: NSRect(x: 116, y: 709, width: 23, height: 33))) == "asked", "fit: Electron's rounded numbers")
    check(verdict("再去吃那家很好吃的早饭好不好呀我", answers(17, [(67, 711, 305, 24, 0..<17)])) == "notShown", "fit: a length that isn't Luma's text")
    check(verdict("再去吃那家很好吃的早饭好不好呀我们", answers(17, [(67, 711, 305, 24, 0..<17)])) == "asked", "fit: Electron, seventeen characters")
    check(verdict("这时候我才发现", answers(7, [(500, 520, 64, 19, 0..<4), (40, 501, 48, 19, 4..<7)], last: NSRect(x: 72, y: 501, width: 16, height: 19))) == "asked", "fit: a word over two lines")
    check(verdict("n", answers(1, [(100, 500, 9, 20, 0..<1)], start: start)) == "asked", "fit: the first letter")
    check(verdict("月光", answers(2, [(132, 500, 1, 22, 0..<2)], start: start)) == "travelled", "fit: a caret that has moved on tells it too (Qt)")
    check(verdict("月光", answers(2, [(100, 500, 1, 22, 0..<2)], start: start)) == "stuck", "fit: a caret that hasn't moved")
    check(verdict("月光", answers(2, [(20, 470, 1, 22, 0..<2)], start: start)) == "stuck", "fit: a caret on another line proves nothing")
    check(verdict("月光", answers(2, [(0, 0, 0, 0, 0..<2)])) == "silent", "fit: no answer")
    check(verdict("月光", answers(nil, [])) == "notShown", "fit: nothing is being composed there")
    check(verdict("月光", answers(2, [(100, 500, 400, 20, 0..<2)])) == "nonsense", "fit: no two characters are that wide")
    check(verdict("月光", answers(2, [(100, 500, 33, 20, 0..<2)], last: NSRect(x: 180, y: 500, width: 16, height: 20))) == "nonsense", "fit: a field that contradicts itself")
    check(verdict("月光", answers(2, [(-5000, 500, 33, 20, 0..<2)])) == "elsewhere", "fit: a field kept off the screen")
    check(verdict("月光", answers(2, [(900, 500, 33, 20, 0..<2)], window: NSRect(x: 50, y: 100, width: 600, height: 700))) == "elsewhere", "fit: text beyond its window")

    // Character by character, with the numbers real apps gave through the system (2026-12-24)
    let claude = NSRect(x: 117, y: 802, width: 1, height: 24)
    if case .success(let g) = InlineFit.judge("月光", edges(2, [(117, 803, 22), (133, 803, 22)], start: claude)) {
        check(g.source == .edges && g.em == 16 && g.runs[0].rect == NSRect(x: 117, y: 803, width: 32, height: 22) && g.sure, "edges: Electron (got \(g))")
        check(g.rects(1..<2, in: "月光") == [NSRect(x: 133, y: 803, width: 16, height: 22)], "edges: a character has its own place")
    } else {
        check(false, "edges: Electron")
    }
    check(verdict("月", edges(1, [(60, 864, 12)], start: claude)) == "nonsense", "edges: Electron asked too soon")
    if case .success(let g) = InlineFit.judge("月光", edges(2, [(130, 530, 21)], start: NSRect(x: 130, y: 531, width: 1, height: 20), type: 17)) {
        check(!g.sure && g.runs[0].rect.width == 34 && g.rects(1..<2, in: "月光")[0].minX == 147, "edges: Safari doesn't tell the newest character yet, it follows on (got \(g))")
    } else {
        check(false, "edges: Safari")
    }
    check(verdict("月光", edges(2, [(178, 638, 23), (194, 638, 23)], start: NSRect(x: 178, y: 640, width: 1, height: 19.5))) == "edges", "edges: Zen")
    check(verdict("月光", edges(2, [(500, 499, 22)], start: start)) == "nonsense", "edges: a caret further on than two characters reach")
    check(verdict("月光", edges(2, [(100, 499, 22), (100, 499, 22)], start: start)) == "stuck", "edges: the same place for both")
    check(verdict("月光", edges(2, [(100, 499, 22), (300, 499, 22)], start: start)) == "nonsense", "edges: no character is that wide")
    check(verdict("月光", edges(2, [(133, 499, 22)], start: start)) == "travelled", "edges: the caret's place, not the character's")
    check(verdict("月", edges(nil, [(100, 499, 22)], start: start)) == "notShown", "edges: one place alone doesn't show that text is there")
    check(verdict("月光", edges(2, [(84, 499, 22), (100, 499, 22)], start: start)) == "edges", "edges: centred text begins further left")
    if case .success(let g) = InlineFit.judge("月光里", edges(3, [(700, 500, 22), (716, 500, 22), (60, 474, 22)], start: NSRect(x: 700, y: 500, width: 1, height: 22))) {
        check(g.runs.map(\.range) == [0..<2, 2..<3] && g.end == NSRect(x: 60, y: 474, width: 16, height: 22), "edges: a word over two lines (got \(g.runs))")
        check(g.rects(1..<3, in: "月光里").count == 2, "edges: and its rectangles")
    } else {
        check(false, "edges: a word over two lines")
    }
    if case .success(let g) = InlineFit.judge("月g", edges(2, [(100, 499, 22)], start: start, em: 16)) {
        check(abs(g.end.maxX - 124.96) < 0.01 && g.foreseen("月光", slack: 0)?.end.maxX == 132, "edges: letters follow by their measure, and the next word by its")
    } else {
        check(false, "edges: a letter at the end")
    }

    if case .success(let g) = InlineFit.judge("月光guang", answers(7, [(100, 500, 78, 20, 0..<7)])) {
        let first = g.rects(0..<1, in: "月光guang")[0], both = g.rects(0..<2, in: "月光guang")[0]
        check(abs(first.width - 16) < 1.5 && abs(both.width - first.width * 2) < 0.01, "fit: characters share the line by their widths (got \(first.width))")
    } else {
        check(false, "fit: characters and letters together")
    }

    // How an app has done
    let defaults = UserDefaults(suiteName: "luma.inline.test")!
    defaults.removePersistentDomain(forName: "luma.inline.test")
    var version = "1"
    let apps = InlineApps(defaults: defaults, version: { _ in version })
    check(apps.worthTrying("a"), "apps: an unknown one is tried")
    apps.note(.silent, in: "a")
    check(apps.worthTrying("a"), "apps: one failure may be chance")
    apps.note(.silent, in: "a")
    check(!apps.worthTrying("a") && InlineApps(defaults: defaults, version: { _ in version }).record("a")?.why == .silent, "apps: two, and it's remembered")
    version = "2"
    check(apps.worthTrying("a"), "apps: asked afresh after an update")
    check({ var r = InlineRecord(); r.note(.stuck); r.note(.stuck); let now = r.hopeless; r.day! -= 1; return now && !r.hopeless }(), "apps: and the next day")
    apps.note(nil, in: "b"); apps.note(.stuck, in: "b"); apps.note(.stuck, in: "b"); apps.note(.stuck, in: "b")
    check(apps.worthTrying("b"), "apps: one that has managed it is always tried")
    apps.choose(.bar, for: "b")
    check(!apps.worthTrying("b") && apps.barApps == ["b"], "apps: the user's word goes first")
    check(!apps.worthTrying("com.apple.Spotlight"), "apps: a launcher keeps the letters")
    apps.choose(.inline, for: "com.apple.Spotlight")
    check(apps.worthTrying("com.apple.Spotlight"), "apps: unless the user says so")
    defaults.removePersistentDomain(forName: "luma.inline.test")

    // What stands in the line
    func state(_ input: String, _ preedit: String, _ segment: NSRange? = nil) -> RimeState {
        var st = RimeState()
        (st.input, st.preedit, st.caret) = (input, preedit, preedit.utf16.count)
        st.segment = segment ?? NSRange(location: 0, length: preedit.utf16.count)
        return st
    }
    var reader = InlineReader()
    check(reader.read(state("y", "y"), lead: "一", settled: false).text == "y", "line: one consonant is a letter")
    let yue = reader.read(state("yue", "yue"), lead: "月", settled: false)
    check(yue.text == "月" && yue.pieces.last!.sure < 1 && yue.letters == "yue", "line: the last character is still pale, its letters beside it")
    check(reader.read(state("yueg", "yue g"), lead: "余额", settled: false).text == "月g", "line: a lone consonant changes nothing before it")
    let guang = reader.read(state("yueguang", "yue guang"), lead: "月光", settled: false)
    check(guang.text == "月光" && guang.pieces.map(\.sure) == [1, InlineReader.whole], "line: a finished syllable is surer (got \(guang.pieces))")
    check(reader.read(state("yueg", "yue g"), lead: "月光", settled: true).text == "月光", "line: at rest, exactly what Space writes")
    // xianzai: 现在, 闲杂 for one key, 现在 again
    reader.reset()
    _ = reader.read(state("xian", "xian"), lead: "现", settled: false)
    _ = reader.read(state("xianz", "xian z"), lead: "现在", settled: false)
    let half = reader.read(state("xianza", "xian za"), lead: "闲杂", settled: false)
    check(half.text == "现za" && half.held, "line: half a syllable changes nothing before it (got \(half.text))")
    let other = reader.read(state("xianzaj", "xian za j"), lead: "闲杂级", settled: false)
    check(other.text == "闲杂j" && !other.held, "line: once it has closed, the words read as they came to (got \(other.text))")
    reader.reset()
    _ = reader.read(state("xian", "xian"), lead: "现", settled: false)
    _ = reader.read(state("xianza", "xian za"), lead: "闲杂", settled: false)
    check(reader.read(state("xianza", "xian za"), lead: "闲杂", settled: false, holds: false).text == "闲杂", "line: and if no more of it comes, what Space writes")
    check(reader.read(state("xianzai", "xian zai"), lead: "现在", settled: false).text == "现在", "line: a whole syllable is read at once")
    reader.reset()
    _ = reader.read(state("fang", "fang"), lead: "放", settled: false)
    check(reader.read(state("fanga", "fan ga"), lead: "饭嘎", settled: false).text == "放a", "line: whichever way Rime divides them")
    check(reader.read(state("fangan", "fang an"), lead: "方案", settled: false, holds: false).text == "方案", "line: 方案, once an has had its time")
    reader.reset()
    _ = reader.read(state("woba", "wo ba"), lead: "我把", settled: false)
    _ = reader.read(state("wobah", "wo ba h"), lead: "我把", settled: false)
    check(reader.read(state("wobahu", "wu bao hu"), lead: "无保护", settled: false).text == "我把hu", "line: a guess at a typo waits for the whole syllable")
    check(reader.read(state("wobah", "wo ba h"), lead: "我把", settled: false).text == "我把h", "line: and taking a letter back brings nothing else")
    reader.reset()
    let part = reader.read(state("yueguang", "月guang", NSRange(location: 1, length: 5)), lead: "光", settled: true)
    check(part.fixed == "月" && part.text == "月光", "line: what's chosen already is apart (got \(part))")
    let short = reader.read(state("yueguang", "yue guang", NSRange(location: 0, length: 3)), lead: "月", settled: true)
    check(short.text == "月 guang", "line: letters a short choice leaves over stay as letters (got \(short.text))")
    reader.reset()
    check(reader.read(state("yg", "y g"), lead: "一个", settled: false).text == "yg", "line: an abbreviation shows its letters while typing")
    check(reader.read(state("hello", "hello"), lead: nil, settled: false).text.replacingOccurrences(of: " ", with: "") == "hello", "line: no candidates, the letters")
    // What comes after the caret
    struct Page: PageClient {
        var document: String, composed: NSRange, caret: Int
        var lifted: Bool? { get { nil } nonmutating set {} }
        func composedRange() -> NSRange { composed }
        func selection() -> NSRange { NSRange(location: caret, length: 0) }
        func rect(of range: NSRange) -> (rect: NSRect, covered: NSRange) { (.zero, range) }
        func line(at index: Int) -> (rect: NSRect, font: NSFont?) { (.zero, nil) }
        func text(in range: NSRange) -> String? {
            let all = document as NSString
            return range.location < all.length ? all.substring(with: NSIntersectionRange(range, NSRange(location: 0, length: all.length))) : nil
        }
        func refresh() -> Bool { true }
    }
    func after(_ document: String, _ composed: Int, _ caret: Int = 5) -> InlineFollowing {
        Page(document: document, composed: NSRange(location: composed, length: 2), caret: caret).following()
    }
    check(after("昨晚的月光", 3) == .nothing, "after: nothing")
    check(after("昨晚的月光", 0) == .nothing, "after: nothing, though Chromium says it's composed from the beginning")
    check(after("昨晚的月光很好看", 3) == .tail && after("昨晚的月光很好看\n", 3) == .tail, "after: the end of all there is")
    check(after("昨晚的月光很好看\n楼下的猫", 3) == .writing, "after: more, and a line below")
    check(after("昨晚的月光\n楼下的猫", 3) == .newLine, "after: a line below")

    check(abs(InlineComposer.hold([0.1, 0.1, 0.1]) - 0.16) < 0.001 && InlineComposer.hold([0.4, 0.5, 0.6]) == 0.28, "hold: about a key's time")
    check(InlineNotes.brief("线性代数是合适", beside: "线性代数是合适") == "线性代数是合适", "notes: the word itself, whole")
    choiceTests(check)
    noteTests(check)
}

/// What stands beside the word, and where.
@MainActor
private func noteTests(_ check: (@autoclosure () -> Bool, String) -> Void) {
    check(InlineNotes.brief("越广", beside: "月光") == "越广", "notes: a short one is whole")
    check(InlineNotes.brief("线性代数是何时", beside: "线性代数是合适") == "⋯是何时", "notes: a long one, where it differs (got \(InlineNotes.brief("线性代数是何时", beside: "线性代数是合适")))")
    check(InlineNotes.brief("我们明天早上去开会", beside: "我们明天下午去开会") == "⋯天早上去⋯", "notes: in the middle (got \(InlineNotes.brief("我们明天早上去开会", beside: "我们明天下午去开会")))")
    check(InlineNotes.brief("今天下午三点", beside: "今天下午") == "⋯三点", "notes: one that goes on, what it adds")
    check(InlineNotes.brief("线性代数", beside: "线性代数是合适") == "线性代数", "notes: one that takes only the beginning, whole")
    // Where they go. (Seven of Rime's; the field ends at 330.)
    let place = InlineNotes.Place(end: NSRect(x: 100, y: 500, width: 30, height: 20), lineStart: 100, size: 15, alone: true, room: NSRect(x: 0, y: 0, width: 900, height: 900), edge: 330)
    let list = ["月光", "越广", "月谷", "月骨", "越", "月", "约"]
    func notes(_ choices: inout InlineChoices, _ stand: inout InlineNotes.Stand, at place: InlineNotes.Place) -> InlineNotes { .readings(&choices, &stand, at: place, pick: { _ in })! }
    func texts(_ notes: InlineNotes) -> [String] { notes.marks.compactMap(\.text) }
    func arrows(_ notes: InlineNotes) -> [CGPoint] { notes.marks.filter { $0.what == .arrow(1) }.map(\.at) }
    var few = InlineChoices(list, lead: .rime(0)), stand = InlineNotes.Stand()
    let near = notes(&few, &stand, at: place)
    check(near.zones.allSatisfy { near.frame.minX + $0.rect.maxX < 340 } && few.after, "notes: they stay inside the field")
    check(near.marks.contains { $0.what == .arrow(1) } && !near.marks.contains { $0.what == .arrow(-1) }, "notes: an arrow only where there's more")
    check(near.marks.filter { $0.text == "2" || $0.text == "3" }.count == 2, "notes: numbered from 2 (got \(texts(near)))")
    _ = few.look(1)
    let after = notes(&few, &stand, at: place)
    check(after.marks.contains { $0.what == .arrow(-1) } && !texts(after).contains("越广") && texts(after).contains("2"), "notes: and the next few after them, from 2 again (got \(texts(after)))")
    // Trying one of another length moves nothing but the word.
    var walk = InlineChoices(["月光", "越广", "月", "越"], lead: .rime(0)), still = InlineNotes.Stand()
    let first = notes(&walk, &still, at: place).frame
    _ = walk.step(1); _ = walk.step(1)
    var short = place
    short.end.size.width = 15
    check(notes(&walk, &still, at: short).frame.maxX == first.maxX, "notes: a shorter word tried doesn't draw them in")
    // The model's answer comes where its place was kept, and nothing moves for it.
    var asked = InlineChoices(["设计", "涉及", "射击", "社稷", "设"], lead: .rime(0), awaited: true), kept = InlineNotes.Stand(), wide = place
    wide.edge = 420
    let waiting = notes(&asked, &kept, at: wide)
    asked.hear(["设计", "摄技"], awaited: false)
    let answered = notes(&asked, &kept, at: wide)
    check(texts(waiting).contains("⋯") && !texts(answered).contains("⋯") && texts(answered).contains("摄技"), "notes: the model's comes where it was waited for (got \(texts(waiting)) \(texts(answered)))")
    check(Array(texts(waiting).dropLast(2)) == Array(texts(answered).dropLast(2)) && waiting.frame == answered.frame && arrows(waiting) == arrows(answered), "notes: and nothing else moves")
    asked.hear(["设计"], awaited: false)
    var agreed = InlineChoices(["设计", "涉及", "射击", "社稷", "设"], lead: .rime(0), awaited: true), other = InlineNotes.Stand()
    let before = notes(&agreed, &other, at: wide)
    agreed.hear(["设计"], awaited: false)
    check(arrows(notes(&agreed, &other, at: wide)) == arrows(before), "notes: nor when it has nothing to add")
    var crowded = place, none = InlineChoices(list, lead: .rime(0)), under = InlineNotes.Stand()
    crowded.edge = 180
    check(notes(&none, &under, at: crowded).frame.maxY < 490, "notes: with no room left on the line, below the field")
    // Beside a very large word, all in two rows.
    var large = InlineChoices((0..<20).map { "字\($0)" }, lead: .rime(0)), grid = InlineNotes.Stand(), title = place
    (title.size, title.end, title.edge) = (42, NSRect(x: 100, y: 500, width: 84, height: 52), nil)
    let tall = notes(&large, &grid, at: title)
    check(large.sight.count == 5 && Set(tall.marks.filter { $0.text?.hasPrefix("字") == true }.map(\.at.y)).count == 2, "notes: beside a large word, in two rows (got \(large.sight.count))")
    let margins = InlineMargins(defaults: nil), window = NSRect(x: 50, y: 0, width: 800, height: 600)
    check(margins.edge(app: "a", window: window, x: 200, em: 15) == nil, "margins: not known before a line has been seen to end")
    margins.learn(app: "a", window: window, left: 100, right: 500, em: 15)
    margins.learn(app: "a", window: window.offsetBy(dx: 70, dy: 0), left: 170, right: 580, em: 15)
    check(margins.edge(app: "a", window: window, x: 200, em: 15) == 510, "margins: the furthest seen, wherever the window is")
    check(margins.edge(app: "a", window: window, x: 700, em: 15) == nil && margins.edge(app: "b", window: window, x: 200, em: 15) == nil, "margins: of that field and that app")
    margins.learn(app: "a", window: window, left: 100, right: 400, em: 15)
    check(margins.edge(app: "a", window: window, x: 200, em: 15) == 400, "margins: a page laid out afresh is learned afresh")

    check(InlineComposer.pause([0.1, 0.1, 0.1]) == 0.34 && InlineComposer.pause([0.4, 0.5, 0.6]) == 0.76, "rest: never sooner than a third of a second, never late")
}

/// What there is to choose, and what the keys do (see InlineChoices).
@MainActor
private func choiceTests(_ check: (@autoclosure () -> Bool, String) -> Void) {
    typealias C = InlineChoices
    let all = (0..<40).map { "字\($0)" }
    /// Each reading is 30 wide, and a row has room for 200: four of Rime's with 10 between, and one more.
    let fit = C.Fit(room: 200, gap: 10, reserve: 40, width: { _ in 30 })
    func make(_ count: Int = 7, lead: Lead = .rime(0), _ readings: [String] = [], awaited: Bool = false, apart: Bool = false, laid: Bool = true) -> C {
        var made = C(Array(all.prefix(count)), lead: lead, suggestions: readings, awaited: awaited, apart: apart) { from, n in Array(all.dropFirst(from).prefix(n)) }
        if laid { made.lay(fit) }
        return made
    }
    func row(_ c: C) -> [String] { c.sight.map { "\(c.number(of: $0) ?? 0)\($0.text)\($0.isModels ? "*" : c.seconded($0) ? "+" : "")" } }
    func after(_ c: C, _ keys: String) -> C {
        var c = c
        for key in keys {
            switch key {
            case "v": _ = c.look(1)
            case "^": _ = c.look(-1)
            case ">": _ = c.step(1)
            default: _ = c.step(-1)
            }
            c.lay(fit)
        }
        return c
    }

    // What's in sight, and the numbers
    check(row(make()) == ["2字1", "3字2", "4字3", "5字4"], "choices: four beside the word, from 2 (got \(row(make())))")
    check(row(after(make(), "v")) == ["2字5", "3字6", "4字7", "5字8"], "choices: the next four, from 2 again, past the end of Rime's page (got \(row(after(make(), "v"))))")
    check(row(after(make(), "vv^")) == row(after(make(), "v")), "choices: and back to just what was there")
    check(after(make(), "v").reading(3)?.text == "字6" && after(make(), "v").reading(1)?.text == "字0", "choices: a number is what stands by it, 1 the word")
    check(make().reading(6) == nil && make().reading(9) == nil, "choices: a number nothing stands by is nothing")
    check(make(laid: false).reading(6)?.text == "字5", "choices: before they're in sight, by their order")
    check(make().act(0x36, unseen: true) == .write(C.Reading(text: "字5", source: .rime(5))) && make().act(0x36) == .nothing, "choices: and as they come into it, before they can have been read")
    var seen: [String] = [], through = make()
    seen += through.sight.map(\.text)
    while through.look(1) {
        through.lay(fit)
        seen += through.sight.map(\.text)
    }
    check(seen == Array(all.dropFirst()), "choices: every one comes by, once (got \(seen.count))")
    check(!through.after && through.before, "choices: and then there are no more")

    // Looking changes nothing; trying changes the word
    check(after(make(), "vv").word.text == "字0", "choices: looking leaves the word alone")
    check(after(make(), ">>").word.text == "字2" && row(after(make(), ">>")) == row(make()), "choices: trying changes the word and nothing beside it")
    check(after(make(), ">>>>>").word.text == "字5" && after(make(), ">>>>>").row == 1, "choices: past the last in sight, on to the next few")
    check(after(make(), ">>>>><").word.text == "字4" && after(make(), ">>>>><").row == 0, "choices: and back the same way")
    check(after(make(), "><").tried == nil, "choices: back to the word as it stood")
    check(!{ var c = make(); return c.step(-1) }(), "choices: before that is nothing (the letters)")
    check(after(make(), "v>").word.text == "字5", "choices: having looked on, the first of those in sight")
    check(after(make(), ">v").word.text == "字1" && after(make(), ">v<").row == 0 && after(make(), ">v<").word.text == "字1", "choices: ← finds the way back to the word")
    check(after(make(), ">>^").word.text == "字0", "choices: ↑ at the top, the word as it stood")
    check({ var c = after(make(), ">>vv"); return c.restart() && c.word.text == "字0" && c.row == 0 && !c.restart() }(), "choices: back to the beginning")
    check(after(make(), ">").number(of: C.Reading(text: "字1", source: .rime(1))) == 2, "choices: the one being tried keeps its number")

    // The model's
    check(row(make(7, ["字0", "新"])) == ["2字1", "3字2", "4字3", "5字4", "6新*"], "choices: the model's goes last, with the next number (got \(row(make(7, ["字0", "新"]))))")
    check(row(make(7, ["字0", "字2"])) == ["2字1", "3字2+", "4字3", "5字4"], "choices: one in sight is only marked")
    check(row(make(7, ["字6"]))  == ["2字1", "3字2", "4字3", "5字4", "6字6*"], "choices: one of Rime's further on is brought here")
    check(!after(make(7, ["字6"]), "v").sight.contains { $0.text == "字6" } && make(7, ["字6"]).place(of: C.Reading(text: "字6", source: .model)) == 6, "choices: not to come twice, and taken from Rime")
    let waiting = make(7, awaited: true)
    check(row(waiting) == ["2字1", "3字2", "4字3", "5字4"] && waiting.kept == 6, "choices: a place is kept while it's asked (got \(row(waiting)), \(waiting.kept ?? 0))")
    var told = waiting
    told.hear(["字0", "新"], awaited: false)
    told.lay(fit)
    check(row(told) == row(waiting) + ["6新*"] && told.kept == nil, "choices: and that's where it comes")
    var agreed = waiting
    agreed.hear(["字0"], awaited: false)
    agreed.lay(fit)
    check(row(agreed) == row(waiting) + ["6字5"] && agreed.models1st == nil, "choices: agreeing with the word it adds nothing, and the next of Rime's has the place")
    var late = after(waiting, "v")
    let looking = row(late)
    late.hear(["新"], awaited: false)
    late.lay(fit)
    check(row(late) == looking && row(after(late, "^")).last == "6新*", "choices: news changes nothing in sight, even if it isn't the first few")
    check(make(7, lead: .model, ["新", "二"]).word.text == "新" && row(make(7, lead: .model, ["新", "二"])).first == "2字0", "choices: the model's may lead, and then Rime's own is next")
    check(make(7, ["字0", "新"]).models1st?.text == "新" && make(7, ["字0", "字2"]).models1st?.text == "字2", "choices: Tab, the model's")
    var narrow = C(["甲", "乙", "丙", "丁"], lead: .rime(0), awaited: true)
    let tight = C.Fit(room: 100, gap: 10, reserve: 30, width: { $0.text == "很长的一个" ? 95 : 30 })
    narrow.lay(tight)
    narrow.hear(["很长的一个"], awaited: false)
    narrow.lay(tight)
    check(narrow.sight.count == 1 && narrow.bestIsAfter, "choices: one there's no room for says so")
    _ = narrow.look(1); narrow.lay(tight)
    check(narrow.sight.map(\.text) == ["很长的一个"], "choices: and is next (got \(narrow.sight.map(\.text)))")

    // The caret among the letters: the line shows those, so the first is with the rest
    check(row(make(7, apart: true)) == ["1字0", "2字1", "3字2", "4字3", "5字4"], "choices: with the letters in the line, the first is beside them (got \(row(make(7, apart: true))))")
    // The keys
    typealias R = C.Reading
    check(make().act(Key.down) == .look(1) && make().act(Key.minus) == .look(-1) && make().act(Key.right) == .step(1), "keys: ↓ and = look, → tries")
    check(make().act(Key.left) == .letters && after(make(), ">").act(Key.left) == .step(-1) && after(make(), "v").act(Key.left) == .step(-1), "keys: ← goes into the letters only from the word as it stood")
    check(make().act(Key.home) == nil && after(make(), ">").act(Key.home) == .restart, "keys: Home, back to the beginning")
    check(make(7, ["字0", "新"]).act(Key.tab) == .write(R(text: "新", source: .model)), "keys: Tab, the model's")
    check(make(7, awaited: true).act(Key.tab) == .nothing && make(7, ["字0"]).act(Key.tab) == .nothing && make().act(Key.tab) == nil, "keys: Tab is never one thing before the answer and another after")
    check(make().act(0x33) == .write(R(text: "字2", source: .rime(2))) && make().act(0x39) == .nothing && make().act(0x33, pinyin: false) == nil, "keys: figures")
    check(make(7, apart: true).act(Key.left) == nil && make(7, apart: true).act(Key.down) == .look(1), "keys: among the letters ← and → are the caret's")
    check(make().act(0x3b) == nil && make().act(0x61) == nil, "keys: marks and letters aren't for choosing")
    practiceTests(check)

    var own = make()
    own.follow(6)
    check(own.word.text == "字6", "choices: a key of the user's own takes the word along")
    check(make(1).sight.isEmpty == false && C(["独"], lead: .rime(0)).after == false, "choices: only one, and there's nothing to look at")
}

/// The line in Settings to try the keys on: it goes as real typing does.
@MainActor
private func practiceTests(_ check: (@autoclosure () -> Bool, String) -> Void) {
    let place = InlineNotes.Place(end: NSRect(x: 100, y: 40, width: 34, height: 24), lineStart: 100, size: 17, alone: true, room: NSRect(x: -40, y: -80, width: 600, height: 300), edge: 480)
    var page = InlinePractice(), said: [String?] = []
    func press(_ keys: Int32...) {
        for key in keys {
            _ = page.notes(at: place) { _ in }
            said.append(page.press(key, ink: .red))
        }
    }
    press(Key.right)
    check(page.line == "试验" && page.choices.sight.last?.text == "誓言", "practice: → tries the next, and the model's stands last (got \(page.line))")
    press(Key.down)
    check(page.line == "试验" && page.choices.row == 1, "practice: ↓ looks further")
    press(Key.up, Key.up)
    check(page.line == "实验", "practice: ↑ and ↑ again, the word as it stood")
    press(0x39)
    check(page.written == nil && page.line == "实验", "practice: no such number, nothing written")
    press(Key.left)
    check(page.caret == 6 && page.line == InlinePractice.letters, "practice: ← goes into the letters")
    press(Key.right)
    check(page.caret == nil && page.line == "实验", "practice: and → comes out")
    press(Key.tab)
    check(page.written == "誓言", "practice: Tab writes the model's")
    press(Key.enter)
    check(page.written == "shiyan", "practice: begun again, return writes the letters")
    check(said.allSatisfy { $0?.isEmpty == false && $0?.contains("%") == false }, "practice: and it says what each did (got \(said))")
}
