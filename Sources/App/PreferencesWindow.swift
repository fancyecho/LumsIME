import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Single source of truth shared between the input menu and the Preferences window so toggling
/// anything from either place stays immediately in sync.
@MainActor
@Observable
final class PreferencesStore {
    static let shared = PreferencesStore()

    var style: LumaStyle = LumaSettings.style
    var ink: LumaInk = LumaSettings.ink
    var barApps: [String] = InlineApps.shared.barApps
    var glass: LumaGlass = LumaSettings.glass
    var glow: LumaGlow = LumaSettings.glow
    var layout: LumaLayout = LumaSettings.layout
    var textSize: LumaTextSize = LumaSettings.textSize
    var showPinyin: Bool = LumaSettings.showPinyin
    var landingLight: Bool = LumaSettings.landingLight
    var cat: LumaCat = LumaSettings.cat
    var moments: Bool = LumaSettings.moments

    var grammarEnabled: Bool = LumaSettings.grammarModel
    var typoCorrection: Bool = LumaSettings.typoCorrection
    var emoji: Bool = LumaSettings.emoji
    var learnHabits: Bool = LumaSettings.learnHabits
    var chinesePunctuation: Bool = LumaSettings.chinesePunctuation
    var showModeOnFocus: Bool = LumaSettings.showModeOnFocus
    var englishApps: [String] = LumaSettings.englishApps
    /// Candidates per page, as the last deploy set it.
    var pageSize: Int = 7

    var aiEnabled: Bool = AISettings.enabled
    var aiProvider: AIProvider = AISettings.provider
    var aiBaseURL: String = AISettings.customBaseURL
    var aiModel: String = AISettings.customModel
    var aiKey: String = AISettings.key(for: AISettings.provider)
    var aiUseContext: Bool = AISettings.useContext
    var excludedApps: [String] = AISettings.excludedApps

    var autoCheckUpdates: Bool = LumaSettings.autoCheckUpdates

