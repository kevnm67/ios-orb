#!/usr/bin/env bats
# Tests for scripts/ci/install-script-test-deps.sh. Every system command is
# stubbed: nothing is installed, downloaded or linked.

SCRIPT="${BATS_TEST_DIRNAME}/../../scripts/ci/install-script-test-deps.sh"

setup() {
    TEST_ROOT="$(mktemp -d "${BATS_TMPDIR}/install-deps.XXXXXX")"
    STUBS="${TEST_ROOT}/bin"
    CALLS="${TEST_ROOT}/calls.log"
    mkdir -p "${STUBS}"
    touch "${CALLS}"
    export CALLS
    export KCOV_PREFIX="${TEST_ROOT}/kcov"
    unset KCOV_VERSION KCOV_SHA256

    for cmd in apt-get cmake make ln tar bats kcov; do
        stub "${cmd}" 'exit 0'
    done
    stub nproc 'echo 2'
    stub id 'echo "${STUB_UID:-0}"'
    stub sudo '"$@"'
    # curl -fsSL -o <file> <url>
    stub curl 'printf "tarball" >"$3"'
}

# stub <name> <body>: a command on PATH that logs its call, then runs <body>.
stub() {
    printf '#!/usr/bin/env bash\necho "%s $*" >>"$CALLS"\n%s\n' "$1" "$2" >"${STUBS}/$1"
    chmod +x "${STUBS}/$1"
}

tarball_sha() {
    printf 'tarball' | sha256sum | cut -d' ' -f1
}

run_script() {
    PATH="${STUBS}:${PATH}" run bash "${SCRIPT}"
}

@test "builds the pinned kcov release when the checksum matches" {
    export KCOV_SHA256="$(tarball_sha)"
    run_script
    [ "$status" -eq 0 ]
    grep -q '^curl .*refs/tags/v44.tar.gz$' "${CALLS}"
    grep -q '^tar -xzf ' "${CALLS}"
    grep -q '^make .* install$' "${CALLS}"
    grep -qx "ln -sf ${KCOV_PREFIX}/bin/kcov /usr/local/bin/kcov" "${CALLS}"
}

@test "stops before unpacking when the download does not match the pinned checksum" {
    run_script
    [ "$status" -ne 0 ]
    ! grep -q '^tar ' "${CALLS}"
    ! grep -q '^cmake ' "${CALLS}"
}

@test "downloads the requested version" {
    export KCOV_VERSION=v99
    export KCOV_SHA256="$(tarball_sha)"
    run_script
    [ "$status" -eq 0 ]
    grep -q '^curl .*refs/tags/v99.tar.gz$' "${CALLS}"
}

@test "reuses a cached kcov without downloading" {
    mkdir -p "${KCOV_PREFIX}/bin"
    printf '#!/bin/sh\n' >"${KCOV_PREFIX}/bin/kcov"
    chmod +x "${KCOV_PREFIX}/bin/kcov"
    run_script
    [ "$status" -eq 0 ]
    ! grep -q '^curl ' "${CALLS}"
}

@test "uses sudo when not running as root" {
    export STUB_UID=1000
    export KCOV_SHA256="$(tarball_sha)"
    run_script
    [ "$status" -eq 0 ]
    grep -q '^sudo apt-get update' "${CALLS}"
    grep -q '^sudo ln -sf ' "${CALLS}"
}
