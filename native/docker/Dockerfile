# T02: Bazel build environment for the staged upstream mecari tree.
#
# Pinned to the upstream CI image by digest (multi-arch; resolves to the
# host arch). It already ships almost everything we need:
#   - /usr/local/bin/bazel  = bazelisk v1.29.0 (resolves "9.x" -> latest 9.z)
#   - git (git_override fetches abseil/gloop/subako_nlp/tcmalloc)
#   - /opt/docker_toolchain + /etc/bazel.bazelrc wiring it in as the C++
#     toolchain (CLANG_VERSION=23, GCC_VERSION=16.2.0)
# The task file's "install bazelisk if missing" branch is therefore not taken.
#
# T23: the digest is sourced from native/toolchains.env — the scripts that
# build this image (bazel.sh, bazel_sh.sh, export.sh, build_linux.sh,
# test_linux.sh, bazel_cache.sh) pass it via --build-arg when present; the
# ARG default below is the same fallback. ccache is added as a layer (the
# upstream image ships none): the Linux CMake builds run inside this
# container and use it in CI (MECARI_CCACHE=1, see native/scripts/build_linux.sh).

ARG MECARI_UPSTREAM_IMAGE=gcr.io/google.com/absl-177019/oss-linux-latest@sha256:fd9e2ce179533e027466d47157a7581aec99de5a72b46ac43165a5d58855d3ba
FROM ${MECARI_UPSTREAM_IMAGE}
RUN apt-get update && apt-get install -y --no-install-recommends ccache
