# Flutter-in-Docker image for running the example's Linux integration test
# (T19, tool/test_local_all.sh).
#
# Base: the amd64 build of the pinned upstream CI image already used to build
# the linux-x64 native library (mecari-for-dart-bazel:local-amd64, Debian 13,
# /opt/llvm clang 23, gcc/g++, binutils).
#
# Build context: .cache/flutter-sdk/ holding `flutter.tar.xz` (the stable
# Linux SDK tarball; version + sha256 pinned by tool/test_local_all.sh, which
# also passes --platform linux/amd64 to `docker build`: the base is an
# amd64-only local image and no arm64-host Flutter SDK exists, so the build
# and the test runs go through Rosetta on Apple-Silicon hosts).
FROM mecari-for-dart-bazel:local-amd64

# Linux desktop build deps (the flutter tool runs cmake with CC=clang /
# CXX=clang++ from PATH) and runtime deps for headless runs (Xvfb plus
# software GL/Vulkan via llvmpipe/lavapipe, no GPU inside the container).
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        cmake ninja-build pkg-config libgtk-3-dev \
        xvfb xauth libgl1-mesa-dri mesa-vulkan-drivers \
    && rm -rf /var/lib/apt/lists/*

# The Flutter SDK matching the host's version (3.47.8). The tarball stores
# Google-side file ownership, so git needs a safe.directory exception before
# the flutter tool (a git checkout) can run as root; /repo is the mounted
# host checkout used by tool/test_local_all.sh.
COPY flutter.tar.xz /tmp/flutter.tar.xz
RUN cd /opt \
    && tar xf /tmp/flutter.tar.xz \
    && rm /tmp/flutter.tar.xz \
    && git config --global --add safe.directory /opt/flutter \
    && git config --global --add safe.directory /repo \
    && /opt/flutter/bin/flutter --version \
    && /opt/flutter/bin/flutter config --no-analytics \
    && /opt/flutter/bin/flutter precache --linux

# /opt/llvm/bin first so the flutter tool's CC=clang/CXX=clang++ resolve to
# the LLVM 23 toolchain (the image ships no clang on the default PATH).
ENV PATH=/opt/llvm/bin:/opt/flutter/bin:${PATH}
