/* T26: C99 micro-benchmark for the mecari C ABI (binary size vs speed
 * budget, see docs/tasks/T26.md). Built by the exported CMake exactly like
 * mecari_smoke and links the mecari_for_dart library.
 *
 * Usage: mecari_bench <model_path> [iterations=50]
 *
 * stdout carries one key=value per line (for script parsing):
 *   load_ms=...         wall time of mecari_engine_load_model_file
 *   analyze_us_avg=...  average of one analyze + analysis_free cycle on
 *                       the built-in ~330-char Japanese sample, in
 *                       microseconds: 3 warm-up calls, then `iterations`
 *                       timed calls
 *   tokens=...          token count the model produces for the sample
 *
 * The sample repeats the upstream web-demo example sentence
 * (mecari/web_demo/index.html textarea) 18 times; the model id is the
 * model file stem (mecari_readings.bin.xz -> mecari_readings).
 */
/* POSIX.1-2001: clock_gettime (POSIX.1b) + snprintf; glibc shows snprintf
 * at any POSIX level but Darwin hides it below 200112. */
#define _POSIX_C_SOURCE 200112L

#include "mecari_c_api.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

/* 18 x (18 chars + newline) = 342 bytes, ~330 characters. */
#define SENTENCE_REPEAT 18
static const char kSentence[] = "３月１日は日曜日で祝日晴れの日でした";
static char sample[SENTENCE_REPEAT * (sizeof(kSentence) + 1) + 1];

static char model_id[512];

static double now_sec(void) {
  struct timespec ts;
  if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0.0;
  return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

/* Model ids are the model file stem (AGENTS.md): strip the directory and
 * the .bin.xz / .bin suffix. Accepts both / and \ separators. */
static const char* model_id_from_path(const char* path) {
  const char* base = path;
  for (const char* p = path; *p != '\0'; p++) {
    if (*p == '/' || *p == '\\') base = p + 1;
  }
  snprintf(model_id, sizeof(model_id), "%s", base);
  const size_t n = strlen(model_id);
  if (n > 7 && strcmp(model_id + n - 7, ".bin.xz") == 0) {
    model_id[n - 7] = '\0';
  } else if (n > 4 && strcmp(model_id + n - 4, ".bin") == 0) {
    model_id[n - 4] = '\0';
  }
  return model_id;
}

/* "surface": appears exactly once per token in the analysis JSON
 * ("normalized_surface": does not match: no quote before 'surface'). */
static int count_tokens(const char* json) {
  int count = 0;
  const char* p = json;
  while ((p = strstr(p, "\"surface\":")) != NULL) {
    count++;
    p += strlen("\"surface\":");
  }
  return count;
}

int main(int argc, char** argv) {
  if (argc < 2 || argc > 3) {
    fprintf(stderr, "usage: mecari_bench <model_path> [iterations=50]\n");
    return 2;
  }
  const char* model_path = argv[1];
  const int iterations = argc == 3 ? atoi(argv[2]) : 50;
  if (iterations < 1) {
    fprintf(stderr, "mecari_bench: iterations must be >= 1\n");
    return 2;
  }
  const char* id = model_id_from_path(model_path);

  sample[0] = '\0';
  for (int i = 0; i < SENTENCE_REPEAT; i++) {
    strcat(sample, kSentence);
    strcat(sample, "\n");
  }
  const size_t sample_len = strlen(sample);
  fprintf(stderr, "mecari_bench: model=%s id=%s iterations=%d sample=%zu bytes\n",
          model_path, id, iterations, sample_len);

  MecariEngine* engine = mecari_engine_new();
  MecariAnalysis* analysis = NULL;
  char* err = NULL;

  double t0 = now_sec();
  int32_t code = mecari_engine_load_model_file(engine, id, model_path, &err);
  const double load_ms = (now_sec() - t0) * 1000.0;
  if (code != 0) {
    fprintf(stderr, "mecari_bench: load_model_file(%s) failed: %s\n", model_path,
            err != NULL ? err : "(null)");
    mecari_string_free(err);
    mecari_engine_free(engine);
    return 1;
  }
  mecari_string_free(err);
  err = NULL;

  /* Token count from one untimed analysis. */
  code = mecari_engine_analyze(engine, id, sample, sample_len, &analysis, &err);
  if (code != 0 || analysis == NULL) {
    fprintf(stderr, "mecari_bench: analyze failed: %s\n",
            err != NULL ? err : "(null)");
    mecari_string_free(err);
    mecari_engine_free(engine);
    return 1;
  }
  mecari_string_free(err);
  err = NULL;
  char* json = mecari_analysis_to_json(analysis);
  if (json == NULL) {
    fprintf(stderr, "mecari_bench: analysis_to_json returned NULL\n");
    mecari_analysis_free(analysis);
    mecari_engine_free(engine);
    return 1;
  }
  const int tokens = count_tokens(json);
  mecari_string_free(json);
  mecari_analysis_free(analysis);
  analysis = NULL;

  /* 3 warm-up cycles, then `iterations` timed analyze+free cycles. */
  for (int i = 0; i < 3; i++) {
    code = mecari_engine_analyze(engine, id, sample, sample_len, &analysis, &err);
    if (code != 0 || analysis == NULL) {
      fprintf(stderr, "mecari_bench: warm-up analyze failed: %s\n",
              err != NULL ? err : "(null)");
      mecari_string_free(err);
      mecari_engine_free(engine);
      return 1;
    }
    mecari_string_free(err);
    mecari_analysis_free(analysis);
  }
  double total_sec = 0.0;
  for (int i = 0; i < iterations; i++) {
    t0 = now_sec();
    code = mecari_engine_analyze(engine, id, sample, sample_len, &analysis, &err);
    if (code != 0 || analysis == NULL) {
      fprintf(stderr, "mecari_bench: analyze failed: %s\n",
              err != NULL ? err : "(null)");
      mecari_string_free(err);
      mecari_engine_free(engine);
      return 1;
    }
    mecari_analysis_free(analysis);
    total_sec += now_sec() - t0;
  }
  mecari_engine_free(engine);

  printf("load_ms=%.2f\n", load_ms);
  printf("analyze_us_avg=%.1f\n", total_sec / (double)iterations * 1e6);
  printf("tokens=%d\n", tokens);
  return 0;
}
