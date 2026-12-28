import AVFoundation

// Invented audio: each word is a burst of its own loudness, so the stand-in engine knows what was "said" and where.
var checks = 0
func check(_ ok: Bool, _ note: String = "", line: UInt = #line) {
    precondition(ok, "Transcription check failed at line \(line) \(note)")
    checks += 1
}
let rate = AudioReader.rate
let root = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-transcribe-\(getpid())")
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }

// MARK: Marks between words

func punctuated(_ a: String, _ b: String) -> String {
    let result = NSMutableString(string: a)
    for stop in Punctuation.stops(a, b).reversed() { result.replaceCharacters(in: NSRange(location: stop.at, length: stop.length), with: stop.text) }
    return result as String
}
check(chineseCommas("先做好,再说。行吗?") == "先做好，再说。行吗？")
check(chineseCommas("send it, OK? 约 3,000 条, Node.js, US") == "send it, OK? 约 3,000 条， Node.js, US")
for (first, second, expected) in [
    ("完成了 3.5 倍。左右吧，大概如此。", "完成了 35 倍左右吧，大概如此。", "完成了 3.5 倍。左右吧，大概如此。"),
    ("大概完成了 80%。左右的工作量。", "大概完成了 80 左右的工作量。", "大概完成了 80%。左右的工作量。"),
    ("请升级到 v1.2。版本再试一次。", "请升级到 v1 2 版本再试一次。", "请升级到 v1.2。版本再试一次。"),
    ("我们用 Node.js。写后端的服务。", "我们用 Node js 写后端的服务。", "我们用 Node.js。写后端的服务。"),
    ("they moved to. US offices last year", "they moved to us offices last year", "they moved to US offices last year"),
    ("I really. Can't do that today", "I really can't do that today", "I really can't do that today"),
    ("今天先开会。然后吃饭。今天先开会。然后回家。", "今天先开会，然后吃饭。今天先开会然后回家。", "今天先开会，然后吃饭。今天先开会然后回家。"),
    ("我们先看合同。小王负责联系客户。明天再。讨论价格的事。", "我们先看合同，明天再讨论价格的事。", "我们先看合同。小王负责联系客户。明天再讨论价格的事。"),
    ("他说：“先别。急着走。”大家都笑了。", "他说先别急着走，大家都笑了。", "他说：“先别急着走。”大家都笑了。"),
    ("打开 https://a.com/b。这个页面看看。", "打开 https://a.com/b 这个页面看看。", "打开 https://a.com/b 这个页面看看。"),
    ("就是给自己创造一个。 Environment. 去更好的适应", "就是给自己创造一个 environment，去更好的适应", "就是给自己创造一个 environment，去更好的适应"),
    ("好。好。好。好。好。好。好。好。", "好，好，好，好，好，好，好，好。", "好，好，好，好。好，好，好，好。"), ("一样的文字。", "", "一样的文字。"), ("", "什么", "")
] {
    let result = punctuated(first, second)
    if first.hasPrefix("好") { check(result.filter { $0 == "好" }.count == 8) } else { check(result == expected, result) }
}
// Whatever the second pass loses or repeats, the words never change.
do {
    let text = "我们先把合同看一遍。然后。请小王联系客户。The price is 3.5 million. 大概是。百分之八十。左右。明天上午九点再开一次会。"
    let whole = Array("我们先把合同看一遍，然后请小王联系客户，the price is 3.5 million，大概是百分之八十左右，明天上午九点再开一次会。")
    func words(_ text: String) -> String { text.lowercased().filter { !" ，。？！,.?!".contains($0) } }
    for from in stride(from: 0, to: whole.count - 12, by: 3) {
        for length in [4, 11] {
            let gone = String(whole[..<from] + whole[(from + length)...]), twice = String(whole[..<(from + length)] + whole[from...])
            precondition(words(punctuated(text, gone)) == words(text) && words(punctuated(text, twice)) == words(text) && punctuated(text, gone).contains("3.5"))
        }
    }
    checks += 1
    check(punctuated(text, String(whole)).filter { "。.".contains($0) }.count < text.filter { "。.".contains($0) }.count)
}
check(Punctuation.join("学 German", "如果") == "学 German 如果" && Punctuation.join("好。", "If") == "好。If" && Punctuation.join("好", "的") == "好的" && Punctuation.join("说", "the") == "说 the" && Punctuation.join("", "a") == "a")

// MARK: Sound

