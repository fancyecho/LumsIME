import CryptoKit
import Foundation
import Observation

/// The grammar model, 万象语法模型 (wanxiang-lts-zh-hans.gram, CC BY 4.0, by amzxyz): it tells
/// Rime's sentence maker which words go together, so 我们开个会吧 comes out instead of 把, and
/// 这个价格太贵了 instead of 这个家个. Support/rime/luma.yaml names it, and octagram looks for it in
/// the user folder.
///
/// At 390 MB it isn't bundled: once the user agrees (see GrammarOffer), it's downloaded in the background, checked against its SHA-256,
/// and then Rime is restarted to load it. Until then the sentence maker works as it did without one.
///
/// Downloading on its own, it waits for a network that isn't metered or in Low Data Mode, picks up
/// where an interrupted download stopped, and after a failure waits longer each time before trying
/// again. A file that isn't the one expected (the source replaced it) is given up on at its first
/// bytes, and isn't asked for again for a week. Asked for by the user, it goes at once.
@MainActor
@Observable
final class GrammarModel: NSObject {
    static let shared = GrammarModel()

    nonisolated static let fileName = "wanxiang-lts-zh-hans.gram"
    /// Luma's own mirror of the file, unchanged (CC BY 4.0, credited in the release notes). The
    /// author's LTS link is updated in place, so a size and checksum pinned to it break whenever
    /// it moves on (as on 2026-12-08); the luma.yaml settings were tuned on this version.
    nonisolated static let source = URL(string: "https://github.com/fancyecho/LumsIME/releases/download/grammar-model-1/wanxiang-lts-zh-hans.gram")!
    nonisolated static let byteCount: Int64 = 390_786_092
    nonisolated static let sha256 = "e9ddd501b7d536bc5ea1346f8f900ae49a719a05be349e0a17cb27e717143ca5"
    nonisolated static var path: String { LumaPaths.user + "/" + fileName }
    /// Where an interrupted download can be picked up from, kept between attempts and launches.
    nonisolated static var resumePath: String { LumaPaths.user + "/.grammar-download.resume" }
    /// It's here, or a download of it was begun: how Luma knows it's wanted where the user was
    /// never asked (before 0.10 it was downloaded without asking).
    nonisolated static var underWay: Bool {
        [path, resumePath].contains(where: FileManager.default.fileExists) || UserDefaults.standard.integer(forKey: failuresKey) > 0
    }

    enum State: Equatable {
        /// `waiting`: an automatic download holding off for an unmetered network.
        case absent, waiting, downloading(Double), verifying, ready, failed
    }

    private(set) var state: State
    /// The last attempt found a file other than the one expected: trying again soon won't help.
    private(set) var mismatch: Bool
    @ObservationIgnored private var session: URLSession?
    @ObservationIgnored private var retryWork: DispatchWorkItem?

    nonisolated private static let failuresKey = "grammarModel.failures"
    private static let retryAfterKey = "grammarModel.retryAfter"
    private static let mismatchKey = "grammarModel.mismatch"
    /// Marks on a task, read from the delegate's queue.
    nonisolated private static let resumedTag = "resumed"
    nonisolated private static let mismatchTag = "mismatch"

    private override init() {
        let defaults = UserDefaults.standard
        if FileManager.default.fileExists(atPath: Self.path) {
            state = .ready
        } else {
            state = defaults.integer(forKey: Self.failuresKey) > 0 ? .failed : .absent
        }
        mismatch = defaults.bool(forKey: Self.mismatchKey)
        super.init()
    }

    /// For the input menu when waiting, downloading, verifying, or failed.
    var menuTitle: String {
        switch state {
        case .ready, .absent:
            return L10n.t("prefs.grammar", fallback: "语法模型")
        case .waiting:
            return L10n.t("menu.grammar_waiting", fallback: "语法模型 · 等待不限流量的网络")
        case .downloading(let done):
            return L10n.f("menu.grammar_downloading", fallback: "语法模型 · 下载中 %d%%", Int(done * 100))
        case .verifying:
            return L10n.t("menu.grammar_verifying", fallback: "语法模型 · 正在检查文件")
        case .failed:
            return mismatch
                ? L10n.t("menu.grammar_mismatch", fallback: "语法模型 · 文件与预期不符，点击重试")
                : L10n.t("menu.grammar_failed", fallback: "语法模型 · 下载失败，点击重试")
        }
    }

