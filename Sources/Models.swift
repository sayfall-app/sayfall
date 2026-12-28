import Foundation

struct DictationError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// One place that offers a model file. Every source has the same bytes.
struct ModelSource: Equatable {
    let host: String
    let repository: String
    let revision: String
    let name: String
    private var root: String { "https://\(host)/" + (host == ModelFile.modelScope ? "models/" : "") + repository }
    var page: URL { URL(string: root)! }
    var download: URL { URL(string: "\(root)/resolve/\(revision)/\(name)")! }
}

/// Every model the app can use. Downloads are pinned to one revision and checked against the hash.
enum ModelFile: String, CaseIterable {
    case qwen, whisper, polish

    /// Shared with other apps on this Mac. Read only: never written, moved or deleted here.
    /// ~/Models unless SAYFALL_MODELS or the "sharedModels" default names another folder.
    static var shared = URL(fileURLWithPath: ((ProcessInfo.processInfo.environment["SAYFALL_MODELS"]
        ?? UserDefaults.standard.string(forKey: "sharedModels") ?? "~/Models") as NSString).expandingTildeInPath, isDirectory: true)
    /// Files this app downloaded or imported.
    static var own = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sayfall/Models")
    static let huggingFace = "huggingface.co", modelScope = "modelscope.cn"
    /// Hugging Face is usually out of reach in mainland China. Only the region set in System Settings is read, never the location.
    static var mainland = Locale.current.region == .chinaMainland
    /// Both hosts, the one to try first in front.
    static var hosts: String { (mainland ? [modelScope, huggingFace] : [huggingFace, modelScope]).joined(separator: " / ") }

    var title: String {
        switch self {
        case .qwen: return "Qwen3-ASR 0.6B"
        case .whisper: return "Whisper Large v3 Turbo"
        case .polish: return "Qwen3.5-2B"
        }
    }
    private var folder: String {
        switch self {
        case .qwen: return "ASR/Qwen3-ASR"
        case .whisper: return "ASR/Whisper"
        case .polish: return "LLM/Qwen3.5-2B"
        }
    }
    var name: String {
        switch self {
        case .qwen: return "Qwen3-ASR-0.6B-Q8_0.gguf"
        case .whisper: return "ggml-large-v3-turbo-q5_0.bin"
        case .polish: return "Qwen3.5-2B-Q4_K_M.gguf"
        }
    }
    /// Small stand-ins for tests.
    static var samples = [ModelFile: (size: Int64, sha256: String)]()
    var size: Int64 {
        if let sample = Self.samples[self] { return sample.size }
        switch self {
        case .qwen: return 850_423_456
        case .whisper: return 574_041_195
        case .polish: return 1_280_835_840
        }
    }
    var sha256: String {
        if let sample = Self.samples[self] { return sample.sha256 }
        switch self {
        case .qwen: return "f081b2d5e23bd669d92cc331d722a8a0681943b8e6f34b48996fd5c319b5acd8"
        case .whisper: return "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2"
        case .polish: return "aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223"
        }
    }
    var license: String { self == .whisper ? "MIT" : "Apache 2.0" }
    /// In the order to try. On ModelScope the speech models are unchanged copies in the accounts of other people, who
    /// may delete them, so there are two of each. The hash decides whether a file is accepted, never the account.
    var sources: [ModelSource] {
        let hugging: (String, String), scope: [(String, String)]
        switch self {
        case .qwen:
            hugging = ("handy-computer/Qwen3-ASR-0.6B-gguf", "7e7c69a577fa2725dfedbe34b5e999336e30a19b")
            scope = [("ardsfsw/qwen3-asr-0.6b-q8", "3a6fb8303aa302e64c6c7d78dd7cee88e8725dbc"),
                     ("aawdawd/Qwen3-ASR-0.6B-gguf", "2d7d385ea3ec476db0f8c2590ef5be309c7c16b8")]
        case .whisper:
            hugging = ("ggerganov/whisper.cpp", "5359861c739e955e79d9a303bcbc70fb988958b1")
            scope = [("viggocx/whisper.cpp", "4793de03c4717891b57b933711203498b13f5110"),
                     ("iceCream2025/whisper.cpp", "52d9452b318d8aa5ea7a8def34b6df7e7fa283a1")]
        case .polish:
            hugging = ("unsloth/Qwen3.5-2B-GGUF", "f6d5376be1edb4d416d56da11e5397a961aca8ae")
            scope = [("unsloth/Qwen3.5-2B-GGUF", "90057e31161eb95cc0bc1413c4f53b44de9b49c8")]
        }
        let first = [ModelSource(host: Self.huggingFace, repository: hugging.0, revision: hugging.1, name: name)]
        let copies = scope.map { ModelSource(host: Self.modelScope, repository: $0.0, revision: $0.1, name: name) }
        return Self.mainland ? copies + first : first + copies
    }

    var sharedURL: URL { Self.shared.appendingPathComponent(folder).appendingPathComponent(name) }
    var ownURL: URL { Self.own.appendingPathComponent(name) }
    /// A shared file wins, so nothing is downloaded twice.
    var installed: URL? { [sharedURL, ownURL].first(where: complete) }
    private func complete(_ url: URL) -> Bool {
        let file = url.resolvingSymlinksInPath()
        return FileManager.default.isReadableFile(atPath: file.path)
            && (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) == size
    }
}

/// A speech model the user added. The copy in this folder is the only record of it, and its name is the file name.
struct OwnModel: Hashable {
    enum Format: String { case ggml = "bin", gguf }
    let name: String