struct Said { var word: Int; var seconds = 1.0; var pause = 0.4 }
func samples(_ said: [Said]) -> [Float] {
    said.flatMap { one -> [Float] in
        let loud = Float(one.word + 5) / 100
        return (0..<Int(one.seconds * Double(rate))).map { ($0 / 40) % 2 == 0 ? loud : -loud } + [Float](repeating: 0, count: Int(one.pause * Double(rate)))
    }
}
func write(_ audio: [Float], _ name: String, _ hertz: Double = 16_000, channels: UInt32 = 1) throws -> URL {
    let url = root.appendingPathComponent(name)
    try? FileManager.default.removeItem(at: url)
    let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: hertz, AVNumberOfChannelsKey: channels, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true])
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(max(1, audio.count)))!
    buffer.frameLength = UInt32(audio.count)
    for channel in 0..<Int(channels) { for (at, value) in audio.enumerated() { buffer.floatChannelData![channel][at] = value } }
    try file.write(from: buffer)
    return url
}
func whole(_ url: URL, at start: Int = 0, by count: Int = 50_000) throws -> [Float] {
    let reader = try AudioReader(url, at: start)
    var all: [Float] = []
    while true { let part = try reader.read(count); all += part; if part.count < count { return all } }
}
do {
    let tone = (0..<(48_000 * 7)).map { sin(Float($0) * 2 * .pi * 300 / 48_000) * 0.4 }
    for (hertz, channels) in [(16_000.0, UInt32(1)), (44_100, 2), (48_000, 2), (22_050, 1), (8_000, 1)] {
        let url = try write((0..<Int(hertz * 7.3)).map { sin(Float($0) * 2 * .pi * 300 / Float(hertz)) * 0.4 }, "tone.wav", hertz, channels: channels)
        let all = try whole(url)
        check(abs(all.count - Int(7.3 * 16_000)) < 200, "\(hertz) \(all.count)")
        check(abs(all[20_000..<60_000].max()! - 0.4) < 0.02)
        // From the middle it is the same sound at the same place, so going on after a stop neither repeats nor skips.
        for start in [1, 5_000, 40_007, 80_000] {
            let rest = try whole(url, at: start, by: 7_777)
            check(abs(rest.count - (all.count - start)) < 200)
            check(zip(rest[100..<8_000], all[(start + 100)..<(start + 8_000)]).allSatisfy { abs($0 - $1) < 0.02 }, "\(hertz) \(start)")
        }
        check(try whole(url, at: all.count + 5_000).isEmpty)
    }
    _ = tone
    let broken = root.appendingPathComponent("broken.mp3")
    try Data("no audio here".utf8).write(to: broken)
    check((try? AudioReader(broken)) == nil)
}
do {
    func cut(_ audio: [Float]) -> [Cutter.Piece] {
        var cutter = Cutter(), all: [Cutter.Piece] = [], from = 0
        while from < audio.count {
            let part = Array(audio[from..<min(audio.count, from + Cutter.block + Cutter.tail)]), last = part.count < Cutter.block + Cutter.tail
            let pieces = cutter.cut(part, last: last)
            precondition(!pieces.isEmpty && pieces[0].from == 0)
            all += pieces.map { .init(from: from + $0.from, to: from + $0.to, sound: $0.sound) }
            if last { check(pieces.last!.to == part.count) }
            from += pieces.last!.to
        }
        // No gap, no overlap, never longer than the engine should get.
        check(all.first?.from == 0 && all.last?.to == audio.count && zip(all, all.dropFirst()).allSatisfy { $0.to == $1.from } && all.allSatisfy { $0.to - $0.from <= 25 * rate + 4_000 })
        return all
    }
    let talk = samples((0..<40).map { Said(word: $0) })
    check(cut(talk).filter(\.sound).count == 40)
    check(cut(samples([Said(word: 1, seconds: 100, pause: 0)])).count >= 4)
    let silence = cut([Float](repeating: 0, count: 200 * rate))
    check(silence.allSatisfy { !$0.sound })
    check(cut(samples([Said(word: 3)]) + [Float](repeating: 0, count: 300 * rate) + samples([Said(word: 4)])).filter(\.sound).count == 2)
    check(cut(samples([Said(word: 3, seconds: 2, pause: 0.4), Said(word: 4, seconds: 0.04, pause: 0)])).count == 1)
    // A quiet voice over steady noise.
    var noise = SystemRandomNumberGenerator()
    let low = samples((0..<20).map { _ in Said(word: 0) }).map { $0 * 0.6 + Float.random(in: -0.006...0.006, using: &noise) }
    check(cut(low).filter(\.sound).count == 20)
}

// MARK: The engine and the list

let words: [String] = (0..<60).map { (index: Int) -> String in
    let codes: [UInt32] = [UInt32(0x4E00 + index * 37), UInt32(0x5200 + index * 53), UInt32(0x6100 + index * 41)]
    return simplified(String(String.UnicodeScalarView(codes.map { Unicode.Scalar($0)! }))) // As the text of a service is written.
}
check(Set(words).count == 60 && words.map(simplified) == words)
func heard(_ audio: [Float]) -> [Int] {
    var found: [Int] = [], at = 0, last = -1
    while at < audio.count {
        let value = Int((abs(audio[at]) * 100).rounded()) - 5
        if value >= 0 { if value != last { found.append(value); last = value } } else { last = -1 }
        at += 160
    }
    return found
}
final class Bench {
    let store: TranscriptStore
    let model: TranscribeModel
    var speech = SpeechModel.qwen
    var stamp = "one"
    var gone = Set<String>()
    var rules: Corrections = { var rules = Corrections(); rules.phrases = []; return rules }()
    var keepsRules = true
    var calls: [(words: [Int], model: SpeechModel)] = []
    var answer: (([Int]) -> Heard?) = { _ in nil }
    var held: [() -> Void] = [], holds = false
    var cancels = 0
    init(_ folder: URL) {
        store = TranscriptStore(folder)
        model = TranscribeModel(store)
        model.host = .init(recognize: { [unowned self] audio, speech, done in
            let said = heard(audio)
            calls.append((said, speech))
            let text = said.map { words[$0] }
            // One piece ends with a full stop, a long stretch has commas.
            let reply = answer(said) ?? (said.isEmpty ? .nothing : .text(text.joined(separator: "，") + "。", partial: false))
            if holds { held.append { done(reply) } } else { DispatchQueue.main.async { done(reply) } }
        }, cancel: { [unowned self] in cancels += 1 }, model: { [unowned self] in speech }, rules: { [unowned self] in rules },
           add: { [unowned self] in guard keepsRules else { return false }; rules.phrases.insert($0, at: 0); return true },
           available: { [unowned self] in !gone.contains($0.rawValue) }, stamp: { [unowned self] _ in stamp })
    }
    func text(_ id: UUID) -> String { model.texts[id].map { $0.rows().map(\.text).joined(separator: "|") } ?? "" }
}
func until(_ note: String = "", line: UInt = #line, _ done: () -> Bool) {
    let end = Date(timeIntervalSinceNow: 5)
    while !done() { precondition(Date() < end, "Waited too long at line \(line) \(note)"); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002)) }
}
func settle(_ bench: Bench) { for _ in 0..<4 { bench.store.queue.sync {}; RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) } }
func bench(_ name: String = UUID().uuidString) -> Bench { let one = Bench(root.appendingPathComponent(name)); one.model.open(); settle(one); return one }
func stored(_ bench: Bench, _ id: UUID) -> Transcript? { bench.store.queue.sync {}; return (try? Data(contentsOf: bench.store.url(id))).flatMap { try? JSONDecoder().decode(Transcript.self, from: $0) } }
func all(_ transcript: Transcript?) -> [Int] { transcript?.blocks.flatMap(\.pieces).flatMap { piece in words.indices.filter { piece.text.contains(words[$0]) } } ?? [] }

let long = try write(samples((0..<50).map { Said(word: $0) }), "会议.wav")
let short = try write(samples((0..<6).map { Said(word: $0) }), "短.wav")