    /// Short status badge for the Preferences window.
    var statusText: String {
        switch state {
        case .ready: return L10n.t("prefs.grammar.ready", fallback: "已启用")
        case .absent: return L10n.t("prefs.grammar.absent", fallback: "未下载")
        case .waiting: return L10n.t("prefs.grammar.waiting", fallback: "等待不限流量的网络")
        case .downloading(let done): return L10n.f("prefs.grammar.downloading", fallback: "下载中 %d%%", Int(done * 100))
        case .verifying: return L10n.t("prefs.grammar.verifying", fallback: "正在检查文件…")
        case .failed:
            return mismatch
                ? L10n.t("prefs.grammar.mismatch", fallback: "文件与预期不符")
                : L10n.t("prefs.grammar.failed", fallback: "下载失败")
        }
    }

    /// At launch: fetches the model if it's wanted and missing, once typing has settled down, or
    /// once the wait after the last failure is over.
    func scheduleDownload() {
        guard state == .absent || state == .failed else { return }
        guard LumaSettings.grammarModelChosen || Self.underWay else { return GrammarOffer.shared.schedule() }
        guard LumaSettings.grammarModel else { return }
        let retryAfter = UserDefaults.standard.object(forKey: Self.retryAfterKey) as? Date
        scheduleRetry(after: max(30, retryAfter?.timeIntervalSinceNow ?? 0))
    }

    /// How long to wait before trying again on its own after `failures` failures in a row.
    nonisolated static func retryDelay(failures: Int, mismatch: Bool) -> TimeInterval {
        if mismatch { return 7 * 24 * 3600 }
        let hour: TimeInterval = 3600
        return min(hour * pow(2, Double(max(failures, 1) - 1)), 24 * hour)
    }

