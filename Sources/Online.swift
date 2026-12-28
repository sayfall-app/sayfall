import Foundation
import Security

/// Services the user may connect with a key of their own. The addresses are fixed, so a key never goes anywhere else.
enum OnlineService: String, Codable, CaseIterable, Identifiable {
    case openai, deepseek
    var id: String { rawValue }
    var name: String { self == .openai ? "OpenAI" : "DeepSeek" }
    var host: String { self == .openai ? "api.openai.com" : "api.deepseek.com" }
    var chat: URL { URL(string: self == .openai ? "https://api.openai.com/v1/chat/completions" : "https://api.deepseek.com/chat/completions")! }
    /// The names of the service itself, shown as they are. The first one is the default.
    var models: [String] { self == .openai ? ["gpt-6-luna", "gpt-6.2-sol"] : ["deepseek-flash", "deepseek-v4-pro"] }
    /// Audio goes to an address of its own.
    var speech: URL { URL(string: self == .openai ? "https://api.openai.com/v1/audio/transcriptions" : "https://api.deepseek.com/v1/tools/asr")! }
    /// DeepSeek has one model there and takes no name.
    var speechModel: String { self == .openai ? "gpt-transcribe" : "asr" }
    var speechTitle: String { self == .openai ? "OpenAI · " + speechModel : "DeepSeek ASR" }
    var keysPage: URL { URL(string: self == .openai ? "https://platform.openai.com/api-keys" : "https://platform.deepseek.com/api_keys")! }
    var dataPage: URL { URL(string: self == .openai ? "https://developers.openai.com/api/docs/guides/your-data" : "https://cdn.deepseek.com/policies/zh-CN/deepseek-privacy-policy.html")! }
    var regionsPage: URL? { self == .openai ? URL(string: "https://developers.openai.com/api/docs/supported-countries") : nil }
}

struct OnlineModel: Codable, Hashable {
    let service: OnlineService
    let name: String
    init(_ service: OnlineService, _ name: String) { self.service = service; self.name = name }
    /// As saved in the preferences.
    init?(saved: String) {
        guard let at = saved.firstIndex(of: ":"), let service = OnlineService(rawValue: String(saved[..<at])), let name = Self.clean(String(saved[saved.index(after: at)...])) else { return nil }
        self.init(service, name)
    }
    var saved: String { service.rawValue + ":" + name }
    var known: Bool { service.models.contains(name) }
    /// The service once, although some names begin with it.
    var fullTitle: String { name.lowercased().hasPrefix(service.name.lowercased()) ? name : service.name + " · " + name }
    static func clean(_ name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name.count <= 100 && name.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) } ? name : nil
    }
}

/// Where keys are kept. Replaced in tests.
protocol KeyStore {
    func has(_ service: OnlineService) -> Bool
    func read(_ service: OnlineService) -> String?
    func save(_ key: String, _ service: OnlineService) -> Bool
    func remove(_ service: OnlineService) -> Bool
}

/// A file of its own, which only this account can read. It is not encrypted and stays out of backups.
/// The keychain asked again and again, because the app is not signed with a certificate of Apple.
struct KeyFile: KeyStore {
    static let location = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sayfall", isDirectory: true).appendingPathComponent("keys.json")
    /// Reading and changing the file must not mix.
    private static let lock = NSLock()
    var url = location
    /// Removes what builds before 50 left in the keychain. Never reads it.
    var forget: (OnlineService) -> Void = { service in
        DispatchQueue.global(qos: .utility).async {
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: "com.sayfall.app.api-key", kSecAttrAccount: service.host] as CFDictionary)
        }
    }

    private func load() -> [String: String] { (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))) ?? [:] }
    private func write(_ keys: [String: String]) -> Bool {
        let files = FileManager.default
        do {
            if keys.isEmpty {
                if files.fileExists(atPath: url.path) { try files.removeItem(at: url) }
                return true
            }
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Private from the first byte on, and complete before it takes the place of the old one.
            var next = url.deletingLastPathComponent().appendingPathComponent(".keys-\(UUID().uuidString)")
            defer { try? files.removeItem(at: next) }
            guard files.createFile(atPath: next.path, contents: try JSONEncoder().encode(keys), attributes: [.posixPermissions: 0o600]) else { return false }
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try next.setResourceValues(values)
            return rename(next.path, url.path) == 0
        } catch { return false }
    }
    func has(_ service: OnlineService) -> Bool { read(service) != nil }
    func read(_ service: OnlineService) -> String? { Self.lock.withLock { load()[service.rawValue] } }
    func save(_ key: String, _ service: OnlineService) -> Bool { change(service, key) }
    func remove(_ service: OnlineService) -> Bool { change(service, nil) }
    private func change(_ service: OnlineService, _ key: String?) -> Bool {
        let done = Self.lock.withLock {
            var keys = load()
            keys[service.rawValue] = key
            return write(keys)
        }
        if done { forget(service) }
        return done
    }
}

