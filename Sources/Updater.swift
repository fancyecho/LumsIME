import AppKit
import CryptoKit

/// Checks GitHub Releases for a newer build and installs it in place.
///
/// The input method is a background process that every app types through, so nothing here is
/// modal: prompts are plain floating windows, and work happens off the main thread.
@MainActor
final class Updater: NSObject {
    static let shared = Updater()
    nonisolated static let repo = "fancyecho/LumsIME"
    nonisolated static let homepage = URL(string: "https://github.com/\(repo)")!

    /// Base64 Ed25519 public key for `LumaIME.zip.sig`: every downloaded archive must carry a
    /// valid signature over its SHA-256 digest before it is unpacked. GitHub's checksum only
    /// proves the download arrived whole; this proves the release came from the key's holder.
    /// `scripts/package.sh` signs with the private half (see scripts/sign_release.swift).
    nonisolated static let releasePublicKey: String? = "RxW46tq0lLInxDLqW5TaJD7A8nVtbNNlDeSrtxSg6Ik="

    struct Release {
        let version: String
        let notes: String
        let zip: URL
        let sha256: String?
        let signature: URL?
        let page: URL
        /// The archive's size in bytes, when GitHub says.
        var size: Int64? = nil
    }

    /// Where an install has got to, for the prompt.
    enum Phase: Sendable, Equatable {
        case downloading(Double), verifying, building, installing
    }

    enum UpdateError: LocalizedError {
        case noAsset, badResponse(Int), missingChecksum, checksum, signature, invalidBundle(String), command(String)

        var errorDescription: String? {
            switch self {
            case .noAsset: return L10n.t("updater.err.no_asset", fallback: "发布中没有 LumaIME.zip")
            case .badResponse(let code): return L10n.f("updater.err.bad_response", fallback: "GitHub 返回 HTTP %d", code)
            case .missingChecksum: return L10n.t("updater.err.missing_checksum", fallback: "这个版本缺少校验信息，为安全起见没有安装")
            case .checksum: return L10n.t("updater.err.checksum", fallback: "下载的文件不完整或被改动过，没有安装")
            case .signature: return L10n.t("updater.err.signature", fallback: "安装包的签名不对，没有安装")
            case .invalidBundle(let why): return L10n.f("updater.err.invalid_bundle", fallback: "安装包无效：%@", why)
            case .command(let what): return L10n.f("updater.err.command", fallback: "%@ 执行失败", what)
            }
        }
    }

    nonisolated static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    private(set) var available: Release?
    private var window: NSWindow?
    private var busy = false

    // MARK: Checking

