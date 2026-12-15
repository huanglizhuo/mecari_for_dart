# Bazel overlay for the mecari_for_dart C ABI; staged by
# native/scripts/stage.sh as //mecari_for_dart (see native/bazel/BUILD).

load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@rules_cc//cc:cc_test.bzl", "cc_test")

package(default_visibility = ["//visibility:public"])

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