// A whole file: every word once and in order, with better marks from the second pass, and nothing but text is stored.
do {
    let one = bench()
    one.rules.phrases = [Phrase(heard: words[7], written: "名字"), Phrase(heard: "没有的", written: "x")]
    one.model.add([long])
    until { one.model.items.first?.status == .done }
    let id = one.model.items[0].id
    let done = one.model.texts[id]!
    check(all(done) == Array(0..<50) && done.complete && done.length == 70 * rate && done.position == done.length && one.model.selected == id && one.model.active == nil)
    check(done.blocks.count == 3 && done.blocks.allSatisfy(\.tidy))
    check(one.text(id).contains(words[2] + "，" + words[3]) && !one.text(id).contains(words[7]) && one.text(id).contains("名字") && done.terms.map(\.written) == ["名字"])
    // Recognized text stays what it was.
    check(done.blocks[0].pieces[7].text == words[7] + "。" && done.blocks.allSatisfy { $0.to - $0.from <= Cutter.block })
    settle(one)
    check(stored(one, id) == done)
    let files = try FileManager.default.contentsOfDirectory(atPath: one.store.folder.path)
    check(files == [id.uuidString + ".json"])
    let mode = try FileManager.default.attributesOfItem(atPath: one.store.url(id).path)[.posixPermissions] as? Int
    let outer = try FileManager.default.attributesOfItem(atPath: one.store.folder.path)[.posixPermissions] as? Int
    check(mode == 0o600 && outer == 0o700)
    let written = done.written(markdown: true, times: true), plain = done.written(markdown: false, times: false)
    check(written.hasPrefix("# 会议.wav\n\n**00:00**  ") && !plain.contains("00:") && plain.contains("名字") && !plain.contains("〔"))
}
// The second pass fails, or loses a sentence: the words of the first one stay and nobody is told.
for reply in [Heard.failed, .nothing, .text("别的", partial: false), .text(words[0] + "，" + words[1], partial: true)] {
    let one = bench()
    one.answer = { $0.count > 1 ? reply : nil }
    one.model.add([short])
    until { one.model.items.first?.status == .done }
    let done = one.model.texts[one.model.items[0].id]!
    check(all(done) == Array(0..<6) && done.blocks[0].pieces.allSatisfy { $0.mark == nil } && one.text(done.id) == words[0..<6].map { $0 + "。" }.joined())
}
// Pieces without text are marked, everywhere, and can be tried again.
do {
    let one = bench()
    one.answer = { $0 == [2] ? .nothing : $0 == [3] ? .failed : $0 == [4] ? .text(words[4], partial: true) : nil }
    one.model.add([short])
    until { one.model.items.first?.status == .done }
    let id = one.model.items[0].id, rows = one.model.texts[id]!.rows()
    check(rows.map(\.mark) == [nil, .empty, .failed, .partial, nil] && rows[3].text == words[4])
    for text in [one.model.texts[id]!.written(markdown: false, times: false), one.model.texts[id]!.written(markdown: true, times: true)] {
        check(text.contains("没有识别出文字") && text.contains("这一段没有转出来") && text.contains("这一段没有识别完"))
    }
    one.answer = { _ in nil }
    one.model.retry(.init(id: id, block: 0, piece: 3))
    one.model.retry(.init(id: id, block: 0, piece: 2))
    until { one.model.retrying.isEmpty && one.model.active == nil }
    check(one.model.texts[id]!.blocks[0].pieces.map(\.mark) == [nil, nil, nil, nil, .partial, nil] && one.model.items[0].status == .done)
    settle(one)
    check(stored(one, id) == one.model.texts[id] && one.text(id).contains(words[2] + "，" + words[3]))
    one.answer = { _ in .failed }
    one.model.retry(.init(id: id, block: 0, piece: 4))
    until { one.model.retrying.isEmpty && one.model.active == nil }
    check(one.model.texts[id]!.blocks[0].pieces[4].text == words[4] && one.model.notice != nil)
}
// Dictation first: nothing new starts, and a piece that had to give way is done again without a mark.
do {
    let one = bench()
    one.holds = true
    one.model.add([short])
    until { one.held.count == 1 }
    one.model.held = true
    one.held.removeFirst()()
    settle(one)
    check(one.held.isEmpty && one.calls.count == 1 && one.model.active != nil)
    one.model.held = false
    until { one.held.count == 1 }
    check(one.calls.last!.words == [1])
    one.answer = { _ in .stopped }
    one.model.held = true
    let id = one.model.items[0].id
    one.held.removeFirst()()
    settle(one)
    one.model.held = false
    until { one.held.count == 1 }
    one.held.removeFirst()() // Had to give way again.
    until { one.held.count == 1 }
    one.answer = { _ in nil }
    one.holds = false
    one.held.removeFirst()()
    until { one.model.items[0].status == .done }
    check(all(one.model.texts[id]) == Array(0..<6) && one.model.texts[id]!.blocks[0].pieces.allSatisfy { $0.mark == nil })
}
// Stop and go on at every place, also in the middle of a second pass: nothing twice, nothing missing.
for at in [1, 3, 9, 20, 21, 22, 23, 24, 30, 52] {
    let one = bench()
    one.holds = true
    one.model.add([long])
    var count = 0
    until { if !one.held.isEmpty { one.held.removeFirst()(); count += 1 }; return count == at }
    until { one.held.count == 1 }
    let id = one.model.items[0].id
    one.model.stop(id)
    check(one.model.items[0].status == .stopped && one.model.items[0].reason == .user && one.model.active == nil)
    let before = one.model.texts[id]!
    one.held.removeFirst()() // Late.
    settle(one)
    check(one.model.texts[id] == before && stored(one, id) == before)
    one.holds = false
    one.model.resume(id)
    until { one.model.items[0].status == .done }
    check(all(one.model.texts[id]) == Array(0..<50), "\(at)")
    check(one.model.texts[id]!.blocks.allSatisfy(\.tidy) && zip(one.model.texts[id]!.blocks.flatMap(\.pieces), one.model.texts[id]!.blocks.flatMap(\.pieces).dropFirst()).allSatisfy { $0.to <= $1.from })
}
// The app ends at any moment. What was saved is there again, waits for the user, and goes on where it was.
for at in [0, 2, 21, 22, 40, 52] {
    let name = UUID().uuidString, one = bench(name)
    one.holds = true
    one.model.add([long, short, long])
    var count = 0
    until { if count < at, !one.held.isEmpty { one.held.removeFirst()(); count += 1 }; return count == at && one.held.count == 1 }
    let first = one.model.items[0].id
    one.store.queue.sync {}
    let two = bench(name)
    check(two.model.items.count == 3 && two.model.items[0].id == first && two.model.active == nil && two.model.items[1].status == .waiting)
    // Before its first piece it had not really begun.
    let begun = at > 0
    check(two.model.items[0].status == (begun ? .stopped : .waiting) && two.model.items[0].reason == (begun ? .quit : nil) && two.calls.isEmpty)
    // A new file does not bring the old ones along.
    two.model.add([short])
    until { two.model.items[0].status == .done }
    settle(two)
    check(two.model.waiting.count == (begun ? 2 : 3) && two.model.items[1].status != .queued && two.model.active == nil)
    two.model.start(two.model.waiting.map(\.id).filter { $0 != first })
    until { two.model.items[2].status == .done && two.model.items[3].status == .done }
    check(two.model.items[1].status == (begun ? .stopped : .waiting))
    two.model.selected = first
    if begun { two.model.resume(first) } else { two.model.start([first]) }
    until { two.model.items[1].status == .done }
    check(all(two.model.texts[first]) == Array(0..<50), "\(at)")
}
// Ten files at once, one of them broken. In order, one after the other.
do {
    let one = bench(), broken = root.appendingPathComponent("broken.mp3")
    let folder = root.appendingPathComponent("a folder")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    one.model.add([short, broken] + [URL](repeating: short, count: 8) + [folder])
    until { !one.model.items.isEmpty && one.model.items.allSatisfy { $0.status == .done || $0.status == .failed } }
    check(one.model.items.count == 10 && one.model.items[1].status == .failed && one.model.items.map(\.index) == Array(0..<10))
    check(one.calls.filter { $0.words == [0] }.count == 9)
    one.model.selected = nil
    one.model.add([folder])
    until { one.model.notice != nil }
    check(one.model.items.count == 10)
}
// Taking one out of the line, and deleting the one at work. It never comes back.
do {
    let one = bench()
    one.holds = true
    one.model.add([short, short, short])
    until { one.held.count == 1 }
    let ids = one.model.items.map(\.id)
    check(one.model.ahead(ids[1]) == 1 && one.model.ahead(ids[2]) == 2)
    one.model.stop(ids[1])
    settle(one)
    check(one.model.items.map(\.id) == [ids[0], ids[2]])
    one.held.removeFirst()()
    until { one.held.count == 1 }
    one.model.remove(ids[0])
    one.held.removeFirst()()
    one.holds = false
    until { one.model.items.map(\.status) == [.done] }
    settle(one)
    check(!FileManager.default.fileExists(atPath: one.store.url(ids[0]).path) && one.model.selected == ids[2] && FileManager.default.fileExists(atPath: short.path))
    var saved = false
    one.store.save(Transcript(id: ids[0], name: "x", added: Date(), source: one.model.items[0].source)) { _ in saved = true }
    until { saved }
    check(!FileManager.default.fileExists(atPath: one.store.url(ids[0]).path))
}
// The disk is full: the text stays in memory, the work waits, and trying again goes on.
do {
    let one = bench()
    one.holds = true
    one.model.add([short, short])
    until { one.held.count == 1 }
    one.held.removeFirst()()
    until { one.held.count == 1 }
    settle(one)
    let id = one.model.items[0].id
    one.store.refuses = { true }
    one.held.removeFirst()()
    until { one.model.items[0].status == .stopped }
    settle(one)
    check(one.model.items[0].reason == .disk && one.model.unsaved.contains(id) && all(one.model.texts[id]) == [0, 1] && all(stored(one, id)) == [0] && one.held.isEmpty)
    check(one.model.lost(id) == stored(one, id)!.position && one.model.items[1].status == .queued)
    one.model.selected = one.model.items[1].id
    check(one.model.texts[id] != nil) // Not in any file, so it must not be let go.
    one.model.selected = id
    one.model.saveAgain(id)
    settle(one)
    check(one.model.unsaved.contains(id))
    one.store.refuses = { false }
    one.holds = false
    one.model.saveAgain(id)
    until { one.model.items.allSatisfy { $0.status == .done } }
    settle(one)
    check(all(stored(one, id)) == Array(0..<6) && one.model.unsaved.isEmpty)
}
// Another model is selected, the old one is gone or was replaced, or there never was one.
do {
    let one = bench()
    one.holds = true
    one.model.add([short, short])
    until { one.held.count == 1 }
    let ids = one.model.items.map(\.id)
    one.speech = .whisper
    one.held.removeFirst()()
    until { one.model.items[0].status == .stopped }
    check(one.model.items[0].reason == .model && one.model.items[0].position > 0)
    one.holds = false
    until { one.held.first.map { _ in one.held.removeFirst()() }; return one.model.items[1].status == .done }
    check(one.model.items[1].model == "whisper")
    one.model.resume(ids[0])
    until { one.model.items[0].status == .done }
    check(one.model.items[0].model == "qwen" && one.calls.filter { $0.model == .qwen }.count == 7 && all(one.model.texts[ids[0]]) == Array(0..<6))
    one.holds = true
    one.model.add([short])
    until { one.held.count == 1 }
    one.held.removeFirst()()
    until { one.held.count == 1 }
    one.stamp = "two"
    one.held.removeFirst()()
    until { one.model.items[0].status == .stopped }
    check(one.model.items[0].reason == .modelGone && all(one.model.texts[one.model.items[0].id]) == [0, 1])
    one.gone = ["qwen", "whisper"]
    one.model.add([short])
    until { one.model.items[0].reason == .modelMissing }
    one.gone = []
    one.holds = false
    one.model.resume(one.model.items[0].id)
    until { one.model.items[0].status == .done }
}
// The engine does not work: stop after three, without leaving marks behind.
do {
    let one = bench()
    one.answer = { $0.first! >= 2 ? .failed : nil }
    one.model.add([short])
    until { one.model.items.first?.status == .stopped }
    let id = one.model.items[0].id
    check(one.model.items[0].reason == .engine && all(one.model.texts[id]) == [0, 1] && one.model.texts[id]!.blocks.flatMap(\.pieces).allSatisfy { $0.mark == nil })
    one.answer = { _ in nil }
    one.model.resume(id)
    until { one.model.items[0].status == .done }
    check(all(one.model.texts[id]) == Array(0..<6))
}
// The audio was renamed, replaced or removed.
do {
    let one = bench(), url = try write(samples((0..<6).map { Said(word: $0) }), "a.wav")
    one.holds = true
    one.model.add([url])
    until { one.held.count == 1 }
    one.held.removeFirst()()
    until { one.held.count == 1 }
    let id = one.model.items[0].id
    one.model.stop(id)
    one.held.removeFirst()()
    one.holds = false
    let moved = root.appendingPathComponent("b.wav")
    try? FileManager.default.removeItem(at: moved)
    try FileManager.default.moveItem(at: url, to: moved)
    settle(one)
    let source = one.model.texts[id]!.source
    check(TranscribeModel.find(source).url?.lastPathComponent == "b.wav")
    // The same name, size and time, but another file.
    let facts = try FileManager.default.attributesOfItem(atPath: moved.path)
    try FileManager.default.removeItem(at: moved)
    check(TranscribeModel.find(source).reason == .audioMissing)
    let other = try write(samples((6..<12).map { Said(word: $0) }), "a.wav")
    try FileManager.default.setAttributes([.modificationDate: facts[.modificationDate]!], ofItemAtPath: other.path)
    let now = TranscribeModel.source(other)!
    if now.file != source.file { check(TranscribeModel.find(source).reason == .audioChanged) }
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1000)], ofItemAtPath: other.path)
    one.model.resume(id)
    until { one.model.items[0].reason == .audioChanged }
    check(all(one.model.texts[id]) == [0])
    try FileManager.default.removeItem(at: other)
    one.model.resume(id)
    until { one.model.items[0].reason == .audioMissing }
    one.model.again(id)
    settle(one)
    check(one.model.items.count == 1 && one.model.items[0].status == .stopped)
}

