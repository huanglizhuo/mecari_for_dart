// C ABI wrapper around mecari::web_demo::MecariWebDemoEngine.
//
// Contract: native/include/mecari_c_api.h.
// - char* results are malloc'd, NUL-terminated UTF-8 and are released with
//   mecari_string_free() (plain free).
// - int32_t results are 0 on success, otherwise the raw absl::StatusCode
//   value (> 0); on failure *error_out receives the message and other
//   out-params are set to NULL.
// - Built with -fno-exceptions: all errors flow through absl::Status.

#include "mecari_c_api.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>

#include <string>
#include <vector>

#include "absl/status/status.h"
#include "absl/status/statusor.h"
#include "absl/strings/string_view.h"
#include "mecari/web_demo/mecari_web_demo_core.h"
#include "mecari/web_demo/wasm_icu_init.h"
#include "unicode/edits.h"

// Stringifies a macro value (used for MECARI_UPSTREAM_REVISION, injected via
// local_defines so no quoting is needed on the command line).
#define MECARI_STR_IMPL(x) #x
#define MECARI_STR(x) MECARI_STR_IMPL(x)

namespace {

using ::mecari::web_demo::EnsureIcuDataInitialized;
using ::mecari::web_demo::MecariWebDemoEngine;
using ::mecari::web_demo::WebDemoAlignedSpan;
using ::mecari::web_demo::WebDemoAnalysisResult;
using ::mecari::web_demo::WebDemoPronCompareMode;
using ::mecari::web_demo::WebDemoPronCompareOptions;

// absl::string_view of a NUL-terminated C string; NULL maps to "".
absl::string_view ToView(const char* s) {
  return s != nullptr ? absl::string_view(s) : absl::string_view();
}

// malloc'd NUL-terminated copy of `s`. Returns nullptr only on OOM.
char* CopyCString(const std::string& s) {
  char* const out = static_cast<char*>(std::malloc(s.size() + 1));
  if (out == nullptr) return nullptr;
  std::memcpy(out, s.data(), s.size());
  out[s.size()] = '\0';
  return out;
}

// Returns the raw absl::StatusCode of `status`; records its message in
// *error_out (if non-NULL) when `status` is not OK.
int32_t ToCResult(const absl::Status& status, char** error_out) {
  if (status.ok()) return 0;
  if (error_out != nullptr) {
    *error_out = CopyCString(std::string(status.message()));
  }
  return static_cast<int32_t>(status.raw_code());
}

absl::Status InvalidArgument(const char* message) {
  return absl::InvalidArgumentError(message);
}

#ifndef __EMSCRIPTEN__
// Reads the whole file at `path` into `out` (stdio, no mmap).
absl::Status ReadFileToString(const char* path, std::string* out) {
  std::FILE* f = std::fopen(path, "rb");
  if (f == nullptr) {
    return absl::NotFoundError(std::string("Failed to open file: ") + path);
  }
  char buf[65536];
  size_t n;
  while ((n = std::fread(buf, 1, sizeof(buf), f)) > 0) {
    out->append(buf, n);
  }
  const bool read_error = std::ferror(f) != 0;
  std::fclose(f);
  if (read_error) {
    return absl::InternalError(std::string("Failed to read file: ") + path);
  }
  return absl::Status();
}
#endif

// Appends `s` to `out` as a JSON string literal. Escapes `"`, `\`, and C0
// control characters (\uXXXX); non-ASCII UTF-8 bytes pass through unchanged.
void AppendJsonString(absl::string_view s, std::string* out) {
  out->push_back('"');
  for (const char raw : s) {
    const unsigned char c = static_cast<unsigned char>(raw);
    switch (c) {
      case '"': out->append("\\\""); break;
      case '\\': out->append("\\\\"); break;
      case '\b': out->append("\\b"); break;
      case '\f': out->append("\\f"); break;
      case '\n': out->append("\\n"); break;
      case '\r': out->append("\\r"); break;
      case '\t': out->append("\\t"); break;
      default:
        if (c < 0x20) {
          char esc[7];
          std::snprintf(esc, sizeof(esc), "\\u%04x", static_cast<unsigned>(c));
          out->append(esc, 6);
        } else {
          out->push_back(static_cast<char>(c));
        }
        break;
    }
  }
  out->push_back('"');
}

// Serializes spans as a JSON array per the AlignedSpan schema.
void AppendSpansToJson(const std::vector<WebDemoAlignedSpan>& spans,
                       std::string* out) {
  out->push_back('[');
  for (size_t i = 0; i < spans.size(); ++i) {
    if (i > 0) out->push_back(',');
    out->append("{\"text\":");
    AppendJsonString(spans[i].text, out);
    out->append(",\"pronunciation\":");
    AppendJsonString(spans[i].pronunciation, out);
    out->append(",\"isTrivial\":");
    out->append(spans[i].is_trivial ? "true" : "false");
    out->append(",\"isForeignScript\":");
    out->append(spans[i].is_foreign_script ? "true" : "false");
    out->push_back('}');
  }
  out->push_back(']');
}

char* SpansToJson(const std::vector<WebDemoAlignedSpan>& spans) {
  std::string out;
  AppendSpansToJson(spans, &out);
  return CopyCString(out);
}

// Maps mode/flags to WebDemoPronCompareOptions. Returns false for an unknown
// mode. `is_semiotic` is taken from the flags here; align_token overrides it
// with the token's own value (the flag bit is ignored there).
bool MapCompareOptions(int32_t mode, uint32_t flags,
                       WebDemoPronCompareOptions* options) {
  switch (mode) {
    case MECARI_PRON_COMPARE_STRICT:
      options->mode = WebDemoPronCompareMode::kStrict;
      break;
    case MECARI_PRON_COMPARE_FUZZY:
      options->mode = WebDemoPronCompareMode::kFuzzy;
      break;
    case MECARI_PRON_COMPARE_CUSTOM:
      options->mode = WebDemoPronCompareMode::kCustom;
      break;
    default:
      return false;
  }
  options->vowel_eq_choonpu = (flags & MECARI_ALIGN_VOWEL_EQ_CHOONPU) != 0;
  options->ha_eq_wa = (flags & MECARI_ALIGN_HA_EQ_WA) != 0;
  options->he_eq_e = (flags & MECARI_ALIGN_HE_EQ_E) != 0;
  options->wo_eq_o = (flags & MECARI_ALIGN_WO_EQ_O) != 0;
  options->fine_grained = (flags & MECARI_ALIGN_FINE_GRAINED) != 0;
  options->merge_trivial_spans = (flags & MECARI_ALIGN_MERGE_TRIVIAL_SPANS) != 0;
  options->is_semiotic = (flags & MECARI_ALIGN_IS_SEMIOTIC) != 0;
  return true;
}

}  // namespace

