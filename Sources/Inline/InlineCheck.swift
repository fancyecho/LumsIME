import AppKit
import WebKit

/// `--inline-check <folder>`: types a word into one text field after another with the real engine,
/// and reports for each whether 描红 was used, whether that was right, and what it looked like.
///
/// The fields are the real ones (AppKit's, WebKit's) in windows off screen, set up the way apps set
/// them up, and a few made to answer the way awkward apps do. Nothing appears on the desktop.
@MainActor
final class InlineCheck {
    private struct Case {
        let name: String
        let expects: LumaStyle
        var keys = "yueguang"
        /// Whether the other readings belong in the word's own line; nil where either will do.
        var beside: Bool?
        let make: () -> CheckField
    }

    private let folder: String, only: String?
    private var failures = 0, rows: [String] = [], times: [Double] = []

    init(folder: String, only: String?) {
        self.folder = folder
        self.only = only
    }

    func run() {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        guard PageLayers.works else { return print("this macOS doesn't have the layers 描红 needs: nothing to check") }
        if only == "moves" { return moves() }
        if only == "random" { return random() }
        if only == "keys" { Task { await keys() }; return }
        let wanted = only?.split(separator: ",").map(String.init)
        next(cases.filter { one in wanted?.contains { one.name.contains($0) } ?? true })
    }

    private func next(_ waiting: [Case]) {
        guard let one = waiting.first else {
            print(rows.joined(separator: "\n"))
            print(failures == 0 ? "all \(rows.count) fields as expected" : "\(failures) of \(rows.count) fields NOT as expected")
            exit(failures == 0 ? 0 : 1)
        }
        let field = one.make(), rest = waiting.dropFirst()
        field.ready { [self] in
            let engine = InputEngine()
            engine.sink = field
            type(one.keys, into: engine) { [self] in
                after(0.05) { [self] in
                    field.photograph("\(folder)/\(one.name)-1.png")
                    after(1.0) { [self] in
                        let face = engine.style, shown = field.marked, inked = InlineSurface.shared.inked, noted = InlineSurface.shared.noted && (one.beside == nil || one.beside == InlineSurface.shared.beside)
                        field.photograph("\(folder)/\(one.name)-2.png")
                        if one.name == "chat-short" {
                            InlineSurface.shared.point(at: .word("越广"))
                            field.photograph("\(folder)/\(one.name)-pointed.png")
                            InlineSurface.shared.point(at: nil)
                        }
                        press(" ", engine)
                        after(0.03) { [self] in
                            field.photograph("\(folder)/\(one.name)-3.png")
                            after(0.45) { [self] in
                                field.photograph("\(folder)/\(one.name)-4.png")
                                let inserted = field.inserted, left = InlineSurface.shared.isUp
                                // In the line stands exactly what Space writes, coloured, with the other readings by it, and nothing stays behind.
                                let right = face == one.expects && !inserted.isEmpty && (face == .bar || shown == inserted && inked && noted) && !left
                                if !right { failures += 1 }
                                rows.append("\(right ? "ok  " : "BAD ") \(one.name.padding(toLength: 22, withPad: " ", startingAt: 0)) \(face.rawValue)\(face == one.expects ? "" : " (expected \(one.expects.rawValue))")  line [\(shown)] wrote [\(inserted)]\(left ? " LEFT BEHIND" : "")\(face == .inline && !inked ? " NOT COLOURED" : "")\(face == .inline && !noted ? " OTHER READINGS MISSING OR MISPLACED" : "")\(field.remarks)  \(String(format: "%.1f ms a key, slowest %.1f", times.sorted()[times.count / 2], times.max() ?? 0))")
                                times = []
                                engine.close()
                                field.close()
                                next(Array(rest))
                            }
                        }
                    }
                }
            }
        }
    }

    /// Runs `body` as soon as `done` holds, or after `most` seconds.
    private func until(_ most: Double, _ done: @escaping () -> Bool, _ body: @escaping () -> Void) {
        if done() || most <= 0 { return body() }
        after(0.04) { [self] in until(most - 0.04, done, body) }
    }

