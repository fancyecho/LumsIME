import Carbon
import Cocoa
import InputMethodKit
import SwiftUI

let arguments = CommandLine.arguments

func flag(_ name: String) -> Bool { arguments.contains(name) }

if flag("--register") {
    let status = TISRegisterInputSource(Bundle.main.bundleURL as CFURL)
    print(status == noErr ? "registered" : "register failed: \(status)")
    exit(0)
}

if flag("--deploy") || flag("--selftest") || flag("--test") || flag("--eval") || flag("--steady") || flag("--keys") {
    LumaPaths.bootRime(logToStderr: true)
    let started = Date()
    Rime.shared.start(fullCheck: true, wait: true)
    print(String(format: "deployed in %.1fs", Date().timeIntervalSince(started)))
    if flag("--selftest") { selfTest() }
    if flag("--test") { MainActor.assumeIsolated { runUnitTests() } }
    if let keys = LumaSettings.argument("--keys") { MainActor.assumeIsolated { probeKeys(keys) } }
    if let path = LumaSettings.argument("--eval") { evaluate(path) }
    if let path = LumaSettings.argument("--steady") { steadiness(path) }
    exit(0)
}

if flag("--fetch-model") {
    // Downloads the grammar model as the app does after installing, printing progress (for
    // installers and for testing the download itself with LUMA_USER_DIR).
    LumaPaths.bootRime(logToStderr: false)
    Rime.shared.start(fullCheck: false, wait: true)
    MainActor.assumeIsolated {
        let model = GrammarModel.shared
        model.download()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                print(model.state == .ready ? "ready → \(GrammarModel.path)" : model.menuTitle)
                if model.state == .ready, !Rime.shared.isDeploying { exit(0) }
                if model.state == .failed || model.state == .absent { exit(1) }
            }
        }
    }
    RunLoop.main.run()
}

if flag("--update") {
    // Headless update, also handy for scripts: checks GitHub and installs a newer release.
    LumaPaths.bootRime(logToStderr: false)
    Task {
        do {
            let release = try await Updater.fetchLatest()
            print("current \(Updater.currentVersion), latest \(release.version)")
            if Updater.isVersion(release.version, newerThan: Updater.currentVersion) || flag("--force") {
                try await Updater.install(release, log: { print($0) })
                print("updated to \(release.version)")
            } else {
                print("up to date")
            }
            exit(0)
        } catch {
            print("update failed: \(error.localizedDescription)")
            exit(1)
        }
    }
    RunLoop.main.run()
}

if let path = LumaSettings.argument("--install-archive") {
    // Installs a release archive from disk the way an update does, for testing the installer.
    do {
        try Updater.installLocal(URL(fileURLWithPath: path)) { print($0) }
        print("installed")
        exit(0)
    } catch {
        print("install failed: \(error.localizedDescription)")
        exit(1)
    }
}

let app = NSApplication.shared

if let tab = LumaSettings.argument("--preview-prefs") {
    // Opens Preferences on a tab (appearance, input, ai, tips, updates); with --snapshot <png>,
    // draws the window to a file and quits, to check how it looks.
    LumaPaths.bootRime(logToStderr: false)
    Rime.shared.start(fullCheck: false, wait: true)
    app.setActivationPolicy(.accessory)
    if LumaSettings.argument("--appearance") == "dark" { app.appearance = NSAppearance(named: .darkAqua) }
    MainActor.assumeIsolated { PreferencesWindow.shared.preview(tab: tab, snapshot: LumaSettings.argument("--snapshot")) }
    app.run()
}

if let dir = LumaSettings.argument("--inline-check") {
    // Types in real text fields, off screen, to see which carry 描红 and how it looks there.
    LumaPaths.bootRime(logToStderr: false)
    Rime.shared.start(fullCheck: false, wait: true)
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { CandidatePanel.silent = true }
    let check = MainActor.assumeIsolated { InlineCheck(folder: dir, only: LumaSettings.argument("--only")) }
    DispatchQueue.main.async { MainActor.assumeIsolated { check.run() } }
    withExtendedLifetime(check) { app.run() }
}

if CommandLine.arguments.contains("--harbour-times") {
    MainActor.assumeIsolated { timeHarbour() }
    exit(0)
}

if let dir = LumaSettings.argument("--bar-sheet") {
    // Photographs the candidate bar over light and dark pages, off screen.
    app.setActivationPolicy(.prohibited)
    let sheet = MainActor.assumeIsolated { BarSheet(folder: dir, only: LumaSettings.argument("--only")) }
    DispatchQueue.main.async { MainActor.assumeIsolated { sheet.run() } }
    withExtendedLifetime(sheet) { app.run() }
}