    private func scheduleRetry(after delay: TimeInterval) {
        retryWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.download(userInitiated: false) }
        retryWork = work
        // By the clock, so time asleep counts toward the wait.
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + delay, execute: work)
    }

    /// The menu item or Preferences toggle: on fetches the model; off cancels a download,
    /// or removes the file (390 MB) and restarts Rime without it.
    func setEnabled(_ enabled: Bool, atOnce: Bool = true) {
        if enabled {
            LumaSettings.grammarModel = true
            if state == .absent || state == .failed { download(userInitiated: atOnce) }
        } else {
            LumaSettings.grammarModel = false
            retryWork?.cancel()
            retryWork = nil
            session?.invalidateAndCancel()
            session = nil
            let loaded = state == .ready
            try? FileManager.default.removeItem(atPath: Self.path)
            try? FileManager.default.removeItem(atPath: Self.resumePath)
            forgetFailures()
            state = .absent
            if loaded { Rime.shared.redeploy() }
        }
    }

    func toggle() {
        switch state {
        case .absent, .failed: setEnabled(true)
        case .ready, .waiting, .downloading, .verifying: setEnabled(false)
        }
    }

    /// Starts downloading. `userInitiated` (the default, for the menu and Preferences) goes now
    /// on any network, and takes over from an automatic download that is waiting for one.
    func download(userInitiated: Bool = true) {
        guard LumaSettings.grammarModel, state != .ready else { return }
        if let session {
            guard userInitiated, state == .waiting else { return }
            session.invalidateAndCancel()
            self.session = nil
        }
        retryWork?.cancel()
        retryWork = nil

        let config = URLSessionConfiguration.default
        if !userInitiated {
            config.allowsExpensiveNetworkAccess = false
            config.allowsConstrainedNetworkAccess = false
            config.waitsForConnectivity = true
        }
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        state = .downloading(0)
        let task: URLSessionDownloadTask
        if let resume = Self.savedResumeData() {
            task = session.downloadTask(withResumeData: resume)
            task.taskDescription = Self.resumedTag
        } else {
            task = session.downloadTask(with: Self.source)
        }
        task.resume()
    }

    /// Resume data from an earlier attempt, if it's there and readable.
    private static func savedResumeData() -> Data? {
        guard let data = FileManager.default.contents(atPath: resumePath),
              (try? PropertyListSerialization.propertyList(from: data, format: nil)) != nil else { return nil }
        return data
    }

    private func succeed() {
        session?.finishTasksAndInvalidate()
        session = nil
        forgetFailures()
        try? FileManager.default.removeItem(atPath: Self.resumePath)
        guard LumaSettings.grammarModel else {  // switched off while it was finishing
            try? FileManager.default.removeItem(atPath: Self.path)
            state = .absent
            return
        }
        state = .ready
        Rime.shared.redeploy()
    }

    private func fail(mismatch: Bool) {
        session?.finishTasksAndInvalidate()
        session = nil
        guard LumaSettings.grammarModel else {
            state = .absent
            return
        }
        let defaults = UserDefaults.standard
        let failures = defaults.integer(forKey: Self.failuresKey) + 1
        let delay = Self.retryDelay(failures: failures, mismatch: mismatch)
        defaults.set(failures, forKey: Self.failuresKey)
        defaults.set(mismatch, forKey: Self.mismatchKey)
        defaults.set(Date().addingTimeInterval(delay), forKey: Self.retryAfterKey)
        if mismatch { try? FileManager.default.removeItem(atPath: Self.resumePath) }
        self.mismatch = mismatch
        state = .failed
        scheduleRetry(after: delay)
    }

    private func forgetFailures() {
        let defaults = UserDefaults.standard
        for key in [Self.failuresKey, Self.retryAfterKey, Self.mismatchKey] { defaults.removeObject(forKey: key) }
        mismatch = false
    }

    /// The server is sending something other than the expected file, by the size it announces.
    nonisolated static func announcesWrongSize(_ response: URLResponse?) -> Bool {
        guard let http = response as? HTTPURLResponse else { return false }
        switch http.statusCode {
        case 200:
            return http.expectedContentLength > 0 && http.expectedContentLength != byteCount
        case 206:  // a resumed download: "bytes 1000-390786091/390786092"
            guard let range = http.value(forHTTPHeaderField: "Content-Range"),
                  let total = range.split(separator: "/").last.flatMap({ Int64($0) }) else { return false }
            return total != byteCount
        default:
            return false
        }
    }

    /// Streams the file through SHA-256 rather than mapping all 390 MB at once.
    nonisolated static func digest(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension GrammarModel: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        Task { @MainActor in
            if self.session === session, case .downloading = self.state { self.state = .waiting }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                                totalBytesWritten written: Int64, totalBytesExpectedToWrite expected: Int64) {
        if downloadTask.taskDescription != Self.mismatchTag, Self.announcesWrongSize(downloadTask.response) {
            downloadTask.taskDescription = Self.mismatchTag
            downloadTask.cancel()
            return
        }
        // After a resume, `expected` may count only what's left: what it leaves out came before.
        let before = expected > 0 ? max(0, Self.byteCount - expected) : 0
        let done = min(1, Double(written + before) / Double(Self.byteCount))
        Task { @MainActor in
            guard self.session === session else { return }
            switch self.state {
            case .downloading, .waiting: self.state = .downloading(done)
            default: break
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The file at `location` is gone once this returns, so verify and move it here, off the main thread.
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        Task { @MainActor in if self.session === session { self.state = .verifying } }
        guard status == 200 || status == 206 else {
            Task { @MainActor in if self.session === session { self.fail(mismatch: false) } }
            return
        }
        let fm = FileManager.default
        let size = (try? fm.attributesOfItem(atPath: location.path)[.size] as? Int64) ?? 0
        guard size == Self.byteCount, Self.digest(of: location) == Self.sha256 else {
            Task { @MainActor in if self.session === session { self.fail(mismatch: true) } }
            return
        }
        let target = URL(fileURLWithPath: Self.path)
        try? fm.removeItem(at: target)
        do {
            try fm.moveItem(at: location, to: target)
            Task { @MainActor in if self.session === session { self.succeed() } }
        } catch {
            Task { @MainActor in if self.session === session { self.fail(mismatch: false) } }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let mismatch = task.taskDescription == Self.mismatchTag
        // Resume data whose partial file has since been cleared away: start over at once.
        let staleResume = task.taskDescription == Self.resumedTag && task.countOfBytesReceived == 0 && resumeData == nil
        Task { @MainActor in
            guard self.session === session else { return }
            let resumePath = URL(fileURLWithPath: Self.resumePath)
            if let resumeData, !mismatch {
                LumaPaths.writePrivate(resumeData, to: resumePath)
            } else {
                try? FileManager.default.removeItem(at: resumePath)
            }
            if staleResume && !mismatch {
                let userInitiated = session.configuration.allowsExpensiveNetworkAccess
                session.finishTasksAndInvalidate()
                self.session = nil
                self.download(userInitiated: userInitiated)
            } else {
                self.fail(mismatch: mismatch)
            }
        }
    }
}