    private func after(_ seconds: Double, _ body: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: body) }

    private func type(_ keys: String, into engine: InputEngine, then done: @escaping () -> Void) {
        guard let key = keys.first else { return done() }
        press(String(key), engine)
        after(0.09) { [self] in type(String(keys.dropFirst()), into: engine, then: done) }
    }

    private func press(_ key: String, _ engine: InputEngine) {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                           context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == " " ? 49 : 0xffff) else { return }
        let began = CACurrentMediaTime()
        _ = engine.handle(event)
        times.append((CACurrentMediaTime() - began) * 1000)
    }

    /// The page slides away under a word: its colour must be gone at once, and back where the word is.
    private func moves() {
        let field = TextViewField(before: "昨晚的", after: "", size: 16, lines: nil, multiple: 0, paper: 0xFFFFFF, ink: 0x1D1D1F, align: .natural, width: 620), engine = InputEngine()
        engine.sink = field
        field.ready { [self] in
            type("yueguang", into: engine) { [self] in
                until(3, { !InlineSurface.shared.windows.isEmpty }) { [self] in
                    let before = InlineSurface.shared.windows.map(\.frame.minX).min() ?? 0
                    field.window.setFrameOrigin(NSPoint(x: field.window.frame.minX + 77, y: field.window.frame.minY - 31))
                    after(0.16) { [self] in
                        let gone = InlineSurface.shared.windows.isEmpty
                        // (It waits for the page to be still; how long that takes to notice depends on how
                        // busy the Mac is, so this waits for it rather than for a set time.)
                        until(2, { !InlineSurface.shared.windows.isEmpty }) { [self] in
                            let now = InlineSurface.shared.windows.map(\.frame.minX).min() ?? 0
                            field.photograph("\(folder)/moves.png")
                            let right = gone && abs(now - before - 77) < 1.5
                            print("\(right ? "ok  " : "BAD ") moves                  gone at once \(gone), back \(now - before) pt along (moved 77)")
                            _ = engine
                            exit(right ? 0 : 1)
                        }
                    }
                }
            }
        }
    }

    /// Hundreds of keys at random, some at once and some after a rest. All along, what the page shows
    /// being composed is what Luma put there; at rest, Space writes exactly what stands in the line.
    private func random() {
        let field = TextViewField(before: "", after: "", size: 14, lines: nil, multiple: 0, paper: 0xFFFFFF, ink: 0x1D1D1F, align: .natural, width: 620), engine = InputEngine()
        engine.sink = field
        var seed = LumaSettings.argument("--seed").flatMap(UInt64.init) ?? 20261224, wrong: [String] = [], keys = 0, spaces = 0, last: [String] = []
        func roll(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        let words = ["yueguang", "women", "yg", "zhnazai", "nihao", "jintiantianqizhenhao", "xian", "hen", "lv", "a", "wxhn", "hello"]
        let codes: [String: UInt16] = [" ": 49, "\u{8}": 51, "\u{1b}": 53, "\u{f702}": 123, "\u{f703}": 124, "\u{f701}": 125, "\u{f700}": 126, "\t": 48, "\u{f729}": 115, "\r": 36]
        func send(_ key: String) {
            keys += 1
            last = (last + [key]).suffix(14)
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: key,
                                               charactersIgnoringModifiers: key, isARepeat: false, keyCode: codes[key] ?? 0xffff) else { return }
            _ = engine.handle(event)
            if field.shownMarked != field.marked { wrong.append("page shows [\(field.shownMarked)], Luma put [\(field.marked)] after \(last)") }
            if engine.style == .bar, !field.marked.isEmpty { wrong.append("fell back to the bar after \(last)") }
        }
        func step(_ left: Int) {
            guard left > 0, wrong.count < 5 else {
                send("\u{1b}"); send("\u{1b}")
                return after(0.6) {
                    if InlineSurface.shared.isUp { wrong.append("something stayed on the page") }
                    print(wrong.isEmpty ? "ok   random                 \(keys) keys, \(spaces) words written at rest, each as it stood" : wrong.map { "BAD  random  " + $0 }.joined(separator: "\n"))
                    exit(wrong.isEmpty ? 0 : 1)
                }
            }
            if roll(100) < 45 {
                var keys = Array(words[roll(words.count)]).map(String.init)
                func next() { guard !keys.isEmpty else { return step(left - 1) }; send(keys.removeFirst()); after(Double(roll(30)) / 1000, next) }
                next()
            } else if roll(100) < 35 {
                // A rest, then Space: it writes what stands there.
                after(0.8) {
                    let stood = field.marked, before = field.inserted
                    if !stood.isEmpty, stood.allSatisfy(\.isHan) {
                        send(" ")
                        spaces += 1
                        if field.inserted != before + stood { wrong.append("stood [\(stood)], wrote [\(field.inserted.dropFirst(before.count))] after \(last)") }
                    }
                    step(left - 1)
                }
            } else {
                send([" ", "2", "3", "\u{8}", "\u{8}", "\u{1b}", "\u{f703}", "\u{f702}", "=", "-", ",", "\r", "\u{f701}", "\u{f701}", "\u{f700}", "\u{f703}", "\u{f703}", "\u{f729}", "\t"][roll(19)])
                after(Double(roll(60)) / 1000) { step(left - 1) }
            }
        }
        field.ready { step(150) }
    }

    /// The keys, one after another, as in the guide: what stands in the line, what beside it and under which
    /// number, and what's written. With the stand-in model (tests/model) its readings too.
    private func keys() async {
        let field = TextViewField(before: "", after: "", size: 16, lines: nil, multiple: 0, paper: 0xFFFFFF, ink: 0x1D1D1F, align: .natural, width: 620), engine = InputEngine()
        engine.sink = field
        await withCheckedContinuation { done in field.ready { done.resume() } }
        var wrong: [String] = [], checked = 0, trail = ""
        let codes: [String: UInt16] = ["space": 49, "bksp": 51, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126, "tab": 48, "home": 115, "return": 36]
        let typed: [String: String] = ["space": " ", "bksp": "\u{8}", "esc": "\u{1b}", "left": "\u{f702}", "right": "\u{f703}", "down": "\u{f701}", "up": "\u{f700}", "tab": "\t",
                                       "home": "\u{f729}", "return": "\r"]
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        /// `keys`: names of keys, or letters to type; `rest`: until the others have come up.
        func send(_ keys: String) async {
            trail += " " + keys
            for token in keys.split(separator: " ").map(String.init) {
                if token == "rest" {
                    for _ in 0..<60 where !InlineSurface.shared.noted { await wait(0.04) }
                    await wait(0.35)
                    continue
                }
                for key in codes[token] == nil ? token.map(String.init) : [token] {
                    let text = typed[key] ?? key
                    if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                                                    characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: codes[key] ?? 0xffff), !engine.handle(event) { trail += "(passed on)" }
                    await wait(0.03)
                }
            }
            await wait(0.06)
        }
        func row() -> [String] { engine.choices.map { c in c.sight.map { c.label(of: $0) + $0.text } } ?? [] }
        func words() -> [String] { engine.choices?.sight.map(\.text) ?? [] }
        func expect(_ right: Bool, _ what: String) {
            checked += 1
            if !right { wrong.append("\(what): line [\(field.marked)] beside \(row()) written [\(field.inserted)] after\(trail)") }
        }
        /// Begins again in an empty field, with these keys; the word and what's beside it then.
        func start(_ keys: String) async -> (word: String, few: [String], row: [String]) {
            await send("esc")
            field.empty()
            trail = ""
            await send(keys)
            return (field.marked, words(), row())
        }

        // (Words that take in the whole input, so that picking one writes it.)
        let one = await start("shishi rest")
        expect(one.row.count > 2 && one.row.enumerated().allSatisfy { $1.hasPrefix("\($0 + 2)") }, "numbered from 2, none left out")
        await send("down")
        let next = words()
        expect(field.marked == one.word && row().first?.hasPrefix("2") == true && !next.isEmpty && Set(next).isDisjoint(with: one.few + [one.word]), "↓ shows the next few, none skipped or brought again, and leaves the word")
        await send("up")
        expect(field.marked == one.word && row() == one.row, "↑ goes back to them")
        await send("right right")
        expect(field.marked == one.few[1] && row() == one.row, "→ tries the next in the line, and nothing beside it changes")
        photograph("keys-tried", field)
        await send("left")
        expect(field.marked == one.few[0], "← goes back by one")
        await send("up")
        expect(field.marked == one.word && row() == one.row, "↑ at the top gives the word back")
        await send("9 8 0")
        expect(field.marked == one.word && field.inserted.isEmpty, "a number that isn't there writes nothing")
        await send("down 3")
        expect(field.inserted == next[1], "a number writes what stands by it")

        let two = await start("shishi down")
        expect(!two.few.isEmpty && field.marked == two.word, "↓ brings them at once, from the first")
        await send("right ,")
        expect(field.inserted == two.few[0] + "，", "a mark writes the word that stands, and itself")
        _ = await start("shishi rest left")
        expect(field.marked.contains("shi") && row().first?.hasPrefix("1") == true, "← from the first goes into the letters, and the first is beside them")
        photograph("keys-letters", field)
        await send("esc")
        expect(field.marked.isEmpty && !InlineSurface.shared.isUp && field.inserted.isEmpty, "esc leaves nothing")
        let three = await start("shishi rest right right home")
        expect(field.marked != three.few[1] && three.few == words() && engine.choices?.tried == nil, "Home gives the word back")
        await send("space")
        expect(field.inserted == three.word, "space writes the word")
        _ = await start("shishi rest right return")
        expect(field.inserted == "shishi", "return writes the letters")
        let four = await start("shishi rest")
        InlineSurface.shared.pick(.word(four.few[1]))
        await wait(0.1)
        expect(field.inserted == four.few[1], "a click writes what's under it")
        let five = await start("shishi rest")
        _ = await start("shishi3")
        expect(field.inserted == five.few[1], "a number before they're in sight goes by their order")
        _ = await start("v1 rest")
        expect(field.marked != "v" && field.inserted.isEmpty, "in v1 the figure is part of the input")
        let six = await start("yueguang rest right right right")
        expect(!six.word.isEmpty && engine.choices.map { field.marked.hasPrefix($0.word.text) } == true, "a word for the beginning leaves the other letters after it")

        if AISettings.config != nil {
            _ = await start("shijian rest")
            await wait(0.3)
            photograph("keys-model", field)
            let shown = engine.choices?.sight ?? [], at = shown.firstIndex { $0.isModels || engine.choices?.seconded($0) == true }
            expect(at != nil && row() == shown.indices.map { "\($0 + 2)\(shown[$0].text)" }, "the model's has the number that comes next")
            await send("tab")
            expect(field.inserted == "实践", "Tab writes the model's")
            func reachModels() async {
                _ = await start("yueguang rest")
                await wait(0.3)
                for _ in 0..<6 where engine.choices?.word.isModels == false { await send("right") }
            }
            await reachModels()
            expect(field.marked == "阅光" && engine.choices?.row == 0 && engine.choices?.sight.last?.isModels == true, "a reading of its own goes last, and → reaches it")
            await send(",")
            expect(field.inserted == "阅光，", "a mark after the model's word writes that word")
            await reachModels()
            engine.commitPending()
            expect(field.inserted == "阅光", "leaving the field writes the word that stands")
        } else {
            rows.append("     keys                   (without the model's: LUMA_AI_BASE_URL isn't set)")
        }
        // Which mode it is, said at the caret, in the page.
        field.empty()
        field.insert("昨晚的")
        for (name, sign, ink) in [("keys-sign-chinese", "中", InlineNotes.Pen.own), ("keys-sign-english", "A", .page)] {
            _ = field.page?.refresh()
            let caret = field.caretRect()
            _ = InlineSurface.shared.sign(.sign(sign, ink: ink, beside: caret, size: 16), for: engine)
            await wait(0.65)  // (off screen no display steps it up: it comes to its end by itself after half a second)
            photograph(name, field)
            InlineSurface.shared.unsign(for: engine)
            await wait(0.05)
        }
        expect(!InlineSurface.shared.isUp, "a sign goes again")

        print((rows + (wrong.isEmpty ? ["ok   keys                   \(checked) things the guide says\(field.remarks)"] : wrong.map { "BAD  keys  " + $0 })).joined(separator: "\n"))
        exit(wrong.isEmpty ? 0 : 1)
    }

    private func photograph(_ name: String, _ field: CheckField) { field.photograph("\(folder)/\(name).png") }

    // MARK: The fields

    private static let prose = "楼下的猫踩着自己的脚印往回走，像在确认昨天的路还在不在。我把热水倒进杯子，看白气一点点升起来，又慢慢散掉。"

    private var cases: [Case] {
        let long = "zheshihouwocaifaxianzijiyijingzouguolenayitiaojie"
        func page(_ name: String, _ expects: LumaStyle = .inline, keys: String = "yueguang", before: String = "昨晚的", after: String = "", size: CGFloat = 16,
                  lines: CGFloat? = nil, multiple: CGFloat = 0, paper: UInt32 = 0xFFFFFF, ink: UInt32 = 0x1D1D1F, align: NSTextAlignment = .natural, width: CGFloat = 620) -> Case {
            Case(name: name, expects: expects, keys: keys) {
                TextViewField(before: before, after: after, size: size, lines: lines, multiple: multiple, paper: paper, ink: ink, align: align, width: width)
            }
        }
        func web(_ name: String, _ html: String, expects: LumaStyle = .inline, keys: String = "yueguang") -> Case {
            Case(name: name, expects: expects, keys: keys) { WebField(html) }
        }
        /// A chat box as the assistants have them: a send button at its right, inside the border, and
        /// something else of the window beyond it.
        func chat(_ name: String, _ before: String, keys: String, dark: Bool = false) -> Case {
            web(name, """
            <style>body{background:\(dark ? "#1f1f1e" : "#fff");color:\(dark ? "#eceae4" : "#1a1a19")} .b{position:relative;width:432px;border:1px solid \(dark ? "#4a4946" : "#d3d1cb");border-radius:22px;\
            padding:11px 54px 11px 16px;font:15px/22px -apple-system;box-shadow:0 2px 14px rgba(0,0,0,.07)} .s{position:absolute;right:8px;bottom:8px;width:28px;height:28px;border-radius:9px;background:#be6649} \
            .l{position:absolute;left:560px;top:0;width:1px;height:170px;background:\(dark ? "#3a3936" : "#dddbd6")}</style>
            <div class=b><div id=e contenteditable style='outline:0'>\(before)</div><div class=s></div></div><div class=l></div><script>\(edit)</script>
            """, keys: keys)
        }
        let edit = "function f(){const e=document.querySelector('#e');e.focus();const s=getSelection(),r=document.createRange(),t=document.querySelector('#at')||e;r.selectNodeContents(t);r.collapse(false);s.removeAllRanges();s.addRange(r)}"
        let box = "function f(){const e=document.querySelector('#e');e.focus();const n=e.dataset.at?+e.dataset.at:e.value.length;e.setSelectionRange(n,n)}"
        return [
            page("text-end"),
            page("text-middle", after: "很好看，我想把它写进信里寄给你。\n" + Self.prose),
            page("text-tight", after: "照在信纸上，像另外一层雪。" + Self.prose, size: 15, lines: 19),
            page("text-loose", after: "\n" + Self.prose, multiple: 2),
            page("text-dark", paper: 0x1B1C1F, ink: 0xD7DAE0),
            page("text-cream", paper: 0xFBF6EC),
            page("text-green", paper: 0x95EC69, ink: 0x111111),
            page("text-wraps", keys: long, before: "那天晚上我们沿着河边走了很久，谁也没有说话，"),
            page("text-edge", before: "那天晚上我们沿着河边走了很久，谁也没有说话，只是听着风，", after: "\n" + Self.prose),
            page("text-large", size: 42),
            page("text-centred", size: 30, align: .center),
            page("text-right", align: .right),
            page("text-tiny", size: 11),
            page("text-empty", before: ""),
            Case(name: "field", expects: .inline) { TextFieldField("昨晚的", search: false) },
            Case(name: "field-full", expects: .inline) { TextFieldField("周末我们一起去海边看日出好不好然后", search: false) },
            Case(name: "search-field", expects: .inline) { TextFieldField("昨晚的", search: true) },
            web("web-textarea", "<textarea id=e style='width:560px;height:90px;font:16px/1.6 -apple-system;border:1px solid #ccc'>昨晚的</textarea><script>\(box)</script>"),
            web("web-input-full", "<input id=e style='width:240px;font:16px -apple-system' value='周末我们一起去海边看日出好不好然后'><script>\(box)</script>"),
            web("web-editable-dark", "<style>body{background:#1b1c1f;color:#d7dae0}</style><div id=e contenteditable style='outline:0;font:15px/1.7 -apple-system'>昨晚的</div><script>\(edit)</script>"),
            web("web-editable-middle", "<div id=e contenteditable style='outline:0;font:16px/1.75 -apple-system'><span id=at>昨晚的</span><span>很好看，我想把它写进信里寄给你。</span><p>\(Self.prose)</p></div><script>\(edit)</script>"),
            web("web-title", "<h1 id=e contenteditable style='outline:0;text-align:center;font:600 40px/1.3 -apple-system'>昨晚的</h1><script>\(edit)</script>"),
            web("web-scaled", "<div style='transform:scale(1.35);transform-origin:0 0;width:420px'><div id=e contenteditable style='outline:0;font:15px/1.7 -apple-system'>昨晚的</div></div><script>\(edit)</script>"),
            web("web-bold-serif", "<div id=e contenteditable style='outline:0;font:700 22px/2.2 Songti SC'>昨晚的</div><script>\(edit)</script>"),
            chat("chat-long", "设计", keys: "xianxingdaishushiheshi"),
            chat("chat-short", "明天下午三点开会，记得带上", keys: "yueguang"),
            chat("chat-dark", "昨晚的", keys: "shijian", dark: true),
            // = before the hand has rested brings the first few at once; again, the next few.
            chat("chat-more", "昨晚的", keys: "yueguang=="),
            // The first word goes over the end of the line, which tells where the line ends; by the second it's known.
            chat("chat-edge", "这件事我想了很久，还是觉得应该先把原来的方案做完再", keys: "shuozhejianshiqing"),
            chat("chat-near", "这件事我想了很久，还是觉得应该先把", keys: "yueguang"),
            Case(name: "chat-tail", expects: .inline, beside: false) {
                WebField("<div style='width:432px;border:1px solid #d3d1cb;border-radius:22px;padding:11px 54px 11px 16px;font:15px/22px -apple-system'><div id=e contenteditable style='outline:0'><span id=at>昨晚的</span><span>很好看</span></div></div><script>\(edit)</script>")
            },
            chat("chat-late", "这件事我想了很久，还是觉得应该先把原来的", keys: "yueguang"),
            // With the line Chromium draws under text being composed, where it draws it.
            Case(name: "lined", expects: .inline, beside: true) {
                WebField("<div id=e contenteditable style='outline:0;font:15px/22px -apple-system'>昨晚的</div><div style='position:absolute;left:69px;top:45px;width:30px;height:1px;background:#1a1a19'></div><script>\(edit)</script>", lined: true)
            },
            // And with a letter that reaches down to it (in the picture of the last key: 月g).
            Case(name: "lined-letters", expects: .inline, keys: "yueg") {
                WebField("<div id=e contenteditable style='outline:0;font:15px/22px -apple-system'>昨晚的</div><div style='position:absolute;left:69px;top:45px;width:24px;height:1px;background:#1a1a19'></div><script>\(edit)</script>", lined: true)
            },
            // An editor that paints its own page and keeps the real field out of sight.
            web("web-hidden-off", "<canvas width=500 height=80 style='background:#eee'></canvas><textarea id=e style='position:fixed;left:-5000px;top:0;width:300px'></textarea><script>\(box)</script>", expects: .bar),
            Case(name: "liar-caret-only", expects: .inline) { LiarField(.caretOnly) },
            Case(name: "liar-late", expects: .inline) { LiarField(.late) },
            Case(name: "liar-silent", expects: .bar) { LiarField(.silent) },
            Case(name: "liar-same-spot", expects: .bar) { LiarField(.sameSpot) },
            Case(name: "liar-not-shown", expects: .bar) { LiarField(.notShown) },
            Case(name: "liar-sizes", expects: .bar) { LiarField(.sizes) },
            Case(name: "liar-elsewhere", expects: .bar) { LiarField(.elsewhere) },
        ]
    }
}

