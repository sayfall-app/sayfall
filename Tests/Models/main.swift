import CryptoKit
import Foundation

// The production downloader against scripted responses. No network, and only temporary folders.
var checks = 0
func expect(_ ok: Bool, line: UInt = #line) {
    precondition(ok, "Model check failed at line \(line)")
    checks += 1
}
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("sayfall-download-\(getpid())")
defer { try? fm.removeItem(at: root) }
ModelFile.shared = root.appendingPathComponent("shared")
ModelFile.own = root.appendingPathComponent("own")

// Real values are pinned and complete. The region only decides which source comes first.
for file in ModelFile.allCases {
    ModelFile.mainland = true
    let mainland = file.sources
    ModelFile.mainland = false
    let copies = file == .polish ? 1 : 2
    expect(mainland.map(\.host) == Array(repeating: ModelFile.modelScope, count: copies) + [ModelFile.huggingFace])
    expect(file.sources == [mainland.last!] + mainland.dropLast() && Set(mainland.map(\.repository)).count >= copies)
    expect(file.sha256.count == 64 && file.size > 500_000_000)
    for source in file.sources {
        expect(source.download.scheme == "https" && source.download.host == source.host && source.download.lastPathComponent == file.name)
        expect(source.revision.count == 40 && source.revision.allSatisfy(\.isHexDigit) && source.download.path.contains(source.revision))
    }
}

let content = Data((0..<900_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) })
let digest = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
for file in ModelFile.allCases { ModelFile.samples[file] = (Int64(content.count), digest) }

final class Server: URLProtocol {
    enum Mode { case normal, ignoreRange, wrongRange, drop(Int), stall(Int), page, status(Int), damaged, long, offline, blocked, redirect(String) }
    static var mode = Mode.normal
    static var modes = [String: Mode]() // By host, before the common one.
    static var hosts = [String]()
    static var gone = Set<String>() // Deleted repositories.
    static var ranges = [String?]()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let host = request.url?.host ?? ""
        let path = request.url?.path ?? ""
        let mode = Self.gone.contains(where: path.contains) ? Mode.status(404) : Self.modes[host] ?? Self.mode
        Self.hosts.append(host)
        let range = request.value(forHTTPHeaderField: "Range")
        var start = range.flatMap { Int($0.dropFirst(6).dropLast()) } ?? 0
        func reply(_ status: Int, _ length: Int, _ fields: [String: String] = [:]) {
            let all = fields.merging(["Content-Length": String(length)]) { a, _ in a }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: all)!,
                                cacheStoragePolicy: .notAllowed)
        }
        func fail(_ code: URLError.Code) { client?.urlProtocol(self, didFailWithError: URLError(code)) }
        if case .redirect(let target) = mode, host == ModelFile.huggingFace {
            var next = URLRequest(url: URL(string: target)!)
            next.setValue(nil, forHTTPHeaderField: "Range")
            let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": target])!
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            return
        }
        Self.ranges.append(range)
        var body = content
        switch mode {
        case .offline: fail(.notConnectedToInternet); return
        case .blocked: fail(.timedOut); return
        case .status(let code): reply(code, 0); client?.urlProtocolDidFinishLoading(self); return
        case .page:
            reply(200, 11)
            client?.urlProtocol(self, didLoad: Data("please sign".utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        case .ignoreRange: start = 0
        case .damaged: body[10] ^= 1
        case .long: body.append(1)
        default: break
        }
        if start > 0 {
            var shown = start
            if case .wrongRange = mode { shown -= 1 }
            reply(206, content.count - start, ["Content-Range": "bytes \(shown)-\(content.count - 1)/\(content.count)"])
        } else { reply(200, content.count) }
        var rest = body.dropFirst(start)
        if case .drop(let count) = mode { rest = rest.prefix(count) }
        if case .stall(let count) = mode { rest = rest.prefix(count) }
        while !rest.isEmpty {
            client?.urlProtocol(self, didLoad: Data(rest.prefix(100_000)))
            rest = rest.dropFirst(100_000)
        }
        switch mode {
        case .stall: break
        case .drop:
            Thread.sleep(forTimeInterval: 0.2) // An error right away also discards data still in the session's buffer.
            fail(.networkConnectionLost)
        default: client?.urlProtocolDidFinishLoading(self)
        }
    }
}
ModelDownload.configuration = {
    let options = URLSessionConfiguration.ephemeral
    options.protocolClasses = [Server.self]
    return options
}
let both = ModelDownload.sources
ModelDownload.sources = { [$0.sources[0]] } // One source first. Switching is checked below.
let store = ModelStore()
var readied = [ModelFile]()
store.onReady = { readied.append($0) }
func wait(_ done: () -> Bool, line: UInt = #line) {
    let limit = Date(timeIntervalSinceNow: 10)
    while !done(), Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
    precondition(done(), "Timed out at line \(line)")
}
@discardableResult func run(_ mode: Server.Mode, _ file: ModelFile = .qwen) -> ModelState {
    Server.mode = mode
    store.download(file)
    wait { !store.state(file).busy }
    return store.state(file)
}
let part = ModelDownload.part(.qwen)
func saved() -> Data { (try? Data(contentsOf: part)) ?? Data() }
func reset() { store.remove(.qwen); Server.ranges = []; readied = [] }