// MARK: With a service

/// Requests that a service has not answered yet.
final class Wire {
    final class Call { let words: [Int], service: OnlineService, key: String, done: (Result<String, OnlineProblem>) -> Void; var over = false
        init(_ words: [Int], _ service: OnlineService, _ key: String, _ done: @escaping (Result<String, OnlineProblem>) -> Void) { self.words = words; self.service = service; self.key = key; self.done = done } }
    let bench: Bench
    var service: OnlineService? = .openai, key: String? = "key", asked = 0, changes = 1
    var calls: [Call] = [], open: [Call] = [], most = 0, canceled = 0
    /// By itself, unless it says nil.
    var answer: ([Int]) -> Result<String, OnlineProblem>? = { .success($0.map { words[$0] }.joined(separator: "，") + "。") }
    init(_ bench: Bench) {
        self.bench = bench
        bench.model.host!.online = { [unowned self] in service }
        bench.model.host!.keys = { [unowned self] in changes }
        bench.model.host!.key = { [unowned self] _, done in asked += 1; let key = key; DispatchQueue.main.async { done(key) } }
        bench.model.host!.send = { [unowned self] audio, service, key, done in
            let call = Call(heard(audio), service, key, done)
            calls.append(call); open.append(call)
            most = max(most, open.count)
            if let reply = answer(call.words) { DispatchQueue.main.async { self.reply(call, reply) } }
            return { [unowned self] in canceled += 1; call.over = true; open.removeAll { $0 === call } }
        }
    }
    func reply(_ call: Call, _ result: Result<String, OnlineProblem>) { guard !call.over else { return }; call.over = true; open.removeAll { $0 === call }; call.done(result) }
    func good(_ call: Call) { reply(call, .success(call.words.map { words[$0] }.joined(separator: "，") + "。")) }
}
AudioSender.rest = 0.02
let hour = try write(samples((0..<60).map { Said(word: $0, seconds: 4, pause: 0.5) }), "长.wav") // 270 s, ten requests or so.
func wire(_ name: String = UUID().uuidString) -> (Bench, Wire) { let one = bench(name); return (one, Wire(one)) }
func whole(_ one: Bench, _ id: UUID) -> Bool {
    let pieces = one.model.texts[id]!.blocks.flatMap(\.pieces)
    return all(one.model.texts[id]) == Array(0..<60) && pieces.allSatisfy { $0.mark == nil } && zip(pieces, pieces.dropFirst()).allSatisfy { $0.to <= $1.from }
}