/// A field being checked: the page Luma types into.
@MainActor
class CheckField: TextSink {
    static let corner = NSPoint(x: -9000, y: 300)
    let window: NSWindow
    private(set) var marked = "", inserted = ""
    var underlines: Bool { false }
    var remarks = ""

    init(size: NSSize) {
        window = OffscreenWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .white
        window.appearance = NSAppearance(named: .aqua)  // (whatever the Mac is set to: the pictures are compared)
    }

    /// A field in a window that's already there.
    init(in window: NSWindow) { self.window = window }

    var client: NSTextInputClient? { nil }
    /// What the field itself says, and what of that reaches an input method.
    var direct: PageClient? { client.map { DirectPageClient(client: $0) } }
    /// The field sets its text on its next frame, not at once (every engine but AppKit).
    var sets: Double { 0 }
    let line = SystemLine()
    var page: PageClient? { direct.map { SystemPageClient(field: $0, line: line, sets: sets, zeroed: underlines) } }

    func show() {
        window.setFrameOrigin(Self.corner)
        window.orderFrontRegardless()
        if NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) { print("a test window would be visible: stopping"); exit(2) }
    }

    func ready(_ go: @escaping () -> Void) {
        show()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: go)
    }

    func close() { window.orderOut(nil) }

    /// As it was before anything was written.
    func empty() {
        (client as? NSTextView)?.string = ""
        inserted = ""
    }

    /// What the page itself says is being composed.
    var shownMarked: String {
        guard let page = direct else { return marked }
        let range = page.composedRange()
        return range.location == NSNotFound || range.length == 0 ? "" : page.text(in: range) ?? ""
    }

    func insert(_ text: String) {
        inserted += text
        line.changes()
        marked = ""
        client?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    func setMarked(_ text: NSAttributedString, caret: Int) {
        line.changes()
        marked = text.string
        client?.setMarkedText(text, selectedRange: NSRange(location: caret, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    func caretRect() -> NSRect { page?.line(at: 0).rect ?? .zero }
    func markedAttributes() -> [NSAttributedString.Key: Any] { [.underlineStyle: NSUnderlineStyle.single.rawValue] }
    func textBeforeCaret(_ count: Int) -> String? { nil }
    func inlineAnswers(_ text: String, start: NSRect?, window: NSRect?) -> InlineAnswers {
        var answers = page?.inlineAnswers(text, start: start, window: window) ?? InlineAnswers()
        answers.screens = [self.window.frame.insetBy(dx: -400, dy: -400)]  // (off screen, its own surroundings stand in for one)
        return answers
    }
    func pageWindow(at point: CGPoint) -> PageWindow? { PageWindow(id: CGWindowID(window.windowNumber), frame: window.frame) }
    func pageFrame(of id: CGWindowID) -> NSRect? { window.frame }
    func following() -> InlineFollowing { page?.following() ?? .unknown }
    func nextLine() -> NSRect? { page?.nextLine() }
    func fontSize() -> CGFloat? { page?.line(at: 0).font?.pointSize }
    /// (What the system makes of `TextEngine.plain`.)
    func plainAttributes() -> [NSAttributedString.Key: Any] { [.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: NSColor.clear] }

    /// The page with whatever Luma has laid over it, as the display would show it. (The window server now
    /// and then has no picture to give: it's asked again, and if none comes the check says so rather than
    /// leave one from another time lying there.)
    func photograph(_ path: String) {
        try? FileManager.default.removeItem(atPath: path)
        for attempt in 0..<8 {
            if attempt > 0 { RunLoop.main.run(until: Date().addingTimeInterval(0.012)) }
            let numbers = (InlineSurface.shared.windows + [window]).map { UInt($0.windowNumber) }
            var raw = numbers.map { UnsafeRawPointer(bitPattern: $0) }
            guard let list = CFArrayCreate(nil, &raw, raw.count, nil),
                  let image = CGImage(windowListFromArrayScreenBounds: .null, windowArray: list, imageOption: [.boundsIgnoreFraming, .bestResolution]) else { continue }
            if (try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))) != nil { return }
        }
        remarks += " NO PICTURE \((path as NSString).lastPathComponent)"
    }
}

private final class OffscreenWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
    override var occlusionState: NSWindow.OcclusionState { .visible }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

/// What the system between a field and its input method does to the answers, as measured on macOS 27
/// by typing into real apps through the installed Luma. The checks go through it: asked directly, a
/// field answers far better than an input method ever hears.
@MainActor
final class SystemLine {
    private var changed = 0.0
    private var places: [Int: (NSRect, NSFont?)] = [:], stretches: [NSRange: (NSRect, NSRange)] = [:]
    var lifted: Bool?

    func changes() { changed = CACurrentMediaTime() }
    func forget() { (places, stretches) = ([:], [:]) }

    func ready(_ sets: Double) -> Bool { CACurrentMediaTime() - changed >= sets }

    /// The first answer is kept, whatever it was.
    func place(_ index: Int, _ ask: () -> (NSRect, NSFont?)) -> (NSRect, NSFont?) {
        if let kept = places[index] { return kept }
        let answer = ask()
        places[index] = answer
        return answer
    }

    func stretch(_ range: NSRange, _ ask: () -> (NSRect, NSRange)) -> (NSRect, NSRange) {
        if let kept = stretches[range] { return kept }
        let answer = ask()
        stretches[range] = answer
        return answer
    }
}

@MainActor
struct SystemPageClient: PageClient {
    let field: PageClient, line: SystemLine, sets: Double
    /// Says that what's composed begins at the very beginning, as Chromium does in some fields.
    var zeroed = false

    var lifted: Bool? {
        get { line.lifted }
        nonmutating set { line.lifted = newValue }
    }
    func refresh() -> Bool { line.forget(); return true }
    func composedRange() -> NSRange {
        let told = field.composedRange()
        return zeroed && told.location != NSNotFound ? NSRange(location: 0, length: told.length) : told
    }
    func selection() -> NSRange { field.selection() }
    func text(in range: NSRange) -> String? { field.text(in: range) }

    /// Only AppKit's own views are heard, and theirs comes back higher by its own height.
    func rect(of range: NSRange) -> (rect: NSRect, covered: NSRange) {
        guard sets == 0 else { return (NSRect(x: 0, y: 323_041, width: 0, height: 1), NSRange(location: 0, length: 0)) }
        let (rect, covered) = line.stretch(range) { let told = field.rect(of: range); return (told.rect, told.covered) }
        return (rect.offsetBy(dx: 0, dy: rect.height), covered)
    }

    func line(at index: Int) -> (rect: NSRect, font: NSFont?) {
        let composed = field.composedRange()
        guard composed.location != NSNotFound, composed.length > 0 else { return field.line(at: index) }
        if index >= composed.length { return (.zero, nil) }
        return line.place(index) {
            guard line.ready(sets) else { return index == 0 ? (NSRect(x: CheckField.corner.x, y: CheckField.corner.y + 100, width: 1, height: 9), nil) : (.zero, nil) }
            var (rect, font) = field.line(at: index)
            if rect.height > 0 { rect.size.width = 1 }
            return (rect, font)
        }
    }
}

/// A text field in this process, asked the way an input method's client is.
struct DirectPageClient: PageClient {
    let client: NSTextInputClient
    func refresh() -> Bool { true }
    var lifted: Bool? {
        get { false }
        nonmutating set {}
    }

    /// WebKit lives in another process and answers later; the system waits for it on an input
    /// method's behalf, and so does this.
    private func later<T>(_ name: String, _ range: NSRange? = nil, _ ask: (IMP, NSObject, Selector, @escaping (T) -> Void) -> Void) -> T? {
        let selector = NSSelectorFromString(name)
        guard let object = client as? NSObject, object.responds(to: selector), let imp = object.method(for: selector) else { return nil }
        var answer: T?
        ask(imp, object, selector) { answer = $0 }
        let limit = Date().addingTimeInterval(0.3)
        while answer == nil, Date() < limit { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.002)) }
        return answer
    }

    private typealias RangeBack = @convention(block) (NSRange) -> Void
    private func range(_ name: String) -> NSRange? {
        later(name) { imp, object, selector, done in
            unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, @escaping RangeBack) -> Void).self)(object, selector) { done($0) }
        }
    }

    func composedRange() -> NSRange { range("markedRangeWithCompletionHandler:") ?? client.markedRange() }
    func selection() -> NSRange { range("selectedRangeWithCompletionHandler:") ?? client.selectedRange() }
    func rect(of range: NSRange) -> (rect: NSRect, covered: NSRange) {
        typealias Back = @convention(block) (NSRect, NSRange) -> Void
        let far: (NSRect, NSRange)? = later("firstRectForCharacterRange:completionHandler:") { imp, object, selector, done in
            unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, NSRange, @escaping Back) -> Void).self)(object, selector, range) { done(($0, $1)) }
        }
        if let far { return far }
        var covered = NSRange(location: NSNotFound, length: 0)
        let rect = client.firstRect(forCharacterRange: range, actualRange: &covered)
        return (rect, covered)
    }
    func line(at index: Int) -> (rect: NSRect, font: NSFont?) {
        let marked = composedRange(), at = marked.location == NSNotFound ? selection().location : marked.location + index
        guard at != NSNotFound else { return (.zero, nil) }
        let font = string(NSRange(location: max(0, at - 1), length: 1)).flatMap {
            $0.length > 0 ? $0.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
        }
        return (rect(of: NSRange(location: at, length: 0)).rect, font)
    }
    func text(in range: NSRange) -> String? { string(range)?.string }
    private func string(_ range: NSRange) -> NSAttributedString? {
        typealias Back = @convention(block) (NSAttributedString?, NSRange) -> Void
        let far: NSAttributedString?? = later("attributedSubstringForProposedRange:completionHandler:") { imp, object, selector, done in
            unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, NSRange, @escaping Back) -> Void).self)(object, selector, range) { text, _ in done(text) }
        }
        if let far { return far }
        return client.attributedSubstring(forProposedRange: range, actualRange: nil)
    }
}

