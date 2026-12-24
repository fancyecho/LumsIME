import Foundation

struct RimeCandidateItem: Equatable {
    let text: String
    let comment: String
    let label: String
    /// Pinyin of a typo correction (luma_typo.lua marks those comments with "\u{1}").
    var corrected: String? = nil
    /// Suggested by AI assist rather than the dictionary.
    var ai = false
    /// The dictionary's, and the model came to it as well.
    var seconded = false
    /// Assembled by Rime's sentence maker rather than found as a word (luma_kind.lua marks
    /// those comments with "\u{2}"): a guess, so an AI suggestion may outrank it.
    var composed = false
}

/// A snapshot of one Rime session after a key has been processed.
struct RimeState: Equatable {
    /// The keys typed, unlike `preedit`, which changes with the highlighted candidate.
    var input = ""
    var preedit = ""
    var caret = 0  // UTF-16 offset into `preedit`
    /// The part of `preedit` the candidates stand for: before it, what has been chosen already;
    /// after it, letters the highlighted one leaves over.
    var segment = NSRange(location: 0, length: 0)
    var candidates: [RimeCandidateItem] = []
    var highlighted = 0
    var pageNo = 0
    var pageSize = 7
    var isLastPage = true
    var isAscii = false
    /// The keys that pick each position on the page (the schema's select keys, else digits).
    var selectKeys = RimeState.digits

    static let digits = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]

    var isComposing: Bool { !preedit.isEmpty }
    /// The highlighted candidate's place among all of them, whatever page it's on.
    var place: Int { pageNo * pageSize + highlighted }
}

/// librime reports deployment from its maintenance thread: "deploy" with "start", then "success"
/// or "failure" (a config file it couldn't read, a dictionary it couldn't build).
private func onRimeNotification(_ context: UnsafeMutableRawPointer?, _ session: RimeSessionId,
                                _ type: UnsafePointer<CChar>?, _ value: UnsafePointer<CChar>?) {
    guard let type, let value, String(cString: type) == "deploy" else { return }
    let outcome = String(cString: value)
    guard outcome == "success" || outcome == "failure" else { return }
    Rime.shared.deployFinished(succeeded: outcome == "success")
}

/// Thread-safe Swift wrapper over librime's C function table with explicit lifecycle guards.
final class Rime {
    static let shared = Rime()

    /// Posted synchronously on the main thread right before `finalize()` tears down sessions.
    static let willResetNotification = Notification.Name("LumaRimeWillReset")
    /// Posted on the main thread after `redeploy()` / `start()` finishes maintenance, with
    /// `succeeded` (Bool) in its userInfo.
    static let didDeployNotification = Notification.Name("LumaRimeDidDeploy")

    /// Whether the last deployment went through; nil until one has finished. Main thread only.
    private(set) var lastDeploySucceeded: Bool?

    enum Lifecycle: Equatable {
        case idle, running, shuttingDown
    }

    private let api: RimeApi
    private var traits = RimeTraits()
    private let lock = NSRecursiveLock()
    private var lifecycle: Lifecycle = .idle
    private var allocatedStrings: [UnsafeMutablePointer<CChar>] = []

    private init() {
        api = rime_get_api().pointee
    }

    var isDeploying: Bool {
        lock.withLock {
            lifecycle == .running && api.is_maintenance_mode() != 0
        }
    }

    var isReady: Bool {
        lock.withLock {
            lifecycle == .running && api.is_maintenance_mode() == 0
        }
    }