// A whole file: a few at a time, answers in any order, the text in the right one. Nothing is asked twice and the engine is not used.
do {
    let (one, wire) = wire()
    one.rules.phrases = [Phrase(heard: words[7], written: "名字")]
    wire.answer = { _ in nil }
    one.model.held = true // A dictation does not stop it.
    one.model.add([hour])
    until { wire.open.count == 4 }
    settle(one)
    let id = one.model.items[0].id
    check(wire.open.count == 4 && one.model.items[0].status == .running && one.model.items[0].service == .openai && one.model.items[0].model == "online:openai" && one.model.items[0].stamp == "gpt-transcribe")
    // The first one is slow: what comes behind it waits, and does not pile up.
    let slow = wire.open[0]
    for _ in 0..<20 { if let next = wire.open.last(where: { $0 !== slow }) { wire.good(next) }; settle(one) }
    check(wire.calls.count == 8 && one.model.texts[id]!.blocks.isEmpty && one.model.items[0].position == 0)
    wire.good(slow)
    until { one.model.items[0].position > 100 * rate }
    until { if let next = wire.open.last { wire.good(next) }; return one.model.items[0].status == .done }
    let done = one.model.texts[id]!
    check(wire.most == 4 && wire.asked == 1 && one.calls.isEmpty && wire.calls.allSatisfy { $0.key == "key" && $0.service == .openai } && wire.calls.flatMap(\.words).sorted() == Array(0..<60))
    check(done.blocks.flatMap(\.pieces).allSatisfy { $0.mark == nil && $0.to - $0.from <= Cutter.block } && done.blocks.allSatisfy { $0.tidy && $0.pieces.count == 1 } && done.complete && done.length == 270 * rate && done.position == done.length)
    check(one.text(id).contains("名字") && !one.text(id).contains(words[7]) && done.terms.count == 1)
    settle(one)
    check(stored(one, id) == done && zip(done.blocks, done.blocks.dropFirst()).allSatisfy { $0.to <= $1.from })
}
// A busy service, or one that does not answer once: asked again by itself, and nobody is told.
for problem in [OnlineProblem.busy, .unclear] {
    let (one, wire) = wire()
    var failed = Set<Int>()
    wire.answer = { said in failed.insert(said[0]).inserted ? .failure(problem) : .success(said.map { words[$0] }.joined(separator: "，")) }
    one.model.add([hour])
    until { one.model.items.first?.status == .done }
    check(whole(one, one.model.items[0].id) && wire.calls.count == failed.count * 2)
}
// One stretch fails twice: marked where it is, the rest goes on. No words and other answers are not asked again.
do {
    let (one, wire) = wire()
    var tries = 0
    wire.answer = { said in
        if said.contains(20) { tries += 1; return .failure(.unclear) }
        return said.contains(30) ? .success(" 。") : said.contains(40) ? .failure(.rejected) : .success(said.map { words[$0] }.joined(separator: "，"))
    }
    one.model.add([hour])
    until { one.model.items.first?.status == .done }
    let id = one.model.items[0].id, blocks = one.model.texts[id]!.blocks
    check(tries == 2 && blocks.compactMap { $0.pieces[0].mark } == [.failed, .empty, .failed] && wire.calls.count == blocks.count + 1 && one.model.items[0].complete)
    let place = one.model.texts[id]!.gaps[0]
    // Tried again by the user: that stretch only, and it may fail once more.
    let before = wire.calls.count
    one.model.retry(place)
    until { one.model.retrying.isEmpty && one.model.active == nil }
    check(one.model.notice != nil && one.model.texts[id]!.blocks == blocks && wire.calls.count == before + 2)
    one.model.notice = nil
    wire.answer = { .success($0.map { words[$0] }.joined(separator: "，")) }
    one.model.retry(place)
    until { one.model.retrying.isEmpty && one.model.active == nil }
    settle(one)
    check(wire.calls.last!.words.contains(20) && wire.calls.count == before + 3 && one.model.texts[id]!.gaps.count == 1 && one.model.notice == nil && one.model.items[0].status == .done && stored(one, id) == one.model.texts[id])
    // No credit left while trying again: said on the page, and the transcript stays finished.
    wire.answer = { _ in .failure(.balance) }
    one.model.retry(one.model.texts[id]!.gaps[0])
    until { one.model.retrying.isEmpty && one.model.active == nil }
    check(one.model.notice == .text(OnlineProblem.balance.stops(.openai)) && one.model.items[0].status == .done && one.model.items[0].problem == nil)
}
// What cannot get better by asking again stops at once, keeps what arrived, and goes on with the rest only.
for problem in [OnlineProblem.balance, .key, .offline, .region, .model] {
    let (one, wire) = wire()
    wire.answer = { _ in nil }
    one.model.add([hour])
    until { wire.open.count == 4 }
    let first = wire.open
    // The second one is refused, the others on their way still arrive.
    wire.reply(first[1], .failure(problem))
    settle(one)
    let id = one.model.items[0].id
    check(one.model.items[0].status == .running && wire.calls.count == 4)
    wire.good(first[2]); wire.good(first[0])
    settle(one)
    check(one.model.items[0].status == .running)
    wire.reply(first[3], .failure(problem))
    until { one.model.items[0].status == .stopped }
    settle(one)
    let kept = one.model.texts[id]!
    check(kept.reason == .engine && kept.trouble == problem && one.model.keyed[id] == 1 && wire.calls.count == 4 && one.model.active == nil && stored(one, id) == kept)
    check(kept.blocks.map { $0.pieces[0].mark } == [nil, .failed, nil] && all(kept) == first[0].words + first[2].words && kept.position < 100 * rate)
    let before = wire.calls.count
    wire.answer = { .success($0.map { words[$0] }.joined(separator: "，")) }
    one.model.resume(id)
    until { one.model.items[0].status == .done }
    check(whole(one, id) && one.model.items[0].problem == nil && one.model.retrying.isEmpty)
    // The two that arrived were not sent again.
    check(wire.calls.dropFirst(before).flatMap(\.words).sorted() == (0..<60).filter { !first[0].words.contains($0) && !first[2].words.contains($0) } && wire.asked == 2)
}
// No answer to anything: stops after a few, with nothing marked, because it is all still to come.
do {
    let (one, wire) = wire()
    wire.answer = { _ in .failure(.unclear) }
    one.model.add([hour])
    until { one.model.items.first?.status == .stopped }
    let id = one.model.items[0].id
    check(one.model.items[0].trouble == .unclear && one.model.texts[id]!.blocks.isEmpty && one.model.items[0].position == 0 && wire.calls.count <= 8)
    wire.answer = { .success($0.map { words[$0] }.joined(separator: "，")) }
    one.model.resume(id)
    until { one.model.items[0].status == .done }
    check(whole(one, id))
}
// The key cannot be read. Nothing is sent.
do {
    let (one, wire) = wire()
    wire.key = nil
    one.model.add([hour])
    until { one.model.items.first?.status == .stopped }
    check(one.model.items[0].trouble == .noKey && wire.calls.isEmpty)
}
// Stop, and go on: what is on its way is canceled, late answers change nothing, and nothing is missing or twice.
for at in [0, 1, 3, 5, 8] {
    let (one, wire) = wire()
    wire.answer = { _ in nil }
    one.model.add([hour])
    for _ in 0..<at { until { !wire.open.isEmpty }; wire.good(wire.open.last!); settle(one) }
    until { !wire.open.isEmpty }
    settle(one)
    let id = one.model.items[0].id, late = wire.open
    one.model.stop(id)
    check(wire.canceled == late.count && one.model.items[0].status == .stopped && one.model.items[0].reason == .user && one.model.items[0].problem == nil && one.model.active == nil)
    settle(one)
    let kept = one.model.texts[id]!
    for call in late { call.done(.success("迟到")) }
    settle(one)
    check(one.model.texts[id] == kept && stored(one, id) == kept)
    wire.answer = { .success($0.map { words[$0] }.joined(separator: "，")) }
    one.model.resume(id)
    until { one.model.items[0].status == .done }
    check(whole(one, id), "\(at)")
}
// Each file stays with what it was added for, unless nothing was sent and the user wants files on this Mac now.
do {
    let (one, wire) = wire()
    wire.service = nil
    one.holds = true
    one.model.add([short, long])
    until { one.held.count == 1 }
    wire.service = .openai
    settle(one)
    check(one.model.items[0].status == .running && one.model.items.allSatisfy { $0.service == nil })
    one.holds = false
    one.held.removeFirst()()
    until { one.model.items.allSatisfy { $0.status == .done } }
    check(wire.calls.isEmpty && all(one.model.texts[one.model.items[0].id]) == Array(0..<6))
    wire.answer = { _ in nil }
    one.model.add([hour, short])
    until { wire.open.count == 4 }
    let ids = one.model.items.prefix(2).map(\.id), before = one.calls.count
    check(ids.allSatisfy { one.model.item($0)!.service == .openai })
    wire.service = .deepseek
    wire.answer = { .success($0.map { words[$0] }.joined(separator: "，")) }
    for call in wire.open { wire.good(call) }
    // The second one has not begun when files are to stay here.
    wire.service = nil
    until { one.model.items.allSatisfy { $0.status == .done } }
    check(whole(one, ids[0]) && wire.calls.allSatisfy { $0.service == .openai } && wire.calls.flatMap(\.words).count == 60)
    check(one.model.item(ids[1])!.service == nil && one.model.item(ids[1])!.model == "qwen" && one.calls.count > before)
}
// Left as it is: counts as finished with what is there.
do {
    let name = UUID().uuidString, (one, wire) = wire(name)
    wire.answer = { $0.contains(30) ? .failure(.balance) : .success($0.map { words[$0] }.joined(separator: "，")) }
    one.model.add([hour])
    until { one.model.items.first?.status == .stopped }
    settle(one)
    let id = one.model.items[0].id
    // The reason is still known after the app was quit.
    let two = bench(name)
    until { two.model.texts[id] != nil }
    check(two.model.items[0].trouble == .balance && two.model.items[0].service == .openai && two.model.keyed[id] == nil)
    one.model.leave(id)
    settle(one)
    let left = one.model.texts[id]!
    check(left.status == .done && left.complete && left.problem == nil && left.length == left.position && !left.blocks.isEmpty && stored(one, id) == left)
}
// Deleted while on its way, and quitting: nothing more is sent.
do {
    let (one, wire) = wire()
    wire.answer = { _ in nil }
    one.model.add([hour])
    until { wire.open.count == 4 }
    let late = wire.open
    one.model.remove(one.model.items[0].id)
    settle(one)
    check(one.model.items.isEmpty && wire.canceled == 4 && one.model.active == nil)
    for call in late { call.done(.success("迟到")) }
    settle(one)
    check(one.model.items.isEmpty && wire.calls.count == 4)
    one.model.add([hour])
    until { wire.open.count == 4 }
    one.model.shutdown {}
    for call in wire.open { wire.good(call) }
    settle(one)
    check(wire.calls.count == 8)
    // The user stayed after all.
    wire.answer = { .success($0.map { words[$0] }.joined(separator: "，")) }
    one.model.reopen()
    until { one.model.items[0].status == .done }
    check(whole(one, one.model.items[0].id))
}
// The file goes bad in the middle, or is gone when a gap is tried again.
do {
    let (one, wire) = wire(), copy = root.appendingPathComponent("会走.wav")
    try FileManager.default.copyItem(at: hour, to: copy)
    wire.answer = { $0.contains(20) ? .failure(.rejected) : .success($0.map { words[$0] }.joined(separator: "，")) }
    one.model.add([copy])
    until { one.model.items.first?.status == .done }
    try FileManager.default.removeItem(at: copy)
    let before = wire.calls.count
    one.model.retry(one.model.texts[one.model.items[0].id]!.gaps[0])
    until { one.model.retrying.isEmpty && one.model.active == nil }
    check(wire.calls.count == before && one.model.notice == .text(L("找不到原来的音频，不能重试。")))
}