/// Why there is no answer. Never holds text, a key or what the service said.
enum OnlineProblem: String, Error, Equatable {
    case noKey, key, balance, region, model, busy, tooLong, refused, rejected, offline
    /// The request may have arrived, so it may cost something.
    case unclear
    /// An answer came, but it was cut off or its sources cannot be checked.
    case cut, unverified
    /// The text was changed while the service was working on it.
    case changed

    func says(_ service: OnlineService) -> String {
        switch self {
        case .noKey: return L("读不到 %@ 的密钥，请在设置里重新填写。", service.name)
        case .key: return L("%@ 不接受这个密钥，请检查后重新填写。", service.name)
        case .balance: return L("%@ 账号余额不足，或已达到用量上限。", service.name)
        case .region: return L("%@ 拒绝了请求。账号可能没有权限，或当前地区不支持。", service.name)
        case .model: return L("这个模型不能使用，请换一个。")
        case .busy: return L("%@ 现在太忙，请稍后再试。", service.name)
        case .tooLong: return L("文字太长，这个模型一次放不下。")
        case .refused: return L("%@ 没有处理这份内容。", service.name)
        case .rejected: return L("%@ 不接受这个请求。", service.name)
        case .offline: return L("连不上 %@，没有发送。请检查网络。", service.name)
        case .unclear: return L("没有收到回复。文字可能已发送，也可能已收费。")
        case .cut: return L("回复不完整，没有采用。可能已收费。")
        case .unverified: return L("回复里的出处对不上原文，没有采用。可能已收费。")
        case .changed: return L("生成时原文有变化，这次的结果没有采用。")
        }
    }
    /// While a file is transcribed: only why, and what to do.
    func stops(_ service: OnlineService) -> String {
        switch self {
        case .balance: return L("%@ 余额不足，充值后可以继续转录", service.name)
        case .key: return L("%@ 密钥无效，请更换", service.name)
        case .offline: return L("没有网络，连上后可以继续转录")
        case .busy, .unclear, .cut, .unverified: return L("%@ 暂时没有回应，请稍后再试", service.name)
        // The name of the model is fixed here, so it is the account that lacks it.
        case .model: return Self.region.says(service)
        default: return says(service)
        }
    }
    /// During dictation: a few words that others are added to.
    func brief(_ service: OnlineService) -> String {
        switch self {
        case .balance: return L("%@ 余额不足", service.name)
        case .key, .noKey: return L("%@ 密钥无效", service.name)
        case .offline: return L("连不上 %@", service.name)
        case .busy, .unclear, .cut, .unverified: return L("%@ 没有回应", service.name)
        default: return L("%@ 不能使用", service.name)
        }
    }
    /// Stays until the user does something about it.
    var lasts: Bool { [.noKey, .key, .balance, .region, .model].contains(self) }
    var inSettings: Bool { [.noKey, .key, .model].contains(self) }
}