if let which = LumaSettings.argument("--preview-notice") {
    // Shows a floating notice (grammar or deploy), to see how it looks. The grammar one is live:
    // its buttons answer for real.
    LumaPaths.bootRime(logToStderr: false)
    app.setActivationPolicy(.accessory)
    MainActor.assumeIsolated {
        if which == "deploy" { DeployNotice.shared.present() } else { GrammarOffer.shared.present() }
    }
    app.run()
}

if let which = LumaSettings.argument("--preview-update") {
    // Shows an update prompt (offer, installing or failed) for the latest release, to see how it
    // looks. Nothing is installed unless "Update Now" is chosen.
    LumaPaths.bootRime(logToStderr: false)
    app.setActivationPolicy(.accessory)
    if LumaSettings.argument("--appearance") == "dark" { app.appearance = NSAppearance(named: .darkAqua) }
    Task { @MainActor in await Updater.shared.preview(which) }
    app.run()
}

if flag("--playground") || flag("--demo") || flag("--still") || flag("--measure") {
    LumaPaths.bootRime(logToStderr: true)
    Rime.shared.start(fullCheck: false, wait: true)
    app.setActivationPolicy(.regular)
    switch LumaSettings.argument("--appearance") {
    case "dark": app.appearance = NSAppearance(named: .darkAqua)
    case "light": app.appearance = NSAppearance(named: .aqua)
    default: break
    }
    let playground = MainActor.assumeIsolated { Playground(autoplay: flag("--demo")) }
    app.delegate = playground
    app.run()
} else {
    LumaPaths.bootRime(logToStderr: false)
    Syllables.warmUp()
    Rime.shared.start(fullCheck: false, wait: false)
    let info = Bundle.main.infoDictionary ?? [:]
    let server = IMKServer(name: info["InputMethodConnectionName"] as? String ?? "Luma_Connection",
                           bundleIdentifier: Bundle.main.bundleIdentifier)
    MainActor.assumeIsolated {
        Updater.shared.scheduleAutomaticCheck()
        GrammarModel.shared.scheduleDownload()
        DeployNotice.shared.start()
    }
    // An input method must answer every keystroke at once. As a windowless background app it would
    // otherwise be napped and throttled, and the panel could come up without being drawn.
    let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                                                      reason: "Input method: candidates follow every keystroke")
    withExtendedLifetime((server, awake)) { app.run() }
}

func selfTest() {
    let rime = Rime.shared
    let session = rime.createSession()
    for input in ["nihao", "shijie", "jintiantianqizhenhao", "luma"] {
        let started = Date()
        for scalar in input.unicodeScalars { _ = rime.processKey(session, Int32(scalar.value), 0) }
        let st = rime.state(session)
        let ms = Date().timeIntervalSince(started) * 1000
        let list = st.candidates.map { "\($0.label).\($0.text)\($0.comment.isEmpty ? "" : "(\($0.comment))")" }
        print("\(input) [\(st.preedit)] \(String(format: "%.1fms", ms)): \(list.joined(separator: " "))")
        _ = rime.processKey(session, 0x20, 0)
        print("  commit → \(rime.consumeCommit(session) ?? "-")")
    }
    rime.destroy(session)
}

/// Reads `input<TAB>expected[<TAB>group]` lines and reports where `expected` ranks among the
/// first three pages of candidates, per group. Used to measure typo tolerance.
func evaluate(_ path: String) {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { print("cannot read \(path)"); return }
    let rime = Rime.shared
    let session = rime.createSession()
    if flag("--no-typo") { rime.setOption(session, "luma_typo_off", true) }
    struct Tally { var n = 0, top1 = 0, top3 = 0, top7 = 0, found = 0 }
    var groups: [String: Tally] = [:]
    var order: [String] = []
    var slowest = 0.0, total = 0.0
    let verbose = flag("--verbose")
    for line in text.split(separator: "\n") where !line.hasPrefix("#") {
        let f = line.split(separator: "\t").map(String.init)
        guard f.count >= 2 else { continue }
        let (input, expected, group) = (f[0], f[1], f.count > 2 ? f[2] : "all")
        rime.clearComposition(session)
        let started = Date()
        for scalar in input.unicodeScalars { _ = rime.processKey(session, Int32(scalar.value), 0) }
        var seen: [String] = []
        for page in 0..<3 {
            let st = rime.state(session)
            seen += st.candidates.map(\.text)
            if st.isLastPage || page == 2 { break }
            _ = rime.processKey(session, 0xff56, 0)  // Page_Down
        }
        let ms = Date().timeIntervalSince(started) * 1000
        total += ms; slowest = max(slowest, ms)
        if flag("--dump") { print("\(input)\t\(seen.prefix(3).joined(separator: " "))"); continue }
        let rank = (seen.firstIndex(of: expected) ?? -1) + 1
        if groups[group] == nil { order.append(group) }
        var t = groups[group, default: Tally()]
        t.n += 1
        if rank == 1 { t.top1 += 1 }
        if rank >= 1 && rank <= 3 { t.top3 += 1 }
        if rank >= 1 && rank <= 7 { t.top7 += 1 }
        if rank >= 1 { t.found += 1 }
        groups[group] = t
        if verbose || (rank != 1 && flag("--misses")) {
            print("\(group)\t\(input)\t\(expected)\trank=\(rank)\t\(seen.prefix(flag("--all") ? 99 : 5).joined(separator: " "))")
        }
    }
    rime.destroy(session)
    if flag("--dump") { return }
    func pct(_ a: Int, _ n: Int) -> String { String(format: "%5.1f%%", Double(a) * 100 / Double(max(n, 1))) }
    print("group\t\tn\ttop1\ttop3\ttop7\tany")
    for g in order {
        let t = groups[g]!
        print("\(g.padding(toLength: 14, withPad: " ", startingAt: 0))\t\(t.n)\t\(pct(t.top1, t.n))\t\(pct(t.top3, t.n))\t\(pct(t.top7, t.n))\t\(pct(t.found, t.n))")
    }
    let count = groups.values.reduce(0) { $0 + $1.n }
    print(String(format: "avg %.1fms, slowest %.1fms", total / Double(max(count, 1)), slowest))
}