private final class TextViewField: CheckField {
    private let view: NSTextView
    override var client: NSTextInputClient? { view }

    init(before: String, after: String, size: CGFloat, lines: CGFloat?, multiple: CGFloat, paper: UInt32, ink: UInt32, align: NSTextAlignment, width: CGFloat) {
        view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 170))
        super.init(size: NSSize(width: width, height: 170))
        func color(_ hex: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineHeightMultiple = multiple
        if let lines { (style.minimumLineHeight, style.maximumLineHeight) = (lines, lines) }
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color(ink), .paragraphStyle: style]
        view.textContainerInset = NSSize(width: 16, height: 26)
        view.backgroundColor = color(paper)
        view.insertionPointColor = .systemBlue
        view.typingAttributes = attributes
        view.textStorage?.setAttributedString(NSAttributedString(string: before + after, attributes: attributes))
        view.setSelectedRange(NSRange(location: (before as NSString).length, length: 0))
        window.contentView = view
        window.makeFirstResponder(view)
    }
}

private final class TextFieldField: CheckField {
    private let field: NSTextField
    override var client: NSTextInputClient? { field.currentEditor() as? NSTextView }

    init(_ text: String, search: Bool) {
        field = search ? NSSearchField(string: text) : NSTextField(string: text)
        super.init(size: NSSize(width: 460, height: 120))
        field.font = .systemFont(ofSize: 15)
        field.frame = NSRect(x: 60, y: 50, width: 260, height: 28)
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        let label = NSTextField(labelWithString: "收件人")
        label.frame = NSRect(x: 8, y: 54, width: 50, height: 20)
        let aside = NSTextField(labelWithString: "旁边的字")
        aside.frame = NSRect(x: 330, y: 54, width: 120, height: 20)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 120))
        [label, field, aside].forEach(root.addSubview)
        window.contentView = root
    }

    override func ready(_ go: @escaping () -> Void) {
        show()
        window.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: go)
    }
}

