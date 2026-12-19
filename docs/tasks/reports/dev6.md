# 0.1.0-dev.6 release report
## Status: DONE
## Summary
Ships T32–T37 (performance and size work from `docs/perf-size-recommendations.md`).
- ci run 50412432940 (dcbdac3, examples on): all 17 jobs green, including
  Windows smoke/tests and Linux arm64/x64 with ThinLTO.
- Size budgets recomputed from CI-built artifacts (local x64 builds were stale).
- Release rehearsal 50417345116: green, `dart pub publish --dry-run` 0 warnings.
- Tag `v0.1.0-dev.6` run 50418221953: release public (prerelease, 13 assets),
  hashes commit 4c9ff73 pushed to main, pub.dev latest = 0.1.0-dev.6.
- Post-publish check (macOS arm64, fresh pub.dev consumer): build hook download +
  `analyzeAsync` → 東京:とうきょう へ:へ 行く:いく.
## CI artifact sizes (bytes)
macos-arm64 3,672,360 · macos-x64 3,724,424 · ios-arm64 3,627,016 ·
ios-sim-arm64 3,638,936 · ios-sim-x64 3,711,720 · android-arm64 4,413,040 ·
android-x64 4,685,072 · linux-arm64 4,620,216 · linux-x64 4,783,056 ·
windows-x64 4,545,536 · wasm 3,691,149 · js 19,161
