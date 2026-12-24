#!/usr/bin/env bats
# Tests for src/scripts/spm_ssh_setup.sh

SCRIPT="${BATS_TEST_DIRNAME}/../../src/scripts/spm_ssh_setup.sh"
STUBS="${BATS_TEST_DIRNAME}/../stubs"
SYSTEM_PATH="/usr/bin:/bin:/usr/sbin:/sbin"

setup() {
    export STUB_CALL_LOG="${BATS_TMPDIR}/calls_${BATS_TEST_NUMBER}.log"
    rm -f "${STUB_CALL_LOG}"
    export PATH="${STUBS}:${SYSTEM_PATH}"
    HOME="$(mktemp -d "${BATS_TMPDIR}/home.XXXXXX")"
    export HOME
}

@test "writes pinned github and bitbucket keys and removes id_rsa" {
    mkdir -p "${HOME}/.ssh"
    : > "${HOME}/.ssh/id_rsa"
    run bash "${SCRIPT}"
    [ "${status}" -eq 0 ]
    [ ! -f "${HOME}/.ssh/id_rsa" ]
    grep -q "^github.com ssh-ed25519 " "${HOME}/.ssh/known_hosts"
    grep -q "^bitbucket.org ssh-ed25519 " "${HOME}/.ssh/known_hosts"
    [ "$(grep -c . "${HOME}/.ssh/known_hosts")" -eq 6 ]
}

@test "never scans hosts over the network" {
    run bash "${SCRIPT}"
    [ "${status}" -eq 0 ]
    [ ! -s "${STUB_CALL_LOG}" ]
}

@test "is idempotent and keeps existing entries" {
    mkdir -p "${HOME}/.ssh"
    echo "example.com ssh-ed25519 AAAA" > "${HOME}/.ssh/known_hosts"
    bash "${SCRIPT}"
    run bash "${SCRIPT}"
    [ "${status}" -eq 0 ]
    [ "$(grep -c . "${HOME}/.ssh/known_hosts")" -eq 7 ]
}
