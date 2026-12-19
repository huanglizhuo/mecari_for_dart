/* T03: pure C99 smoke test for the mecari C ABI (reused by T05-T08 on every
 * platform).
 *
 * Usage: mecari_smoke [models_dir]  (models dir also read from the
 * MECARI_MODELS_DIR environment variable).
 *
 * On success the last line printed is "MECARI SMOKE OK".
 */
/* POSIX.1-2001: clock_gettime (POSIX.1b) + snprintf; glibc shows snprintf
 * at any POSIX level but Darwin hides it below 200112. */
#define _POSIX_C_SOURCE 200112L

#include "mecari_c_api.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int num_failures = 0;

static void check(int cond, const char* msg) {
  if (cond) {
    printf("ok: %s\n", msg);
  } else {
    printf("FAIL: %s\n", msg);
    num_failures++;
  }
}

static double now_ms(void) {
  struct timespec ts;
  if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0.0;
  return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1000000.0;
}

static int file_exists(const char* path) {
  FILE* f = fopen(path, "rb");
  if (f == NULL) return 0;
  fclose(f);
  return 1;
}

static unsigned char* read_file(const char* path, size_t* size_out) {
  FILE* f = fopen(path, "rb");
  if (f == NULL) return NULL;
  if (fseek(f, 0, SEEK_END) != 0) {
    fclose(f);
    return NULL;
  }
  const long size = ftell(f);
  if (size < 0) {
    fclose(f);
    return NULL;
  }
  rewind(f);
  unsigned char* buf = malloc(size > 0 ? (size_t)size : 1);
  if (buf == NULL) {
    fclose(f);
    return NULL;
  }
  if (size > 0 && fread(buf, 1, (size_t)size, f) != (size_t)size) {
    free(buf);
    fclose(f);
    return NULL;
  }
  fclose(f);
  *size_out = (size_t)size;
  return buf;
}

/* Returns a pointer just past the opening quote of the `occurrence`-th
 * (0-based) "key":"value" string value in `json`, or NULL. Only used on the
 * JSON emitted by mecari_analysis_to_json: keys are matched literally (no
 * key is a suffix of another) and values never contain unescaped quotes. */
static const char* json_value_begin(const char* json, const char* key,
                                    int occurrence) {
  char pattern[128];
  snprintf(pattern, sizeof(pattern), "\"%s\":\"", key);
  const char* p = json;
  for (int i = 0; i <= occurrence; i++) {
    p = strstr(p, pattern);
    if (p == NULL) return NULL;
    p += strlen(pattern);
  }
  return p;
}

/* Copies the string value of the `occurrence`-th "key" entry (unescaping
 * just \" and \\, the only escapes mecari_analysis_to_json emits for the
 * inputs tested here) into a malloc'd buffer, or NULL if absent. */
static char* json_dup_string(const char* json, const char* key,
                             int occurrence) {
  const char* p = json_value_begin(json, key, occurrence);
  if (p == NULL) return NULL;
  char* out = malloc(strlen(p) + 1);
  if (out == NULL) return NULL;
  size_t n = 0, w = 0;
  while (p[n] != '\0' && p[n] != '"') {
    if (p[n] == '\\' && (p[n + 1] == '"' || p[n + 1] == '\\')) {
      out[w++] = p[n + 1];
      n += 2;
    } else {
      out[w++] = p[n++];
    }
  }
  out[w] = '\0';
  return out;
}

/* Verifies that leadingWhitespace + surface of every token (in order) plus
 * trailingWhitespace reconstructs the original input. */
static int tokens_reconstruct_input(const char* json, const char* input) {
  const size_t cap = strlen(json) + 1;
  char* joined = malloc(cap);
  if (joined == NULL) return 0;
  joined[0] = '\0';
  int ok = 0;
  for (int i = 0;; i++) {
    char* lead = json_dup_string(json, "leadingWhitespace", i);
    char* surf = json_dup_string(json, "surface", i);
    if (lead == NULL && surf == NULL) break;
    if (lead == NULL || surf == NULL) {
      free(lead);
      free(surf);
      goto done;
    }
    strcat(joined, lead);
    strcat(joined, surf);
    free(lead);
    free(surf);
  }
  {
    char* trailing = json_dup_string(json, "trailingWhitespace", 0);
    if (trailing == NULL) goto done;
    strcat(joined, trailing);
    free(trailing);
  }
  ok = strcmp(joined, input) == 0;
done:
  free(joined);
  return ok;
}

