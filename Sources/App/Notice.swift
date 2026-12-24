import AppKit

/// A small alert that floats over the app being typed in without taking the focus from it.
///
/// One nobody asked for keeps out of the way: it waits until the keyboard has been still for a while
/// and comes up in the corner, where the system's own notifications do, not over the middle of the
/// page; and only on the desktop, never over something that fills the screen.
@MainActor
final class Notice: NSObject {
    /// Runs `body` once nobody has typed for `rest` seconds.
    static func whenIdle(rest: TimeInterval = 8, _ body: @escaping @MainActor () -> Void) {
        let still = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        guard still < rest else { return body() }
        DispatchQueue.main.asyncAfter(deadline: .now() + max(1, rest - still)) { whenIdle(rest: rest, body) }
    }

    /// Puts an alert's window in the corner, on this desktop alone.
    static func tuck(_ window: NSWindow) {
        window.collectionBehavior = [.moveToActiveSpace]
        guard let screen = NSScreen.main?.visibleFrame else { return }
        window.setFrameOrigin(NSPoint(x: screen.maxX - window.frame.width - 16, y: screen.maxY - window.frame.height - 16))
    }

    struct Choice {
        let title: String
        var act: () -> Void = {}
    }

    private var alert: NSAlert?
    private var choices: [Choice] = []

    var isUp: Bool { alert != nil }

    /// `asked`: it answers something the user just did, so it may stand in the middle.
    func show(_ title: String, _ body: String, style: NSAlert.Style = .informational, asked: Bool, choices: [Choice]) {
        close()
        let alert = NSAlert()
        alert.icon = NSImage(named: "luma") ?? NSApp.applicationIconImage
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = body
        for (i, choice) in choices.enumerated() {
            let button = alert.addButton(withTitle: choice.title)
            button.tag = i
            button.target = self
            button.action = #selector(chose(_:))
        }
        alert.layout()
        let window = alert.window
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let panel = window as? NSPanel {
            panel.styleMask.insert(.nonactivatingPanel)  // never pull focus from the app being typed in
            panel.becomesKeyOnlyIfNeeded = true
        }
        window.center()
        if !asked { Self.tuck(window) }
        window.orderFrontRegardless()
        if !asked { Self.tuck(window) }  // (an alert takes its real width as it comes up)
        self.alert = alert
        self.choices = choices
    }

    func close() {
        alert?.window.orderOut(nil)
        alert = nil
    }

    @objc private func chose(_ sender: NSButton) {
        let choice = choices.indices.contains(sender.tag) ? choices[sender.tag] : nil
        close()
        choice?.act()
    }
}

/// Says so when loading the dictionaries fails, which otherwise only shows as candidates that
/// didn't change (or none at all). It's nearly always a config file with a mistake in it, so it
/// offers that folder.
@MainActor
final class DeployNotice {
    static let shared = DeployNotice()

    private var observer: NSObjectProtocol?
    private let notice = Notice()

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: Rime.didDeployNotification, object: nil, queue: .main) { [weak self] note in
            guard (note.userInfo?["succeeded"] as? Bool) == false else { return }
            MainActor.assumeIsolated { self?.present() }
        }
    }

    func present() {
        notice.show(L10n.t("deploy.failed.title", fallback: "词库载入失败"),
                    L10n.t("deploy.failed.body", fallback: "多半是配置文件里有格式错误。改好之前，Luma 会继续用上一次的词库。改好后，在输入法菜单里选「重新载入词库」。"),
                    style: .warning, asked: true,
                    choices: [.init(title: L10n.t("prefs.open_config", fallback: "打开配置文件夹"), act: openConfig),
                              .init(title: L10n.t("updater.btn.ok", fallback: "好"))])
    }

    func openConfig() {
        NSWorkspace.shared.open(URL(fileURLWithPath: LumaPaths.user))
    }
}

/// Asks, once, whether to download the grammar model: 390 MB is the user's to spend. Nothing is
/// downloaded until they say so, and either answer is final until they change it in Settings.
@MainActor
final class GrammarOffer {
    static let shared = GrammarOffer()

    private let notice = Notice()

    /// Asks a little after launch, when the dictionaries are ready.
    func schedule(after delay: TimeInterval = 30) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard !LumaSettings.grammarModelChosen, !GrammarModel.underWay else { return }
            if Rime.shared.isDeploying { self?.schedule(after: 15) } else { Notice.whenIdle { self?.present() } }
        }
    }

    func present() {
        notice.show(L10n.t("grammar.offer.title", fallback: "要下载语法模型吗？"),
                    L10n.t("grammar.offer.body", fallback: "它让长句更准，「吧 / 把」「在 / 再」也更少出错。约 390 MB，会在不限流量的网络下后台下载，只在这台 Mac 上使用。\n\n不下载也能正常打字，以后可以在设置里打开。"),
                    asked: false,
                    choices: [.init(title: L10n.t("grammar.offer.yes", fallback: "下载"), act: { Self.answer(true) }),
                              .init(title: L10n.t("grammar.offer.no", fallback: "不用了"), act: { Self.answer(false) })])
    }

    private static func answer(_ yes: Bool) {
        GrammarModel.shared.setEnabled(yes, atOnce: false)
        PreferencesStore.shared.refresh()
    }
}