    var rememberedCount: Int = AIMemory.shared.count
    var habitsCount: Int = HabitMemory.shared.count
    var isDeploying: Bool = Rime.shared.isDeploying
    var deployFailed: Bool = Rime.shared.lastDeploySucceeded == false

    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AIMemory.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rememberedCount = AIMemory.shared.count }
        })
        observers.append(nc.addObserver(forName: HabitMemory.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.habitsCount = HabitMemory.shared.count }
        })
        observers.append(nc.addObserver(forName: Rime.willResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isDeploying = true }
        })
        observers.append(nc.addObserver(forName: Rime.didDeployNotification, object: nil, queue: .main) { [weak self] note in
            // (librime says it's done a moment before it leaves maintenance mode, so don't ask it.)
            MainActor.assumeIsolated {
                self?.isDeploying = false
                self?.deployFailed = (note.userInfo?["succeeded"] as? Bool) == false
            }
        })
    }

    /// Re-reads persisted values and live counters whenever the Preferences window opens.
    func refresh() {
        style = LumaSettings.style
        ink = LumaSettings.ink
        barApps = InlineApps.shared.barApps
        glass = LumaSettings.glass
        glow = LumaSettings.glow
        layout = LumaSettings.layout
        textSize = LumaSettings.textSize
        showPinyin = LumaSettings.showPinyin
        landingLight = LumaSettings.landingLight
        cat = LumaSettings.cat
        moments = LumaSettings.moments
        grammarEnabled = LumaSettings.grammarModel
        typoCorrection = LumaSettings.typoCorrection
        emoji = LumaSettings.emoji
        learnHabits = LumaSettings.learnHabits
        chinesePunctuation = LumaSettings.chinesePunctuation
        showModeOnFocus = LumaSettings.showModeOnFocus
        englishApps = LumaSettings.englishApps
        pageSize = Rime.shared.schemaInt("rime_ice", "menu/page_size") ?? pageSize
        deployFailed = Rime.shared.lastDeploySucceeded == false
        aiEnabled = AISettings.enabled
        aiProvider = AISettings.provider
        aiBaseURL = AISettings.customBaseURL
        aiModel = AISettings.customModel
        aiKey = AISettings.key(for: AISettings.provider)
        aiUseContext = AISettings.useContext
        excludedApps = AISettings.excludedApps
        autoCheckUpdates = LumaSettings.autoCheckUpdates
        rememberedCount = AIMemory.shared.count
        habitsCount = HabitMemory.shared.count
        isDeploying = Rime.shared.isDeploying
    }

    func setStyle(_ value: LumaStyle) {
        style = value
        LumaSettings.style = value
    }

    func setInk(_ value: LumaInk) {
        ink = value
        LumaSettings.ink = value
    }

    /// Which way one app goes, whatever Luma has made of it.
    func setInlineChoice(_ choice: InlineChoice, for app: String) {
        InlineApps.shared.choose(choice, for: app)
        barApps = InlineApps.shared.barApps
    }

    func setGlass(_ value: LumaGlass) {
        glass = value
        CandidatePanel.shared.setGlass(value)
    }

    func setGlow(_ value: LumaGlow) {
        glow = value
        CandidatePanel.shared.setGlow(value)
    }

    func setLayout(_ value: LumaLayout) {
        layout = value
        CandidatePanel.shared.setLayout(value)
    }

    func setTextSize(_ value: LumaTextSize) {
        textSize = value
        CandidatePanel.shared.setTextSize(value)
    }

    func setShowPinyin(_ value: Bool) {
        showPinyin = value
        CandidatePanel.shared.setShowPinyin(value)
    }

    func setLandingLight(_ value: Bool) {
        landingLight = value
        LumaSettings.landingLight = value
    }

    func setCat(_ value: LumaCat) {
        cat = value
        CandidatePanel.shared.setCat(value)
    }

    func setMoments(_ value: Bool) {
        moments = value
        LumaSettings.moments = value
    }

    func setGrammarEnabled(_ value: Bool) {
        grammarEnabled = value
        GrammarModel.shared.setEnabled(value)
    }

    func setTypoCorrection(_ value: Bool) {
        typoCorrection = value
        LumaSettings.typoCorrection = value
    }

    func setChinesePunctuation(_ value: Bool) {
        chinesePunctuation = value
        LumaSettings.chinesePunctuation = value
    }

    func setShowModeOnFocus(_ value: Bool) {
        showModeOnFocus = value
        LumaSettings.showModeOnFocus = value
    }

    func addEnglishApp(_ bundleID: String) {
        guard !englishApps.contains(bundleID) else { return }
        englishApps.append(bundleID)
        LumaSettings.englishApps = englishApps
    }

    func removeEnglishApp(_ bundleID: String) {
        englishApps.removeAll { $0 == bundleID }
        LumaSettings.englishApps = englishApps
    }

    /// Writes the page size into default.custom.yaml (Rime's own way, keeping the rest of the
    /// file) and redeploys, which is what it takes.
    func setPageSize(_ value: Int) {
        guard value != pageSize else { return }
        let previous = pageSize
        pageSize = value
        if Rime.shared.customize("default", "menu/page_size", int: value) {
            redeploy()
        } else {
            pageSize = previous
        }
    }

    func setEmoji(_ value: Bool) {
        emoji = value
        LumaSettings.emoji = value
    }

    func setLearnHabits(_ value: Bool) {
        learnHabits = value
        LumaSettings.learnHabits = value
    }

    func setAIEnabled(_ value: Bool) {
        aiEnabled = value
        AISettings.enabled = value
    }

    func setAIProvider(_ value: AIProvider) {
        aiProvider = value
        AISettings.provider = value
        aiKey = AISettings.key(for: value)
    }

    func setAIBaseURL(_ value: String) {
        aiBaseURL = value
        AISettings.customBaseURL = value
    }

    func setAIModel(_ value: String) {
        aiModel = value
        AISettings.customModel = value
    }

    func setAIKey(_ value: String) {
        aiKey = value
        AISettings.setKey(value, for: aiProvider)
    }

    func setAIUseContext(_ value: Bool) {
        aiUseContext = value
        AISettings.useContext = value
    }

    func addExcludedApp(_ bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !excludedApps.contains(trimmed) else { return }
        excludedApps.append(trimmed)
        AISettings.excludedApps = excludedApps
    }

    func removeExcludedApp(_ bundleID: String) {
        excludedApps.removeAll { $0 == bundleID }
        AISettings.excludedApps = excludedApps
    }

    func resetExcludedApps() {
        AISettings.resetExcludedApps()
        excludedApps = AISettings.excludedApps
    }

    func setAutoCheckUpdates(_ value: Bool) {
        autoCheckUpdates = value
        LumaSettings.autoCheckUpdates = value
    }

    func redeploy() {
        isDeploying = true
        Rime.shared.redeploy()
    }
}

/// Unified multi-tab Preferences window for Luma.
@MainActor
final class PreferencesWindow {
    static let shared = PreferencesWindow()

    enum Tab: Hashable {
        case appearance, input, ai, tips, updates
    }

    @MainActor @Observable final class Router {
        var tab: Tab = .appearance
    }

    private let router = Router()
    private var window: NSWindow?

    /// `--preview-prefs`: shows a tab and, with a snapshot path, draws the window there and quits.
    func preview(tab name: String, snapshot: String?) {
        let tabs: [String: Tab] = ["appearance": .appearance, "input": .input, "ai": .ai, "tips": .tips, "updates": .updates]
        show(tab: tabs[name] ?? .appearance)
        guard let snapshot else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let view = self?.window?.contentView?.superview ?? self?.window?.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: snapshot))
            exit(0)
        }
    }

    func show(tab: Tab? = nil) {
        if let tab { router.tab = tab }
        PreferencesStore.shared.refresh()
        if window == nil {
            let w = EditingWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.contentViewController = NSHostingController(rootView: PreferencesView(store: .shared, router: router))
            w.title = L10n.t("prefs.title", fallback: "Luma 设置")
            w.isReleasedWhenClosed = false
            // An ordinary window: a browser opened from it (for an API key) or the config folder comes in
            // front of it, and it stays where it was put.
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            w.setContentSize(PreferencesView.size)  // (it has none of its own until it's laid out, and would be centred by its corner)
            w.center()
            window = w
        }
        // The input method is a background app; it has to come forward for fields to accept input.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// The input method has no menu bar, so ⌘V and the other editing shortcuts never find an Edit menu
/// to carry them to the text field; send them down the responder chain directly.
final class EditingWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let action: Selector? = switch (flags, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "x"): #selector(NSText.cut(_:))
        case (.command, "c"): #selector(NSText.copy(_:))
        case (.command, "v"): #selector(NSText.paste(_:))
        case (.command, "a"): #selector(NSText.selectAll(_:))
        case (.command, "z"): Selector(("undo:"))
        case ([.command, .shift], "z"): Selector(("redo:"))
        case (.command, "w"): #selector(NSWindow.performClose(_:))
        default: nil
        }
        if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

