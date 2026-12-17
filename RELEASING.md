# Releasing mecari_for_dart

This is the release procedure for `mecari_for_dart`. The release consists of:

1. a **GitHub Release** carrying the prebuilt native libraries (10 targets)
   plus the web assets (`mecari_for_dart.js` / `mecari_for_dart.wasm`) and a
   `SHA256SUMS` file, and
2. the **pub.dev package**, whose build hook and `setup_web` command
   download those assets by version and verify them against the sha256
   table in `lib/src/native_hashes.dart`.

Assets on the GitHub Release are the source of truth. The hash table is
written *after* the release exists (step 6), which is why the tag may point
at a commit *before* the hash commit: downloads are resolved by version
number, not by commit, and the pub package content comes from the step-6
commit.

## Prerequisites

- `gh` (GitHub CLI) installed and authenticated with push rights to
  `huanglizhuo/mecari_for_dart`.
- Dart SDK (any 3.13.x) on PATH.
- Push access to `main` and the ability to create tags.
- A green `ci` run on `main` for the release commit (see step 2).

CI builds every asset on GitHub-hosted runners — including the Apple
targets, on the `xcode-27` image (macOS 27.0.1, arm64, Xcode 27.2; see
[runner-images](https://github.com/actions/runner-images)) — so no local
build is required for a release. (If a hosted image with Xcode ≥ 27 were
ever unavailable, the fallback is to build the Apple targets locally with
`native/scripts/build_apple.sh` and add them with
`gh release upload <tag> build/release/*`.)

## Steps

### 1. Update the version and the changelog

Bump the version in **all three** places (release.yml checks that they
match):

- `pubspec.yaml` — `version:`
- `lib/src/release_info.dart` — `const String packageVersion`
- `CHANGELOG.md` — add a `## <version>` section (the release notes are
  extracted from it by `.github/workflows/release.yml`)

Commit and push to `main` (pushes do not trigger CI; the next step runs
it manually):

```bash
git add pubspec.yaml lib/src/release_info.dart CHANGELOG.md
git commit -m "chore: bump version to <version>"
git push origin main
```

### 2. Run ci on main with `full: true` (warm the caches)

Dispatch the
[ci workflow](https://github.com/huanglizhuo/mecari_for_dart/actions/workflows/ci.yml)
on `main` with **full** checked: Actions → ci → Run workflow → branch
`main`, input `full`. A green run means the release inputs are fully
exercised: every native product cache entry for this native key is now
in place (all 10 targets plus the export/web products, written on
`main` where the tag run below can read them — with all five Apple
entries present, later runs request no macOS runner at all), and every
example build (linux/web, APK, macOS/iOS) passed.

### 3. Optional: release rehearsal (dry run)

Dispatch the
[release workflow](https://github.com/huanglizhuo/mecari_for_dart/actions/workflows/release.yml)
on `main` (no inputs). It runs the exact tag-run flow — the build via
`ci.yml` (reusing step 2's product caches; only targets whose native
inputs changed since then are rebuilt), the product gathering, the
packaging with the 12-asset check, and the release-notes extraction —
but skips the tag validation (it checks that `pubspec.yaml` and
`release_info.dart` agree) and does not create a release: the bundle is
uploaded as the `release-dry-run` artifact (the 12 assets plus
`SHA256SUMS`) for inspection. Inspect it, then proceed. Note that the
dry run also deploys GitHub Pages (the called `ci` sees the caller's
`workflow_dispatch` event).

### 4. Tag

```bash
git tag v<version>
git push origin v<version>
```

Pushing a `v*` tag triggers `.github/workflows/release.yml`, which:

- validates that the tag (without `v`) equals both the `pubspec.yaml`
  version and the `packageVersion` constant,
- runs the build via `ci.yml` (`workflow_call` with `full: false` and
  `examples: false`): every target whose product cache (written by
  step 2) still matches the tag's native key is restored from the cache
  — the tag run only rebuilds the targets that missed, in this run,
  handing them over as artifacts (a full Apple hit requests no macOS
  runner, so the release never queues for one). The `dart` job still
  runs in full as the release gate,
- packages the 12 assets with `tool/package_release.sh build/release`
  (failing if any target is missing) and writes `SHA256SUMS`,
- creates a **draft** release titled `v<version>` with the CHANGELOG
  section as notes — marked `--prerelease` when the version contains a
  `-` (e.g. `0.1.0-dev.1`).

### 5. Publish the draft

Check the draft release
(`gh release view v<version> --web`): all 12 assets plus `SHA256SUMS`
must be present, and the sizes should be in the usual range (~4–5.5 MB
per native library, ~3.9 MB wasm). Then:

```bash
gh release edit v<version> --draft=false
```

### 6. Write the native hashes

```bash
dart run tool/update_native_hashes.dart --release v<version>
git add lib/src/native_hashes.dart
git commit -m "chore: native hashes for v<version>"
git push origin main
```

This downloads the release assets, verifies them, and rewrites
`lib/src/native_hashes.dart` with the sha256 table (including the
`web-js` / `web-wasm` entries). From this commit on, plain
`dart pub get` / `flutter pub get` resolves the prebuilt binaries without
a local build.

### 7. Publish to pub

```bash
dart pub publish --dry-run
dart pub publish
```

Publish from the step-6 commit (the tag pointing at the earlier commit is
fine).

### 8. Verify the published package

Install the package into a fresh app and run it on every platform you can
reach — this is T21's post-publish verification script/report.

## Debugging CI on a self-hosted runner

When a CI job fails only on GitHub's runners, it can be debugged on the
local Mac: the repository variable `MECARI_SELF_HOSTED` switches the build
jobs (`export`, `linux`, `android`, `windows-build`, `apple`, and
`example-apple`) to a self-hosted runner labeled
`self-hosted, mecari` (macOS arm64, Xcode 27.2, Docker Desktop, NDK, Dart,
and Flutter on PATH). `windows-test`, `example-linux`, `example-android`,
the `dart` job (ubuntu since T23; its macOS dart test runs inside the
`apple` job), `pages`, and the release workflow's own jobs always stay on
GitHub-hosted runners.

```bash
gh variable set MECARI_SELF_HOSTED --body true   # switch on
gh variable delete MECARI_SELF_HOSTED            # switch back off (default)
```

Notes:

- This is for debugging on this public repository only; runs of workflows
  that use repository variables already require approval for fork PRs, and
  the default (variable unset) is always the GitHub-hosted labels.
- On the self-hosted runner the toolchain setup steps are skipped and the
  machine's own Xcode 27.2, NDK 28.2, Dart 3.13, and Flutter 3.47.8 are
  used; the Bazel cache steps are skipped too — the Docker named volume
  `mecari-for-dart-bazel-cache` is persistent on that machine, so there is
  nothing to shuttle (and it may carry read-only testlogs from local
  `bazel test` runs that a save would refuse to copy). The ccache install
  steps still run (they `brew install ccache` if it is missing — the
  builds pass `MECARI_CCACHE=1` since T23).
- The runner executes at most one job at a time, and it shares that volume
  with local development — avoid running local Bazel builds while a runner
  job is building.
- Turn the variable back **off** before pushing a tag: releases must be
  built by the hosted images so the artifacts match what users get.

## Troubleshooting

- **The release workflow failed after creating a partial draft:**
  delete the draft (`gh release delete v<version>`), delete the tag if
  needed (`git push origin :refs/tags/v<version>`), fix the problem on
  `main`, re-tag.
- **A build job failed on the tag but passed on `main`:** usually a
  flaky runner or network. Re-run the failed jobs
  (`gh run rerun <run-id> --failed`); the draft is only created at the
  very end of the workflow.
- **`gh release create` fails with "release already exists":** a draft
  from an earlier attempt is still there — inspect it with
  `gh release view v<version>` before deleting.