struct MecariEngine {
  MecariWebDemoEngine engine;
};

// Owns the analysis result plus the raw input it was produced from, so that
// align_token can map normalized spans back to the original text.
struct MecariAnalysis {
  std::string raw_input;
  WebDemoAnalysisResult result;
};

namespace {

absl::StatusOr<std::vector<WebDemoAlignedSpan>> AlignAnalysisToken(
    const MecariEngine* engine, const MecariAnalysis* analysis,
    size_t token_index, const char* pronunciation, int32_t mode,
    uint32_t flags) {
  if (token_index >= analysis->result.tokens.size()) {
    return absl::InvalidArgumentError(
        "token_index out of range: " + std::to_string(token_index));
  }
  const auto& token = analysis->result.tokens[token_index];
  WebDemoPronCompareOptions options;
  if (!MapCompareOptions(mode, flags, &options)) {
    return InvalidArgument("mode must be a MECARI_PRON_COMPARE_* value");
  }
  options.is_semiotic = token.is_semiotic;
  std::string joined_pronunciation;
  absl::string_view pron;
  if (pronunciation == nullptr) {
    for (const auto& part : token.pron_parts) {
      joined_pronunciation.append(part.pronunciation);
    }
    pron = joined_pronunciation;
  } else {
    pron = ToView(pronunciation);
  }
  return engine->engine.AlignTokenPronunciation(
      analysis->raw_input, analysis->result.normalization_edits,
      token.orig_byte_begin, token.orig_byte_end, token.normalized_surface,
      token.norm_byte_begin, pron, options);
}

}  // namespace

// The declarations in mecari_c_api.h (included above) carry extern "C"
// linkage and the MECARI_API export attribute; the definitions match them.

int32_t mecari_api_version(void) { return MECARI_C_API_VERSION; }

void mecari_init(void) { (void)EnsureIcuDataInitialized(); }

const char* mecari_upstream_revision(void) {
  return MECARI_STR(MECARI_UPSTREAM_REVISION);
}