expect(store.state(.qwen) == .missing(nil) && ModelFile.qwen.installed == nil)
expect(run(.normal) == .ready && readied == [.qwen])
expect(try Data(contentsOf: ModelFile.qwen.ownURL) == content && !fm.fileExists(atPath: part.path))
expect(store.removable(.qwen))
run(.normal)
expect(Server.ranges.count == 1) // Already there.
reset()
expect(store.state(.qwen) == .missing(nil) && !fm.fileExists(atPath: ModelFile.qwen.ownURL.path))

// Cancel, then continue where it stopped, also after a restart of the app.
Server.mode = .stall(300_000)
store.download(.qwen)
wait { ModelDownload.length(part) == 300_000 }
store.cancel(.qwen)
wait { !store.state(.qwen).busy }
expect(store.state(.qwen) == .partial(300_000, nil) && ModelStore().state(.qwen) == .partial(300_000, nil))
expect(run(.drop(200_000)) == .partial(500_000, .interrupted))
expect(saved() == content.prefix(500_000))
expect(run(.offline) == .partial(500_000, .offline))
// None of these may destroy what is already there.
expect(run(.page) == .partial(500_000, .interrupted) && run(.status(503)) == .partial(500_000, .server(503)))
expect(run(.redirect("http://insecure.example/file")) != .ready && saved() == content.prefix(500_000))
expect(run(.redirect("https://cdn.example/file")) == .ready)
expect(Server.ranges.last == "bytes=500000-")
expect(try Data(contentsOf: ModelFile.qwen.ownURL) == content)
reset()

// A server without ranges, or with a wrong one, starts over instead of mixing two parts.
run(.drop(300_000))
expect(run(.ignoreRange) == .ready)
reset()
run(.drop(300_000))
expect(run(.wrongRange) == .missing(.interrupted) && run(.normal) == .ready)
reset()

// Damaged or longer files are never installed.
expect(run(.damaged) == .missing(.checksum) && ModelFile.qwen.installed == nil && readied.isEmpty)
expect(run(.long) != .ready && ModelFile.qwen.installed == nil)
reset()
expect(run(.status(404)) == .missing(.server(404)) && run(.offline) == .missing(.offline))
// Quit after the last byte but before the check: no second download.
try content.write(to: part)
Server.ranges = []
expect(run(.offline) == .ready && Server.ranges.isEmpty)
reset()

