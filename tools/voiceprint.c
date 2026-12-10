// bolo-voiceprint: turns stretches of a 16 kHz WAV into speaker voiceprints (embeddings), one line each.
//   bolo-voiceprint MODEL WAV                       -> "all v1 v2 ..." for the whole file
//   bolo-voiceprint MODEL WAV label:s-e,s-e ...     -> one line per label, times in milliseconds
// Bolo runs it as its own process so a crash in the speech library can't take the app down.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "sherpa-onnx/c-api/c-api.h"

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