    func setup(sharedDir: String, userDir: String, logToStderr: Bool) {
        lock.withLock {
            freeAllocatedStrings()
            traits = RimeTraits()
            traits.data_size = Int32(MemoryLayout<RimeTraits>.stride - MemoryLayout<Int32>.stride)
            traits.shared_data_dir = cString(sharedDir)
            traits.user_data_dir = cString(userDir)
            traits.distribution_name = cString("Luma")
            traits.distribution_code_name = cString("Luma")
            traits.distribution_version = cString(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0")
            traits.app_name = cString("rime.luma")
            traits.min_log_level = 1
            traits.log_dir = logToStderr ? cString("") : nil
            api.setup(&traits)
            api.set_notification_handler(onRimeNotification, nil)
        }
    }

    /// Initializes the engine. `wait` blocks until deployment (dictionary compilation) is done.
    func start(fullCheck: Bool, wait: Bool) {
        lock.withLock {
            guard lifecycle != .running else { return }
            api.initialize(&traits)
            lifecycle = .running
            let started = api.start_maintenance(fullCheck ? 1 : 0) != 0
            if started && wait { api.join_maintenance_thread() }  // otherwise onRimeNotification reports the end
        }
    }

    /// Releases the engine (and its lock on the user dictionary) before another process deploys.
    /// Must be called on the main thread when active InputEngines exist so they can detach first.
    func shutdown() {
        notifyWillReset()
        lock.withLock {
            guard lifecycle == .running else { return }
            lifecycle = .shuttingDown
            if api.is_maintenance_mode() != 0 {
                api.join_maintenance_thread()
            }
            api.finalize()
            lifecycle = .idle
        }
    }

    func redeploy() {
        notifyWillReset()
        lock.withLock {
            if lifecycle == .running {
                lifecycle = .shuttingDown
                if api.is_maintenance_mode() != 0 {
                    api.join_maintenance_thread()
                }
                api.finalize()
                lifecycle = .idle
            }
            api.initialize(&traits)
            lifecycle = .running
            // A full check always has work to do: refusing to start means it failed at once.
            if api.start_maintenance(1) == 0 { deployFinished(succeeded: false) }
        }
    }

    private func notifyWillReset() {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: Self.willResetNotification, object: self)
        } else {
            DispatchQueue.main.sync {
                NotificationCenter.default.post(name: Self.willResetNotification, object: self)
            }
        }
    }

    fileprivate func deployFinished(succeeded: Bool) {
        DispatchQueue.main.async {
            self.lastDeploySucceeded = succeeded
            NotificationCenter.default.post(name: Self.didDeployNotification, object: self, userInfo: ["succeeded": succeeded])
        }
    }

    // MARK: Sessions

    func createSession() -> RimeSessionId {
        lock.withLock {
            guard lifecycle == .running, api.is_maintenance_mode() == 0 else { return 0 }
            let s = api.create_session()
            if s != 0 {
                // ← and → move along the candidates, unless the engine says otherwise.
                api.set_option(s, "_horizontal", 1)
                api.set_option(s, "_linear", 1)
            }
            return s
        }
    }

    func exists(_ s: RimeSessionId) -> Bool {
        lock.withLock {
            guard lifecycle == .running, s != 0 else { return false }
            return api.find_session(s) != 0
        }
    }

    func destroy(_ s: RimeSessionId) {
        lock.withLock {
            guard lifecycle == .running, s != 0 else { return }
            _ = api.destroy_session(s)
        }
    }

    func processKey(_ s: RimeSessionId, _ keysym: Int32, _ mask: Int32) -> Bool {
        lock.withLock {
            guard lifecycle == .running, s != 0, api.is_maintenance_mode() == 0 else { return false }
            return api.process_key(s, keysym, mask) != 0
        }
    }

    /// Candidates go by their place among all of them, whatever page is up.
    func select(_ s: RimeSessionId, _ index: Int) {
        lock.withLock {
            guard lifecycle == .running, s != 0, index >= 0, api.is_maintenance_mode() == 0 else { return }
            _ = api.select_candidate(s, index)
        }
    }

    func highlight(_ s: RimeSessionId, _ index: Int) {
        lock.withLock {
            guard lifecycle == .running, s != 0, index >= 0, api.is_maintenance_mode() == 0 else { return }
            _ = api.highlight_candidate(s, index)
        }
    }

    /// Up to `count` candidates from the `start`th on. (Asked for as they're needed: Rime makes them so.)
    func candidates(_ s: RimeSessionId, from start: Int, count: Int) -> [RimeCandidateItem] {
        lock.withLock {
            guard lifecycle == .running, s != 0, start >= 0, count > 0, api.is_maintenance_mode() == 0 else { return [] }
            var list = RimeCandidateListIterator()
            guard api.candidate_list_from_index(s, &list, Int32(start)) != 0 else { return [] }
            defer { api.candidate_list_end(&list) }
            var out: [RimeCandidateItem] = []
            while out.count < count, api.candidate_list_next(&list) != 0 { out.append(Self.item(list.candidate, label: "")) }
            return out
        }
    }

    private static func item(_ candidate: RimeCandidate, label: String) -> RimeCandidateItem {
        var comment = candidate.comment.map { String(cString: $0) } ?? ""
        let composed = comment.hasPrefix("\u{2}")
        if composed { comment.removeFirst() }
        var corrected: String?
        if comment.hasPrefix("\u{1}") {
            corrected = String(comment.dropFirst())
            comment = ""
        }
        return RimeCandidateItem(text: candidate.text.map { String(cString: $0) } ?? "",
                                 comment: comment, label: label, corrected: corrected, composed: composed)
    }

    func setOption(_ s: RimeSessionId, _ name: String, _ value: Bool) {
        lock.withLock {
            guard lifecycle == .running, s != 0 else { return }
            api.set_option(s, name, value ? 1 : 0)
        }
    }

    func commitComposition(_ s: RimeSessionId) {
        lock.withLock {
            guard lifecycle == .running, s != 0 else { return }
            _ = api.commit_composition(s)
        }
    }

    func clearComposition(_ s: RimeSessionId) {
        lock.withLock {
            guard lifecycle == .running, s != 0 else { return }
            api.clear_composition(s)
        }
    }

    func consumeCommit(_ s: RimeSessionId) -> String? {
        lock.withLock {
            guard lifecycle == .running, s != 0 else { return nil }
            var commit = RimeCommit()
            commit.data_size = Int32(MemoryLayout<RimeCommit>.stride - MemoryLayout<Int32>.stride)
            guard api.get_commit(s, &commit) != 0 else { return nil }
            defer { _ = api.free_commit(&commit) }
            return commit.text.map { String(cString: $0) }
        }
    }

    func state(_ s: RimeSessionId) -> RimeState {
        lock.withLock {
            var st = RimeState()
            guard lifecycle == .running, s != 0 else { return st }

            var ctx = RimeContext()
            ctx.data_size = Int32(MemoryLayout<RimeContext>.stride - MemoryLayout<Int32>.stride)
            if api.get_context(s, &ctx) != 0 {
                defer { _ = api.free_context(&ctx) }
                if let raw = api.get_input(s) { st.input = String(cString: raw) }
                let comp = ctx.composition
                if comp.length > 0, let p = comp.preedit {
                    st.preedit = String(cString: p)
                    st.caret = utf16Offset(p, Int(comp.cursor_pos))
                    let start = utf16Offset(p, Int(comp.sel_start)), end = utf16Offset(p, Int(comp.sel_end))
                    st.segment = NSRange(location: start, length: max(0, end - start))
                }
                let menu = ctx.menu
                st.pageNo = Int(menu.page_no)
                if menu.page_size > 0 { st.pageSize = Int(menu.page_size) }
                st.isLastPage = menu.is_last_page != 0
                st.highlighted = Int(menu.highlighted_candidate_index)
                let selectKeys = menu.select_keys.map { Array(String(cString: $0)) }
                if let selectKeys, !selectKeys.isEmpty { st.selectKeys = selectKeys.map(String.init) }
                for i in 0..<Int(menu.num_candidates) {
                    let c = menu.candidates[i]
                    let label: String
                    if let labels = ctx.select_labels, let l = labels[i] {
                        label = String(cString: l)
                    } else if let keys = selectKeys, i < keys.count {
                        label = String(keys[i])
                    } else {
                        label = String((i + 1) % 10)
                    }
                    st.candidates.append(Self.item(c, label: label))
                }
            }

            var status = RimeStatus()
            status.data_size = Int32(MemoryLayout<RimeStatus>.stride - MemoryLayout<Int32>.stride)
            if api.get_status(s, &status) != 0 {
                st.isAscii = status.is_ascii_mode != 0
                _ = api.free_status(&status)
            }
            return st
        }
    }

    // MARK: Config

    /// Sets `key` in the user's `<config>.custom.yaml` patch through Rime's own levers, keeping the
    /// file's other patches. Takes effect at the next deploy.
    @discardableResult
    func customize(_ config: String, _ key: String, int value: Int) -> Bool {
        lock.withLock {
            guard let module = api.find_module("levers"), let getAPI = module.pointee.get_api,
                  let raw = getAPI() else { return false }
            let levers = UnsafeRawPointer(raw).assumingMemoryBound(to: RimeLeversApi.self).pointee
            guard let settings = levers.custom_settings_init(config, "Luma") else { return false }
            defer { levers.custom_settings_destroy(settings) }
            _ = levers.load_settings(settings)
            guard levers.customize_int(settings, key, Int32(value)) != 0 else { return false }
            return levers.save_settings(settings) != 0
        }
    }

    /// An integer from a schema as the last deploy compiled it, e.g. its `menu/page_size`.
    func schemaInt(_ schema: String, _ key: String) -> Int? {
        lock.withLock {
            guard lifecycle == .running else { return nil }
            var config = RimeConfig()
            guard api.schema_open(schema, &config) != 0 else { return nil }
            defer { _ = api.config_close(&config) }
            var value: Int32 = 0
            return api.config_get_int(&config, key, &value) != 0 ? Int(value) : nil
        }
    }

    // MARK: Helpers

    private func cString(_ s: String) -> UnsafePointer<CChar> {
        let ptr = strdup(s)!
        allocatedStrings.append(ptr)
        return UnsafePointer(ptr)
    }

    private func freeAllocatedStrings() {
        for ptr in allocatedStrings { free(ptr) }
        allocatedStrings.removeAll()
    }

    private func utf16Offset(_ p: UnsafePointer<CChar>, _ byteOffset: Int) -> Int {
        let n = min(byteOffset, strlen(p))
        let bytes = UnsafeBufferPointer(start: UnsafeRawPointer(p).assumingMemoryBound(to: UInt8.self), count: n)
        return String(decoding: bytes, as: UTF8.self).utf16.count
    }
}