private final class WebField: CheckField {
    private let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 620, height: 170))
    private let html: String
    private let lined: Bool
    override var underlines: Bool { lined }
    override var client: NSTextInputClient? { web as Any as? NSTextInputClient }
    override var sets: Double { 0.016 }

    /// (Chromium's characters stand in a taller place than WebKit's: 22 points for type of 15.)
    override func inlineAnswers(_ text: String, start: NSRect?, window: NSRect?) -> InlineAnswers {
        var answers = super.inlineAnswers(text, start: start, window: window)
        guard lined else { return answers }
        answers.edges = answers.edges.map { edge in
            var edge = edge
            if edge.rect.height > 0 { (edge.rect.origin.y, edge.rect.size.height) = (edge.rect.minY - 3, edge.rect.height + 5) }
            return edge
        }
        return answers
    }

    init(_ html: String, lined: Bool = false) {
        self.html = html
        self.lined = lined
        super.init(size: NSSize(width: 620, height: 170))
        window.contentView = web
    }

    override func ready(_ go: @escaping () -> Void) {
        show()
        window.makeFirstResponder(web)
        web.loadHTMLString("<meta charset=utf-8><body style='margin:24px'>" + html, baseURL: nil)
        loaded(go)
    }

    private func loaded(_ go: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            guard !web.isLoading else { return loaded(go) }
            web.evaluateJavaScript("f();1") { _, _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: go) }
        }
    }
}

