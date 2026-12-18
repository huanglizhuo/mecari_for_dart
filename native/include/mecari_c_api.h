#ifndef MECARI_C_API_H_
#define MECARI_C_API_H_

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define MECARI_API __declspec(dllexport)
#else
#define MECARI_API __attribute__((visibility("default")))
#endif

#define MECARI_C_API_VERSION 1

typedef struct MecariEngine MecariEngine;
typedef struct MecariAnalysis MecariAnalysis;

/* Ownership / errors:
 * - Every char* returned (return value or out-param) is heap-allocated,
 *   NUL-terminated UTF-8; release with mecari_string_free().
 * - int32_t-returning functions return 0 on success, otherwise an
 *   absl::StatusCode value (> 0). On failure *error_out (if non-NULL) receives
 *   a message; other out-params are set to NULL.
 * - Loading must not run concurrently with other calls on the same engine.
 *   Analyze/align calls are thread-safe with each other.
 * - A MecariAnalysis must not outlive the engine that produced it. */

/* Pron compare modes. */
#define MECARI_PRON_COMPARE_STRICT 0
#define MECARI_PRON_COMPARE_FUZZY 1
#define MECARI_PRON_COMPARE_CUSTOM 2

/* Pron compare flags (bitmask). */
#define MECARI_ALIGN_VOWEL_EQ_CHOONPU (1u << 0)
#define MECARI_ALIGN_HA_EQ_WA (1u << 1)
#define MECARI_ALIGN_HE_EQ_E (1u << 2)
#define MECARI_ALIGN_WO_EQ_O (1u << 3)
#define MECARI_ALIGN_FINE_GRAINED (1u << 4)
#define MECARI_ALIGN_MERGE_TRIVIAL_SPANS (1u << 5)
#define MECARI_ALIGN_IS_SEMIOTIC (1u << 6)

MECARI_API int32_t mecari_api_version(void);
/* Initializes process-wide data (ICU). Idempotent and thread-safe; every other
 * entry point still initializes lazily, so calling this is optional. Lets a
 * caller pay the one-time cost (tens of ms) off its UI thread. */
MECARI_API void mecari_init(void);
/* Upstream google/mecari commit sha. Static string, do not free. */
MECARI_API const char* mecari_upstream_revision(void);
MECARI_API void mecari_string_free(char* s);

MECARI_API MecariEngine* mecari_engine_new(void);
MECARI_API void mecari_engine_free(MecariEngine* engine);

/* data: model .bin or .bin.xz bytes (auto-detected); copied, caller keeps ownership. */
MECARI_API int32_t mecari_engine_load_model(MecariEngine* engine, const char* model_id,
                                            const uint8_t* data, size_t size, char** error_out);
MECARI_API int32_t mecari_engine_load_model_file(MecariEngine* engine, const char* model_id,
                                                 const char* path, char** error_out);
/* data: mecari_pron_aligner.bin bytes; copied. */
MECARI_API int32_t mecari_engine_load_pron_aligner(MecariEngine* engine, const uint8_t* data,
                                                   size_t size, char** error_out);
MECARI_API int32_t mecari_engine_load_pron_aligner_file(MecariEngine* engine, const char* path,
                                                        char** error_out);
MECARI_API bool mecari_engine_has_model(const MecariEngine* engine, const char* model_id);
MECARI_API bool mecari_engine_has_pron_aligner(const MecariEngine* engine);
/* Unloads model_id; returns true if it was loaded. Must not run concurrently
 * with other calls on the same engine. Existing analyses remain owned by the caller. */
MECARI_API bool mecari_engine_unload_model(MecariEngine* engine, const char* model_id);

/* text: UTF-8 bytes (not necessarily NUL-terminated). */
MECARI_API int32_t mecari_engine_analyze(const MecariEngine* engine, const char* model_id,
                                         const char* text, size_t text_size,
                                         MecariAnalysis** analysis_out, char** error_out);
MECARI_API void mecari_analysis_free(MecariAnalysis* analysis);
/* Analysis JSON (schema: docs/tasks/T03.md). Never NULL. */
MECARI_API char* mecari_analysis_to_json(const MecariAnalysis* analysis);

/* Aligns pronunciation of token `token_index` (mapped back to the original
 * text via normalization edits). A NULL pronunciation joins all of the token's
 * pron parts. MECARI_ALIGN_IS_SEMIOTIC is taken from the token and ignored in
 * `flags`. Returns JSON array of AlignedSpan. */
MECARI_API int32_t mecari_analysis_align_token(const MecariEngine* engine,
                                               const MecariAnalysis* analysis,
                                               size_t token_index, const char* pronunciation,
                                               int32_t mode, uint32_t flags,
                                               char** json_out, char** error_out);
/* Aligns every token of `analysis` with its own pronunciation (all pron parts
 * joined), like mecari_analysis_align_token(token_index=i, pronunciation=NULL)
 * for each i. Returns a JSON array with one entry per token: an AlignedSpan
 * array, or null when the token has no pron parts, any part is a special
 * pronunciation (mecari_is_special_pronunciation), or aligning it fails.
 * Requires the pron aligner (otherwise an error, like align_token). */
MECARI_API int32_t mecari_analysis_align_all(const MecariEngine* engine,
                                             const MecariAnalysis* analysis,
                                             int32_t mode, uint32_t flags,
                                             char** json_out, char** error_out);
/* Aligns a bare surface/pronunciation pair. Returns JSON array of AlignedSpan. */
MECARI_API int32_t mecari_engine_align(const MecariEngine* engine, const char* surface,
                                       const char* pronunciation, int32_t mode, uint32_t flags,
                                       char** json_out, char** error_out);

MECARI_API char* mecari_to_katakana(const char* pron);
/* JSON array of strings. */
MECARI_API char* mecari_split_moras_json(const char* pron);
MECARI_API size_t mecari_count_moras(const char* pron);
MECARI_API bool mecari_is_special_pronunciation(const char* pron);
MECARI_API bool mecari_is_foreign_script(const char* text);

#ifdef __cplusplus
}  /* extern "C" */
#endif

#endif  /* MECARI_C_API_H_ */
