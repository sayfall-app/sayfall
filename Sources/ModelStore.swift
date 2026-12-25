import CryptoKit
import Foundation

enum ModelProblem: Equatable {
    case offline, interrupted, server(Int), checksum, space, storage, wrongFile
    var text: String {
        switch self {
        case .offline: return L("连不上 %@，已下载的部分会保留。", ModelFile.hosts)
        case .interrupted: return L("下载中断，已下载的部分会保留。")
        case .server(let code): return L("下载服务器返回错误 %@，请稍后再试。", String(code))
        case .checksum: return L("校验没有通过，下载的文件已删除，请重新下载。")
        case .space: return L("磁盘空间不足，请先腾出空间。")
        case .storage: return L("无法写入应用数据文件夹。")
        case .wrongFile: return L("所选文件不是需要的版本，没有导入。")
        }
    }
}

enum ModelState: Equatable {
    case missing(ModelProblem?), partial(Int64, ModelProblem?), loading(Int64), checking, ready
    var busy: Bool {
        switch self {
        case .loading, .checking: return true
        default: return false
        }
    }
}

/// Downloads, imports and removes files in the app's own model folder. The only network access in the app,
/// and only after the user asks for a download. Published values change on the main thread.
final class ModelStore: ObservableObject {
    @Published var states: [ModelFile: ModelState] = [:]
    @Published private var used = [ModelFile: ModelSource]()
    @Published private(set) var added = OwnModel.all
    var onReady: ((ModelFile) -> Void)?
    var onRemove: ((ModelFile) -> Void)?
    private var downloads = [ModelFile: ModelDownload]()

    init() { refresh() }
    func state(_ file: ModelFile) -> ModelState { states[file] ?? .missing(nil) }
    /// The source of the running download, otherwise the one a download starts with.
    func source(_ file: ModelFile) -> ModelSource { used[file] ?? file.sources[0] }

    /// Files can also appear or vanish outside the app.
    func refresh() {
        if added != OwnModel.all { added = OwnModel.all }
        for file in ModelFile.allCases where !state(file).busy {
            var problem: ModelProblem?
            switch state(file) {
            case .missing(let last), .partial(_, let last): problem = last
            default: break
            }
            set(file, Self.rest(file, problem))
        }
    }

    private static func rest(_ file: ModelFile, _ problem: ModelProblem?) -> ModelState {
        if file.installed != nil { return .ready }
        let bytes = ModelDownload.length(ModelDownload.part(file))
        return bytes > 0 ? .partial(bytes, problem) : .missing(problem)
    }
    private func set(_ file: ModelFile, _ state: ModelState) { if states[file] != state { states[file] = state } }

    func download(_ file: ModelFile) {
        guard !state(file).busy, file.installed == nil else { refresh(); return }
        let job = ModelDownload(file) { [weak self] event in
            DispatchQueue.main.async { self?.handle(file, event) }
        }
        downloads[file] = job
        set(file, .loading(ModelDownload.length(ModelDownload.part(file))))
        job.start()
    }
    /// Keeps the received part, so a later download continues from there.
    func cancel(_ file: ModelFile) { downloads[file]?.cancel() }

    private func handle(_ file: ModelFile, _ event: ModelDownload.Event) {
        switch event {
        case .source(let source, let bytes):
            used[file] = source
            set(file, .loading(bytes))
        case .progress(let bytes): if case .loading = state(file) { set(file, .loading(bytes)) }
        case .checking: set(file, .checking)
        case .finished(let problem): finish(file, problem)
        }
    }
    private func finish(_ file: ModelFile, _ problem: ModelProblem?) {
        downloads[file] = nil
        used[file] = nil
        set(file, Self.rest(file, problem))
        if state(file) == .ready { onReady?(file) }
    }

    /// Copy a file the user already has. The original stays where it is.
    func adopt(_ file: ModelFile, from source: URL) {
        guard !state(file).busy else { return }
        set(file, .checking)
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = ModelDownload.adopt(file, from: source)
            DispatchQueue.main.async { self.finish(file, problem) }
        }
    }

    /// Only the copy in the app's folder. The file the user picked stays.
    func remove(_ model: OwnModel) {
        try? FileManager.default.removeItem(at: model.url)
        added = OwnModel.all
    }

    func removable(_ file: ModelFile) -> Bool {
        !state(file).busy && [file.ownURL, ModelDownload.part(file)].contains { FileManager.default.fileExists(atPath: $0.path) }
    }
    func remove(_ file: ModelFile) {
        guard removable(file) else { return }
        for url in [file.ownURL, ModelDownload.part(file)] { try? FileManager.default.removeItem(at: url) }
        set(file, Self.rest(file, nil))
        onRemove?(file)
    }
}

/// One download. When a source fails, the next one continues where it stopped: all have the same bytes, and the
/// check at the end covers the whole file. Everything after start() runs on a private serial queue.
final class ModelDownload: NSObject, URLSessionDataDelegate {
    enum Event { case source(ModelSource, Int64), progress(Int64), checking, finished(ModelProblem?) }
    /// Replaced in tests.
    static var configuration: () -> URLSessionConfiguration = {
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 15
        return options
    }
    static var sources: (ModelFile) -> [ModelSource] = { $0.sources }
    private let file: ModelFile
    private let report: (Event) -> Void
    private let queue = OperationQueue()
    private var task: URLSessionDataTask?
    private var handle: FileHandle?
    private var received: Int64 = 0
    private var problem: ModelProblem?
    private var reported = 0.0
    private var remaining: [ModelSource]
    private var host = ""

    init(_ file: ModelFile, report: @escaping (Event) -> Void) {
        self.file = file
        self.report = report
        remaining = Self.sources(file)
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
    }