// Two sources: one switch, and the second continues where the first stopped. The second copy on a host is checked below.
ModelDownload.sources = { file in ModelFile.mainland ? [file.sources[0], file.sources.last!] : Array(file.sources.prefix(2)) }
let first = ModelFile.huggingFace, second = ModelFile.modelScope
func pair(_ one: Server.Mode, _ two: Server.Mode) -> ModelState {
    reset()
    Server.hosts = []
    Server.modes = [first: one, second: two]
    return run(.normal)
}
expect(pair(.normal, .status(500)) == .ready && Server.hosts == [first])
for mode in [Server.Mode.blocked, .status(503), .status(404), .page] {
    expect(pair(mode, .normal) == .ready && Server.hosts == [first, second] && readied == [.qwen])
}
expect(pair(.drop(300_000), .normal) == .ready && Server.ranges == [nil, "bytes=300000-"])
expect(try Data(contentsOf: ModelFile.qwen.ownURL) == content)
// A damaged file is dropped completely before the second source starts.
expect(pair(.damaged, .normal) == .ready && Server.ranges == [nil, nil])
expect(pair(.long, .normal) == .ready && Server.hosts == [first, second])
expect(try Data(contentsOf: ModelFile.qwen.ownURL) == content)
expect(pair(.damaged, .damaged) == .missing(.checksum) && ModelFile.qwen.installed == nil)
// Both fail: stop, keep the part, and point to the preferred source again.
expect(pair(.drop(300_000), .blocked) == .partial(300_000, .offline) && Server.hosts == [first, second])
expect(saved() == content.prefix(300_000) && store.source(.qwen).host == first)
// No network at all: do not try the other one.
expect(pair(.offline, .normal) == .missing(.offline) && Server.hosts == [first])
// Cancel never switches. While the second source runs, it is the one shown.
reset()
Server.hosts = []
Server.modes = [first: .stall(300_000)]
store.download(.qwen)
wait { ModelDownload.length(part) == 300_000 }
expect(store.source(.qwen).host == first)
store.cancel(.qwen)
wait { !store.state(.qwen).busy }
expect(store.state(.qwen) == .partial(300_000, nil) && Server.hosts == [first])
Server.modes = [first: .blocked, second: .stall(100_000)]
store.download(.qwen)
wait { ModelDownload.length(part) == 400_000 }
expect(store.source(.qwen).host == second)
store.cancel(.qwen)
wait { !store.state(.qwen).busy }
expect(store.state(.qwen) == .partial(400_000, nil) && Server.hosts == [first, first, second])
// In mainland China ModelScope comes first and Hugging Face is the spare.
ModelFile.mainland = true
expect(pair(.normal, .normal) == .ready && Server.hosts == [second])
expect(pair(.normal, .blocked) == .ready && Server.hosts == [second, first])
expect(ModelFile.hosts == "modelscope.cn / huggingface.co")
// All sources. A deleted copy leads to the other copy, then to the other host. A dead host is asked only once.
ModelDownload.sources = both
Server.gone = [ModelFile.qwen.sources[0].repository]
expect(pair(.blocked, .normal) == .ready && Server.hosts == [second, second])
Server.gone = Set(ModelFile.qwen.sources.prefix(2).map(\.repository))
expect(pair(.normal, .normal) == .ready && Server.hosts == [second, second, first])
Server.gone = []
expect(pair(.normal, .blocked) == .ready && Server.hosts == [second, first])
expect(pair(.blocked, .blocked) == .missing(.offline) && Server.hosts == [second, first])
ModelFile.mainland = false
Server.modes = [:]
reset()

// Import copies. The original and its link stay.
let mine = root.appendingPathComponent("mine.gguf"), link = root.appendingPathComponent("link.gguf")
try content.write(to: mine)
try fm.createSymbolicLink(at: link, withDestinationURL: mine)
func adopt(_ url: URL) -> ModelState {
    store.adopt(.qwen, from: url)
    wait { !store.state(.qwen).busy }
    return store.state(.qwen)
}
expect(adopt(link) == .ready && readied == [.qwen])
expect(try Data(contentsOf: mine) == content && fm.attributesOfItem(atPath: ModelFile.qwen.ownURL.path)[.type] as? FileAttributeType == .typeRegular)
reset()
var wrong = content
wrong[5] ^= 1
try wrong.write(to: mine)
expect(adopt(mine) == .missing(.wrongFile))
try Data("short".utf8).write(to: mine)
expect(adopt(mine) == .missing(.wrongFile) && fm.fileExists(atPath: mine.path))
expect(try fm.contentsOfDirectory(atPath: ModelFile.own.path).isEmpty)