enum LumaPaths {
    static var shared: String {
        Bundle.main.sharedSupportPath ?? (Bundle.main.bundlePath + "/Contents/SharedSupport")
    }

    /// The user folder, set up (with a starter default.custom.yaml) the first time it's asked for.
    static let user: String = {
        // LUMA_USER_DIR lets tests deploy into a scratch folder instead of the real one.
        let dir = ProcessInfo.processInfo.environment["LUMA_USER_DIR"] ?? (NSHomeDirectory() + "/Library/Luma")
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let custom = dir + "/default.custom.yaml"
        if !fm.fileExists(atPath: custom) {
            let yaml = """
            # Luma 默认配置，可自行修改后在菜单栏选择「重新部署」
            patch:
              schema_list:
                - schema: rime_ice
              menu/page_size: 7

            """
            try? yaml.write(toFile: custom, atomically: true, encoding: .utf8)
        }
        return dir
    }()

    /// Atomically writes `data` to `url` with owner-only (`0o600`) permissions so keys and
    /// typing records are never partially written or readable by other local accounts.
    static func writePrivate(_ data: Data, to url: URL) {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        if rename(tmp.path, url.path) != 0 {
            _ = try? fm.replaceItemAt(url, withItemAt: tmp)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    static func bootRime(logToStderr: Bool) {
        Rime.shared.setup(sharedDir: shared, userDir: user, logToStderr: logToStderr)
    }
}
