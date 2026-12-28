import Foundation

// Run the production pipe against the production QwenWorker loop linked to a stub engine.
var checks = 0
func expect(_ ok: Bool, line: UInt = #line) {
    precondition(ok, "Pipeline check failed at line \(line)")
    checks += 1
}
let message = "识别失败，请重试"
func open(_ scenario: String, worker: String = "StubWorker") throws -> ModelPipe {
    try ModelPipe(worker: worker, model: URL(fileURLWithPath: "/" + scenario), message: message)
}
func run(_ pipe: ModelPipe, samples: Int = 16_000) throws -> ModelPipe.Reply {
    try pipe.request(Data(count: samples * 4), units: samples, seconds: 5)
}
func fails(_ scenario: String, samples: Int = 16_000, worker: String = "StubWorker") -> Bool {
    do { _ = try run(open(scenario, worker: worker), samples: samples); return false }
    catch { return error is DictationError && error.localizedDescription == message }
}

let ok = try open("ok")
for _ in 0..<2 {
    let reply = try run(ok)
    expect(reply.text == "完整文字" && !reply.incomplete)
}
// Partial text survives, stays marked, and the worker remains usable.
for scenario in ["truncated", "repetition"] {
    let pipe = try open(scenario)
    for _ in 0..<2 {
        let reply = try run(pipe)
        expect(reply.text == "前半段" && reply.incomplete)
    }
}
let empty = try run(open("truncated-empty"))
expect(empty.text.isEmpty && empty.incomplete)

// Never show a raw Foundation file error. The long body is still being written on exit.
expect(fails("backend"))
expect(fails("crash"))
expect(fails("no-model"))
expect(fails("no-model", samples: 1_920_000))
// Five minutes and a little more fit. Far longer requests are refused.
expect(try run(open("ok"), samples: 16_000 * 305).text == "完整文字")
expect(fails("ok", samples: 16_000 * 331))
expect(fails("ok", worker: "MissingWorker"))
// A session starts the worker again and sends the same audio once more.
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-pipeline-\(getpid())")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }
let audio = [Float](repeating: 0.1, count: 16_000)
func session(_ scenario: String, retries: Bool = true, exists: Bool = true) -> (QwenSession, () -> Int) {
    let model = folder.appendingPathComponent(UUID().uuidString).appendingPathComponent(scenario)
    try! FileManager.default.createDirectory(at: model.deletingLastPathComponent(), withIntermediateDirectories: true)
    if exists { precondition(FileManager.default.createFile(atPath: model.path, contents: nil)) }
    return (QwenSession(model, message: message, retries: retries, worker: "StubWorker"), { (try? Data(contentsOf: model).count) ?? 0 })
}
func gives(_ session: QwenSession, seconds: Double = 5) -> String? {
    do { return try session.run(audio, seconds: seconds).text }
    catch { expect(error is DictationError && error.localizedDescription == message); return nil }
}
// Failed once: the text arrives, and later recordings use the same new worker.
for scenario in ["crash-once", "backend-once"] {
    let (one, starts) = session(scenario)
    expect(gives(one) == "完整文字" && starts() == 2)
    expect(gives(one) == "完整文字" && starts() == 2)
    let (single, count) = session(scenario, retries: false)
    expect(gives(single) == nil && count() == 1)
    expect(gives(single) == "完整文字" && count() == 2) // The next recording still gets a new worker.
}
// It keeps failing: two starts and no more.
for scenario in ["crash", "backend", "no-model"] {
    let (one, starts) = session(scenario)
    expect(gives(one) == nil && starts() == 2)
}
// Ended by the system while nothing was going on.
do {
    let (one, starts) = session("ok")
    expect(gives(one) == "完整文字" && starts() == 1)
    let kill = Process()
    kill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
    kill.arguments = ["-9", "-P", "\(getpid())", "StubWorker"]
    try kill.run(); kill.waitUntilExit()
    expect(kill.terminationStatus == 0)
    expect(gives(one) == "完整文字" && starts() == 2)
}
// No second attempt after a timeout, for a missing model, or for text that is merely incomplete.
do {
    let (slow, starts) = session("hang")
    let began = ProcessInfo.processInfo.systemUptime
    expect(gives(slow, seconds: 0.6) == nil && starts() == 1 && ProcessInfo.processInfo.systemUptime - began < 1.2)
    let (gone, none) = session("crash", exists: false)
    expect(gives(gone) == nil && none() == 0)
    let (partial, once) = session("truncated")
    let reply = try partial.run(audio)
    expect(reply.text == "前半段" && reply.incomplete && once() == 1)
}
// A transcription asks for no second try, whoever started the session. The next dictation still gets one.
do {
    let (one, starts) = session("crash")
    expect((try? one.run(audio, seconds: 5, retries: false)) == nil && starts() == 1)
    expect(gives(one) == nil && starts() == 3)
    let (other, count) = session("crash-once", retries: false)
    expect((try? other.run(audio, seconds: 5, retries: true))?.text == "完整文字" && count() == 2)
}
// Giving way ends the request at once, not after its time is up.
do {
    let (slow, starts) = session("hang")
    let began = ProcessInfo.processInfo.systemUptime
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { slow.stop() }
    expect((try? slow.run(audio, seconds: 20, retries: false)) == nil && starts() == 1 && ProcessInfo.processInfo.systemUptime - began < 3)
    slow.stop() // Nothing is running.
}
print("Passed \(checks) worker pipeline checks")