void mecari_string_free(char* s) { std::free(s); }

MecariEngine* mecari_engine_new(void) { return new MecariEngine(); }

void mecari_engine_free(MecariEngine* engine) { delete engine; }

int32_t mecari_engine_load_model(MecariEngine* engine, const char* model_id,
                                 const uint8_t* data, size_t size,
                                 char** error_out) {
  if (error_out != nullptr) *error_out = nullptr;
  if (engine == nullptr || model_id == nullptr ||
      (data == nullptr && size != 0)) {
    return ToCResult(
        InvalidArgument("engine, model_id, and data must not be null"),
        error_out);
  }
  if (absl::Status s = EnsureIcuDataInitialized(); !s.ok()) {
    return ToCResult(s, error_out);
  }
  return ToCResult(
      engine->engine.LoadModelBytes(
          model_id,
          absl::string_view(reinterpret_cast<const char*>(data), size)),
      error_out);
}

#ifndef __EMSCRIPTEN__
int32_t mecari_engine_load_model_file(MecariEngine* engine,
                                      const char* model_id, const char* path,
                                      char** error_out) {
  if (error_out != nullptr) *error_out = nullptr;
  if (engine == nullptr || model_id == nullptr || path == nullptr) {
    return ToCResult(
        InvalidArgument("engine, model_id, and path must not be null"),
        error_out);
  }
  if (absl::Status s = EnsureIcuDataInitialized(); !s.ok()) {
    return ToCResult(s, error_out);
  }
  return ToCResult(engine->engine.LoadModelFile(model_id, path), error_out);
}
#endif

int32_t mecari_engine_load_pron_aligner(MecariEngine* engine,
                                        const uint8_t* data, size_t size,
                                        char** error_out) {
  if (error_out != nullptr) *error_out = nullptr;
  if (engine == nullptr || (data == nullptr && size != 0)) {
    return ToCResult(InvalidArgument("engine and data must not be null"),
                     error_out);
  }
  if (absl::Status s = EnsureIcuDataInitialized(); !s.ok()) {
    return ToCResult(s, error_out);
  }
  return ToCResult(
      engine->engine.LoadPronAlignerBytes(
          absl::string_view(reinterpret_cast<const char*>(data), size)),
      error_out);
}

#ifndef __EMSCRIPTEN__
int32_t mecari_engine_load_pron_aligner_file(MecariEngine* engine,
                                             const char* path,
                                             char** error_out) {
  if (error_out != nullptr) *error_out = nullptr;
  if (engine == nullptr || path == nullptr) {
    return ToCResult(InvalidArgument("engine and path must not be null"),
                     error_out);
  }
  std::string bytes;
  if (absl::Status s = ReadFileToString(path, &bytes); !s.ok()) {
    return ToCResult(s, error_out);
  }
  return mecari_engine_load_pron_aligner(
      engine, reinterpret_cast<const uint8_t*>(bytes.data()), bytes.size(),
      error_out);
}
#endif

bool mecari_engine_has_model(const MecariEngine* engine, const char* model_id) {
  return engine != nullptr && model_id != nullptr &&
         engine->engine.HasModel(model_id);
}

bool mecari_engine_has_pron_aligner(const MecariEngine* engine) {
  return engine != nullptr && engine->engine.HasPronAligner();
}

bool mecari_engine_unload_model(MecariEngine* engine, const char* model_id) {
  return engine != nullptr && model_id != nullptr &&
         engine->engine.UnloadModel(model_id);
}

int32_t mecari_engine_analyze(const MecariEngine* engine, const char* model_id,
                              const char* text, size_t text_size,
                              MecariAnalysis** analysis_out, char** error_out) {
  if (error_out != nullptr) *error_out = nullptr;
  if (analysis_out != nullptr) *analysis_out = nullptr;
  if (engine == nullptr || model_id == nullptr || analysis_out == nullptr ||
      (text == nullptr && text_size != 0)) {
    return ToCResult(
        InvalidArgument(
            "engine, model_id, analysis_out, and text must not be null"),
        error_out);
  }
  if (absl::Status s = EnsureIcuDataInitialized(); !s.ok()) {
    return ToCResult(s, error_out);
  }
  absl::StatusOr<WebDemoAnalysisResult> result = engine->engine.Analyze(
      model_id, absl::string_view(text, text_size),
      /*include_visualizations=*/false);
  if (!result.ok()) {
    return ToCResult(result.status(), error_out);
  }
  MecariAnalysis* analysis = new MecariAnalysis();
  if (text != nullptr) {
    analysis->raw_input.assign(text, text_size);
  }
  analysis->result = std::move(result).value();
  *analysis_out = analysis;
  return 0;
}