// A shared file is used first and never removed or downloaded again.
try fm.createDirectory(at: ModelFile.qwen.sharedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try content.write(to: ModelFile.qwen.sharedURL)
store.refresh()
Server.ranges = []
expect(run(.normal) == .ready && Server.ranges.isEmpty && ModelFile.qwen.installed == ModelFile.qwen.sharedURL)
store.remove(.qwen)
expect(!store.removable(.qwen) && fm.fileExists(atPath: ModelFile.qwen.sharedURL.path))
expect(SpeechModel.qwen.available && !SpeechModel.whisper.available)

// Models the user adds. The second process is replaced, everything else is the real code.
let files = root.appendingPathComponent("files")
try fm.createDirectory(at: files, withIntermediateDirectories: true)
func write(_ name: String, _ head: String) throws -> URL {
    let url = files.appendingPathComponent(name)
    try (Data(head.utf8) + content.prefix(5000)).write(to: url)
    return url
}
let good = TrialResult(said: "今天天气很好，我们下午三点开会。", heard: "今天天气很好我们下午3点开会", seconds: 0.4)
var asked = [URL](), stopped = 0, answer: ((Result<TrialResult, ModelTrial.Failure>) -> Void)?
ModelTrial.runner = { url, language, done in
    expect(language == "zh")
    asked.append(url)
    answer = done
    return { stopped += 1 }
}
let trial = ModelTrial()
let raw = try write("model.safetensors", "abcd"), text = try write("notes.gguf", "abcd")
trial.start(raw, language: "zh")
expect(trial.phase == .failed(raw, .raw) && TrialProblem.raw.needsConversion)
trial.start(text, language: "zh")
expect(trial.phase == .failed(text, .format) && asked.isEmpty)
trial.cancel()
expect(trial.phase == .idle)
// The first bytes choose the engine and the extension of the copy.
let big = try write("Big ASR 1.7B.gguf", "GGUF"), small = try write("ggml-small.model", "lmgg")
expect(ModelTrial.format(big) == .gguf && ModelTrial.format(small) == .ggml)
trial.start(big, language: "zh")
expect(trial.phase == .running(big) && asked == [big.resolvingSymlinksInPath()])
// A late answer of a cancelled trial changes nothing.
let late = answer
trial.cancel()
late?(.success(good))
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
expect(trial.phase == .idle && stopped == 1 && OwnModel.all.isEmpty)
trial.start(big, language: "zh")
answer?(.failure(.init(problem: .engine)))
wait { trial.phase == .failed(big, .engine) }
expect(!TrialProblem.engine.needsConversion && OwnModel.all.isEmpty)
func bring(_ url: URL) -> OwnModel? {
    trial.start(url, language: "zh")
    answer?(.success(good))
    wait { trial.phase == .passed(url, good) }
    expect(store.added.count == OwnModel.all.count) // Nothing is copied before the user agrees.
    var added: OwnModel?
    trial.add { added = $0 }
    wait { added != nil && trial.phase == .idle }
    store.refresh()
    return added
}
let first1 = bring(big)!, second1 = bring(small)!
expect(first1.name == "Big ASR 1.7B.gguf" && first1.title == "Big ASR 1.7B" && first1.format == .gguf)
expect(second1.name == "ggml-small.bin" && second1.format == .ggml)
expect(store.added == [first1, second1] && SpeechModel.all == [.whisper, .qwen, .own(first1), .own(second1)])
expect(try Data(contentsOf: first1.url) == Data(contentsOf: big) && fm.fileExists(atPath: big.path))
expect(try fm.contentsOfDirectory(atPath: ModelFile.own.path) == ["Added"])
trial.start(big, language: "zh")
expect(trial.phase == .failed(big, .duplicate))
trial.cancel()
// The saved name leads back to the same model, and cannot leave the folder.
for model in SpeechModel.all { expect(SpeechModel(rawValue: model.rawValue) == model) }
expect(SpeechModel(rawValue: "own:../../x.gguf") == nil && SpeechModel(rawValue: "other") == nil)
expect(SpeechModel.own(second1).usesWhisper && !SpeechModel.own(first1).usesWhisper && SpeechModel.whisper.usesWhisper)
expect(SpeechModel.own(first1).available && SpeechModel.own(first1).file == nil)
store.remove(first1)
expect(store.added == [second1] && !SpeechModel.own(first1).available && fm.fileExists(atPath: big.path))
store.remove(second1)
// Rough wording decides whether the result fits what was said.
expect(good.close && TrialResult(said: "It is nice today.", heard: "it is nice today", seconds: 0).close)
expect(!TrialResult(said: "今天天气很好，我们下午三点开会。", heard: "Thank you.", seconds: 0).close)
expect(!TrialResult(said: "今天", heard: "。", seconds: 0).close)
print("Passed \(checks) model download checks")