/// One question and one answer. Follows no redirects, tries nothing twice and leaves nothing on the disk.
final class OnlineClient: NSObject, URLSessionTaskDelegate {
    /// Replaced in tests by a server on this Mac.
    static var address: (OnlineService) -> URL = { $0.chat }
    static var patience: TimeInterval = 180
    static var speechAddress: (OnlineService) -> URL = { $0.speech }
    /// For about 30 seconds of audio.
    static var speechPatience: TimeInterval = 30
    private lazy var session: URLSession = {
        let options = URLSessionConfiguration.ephemeral
        options.urlCache = nil
        options.httpCookieStorage = nil
        options.httpShouldSetCookies = false
        options.requestCachePolicy = .reloadIgnoringLocalCacheData
        options.waitsForConnectivity = false
        options.timeoutIntervalForRequest = Self.patience
        options.timeoutIntervalForResource = Self.patience
        return URLSession(configuration: options, delegate: self, delegateQueue: nil)
    }()
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }

    /// The settings that were tested. Any change here needs the quality checks again.
    static func body(_ model: OnlineModel, system: String, user: String) -> Data {
        var body: [String: Any] = ["model": model.name, "stream": false,
                                   "messages": [["role": "system", "content": system], ["role": "user", "content": user]]]
        switch model.service {
        case .openai:
            body["reasoning_effort"] = "medium"
            body["max_completion_tokens"] = 16_000
            body["store"] = false
        case .deepseek:
            body["thinking"] = ["type": "enabled"]
            body["max_tokens"] = 16_000
        }
        return try! JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    /// Answers on the main thread, also after `cancel()` of the task.
    @discardableResult
    func ask(_ model: OnlineModel, key: String, body: Data, done: @escaping (Result<String, OnlineProblem>) -> Void) -> URLSessionTask {
        var request = URLRequest(url: Self.address(model.service))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.httpBody = body
        let task = session.dataTask(with: request) { data, response, error in
            let result = Self.read(data, response as? HTTPURLResponse, error as? URLError)
            DispatchQueue.main.async { done(result) }
        }
        task.resume()
        return task
    }

    /// 16-bit mono at 16 kHz.
    static func wave(_ audio: [Float]) -> Data {
        var data = Data(capacity: 44 + audio.count * 2)
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let size = UInt32(audio.count * 2), rate = UInt32(16_000)
        data.append(contentsOf: "RIFF".utf8); put(size + 36); data.append(contentsOf: "WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(rate); put(rate * 2); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: "data".utf8); put(size)
        audio.map { Int16(max(-1, min(1, $0)) * 32_767).littleEndian }.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
    /// Only the sound and the name of the model. No file name, no dictionary.
    static func form(_ audio: [Float], _ service: OnlineService, _ mark: String) -> Data {
        var body = Data()
        if service == .openai { body.append(contentsOf: "--\(mark)\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\n\(service.speechModel)\r\n".utf8) }
        body.append(contentsOf: "--\(mark)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
        body.append(wave(audio))
        body.append(contentsOf: "\r\n--\(mark)--\r\n".utf8)
        return body
    }
    /// The words of one stretch, empty if there are none. Answers on the main thread, also after `cancel()` of the task.
    @discardableResult
    func hear(_ audio: [Float], _ service: OnlineService, key: String, done: @escaping (Result<String, OnlineProblem>) -> Void) -> URLSessionTask {
        var request = URLRequest(url: Self.speechAddress(service), timeoutInterval: Self.speechPatience)
        let mark = "----" + UUID().uuidString
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=" + mark, forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.httpBody = Self.form(audio, service, mark)
        struct Words: Decodable { let text: String }
        let task = session.dataTask(with: request) { data, response, error in
            let result = Self.body(data, response as? HTTPURLResponse, error as? URLError).flatMap { data -> Result<String, OnlineProblem> in
                guard data.count < 1_000_000, let words = try? JSONDecoder().decode(Words.self, from: data) else { return .failure(.unverified) }
                return .success(words.text)
            }
            DispatchQueue.main.async { done(result) }
        }
        task.resume()
        return task
    }

    private struct Answer: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String?; let refusal: String? }
            let message: Message
            let finish_reason: String?
        }
        let choices: [Choice]
    }
    private struct Failure: Decodable {
        struct Detail: Decodable { let code: String?; let type: String? }
        let error: Detail
    }
    private static func body(_ data: Data?, _ response: HTTPURLResponse?, _ error: URLError?) -> Result<Data, OnlineProblem> {
        guard let response, error == nil else {
            // Only these mean that no connection was made.
            let never: [URLError.Code] = [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff,
                                          .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .appTransportSecurityRequiresSecureConnection]
            return .failure(error.map { never.contains($0.code) } ?? false ? .offline : .unclear)
        }
        let data = data ?? Data()
        guard response.statusCode == 200 else {
            let detail = (try? JSONDecoder().decode(Failure.self, from: data))?.error
            let code = detail?.code ?? "", spent = code.contains("balance") || code.contains("limit_exceeded") && code != "rate_limit_exceeded" || detail?.type == "insufficient_quota" || code == "insufficient_quota"
            switch response.statusCode {
            case _ where code == "context_length_exceeded": return .failure(.tooLong)
            case 401: return .failure(.key)
            case 402: return .failure(.balance)
            case 403: return .failure(.region)
            case 404: return .failure(.model)
            case 400 where code.hasPrefix("model"): return .failure(.model)
            case 413: return .failure(.tooLong)
            case 408: return .failure(.busy)
            case 429: return .failure(spent ? .balance : .busy)
            case 500...: return .failure(.busy)
            default: return .failure(.rejected)
            }
        }
        return .success(data)
    }
    static func read(_ data: Data?, _ response: HTTPURLResponse?, _ error: URLError?) -> Result<String, OnlineProblem> {
        body(data, response, error).flatMap(words)
    }
    private static func words(_ data: Data) -> Result<String, OnlineProblem> {
        guard data.count < 4_000_000, let choice = (try? JSONDecoder().decode(Answer.self, from: data))?.choices.first else { return .failure(.unverified) }
        if choice.message.refusal?.isEmpty == false || choice.finish_reason == "content_filter" { return .failure(.refused) }
        guard choice.finish_reason == "stop" else { return .failure(.cut) }
        guard let text = choice.message.content, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.cut) }
        return .success(text)
    }
}