    /// Called at launch: checks quietly at most once a day, and only speaks up when there's news.
    func scheduleAutomaticCheck() {
        guard LumaSettings.autoCheckUpdates else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, LumaSettings.autoCheckUpdates else { return }
            if let last = LumaSettings.lastUpdateCheck, Date().timeIntervalSince(last) < 24 * 3600 { return }
            Task { await self.check(userInitiated: false) }
        }
    }

    func check(userInitiated: Bool) async {
        guard !busy else { return }
        do {
            let release = try await Self.fetchLatest()
            LumaSettings.lastUpdateCheck = Date()
            if Self.isVersion(release.version, newerThan: Self.currentVersion) {
                available = release
                if userInitiated || LumaSettings.skippedVersion != release.version {
                    if userInitiated { present(.offer(release)) } else { Notice.whenIdle { self.present(.offer(release), focus: false) } }
                }
            } else if userInitiated {
                present(.upToDate)
            }
        } catch {
            if userInitiated { present(.failed(error, nil)) }
        }
    }

    /// `--preview-update offer|installing|failed`: the prompt for the latest release, as it would show.
    func preview(_ which: String) async {
        guard let release = try? await Self.fetchLatest() else { return print("can't reach GitHub") }
        switch which {
        case "installing":
            present(.installing(release))
            show(.downloading(0.42))
        case "failed": present(.failed(UpdateError.signature, release))
        default: present(.offer(release))
        }
        if let path = LumaSettings.argument("--snapshot"), let view = window?.contentView,
           let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            // Drawn by the app itself, so no screen recording is involved.
            try? await Task.sleep(for: .milliseconds(300))
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            exit(0)
        }
        if let frame = window?.frame { print("CAPTURE \(Int(frame.minX)),\(Int((NSScreen.main?.frame.height ?? 0) - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))") }
        fflush(stdout)
    }

    nonisolated static func fetchLatest() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Luma/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw UpdateError.badResponse(status) }

        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
                let digest: String?
                let size: Int64?
            }
            let tag_name: String
            let body: String?
            let html_url: URL
            let assets: [Asset]
        }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard let asset = payload.assets.first(where: { $0.name == "LumaIME.zip" }) else { throw UpdateError.noAsset }
        let sigAsset = payload.assets.first(where: { $0.name == "LumaIME.zip.sig" })
        let version = payload.tag_name.hasPrefix("v") ? String(payload.tag_name.dropFirst()) : payload.tag_name
        let sha = asset.digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil }
        return Release(version: version, notes: payload.body ?? "", zip: asset.browser_download_url,
                       sha256: sha, signature: sigAsset?.browser_download_url, page: payload.html_url, size: asset.size)
    }

    nonisolated static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Installing

    /// Downloads, verifies and swaps in the new bundle, with its dictionaries already compiled.
    /// The caller exits afterwards; macOS relaunches the input method on the next keystroke.
    nonisolated static func install(_ release: Release, log: @Sendable (String) -> Void = { _ in },
                                    phase: @escaping @Sendable (Phase) -> Void = { _ in }) async throws {
        guard let expected = release.sha256, !expected.isEmpty else {
            throw UpdateError.missingChecksum
        }

        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("LumaUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        log("Downloading \(release.zip.absoluteString)")
        phase(.downloading(0))
        let zip = work.appendingPathComponent("LumaIME.zip")
        try await download(release.zip, to: zip) { phase(.downloading($0)) }

        phase(.verifying)
        let digest = try sha256(of: zip)
        let actual = digest.map { String(format: "%02x", $0) }.joined()
        guard actual == expected.lowercased() else { throw UpdateError.checksum }
        log("SHA-256 OK")

        if releasePublicKey != nil {
            guard let sigURL = release.signature else { throw UpdateError.signature }
            let (sig, sigResp) = try await URLSession.shared.data(from: sigURL)
            guard (sigResp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.signature }
            try verifySignature(sig, digest: digest)
            log("Ed25519 signature OK")
        }

        try installArchive(zip, version: release.version, work: work, log: log, phase: phase)
    }

    /// Downloads `url` to `destination`, reporting how far it has got (0 to 1).
    nonisolated private static func download(_ url: URL, to destination: URL,
                                             progress: @escaping @Sendable (Double) -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let watch = DownloadWatch()
            let task = URLSession.shared.downloadTask(with: url) { location, response, error in
                watch.observation?.invalidate()
                if let error { return continuation.resume(throwing: error) }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200, let location else { return continuation.resume(throwing: UpdateError.badResponse(status)) }
                // The file at `location` is gone once this returns.
                do {
                    try FileManager.default.moveItem(at: location, to: destination)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            watch.observation = task.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
            task.resume()
        }
    }

    /// Keeps a download's progress observation alive until it finishes.
    private final class DownloadWatch: @unchecked Sendable {
        var observation: NSKeyValueObservation?
    }

    /// Installs a release archive from disk, for testing the installer without GitHub
    /// (`--install-archive path/LumaIME.zip`). With a release key set, `<zip>.sig` must sign it.
    nonisolated static func installLocal(_ zip: URL, log: @Sendable (String) -> Void) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("LumaUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        if releasePublicKey != nil {
            guard let sig = try? Data(contentsOf: zip.appendingPathExtension("sig")) else { throw UpdateError.signature }
            try verifySignature(sig, digest: try sha256(of: zip))
            log("Ed25519 signature OK")
        }
        try installArchive(zip, version: nil, work: work, log: log, phase: { _ in })
    }

    nonisolated static func sha256(of url: URL) throws -> SHA256.Digest {
        SHA256.hash(data: try Data(contentsOf: url, options: .mappedIfSafe))
    }

    /// Checks a release signature (base64 text, or raw bytes) over the archive's SHA-256 digest.
    nonisolated static func verifySignature(_ sig: Data, digest: SHA256.Digest, publicKey: String? = releasePublicKey) throws {
        guard let publicKey, let pubData = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: pubData) else {
            throw UpdateError.signature
        }
        let text = String(data: sig, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let signature = text.flatMap { Data(base64Encoded: $0) } ?? sig
        guard key.isValidSignature(signature, for: Data(digest)) else { throw UpdateError.signature }
    }

    /// Unpacks and checks the new bundle, builds its dictionaries on the side, then swaps it in.
    ///
    /// The engine this process runs keeps going the whole time, so typing never stops: the new
    /// binary compiles into a scratch copy of the user folder (its config, without the learned
    /// words, which only the engine may hold), and the result moves into place once it's ready.
    nonisolated private static func installArchive(_ zip: URL, version: String?, work: URL,
                                                   log: @Sendable (String) -> Void, phase: @Sendable (Phase) -> Void) throws {
        let fm = FileManager.default
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
        let app = work.appendingPathComponent("LumaIME.app")
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let info else { throw UpdateError.invalidBundle("Info.plist") }
        guard info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
            throw UpdateError.invalidBundle("bundle identifier")
        }
        if let version, info["CFBundleShortVersionString"] as? String != version {
            throw UpdateError.invalidBundle("version")
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        _ = try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])

        // Compile before anything is replaced: if it fails, the installed version is untouched.
        log("Building dictionaries…")
        phase(.building)
        let user = URL(fileURLWithPath: LumaPaths.user)
        let staging = work.appendingPathComponent("user")
        try stageUserFolder(from: user, to: staging)
        let started = Date()
        try run(app.appendingPathComponent("Contents/MacOS/LumaIME").path, ["--deploy"],
                environment: ["LUMA_USER_DIR": staging.path])
        log(String(format: "Built in %.1fs", Date().timeIntervalSince(started)))

        // Swap atomically; this process keeps running from the old files until it exits.
        let dest = Bundle.main.bundleURL
        log("Installing → \(dest.path)")
        phase(.installing)
        _ = try fm.replaceItemAt(dest, withItemAt: app)
        try moveBuild(from: staging.appendingPathComponent("build"), to: user.appendingPathComponent("build"))
    }

    /// What deploying reads from the user folder: config, custom dictionaries and scripts, and
    /// the build so far (so only what changed is compiled again). Not the learned words (the
    /// running engine holds them), the grammar model, or Luma's own records and keys.
    nonisolated static func stageUserFolder(from user: URL, to staging: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        let skipped = ["userdb", "gram", "json", "log", "resume", "tmp"]
        for name in try fm.contentsOfDirectory(atPath: user.path) {
            let url = user.appendingPathComponent(name)
            if name.hasPrefix(".") || name == "sync" || name == "trash" || skipped.contains(url.pathExtension) { continue }
            try fm.copyItem(at: url, to: staging.appendingPathComponent(name))
        }
    }

    /// Moves each compiled file into the user's build folder. A rename replaces a file in one
    /// step, so the running engine never reads half of one, and files it has open stay intact.
    nonisolated static func moveBuild(from built: URL, to build: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: build, withIntermediateDirectories: true)
        for name in try fm.contentsOfDirectory(atPath: built.path) {
            let source = built.appendingPathComponent(name), target = build.appendingPathComponent(name)
            if rename(source.path, target.path) == 0 { continue }
            // Another volume: copy in beside it first, then rename over it.
            let temp = build.appendingPathComponent(".\(name).\(UUID().uuidString)")
            try fm.copyItem(at: source, to: temp)
            guard rename(temp.path, target.path) == 0 else {
                try? fm.removeItem(at: temp)
                throw UpdateError.command("rename \(name)")
            }
        }
    }

    @discardableResult
    nonisolated private static func run(_ tool: String, _ args: [String], environment: [String: String] = [:]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError.command(URL(fileURLWithPath: tool).lastPathComponent)
        }
        return process.terminationStatus
    }

    private func startInstall(_ release: Release) {
        guard !busy else { return }
        busy = true
        present(.installing(release))
        Task {
            do {
                try await Self.install(release, phase: { phase in
                    Task { @MainActor in Updater.shared.show(phase) }
                })
                present(.done(release))
            } catch {
                busy = false
                present(.failed(error, release))
            }
        }
    }

    // MARK: Prompt window

    private enum Prompt {
        case offer(Release), upToDate, installing(Release), done(Release), failed(Error, Release?)
    }

    private var pending: Release?
    /// The installing prompt's step line and bar, kept up to date as the install goes.
    private var stepLabel: NSTextField?
    private var progressBar: NSProgressIndicator?

    /// `focus` makes the prompt key (for things the user just asked for); automatic offers only float,
    /// in the corner.
    private func present(_ prompt: Prompt, focus: Bool = true) {
        let alert = NSAlert()
        alert.icon = NSImage(named: "luma") ?? NSApp.applicationIconImage
        stepLabel = nil
        progressBar = nil
        switch prompt {
        case .offer(let r):
            pending = r
            alert.messageText = L10n.f("updater.offer.title", fallback: "Luma 拼音 %@ 可以更新了", r.version)
            var facts = [L10n.f("updater.offer.current", fallback: "当前版本：%@", Self.currentVersion)]
            if let size = r.size { facts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
            alert.informativeText = facts.joined(separator: " · ")
            alert.accessoryView = Self.notesView(r.notes)
            add(alert, L10n.t("updater.btn.update", fallback: "立即更新"), #selector(updateNow))
            add(alert, L10n.t("updater.btn.later", fallback: "稍后"), #selector(close))
            add(alert, L10n.t("updater.btn.skip", fallback: "跳过此版本"), #selector(skip))
        case .upToDate:
            alert.messageText = L10n.t("updater.uptodate.title", fallback: "已是最新版本")
            alert.informativeText = "Luma 拼音 \(Self.currentVersion)"
            add(alert, L10n.t("updater.btn.ok", fallback: "好"), #selector(close))
        case .installing(let r):
            alert.messageText = L10n.f("updater.installing.title", fallback: "正在更新到 %@…", r.version)
            alert.informativeText = L10n.t("updater.installing.body", fallback: "大约需要半分钟，期间可以照常打字。")
            alert.accessoryView = progressView()
            add(alert, L10n.t("updater.btn.hide", fallback: "后台进行"), #selector(close))
        case .done(let r):
            alert.messageText = L10n.f("updater.done.title", fallback: "已更新到 %@", r.version)
            alert.informativeText = L10n.t("updater.done.body", fallback: "新版本会在你下次打字时自动启动。")
            add(alert, L10n.t("updater.btn.done", fallback: "完成"), #selector(finish))
        case .failed(let error, let r):
            pending = r
            alert.alertStyle = .warning
            alert.messageText = L10n.t("updater.failed.title", fallback: "更新失败")
            alert.informativeText = error.localizedDescription
            if r != nil { add(alert, L10n.t("updater.btn.retry", fallback: "重试"), #selector(updateNow)) }
            add(alert, L10n.t("updater.btn.open_releases", fallback: "打开下载页"), #selector(openReleases))
            add(alert, L10n.t("updater.btn.close", fallback: "关闭"), #selector(close))
        }
        alert.layout()
        (alert.accessoryView as? FadingScrollView)?.scrollToTop()  // the alert's layout leaves it part way down

        window?.orderOut(nil)
        let w = alert.window
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if focus { w.center() } else { Notice.tuck(w) }
        if let panel = w as? NSPanel {
            panel.styleMask.insert(.nonactivatingPanel)  // never pull focus away from the app being typed in
            panel.becomesKeyOnlyIfNeeded = !focus
        }
        if focus {
            w.makeKeyAndOrderFront(nil)
        } else {
            w.orderFrontRegardless()
            Notice.tuck(w)
        }
        window = w
        retained = alert
    }

    private var retained: NSAlert?

    private func add(_ alert: NSAlert, _ title: String, _ action: Selector) {
        let button = alert.addButton(withTitle: title)
        button.target = self
        button.action = action
    }

    /// The release notes, in the reader's language and styled, scrolling past a few lines.
    private static func notesView(_ notes: String) -> NSView? {
        let text = ReleaseNotes.attributed(notes, chinese: L10n.isChinese)
        guard text.length > 0 else { return nil }
        let width: CGFloat = 320
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        textView.isEditable = false
        textView.isSelectable = false  // (a selectable one takes focus and scrolls to its selection)
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 0, height: 6)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textStorage?.setAttributedString(text)
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        let full = ceil(textView.layoutManager?.usedRect(for: textView.textContainer!).height ?? 0) + 12
        let height = min(full, 200)
        let scroll = FadingScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        textView.autoresizingMask = [.width]
        // Full height before it goes in, then from the top: a text view that grows afterwards
        // leaves the clip view part way down its first line.
        textView.frame.size.height = full
        scroll.documentView = textView
        scroll.scrollToTop()
        return scroll
    }

    /// The installing prompt's step line and bar.
    private func progressView() -> NSView {
        let label = NSTextField(labelWithString: Self.describe(.downloading(0)))
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        let bar = NSProgressIndicator()
        bar.style = .bar
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1
        let stack = NSStackView(views: [bar, label])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.frame = NSRect(x: 0, y: 0, width: 260, height: 40)
        bar.widthAnchor.constraint(equalToConstant: 260).isActive = true
        stepLabel = label
        progressBar = bar
        return stack
    }

    private func show(_ phase: Phase) {
        stepLabel?.stringValue = Self.describe(phase)
        guard let bar = progressBar else { return }
        if case .downloading(let done) = phase {
            bar.isIndeterminate = false
            bar.doubleValue = done
        } else if !bar.isIndeterminate {
            bar.isIndeterminate = true
            bar.startAnimation(nil)
        }
    }

    private static func describe(_ phase: Phase) -> String {
        switch phase {
        case .downloading(let done): return L10n.f("updater.step.download", fallback: "正在下载… %d%%", Int(done * 100))
        case .verifying: return L10n.t("updater.step.verify", fallback: "正在校验签名…")
        case .building: return L10n.t("updater.step.build", fallback: "正在准备词库…")
        case .installing: return L10n.t("updater.step.install", fallback: "正在安装…")
        }
    }

    @objc private func updateNow() {
        guard let r = pending else { return }
        startInstall(r)
    }

    @objc private func skip() {
        if let r = pending { LumaSettings.skippedVersion = r.version }
        close()
    }

    @objc private func openReleases() {
        NSWorkspace.shared.open(pending?.page ?? Self.homepage.appendingPathComponent("releases/latest"))
        close()
    }

    @objc private func close() {
        window?.orderOut(nil)
        window = nil
        retained = nil
    }

    @objc private func finish() {
        close()
        exit(0)
    }
}

/// A scroll view whose text fades out at an edge with more beyond it, instead of stopping hard.
private final class FadingScrollView: NSScrollView {
    private static let fade: CGFloat = 24

    func scrollToTop() {
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        updateFade()
    }

    func updateFade() {
        guard let document = documentView else { return }
        let visible = documentVisibleRect
        let above = visible.minY > 1
        let below = visible.maxY < document.frame.height - 1
        guard above || below, bounds.height > Self.fade * 2 else {
            layer?.mask = nil
            return
        }
        wantsLayer = true
        let mask = (layer?.mask as? CAGradientLayer) ?? CAGradientLayer()
        let edge = NSNumber(value: Double(Self.fade / bounds.height))
        mask.frame = bounds
        // From the top edge down (AppKit may flip a view's layer, and its mask with it).
        let flipped = layer?.isGeometryFlipped ?? false
        mask.startPoint = CGPoint(x: 0.5, y: flipped ? 0 : 1)
        mask.endPoint = CGPoint(x: 0.5, y: flipped ? 1 : 0)
        mask.colors = [above ? NSColor.clear.cgColor : NSColor.black.cgColor, NSColor.black.cgColor,
                       NSColor.black.cgColor, below ? NSColor.clear.cgColor : NSColor.black.cgColor]
        mask.locations = [0, edge, NSNumber(value: 1 - edge.doubleValue), 1]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.mask = mask
        CATransaction.commit()
    }
}
