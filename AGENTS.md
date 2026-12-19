# AGENTS.md — mecari_for_dart

Dart/Flutter bindings for [google/mecari](https://github.com/google/mecari) (Japanese pronunciation + pitch-accent predictor, C++20).
Package name: `mecari_for_dart`. Repo: https://github.com/huanglizhuo/mecari_for_dart

Read `docs/feasibility-plan.md` for background and `docs/tasks/README.md` for the task index.
You are executing exactly ONE task file from `docs/tasks/`. Stay inside its scope.

## Hard rules

1. **Never modify `third_party/mecari/`** (git submodule pinned to `00416d6d`, tag `models-20261217`). Upstream changes go through the staging overlay (`native/scripts/stage.sh`) or patch files under `native/patches/`.
2. **No git commit, push, tag, branch, or GitHub release.** The reviewer commits after acceptance.
3. **No destructive commands outside `build/`, `.cache/`, `example/build/`.** No `sudo`. No global installs (brew/npm -g/pip) unless the task file explicitly allows it; if something is missing, stop and report.
4. **Minimal code.** No speculative abstractions, no extra dependencies beyond those the task names. Prefer stdlib. Every new dependency must be justified in the report.
5. **Do not weaken acceptance checks** (don't skip/disable tests, don't loosen asserts) to make them pass. If a check cannot pass, stop and report why.
6. If blocked by a design decision not covered by the task file, **stop and report** instead of guessing.
7. Generated/large outputs go in `build/` (gitignored). Model files live in `.cache/models/` (gitignored), never in git.

## Report (mandatory)

At the end write `docs/tasks/reports/<TASK_ID>.md`:

```
# <TASK_ID> report
## Status: DONE | BLOCKED | PARTIAL
## Summary
## Files changed (path — one line why)
## Acceptance commands (each command + exit code + key output lines)
## Deviations from task file (and why)
## Open issues / risks for later tasks
```

## Environment facts (macOS host, Apple Silicon)

- Flutter 3.47.8 / Dart 3.13.7 (`/Users/lizhuo/tools/flutter/bin`)
- Xcode 27.2 (Apple clang 21, `_LIBCPP_VERSION` 220106 = libc++ 22 ✅), CMake + Ninja (`/opt/homebrew/bin`), Node 24, python3 3.10
- Android SDK `~/Library/Android/sdk`, NDK `~/Library/Android/sdk/ndk/28.2.13676358` (clang 19, libc++ 19 ❌; r29/r30 = libc++ 21, also ❌); emulator `emulator-5554` (arm64) usually running
- iOS simulators available (`xcrun simctl list devices booted`)
- Docker Desktop (arm64, 8 GB RAM, 15 CPU). Upstream CI image (has arm64):
  `gcr.io/google.com/absl-177019/oss-linux-latest@sha256:fd9e2ce179533e027466d47157a7581aec99de5a72b46ac43165a5d58855d3ba`
- No bazel on host: Bazel only runs inside Docker via `native/scripts/bazel.sh` (created in T02).

## Upstream facts you need

- Build: Bazel 9.x (bzlmod), clang, C++20. Required flags: `-std=c++20 -funsigned-char -fno-exceptions -fsized-deallocation`; marisa-trie sources need `-fexceptions`.
- Gloop header `gloop/enforce_gloop_support.h` hard-errors on non-Linux / Android / libc++<22 / glibc<2.39. Upstream skips this for emscripten via `ci/gloop_emscripten.patch`.
- Build-time codegen (char tables, semiotic data, marisa tries, flatbuffers headers, ICU data slice) runs Linux host tools → codegen only inside Docker.
- High-level engine to wrap: `mecari::web_demo::MecariWebDemoEngine` in `third_party/mecari/mecari/web_demo/mecari_web_demo_core.h`. ICU data init: `mecari::web_demo::EnsureIcuDataInitialized()` in `wasm_icu_init.h` (embeds xz ICU data slice; works on any platform when built with `-DMECARI_EMBED_WASM_ICU_DATA=1`).
- Models: GitHub release `models-20261217` of google/mecari. Model ids = file stem: `mecari_readings`, `mecari_readings_pitch`, `mecari_prons`, `mecari_prons_pitch`, `mecari_tenji` (`.bin.xz`), plus `mecari_pron_aligner.bin`. Local copy: `.cache/models/` (via `tool/download_models.sh`).

## Golden expectations (from upstream README / CI)

- `mecari_readings`: 東京 → `とうきょう`; particle へ → `へ`
- `mecari_prons`: 東京 → `とーきょー`; particle へ → `え`
- toKatakana(`しぇいく`) = `シェイク`; splitMoras(`きょうと`) = [`きょ`,`う`,`と`]; countMoras(`きょうと`) = 3; isSpecialPronunciation(`sil-s`) = true
- Analyzing without a loaded model fails with message containing `Model is not loaded`

## Native artifact layout (all tasks must follow)

```
build/out/<target>/libmecari_for_dart.<ext>
  targets: macos-arm64 macos-x64 ios-arm64 ios-sim-arm64 ios-sim-x64
           android-arm64 android-x64 linux-x64 linux-arm64 windows-x64
  ext: dylib (Apple) | so (Android/Linux) | dll (Windows)
build/out/web/mecari_for_dart.js + mecari_for_dart.wasm
```
Exported symbols: only `mecari_*` (C ABI in `native/include/mecari_c_api.h`), all other symbols hidden.
C++ stdlib: Apple uses system libc++ (`/usr/lib/libc++.1.dylib`, mind availability markup vs deployment target); Android/Linux/Windows link it statically.
Minimum OS (defaults): iOS 15.0, macOS 12.0, Android API 24 (16 KB page aligned).
A minimum may be raised **only** when compilation proves it necessary (e.g. an Apple libc++ symbol marked unavailable below a version, or a bionic API needing a higher API level). Raise it to the lowest version that works, apply it consistently (scripts, CMake, example app, README), and list in the report: the symbol/API, the file using it, old → new minimum.

## libc++ 22 policy (gloop requires `_LIBCPP_VERSION >= 220000`)

The version check in `gloop/enforce_gloop_support.h` is a policy `#error`; T02's patch disables it on Apple/Android/Windows. Real gaps are only APIs actually used.
- Apple: Xcode ≥ 27 (libc++ 22) is required — host and CI.
- Android (no stable NDK ships libc++ 22; do NOT wait for an NDK upgrade):
  1. Try NDK 28.2 + small export patches (`native/patches/export/*.patch`, ≤ 50 lines total).
  2. Otherwise use LLVM 22: official LLVM 22.1.x release binaries downloaded into `.cache/toolchains/` (allowed; no global install) + NDK sysroot, building libc++/libc++abi 22 per ABI, linked statically into `libmecari_for_dart.so` with all non-`mecari_*` symbols hidden (see T08).
- Linux/Windows (later): same rule — bundle and statically link libc++ 22 if the system toolchain lacks it.
