import Foundation

/// What the trial process prints for the app.
struct TrialResult: Codable, Equatable {
    let said: String
    let heard: String
    let seconds: Double

    /// Spoken numbers and punctuation come back in many forms, so only the rough wording counts.
    var close: Bool {
        let a = Self.plain(said), b = Self.plain(heard)
        guard !a.isEmpty, !b.isEmpty else { return false }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var corner = row[0]
            row[0] = i
            for j in 1...b.count {
                let next = min(row[j] + 1, row[j - 1] + 1, corner + (a[i - 1] == b[j - 1] ? 0 : 1))
                corner = row[j]
                row[j] = next
            }
        }
        return Double(row[b.count]) <= Double(max(a.count, b.count)) * 0.4
    }
    private static func plain(_ text: String) -> [Character] { text.lowercased().filter { $0.isLetter || $0.isNumber } }
}

enum TrialProblem: Int32 {
    case raw = 1, format, duplicate, voice, engine, silent, space, storage

    var text: String {
        switch self {
        case .raw: return L("这是原始格式的模型，需要先转换。")
        case .format: return L("这不是 Sayfall 能读取的模型文件。")
        case .duplicate: return L("已经添加过同名的模型。")
        case .voice: return L("无法在这台 Mac 上生成测试语音。")
        case .engine: return L("识别引擎不支持这个模型，或者文件已损坏。")
        case .silent: return L("模型可以载入，但没有识别出文字。")
        case .space: return ModelProblem.space.text
        case .storage: return ModelProblem.storage.text
        }
    }
    /// A converted file of the same model would help.
    var needsConversion: Bool { self == .raw || self == .format }
}

/// Adding a model: look at the file, let it recognize one spoken sentence, then copy it. Runs in a second process,
/// because a file from anywhere may crash the engine. Nothing is copied or changed before the user agrees.
final class ModelTrial: ObservableObject {
    enum Phase: Equatable { case idle, running(URL), passed(URL, TrialResult), failed(URL, TrialProblem), copying(URL) }
    typealias Runner = (URL, String, @escaping (Result<TrialResult, Failure>) -> Void) -> () -> Void
    struct Failure: Error { let problem: TrialProblem }

    @Published private(set) var phase = Phase.idle
    /// Replaced in tests.
    static var runner: Runner = ModelTrial.launch
    private var stop: (() -> Void)?
    private var round = 0

    /// The first bytes decide, not the extension.
    static func format(_ url: URL) -> OwnModel.Format? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        switch (try? file.read(upToCount: 4)).map(Array.init) {
        case Array("GGUF".utf8): return .gguf
        case Array("lmgg".utf8): return .ggml
        default: return nil
        }
    }
    static func target(_ url: URL, _ format: OwnModel.Format) -> OwnModel {
        OwnModel(name: url.deletingPathExtension().lastPathComponent + "." + format.rawValue)
    }
    private static func check(_ url: URL) -> TrialProblem? {
        guard let format = format(url) else {
            return ["safetensors", "pt", "pth", "onnx", "ckpt", "nemo"].contains(url.pathExtension.lowercased()) ? .raw : .format
        }
        return FileManager.default.fileExists(atPath: target(url, format).url.path) ? .duplicate : nil
    }

    func start(_ url: URL, language: String) {
        cancel()
        if let problem = Self.check(url) { phase = .failed(url, problem); return }
        phase = .running(url)
        let round = self.round
        stop = Self.runner(url.resolvingSymlinksInPath(), language) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.round == round else { return }
                self.stop = nil
                switch result {
                case .success(let result): self.phase = .passed(url, result)
                case .failure(let failure): self.phase = .failed(url, failure.problem)
                }
            }
        }
    }
    /// Also closes a finished trial. A copy under way is left to end.
    func cancel() {
        if case .copying = phase { return }
        round += 1
        stop?()
        stop = nil
        phase = .idle
    }
    func add(_ done: @escaping (OwnModel) -> Void) {
        guard case .passed(let url, _) = phase, let format = Self.format(url) else { return }
        phase = .copying(url)
        DispatchQueue.global(qos: .userInitiated).async {
            let model = Self.target(url, format)
            let problem = Self.copy(url.resolvingSymlinksInPath(), to: model)
            DispatchQueue.main.async {
                if let problem { self.phase = .failed(url, problem); return }
                self.phase = .idle
                done(model)
            }
        }
    }
    private static func copy(_ source: URL, to model: OwnModel) -> TrialProblem? {
        let files = FileManager.default, partial = ModelFile.own.appendingPathComponent("added.import")
        do {
            try files.createDirectory(at: OwnModel.folder, withIntermediateDirectories: true)
            try? files.removeItem(at: partial)
            defer { try? files.removeItem(at: partial) }
            // A clone on the same volume, so it takes no extra space there.
            try files.copyItem(at: source, to: partial)
            try files.moveItem(at: partial, to: model.url)
            return nil
        } catch {
            switch (error as? CocoaError)?.code {
            case .fileWriteOutOfSpace?: return .space
            case .fileWriteFileExists?: return .duplicate
            default: return .storage
            }
        }
    }

    // MARK: The second process

    static let argument = "--try-model"
    private static func launch(_ url: URL, _ language: String, _ done: @escaping (Result<TrialResult, Failure>) -> Void) -> () -> Void {
        let process = Process(), output = Pipe()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [argument, url.path, language]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { done(.failure(Failure(problem: .engine))); return {} }
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 180, execute: timeout)
        DispatchQueue.global(qos: .userInitiated).async {
            let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
            process.waitUntilExit()
            timeout.cancel()
            if process.terminationReason == .exit, process.terminationStatus == 0,
               let result = try? JSONDecoder().decode(TrialResult.self, from: data) { done(.success(result)); return }
            // A crash is the engine's, whatever number the signal has.
            let known = process.terminationReason == .exit ? TrialProblem(rawValue: process.terminationStatus - 100) : nil
            done(.failure(Failure(problem: known ?? .engine)))
        }
        return { if process.isRunning { process.terminate() } }
    }
}
