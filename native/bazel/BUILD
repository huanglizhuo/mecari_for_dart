# Bazel overlay for the mecari_for_dart C ABI; staged by
# native/scripts/stage.sh as //mecari_for_dart (see native/bazel/BUILD).

load("@emsdk//emscripten_toolchain:wasm_rules.bzl", "wasm_cc_binary")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@rules_cc//cc:cc_test.bzl", "cc_test")

package(default_visibility = ["//visibility:public"])

config_setting(
    name = "no_visualizations",
    values = {"define": "mecari_web_demo_no_visualizations=true"},
)

# google/mecari submodule commit (tag models-20261212).
UPSTREAM_REVISION = "994d38eee2924335db26acabe0be9809ee539ede"

cc_library(
    name = "mecari_c_api",
    srcs = ["src/mecari_c_api.cc"],
    hdrs = ["include/mecari_c_api.h"],
    copts = ["-fvisibility=hidden"],
    includes = ["include"],
    # Injected as an unquoted value; mecari_c_api.cc stringifies it.
    local_defines = ["MECARI_UPSTREAM_REVISION=" + UPSTREAM_REVISION],
    alwayslink = True,
    deps = [
        "//mecari/web_demo:mecari_web_demo_core",
        "//mecari/web_demo:wasm_icu_init",
        "@abseil-cpp//absl/status",
        "@abseil-cpp//absl/status:statusor",
        "@abseil-cpp//absl/strings:string_view",
        "@icu//icu4c/source/common:platform",
    ],
)

# Self-contained shared library exporting only the mecari_* C ABI
# (enforced by the version script).
cc_binary(
    name = "libmecari_for_dart.so",
    additional_linker_inputs = ["mecari_exports.map"],
    linkopts = ["-Wl,--version-script=$(location mecari_exports.map)"],
    linkshared = True,
    deps = [":mecari_c_api"],
)

cc_test(
    name = "mecari_smoke_test",
    srcs = ["test/mecari_smoke.c"],
    copts = ["-std=c99"],
    deps = [":mecari_c_api"],
)

# T04: Emscripten ES module build of the same C ABI (for the Dart js_interop
# layer, T11). No embind: callers marshal pointers/strings themselves via
# _malloc / HEAPU8 / stringToUTF8 / UTF8ToString (see native/test/web_smoke.mjs).
#
# The cc_binary rule name is the emcc -o basename, and emscripten derives the
# wasm file name the JS references from it (WASM_BINARY_FILE). The rule must
# therefore be named "mecari_for_dart" so the published pair
# build/out/web/mecari_for_dart.{js,wasm} (see native/scripts/build_web.sh)
# self-references correctly. (The task file sketched the name
# "mecari_for_dart_wasm_bin"; renamed per its step 2 instruction to fix the
# wasm reference via the -o name — no link option exists for this.)
MECARI_WASM_EXPORTS = ",".join([
    "_malloc",
    "_free",
    "_mecari_api_version",
    "_mecari_init",
    "_mecari_upstream_revision",
    "_mecari_string_free",
    "_mecari_engine_new",
    "_mecari_engine_free",
    "_mecari_engine_load_model",
    "_mecari_engine_load_model_file",
    "_mecari_engine_load_pron_aligner",
    "_mecari_engine_load_pron_aligner_file",
    "_mecari_engine_has_model",
    "_mecari_engine_has_pron_aligner",
    "_mecari_engine_unload_model",
    "_mecari_engine_analyze",
    "_mecari_analysis_free",
    "_mecari_analysis_to_json",
    "_mecari_analysis_align_token",
    "_mecari_analysis_align_all",
    "_mecari_engine_align",
    "_mecari_to_katakana",
    "_mecari_split_moras_json",
    "_mecari_count_moras",
    "_mecari_is_special_pronunciation",
    "_mecari_is_foreign_script",
])

cc_binary(
    name = "mecari_for_dart",
    linkopts = [
        "-fexceptions",
        "-sMODULARIZE=1",
        "-sEXPORT_ES6=1",
        "-sEXPORT_NAME=createMecariModule",
        "-sENVIRONMENT=web,worker,node",
        "-sINITIAL_MEMORY=67108864",
        "-sALLOW_MEMORY_GROWTH=1",
        "-sEXPORTED_FUNCTIONS=" + MECARI_WASM_EXPORTS,
        "-sEXPORTED_RUNTIME_METHODS=HEAPU8,UTF8ToString,stringToUTF8,lengthBytesUTF8",
    ],
    tags = ["manual"],
    deps = [":mecari_c_api"],
)

wasm_cc_binary(
    name = "mecari_for_dart_wasm",
    cc_target = ":mecari_for_dart",
    tags = ["manual"],
)