// MARK: The dictionary

func select(_ row: TranscriptRow, _ text: String) -> NSRange { (row.text as NSString).range(of: text) }
do {
    let one = bench()
    let said = ["高峰主持会议", "大家避开高峰出行", "高峰期别来", "看 https://a.com/高峰 就行", "林。月来了", "高山 Lin 和 linux"]
    one.answer = { $0.count == 1 ? .text(said[$0[0]] + "。", partial: false) : .nothing }
    one.rules.phrases = [Phrase(heard: "高峰期", written: "高峰时段")]
    one.model.add([short])
    until { one.model.items.first?.status == .done }
    let id = one.model.items[0].id
    func row() -> TranscriptRow { one.model.texts[id]!.rows()[0] }
    let before = row().text
    check(before.contains("高峰时段别来"))
    one.model.offer(id, row(), select(row(), "高峰主持").location == 0 ? NSRange(location: 0, length: 2) : NSRange())
    check(one.model.review?.phrase.heard == "高峰")
    one.model.write("高枫")
    let shown = one.model.review!.changes
    // Both places are listed, also the one that should not change. Longer entries and addresses are left out.
    check(shown.count == 2 && shown.allSatisfy { $0.old == "高峰" && $0.new == "高枫" } && shown[1].before.hasSuffix("避开") && shown[1].after.hasPrefix("出行"))
    check(one.text(id) == before && one.rules.phrases.count == 1)
    one.model.review = nil
    check(one.text(id) == before)
    // The dictionary changed after the list was shown: look again. An entry of someone else is not taken over.
    one.model.offer(id, row(), NSRange(location: 0, length: 2))
    one.model.write("高枫")
    one.rules.phrases.append(Phrase(heard: "出行", written: "旅行"))
    one.model.confirm()
    settle(one)
    check(one.text(id).contains("高枫主持会议") && one.text(id).contains("避开高枫出行") && one.text(id).contains("高峰时段") && one.text(id).contains("a.com/高峰") && one.model.notice == .saved(2))
    check(one.rules.phrases.map(\.heard) == ["高峰", "高峰期", "出行"] && stored(one, id) == one.model.texts[id])
    check(one.model.texts[id]!.written(markdown: false, times: false).contains("避开高枫出行"))
    // What cannot be added says why.
    func refuses(_ range: NSRange) -> Bool { one.model.offer(id, row(), range); return one.model.review == nil && one.model.notice != nil }
    check(refuses(select(row(), "高枫")) && refuses(select(row(), "枫主")) && refuses(select(row(), "主")) && refuses(select(row(), "会议。大")))
    let address = select(row(), "a.com/高峰")
    check(refuses(NSRange(location: address.location + 6, length: 2)) && refuses(select(row(), "inux")) && refuses(NSRange(location: 0, length: 0)))
    check(refuses(select(row(), "出行"))) // Already an entry.
    one.model.offer(id, row(), select(row(), "Lin"))
    one.model.write("Lynn")
    check(one.model.review!.changes.count == 1)
    // The dictionary cannot be written: neither changes.
    one.keepsRules = false
    let text = one.text(id)
    one.model.confirm()
    settle(one)
    check(one.model.review?.problem != nil && one.text(id) == text && one.rules.phrases.count == 3)
    // The entry is saved, this text is not. Only the text is tried again.
    one.keepsRules = true
    one.store.refuses = { true }
    one.model.confirm()
    settle(one)
    check(one.model.notice == .kept("Lynn") && one.text(id) == text && one.rules.phrases.count == 4 && stored(one, id)!.terms.count == 2)
    one.store.refuses = { false }
    one.model.applyAgain(id)
    settle(one)
    check(one.text(id).contains("Lynn 和 linux") && one.rules.phrases.count == 4 && one.model.notice == .saved(1) && stored(one, id)!.terms.count == 3)
    // Without the entries the recognized text is back, also after the app was started again.
    one.rules.phrases = []
    one.model.reapply(id)
    check(one.model.review?.kind == .reapply && one.model.review!.changes.count == 4)
    one.model.confirm()
    settle(one)
    check(one.text(id).contains("高峰主持会议") && one.text(id).contains("高峰期") && stored(one, id)!.terms.isEmpty)
    one.model.reapply(id)
    check(one.model.review == nil && one.model.notice != nil)
    one.rules.useDictionary = false
    one.model.offer(id, row(), NSRange(location: 0, length: 2))
    check(one.model.review == nil && one.model.notice == .off)
    one.model.reapply(id)
    check(one.model.notice == .off)
}
// The list was shown, then the text itself changed: it is shown again instead of written.
do {
    let one = bench()
    one.model.add([long])
    until { one.model.items.first?.status == .done }
    let id = one.model.items[0].id
    let row = one.model.texts[id]!.rows()[0]
    one.model.offer(id, row, NSRange(location: 0, length: 3))
    one.model.write("甲")
    one.model.review!.changes = []
    one.model.confirm()
    check(one.model.review?.moved == true && one.model.review!.changes.count == 1 && one.rules.phrases.isEmpty)
    one.model.confirm()
    settle(one)
    check(one.text(id).hasPrefix("甲"))
}
// Going on with another dictionary asks first, and one text never mixes two.
do {
    let one = bench()
    one.holds = true
    one.rules.phrases = [Phrase(heard: words[0], written: "甲甲")]
    one.model.add([short])
    for _ in 0..<3 { until { one.held.count == 1 }; one.held.removeFirst()() }
    until { one.held.count == 1 }
    let id = one.model.items[0].id
    one.model.stop(id)
    one.held.removeFirst()()
    one.holds = false
    one.rules.phrases = [Phrase(heard: words[1], written: "乙乙"), Phrase(heard: words[4], written: "戊戊")]
    let before = one.text(id)
    one.model.resume(id)
    check(one.model.review?.kind == .resume && one.model.review!.changes.count == 2)
    one.model.review = nil
    settle(one)
    check(one.model.items[0].status == .stopped && one.text(id) == before)
    one.model.resume(id)
    one.model.confirm()
    until { one.model.items[0].status == .done }
    let text = one.text(id)
    check(text.contains(words[0]) && text.contains("乙乙") && text.contains("戊戊") && !text.contains("甲甲"))
    // Added while it is being transcribed: also in what follows.
    one.holds = true
    one.model.add([short])
    for _ in 0..<2 { until { one.held.count == 1 }; one.held.removeFirst()() }
    until { one.held.count == 1 }
    let next = one.model.items[0].id
    one.model.offer(next, one.model.texts[next]!.rows()[0], NSRange(location: 0, length: 3))
    one.model.write("子子")
    one.model.confirm()
    one.holds = false
    one.held.removeFirst()()
    until { one.model.items[0].status == .done }
    check(one.text(next).contains("子子") && one.text(next).contains("乙乙") && all(one.model.texts[next]).count == 6)
    check(one.model.texts[id] == nil) // Not on the page, so not in memory.
    one.model.selected = id
    settle(one)
    check(one.text(id) == text)
}
// Files that cannot be read stay as they are. 200 long ones open quickly.
do {
    let name = UUID().uuidString, one = bench(name)
    one.model.add([long])
    until { one.model.items.first?.status == .done }
    settle(one)
    var many = one.model.texts[one.model.items[0].id]!
    many.blocks = (0..<80).flatMap { _ in many.blocks }
    many.blocks = Array(many.blocks.prefix(240))
    for index in 0..<200 { many.id = UUID(); many.added = Date(timeIntervalSince1970: Double(index)); try JSONEncoder().encode(many).write(to: one.store.url(many.id)) }
    let bad = one.store.folder.appendingPathComponent(UUID().uuidString + ".json"), newer = one.store.folder.appendingPathComponent(UUID().uuidString + ".json")
    try Data("{\"format\":1,".utf8).write(to: bad)
    try Data("{\"format\":2}".utf8).write(to: newer)
    let two = Bench(root.appendingPathComponent(name)), began = Date()
    var open = false
    two.model.open { open = true }
    until { open }
    let took = Date().timeIntervalSince(began)
    check(two.model.items.count == 201 && two.model.unreadable == 2 && two.model.items.allSatisfy { $0.blocks.isEmpty })
    check(FileManager.default.fileExists(atPath: bad.path) && FileManager.default.fileExists(atPath: newer.path))
    print(String(format: "Opened 201 transcripts in %.2f s", took))
}
// Quitting waits for the writes and can be taken back.
do {
    let one = bench()
    one.holds = true
    one.model.add([short, short])
    until { one.held.count == 1 }
    var ready = false
    one.model.shutdown { ready = true }
    until { ready }
    one.answer = { _ in .stopped }
    one.held.removeFirst()()
    settle(one)
    check(one.held.isEmpty && one.cancels == 1)
    one.answer = { _ in nil }
    one.holds = false
    one.model.reopen()
    until { one.model.items.allSatisfy { $0.status == .done } }
    check(one.model.items.allSatisfy { all(stored(one, $0.id)) == Array(0..<6) })
}

