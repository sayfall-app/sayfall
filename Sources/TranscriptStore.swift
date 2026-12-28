import Foundation

/// One file for each transcript, readable by this user only. The audio is never copied.
final class TranscriptStore {
    static var folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sayfall/Transcripts", isDirectory: true)
    let folder: URL
    let queue = DispatchQueue(label: "com.sayfall.transcripts", qos: .utility)
    /// Late results must not bring a deleted one back. Used on the queue only.
    private var deleted = Set<UUID>()
    /// Lets tests fail a write.
    var refuses: () -> Bool = { false }

    init(_ folder: URL = TranscriptStore.folder) { self.folder = folder }
    func url(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".json") }

    /// Every write goes to a new file first, so a crash leaves the old one whole.
    func save(_ transcript: Transcript, done: @escaping (Bool) -> Void) {
        queue.async { [self] in
            let ok = deleted.contains(transcript.id) || (try? write(transcript, to: url(transcript.id))) != nil
            DispatchQueue.main.async { done(ok) }
        }
    }
    private func temporary(_ url: URL) -> URL { url.deletingLastPathComponent().appendingPathComponent("." + url.deletingPathExtension().lastPathComponent + ".tmp") }
    private func write(_ value: some Encodable, to url: URL) throws {
        if refuses() { throw CocoaError(.fileWriteOutOfSpace) }
        let data = try JSONEncoder().encode(value), temporary = temporary(url)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        do {
            let file = try FileHandle(forWritingTo: temporary)
            defer { try? file.close() }
            try file.write(contentsOf: data)
            try file.synchronize()
            guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    // MARK: Summaries, one for each transcript in a folder of their own

    func summary(_ id: UUID) -> URL { folder.appendingPathComponent("Summaries/" + id.uuidString + ".json") }
    /// false: not written, and an older one is still there.
    func save(_ summary: Summary, done: @escaping (Bool) -> Void) {
        queue.async { [self] in
            let ok = deleted.contains(summary.transcript) || (try? write(summary, to: self.summary(summary.transcript))) != nil
            DispatchQueue.main.async { done(ok) }
        }
    }
    /// A damaged one or one of a later version counts as none, and its file is left alone until a new one replaces it.
    func loadSummary(_ id: UUID, done: @escaping (Summary?) -> Void) {
        queue.async { [self] in
            let found = (try? Data(contentsOf: summary(id))).flatMap { try? JSONDecoder().decode(Summary.self, from: $0) }
            DispatchQueue.main.async { done(found.flatMap { $0.format <= Summary.format && $0.transcript == id ? $0 : nil }) }
        }
    }
    func deleteSummary(_ id: UUID, done: @escaping (Bool) -> Void) {
        queue.async { [self] in
            let gone = clear(summary(id))
            DispatchQueue.main.async { done(gone) }
        }
    }
    private func clear(_ url: URL) -> Bool {
        try? FileManager.default.removeItem(at: temporary(url))
        if FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.removeItem(at: url) }
        return !FileManager.default.fileExists(atPath: url.path)
    }

    /// Nothing for this one is written afterwards. If the file cannot be removed it may be tried again.
    func delete(_ id: UUID, done: @escaping (Bool) -> Void) {
        queue.async { [self] in
            deleted.insert(id)
            // The summary first, so none is left behind without its transcript.
            let gone = clear(summary(id)) && clear(url(id))
            if !gone { deleted.remove(id) }
            DispatchQueue.main.async { done(gone) }
        }
    }

    private struct Head: Decodable { let format: Int }
    private func read(_ url: URL) -> Transcript? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        // A file of a later version is left alone.
        guard let head = try? JSONDecoder().decode(Head.self, from: data), head.format <= Transcript.format else { return nil }
        return try? JSONDecoder().decode(Transcript.self, from: data)
    }
    func load(_ id: UUID, done: @escaping (Transcript?) -> Void) {
        queue.async { [self] in
            let found = read(url(id))
            DispatchQueue.main.async { done(found) }
        }
    }
    /// The list without the texts, and how many files cannot be read. Those stay as they are.
    func list(done: @escaping ([Transcript], Int) -> Void) {
        queue.async { [self] in
            let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasPrefix(".") }
            let lock = NSLock()
            var found: [Transcript] = []
            DispatchQueue.concurrentPerform(iterations: files.count) { index in
                // The name decides, so a copied file cannot stand for another one.
                guard let one = autoreleasepool(invoking: { read(files[index])?.summary }), files[index].lastPathComponent == one.id.uuidString + ".json" else { return }
                lock.withLock { found.append(one) }
            }
            DispatchQueue.main.async { done(found, files.count - found.count) }
        }
    }
    /// Case and accents do not matter.
    static let same: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
    static func has(_ words: String, _ one: Transcript) -> Bool { one.rows().contains { $0.text.range(of: words, options: same) != nil } }
    final class Search {
        private let lock = NSLock()
        private var ended = false
        func end() { lock.withLock { ended = true } }
        var over: Bool { lock.withLock { ended } }
    }
    /// Which ones have these words in their text. Reads the files away from the queue above, so saving never waits for it.
    func search(_ words: String, _ search: Search, done: @escaping (Set<UUID>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var found = Set<UUID>()
            for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "json" && !file.lastPathComponent.hasPrefix(".") {
                if search.over { return }
                autoreleasepool { if let one = read(file), Self.has(words, one) { found.insert(one.id) } }
            }
            DispatchQueue.main.async { if !search.over { done(found) } }
        }
    }
    func flush(_ done: @escaping () -> Void) { queue.async { DispatchQueue.main.async(execute: done) } }
}