// MARK: - Root Tabs

private struct PreferencesView: View {
    static let size = NSSize(width: 520, height: 580)

    let store: PreferencesStore
    let router: PreferencesWindow.Router

    var body: some View {
        TabView(selection: Binding(get: { router.tab }, set: { router.tab = $0 })) {
            AppearanceTab(store: store)
                .tabItem { Label(L10n.t("prefs.tab.appearance", fallback: "外观"), systemImage: "sparkles") }
                .tag(PreferencesWindow.Tab.appearance)

            InputTab(store: store, grammar: .shared)
                .tabItem { Label(L10n.t("prefs.tab.input", fallback: "输入"), systemImage: "keyboard") }
                .tag(PreferencesWindow.Tab.input)

            AITab(store: store)
                .tabItem { Label(L10n.t("prefs.tab.ai", fallback: "AI 辅助"), systemImage: "wand.and.stars") }
                .tag(PreferencesWindow.Tab.ai)

            TipsTab(inline: PageLayers.works && store.style == .inline)
                .tabItem { Label(L10n.t("prefs.tab.tips", fallback: "技巧"), systemImage: "lightbulb") }
                .tag(PreferencesWindow.Tab.tips)

            UpdatesTab(store: store)
                .tabItem { Label(L10n.t("prefs.tab.updates", fallback: "更新"), systemImage: "arrow.triangle.2.circlepath") }
                .tag(PreferencesWindow.Tab.updates)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

// MARK: - Appearance Tab

/// The chosen style, as it looks, and what there is to choose about it. The other style's choices
/// don't take up the page: with 描红 on, the candidate bar is what a field that can't carry it falls
/// back to, so its settings are there, folded.
private struct AppearanceTab: View {
    let store: PreferencesStore
    @State private var showsBar = CommandLine.arguments.contains("--unfold")  // (for screenshots)
    @State private var showsTouches = CommandLine.arguments.contains("--unfold")

    private var inline: Bool { PageLayers.works && store.style == .inline }

    var body: some View {
        Form {
            Section {
                Group {
                    if inline { InlinePreview(ink: store.ink) } else { PanelPreview(store: store) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .listRowInsets(EdgeInsets())
                if PageLayers.works { stylePicker }
                if inline {
                    LabeledContent(L10n.t("prefs.ink", fallback: "墨色")) { InkPicker(store: store) }
                } else {
                    barChoices
                }
            }

            if inline {
                Section {
                    Fold(title: L10n.t("prefs.fallback", fallback: "描红用不了的地方"),
                         detail: L10n.t("prefs.fallback.desc", fallback: "有些输入框说不清字在哪里，那里会自动改用候选栏。"), open: $showsBar)
                    if showsBar {
                        PanelPreview(store: store)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .listRowInsets(EdgeInsets())
                        barChoices
                        touches
                        AppListEditor(title: L10n.t("prefs.bar_apps", fallback: "这些应用里总是用候选栏"),
                                      detail: L10n.t("prefs.bar_apps.desc", fallback: "只有描红看着不对的应用，才需要加到这里。"),
                                      apps: store.barApps,
                                      onAdd: { store.setInlineChoice(.bar, for: $0) }, onRemove: { store.setInlineChoice(.auto, for: $0) })
                    }
                }
            } else {
                Section {
                    Fold(title: L10n.t("prefs.section.motion", fallback: "点缀"),
                         detail: L10n.t("prefs.section.motion.desc", fallback: "光效、小猫、光点和彩蛋。"), open: $showsTouches)
                    if showsTouches { touches }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var stylePicker: some View {
        Picker(selection: Binding(get: { store.style }, set: { store.setStyle($0) })) {
            ForEach(LumaStyle.allCases) { Text($0.title).tag($0) }
        } label: {
            Text(L10n.t("prefs.style", fallback: "样式"))
            Text(store.style == .inline
                 ? L10n.t("prefs.style.inline.desc", fallback: "没有框。字先用朱墨写在这一行里，空格一按就变黑；停下来，别的读法才出现在旁边。")
                 : L10n.t("prefs.style.bar.desc", fallback: "候选词排在光标下面的一条里。"))
        }
        .pickerStyle(.segmented)
    }

    /// What the bar has to have settled: how it runs, how large, on what, and with the pinyin or not.
    @ViewBuilder private var barChoices: some View {
        Picker(L10n.t("prefs.layout", fallback: "排列"),
               selection: Binding(get: { store.layout }, set: { store.setLayout($0) })) {
            ForEach(LumaLayout.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        Picker(L10n.t("prefs.text_size", fallback: "字号"),
               selection: Binding(get: { store.textSize }, set: { store.setTextSize($0) })) {
            ForEach(LumaTextSize.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        if LumaGlass.liquidWorks {
            Picker(selection: Binding(get: { store.glass }, set: { store.setGlass($0) })) {
                ForEach(LumaGlass.allCases) { Text($0.title).tag($0) }
            } label: {
                Text(L10n.t("prefs.glass", fallback: "玻璃"))
                Text(store.glass == .liquid ? L10n.t("prefs.glass.liquid.desc", fallback: "通透，边缘会折射背后的画面。")
                     : L10n.t("prefs.glass.frosted.desc", fallback: "把背后的内容完全揉匀，字最清楚。"))
            }
            .pickerStyle(.segmented)
        }
        Toggle(isOn: Binding(get: { store.showPinyin }, set: { store.setShowPinyin($0) })) {
            Text(L10n.t("prefs.show_pinyin", fallback: "显示拼音"))
            Text(L10n.t("prefs.show_pinyin.desc", fallback: "在候选词上方显示带声调的拼音。"))
        }
    }

    /// What it does without: light, the cat, and the flourishes. All of it plays on the bar.
    @ViewBuilder private var touches: some View {
        Picker(selection: Binding(get: { store.glow }, set: { store.setGlow($0) })) {
            ForEach(LumaGlow.allCases) { Text($0.title).tag($0) }
        } label: {
            Text(L10n.t("prefs.glow", fallback: "光效"))
            Text(glowNote)
        }
        .pickerStyle(.segmented)
        Picker(selection: Binding(get: { store.cat }, set: { store.setCat($0) })) {
            ForEach(LumaCat.allCases) { Text($0.title).tag($0) }
        } label: {
            Text(L10n.t("prefs.cat", fallback: "小猫"))
            Text(L10n.t("prefs.cat.desc", fallback: "从候选栏右下角探头。"))
        }
        .pickerStyle(.segmented)
        Toggle(isOn: Binding(get: { store.landingLight }, set: { store.setLandingLight($0) })) {
            Text(L10n.t("prefs.landing_light", fallback: "上屏光点"))
            Text(L10n.t("prefs.landing_light.desc", fallback: "选好的词化作一点光，飞到光标处。"))
        }
        Toggle(isOn: Binding(get: { store.moments }, set: { store.setMoments($0) })) {
            Text(L10n.t("prefs.moments", fallback: "彩蛋"))
            Text(L10n.t("prefs.moments.desc", fallback: "写下「生日快乐」「晚安」时，光标旁会有一个小动画。每种每天最多一次。"))
        }
    }

    private var glowNote: String {
        switch store.glow {
        case .off: return L10n.t("prefs.glow.off.desc", fallback: "素净的玻璃。")
        case .soft: return L10n.t("prefs.glow.soft.desc", fallback: "浅色页面上是日光，深色页面上是月光。")
        case .flow: return L10n.t("prefs.glow.flow.desc", fallback: "极光在玻璃里慢慢流动，深色页面上更明显。")
        }
    }
}

/// A row that opens the rows after it. (A DisclosureGroup packs what it holds into its own row, without
/// the form's spacing or the lines between.)
private struct Fold: View {
    let title: String
    let detail: String
    @Binding var open: Bool

    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.18)) { open.toggle() } } label: {
            LabeledContent {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(open ? 90 : 0))
            } label: {
                Text(title)
                Text(detail)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(open ? .isSelected : [])
    }
}

/// 墨色, chosen by the ink itself: a dab of each, in the colour it writes in.
private struct InkPicker: View {
    let store: PreferencesStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 14) {
            ForEach(LumaInk.allCases) { ink in
                let chosen = ink == store.ink, color = Color(cgColor: ink.hue.color(scheme == .dark ? .dark : .light, sure: 1))
                Button { store.setInk(ink) } label: {
                    HStack(spacing: 6) {
                        Circle().fill(color)
                            .frame(width: 14, height: 14)
                            .padding(3)
                            .overlay { Circle().strokeBorder(color, lineWidth: 1.5).opacity(chosen ? 1 : 0) }
                        Text(ink.title).foregroundStyle(chosen ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }
}

// MARK: - Input Tab

private struct InputTab: View {
    let store: PreferencesStore
    let grammar: GrammarModel
    @State private var confirmsRemoval = false
    @State private var confirmsClearing = false

    var body: some View {
        Form {
            Section(L10n.t("prefs.section.smart", fallback: "组句与纠错")) {
                Toggle(isOn: Binding(get: { store.grammarEnabled }, set: { on in
                    // Turning it off deletes the file, which takes a while to get back.
                    if !on && grammar.state == .ready { confirmsRemoval = true } else { store.setGrammarEnabled(on) }
                })) {
                    HStack(spacing: 8) {
                        Text(L10n.t("prefs.grammar", fallback: "语法模型"))
                        Text(grammar.statusText)
                            .font(.caption)
                            .foregroundStyle(grammar.state == .failed ? .orange : .secondary)
                    }
                    Text(L10n.t("prefs.grammar.desc", fallback: "让长句更准，「吧 / 把」「在 / 再」更少出错。约 390 MB，在不限流量的网络下后台下载；关闭时删除。"))
                }
                .confirmationDialog(L10n.t("confirm.grammar.title", fallback: "关闭并删除语法模型？"), isPresented: $confirmsRemoval) {
                    Button(L10n.t("confirm.grammar.yes", fallback: "关闭并删除"), role: .destructive) { store.setGrammarEnabled(false) }
                    Button(L10n.t("confirm.cancel", fallback: "取消"), role: .cancel) {}
                } message: {
                    Text(L10n.t("confirm.grammar.body", fallback: "会删掉约 390 MB 的文件，以后再打开需要重新下载。"))
                }
                if case .downloading(let progress) = grammar.state {
                    ProgressView(value: progress)
                } else if grammar.state == .waiting {
                    HStack {
                        Spacer()
                        Button(L10n.t("prefs.grammar.download_now", fallback: "立即下载")) {
                            GrammarModel.shared.download()
                        }
                    }
                } else if grammar.state == .failed {
                    HStack {
                        Spacer()
                        Button(L10n.t("prefs.grammar.retry", fallback: "重试")) {
                            GrammarModel.shared.download()
                        }
                    }
                }
                Toggle(isOn: Binding(get: { store.typoCorrection }, set: { store.setTypoCorrection($0) })) {
                    Text(L10n.t("prefs.typo", fallback: "智能纠错"))
                    Text(L10n.t("prefs.typo.desc", fallback: "自动识别字母颠倒、相邻键误触、重复按键、漏字母、平翘舌与前后鼻音。"))
                }
                Toggle(L10n.t("prefs.emoji", fallback: "Emoji 候选"),
                       isOn: Binding(get: { store.emoji }, set: { store.setEmoji($0) }))
            }

            Section(L10n.t("prefs.section.candidates", fallback: "候选与标点")) {
                Picker(selection: Binding(get: { store.pageSize }, set: { store.setPageSize($0) })) {
                    ForEach(5...9, id: \.self) { Text("\($0)").tag($0) }
                } label: {
                    Text(L10n.t("prefs.page_size", fallback: "每页候选数"))
                    Text(L10n.t("prefs.page_size.desc", fallback: "AI 候选用剩下的数字键（每页 7 个时是 8、9、0）。修改后会重新载入词库。"))
                }
                .disabled(store.isDeploying)
                Toggle(isOn: Binding(get: { store.chinesePunctuation }, set: { store.setChinesePunctuation($0) })) {
                    Text(L10n.t("prefs.chinese_punct", fallback: "中文标点"))
                    Text(L10n.t("prefs.chinese_punct.desc", fallback: "关闭后，中文状态下也输入英文标点。"))
                }
            }

            Section(L10n.t("prefs.section.mode", fallback: "中 / 英")) {
                Toggle(isOn: Binding(get: { store.showModeOnFocus }, set: { store.setShowModeOnFocus($0) })) {
                    Text(L10n.t("prefs.mode_on_focus", fallback: "切换输入框时提示中 / 英"))
                    Text(L10n.t("prefs.mode_on_focus.desc", fallback: "进入的输入框和上一个不是同一种状态时，在光标处闪一下「中 / A」。"))
                }
                AppListEditor(title: L10n.t("prefs.english_apps", fallback: "在这些应用中默认英文"),
                              detail: L10n.t("prefs.english_apps.desc", fallback: "这些应用里新的输入框从英文开始，按 Shift 照常切换。适合终端和代码编辑器。"),
                              apps: store.englishApps,
                              onAdd: store.addEnglishApp, onRemove: store.removeEnglishApp)
            }

            Section(L10n.t("prefs.section.habits", fallback: "本地习惯")) {
                Toggle(isOn: Binding(get: { store.learnHabits }, set: { store.setLearnHabits($0) })) {
                    Text(L10n.t("prefs.habits", fallback: "学习接字习惯"))
                    Text(L10n.t("prefs.habits.desc", fallback: "记住你在某个词后面常接哪个词，下次自动置顶。纯本地学习，不联网。"))
                }
                LabeledContent(L10n.t("prefs.habits.learned", fallback: "已学词条")) {
                    HStack {
                        Text("\(store.habitsCount)")
                            .monospacedDigit()
                        Button(L10n.t("prefs.clear", fallback: "清除…")) { confirmsClearing = true }
                            .disabled(store.habitsCount == 0)
                            .confirmationDialog(L10n.f("confirm.habits.title", fallback: "清除学到的 %d 个接字习惯？", store.habitsCount),
                                                isPresented: $confirmsClearing) {
                                Button(L10n.t("confirm.clear", fallback: "清除"), role: .destructive) { HabitMemory.shared.clear() }
                                Button(L10n.t("confirm.cancel", fallback: "取消"), role: .cancel) {}
                            } message: {
                                Text(L10n.t("confirm.clear.body", fallback: "清除后不能恢复。"))
                            }
                    }
                }
            }

            Section(L10n.t("prefs.section.dict", fallback: "词库与配置")) {
                HStack {
                    Button(L10n.t("prefs.open_config", fallback: "打开配置文件夹")) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: LumaPaths.user))
                    }
                    Spacer()
                    if store.isDeploying {
                        ProgressView().controlSize(.small)
                        Text(L10n.t("prefs.redeploy.running", fallback: "正在重新载入…"))
                            .foregroundStyle(.secondary)
                    } else {
                        if store.deployFailed {
                            Label(L10n.t("prefs.redeploy.failed", fallback: "上次载入失败，请检查配置文件"),
                                  systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .font(.callout)
                        }
                        Button(L10n.t("prefs.redeploy", fallback: "重新载入词库")) {
                            store.redeploy()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - AI Tab

private struct AITab: View {
    let store: PreferencesStore
    @State private var test = TestState.idle
    @State private var confirmsClearing = false

    private enum TestState: Equatable {
        case idle, running, passed(String), failed(String)
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { store.aiEnabled }, set: { store.setAIEnabled($0) })) {
                    Text(L10n.t("prefs.ai.enable", fallback: "启用 AI 辅助"))
                    Text(L10n.t("prefs.ai.enable.desc", fallback: "打字停顿时按拼音推测流行语、人名和专业名词，排在最后，按 8 / 9 / 0 或 Tab 选，不打乱已有候选。"))
                }
                // Next to the switch it's about, before anything is switched on.
                Label {
                    Text(L10n.t("prefs.ai.privacy_note", fallback: "开启后，正在输入的拼音、本地候选、你以前为它选过的词，以及光标前最多 40 个字，会发送给你选择的服务。光标前的字可以在下面关掉。"))
                } icon: {
                    Image(systemName: "hand.raised")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }

            Section(L10n.t("prefs.ai.section.model", fallback: "模型")) {
                Picker(L10n.t("prefs.ai.service", fallback: "服务"),
                       selection: Binding(get: { store.aiProvider }, set: {
                           store.setAIProvider($0)
                           test = .idle
                       })) {
                    ForEach(AIProvider.allCases) { Text($0.title).tag($0) }
                }
                if store.aiProvider == .custom {
                    TextField(L10n.t("prefs.ai.base_url", fallback: "接口地址"),
                              text: Binding(get: { store.aiBaseURL }, set: { store.setAIBaseURL($0); test = .idle }),
                              prompt: Text("https://api.example.com/v1"))
                    TextField(L10n.t("prefs.ai.model", fallback: "模型名称"),
                              text: Binding(get: { store.aiModel }, set: { store.setAIModel($0); test = .idle }),
                              prompt: Text("model-name"))
                }
                SecureField("API Key",
                            text: Binding(get: { store.aiKey }, set: { store.setAIKey($0); test = .idle }),
                            prompt: Text("sk-…"))
                HStack {
                    if store.aiProvider.isDeepSeek, let url = URL(string: "https://platform.deepseek.com/api_keys") {
                        Link(L10n.t("prefs.ai.get_key", fallback: "获取 DeepSeek API Key"), destination: url)
                    }
                    Spacer()
                    Button(L10n.t("prefs.ai.test", fallback: "测试连接")) { runTest() }
                        .disabled(test == .running || store.aiKey.isEmpty)
                }
                testResult
            }

            Section(L10n.t("prefs.ai.section.context", fallback: "上文与隐私")) {
                Toggle(isOn: Binding(get: { store.aiUseContext }, set: { store.setAIUseContext($0) })) {
                    Text(L10n.t("prefs.ai.use_context", fallback: "参考上文"))
                    Text(L10n.t("prefs.ai.use_context.desc", fallback: "把光标前最多 40 个字也发给模型，猜得更准。切换输入框、移动光标或停顿 3 分钟后清空。"))
                }

                AppListEditor(title: L10n.t("prefs.ai.excluded", fallback: "在这些应用中禁用 AI 辅助"),
                              detail: L10n.t("prefs.ai.excluded.desc", fallback: "密码管理器与终端默认已加入，防止敏感内容随上文发送。"),
                              apps: store.excludedApps,
                              onAdd: store.addExcludedApp, onRemove: store.removeExcludedApp,
                              onReset: store.resetExcludedApps)
            }

            Section(L10n.t("prefs.ai.section.memory", fallback: "本地记忆")) {
                LabeledContent(L10n.t("prefs.ai.picks", fallback: "记住的 AI 候选")) {
                    HStack {
                        Text("\(store.rememberedCount)")
                            .monospacedDigit()
                        Button(L10n.t("prefs.clear", fallback: "清除…")) { confirmsClearing = true }
                            .disabled(store.rememberedCount == 0)
                            .confirmationDialog(L10n.f("confirm.ai_memory.title", fallback: "清除记住的 %d 个 AI 候选？", store.rememberedCount),
                                                isPresented: $confirmsClearing) {
                                Button(L10n.t("confirm.clear", fallback: "清除"), role: .destructive) { AIMemory.shared.clear() }
                                Button(L10n.t("confirm.cancel", fallback: "取消"), role: .cancel) {}
                            } message: {
                                Text(L10n.t("confirm.clear.body", fallback: "清除后不能恢复。"))
                            }
                    }
                }
                Text(L10n.t("prefs.ai.picks.desc", fallback: "选过的 AI 候选会记下来，前面没有文字时直接排第一，不再联网。它们和 API Key 都只存在这台 Mac 上，其他用户读不到。"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var testResult: some View {
        switch test {
        case .idle:
            EmptyView()
        case .running:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L10n.t("prefs.ai.testing", fallback: "正在连接…")).foregroundStyle(.secondary)
            }
        case .passed(let message):
            Label(message, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    private func runTest() {
        let config: AIConfig
        do {
            config = try AISettings.validatedConfig(for: store.aiProvider, key: store.aiKey)
        } catch {
            test = .failed(error.localizedDescription)
            return
        }
        test = .running
        Task {
            let started = Date()
            do {
                let answer = try await AIClient.complete(pinyin: "yyds", hints: [], config: config)
                let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
                let word = answer.texts.first ?? L10n.t("prefs.ai.test_empty", fallback: "（无结果）")
                test = .passed(L10n.f("prefs.ai.test_ok", fallback: "连接成功，用时 %@ 秒：yyds → %@", seconds, word))
            } catch {
                test = .failed(error.localizedDescription)
            }
        }
    }
}

/// A list of apps by bundle identifier, with Add… (an app picker) and, optionally, Restore Defaults.
private struct AppListEditor: View {
    let title: String
    let detail: String
    let apps: [String]
    let onAdd: (String) -> Void
    let onRemove: (String) -> Void
    var onReset: (() -> Void)? = nil

    /// The ones on this Mac. The rest (password managers someone else uses) still count, but as a
    /// number: a bundle identifier tells nobody anything.
    private var here: [String] { apps.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil } }

    var body: some View {
        let here = here
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(here, id: \.self) { bundleID in
                        ExcludedAppRow(bundleID: bundleID) { onRemove(bundleID) }
                    }
                }
                .padding(6)
            }
            .frame(height: here.isEmpty ? 34 : min(100, CGFloat(here.count) * 24 + 12))
            .overlay {
                if here.isEmpty {
                    Text(L10n.t("prefs.apps.empty", fallback: "（无）")).foregroundStyle(.tertiary)
                }
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25), lineWidth: 0.5))

            HStack {
                Button(L10n.t("prefs.ai.excluded.add", fallback: "添加应用…")) { pickApps() }
                if apps.count > here.count {
                    Text(L10n.f("prefs.apps.elsewhere", fallback: "还有 %d 个没装在这台 Mac 上", apps.count - here.count))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                }
                Spacer()
                if let onReset {
                    Button(L10n.t("prefs.ai.excluded.reset", fallback: "恢复默认"), action: onReset)
                }
            }
        }
    }

    private func pickApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let bundleID = Bundle(url: url)?.bundleIdentifier { onAdd(bundleID) }
        }
    }
}

// MARK: - Tips Tab

/// What the keys do and what the marks mean, in the style in use, which the style itself never says.
private struct TipsTab: View {
    let inline: Bool

    private struct Tip: Identifiable {
        let keys: [String]
        let text: String
        var id: String { text }
    }

    private var keyTips: [Tip] {
        [
            Tip(keys: ["⇧"], text: L10n.t("tips.shift", fallback: "中 / 英切换；正在输入的拼音直接作为英文上屏")),
            Tip(keys: [L10n.t("tips.key.space", fallback: "空格"), "1–9"], text: L10n.t("tips.commit", fallback: "上屏选中的候选 / 对应编号的候选")),
            Tip(keys: ["←", "→"], text: L10n.t("tips.move", fallback: "移动选中项（竖排时用 ↑ ↓）")),
            Tip(keys: ["-", "="], text: L10n.t("tips.page", fallback: "翻页，也可以用 Page Up / Page Down 或点翻页箭头")),
            Tip(keys: ["⇥", "8 9 0"], text: inline ? L10n.t("tips.ai.inline", fallback: "选 AI 的读法：用另一种墨写的")
                : L10n.t("tips.ai", fallback: "选 AI 候选：候选栏最右端、竖线后面的那几个")),
            Tip(keys: ["↩"], text: L10n.t("tips.return", fallback: "把打出的字母原样上屏")),
            Tip(keys: ["esc"], text: L10n.t("tips.escape", fallback: "取消输入")),
            Tip(keys: ["⌥", "…"], text: L10n.t("tips.option", fallback: "输入键盘布局里的符号，比如 ⌥[ 是 “")),
            Tip(keys: ["⇧", "A–Z"], text: L10n.t("tips.capital", fallback: "没在输入拼音时，直接打出大写字母")),
        ]
    }

    var body: some View {
        Form {
            Section(L10n.t("tips.section.keys", fallback: "按键")) {
                ForEach(keyTips) { tip in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        HStack(spacing: 4) {
                            ForEach(tip.keys, id: \.self) { KeyCap(label: $0) }
                        }
                        .frame(width: 104, alignment: .leading)
                        Text(tip.text)
                    }
                }
            }
            if inline {
                Section(L10n.t("tips.section.inline", fallback: "行里的字")) {
                    mark(HStack(spacing: 0) { sample("月", 1); sample("光", InlineReader.growing) },
                         L10n.t("tips.inline.pale", fallback: "淡一点的，是正在打的那个字，还可能变"))
                    mark(HStack(spacing: 0) { sample("现", 1); sample("za", 1) },
                         L10n.t("tips.inline.held", fallback: "音节没打完时先留着字母，前面的字不动"))
                    mark(HStack(alignment: .top, spacing: 2) { Text(verbatim: "2").font(.system(size: 9, weight: .medium)); Text(verbatim: "越广").font(.system(size: 15)) }
                            .foregroundStyle(.secondary),
                         L10n.t("tips.inline.rest", fallback: "手停一下，别的读法才出现，先列最可能的几个；按 = 看后面的"))
                    mark(HStack(alignment: .top, spacing: 2) { Text(verbatim: "8").font(.system(size: 9, weight: .medium)); Text(verbatim: "实践").font(.system(size: 15)) }
                            .foregroundStyle(Color(cgColor: LumaSettings.ink.hue.other.color(scheme == .dark ? .dark : .light, sure: 1))),
                         L10n.t("tips.inline.ai", fallback: "用另一种墨写的，是 AI 的读法"))
                    mark(Text(verbatim: "月光").font(.system(size: 15)).overlay(alignment: .bottom) { Rectangle().fill(tint(1)).frame(height: 1.5).offset(y: 2) },
                         L10n.t("tips.inline.line", fallback: "染不了色的底上，改在字下画一道细线"))
                }
            } else {
                Section(L10n.t("tips.section.marks", fallback: "候选上的标记")) {
                    mark(Text("词").font(.system(size: 16.5)),
                         L10n.t("tips.mark.lead", fallback: "透镜下的词会放大一点：按空格上屏的就是它"))
                    mark(HStack(alignment: .firstTextBaseline, spacing: 3) { Text(verbatim: "8").font(.system(size: 9, weight: .medium)); Text(verbatim: "实践").font(.system(size: 15)) }
                            .foregroundStyle(LumenStyle.accent),
                         L10n.t("tips.mark.ai", fallback: "AI 推测的读法"))
                    mark(Circle().fill(LumenStyle.accent).frame(width: 5, height: 5),
                         L10n.t("tips.mark.typo", fallback: "纠正了手误的候选；显示拼音时，改过的音节也是这个颜色"))
                }
            }
            Section(L10n.t("tips.section.learning", fallback: "它会记住")) {
                Text(L10n.t("tips.learning", fallback: "同一个读音你常选哪个词、某个词后面常接哪个词、选过的 AI 候选，都记在本机，下次直接排在前面。可以在「输入」和「AI 辅助」里清除。"))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    @Environment(\.colorScheme) private var scheme

    private func tint(_ sure: Double) -> Color {
        Color(cgColor: LumaSettings.ink.hue.color(scheme == .dark ? .dark : .light, sure: sure))
    }

    private func sample(_ text: String, _ sure: Double) -> some View {
        Text(verbatim: text).font(.system(size: 15)).foregroundStyle(tint(sure))
    }

    private func mark(_ symbol: some View, _ text: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            symbol.frame(width: 104, alignment: .leading)
            Text(text)
        }
    }
}

private struct KeyCap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .frame(minWidth: 20)
            .background(RoundedRectangle(cornerRadius: 4).fill(.quaternary))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3), lineWidth: 0.5))
    }
}

private struct ExcludedAppRow: View {
    let bundleID: String
    let onRemove: () -> Void

    private var appInfo: (name: String, icon: NSImage?) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return (bundleID, nil)
        }
        let name = FileManager.default.displayName(atPath: url.path)
        return (name, NSWorkspace.shared.icon(forFile: url.path))
    }

    var body: some View {
        let info = appInfo
        HStack(spacing: 8) {
            if let icon = info.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 16, height: 16)
            } else {
                Image(systemName: "app")
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.secondary)
            }
            Text((info.name as NSString).deletingPathExtension)
                .lineLimit(1)
                .help(bundleID)
            Spacer()
            Button(action: onRemove) {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Updates Tab

private struct UpdatesTab: View {
    let store: PreferencesStore

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    if let icon = NSImage(named: "luma") ?? NSApp.applicationIconImage {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 48, height: 48)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Luma 拼音")
                            .font(.headline)
                        Text("\(L10n.t("prefs.updates.current", fallback: "当前版本")) \(Updater.currentVersion)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }

            Section(L10n.t("prefs.updates.section", fallback: "软件更新")) {
                Toggle(L10n.t("prefs.updates.auto", fallback: "自动检查更新"),
                       isOn: Binding(get: { store.autoCheckUpdates }, set: { store.setAutoCheckUpdates($0) }))
                HStack {
                    Button(L10n.t("prefs.updates.check_now", fallback: "立即检查更新")) {
                        Task { await Updater.shared.check(userInitiated: true) }
                    }
                    Spacer()
                    Button(L10n.t("prefs.updates.homepage", fallback: "访问项目主页")) {
                        NSWorkspace.shared.open(Updater.homepage)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