void mecari_analysis_free(MecariAnalysis* analysis) { delete analysis; }

char* mecari_analysis_to_json(const MecariAnalysis* analysis) {
  WebDemoAnalysisResult empty;
  const WebDemoAnalysisResult& r =
      analysis != nullptr ? analysis->result : empty;
  std::string out = "{\"normalizedText\":";
  AppendJsonString(r.normalized_text, &out);
  out.append(",\"hasNormalizationChanges\":")
      .append(r.has_normalization_changes ? "true" : "false");
  out.append(",\"hasPitchAccent\":")
      .append(r.has_pitch_accent ? "true" : "false");
  out.append(",\"trailingWhitespace\":");
  AppendJsonString(r.trailing_whitespace, &out);
  out.append(",\"tokens\":[");
  for (size_t i = 0; i < r.tokens.size(); ++i) {
    const auto& token = r.tokens[i];
    if (i > 0) out.push_back(',');
    out.append("{\"leadingWhitespace\":");
    AppendJsonString(token.leading_whitespace, &out);
    out.append(",\"surface\":");
    AppendJsonString(token.surface, &out);
    out.append(",\"normalizedSurface\":");
    AppendJsonString(token.normalized_surface, &out);
    out.append(",\"origByteBegin\":")
        .append(std::to_string(token.orig_byte_begin));
    out.append(",\"origByteEnd\":")
        .append(std::to_string(token.orig_byte_end));
    out.append(",\"normByteBegin\":")
        .append(std::to_string(token.norm_byte_begin));
    out.append(",\"normByteEnd\":")
        .append(std::to_string(token.norm_byte_end));
    out.append(",\"isSemiotic\":")
        .append(token.is_semiotic ? "true" : "false");
    out.append(",\"pronParts\":[");
    for (size_t j = 0; j < token.pron_parts.size(); ++j) {
      const auto& part = token.pron_parts[j];
      if (j > 0) out.push_back(',');
      out.append("{\"pronunciation\":");
      AppendJsonString(part.pronunciation, &out);
      out.append(",\"hasAccent\":")
          .append(part.has_accent ? "true" : "false");
      out.append(",\"phraseStart\":")
          .append(part.phrase_start ? "true" : "false");
      out.append(",\"accentType\":")
          .append(std::to_string(static_cast<unsigned>(part.accent_type)));
      out.append(",\"isForeignScript\":")
          .append(part.is_foreign_script ? "true" : "false");
      out.push_back('}');
    }
    out.append("]}");
  }
  out.append("]}");
  return CopyCString(out);
}

int32_t mecari_analysis_align_token(const MecariEngine* engine,
                                    const MecariAnalysis* analysis,
                                    size_t token_index,
                                    const char* pronunciation, int32_t mode,
                                    uint32_t flags, char** json_out,
                                    char** error_out) {
  if (error_out != nullptr) *error_out = nullptr;
  if (json_out != nullptr) *json_out = nullptr;
  if (engine == nullptr || analysis == nullptr || json_out == nullptr) {
    return ToCResult(
        InvalidArgument("engine, analysis, and json_out must not be null"),
        error_out);
  }
  if (absl::Status s = EnsureIcuDataInitialized(); !s.ok()) {
    return ToCResult(s, error_out);
  }
  absl::StatusOr<std::vector<WebDemoAlignedSpan>> spans = AlignAnalysisToken(
      engine, analysis, token_index, pronunciation, mode, flags);
  if (!spans.ok()) {
    return ToCResult(spans.status(), error_out);
  }
  *json_out = SpansToJson(*spans);
  if (*json_out == nullptr) {
    return ToCResult(absl::InternalError("out of memory"), error_out);
  }
  return 0;
}

