import Foundation

// MARK: - Settings

/// The language models AI assist can ask. DeepSeek is built in; anything that speaks the OpenAI
/// chat-completions format can be added as a custom service.
enum AIProvider: String, CaseIterable, Identifiable {
    case deepseekFlash = "deepseek-flash"
    case deepseekPro = "deepseek-v4-pro"
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .deepseekFlash: return "DeepSeek V4.1 Flash"
        case .deepseekPro: return "DeepSeek V4 Pro"
        case .custom: return L10n.t("prefs.ai.provider.custom", fallback: "自定义（OpenAI 兼容）")
        }
    }

    var isDeepSeek: Bool { self != .custom }

    /// Keys are kept per vendor, so switching between DeepSeek models keeps the same key.
    var keySlot: String { isDeepSeek ? "deepseek" : "custom" }
}

struct AIConfig: Sendable {
    let endpoint: URL
    let model: String
    let key: String
    /// DeepSeek answers in thinking mode unless told otherwise; that costs seconds per answer.
    let disableThinking: Bool
}

enum AISettings {
    /// Sensitive apps (password managers and terminals) excluded from AI Assist by default.
    static let defaultExcludedApps: [String] = [
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "com.mitchellh.ghostty",
        "org.alacritty",
    ]

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "aiAssist") }
        set { UserDefaults.standard.set(newValue, forKey: "aiAssist") }
    }

    /// Send the text before the caret along with the pinyin.
    static var useContext: Bool {
        get { UserDefaults.standard.object(forKey: "aiUseContext") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "aiUseContext") }
    }

    static var excludedApps: [String] {
        get {
            if let list = UserDefaults.standard.stringArray(forKey: "aiExcludedApps") { return list }
            return defaultExcludedApps
        }
        set {
            let unique = Array(NSOrderedSet(array: newValue.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })) as? [String] ?? []
            UserDefaults.standard.set(unique, forKey: "aiExcludedApps")
        }
    }

    static func isExcluded(_ bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return excludedApps.contains(bundleID)
    }

    static func resetExcludedApps() {
        UserDefaults.standard.removeObject(forKey: "aiExcludedApps")
    }

    static var provider: AIProvider {
        get { UserDefaults.standard.string(forKey: "aiProvider").flatMap(AIProvider.init) ?? .deepseekFlash }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "aiProvider") }
    }

    static var customBaseURL: String {
        get { UserDefaults.standard.string(forKey: "aiCustomBaseURL") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aiCustomBaseURL") }
    }

    static var customModel: String {
        get { UserDefaults.standard.string(forKey: "aiCustomModel") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aiCustomModel") }
    }

    // API keys live in a file only this account can read, not the keychain: the app is signed
    // ad hoc, so every update would otherwise bring up a keychain prompt mid-typing.
    private static var keysURL: URL { URL(fileURLWithPath: LumaPaths.user + "/ai_keys.json") }
    private static let keysLock = NSLock()
    private static var keys: [String: String]?

    static func key(for provider: AIProvider) -> String {
        keysLock.withLock {
            if keys == nil {
                keys = (try? Data(contentsOf: keysURL)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
            }
            return keys?[provider.keySlot] ?? ""
        }
    }

    static func setKey(_ key: String, for provider: AIProvider) {
        keysLock.withLock {
            if keys == nil {
                keys = (try? Data(contentsOf: keysURL)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
            }
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            keys?[provider.keySlot] = trimmed.isEmpty ? nil : trimmed
            guard let data = try? JSONEncoder().encode(keys ?? [:]) else { return }
            LumaPaths.writePrivate(data, to: keysURL)
        }
    }

    /// What to ask, or nil while AI assist is off or not set up. Screenshots, probes and
    /// evaluations never reach a model unless LUMA_AI_BASE_URL points them at one.
    static var config: AIConfig? {
        let env = ProcessInfo.processInfo.environment
        if let base = env["LUMA_AI_BASE_URL"] {
            let provider = env["LUMA_AI_PROVIDER"].flatMap(AIProvider.init) ?? .deepseekFlash
            return try? make(provider, baseURL: base, model: env["LUMA_AI_MODEL"] ?? provider.rawValue, key: env["LUMA_AI_KEY"] ?? "")
        }
        let tools = ["--still", "--demo", "--keys", "--eval", "--steady", "--selftest", "--measure"]
        guard enabled, !CommandLine.arguments.contains(where: tools.contains) else { return nil }
        return try? validatedConfig(for: provider)
    }

    /// The configuration for `provider` as currently saved, whether or not AI assist is on.
    static func validatedConfig(for provider: AIProvider, key: String? = nil) throws -> AIConfig {
        let key = key ?? self.key(for: provider)
        if provider.isDeepSeek {
            return try make(provider, baseURL: "https://api.deepseek.com", model: provider.rawValue, key: key)
        }
        return try make(provider, baseURL: customBaseURL, model: customModel, key: key)
    }

    private static func isLoopback(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }

    private static func make(_ provider: AIProvider, baseURL: String, model: String, key: String) throws -> AIConfig {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if !base.isEmpty && !base.hasSuffix("/chat/completions") { base += "/chat/completions" }
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !model.isEmpty, let url = URL(string: base), let scheme = url.scheme?.lowercased() else {
            throw AIError.notConfigured
        }
        if scheme == "http" {
            guard isLoopback(url.host) else { throw AIError.insecureEndpoint }
        } else if scheme != "https" {
            throw AIError.notConfigured
        }
        return AIConfig(endpoint: url, model: model, key: key, disableThinking: provider.isDeepSeek)
    }
}

// MARK: - Client

enum AIError: LocalizedError {
    case notConfigured, insecureEndpoint, http(Int, String), badReply

    var errorDescription: String? {
        switch self {
        case .notConfigured: return L10n.t("ai.err.not_configured", fallback: "请先填写 API Key 和模型")
        case .insecureEndpoint: return L10n.t("ai.err.insecure", fallback: "远程接口必须使用 HTTPS（仅本机地址允许 HTTP）")
        case .http(let code, let message):
            let head = L10n.f("ai.err.http", fallback: "服务返回 HTTP %d", code)
            return message.isEmpty ? head : "\(head)\n\(message)"
        case .badReply: return L10n.t("ai.err.bad_reply", fallback: "没有读懂模型的回复")
        }
    }
}

enum AIClient {
    private static let instructions = """
    你是中文拼音输入法里的选词助手。用户正在用全拼输入，拼音可能有错字母、漏字母，也可能是首字母缩写（如 yyds）。\
    请推测用户最可能想打出的中文词语或短句，特别留意网络流行语、专业术语、产品名和人名。
    规则：
    - 每个结果都要对应整段拼音，不多不少；不要把上文里的字放进结果。
    - 给了上文时，选和上文最连贯的写法。
    - 按可能性从高到低排列，最多 3 个，互不相同；读音相近、拿不准时多给几个。
    - 本地候选只供参考，可能是错的；用户以前选过的词更可能是对的，但要看是否符合上文。
    - sure：上文和拼音足以确定第一个结果时为 true，否则为 false。
    - 只输出 json，格式为 {"candidates": ["…"], "sure": false}
    示例：
    拼音：yyds → {"candidates": ["永远的神"], "sure": true}
    上文：这个方案理论上可行，但还缺少 拼音：shijian → {"candidates": ["实践", "时间"], "sure": true}
    上文：我明天 拼音：qu → {"candidates": ["去", "取"], "sure": false}
    """

    /// Extracts raw JSON from a model reply, tolerating optional Markdown code fences.
    private static func cleanJSON(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            if let nl = s.firstIndex(of: "\n") {
                s = String(s[s.index(after: nl)...])
            }
            if let close = s.range(of: "```", options: .backwards) {
                s = String(s[..<close.lowerBound])
            }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    /// Asks the model for up to three readings of `pinyin`, most likely first, in light of the
    /// text before it when there is some.
    static func complete(pinyin: String, hints: [String], picked: String? = nil, context: String? = nil,
                         config: AIConfig) async throws -> AIAnswer {
        var request = URLRequest(url: config.endpoint, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.key)", forHTTPHeaderField: "Authorization")
        var body: [String: Any] = [
            "model": config.model,
            "messages": [
                ["role": "system", "content": instructions],
                ["role": "user", "content": (context.map { "上文：\($0)\n" } ?? "")
                    + "拼音：\(pinyin)\n本地候选：\(hints.isEmpty ? "无" : hints.joined(separator: "、"))"
                    + (picked.map { "\n用户以前选过：\($0)" } ?? "")],
            ],
            "temperature": 0.2,
            "max_tokens": 120,
            "response_format": ["type": "json_object"],
            "stream": false,
        ]
        if config.disableThinking { body["thinking"] = ["type": "disabled"] }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            struct Failure: Decodable { struct Detail: Decodable { let message: String? }; let error: Detail? }
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error?.message ?? ""
            throw AIError.http(status, message)
        }

        struct Reply: Decodable {
            struct Choice: Decodable { struct Message: Decodable { let content: String? }; let message: Message }
            let choices: [Choice]
        }
        struct Answer: Decodable { let candidates: [String]; let sure: Bool? }
        guard let rawContent = try JSONDecoder().decode(Reply.self, from: data).choices.first?.message.content,
              let answer = try? JSONDecoder().decode(Answer.self, from: Data(cleanJSON(rawContent).utf8)) else {
            throw AIError.badReply
        }
        var seen = Set<String>()
        let texts = answer.candidates
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 24 && !$0.contains("\n") && seen.insert($0).inserted }
        return AIAnswer(texts: Array(texts.prefix(3)), sure: answer.sure ?? false, context: context)
    }
}

/// The model's readings of some pinyin, most likely first.
struct AIAnswer: Sendable {
    let texts: [String]
    /// The model judged the text before the pinyin enough to settle on the first reading.
    let sure: Bool
    /// The text before the pinyin that the model was shown.
    let context: String?
}

// MARK: - Assist

/// Answers for the pinyin being typed. Recent answers are kept in memory, by pinyin and the end
/// of the text before it, so backspacing and retyping never asks twice.
@MainActor
final class AIAssist {
    static let shared = AIAssist()

    private var answers: [String: AIAnswer] = [:]
    private var order: [String] = []
    private var lastContact = Date.distantPast

    /// Opens the connection to the model's server as typing begins, so the first question doesn't
    /// also pay for the handshake. An empty HEAD: nothing typed is sent, and no key.
    func warmUp() {
        guard Date().timeIntervalSince(lastContact) > 60, let config = AISettings.config else { return }
        lastContact = Date()
        var request = URLRequest(url: config.endpoint, timeoutInterval: 5)
        request.httpMethod = "HEAD"
        URLSession.shared.dataTask(with: request).resume()
    }

    func cached(_ pinyin: String, context: String?) -> AIAnswer? { answers[Self.key(pinyin, context)] }

    func suggest(_ pinyin: String, hints: [String], picked: String?, context: String?) async throws -> AIAnswer {
        guard let config = AISettings.config else { throw AIError.notConfigured }
        lastContact = Date()
        let answer = try await AIClient.complete(pinyin: pinyin, hints: hints, picked: picked, context: context, config: config)
        let key = Self.key(pinyin, context)
        answers[key] = answer
        order.append(key)
        if order.count > 300 { answers[order.removeFirst()] = nil }
        return answer
    }

    private static func key(_ pinyin: String, _ context: String?) -> String {
        pinyin + "\u{1f}" + (context?.suffix(16) ?? "")
    }
}

/// AI candidates the user picked, by the pinyin they were typed with. A remembered word comes up
/// first, straight away and without asking the model; picking something else instead wears it
/// down until it's forgotten.
@MainActor
final class AIMemory {
    static let shared = AIMemory()
    static let didChangeNotification = Notification.Name("LumaAIMemoryDidChange")

    private static let ceiling = 5
    private var url: URL { URL(fileURLWithPath: LumaPaths.user + "/ai_memory.json") }
    private lazy var words: [String: [String: Int]] =
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: [String: Int]].self, from: $0) } ?? [:]

    var count: Int { words.values.reduce(0) { $0 + $1.count } }

    func lookup(_ pinyin: String) -> String? {
        words[pinyin]?.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key
    }

    func remember(_ pinyin: String, _ text: String) {
        words[pinyin, default: [:]][text] = min((words[pinyin]?[text] ?? 0) + 1, Self.ceiling)
        save()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    func wearDown(_ pinyin: String, _ text: String) {
        guard let score = words[pinyin]?[text] else { return }
        words[pinyin]?[text] = score > 1 ? score - 1 : nil
        if words[pinyin]?.isEmpty == true { words[pinyin] = nil }
        save()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    func clear() {
        words = [:]
        save()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(words) else { return }
        LumaPaths.writePrivate(data, to: url)
    }
}
