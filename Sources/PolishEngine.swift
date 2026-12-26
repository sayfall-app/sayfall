import Foundation

// Used exclusively on the same serial queue as speech recognition.
final class PolishEngine {
    static var model: URL { ModelFile.polish.installed ?? ModelFile.polish.ownURL }
    static var available: Bool { ModelFile.polish.installed != nil }

    private let queue: DispatchQueue
    private var pipe: ModelPipe?
    private var expiry: DispatchWorkItem?

    init(queue: DispatchQueue) { self.queue = queue }
    func unload() {
        expiry?.cancel()
        expiry = nil
        pipe = nil
    }

    func polish(_ source: String, mode: InputMode, settings: Profiles) -> PolishResult {
        guard settings.polish.allows(mode), source.count >= 5 else {
            return PolishResult(text: source, status: .skipped)
        }
        guard source.count <= 600 else { return PolishResult(text: source, status: .tooLong) }
        guard let prompt = PolishPolicy.prompt(source, mode: mode) else {
            return PolishResult(text: source, status: .guarded)
        }
        guard Self.available else { return PolishResult(text: source, status: .unavailable) }
        expiry?.cancel()
        do {
            let cold = pipe == nil
            let session = try pipe ?? ModelPipe(worker: "PolishWorker", model: Self.model, message: L("本地润色失败"))
            pipe = session
            let data = Data(prompt.utf8)
            let response = try session.request(data, units: data.count, seconds: cold ? 45 : 12).text
            let task = DispatchWorkItem { [weak self] in self?.unload() }
            expiry = task
            queue.asyncAfter(deadline: .now() + 120, execute: task)
            let filter = TermFilter(source)
            let terms = settings.corrections.useDictionary
                ? settings.corrections.phrases.filter { $0.enabled && filter.mayContain($0.written) }.map(\.written) : []
            return PolishPolicy.validate(response, source: source, terms: terms)
        } catch {
            unload()
            return PolishResult(text: source, status: .failed)
        }
    }
}
