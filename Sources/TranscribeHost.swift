import Foundation

extension TranscribeModel {
    /// A piece on the queue that dictation uses. It counts as a failure only if it was not told to stop.
    static func recognize(_ audio: [Float], _ model: SpeechModel, _ recognizer: Recognizer, _ queue: DispatchQueue, _ done: @escaping (Heard) -> Void) {
        queue.async {
            let heard: Heard
            do {
                let result = try recognizer.transcribe(piece: audio, model: model)
                heard = .text(result.text, partial: result.incomplete)
            } catch is Recognizer.Stopped { heard = .stopped }
            catch is NoWords { heard = .nothing }
            catch { heard = .failed }
            DispatchQueue.main.async { done(heard) }
        }
    }
}
