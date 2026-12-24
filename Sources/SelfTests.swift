import AppKit
import CryptoKit

/// Automated unit & regression tests run via `LumaIME --test` (used by `scripts/test.sh` and CI).
@MainActor
func runUnitTests() {
    var passed = 0
    var failed = 0

    func check(_ condition: @autoclosure () -> Bool, _ name: String) {
        if condition() {
            passed += 1
        } else {
            failed += 1
            print("FAIL: \(name)")
        }
    }

    // 1. Syllables splitting & respace caret preservation
    check(Syllables.split("jintiantianqi") == ["jin", "tian", "tian", "qi"], "Syllables.split full phrase")
    check(Syllables.split("zhongg") == ["zhong", "g"], "Syllables.split trailing prefix")
    let (spaced, caretMid) = Syllables.respace("jin tian qizhenhao", caret: 12)
    check(spaced == "jin tian qi zhen hao", "Syllables.respace text")
    check(caretMid == 13, "Syllables.respace caret inside next syllable (got \(caretMid))")
    let (_, caretEnd) = Syllables.respace("jin tian qizhenhao", caret: 18)
    check(caretEnd == 20, "Syllables.respace caret at end shifts by +2 spaces (got \(caretEnd))")

    // 2. PinyinHeader tone & correction flags
    let header = PinyinHeader.make(preedit: "mie you shi jian", candidate: "没有时间", corrected: "mei you shi jian")
    check(header.lead.count == 4, "PinyinHeader syllable count")
    check(header.lead.first?.corrected == true, "PinyinHeader flags corrected first syllable")
    check(header.lead.dropFirst().allSatisfy { !$0.corrected }, "PinyinHeader keeps untouched syllables clear")

    // 3. Updater version comparison
    check(Updater.isVersion("0.8.0", newerThan: "0.7.2"), "Updater newer minor")
    check(Updater.isVersion("0.7.10", newerThan: "0.7.2"), "Updater numeric patch")
    check(!Updater.isVersion("0.7.2", newerThan: "0.7.2"), "Updater equal")
    check(!Updater.isVersion("0.7.1", newerThan: "0.7.2"), "Updater older")
    check(Updater.isVersion("1.0", newerThan: "0.9.9"), "Updater different segment count")

    // 4. AI endpoint HTTPS enforcement vs localhost exemption (preserve user settings)
    let savedModel = AISettings.customModel
    let savedBaseURL = AISettings.customBaseURL
    let savedExcluded = UserDefaults.standard.stringArray(forKey: "aiExcludedApps")
    defer {
        AISettings.customModel = savedModel
        AISettings.customBaseURL = savedBaseURL
        if let savedExcluded {
            UserDefaults.standard.set(savedExcluded, forKey: "aiExcludedApps")
        } else {
            UserDefaults.standard.removeObject(forKey: "aiExcludedApps")
        }
    }
    AISettings.customModel = "test-model"
    AISettings.customBaseURL = "http://example.com/v1"
    var gotInsecure = false
    do {
        _ = try AISettings.validatedConfig(for: .custom, key: "sk-test")
    } catch AIError.insecureEndpoint {
        gotInsecure = true
    } catch {}
    check(gotInsecure, "AISettings rejects remote http:// endpoint")

    AISettings.customBaseURL = "http://localhost:11434/v1"
    check((try? AISettings.validatedConfig(for: .custom, key: "sk-test")) != nil, "AISettings allows http://localhost")
    AISettings.customBaseURL = "http://127.0.0.1:8000/v1"
    check((try? AISettings.validatedConfig(for: .custom, key: "sk-test")) != nil, "AISettings allows http://127.0.0.1")
    AISettings.customBaseURL = "https://api.example.com/v1"
    check((try? AISettings.validatedConfig(for: .custom, key: "sk-test")) != nil, "AISettings allows https:// remote")

    // 5. AI per-app exclusion defaults
    AISettings.resetExcludedApps()
    check(AISettings.isExcluded("com.apple.Terminal"), "Terminal excluded by default")
    check(AISettings.isExcluded("com.1password.1password"), "1Password excluded by default")
    check(!AISettings.isExcluded("com.apple.Notes"), "Notes allowed by default")

    // 6. Private atomic file persistence (0o600)
    let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("luma-priv-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: tmpURL) }
    LumaPaths.writePrivate(Data("{\"ok\":true}".utf8), to: tmpURL)
    let attrs = try? FileManager.default.attributesOfItem(atPath: tmpURL.path)
    let perms = (attrs?[.posixPermissions] as? NSNumber)?.intValue
    check(perms == 0o600, "LumaPaths.writePrivate sets 0600 permissions (got \(String(describing: perms)))")

    // 7. HabitMemory learning & contextual promotion
    HabitMemory.shared.clear()
    HabitMemory.shared.record("试验", after: "开展研究")
    check(HabitMemory.shared.pick(["实验", "试验"], after: "开展研究") == nil, "HabitMemory threshold requires 2 picks")
    HabitMemory.shared.record("试验", after: "开展研究")
    check(HabitMemory.shared.pick(["实验", "试验"], after: "开展研究") == 1, "HabitMemory promotes after 2 picks")
    check(HabitMemory.shared.pick(["实验", "试验"], after: "科学") == nil, "HabitMemory does not bleed across contexts")
    HabitMemory.shared.clear()

    // 8. AIMemory remember & wearDown
    AIMemory.shared.clear()
    AIMemory.shared.remember("daishuyuzishi", "代数余子式")
    check(AIMemory.shared.lookup("daishuyuzishi") == "代数余子式", "AIMemory remembers pick")
    AIMemory.shared.wearDown("daishuyuzishi", "代数余子式")
    check(AIMemory.shared.lookup("daishuyuzishi") == nil, "AIMemory wears down to nil")
    AIMemory.shared.clear()

    // 9. Keys that aren't text never reach Rime as characters
    func key(_ chars: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
    }
    check(KeyMap.keysym(for: key("\u{F708}", 96, .function)) == nil, "KeyMap ignores F5's function-key character")
    check(KeyMap.keysym(for: key("a", 0)) == 0x61, "KeyMap still maps letters")
    check(KeyMap.keysym(for: key("é", 0)) == 0x0100_00e9, "KeyMap still maps non-ASCII text")
    check(!KeyMap.isText("\u{F702}") && !KeyMap.isText("\u{7f}") && KeyMap.isText("“"), "KeyMap.isText")

    // 10. Luma's record of the text before the caret follows navigation, deletion and clicks
    final class Sink: TextSink {
        var text = ""
        func insert(_ t: String) { text += t }
        func setMarked(_ t: NSAttributedString, caret: Int) {}
        func caretRect() -> NSRect { .zero }
        func markedAttributes() -> [NSAttributedString.Key: Any] { [:] }
        func textBeforeCaret(_ count: Int) -> String? { nil }
    }
    let engine = InputEngine()
    let sink = Sink()  // the engine holds its sink weakly
    engine.sink = sink
    func type(_ letters: String) {
        for ch in letters { _ = engine.handle(key(String(ch), 0xffff)) }
        _ = engine.handle(key(" ", 49))
    }
    type("nihao")
    check(engine.typingContext == "你好", "context records a commit (got \(engine.typingContext))")
    _ = engine.handle(key("\u{F708}", 96, .function))
    check(engine.typingContext == "你好", "context ignores F5 (got \(engine.typingContext.unicodeScalars.map { String($0.value, radix: 16) }))")
    _ = engine.handle(key("\u{7f}", 51))
    check(engine.typingContext == "你", "context drops a character on Backspace (got \(engine.typingContext))")
    _ = engine.handle(key("\u{F702}", 123, .option))
    check(engine.typingContext == "", "context resets on Option+Left (got \(engine.typingContext.unicodeScalars.map { String($0.value, radix: 16) }))")
    type("nihao")
    _ = engine.handle(key("\u{7f}", 51, .option))
    check(engine.typingContext == "", "context resets on Option+Backspace (got \(engine.typingContext))")
    _ = engine.handle(key("“", 33, .option))
    check(engine.typingContext == "“", "context records an Option symbol (got \(engine.typingContext))")
    type("nihao")
    let click = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                   context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    check(!engine.handle(click), "a click goes on to the app")
    check(engine.typingContext == "", "context resets on a click (got \(engine.typingContext))")
    check(sink.text.hasPrefix("你好"), "the engine's commits reached the text (got \(sink.text))")
    engine.close()
    HabitMemory.shared.clear()

    // 11. Grammar model: waiting between attempts, and spotting a replaced file early
    check(GrammarModel.retryDelay(failures: 1, mismatch: false) == 3600, "grammar retry after 1 failure: an hour")
    check(GrammarModel.retryDelay(failures: 3, mismatch: false) == 4 * 3600, "grammar retry doubles")
    check(GrammarModel.retryDelay(failures: 9, mismatch: false) == 24 * 3600, "grammar retry tops out at a day")
    check(GrammarModel.retryDelay(failures: 1, mismatch: true) == 7 * 24 * 3600, "grammar retry after a wrong file: a week")
    func response(_ status: Int, _ headers: [String: String]) -> HTTPURLResponse {
        HTTPURLResponse(url: GrammarModel.source, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }
    let size = String(GrammarModel.byteCount)
    check(GrammarModel.announcesWrongSize(response(200, ["Content-Length": "383928364"])), "grammar: wrong size spotted")
    check(!GrammarModel.announcesWrongSize(response(200, ["Content-Length": size])), "grammar: right size passes")
    check(!GrammarModel.announcesWrongSize(response(206, ["Content-Range": "bytes 1000-\(GrammarModel.byteCount - 1)/\(size)"])),
          "grammar: right size passes on resume")
    check(GrammarModel.announcesWrongSize(response(206, ["Content-Range": "bytes 1000-383928363/383928364"])),
          "grammar: wrong size spotted on resume")

    // 12. Release signatures
    let signer = Curve25519.Signing.PrivateKey()
    let signerPublic = signer.publicKey.rawRepresentation.base64EncodedString()
    let digest = SHA256.hash(data: Data("LumaIME.zip".utf8))
    let signature = try! signer.signature(for: Data(digest))
    check((try? Updater.verifySignature(Data(signature.base64EncodedString().utf8), digest: digest, publicKey: signerPublic)) != nil,
          "signature: base64 text verifies")
    check((try? Updater.verifySignature(signature, digest: digest, publicKey: signerPublic)) != nil, "signature: raw bytes verify")
    check((try? Updater.verifySignature(signature, digest: SHA256.hash(data: Data("other".utf8)), publicKey: signerPublic)) == nil,
          "signature: another archive fails")
    let stranger = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
    check((try? Updater.verifySignature(signature, digest: digest, publicKey: stranger)) == nil, "signature: another key fails")
    check(Updater.releasePublicKey.flatMap { Data(base64Encoded: $0) }.flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) } != nil,
          "signature: the app's release key is a valid Ed25519 key")

    // 13. Updating: the user folder staged for deploying, and the build moved back into place
    let fm = FileManager.default
    let scratch = fm.temporaryDirectory.appendingPathComponent("luma-stage-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: scratch) }
    let user = scratch.appendingPathComponent("user"), staged = scratch.appendingPathComponent("staged")
    func write(_ path: String, _ text: String, in dir: URL) {
        let url = dir.appendingPathComponent(path)
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
    for path in ["default.custom.yaml", "custom_phrase.txt", "lua/mine.lua", "build/old.bin", "rime_ice.userdb/LOCK",
                 "habits.json", "ai_keys.json", "keys.log", "model.gram", ".grammar-download.resume", "sync/x"] {
        write(path, "x", in: user)
    }
    try? Updater.stageUserFolder(from: user, to: staged)
    let stagedNames = Set((try? fm.subpathsOfDirectory(atPath: staged.path)) ?? [])
    check(["default.custom.yaml", "custom_phrase.txt", "lua/mine.lua", "build/old.bin"].allSatisfy(stagedNames.contains),
          "staging copies config, scripts and the build (got \(stagedNames.sorted()))")
    check(!stagedNames.contains { $0.hasPrefix("rime_ice.userdb") || $0.hasSuffix(".json") || $0.hasSuffix(".gram")
                                  || $0.hasSuffix(".log") || $0.hasPrefix(".") || $0.hasPrefix("sync") },
          "staging leaves learned words, keys, records and the model behind (got \(stagedNames.sorted()))")
    write("built/old.bin", "new", in: scratch)
    write("built/added.yaml", "new", in: scratch)
    write("build/kept.bin", "old", in: user)
    try? Updater.moveBuild(from: scratch.appendingPathComponent("built"), to: user.appendingPathComponent("build"))
    func read(_ name: String) -> String? { try? String(contentsOf: user.appendingPathComponent("build/\(name)"), encoding: .utf8) }
    check(read("old.bin") == "new" && read("added.yaml") == "new" && read("kept.bin") == "old",
          "the new build replaces files by name and keeps the rest")

    // 14. Arranging the page: what may lead, what goes to the lane, how keys and labels map
    typealias A = CandidateArrangement
    let page = A.Page(texts: ["实验", "试验", "时间", "事件"])
    func ai(_ texts: [String], atHand: Bool = false, remembered: Bool = false, sure: Bool = false,
            context: Bool = false) -> AISuggestions {
        AISuggestions(pinyin: "shiyan", texts: texts, atHand: atHand, remembered: remembered, sure: sure, withContext: context)
    }
    let identity: [A.Entry] = [.rime(0), .rime(1), .rime(2), .rime(3)]
    check(A.arrange(page, suggestions: nil, habit: nil) == (identity, []), "arrange: Rime's order by default")
    check(A.arrange(page, suggestions: nil, habit: 1).list == [.rime(1), .rime(0), .rime(2), .rime(3)], "arrange: a habit lifts its word")
    check(A.arrange(page, suggestions: ai(["新词"], atHand: true, remembered: true), habit: 1).list.first == .ai(0),
          "arrange: a remembered AI pick leads, over a habit")
    let late = A.arrange(page, suggestions: ai(["时间", "新词"]), habit: nil)
    check(late.list == identity && late.lane == [.ai(1)], "arrange: a late answer moves nothing; a reading in sight is only marked")
    check(A.arrange(page, suggestions: ai(["事件"]), habit: nil).lane == [.ai(0)], "arrange: a reading out of sight joins the lane")
    check(A.arrange(page, suggestions: ai(["时间"], atHand: true, sure: true, context: true), habit: nil).list.first == .rime(2),
          "arrange: a sure answer at hand, with context, leads")
    check(A.arrange(page, suggestions: ai(["时间"], atHand: true, sure: true), habit: nil).list.first == .rime(0),
          "arrange: without context, a sure answer doesn't lead")
    var composed = page
    composed.firstComposed = true
    check(A.arrange(composed, suggestions: ai(["时间"], atHand: true), habit: nil).list.first == .rime(2),
          "arrange: an answer at hand leads over a phrase Rime pieced together")
    check(A.arrange(composed, suggestions: ai(["新词"], atHand: true), habit: nil).list == [.ai(0), .rime(1), .rime(2), .rime(3), .rime(0)],
          "arrange: which goes to the end then")
    check(A.arrange(page, suggestions: ai(["时间"], atHand: true, sure: true, context: true), habit: 1).list.first == .rime(1),
          "arrange: a habit leads over the model's guess")
    var later = page
    later.pageNo = 1
    check(A.arrange(later, suggestions: ai(["新词"], atHand: true, remembered: true), habit: 1) == (identity, []),
          "arrange: later pages stay as Rime has them")
    var editing = page
    editing.caretAtEnd = false
    check(A.arrange(editing, suggestions: nil, habit: 1) == (identity, []), "arrange: no reordering while editing mid-input")
    check(A.arrange(page, suggestions: ai(["甲", "乙", "丙", "丁"]), habit: nil).lane.count == 3, "arrange: the lane holds three")
    check(A.laneKeys(selectKeys: A.digits, pageSize: 7) == ["8", "9", "0"], "lane keys: 8 9 0 with seven per page")
    check(A.laneKeys(selectKeys: A.digits, pageSize: 5) == ["6", "7", "8"], "lane keys: 6 7 8 with five per page")
    check(A.laneKeys(selectKeys: A.digits, pageSize: 9) == ["0"], "lane keys: 0 with nine per page")
    check(A.laneKeys(selectKeys: [";", "'", ","], pageSize: 3) == ["1", "2", "3"], "lane keys: free digits with custom select keys")
    check(A.entry(forKey: "8", selectKeys: A.digits, laneKeys: ["8", "9", "0"], laneStart: 7, count: 9) == 7, "keys: 8 takes the lane's first")
    check(A.entry(forKey: "0", selectKeys: A.digits, laneKeys: ["8", "9", "0"], laneStart: 7, count: 9) == nil, "keys: no third lane word")
    check(A.entry(forKey: "3", selectKeys: A.digits, laneKeys: ["8", "9", "0"], laneStart: 7, count: 9) == 2, "keys: 3 takes the third")
    check(A.entry(forKey: "'", selectKeys: [";", "'"], laneKeys: [], laneStart: 2, count: 2) == 1, "keys: custom select keys pick by position")
    check(A.label(at: 1, laneStart: 3, laneKeys: ["4"], pageLabels: ["①", "②", "③"]) == "②", "labels: the position's own label")
    check(A.label(at: 3, laneStart: 3, laneKeys: ["4"], pageLabels: ["①", "②", "③"]) == "4", "labels: the lane key")
    check(A.label(at: 3, laneStart: 3, laneKeys: [], pageLabels: ["①", "②", "③"]) == "⇥", "labels: Tab when no digit is free")

    // 15. Settings reach live sessions: English punctuation in Chinese mode
    do {
        let engine = InputEngine()
        let sink = Sink()
        engine.sink = sink
        let saved = UserDefaults.standard.object(forKey: "chinesePunctuation")  // the user's own, if this Mac has Luma
        LumaSettings.chinesePunctuation = false
        for ch in "nihao" { _ = engine.handle(key(String(ch), 0xffff)) }
        // (Rime commits the word and leaves the ASCII comma to the app.)
        let passed = !engine.handle(key(",", 43))
        check(sink.text == "你好" && passed, "punctuation off: the comma goes to the app as typed (got \(sink.text))")
        LumaSettings.chinesePunctuation = true
        for ch in "nihao" { _ = engine.handle(key(String(ch), 0xffff)) }
        _ = engine.handle(key(",", 43))
        check(sink.text == "你好你好，", "punctuation back on: a Chinese comma (got \(sink.text))")
        UserDefaults.standard.set(saved, forKey: "chinesePunctuation")
        engine.close()
        HabitMemory.shared.clear()
    }

    // 16. Page size through Rime's levers: written to default.custom.yaml, effective after deploying
    check(Rime.shared.customize("default", "menu/page_size", int: 6), "levers write default.custom.yaml")
    let custom = (try? String(contentsOfFile: LumaPaths.user + "/default.custom.yaml", encoding: .utf8)) ?? ""
    check(custom.contains("page_size") && custom.contains("rime_ice"), "the patch keeps schema_list (got \(custom))")
    Rime.shared.shutdown()
    Rime.shared.start(fullCheck: true, wait: true)
    check(Rime.shared.schemaInt("rime_ice", "menu/page_size") == 6, "page size 6 after deploying")
    Rime.shared.customize("default", "menu/page_size", int: 7)

    // 16a. The lens magnifies the word under it and glides it on
    typealias M = LensMagnification
    func near(_ a: CGFloat, _ b: Double) -> Bool { abs(Double(a) - b) < 0.0005 }
    check(near(M.scale(lens: 2, index: 2, width: 40, room: 6), 1.1), "lens: what is under it, a tenth larger")
    check(near(M.scale(lens: 2, index: 3, width: 40, room: 6), 1.0), "lens: the next word, as it is")
    check(near(M.scale(lens: 2.5, index: 2, width: 40, room: 6), 1.05)
          && near(M.scale(lens: 2.5, index: 3, width: 40, room: 6), 1.05), "lens: halfway, both half magnified")
    check(near(M.scale(lens: 0, index: 0, width: 120, room: 6), 1.05), "lens: a long word grows 3 pt a side at most")
    check(near(M.scale(lens: 0, index: 0, width: 120, room: 12), 1.1), "lens: down the card, room to grow")
    check(near(M.scale(lens: 0, index: 0, width: 240, room: 12), 1.05), "lens: down the card, never past the cell")
    let stretch = LensStretch.keyframes, top = stretch.firstIndex(of: stretch.max()!)!
    check(stretch.allSatisfy { $0 >= 1 } && stretch.last == 1
          && zip(stretch[top...], stretch[top...].dropFirst()).allSatisfy { $0 >= $1 },
          "lens stretch: drawn out, then back in once, never past its size or out again")

    // 16aa. Feelings are read from whole phrases, never from words that happen to hold one
    for text in ["不开心", "不喜欢", "不喜欢你", "困难", "贫困", "积累", "累计", "睡眠不足", "我想你应该先看看", "想你帮个忙", "必胜客",
                 "感谢信", "谢谢但不用了", "他睡了", "可爱你", "加油站", "没说晚安", "他说生日快乐", "节哀", "哈哈镜"] {
        check(Mood.of(text) == nil, "no flourish for \(text) (got \(Mood.of(text).map(\.rawValue) ?? "-"))")
        check(CatFace.of(text) == .calm, "the cat stays calm at \(text) (got \(CatFace.of(text)))")
    }
    for (text, mood) in [("生日快乐", Mood.celebrate), ("祝你生日快乐！", .celebrate), ("祝小明生日快乐", .celebrate), ("恭喜你", .celebrate),
                         ("晚安", .goodnight), ("妈妈晚安", .goodnight), ("我先睡了", .goodnight), ("我想你了", .love), ("我也爱你", .love),
                         ("大家加油", .cheer), ("哈哈哈哈", .laugh), ("笑死我了", .laugh), ("谢谢你", .thanks), ("非常感谢", .thanks), ("🎉", .celebrate)] {
        check(Mood.of(text) == mood, "a flourish for \(text) (got \(Mood.of(text).map(\.rawValue) ?? "-"))")
    }
    for (text, face) in [("好困", CatFace.sleepy), ("晚安", .sleepy), ("太开心了", .happy), ("哈哈", .happy), ("我好喜欢", .happy),
                         ("天哪", .surprised), ("不会吧", .surprised)] {
        check(CatFace.of(text) == face, "the cat at \(text): \(face) (got \(CatFace.of(text)))")
    }

    // 16ab. Text size: at 15 points it is exactly the design's measures, and the rest follow it
    let plain = LumenStyle(dark: false, size: .small), big = LumenStyle(dark: false, size: .huge)
    check(plain.radius == 15 && plain.cellPadding.leading == 9 && plain.labelGap == 5, "size: the design's own measures at 15 points")
    check(big.radius == 24 && big.cellPadding.leading > plain.cellPadding.leading, "size: the glass grows with its words (got \(big.radius))")

    // 16ab-2. Liquid glass only where the system has it, and never against the accessibility settings
    check(!LumenStyle(dark: false).liquid, "glass: frosted unless asked")
    check(LumenStyle(dark: false, glass: .liquid).liquid == LumaGlass.liquidWorks, "glass: liquid where it works")
    check(!LumenStyle(dark: false, glass: .frosted).liquid, "glass: frosted when chosen")
    let opaque = LumenStyle(dark: false, access: PanelAccessibility(reduceTransparency: true))
    check(!opaque.liquid && opaque.solid && opaque.inkPivot == 0.58, "glass: Reduce Transparency gives a plain plate and its ink")
    check(!LumenStyle(dark: true, access: PanelAccessibility(increaseContrast: true)).liquid, "glass: Increase Contrast too")

    // 16ac. What says AI assist is thinking: one mark, never two
    let thinker = PanelModel()
    thinker.showPinyin = false
    thinker.aiPending = true
    func mark(_ cat: LumaCat, pinyin: Bool = false) -> PanelModel.ThinkingMark {
        thinker.cat = cat
        thinker.showPinyin = pinyin
        return thinker.thinkingMark
    }
    check(mark(.thinking) == .cat && mark(.off) == .spark && mark(.always) == .none, "thinking: the cat, else a spark")
    check(mark(.off, pinyin: true) == .none, "thinking: the pinyin line has its own spark")
    thinker.laneStart = 1
    check(mark(.thinking) == .none, "thinking: over once an answer is on the bar")

    // 16ad. Both languages have every string
    func strings(_ language: String) -> [String: String] {
        Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language)
            .flatMap { NSDictionary(contentsOfFile: $0) as? [String: String] } ?? [:]
    }
    let zh = strings("zh-Hans"), en = strings("en")
    check(!zh.isEmpty && Set(zh.keys) == Set(en.keys), "strings: the same keys in both (differ: \(Set(zh.keys).symmetricDifference(en.keys).sorted()))")
    func formats(_ s: String) -> [String] { ["%@", "%d", "%%"].flatMap { f in Array(repeating: f, count: s.components(separatedBy: f).count - 1) } }
    let odd = zh.keys.filter { formats(zh[$0]!) != formats(en[$0] ?? "") }.sorted()
    check(odd.isEmpty, "strings: the same placeholders in both (differ: \(odd))")

    // 16b. Release notes in the reader's language, styled, without the install instructions
    let notes = """
    柔光改为按页面像素自适应的双光学混合
    Per-pixel dual-optics Soft glow

    - **修复光效消失**：改用 `.colorDodge` 与 `.lighten`。
      **Page-adaptive Soft glow**: `.colorDodge` (sunlight) and `.lighten`; two glasses, 通透 and 柔雾.

    0.2.0 及以上会自动更新，也可在输入法菜单中「检查更新…」。
    0.2.0 and later update themselves.

    ```bash
    curl …
    ```
    """
    let zhLines = ReleaseNotes.lines(notes, chinese: true)
    check(zhLines.map(\.text) == ["柔光改为按页面像素自适应的双光学混合", "**修复光效消失**：改用 `.colorDodge` 与 `.lighten`。"],
          "notes: Chinese lines only, up to the install note (got \(zhLines.map(\.text)))")
    check(zhLines.first?.lead == true && zhLines.last?.bullet == true, "notes: a headline and a bullet")
    let enLines = ReleaseNotes.lines(notes, chinese: false)
    check(enLines.count == 2 && enLines[1].bullet && enLines[1].text.hasPrefix("**Page-adaptive"),
          "notes: the English line under a bullet becomes the bullet (got \(enLines.map(\.text)))")
    check(ReleaseNotes.lines("Fixes.\n- One\n- Two", chinese: true).count == 3, "notes: one language only shows as it is")
    let styled = ReleaseNotes.attributed(notes, chinese: true).string
    check(!styled.contains("**") && !styled.contains("`") && styled.contains("•"), "notes: Markdown styled, not shown (got \(styled))")

    inlineTests(check)

    // 17. Rime lifecycle safety: shutdown guards session queries without crashing
    Rime.shared.shutdown()
    check(!Rime.shared.isReady, "Rime not ready after shutdown")
    check(Rime.shared.createSession() == 0, "Rime refuses createSession while shut down")
    check(!Rime.shared.processKey(1, 0x61, 0), "Rime ignores processKey while shut down")
    Rime.shared.start(fullCheck: false, wait: true)
    check(Rime.shared.isReady, "Rime ready again after restart")

    print("unit tests: \(passed) passed, \(failed) failed")
    if failed > 0 { exit(1) }
}

/// 描红: what stands in the line, and whether a field's answers can be believed. The numbers are what
/// real fields answered (AppKit, WebKit, Electron 43, Qt as its source has it).
@MainActor
private func inlineTests(_ check: (@autoclosure () -> Bool, String) -> Void) {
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
    // The notes beside it
    check(InlineNotes.brief("越广", beside: "月光") == "越广", "notes: a short one is whole")
    check(InlineNotes.brief("线性代数是何时", beside: "线性代数是合适") == "⋯是何时", "notes: a long one, where it differs (got \(InlineNotes.brief("线性代数是何时", beside: "线性代数是合适")))")
    check(InlineNotes.brief("我们明天早上去开会", beside: "我们明天下午去开会") == "⋯天早上去⋯", "notes: in the middle (got \(InlineNotes.brief("我们明天早上去开会", beside: "我们明天下午去开会")))")
    check(InlineNotes.brief("今天下午三点", beside: "今天下午") == "⋯三点", "notes: one that goes on, what it adds")
    check(InlineNotes.brief("线性代数", beside: "线性代数是合适") == "线性代数", "notes: one that takes only the beginning, whole")
    func screens(_ widths: [CGFloat], lane: Int? = nil, room: CGFloat, reserve: CGFloat = 0) -> [[Int]] {
        InlineNotes.screens(widths, lane: lane ?? widths.count, gap: 10, room: room, reserve: reserve, turning: 10)
    }
    check(screens([30, 30, 30, 30, 30, 30], room: 400) == [[0, 1, 2, 3], [4, 5]], "notes: four at a time at most")
    check(screens([30, 30, 30, 30], room: 125) == [[0, 1, 2], [3]], "notes: no more than there's room for")
    check(screens([300, 30], room: 100) == [[0], [1]], "notes: one always shows")
    let waiting = screens([30, 30, 30, 30], room: 160, reserve: 50), told = screens([30, 30, 30, 30, 40, 40], lane: 4, room: 160, reserve: 50)
    check(waiting[0] == [0, 1] && told[0] == [0, 1, 4], "notes: the model's readings come where their place was kept (got \(waiting) \(told))")
    check(told.flatMap { $0 }.sorted() == Array(0..<6), "notes: and every reading is on some screen")
    let place = InlineNotes.Place(end: NSRect(x: 100, y: 500, width: 30, height: 20), lineStart: 100, size: 15, alone: true, room: NSRect(x: 0, y: 0, width: 900, height: 900), edge: 330)
    let list = ["月光", "越广", "月谷", "月骨", "越", "月", "约"].enumerated().map { InlineNotes.Reading(text: $1, label: "\($0 + 1)") }
    let near = InlineNotes.readings(list, chosen: 0, more: (false, false), at: place, pick: { _ in })!
    check(near.zones.allSatisfy { near.frame.minX + $0.rect.maxX < 345 } && near.screens > 1, "notes: they stay inside the field")
    check(near.marks.contains { $0.text == "›" } && !near.marks.contains { $0.text == "‹" }, "notes: an arrow only where there's more")
    let after = InlineNotes.readings(list, chosen: 0, screen: 1, more: (false, false), at: place, pick: { _ in })!
    check(after.marks.contains { $0.text == "‹" } && Set(after.marks.map(\.text)).isDisjoint(with: ["越广"]), "notes: and the next few after them")
    check(InlineNotes.readings(list, chosen: 6, more: (false, false), at: place, pick: { _ in })!.marks.contains { $0.text == "约" }, "notes: the chosen one is always in sight")
    var crowded = place
    crowded.edge = 180
    check(InlineNotes.readings(list, chosen: 0, more: (false, false), at: crowded, pick: { _ in })!.frame.maxY < 490, "notes: with no room left on the line, below the field")
    let margins = InlineMargins(defaults: nil), wide = NSRect(x: 50, y: 0, width: 800, height: 600)
    check(margins.edge(app: "a", window: wide, x: 200, em: 15) == nil, "margins: not known before a line has been seen to end")
    margins.learn(app: "a", window: wide, left: 100, right: 500, em: 15)
    margins.learn(app: "a", window: wide.offsetBy(dx: 70, dy: 0), left: 170, right: 580, em: 15)
    check(margins.edge(app: "a", window: wide, x: 200, em: 15) == 510, "margins: the furthest seen, wherever the window is")
    check(margins.edge(app: "a", window: wide, x: 700, em: 15) == nil && margins.edge(app: "b", window: wide, x: 200, em: 15) == nil, "margins: of that field and that app")
    margins.learn(app: "a", window: wide, left: 100, right: 400, em: 15)
    check(margins.edge(app: "a", window: wide, x: 200, em: 15) == 400, "margins: a page laid out afresh is learned afresh")

    check(InlineComposer.pause([0.1, 0.1, 0.1]) == 0.34 && InlineComposer.pause([0.4, 0.5, 0.6]) == 0.76, "rest: never sooner than a third of a second, never late")
}