int32_t mecari_analysis_align_all(const MecariEngine* engine,
                                  const MecariAnalysis* analysis, int32_t mode,
                                  uint32_t flags, char** json_out,
                                  char** error_out) {
  if (error_out != nullptr) *error_out = nullptr;
  if (json_out != nullptr) *json_out = nullptr;
  if (engine == nullptr || analysis == nullptr || json_out == nullptr) {
    return ToCResult(
        InvalidArgument("engine, analysis, and json_out must not be null"),
        error_out);
  }
  if (absl::Status s = EnsureIcuDataInitialized(); !s.ok()) {
    return ToCResult(s, error_out);
  }
  WebDemoPronCompareOptions options;
  if (!MapCompareOptions(mode, flags, &options)) {
    return ToCResult(
        InvalidArgument("mode must be a MECARI_PRON_COMPARE_* value"),
        error_out);
  }
  if (!engine->engine.HasPronAligner()) {
    return ToCResult(
        absl::FailedPreconditionError("PronAlignerData is not loaded."),
        error_out);
  }

  std::string out = "[";
  for (size_t i = 0; i < analysis->result.tokens.size(); ++i) {
    if (i > 0) out.push_back(',');
    const auto& token = analysis->result.tokens[i];
    std::string pronunciation;
    bool skip = token.pron_parts.empty();
    for (const auto& part : token.pron_parts) {
      if (MecariWebDemoEngine::IsSpecialPronunciation(part.pronunciation)) {
        skip = true;
        break;
      }
      pronunciation.append(part.pronunciation);
    }
    if (skip) {
      out.append("null");
      continue;
    }
    absl::StatusOr<std::vector<WebDemoAlignedSpan>> spans = AlignAnalysisToken(
        engine, analysis, i, pronunciation.c_str(), mode, flags);
    if (!spans.ok()) {
      out.append("null");
    } else {
      AppendSpansToJson(*spans, &out);
    }
  }
  out.push_back(']');
  *json_out = CopyCString(out);
  if (*json_out == nullptr) {
    return ToCResult(absl::InternalError("out of memory"), error_out);
  }
  return 0;
}

int32_t mecari_engine_align(const MecariEngine* engine, const char* surface,
                            const char* pronunciation, int32_t mode,
                            uint32_t flags, char** json_out, char** error_out) {
  if (error_out != nullptr) *error_out = nullptr;
  if (json_out != nullptr) *json_out = nullptr;
  if (engine == nullptr || surface == nullptr || pronunciation == nullptr ||
      json_out == nullptr) {
    return ToCResult(
        InvalidArgument(
            "engine, surface, pronunciation, and json_out must not be null"),
        error_out);
  }
  if (absl::Status s = EnsureIcuDataInitialized(); !s.ok()) {
    return ToCResult(s, error_out);
  }
  WebDemoPronCompareOptions options;
  if (!MapCompareOptions(mode, flags, &options)) {
    return ToCResult(
        InvalidArgument("mode must be a MECARI_PRON_COMPARE_* value"),
        error_out);
  }
  absl::StatusOr<std::vector<WebDemoAlignedSpan>> spans =
      engine->engine.AlignPronunciation(ToView(surface), ToView(pronunciation),
                                        options);
  if (!spans.ok()) {
    return ToCResult(spans.status(), error_out);
  }
  *json_out = SpansToJson(*spans);
  if (*json_out == nullptr) {
    return ToCResult(absl::InternalError("out of memory"), error_out);
  }
  return 0;
}

char* mecari_to_katakana(const char* pron) {
  // These entries have no error channel; initialization is still performed
  // (it is a no-op after the first call) and its status ignored.
  (void)EnsureIcuDataInitialized();
  return CopyCString(MecariWebDemoEngine::ToKatakana(ToView(pron)));
}

char* mecari_split_moras_json(const char* pron) {
  (void)EnsureIcuDataInitialized();
  const std::vector<std::string> moras =
      MecariWebDemoEngine::SplitIntoMorasForRuby(ToView(pron));
  std::string out = "[";
  for (size_t i = 0; i < moras.size(); ++i) {
    if (i > 0) out.push_back(',');
    AppendJsonString(moras[i], &out);
  }
  out.push_back(']');
  return CopyCString(out);
}

size_t mecari_count_moras(const char* pron) {
  (void)EnsureIcuDataInitialized();
  return MecariWebDemoEngine::CountMoras(ToView(pron));
}

bool mecari_is_special_pronunciation(const char* pron) {
  (void)EnsureIcuDataInitialized();
  return MecariWebDemoEngine::IsSpecialPronunciation(ToView(pron));
}

bool mecari_is_foreign_script(const char* text) {
  (void)EnsureIcuDataInitialized();
  return MecariWebDemoEngine::IsForeignScript(ToView(text));
}