/// What is recognized. Each has its own choice, so none sends audio because of another.
enum Hearing: String, CaseIterable { case files = "transcribe", dictation, note }

/// Which services have a key, and which model writes summaries. Nothing is chosen until the user does.
final class OnlineSettings: ObservableObject {
    static var makeKeys: () -> KeyStore = { KeyFile() }
    private let defaults: UserDefaults
    let keys: KeyStore
    let client = OnlineClient()
    @Published private(set) var ready = Set<OnlineService>()
    /// nil: summaries are off.
    @Published private(set) var summary: OnlineModel?
    /// What recognizes speech. Without an entry it is a model on this Mac.
    @Published private(set) var services: [Hearing: OnlineService] = [:]
    /// For new files.
    var speech: OnlineService? { services[.files] }
    /// Counts changes of keys, so an agreement given before one is no longer valid.
    @Published private(set) var changes = 0

    enum Trial: Equatable { case running, fine, failed(OnlineProblem) }
    @Published private(set) var trials: [OnlineService: Trial] = [:]
    private var trying: [OnlineService: UUID] = [:]

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
        keys = Self.makeKeys()
        ready = Set(OnlineService.allCases.filter(keys.has))
        summary = defaults.string(forKey: "summaryModel").flatMap(OnlineModel.init(saved:))
        for job in Hearing.allCases { services[job] = defaults.string(forKey: job.rawValue + "Service").flatMap(OnlineService.init(rawValue:)) }
    }
    /// Chosen, and with a key.
    func service(_ job: Hearing) -> OnlineService? { services[job].flatMap { ready.contains($0) ? $0 : nil } }
    var listener: OnlineService? { service(.files) }
    func listen(_ service: OnlineService?, for job: Hearing = .files) {
        if let service, !ready.contains(service) { return }
        services[job] = service
        if let service {
            defaults.set(service.rawValue, forKey: job.rawValue + "Service")
            if !explained(service, for: job) { defaults.set(((defaults.string(forKey: job.rawValue + "Explained") ?? "") + " " + service.rawValue).trimmingCharacters(in: .whitespaces), forKey: job.rawValue + "Explained") }
        } else { defaults.removeObject(forKey: job.rawValue + "Service") }
    }
    /// The user was told once that this audio is sent there.
    func explained(_ service: OnlineService, for job: Hearing = .files) -> Bool { defaults.string(forKey: job.rawValue + "Explained")?.components(separatedBy: " ").contains(service.rawValue) == true }
    /// Chosen, and with a key.
    var writer: OnlineModel? { summary.flatMap { ready.contains($0.service) ? $0 : nil } }
    func choose(_ model: OnlineModel?) {
        if let model, !ready.contains(model.service) { return }
        summary = model
        if let model { defaults.set(model.saved, forKey: "summaryModel") } else { defaults.removeObject(forKey: "summaryModel") }
    }

    static func clean(_ key: String) -> String? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return (8...400).contains(key.count) && key.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) } ? key : nil
    }
    /// Sends nothing and changes no choice.
    func save(_ key: String, _ service: OnlineService) -> Bool {
        guard let key = Self.clean(key), keys.save(key, service) else { return false }
        changes += 1
        forget(service)
        ready.insert(service)
        return true
    }
    func remove(_ service: OnlineService) -> Bool {
        guard keys.remove(service) else { return false }
        changes += 1
        forget(service)
        ready.remove(service)
        if summary?.service == service { choose(nil) }
        for job in Hearing.allCases where services[job] == service { listen(nil, for: job) }
        return true
    }
    private func forget(_ service: OnlineService) { trying[service] = nil; trials[service] = nil }

    /// One fixed sentence, only after the user agreed.
    func test(_ service: OnlineService) {
        guard trials[service] != .running else { return }
        let model = summary.flatMap { $0.service == service ? $0 : nil } ?? OnlineModel(service, service.models[0]), token = UUID()
        trying[service] = token
        trials[service] = .running
        withKey(service) { [weak self] key in
            guard let self, self.trying[service] == token else { return }
            guard let key else { self.trials[service] = .failed(.noKey); return }
            self.client.ask(model, key: key, body: OnlineClient.body(model, system: "只回答“好”。", user: "这是一次连接测试。")) { [weak self] result in
                guard let self, self.trying[service] == token else { return }
                if case .failure(let problem) = result { self.trials[service] = .failed(problem) } else { self.trials[service] = .fine }
            }
        }
    }
    /// Reads a file, so not on the main thread.
    func withKey(_ service: OnlineService, _ done: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [keys] in
            let key = keys.read(service)
            DispatchQueue.main.async { done(key) }
        }
    }
}