/// Types the sentences of an `--eval` file key by key and reports how still 描红's line stays: how
/// often a character is rewritten that has another after it, and how often one is changed and changed
/// back. `--no-hold` measures it without InlineReader keeping them; `--verbose` shows every line.
func steadiness(_ path: String) {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { print("cannot read \(path)"); return }
    let rime = Rime.shared, session = rime.createSession(), holds = !flag("--no-hold")
    var sentences = 0, keys = 0, rewritten = 0, unsteady = 0, returned = 0, held = 0, unlike = 0
    for line in text.split(separator: "\n") where !line.hasPrefix("#") {
        let fields = line.split(separator: "\t").map(String.init)
        guard fields.count > 1, !(fields.count > 2 && fields[2].hasPrefix("abbrev")) else { continue }
        rime.clearComposition(session)
        var reader = InlineReader(), was: [Character] = [], seen: [Int: [Character]] = [:], moves = 0, back = false, shown = InlineLine(), lead = "", trail: [String] = []
        for scalar in fields[0].unicodeScalars {
            _ = rime.processKey(session, Int32(scalar.value), 0)
            let st = rime.state(session)
            lead = st.candidates.indices.contains(st.highlighted) ? st.candidates[st.highlighted].text : ""
            shown = reader.read(st, lead: lead, settled: false, holds: holds)
            let words = shown.text.filter(\.isHan)
            let stands = Array(words), both = min(was.count, stands.count)
            if (0..<both).contains(where: { was[$0] != stands[$0] && $0 < was.count - 1 && $0 < stands.count - 1 }) { moves += 1 }
            for (i, character) in stands.enumerated() where seen[i]?.last != character {
                if seen[i]?.contains(character) == true { back = true }
                seen[i, default: []].append(character)
            }
            was = stands
            keys += 1
            held += shown.held ? 1 : 0
            trail.append(shown.text)
        }
        sentences += 1
        rewritten += moves
        unsteady += moves > 0 ? 1 : 0
        returned += back ? 1 : 0
        unlike += shown.held ? 1 : 0
        if flag("--verbose") { print("\(moves)\t\(trail.joined(separator: " "))") }
    }
    rime.destroy(session)
    func share(_ a: Int, _ n: Int) -> String { String(format: "%.1f%%", Double(a) * 100 / Double(max(n, 1))) }
    print("sentences\trewrites each\trewritten\tthere and back\tkeys held\theld at the end")
    print("\(sentences)\t\(String(format: "%.2f", Double(rewritten) / Double(max(sentences, 1))))\t\(share(unsteady, sentences))\t\(share(returned, sentences))\t\(share(held, keys))\t\(share(unlike, sentences))")
}