    static func part(_ file: ModelFile) -> URL { ModelFile.own.appendingPathComponent(file.name + ".part") }
    static func length(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
    }
    static func matches(_ url: URL, _ file: ModelFile) -> Bool {
        guard length(url) == file.size, let input = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? input.close() }
        var hash = SHA256()
        do {
            while try autoreleasepool(invoking: {
                guard let data = try input.read(upToCount: 4 << 20), !data.isEmpty else { return false }
                hash.update(data: data)
                return true
            }) {}
        } catch { return false }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == file.sha256
    }
    private static func install(_ url: URL, _ file: ModelFile) throws {
        try? FileManager.default.removeItem(at: file.ownURL)
        try FileManager.default.moveItem(at: url, to: file.ownURL)
    }

    static func adopt(_ file: ModelFile, from source: URL) -> ModelProblem? {
        let source = source.resolvingSymlinksInPath()
        guard length(source) == file.size else { return .wrongFile }
        let copy = ModelFile.own.appendingPathComponent(file.name + ".import")
        do {
            try FileManager.default.createDirectory(at: ModelFile.own, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: copy)
            defer { try? FileManager.default.removeItem(at: copy) }
            // A clone on the same volume, so it takes no extra space there.
            try FileManager.default.copyItem(at: source, to: copy)
            guard matches(copy, file) else { return .wrongFile }
            try install(copy, file)
            try? FileManager.default.removeItem(at: part(file))
            return nil
        } catch { return (error as? CocoaError)?.code == .fileWriteOutOfSpace ? .space : .storage }
    }

    func start() { queue.addOperation { self.begin() } }
    func cancel() { queue.addOperation { self.task?.cancel() } }

    /// The next source may help when the server, the connection or the file was at fault, but not against a full disk.
    private func fail(_ problem: ModelProblem) {
        close()
        // A copy on the same server is no help when the server itself is out of reach.
        if problem == .offline { remaining.removeAll { $0.host == host } }
        guard !remaining.isEmpty, problem != .space, problem != .storage else { report(.finished(problem)); return }
        self.problem = nil
        begin()
    }

    private func begin() {
        let part = Self.part(file)
        do {
            try FileManager.default.createDirectory(at: ModelFile.own, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: part.path) {
                guard FileManager.default.createFile(atPath: part.path, contents: nil) else { report(.finished(.storage)); return }
            }
            let output = try FileHandle(forWritingTo: part)
            handle = output
            received = Int64(try output.seekToEnd())
            if received > file.size { try restart() }
        } catch { report(.finished(.storage)); return }
        if received == file.size { verify(); return }
        let free = try? ModelFile.own.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        if let free, free < file.size - received + 200_000_000 { close(); report(.finished(.space)); return }
        let source = remaining.removeFirst()
        host = source.host
        report(.source(source, received))
        var request = URLRequest(url: source.download)
        // Compressed transfer would break byte ranges.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if received > 0 { request.setValue("bytes=\(received)-", forHTTPHeaderField: "Range") }
        let session = URLSession(configuration: Self.configuration(), delegate: self, delegateQueue: queue)
        let task = session.dataTask(with: request)
        self.task = task
        task.resume()
        session.finishTasksAndInvalidate()
    }
    private func restart() throws {
        try handle?.truncate(atOffset: 0)
        received = 0
    }
    private func close() {
        try? handle?.close()
        handle = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard request.url?.scheme == "https" else {
            problem = .interrupted
            completionHandler(nil)
            task.cancel()
            return
        }
        var next = request
        for field in ["Range", "Accept-Encoding"] {
            next.setValue(task.originalRequest?.value(forHTTPHeaderField: field), forHTTPHeaderField: field)
        }
        completionHandler(next)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        do {
            switch status {
            // The whole file, whatever was asked for. A login page of a public network has another length.
            case 200 where response.expectedContentLength == file.size: try restart()
            case 200: problem = .interrupted
            case 206 where http?.value(forHTTPHeaderField: "Content-Range") == "bytes \(received)-\(file.size - 1)/\(file.size)": break
            case 206, 416:
                try restart()
                problem = .interrupted
            default: problem = .server(status)
            }
        } catch { problem = .storage }
        completionHandler(problem == nil ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard problem == nil else { return }
        received += Int64(data.count)
        do {
            if received > file.size { // Not the file that was asked for.
                try restart()
                problem = .checksum
            } else { try handle?.write(contentsOf: data) }
        } catch { problem = (error as? CocoaError)?.code == .fileWriteOutOfSpace ? .space : .storage }
        if problem != nil { dataTask.cancel(); return }
        let now = ProcessInfo.processInfo.systemUptime
        if now - reported > 0.2 {
            reported = now
            report(.progress(received))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        self.task = nil
        if problem == nil, error == nil, received == file.size { verify(); return }
        let code = (error as? URLError)?.code
        if problem == nil {
            // The user cancelled, or this Mac has no network at all: another source would not help.
            if code == .cancelled || code == .notConnectedToInternet {
                close()
                report(.finished(code == .cancelled ? nil : .offline))
                return
            }
            let offline: [URLError.Code] = [.cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut, .secureConnectionFailed]
            problem = code.map(offline.contains) == true ? .offline : .interrupted
        }
        fail(problem ?? .interrupted)
    }

    private func verify() {
        close()
        report(.checking)
        let part = Self.part(file)
        guard Self.matches(part, file) else {
            try? FileManager.default.removeItem(at: part)
            fail(.checksum)
            return
        }
        do { try Self.install(part, file); report(.finished(nil)) } catch { report(.finished(.storage)) }
    }
}
