// Private pipe worker for Qwen3.5. No network listener or transcript files.
// Each request is independent; only the model stays loaded between requests.
#include <llama.h>
#include <ggml-backend.h>
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

static constexpr int batchSize = 256;
static constexpr int contextSize = 2048;

static std::string complete(llama_context *ctx, const llama_vocab *vocab,
                            llama_batch_ext *batch, llama_sampler *sampler,
                            const std::string &prompt) {
    std::vector<llama_token> tokens(contextSize);
    const int count = llama_tokenize(vocab, prompt.data(), (int)prompt.size(),
                                     tokens.data(), contextSize, false, true);
    if (count <= 0 || count > 1400) return {};
    llama_sampler_reset(sampler);
    int pos = 0;
    auto decode = [&](const llama_token *ids, int n) {
        llama_batch_ext_clear(batch);
        for (int i = 0; i < n; ++i) {
            int idx = llama_batch_ext_add_token(batch, 0, ids[i]);
            if (idx < 0 || !llama_batch_ext_set_pos(batch, idx, &pos) ||
                !llama_batch_ext_set_output_logits(batch, idx, i == n-1)) return false;
            ++pos;
        }
        return llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch) == 0;
    };
    for (int i = 0; i < count; i += batchSize) {
        if (!decode(tokens.data()+i, std::min(batchSize, count-i))) return {};
    }
    std::string text;
    for (int i = 0; i < std::min(600, count + 32); ++i) {
        const llama_token id = llama_sampler_sample(sampler, ctx, -1);
        if (llama_vocab_is_eog(vocab, id)) return text;
        char bytes[512];
        int n = llama_token_to_piece(vocab, id, bytes, sizeof(bytes), 0, false);
        if (n <= 0) return {};
        text.append(bytes, n);
        if (!decode(&id, 1)) return {};
    }
    return {}; // Never paste a truncated completion.
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    if (!ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU)) return 3;
    llama_backend_init();
    auto mp = llama_model_default_params();
    mp.n_gpu_layers = 99;
    llama_model *model = llama_model_load_from_file(argv[1], mp);
    if (!model) return 4;
    auto cp = llama_context_default_params();
    cp.n_ctx = contextSize;
    cp.n_batch = batchSize;
    cp.n_ubatch = 128;
    cp.n_threads = cp.n_threads_batch = 4;
    llama_context *ctx = llama_init_from_model(model, cp);
    if (!ctx) return 5;
    auto *batch = llama_batch_ext_init(ctx);
    auto *sampler = llama_sampler_init_greedy();
    if (!batch || !sampler) return 6;
    uint32_t len;
    while (fread(&len, sizeof(len), 1, stdin) == 1 && len > 0 && len <= 16384) {
        std::string prompt(len, 0);
        if (fread(prompt.data(), 1, len, stdin) != len) break;
        const auto output = complete(ctx, llama_model_get_vocab(model), batch, sampler, prompt);
        llama_memory_clear(llama_get_memory(ctx), true);
        uint32_t n = (uint32_t)output.size();
        if (fwrite(&n, sizeof(n), 1, stdout) != 1 ||
            (n && fwrite(output.data(), 1, n, stdout) != n) || fflush(stdout)) break;
    }
    llama_sampler_free(sampler);
    llama_batch_ext_free(batch);
    llama_free(ctx);
    llama_model_free(model);
    llama_backend_free();
}