/// Feeds a key sequence through InputEngine and prints what reaches the text field, e.g.
/// `--keys "S+H S+i ni hao space"`: `S+x` is x with Shift held (Shift pressed and released
/// around it), a bare word is typed letter by letter, `space`/`return`/`esc`/`bksp`/`left`/`right` are
/// keys, a single digit picks by number, and `wait` lets AI assist answer (two seconds). In the
/// printed menu, `|` starts the AI lane, `>` marks the highlight, `✦` an AI suggestion or one the model agrees with, `~` a phrase Rime assembled
/// and `•` a typo correction.
@MainActor
func probeKeys(_ spec: String) {
    final class Sink: TextSink {
        var text = "", marked = ""
        func insert(_ t: String) { text += t; marked = "" }
        func setMarked(_ t: NSAttributedString, caret: Int) { marked = t.string }
        func caretRect() -> NSRect { .zero }
        func markedAttributes() -> [NSAttributedString.Key: Any] { [:] }
        // The probe's text is its document; `--no-doc` acts like an app that won't share it.
        func textBeforeCaret(_ count: Int) -> String? {
            flag("--no-doc") || text.isEmpty ? nil : String(text.suffix(count))
        }
    }
    let sink = Sink()
    let engine = InputEngine()
    engine.sink = sink
    func send(_ type: NSEvent.EventType, _ chars: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) {
        guard let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                       context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                       isARepeat: false, keyCode: code) else { return }
        guard !engine.handle(e), type == .keyDown else { return }
        // Unhandled keys reach the app: Backspace deletes, arrows move nothing here, the rest types.
        if chars == "\u{8}" {
            if !sink.text.isEmpty { sink.text.removeLast() }
        } else if chars.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value < 0xf700 }) {
            sink.text += chars
        }
    }
    for token in spec.split(separator: " ").map(String.init) {
        switch token {
        case "space": send(.keyDown, " ", 49, [])
        case "return": send(.keyDown, "\r", 36, [])
        case "esc": send(.keyDown, "\u{1b}", 53, [])
        case "bksp": send(.keyDown, "\u{8}", 51, [])
        case "left": send(.keyDown, "\u{f702}", 123, [])
        case "right": send(.keyDown, "\u{f703}", 124, [])
        case "tab": send(.keyDown, "\t", 48, [])
        case "wait": RunLoop.main.run(until: Date().addingTimeInterval(2))
        case "shift": send(.flagsChanged, "", 56, .shift); send(.flagsChanged, "", 56, [])
        case _ where token.hasPrefix("K") && token.contains(":"):
            // K:<keycode> or KS:<keycode>: a real keyboard event, characters resolved by the
            // current keyboard layout, the way they arrive from the system.
            // Prefix letters after K: S = Shift, A = Option (alt), e.g. KAS:33.
            let mods = token.split(separator: ":")[0].dropFirst()
            let shift = mods.contains("S")
            guard let code = UInt16(token.split(separator: ":")[1]),
                  let cg = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true) else { break }
            cg.flags = CGEventFlags(rawValue: (shift ? CGEventFlags.maskShift.rawValue : 0)
                                    | (mods.contains("A") ? CGEventFlags.maskAlternate.rawValue : 0))
            // Rebuild it the way the system delivers it: charactersIgnoringModifiers drops Shift too.
            guard let typed = NSEvent(cgEvent: cg), let plainCG = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
                  let plain = NSEvent(cgEvent: plainCG),
                  let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: typed.modifierFlags, timestamp: 0,
                                           windowNumber: 0, context: nil, characters: typed.characters ?? "",
                                           charactersIgnoringModifiers: plain.characters ?? "", isARepeat: false, keyCode: code)
            else { break }
            print("  event chars=[\(e.characters ?? "nil")] ignoring=[\(e.charactersIgnoringModifiers ?? "nil")] keysym=\(KeyMap.keysym(for: e).map { String($0, radix: 16) } ?? "nil")")
            if shift { send(.flagsChanged, "", 56, .shift) }
            if !engine.handle(e) { sink.text += e.characters ?? "" }
            if shift { send(.flagsChanged, "", 56, []) }
        case _ where token.hasPrefix("S+"):
            send(.flagsChanged, "", 56, .shift)
            for ch in token.dropFirst(2) { send(.keyDown, String(ch).uppercased(), 0xffff, .shift) }
            send(.flagsChanged, "", 56, [])
        default:
            for ch in token { send(.keyDown, String(ch), 0xffff, []) }
        }
        let model = CandidatePanel.shared.model
        let menu = model.visible || model.mode == .candidates && !model.candidates.isEmpty
            ? model.candidates.enumerated().map { ($0.offset == model.laneStart ? "| " : "") + ($0.offset == model.highlighted ? ">" : "") + ($0.element.ai || $0.element.seconded ? "✦" : "") + ($0.element.composed ? "~" : "") + ($0.element.corrected != nil ? "•" : "") + $0.element.text }
            : []
        print("\(token.padding(toLength: 8, withPad: " ", startingAt: 0)) text=[\(sink.text)] marked=[\(sink.marked)] menu=\(menu)\(model.aiPending ? " (asking AI)" : "")")
    }
    HabitMemory.shared.flush()
}