    static var folder: URL { ModelFile.own.appendingPathComponent("Added", isDirectory: true) }
    static var all: [OwnModel] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.filter { !$0.hasPrefix(".") && Format(rawValue: ($0 as NSString).pathExtension) != nil }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map(OwnModel.init)
    }
    var url: URL { Self.folder.appendingPathComponent(name) }
    var title: String { (name as NSString).deletingPathExtension }
    var format: Format { Format(rawValue: (name as NSString).pathExtension) ?? .gguf }
    var size: Int64 { ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0 }
}

enum SpeechModel: Hashable {
    case whisper, qwen, own(OwnModel)

    static let builtIn = [SpeechModel.whisper, .qwen]
    static var all: [SpeechModel] { builtIn + OwnModel.all.map(own) }
    /// As saved in the preferences.
    init?(rawValue: String) {
        switch rawValue {
        case "whisper": self = .whisper
        case "qwen": self = .qwen
        case let value where value.hasPrefix("own:") && !value.contains("/"): self = .own(OwnModel(name: String(value.dropFirst(4))))
        default: return nil
        }
    }
    var rawValue: String {
        switch self {
        case .whisper: return "whisper"
        case .qwen: return "qwen"
        case .own(let model): return "own:" + model.name
        }
    }
    /// Only the two models the app offers for download.
    var file: ModelFile? {
        switch self {
        case .whisper: return .whisper
        case .qwen: return .qwen
        case .own: return nil
        }
    }
    var title: String { if case .own(let model) = self { return model.title } else { return file!.title } }
    var url: URL { if case .own(let model) = self { return model.url } else { return file!.installed ?? file!.ownURL } }
    var available: Bool { if case .own(let model) = self { return model.size > 0 } else { return file!.installed != nil } }
    /// whisper.cpp in this process, and the only one that takes a language. Everything else runs in the worker.
    var usesWhisper: Bool { if case .own(let model) = self { return model.format == .ggml } else { return self == .whisper } }
}

// A private local child process keeps its model loaded between utterances.
// The two engines use different versions of ggml and cannot share its state.
final class ModelPipe {
    // The top bit of the response length marks text from a decode that stopped early.
    struct Reply {
        let text: String
        let incomplete: Bool
    }
    private static let incompleteFlag: UInt32 = 0x8000_0000

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let failure: DictationError
    /// The last request used up its time. Asking again would only take as long again.
    private(set) var timedOut = false

    init(worker: String, model: URL, message: String) throws {
        failure = DictationError(message)
        guard let app = Bundle.main.executableURL else { throw failure }
        process.executableURL = app.deletingLastPathComponent().appendingPathComponent(worker)
        process.arguments = [model.path]
        process.standardInput = input
        process.standardOutput = output
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        // Foundation errors describe pipes and files, which mean nothing in the HUD.
        do { try process.run() } catch { throw failure }
    }

    /// From any thread. The request under way fails at once.
    func stop() { if process.isRunning { process.terminate() } }

    deinit {
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
    }

    private func receive(_ length: Int) throws -> Data {
        var data = Data()
        while data.count < length {
            guard let part = try output.fileHandleForReading.read(upToCount: length - data.count),
                  !part.isEmpty else { throw failure }
            data.append(part)
        }
        return data
    }

    func request(_ body: Data, units: Int, seconds: Double) throws -> Reply {
        let start = ProcessInfo.processInfo.systemUptime
        timedOut = false
        do { return try exchange(body, units: units, seconds: seconds) }
        catch {
            timedOut = ProcessInfo.processInfo.systemUptime - start >= seconds
            throw failure
        }
    }

    private func exchange(_ body: Data, units: Int, seconds: Double) throws -> Reply {
        guard process.isRunning else { throw failure }
        let timeout = DispatchWorkItem { [weak process] in
            if let process, process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: timeout)
        defer { timeout.cancel() }
        try input.fileHandleForWriting.write(contentsOf: withUnsafeBytes(of: UInt32(units)) { Data($0) })
        try input.fileHandleForWriting.write(contentsOf: body)
        let header = try receive(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        let length = header & ~Self.incompleteFlag
        guard length <= 1_048_576, let text = try String(data: receive(Int(length)), encoding: .utf8) else { throw failure }
        return Reply(text: text, incomplete: header & Self.incompleteFlag != 0)
    }
}

/// Keeps one worker with its model. If it is gone or fails, the same audio goes to a new one, once.
/// The system may have ended it long ago, and the user should not have to say everything again.
final class QwenSession {
    private let model: URL
    private let message: String
    private let retries: Bool
    private let worker: String
    // Set on the queue that recognizes, read by `stop` from another one.
    private let lock = NSLock()
    private var current: ModelPipe?
    private var pipe: ModelPipe? {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    init(_ model: URL, message: String, retries: Bool = true, worker: String = "QwenWorker") {
        self.model = model
        self.message = message
        self.retries = retries
        self.worker = worker
    }

    /// Ends the request under way. The next one starts a new worker.
    func stop() { pipe?.stop() }

    /// `retries` for this request only. A transcription and a dictation share the session, whichever came first.
    func run(_ audio: [Float], seconds: Double? = nil, retries: Bool? = nil) throws -> ModelPipe.Reply {
        let again = retries ?? self.retries
        let body = audio.withUnsafeBytes { Data($0) }
        let limit = seconds ?? max(120, Double(audio.count) / 16_000)
        func attempt() throws -> ModelPipe.Reply {
            let current = try pipe ?? ModelPipe(worker: worker, model: model, message: message)
            pipe = current
            return try current.request(body, units: audio.count, seconds: limit)
        }
        do { return try attempt() }
        catch {
            let slow = pipe?.timedOut ?? false
            pipe = nil
            guard again, !slow, FileManager.default.fileExists(atPath: model.path) else { throw error }
        }
        do { return try attempt() }
        catch {
            pipe = nil
            throw error
        }
    }
}
