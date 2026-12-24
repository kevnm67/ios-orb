#!/bin/bash
set -euo pipefail

# Install bats-core + kcov on a cimg/base (Ubuntu 24.04) executor.
# kcov was dropped from Ubuntu 24.04 repos, so build it from a pinned
# source release. The CI job caches KCOV_PREFIX keyed on KCOV_VERSION.

KCOV_VERSION="${KCOV_VERSION:-v44}"
# SHA-256 of the v44 source tarball; update together with KCOV_VERSION.
KCOV_SHA256="${KCOV_SHA256:-b3842b5d918699e2ce428be4c8e8232dc4083e2b28a16bf3ecb1d226e25fdb85}"
KCOV_PREFIX="${KCOV_PREFIX:-$HOME/kcov}"

# Some executors (e.g. already-root containers) have no sudo binary at all.
if [ "$(id -u)" -eq 0 ]; then
    SUDO=""
else
    SUDO="sudo"
fi

${SUDO} apt-get update -qq
${SUDO} apt-get install -y bats cmake g++ binutils-dev libssl-dev \
    libcurl4-openssl-dev libdw-dev libiberty-dev zlib1g-dev

if [ ! -x "${KCOV_PREFIX}/bin/kcov" ]; then
    workdir="$(mktemp -d)"
    curl -fsSL -o "$workdir/kcov.tar.gz" \
        "https://github.com/SimonKagstrom/kcov/archive/refs/tags/${KCOV_VERSION}.tar.gz"
    echo "${KCOV_SHA256}  $workdir/kcov.tar.gz" | sha256sum -c -
    tar -xzf "$workdir/kcov.tar.gz" -C "$workdir" --strip-components=1
    cmake -S "$workdir" -B "$workdir/build" \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$KCOV_PREFIX"
    make -C "$workdir/build" -j"$(nproc)"
    make -C "$workdir/build" install
    rm -rf "$workdir"
fi

${SUDO} ln -sf "${KCOV_PREFIX}/bin/kcov" /usr/local/bin/kcov

bats --version
kcov --version | head -1
