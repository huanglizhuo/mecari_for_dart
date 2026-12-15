# T02: Bazel build environment for the staged upstream mecari tree.
#
# Pinned to the upstream CI image by digest (multi-arch; resolves to the
# host arch). It already ships everything we need, so no extra layers:
#   - /usr/local/bin/bazel  = bazelisk v1.29.0 (resolves "9.x" -> latest 9.z)
#   - git (git_override fetches abseil/gloop/subako_nlp/tcmalloc)
#   - /opt/docker_toolchain + /etc/bazel.bazelrc wiring it in as the C++
#     toolchain (CLANG_VERSION=23, GCC_VERSION=16.2.0)
# The task file's "install bazelisk if missing" branch is therefore not taken.

FROM gcr.io/google.com/absl-177019/oss-linux-latest@sha256:fd9e2ce179533e027466d47157a7581aec99de5a72b46ac43165a5d58855d3ba