static char model_path[1024];

static const char* path_for(const char* dir, const char* name) {
  snprintf(model_path, sizeof(model_path), "%s/%s", dir, name);
  return model_path;
}

int main(int argc, char** argv) {
  const char* models_dir = argc > 1 ? argv[1] : getenv("MECARI_MODELS_DIR");
  if (models_dir == NULL) {
    fprintf(stderr,
            "usage: mecari_smoke <models_dir> (or env MECARI_MODELS_DIR)\n");
    return 2;
  }

  /* 1. API version + upstream revision + idempotent initialization. */
  mecari_init();
  mecari_init();
  check(1, "mecari_init can be called repeatedly");
  check(mecari_api_version() == 1, "mecari_api_version() == 1");
  const char* rev = mecari_upstream_revision();
  check(rev != NULL && strncmp(rev, "00416d6d", 8) == 0,
        "mecari_upstream_revision() starts with 00416d6d");

  MecariEngine* engine = mecari_engine_new();

  /* 2. Analyze without a loaded model fails. */
  MecariAnalysis* analysis = NULL;
  char* err = NULL;
  int32_t code = mecari_engine_analyze(engine, "mecari_readings", "東京", 6,
                                       &analysis, &err);
  check(code != 0, "analyze without a model returns non-zero");
  check(analysis == NULL, "analysis_out is NULL on failure");
  check(err != NULL && strstr(err, "Model is not loaded") != NULL,
        "error message contains 'Model is not loaded'");
  mecari_string_free(err);
  err = NULL;

  /* 3. Load readings (uncompressed file API) and prons (bytes API). */
  const char* missing_path = path_for(models_dir, "does-not-exist.bin");
  code = mecari_engine_load_model_file(engine, "mecari_readings", missing_path,
                                       &err);
  check(code != 0, "load_model_file(missing path) returns non-zero");
  check(err != NULL && strstr(err, missing_path) != NULL,
        "load_model_file(missing path) error contains the path");
  mecari_string_free(err);
  err = NULL;

  double t0 = now_ms();
  code = mecari_engine_load_model_file(
      engine, "mecari_readings",
      path_for(models_dir, "mecari_readings.bin"), &err);
  const double readings_load_ms = now_ms() - t0;
  if (code != 0) {
    printf("load_model_file(mecari_readings) failed: %s\n",
           err != NULL ? err : "(null)");
  }
  check(code == 0, "load_model_file(mecari_readings.bin) succeeds");
  mecari_string_free(err);
  err = NULL;
  printf("timing: load mecari_readings.bin (file API): %.1f ms\n",
         readings_load_ms);

  size_t prons_size = 0;
  unsigned char* prons_bytes =
      read_file(path_for(models_dir, "mecari_prons.bin.xz"), &prons_size);
  check(prons_bytes != NULL, "read mecari_prons.bin.xz into memory");
  t0 = now_ms();
  code = prons_bytes != NULL ? mecari_engine_load_model(engine, "mecari_prons",
                                                        prons_bytes, prons_size,
                                                        &err)
                             : 1;
  const double prons_load_ms = now_ms() - t0;
  if (code != 0) {
    printf("load_model(mecari_prons) failed: %s\n",
           err != NULL ? err : "(null)");
  }
  check(code == 0, "load_model(mecari_prons bytes) succeeds");
  mecari_string_free(err);
  err = NULL;
  free(prons_bytes);
  printf("timing: load mecari_prons.bin.xz (bytes API): %.1f ms\n",
         prons_load_ms);

  check(mecari_engine_has_model(engine, "mecari_readings"),
        "has_model(mecari_readings) is true");
  check(!mecari_engine_has_model(engine, "no_such_model"),
        "has_model(unknown id) is false");

  /* 4. Analyze 東京へ行く with the readings model. */
  static const char kInput[] = "東京へ行く";
  const size_t input_len = strlen(kInput);
  t0 = now_ms();
  code = mecari_engine_analyze(engine, "mecari_readings", kInput, input_len,
                               &analysis, &err);
  const double analyze_readings_ms = now_ms() - t0;
  if (code != 0) {
    printf("analyze(mecari_readings) failed: %s\n",
           err != NULL ? err : "(null)");
  }
  check(code == 0 && analysis != NULL, "analyze 東京へ行く (readings) succeeds");
  mecari_string_free(err);
  err = NULL;
  printf("timing: analyze 東京へ行く (readings, short sentence): %.2f ms\n",
         analyze_readings_ms);

  char* json = analysis != NULL ? mecari_analysis_to_json(analysis) : NULL;
  check(json != NULL, "analysis_to_json returns JSON");
  if (json != NULL) {
    printf("readings JSON: %s\n", json);
    check(strstr(json, "\"とうきょう\"") != NULL, "contains とうきょう");
    check(strstr(json, "\"pronunciation\":\"へ\"") != NULL,
          "readings: へ token pron is へ");
    check(tokens_reconstruct_input(json, kInput),
          "readings: token surfaces reconstruct the input");
  }

  /* 4b. align_all requires the aligner, then matches align_token(NULL). */
  if (analysis != NULL) {
    char* all_json = NULL;
    code = mecari_analysis_align_all(
        engine, analysis, MECARI_PRON_COMPARE_STRICT,
        MECARI_ALIGN_FINE_GRAINED, &all_json, &err);
    check(code != 0, "align_all without aligner returns non-zero");
    check(all_json == NULL, "align_all without aligner leaves json_out NULL");
    check(err != NULL && strstr(err, "PronAlignerData is not loaded") != NULL,
          "align_all without aligner returns the aligner error");
    mecari_string_free(all_json);
    mecari_string_free(err);
    err = NULL;
  }

  t0 = now_ms();
  code = mecari_engine_load_pron_aligner_file(
      engine, path_for(models_dir, "mecari_pron_aligner.bin"), &err);
  const double aligner_load_ms = now_ms() - t0;
  if (code != 0) {
    printf("load_pron_aligner_file failed: %s\n",
           err != NULL ? err : "(null)");
  }
  check(code == 0, "load_pron_aligner_file(mecari_pron_aligner.bin) succeeds");
  mecari_string_free(err);
  err = NULL;
  printf("timing: load mecari_pron_aligner.bin (file API): %.1f ms\n",
         aligner_load_ms);
  check(mecari_engine_has_pron_aligner(engine), "has_pron_aligner is true");

  if (json != NULL && analysis != NULL) {
    char* all_json = NULL;
    code = mecari_analysis_align_all(
        engine, analysis, MECARI_PRON_COMPARE_STRICT,
        MECARI_ALIGN_FINE_GRAINED, &all_json, &err);
    check(code == 0 && all_json != NULL, "align_all(東京へ行く) succeeds");
    mecari_string_free(err);
    err = NULL;

    char* per_token[64] = {0};
    int token_count = 0;
    while (token_count < 64) {
      char* surf = json_dup_string(json, "surface", token_count);
      if (surf == NULL) break;
      free(surf);
      token_count++;
    }
    check(token_count > 0 && token_count < 64,
          "align_all test finds the analysis token count");
    size_t expected_size = 2;
    int per_token_ok = 1;
    for (int i = 0; i < token_count; i++) {
      code = mecari_analysis_align_token(
          engine, analysis, (size_t)i, NULL, MECARI_PRON_COMPARE_STRICT,
          MECARI_ALIGN_FINE_GRAINED, &per_token[i], &err);
      if (code != 0 || per_token[i] == NULL) {
        per_token_ok = 0;
        mecari_string_free(err);
        err = NULL;
        break;
      }
      expected_size += strlen(per_token[i]) + (i > 0 ? 1u : 0u);
    }
    check(per_token_ok, "align_token(NULL) succeeds for every token");
    if (per_token_ok && all_json != NULL) {
      char* expected = malloc(expected_size + 1);
      check(expected != NULL, "allocate expected align_all JSON");
      if (expected != NULL) {
        strcpy(expected, "[");
        for (int i = 0; i < token_count; i++) {
          if (i > 0) strcat(expected, ",");
          strcat(expected, per_token[i]);
        }
        strcat(expected, "]");
        check(strcmp(all_json, expected) == 0,
              "align_all has one entry per token, byte-matching align_token(NULL)");
      }
      free(expected);
    }
    for (int i = 0; i < token_count; i++) mecari_string_free(per_token[i]);
    mecari_string_free(all_json);
  }

  /* 5. Same input with the prons model. */
  MecariAnalysis* prons_analysis = NULL;
  t0 = now_ms();
  code = mecari_engine_analyze(engine, "mecari_prons", kInput, input_len,
                               &prons_analysis, &err);
  const double analyze_prons_ms = now_ms() - t0;
  if (code != 0) {
    printf("analyze(mecari_prons) failed: %s\n",
           err != NULL ? err : "(null)");
  }
  check(code == 0 && prons_analysis != NULL,
        "analyze 東京へ行く (prons) succeeds");
  mecari_string_free(err);
  err = NULL;
  printf("timing: analyze 東京へ行く (prons, short sentence): %.2f ms\n",
         analyze_prons_ms);
  char* prons_json =
      prons_analysis != NULL ? mecari_analysis_to_json(prons_analysis) : NULL;
  if (prons_json != NULL) {
    check(strstr(prons_json, "\"とーきょー\"") != NULL, "contains とーきょー");
    check(strstr(prons_json, "\"pronunciation\":\"え\"") != NULL,
          "prons: へ token pron is え");
    check(tokens_reconstruct_input(prons_json, kInput),
          "prons: token surfaces reconstruct the input");
  }
  mecari_string_free(prons_json);
  mecari_analysis_free(prons_analysis);

  /* 6. align_token on the 東京 token (STRICT + FINE_GRAINED). */
  if (json != NULL) {
    int tokyo_index = -1;
    for (int i = 0; i < 32; i++) {
      char* surf = json_dup_string(json, "surface", i);
      if (surf == NULL) break;
      if (strcmp(surf, "東京") == 0) {
        tokyo_index = i;
        free(surf);
        break;
      }
      free(surf);
    }
    check(tokyo_index >= 0, "東京 is a single token");
    if (tokyo_index >= 0) {
      char* align_json = NULL;
      code = mecari_analysis_align_token(
          engine, analysis, (size_t)tokyo_index, "とうきょう",
          MECARI_PRON_COMPARE_STRICT, MECARI_ALIGN_FINE_GRAINED, &align_json,
          &err);
      if (code != 0) {
        printf("align_token failed: %s\n", err != NULL ? err : "(null)");
      }
      check(code == 0 && align_json != NULL, "align_token(東京) succeeds");
      check(align_json != NULL && strlen(align_json) > 2,
            "align_token(東京) returns a non-empty JSON array");
      if (align_json != NULL) {
        printf("align JSON: %s\n", align_json);
      }
      mecari_string_free(align_json);
      mecari_string_free(err);
      err = NULL;
    }
  }
  mecari_string_free(json);
  json = NULL;
  mecari_analysis_free(analysis);
  analysis = NULL;

  /* 6b. Single-model unload (T30). */
  check(mecari_engine_unload_model(engine, "mecari_readings"),
        "unload_model(mecari_readings) returns true");
  check(!mecari_engine_has_model(engine, "mecari_readings"),
        "has_model(mecari_readings) is false after unload");
  check(!mecari_engine_unload_model(engine, "mecari_readings"),
        "unload_model(mecari_readings) again returns false");
  check(!mecari_engine_unload_model(engine, "no_such_model"),
        "unload_model(unknown id) returns false");
  check(!mecari_engine_unload_model(NULL, "mecari_readings"),
        "unload_model(NULL engine) returns false");

  code = mecari_engine_analyze(engine, "mecari_readings", kInput, input_len,
                               &analysis, &err);
  check(code != 0, "analyze after unload returns non-zero");
  check(analysis == NULL, "analysis_out is NULL after unload failure");
  check(err != NULL && strstr(err, "Model is not loaded") != NULL,
        "analyze after unload error contains 'Model is not loaded'");
  mecari_string_free(err);
  err = NULL;

  t0 = now_ms();
  code = mecari_engine_load_model_file(
      engine, "mecari_readings",
      path_for(models_dir, "mecari_readings.bin.xz"), &err);
  const double readings_reload_ms = now_ms() - t0;
  if (code != 0) {
    printf("reload_model_file(mecari_readings) failed: %s\n",
           err != NULL ? err : "(null)");
  }
  check(code == 0, "reload_model_file(mecari_readings.bin.xz) succeeds");
  mecari_string_free(err);
  err = NULL;
  printf("timing: reload mecari_readings.bin.xz (file API): %.1f ms\n",
         readings_reload_ms);
  check(mecari_engine_has_model(engine, "mecari_readings"),
        "has_model(mecari_readings) is true after reload");

  code = mecari_engine_analyze(engine, "mecari_readings", kInput, input_len,
                               &analysis, &err);
  check(code == 0 && analysis != NULL,
        "analyze 東京へ行く after reload succeeds");
  mecari_string_free(err);
  err = NULL;
  json = analysis != NULL ? mecari_analysis_to_json(analysis) : NULL;
  if (json != NULL) {
    check(strstr(json, "\"とうきょう\"") != NULL,
          "after reload: contains とうきょう");
    check(strstr(json, "\"pronunciation\":\"へ\"") != NULL,
          "after reload: へ token pron is へ");
    check(tokens_reconstruct_input(json, kInput),
          "after reload: token surfaces reconstruct the input");
  }
  mecari_string_free(json);
  json = NULL;
  mecari_analysis_free(analysis);
  analysis = NULL;

  /* 7. Static utilities. */
  char* katakana = mecari_to_katakana("しぇいく");
  check(katakana != NULL && strcmp(katakana, "シェイク") == 0,
        "to_katakana(しぇいく) == シェイク");
  mecari_string_free(katakana);

  char* moras = mecari_split_moras_json("きょうと");
  check(moras != NULL && strcmp(moras, "[\"きょ\",\"う\",\"と\"]") == 0,
        "split_moras_json(きょうと) == [\"きょ\",\"う\",\"と\"]");
  mecari_string_free(moras);

  check(mecari_count_moras("きょうと") == 3, "count_moras(きょうと) == 3");
  check(mecari_is_special_pronunciation("sil-s"),
        "is_special_pronunciation(sil-s) is true");

  /* 8. Pitch-accent model (skipped when mecari_readings_pitch is absent). */
  const char* pitch_path =
      path_for(models_dir, "mecari_readings_pitch.bin.xz");
  if (file_exists(pitch_path)) {
    code = mecari_engine_load_model_file(engine, "mecari_readings_pitch",
                                         pitch_path, &err);
    if (code != 0) {
      printf("load_model_file(mecari_readings_pitch) failed: %s\n",
             err != NULL ? err : "(null)");
    }
    check(code == 0, "load_model_file(mecari_readings_pitch.bin.xz) succeeds");
    mecari_string_free(err);
    err = NULL;
    if (code == 0) {
      static const char kPitchInput[] = "３月１日は日曜日で祝日晴れの日でした";
      t0 = now_ms();
      code = mecari_engine_analyze(engine, "mecari_readings_pitch",
                                   kPitchInput, strlen(kPitchInput), &analysis,
                                   &err);
      const double analyze_pitch_ms = now_ms() - t0;
      if (code != 0) {
        printf("analyze(mecari_readings_pitch) failed: %s\n",
               err != NULL ? err : "(null)");
      }
      check(code == 0 && analysis != NULL, "analyze pitch sentence succeeds");
      mecari_string_free(err);
      err = NULL;
      printf("timing: analyze ３月１日… (readings_pitch): %.2f ms\n",
             analyze_pitch_ms);
      json = analysis != NULL ? mecari_analysis_to_json(analysis) : NULL;
      check(json != NULL && strstr(json, "\"hasPitchAccent\":true") != NULL,
            "readings_pitch: hasPitchAccent is true");
      mecari_string_free(json);
      json = NULL;
      mecari_analysis_free(analysis);
      analysis = NULL;
    }
  } else {
    printf("skip: %s not found\n", pitch_path);
  }

  /* 9. Release everything (verified leak-free under ASan). */
  mecari_engine_free(engine);

  if (num_failures > 0) {
    printf("%d check(s) FAILED\n", num_failures);
    return 1;
  }
  printf("MECARI SMOKE OK\n");
  return 0;
}
