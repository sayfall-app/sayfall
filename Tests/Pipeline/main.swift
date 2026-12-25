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
expect(fails("ok", worker: "MissingWorker"))
print("Passed \(checks) worker pipeline checks")
