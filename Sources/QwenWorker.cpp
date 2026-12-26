// Isolate transcribe.cpp's static ggml from Homebrew Whisper's ggml.
// One local pipe per app instance. Length-prefixed PCM in, UTF-8 out.
#include <transcribe.h>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    transcribe_session *session = nullptr;
    if (transcribe_open(argv[1], nullptr, nullptr, &session) != TRANSCRIBE_OK) return 3;
    uint32_t frames;
    while (fread(&frames, sizeof(frames), 1, stdin) == 1) {
        if (!frames || frames > 16000 * 330) break;
        std::vector<float> pcm(frames);
        if (fread(pcm.data(), sizeof(float), frames, stdin) != frames) break;
        const auto status = transcribe_run(session, pcm.data(), frames, nullptr);
        // Both codes keep a readable partial transcript. Flag it so the app never pastes it as complete.
        const bool incomplete = status == TRANSCRIBE_ERR_OUTPUT_TRUNCATED || status == TRANSCRIBE_ERR_OUTPUT_REPETITION;
        if (status != TRANSCRIBE_OK && !incomplete) break;
        const char *text = transcribe_full_text(session);
        uint32_t n = text ? (uint32_t)strlen(text) : 0;
        const uint32_t header = n | (incomplete ? 0x80000000u : 0u);
        if (fwrite(&header, sizeof(header), 1, stdout) != 1 ||
            (n && fwrite(text, 1, n, stdout) != n) || fflush(stdout)) break;
    }
    transcribe_close(session);
    return 0;
}
