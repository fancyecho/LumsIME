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

    // 16ab-3. 日出: which light it is, room for its sun and its water, and pictures light and dark enough for
    // the ink to tell them apart wherever words can stand
    check([4, 5, 8, 9, 15, 16, 19, 20].map { LumaHour.at(hour: $0) } == [.night, .dawn, .dawn, .day, .day, .dusk, .dusk, .night], "sunrise: and they change on time")
    // The same moment each day, before and after a place's clocks change: the light goes by the clock on the wall.
    func light(_ place: String, _ moment: String) -> LumaHour {
        LumaHour.auto.light(at: ISO8601DateFormatter().date(from: moment)!, in: TimeZone(identifier: place)!)
    }
    check(light("America/New_York", "2026-03-07T09:30:00Z") == .night && light("America/New_York", "2026-03-08T09:30:00Z") == .dawn, "clock: New York's summer time begins (4:30, then 5:30)")
    check(light("America/New_York", "2026-10-31T09:30:00Z") == .dawn && light("America/New_York", "2026-11-01T09:30:00Z") == .night, "clock: and ends")
    check(light("Australia/Sydney", "2026-04-03T18:30:00Z") == .dawn && light("Australia/Sydney", "2026-04-05T18:30:00Z") == .night, "clock: Sydney's ends in April")
    check(light("Asia/Shanghai", "2026-01-15T21:30:00Z") == .dawn && light("Asia/Shanghai", "2026-07-15T21:30:00Z") == .dawn, "clock: Shanghai has none")
    check(LumaClock.day(at: ISO8601DateFormatter().date(from: "2026-01-01T03:00:00Z")!, in: TimeZone(identifier: "America/New_York")!) == "2025-12-31", "clock: the day is that place's too")
    let newYork = Place("America/New_York")!, winter = ISO8601DateFormatter().date(from: "2026-01-15T12:00:00Z")!, summer = ISO8601DateFormatter().date(from: "2026-07-15T12:00:00Z")!
    check(newYork.distance(at: winter) == "GMT-5" && newYork.distance(at: summer) == "GMT-4", "places: the distance from Greenwich is the day's")
    check(Place("Asia/Kolkata")!.distance() == "GMT+5:30" && Place("America/St_Johns")!.distance(at: winter) == "GMT-3:30", "places: half hours too")
    check(Place("Mars/Olympus") == nil && Set(Place.all.map(\.city)).count == Place.all.count, "places: each city once")
    for (text, id) in [("北京", "Asia/Shanghai"), ("shanghai", "Asia/Shanghai"), ("纽约", "America/New_York"), ("new york", "America/New_York"), ("日本", "Asia/Tokyo"), ("sao paulo", "America/Sao_Paulo")] {
        check(Place.matching(text).contains { $0.id == id }, "places: \(text) finds \(id) (got \(Place.matching(text).map(\.id)))")
    }
    check(LumaHour.dusk.light() == .dusk && LumaHour.auto.light() != .auto, "sunrise: a light that's kept stays")
    let sunny = LumenStyle(dark: false, effect: .flow, glass: .sunrise)
    check(sunny.harbour && !sunny.liquid && sunny.effect == .off, "sunrise: no other light in it")
    check(!LumenStyle(dark: false).harbour && LumaGlass.offered.contains(.sunrise), "sunrise: only when chosen, and always offered")
    for size in LumaTextSize.allCases {
        let s = LumenStyle(dark: false, size: size, glass: .sunrise)
        check(s.numberWidth >= 19.2 * s.brush, "sunrise: the sun fits its place at \(size)")
        check(s.barePadding.bottom + s.cellPadding.bottom >= s.water(.row, height: 0) * 0.98, "sunrise: the words stand clear of the water at \(size)")
    }
    for hour in [LumaHour.dawn, .day, .dusk, .night] {
        for dark in [false, true] {
            for kind in [Harbour.Kind.row, .card] {
                let s = LumenStyle(dark: dark, glass: .sunrise, hour: hour), high: CGFloat = kind == .row ? 55 : 200
                let canvas = s.canvas(kind, dark: dark, height: high, radius: s.radius), picture = Harbour.paint(canvas)
                var least = 1.0, most = 0.0
                for y in stride(from: 0, to: canvas.horizon, by: 3) {
                    for x in stride(from: 0, to: picture.width, by: 11) {
                        let i = (y * picture.width + x) * 4, p = picture.pixels
                        let grey = (0.3 * Double(p[i]) + 0.59 * Double(p[i + 1]) + 0.11 * Double(p[i + 2])) / 255
                        (least, most) = (min(least, grey), max(most, grey))
                    }
                }
                check(dark ? most < 0.47 : least > 0.67, String(format: "sunrise: ink holds on \(hour) \(kind) \(dark ? "dark" : "light") (%.2f to %.2f)", least, most))
                // The ink is a colour, not black, and the words not chosen are fainter still: read against the worst spot there is.
                let light = HarbourLight.of(hour), full = (dark ? light.foam : light.ink).rgb, faint = light.faint.rgb
                func shine(_ c: SIMD3<Double>) -> Double {
                    let l = [c.x, c.y, c.z].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
                    return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
                }
                let sky = shine(SIMD3(repeating: dark ? most : least))
                for (what, strength, enough) in [("word", s.word, 4.5), ("number", s.label, 3)] {
                    let ink = shine(full + (faint - full) * (1 - strength)), ratio = (max(sky, ink) + 0.05) / (min(sky, ink) + 0.05)
                    check(ratio >= enough, String(format: "sunrise: a \(what) reads on \(hour) \(kind) \(dark ? "dark" : "light") (%.1f)", ratio))
                }
            }
        }
    }
    let row = sunny.canvas(.row, dark: false, height: 55, radius: sunny.radius)
    if let slab = Harbour.slab(row, width: 640) {
        check(slab.width == 640 && slab.height == 110, "sunrise: a slab as large as its bar")
        check(Harbour.slab(row, width: 640) === slab, "sunrise: kept for the next key")
    } else {
        check(false, "sunrise: a slab is poured")
    }
    for width in [2, 9, 40, 3000, 9000] { check(Harbour.slab(row, width: width)?.width == width, "sunrise: a slab \(width) wide") }

    // 16ac. What says AI assist is thinking: one mark, never two
    let thinker = PanelModel()
    thinker.glass = .frosted
    thinker.showPinyin = false
    thinker.aiPending = true
    func mark(_ cat: LumaCat, pinyin: Bool = false) -> PanelModel.ThinkingMark {
        thinker.catChoice = cat
        thinker.showPinyin = pinyin
        return thinker.thinkingMark
    }
    check(mark(.thinking) == .cat && mark(.off) == .spark && mark(.always) == .none, "thinking: the cat, else a spark")
    check(mark(.off, pinyin: true) == .none, "thinking: the pinyin line has its own spark")
    thinker.glass = .sunrise
    check(LumaCat.allCases.allSatisfy { mark($0) == .spark && thinker.cat == .off }, "thinking: no cat on 日出, whatever is chosen for it")
    thinker.glass = .frosted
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
