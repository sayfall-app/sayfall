// Test double for the few transcribe.cpp calls used by QwenWorker.cpp.
// The file name passed as the model selects the behavior. No model is loaded.
#pragma once
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <unistd.h>

enum transcribe_status { TRANSCRIBE_OK = 0, TRANSCRIBE_ERR_BACKEND = 5,
                         TRANSCRIBE_ERR_OUTPUT_TRUNCATED = 18, TRANSCRIBE_ERR_OUTPUT_REPETITION = 19 };
struct transcribe_session { const char *scenario; int starts; };

inline transcribe_status transcribe_open(const char *path, const void *, const void *, transcribe_session **out) {
    static transcribe_session session;
    const char *slash = strrchr(path, '/');
    session.scenario = slash ? slash + 1 : path;
    *out = &session;
    // An existing file as the model counts the starts, so a scenario can fail only the first time.
    session.starts = 0;
    if (FILE *file = fopen(path, "r+")) {
        fseek(file, 0, SEEK_END);
        session.starts = (int)ftell(file) + 1;
        fputc('x', file);
        fclose(file);
    }
    return strcmp(session.scenario, "no-model") ? TRANSCRIBE_OK : TRANSCRIBE_ERR_BACKEND;
}
inline transcribe_status transcribe_run(transcribe_session *s, const float *, int, const void *) {
    if (!strcmp(s->scenario, "crash") || (!strcmp(s->scenario, "crash-once") && s->starts == 1)) _Exit(9);
    if (!strcmp(s->scenario, "backend-once") && s->starts == 1) return TRANSCRIBE_ERR_BACKEND;
    if (!strcmp(s->scenario, "hang")) for (;;) sleep(1);
    if (!strcmp(s->scenario, "backend")) return TRANSCRIBE_ERR_BACKEND;
    if (!strcmp(s->scenario, "truncated") || !strcmp(s->scenario, "truncated-empty")) return TRANSCRIBE_ERR_OUTPUT_TRUNCATED;
    if (!strcmp(s->scenario, "repetition")) return TRANSCRIBE_ERR_OUTPUT_REPETITION;
    return TRANSCRIBE_OK;
}
inline const char *transcribe_full_text(transcribe_session *s) {
    if (!strcmp(s->scenario, "truncated-empty")) return "";
    return !strcmp(s->scenario, "truncated") || !strcmp(s->scenario, "repetition") ? "前半段" : "完整文字";
}
inline void transcribe_close(transcribe_session *) {}