// Searching: names at once, texts as they are shown, only the last words count, and nothing is changed.
do {
    TranscribeModel.delay = 0.01
    let one = bench()
    one.rules.phrases = [Phrase(heard: words[30], written: "Café Nord")]
    one.model.add([long, short])
    until { one.model.items.count == 2 && one.model.items.allSatisfy { $0.status == .done } }
    settle(one)
    let far = one.model.items.first { $0.name == "会议.wav" }!.id, near = one.model.items.first { $0.name == "短.wav" }!.id
    try Data("{".utf8).write(to: one.store.folder.appendingPathComponent(UUID().uuidString + ".json"))
    func found(_ words: String) -> Set<UUID> { one.model.query = words; until { !one.model.searching }; return Set(one.model.shown.map(\.id)) }
    for page in [far, near] {
        one.model.selected = page
        settle(one)
        check(found("cafe nord") == [far] && found("  ＣＡＦÉ ") == [far] && found(words[2]) == [far, near] && found(words[40]) == [far])
        // The word as it was heard is not on the page.
        check(found(words[30]).isEmpty && one.model.selected == page)
    }
    one.model.query = "短"
    check(one.model.shown.map(\.id).contains(near) && one.model.searching)
    one.model.query = words[40]
    one.model.query = "没有这样的话"
    until { !one.model.searching }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
    check(one.model.shown.isEmpty)
    check(found(words[2]).count == 2)
    one.model.remove(near)
    until { one.model.items.count == 1 }
    check(one.model.shown.map(\.id) == [far])
    one.model.query = " \n"
    check(one.model.shown.count == 1 && !one.model.searching)
    // New files are always to be seen.
    one.model.query = "没有这样的话"
    one.model.add([short])
    until { one.model.items.count == 2 }
    check(one.model.query.isEmpty && one.model.shown.count == 2)
    until { one.model.active == nil }
}
print("Passed \(checks) transcription checks")