/// A field that answers the way some apps do. Its text is only pretended.
private final class LiarField: CheckField, PageClient {
    enum Lie {
        /// Knows only where its caret is, whatever it's asked (Qt).
        case caretOnly
        /// Sets text a few frames after it's told, and until then speaks of the text before.
        case late
        /// Takes text but won't say anything about it (many games).
        case silent
        /// Always the same spot.
        case sameSpot
        /// Doesn't show text being composed at all.
        case notShown
        /// Sizes that no writing has.
        case sizes
        /// Says the text is off beyond its window.
        case elsewhere
    }

    private let lie: Lie
    private var now = ""
    override var page: PageClient? { self }
    override var direct: PageClient? { nil }
    var lifted: Bool? = false
    func refresh() -> Bool { true }

    init(_ lie: Lie) {
        self.lie = lie
        super.init(size: NSSize(width: 460, height: 120))
    }

    override func setMarked(_ text: NSAttributedString, caret: Int) {
        super.setMarked(text, caret: caret)
        if lie == .late {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.now = text.string }
        } else {
            now = text.string
        }
    }

    private func width(_ n: Int) -> CGFloat { InlineFit.measures(now).prefix(n).reduce(0, +) * 16 }
    private var origin: NSPoint { NSPoint(x: window.frame.minX + 60, y: window.frame.minY + 60) }
    private func at(_ n: Int, _ m: Int) -> NSRect { NSRect(x: origin.x + width(n), y: origin.y, width: width(m) - width(n), height: 22) }

    func composedRange() -> NSRange {
        switch lie {
        case .notShown: return NSRange(location: NSNotFound, length: 0)
        case .silent: return NSRange(location: 0, length: (marked as NSString).length)
        default: return now.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: (now as NSString).length)
        }
    }
    func selection() -> NSRange { NSRange(location: (now as NSString).length, length: 0) }
    func rect(of range: NSRange) -> (rect: NSRect, covered: NSRange) {
        let end = (now as NSString).length
        switch lie {
        case .caretOnly: return (NSRect(x: at(end, end).minX, y: origin.y, width: 1, height: 22), range)
        case .silent: return (.zero, range)
        case .sameSpot: return (NSRect(x: origin.x, y: origin.y, width: 0, height: 22), range)
        case .sizes: return (NSRect(x: origin.x, y: origin.y, width: 400, height: 22), range)
        case .elsewhere: return (at(range.location, min(end, NSMaxRange(range))).offsetBy(dx: 900, dy: 0), range)
        default: return (at(range.location, min(end, NSMaxRange(range))), range)
        }
    }
    func line(at index: Int) -> (rect: NSRect, font: NSFont?) {
        switch lie {
        case .silent: return (.zero, nil)
        case .notShown, .sameSpot: return (NSRect(x: origin.x, y: origin.y, width: 0, height: 22), nil)
        case .sizes: return (NSRect(x: origin.x + CGFloat(index) * 400, y: origin.y, width: 0, height: 22), nil)
        default: return index > 0 && index >= (now as NSString).length ? (.zero, nil) : (rect(of: NSRange(location: index, length: 0)).rect, nil)
        }
    }
    func text(in range: NSRange) -> String? { nil }
}
