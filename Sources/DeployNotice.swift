import AppKit

/// Says so when deploying fails, which otherwise only shows as candidates that didn't change (or
/// none at all). It's nearly always a config file with a mistake in it, so it offers that folder.
@MainActor
final class DeployNotice: NSObject {
    static let shared = DeployNotice()

    private var observer: NSObjectProtocol?
    private var window: NSWindow?
    private var alert: NSAlert?

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: Rime.didDeployNotification, object: nil, queue: .main) { [weak self] note in
            guard (note.userInfo?["succeeded"] as? Bool) == false else { return }
            MainActor.assumeIsolated { self?.present() }
        }
    }

    private func present() {
        let alert = NSAlert()
        alert.icon = NSImage(named: "luma") ?? NSApp.applicationIconImage
        alert.alertStyle = .warning
        alert.messageText = L10n.t("deploy.failed.title", fallback: "词库部署失败")
        alert.informativeText = L10n.t("deploy.failed.body",
            fallback: "多半是配置文件里有格式错误。在改好之前，Luma 会继续用上一次部署好的词库。改好后在输入法菜单里选「重新部署」。")
        for (title, action) in [(L10n.t("prefs.open_config", fallback: "打开配置目录"), #selector(openConfig)),
                                (L10n.t("updater.btn.ok", fallback: "好"), #selector(close))] {
            let button = alert.addButton(withTitle: title)
            button.target = self
            button.action = action
        }
        alert.layout()
        window?.orderOut(nil)
        let w = alert.window
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let panel = w as? NSPanel {
            panel.styleMask.insert(.nonactivatingPanel)  // never pull focus from the app being typed in
            panel.becomesKeyOnlyIfNeeded = true
        }
        w.center()
        w.orderFrontRegardless()
        window = w
        self.alert = alert
    }

    @objc func openConfig() {
        NSWorkspace.shared.open(URL(fileURLWithPath: LumaPaths.user))
        close()
    }

    @objc private func close() {
        window?.orderOut(nil)
        window = nil
        alert = nil
    }
}
