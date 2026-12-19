#!/usr/bin/env bash
# T23: compute the CI cache keys for the plan job in
# .github/workflows/ci.yml. Prints GITHUB_OUTPUT style lines:
#
#   native_key=<sha>
#   export_key=<sha>
#
#   native_key  covers everything that can change the built native
#               libraries: the third_party/mecari gitlink commit, the
#               contents of every tracked file under native/ (which
#               includes native/toolchains.env, i.e. the toolchain pins),
#               and tool/package_release.sh. Workflow files are
#               deliberately excluded — CI-only edits must not rebuild
#               ~950 C++ files × 10 targets.
#   export_key  covers the Bazel export + wasm build: the gitlink commit,
#               native/patches/**, the overlay stage.sh copies into the
#               Bazel workspace (native/bazel, native/include, native/src,
#               native/test — the C API sources are exported and compiled
#               into the wasm), the scripts that drive the export
#               (stage/export/export_sources/apply_export_patches/
#               bazel/bazel_sh/build_web), and native/toolchains.env (the
#               upstream CI image digest changes the codegen environment).
#
# Both keys hash working-tree contents (per-file git blob shas of the
# checked-out files), so the T23 acceptance can verify them locally: run
# twice on the same commit -> identical keys; touch a file under native/
# -> native_key changes; touch lib/ -> unchanged.
#
# Untracked files are not part of the keys (CI always runs on a clean
# checkout); tracked-but-deleted files make this script fail loudly.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

sub="$(git rev-parse HEAD:third_party/mecari)"

hash_files() { # <git pathspecs...> -> blob sha over the sorted (path, sha) list
  {
    printf 'mecari_submodule=%s\n' "$sub"
    while IFS= read -r f; do
      printf 'file=%s sha=%s\n' "$f" "$(git hash-object "$f")"
    done < <(git ls-files -- "$@" | LC_ALL=C sort)
  } | git hash-object --stdin
}

native_key="$(hash_files native tool/package_release.sh)"
export_key="$(hash_files \
  native/patches \
  native/bazel \
  native/include \
  native/src \
  native/test \
  native/scripts/stage.sh \
  native/scripts/export.sh \
  native/scripts/export_sources.py \
  native/scripts/apply_export_patches.sh \
  native/scripts/bazel.sh \
  native/scripts/bazel_sh.sh \
  native/scripts/build_web.sh \
  native/toolchains.env)"

echo "native_key=$native_key"
echo "export_key=$export_key"
