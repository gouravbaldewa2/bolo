// bolo-voiceprint: turns stretches of a 16 kHz WAV into speaker voiceprints (embeddings), one line each.
//   bolo-voiceprint MODEL WAV                       -> "all v1 v2 ..." for the whole file
//   bolo-voiceprint MODEL WAV label:s-e,s-e ...     -> one line per label, times in milliseconds
// Bolo runs it as its own process so a crash in the speech library can't take the app down.
//
// It loads the speech library (sherpa-onnx) when it runs rather than linking it, so Bolo can be built before
// the library is downloaded. The few types below mirror sherpa-onnx v2.0.4's c-api.h.
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct SherpaOnnxOnlineStream SherpaOnnxOnlineStream;
typedef struct SherpaOnnxSpeakerEmbeddingExtractor SherpaOnnxSpeakerEmbeddingExtractor;
typedef struct SherpaOnnxSpeakerEmbeddingExtractorConfig {
    const char *model;
    int32_t num_threads;
    int32_t debug;
    const char *provider;
} SherpaOnnxSpeakerEmbeddingExtractorConfig;
typedef struct SherpaOnnxWave {
    const float *samples;
    int32_t sample_rate;
    int32_t num_samples;
} SherpaOnnxWave;

static const SherpaOnnxSpeakerEmbeddingExtractor *(*SherpaOnnxCreateSpeakerEmbeddingExtractor)(const SherpaOnnxSpeakerEmbeddingExtractorConfig *);
static void (*SherpaOnnxDestroySpeakerEmbeddingExtractor)(const SherpaOnnxSpeakerEmbeddingExtractor *);
static int32_t (*SherpaOnnxSpeakerEmbeddingExtractorDim)(const SherpaOnnxSpeakerEmbeddingExtractor *);
static const SherpaOnnxOnlineStream *(*SherpaOnnxSpeakerEmbeddingExtractorCreateStream)(const SherpaOnnxSpeakerEmbeddingExtractor *);
static int32_t (*SherpaOnnxSpeakerEmbeddingExtractorIsReady)(const SherpaOnnxSpeakerEmbeddingExtractor *, const SherpaOnnxOnlineStream *);
static const float *(*SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding)(const SherpaOnnxSpeakerEmbeddingExtractor *, const SherpaOnnxOnlineStream *);
static void (*SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding)(const float *);
static void (*SherpaOnnxOnlineStreamAcceptWaveform)(const SherpaOnnxOnlineStream *, int32_t, const float *, int32_t);
static void (*SherpaOnnxOnlineStreamInputFinished)(const SherpaOnnxOnlineStream *);
static void (*SherpaOnnxDestroyOnlineStream)(const SherpaOnnxOnlineStream *);
static const SherpaOnnxWave *(*SherpaOnnxReadWave)(const char *);
static void (*SherpaOnnxFreeWave)(const SherpaOnnxWave *);

static int load_library(void) {
    // Bolo sets DYLD_FALLBACK_LIBRARY_PATH to the library's folder; the home-folder path covers running it by hand.
    void *lib = dlopen("libsherpa-onnx-c-api.dylib", RTLD_NOW);
    if (!lib && getenv("HOME")) {
        char path[2048];
        snprintf(path, sizeof path, "%s/Library/Application Support/Bolo/speakers/sherpa-onnx-v2.0.4-osx-arm64-shared/lib/libsherpa-onnx-c-api.dylib", getenv("HOME"));
        lib = dlopen(path, RTLD_NOW);
    }
    if (!lib) { fprintf(stderr, "could not load the speech library: %s\n", dlerror()); return 0; }
#define LOAD(fn) if (!(*(void **)&fn = dlsym(lib, #fn))) { fprintf(stderr, "speech library is missing %s\n", #fn); return 0; }
    LOAD(SherpaOnnxCreateSpeakerEmbeddingExtractor) LOAD(SherpaOnnxDestroySpeakerEmbeddingExtractor)
    LOAD(SherpaOnnxSpeakerEmbeddingExtractorDim) LOAD(SherpaOnnxSpeakerEmbeddingExtractorCreateStream)
    LOAD(SherpaOnnxSpeakerEmbeddingExtractorIsReady) LOAD(SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding)
    LOAD(SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding) LOAD(SherpaOnnxOnlineStreamAcceptWaveform)
    LOAD(SherpaOnnxOnlineStreamInputFinished) LOAD(SherpaOnnxDestroyOnlineStream)
    LOAD(SherpaOnnxReadWave) LOAD(SherpaOnnxFreeWave)
#undef LOAD
    return 1;
}

static void print_embedding(const SherpaOnnxSpeakerEmbeddingExtractor *ex, const char *label, int rate, const float *s, int n) {
    if (n < rate * 1.5) { fprintf(stderr, "%s: under 1.5 s of audio, skipped\n", label); return; }
    const SherpaOnnxOnlineStream *st = SherpaOnnxSpeakerEmbeddingExtractorCreateStream(ex);
    SherpaOnnxOnlineStreamAcceptWaveform(st, rate, s, n);
    SherpaOnnxOnlineStreamInputFinished(st);
    if (SherpaOnnxSpeakerEmbeddingExtractorIsReady(ex, st)) {
        const float *v = SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding(ex, st);
        int dim = SherpaOnnxSpeakerEmbeddingExtractorDim(ex);
        printf("%s", label);
        for (int i = 0; i < dim; i++) printf(" %.6f", v[i]);
        printf("\n");
        SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding(v);
    }
    SherpaOnnxDestroyOnlineStream(st);
}

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "usage: %s MODEL WAV [label:startMs-endMs,...]...\n", argv[0]); return 2; }
    if (!load_library()) return 5;
    SherpaOnnxSpeakerEmbeddingExtractorConfig cfg;
    memset(&cfg, 0, sizeof cfg);
    cfg.model = argv[1]; cfg.num_threads = 4; cfg.provider = "cpu";
    const SherpaOnnxSpeakerEmbeddingExtractor *ex = SherpaOnnxCreateSpeakerEmbeddingExtractor(&cfg);
    if (!ex) { fprintf(stderr, "could not load the voiceprint model\n"); return 3; }
    const SherpaOnnxWave *w = SherpaOnnxReadWave(argv[2]);
    if (!w) { fprintf(stderr, "could not read %s\n", argv[2]); return 4; }
    if (argc == 3) print_embedding(ex, "all", w->sample_rate, w->samples, w->num_samples);
    for (int a = 3; a < argc; a++) {
        char *spec = strdup(argv[a]), *colon = strchr(spec, ':');
        if (!colon) { free(spec); continue; }
        *colon = 0;
        float *buf = malloc(sizeof(float) * (size_t)w->num_samples);
        int n = 0;
        for (char *r = strtok(colon + 1, ","); r; r = strtok(NULL, ",")) {
            long s = 0, e = 0;
            if (sscanf(r, "%ld-%ld", &s, &e) != 2) continue;
            long i0 = s * w->sample_rate / 1000, i1 = e * w->sample_rate / 1000;
            if (i0 < 0) i0 = 0;
            if (i1 > w->num_samples) i1 = w->num_samples;
            for (long i = i0; i < i1; i++) buf[n++] = w->samples[i];
        }
        print_embedding(ex, spec, w->sample_rate, buf, n);
        free(buf); free(spec);
    }
    SherpaOnnxFreeWave(w);
    SherpaOnnxDestroySpeakerEmbeddingExtractor(ex);
    return 0;
}
