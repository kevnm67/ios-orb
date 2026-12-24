#!/usr/bin/env bats
# Tests for scripts/ci/run-script-tests.sh with kcov stubbed: the stub records
# each call and writes the merged report, without running any test.

SCRIPT="${BATS_TEST_DIRNAME}/../../scripts/ci/run-script-tests.sh"

setup() {
    TEST_ROOT="$(mktemp -d "${BATS_TMPDIR}/run-tests.XXXXXX")"
    STUBS="${TEST_ROOT}/bin"
    CALLS="${TEST_ROOT}/calls.log"
    mkdir -p "${STUBS}"
    export CALLS
    export COVERAGE_DIR="${TEST_ROOT}/coverage"
    cat >"${STUBS}/kcov" <<'STUB'
#!/usr/bin/env bash
echo "kcov $*" >>"$CALLS"
if [ "$1" = "--merge" ] && [ -z "${STUB_NO_REPORT:-}" ]; then
    mkdir -p "$2/kcov-merged"
    echo '<coverage/>' >"$2/kcov-merged/cobertura.xml"
    echo '{}' >"$2/kcov-merged/coverage.json"
elif [ "$1" = "--merge" ]; then
    mkdir -p "$2"
fi
STUB
    chmod +x "${STUBS}/kcov"
}

@test "measures orb, CI and hook scripts and writes the merged report" {
    PATH="${STUBS}:${PATH}" run bash "${SCRIPT}"
    [ "$status" -eq 0 ]
    [ -f "${COVERAGE_DIR}/cobertura.xml" ]
    grep -q -- '--include-path=.*/src/scripts,.*/scripts/ci,.*/\.claude/hooks' "${CALLS}"
    grep -q 'bats .*/tests/scripts/spm_ssh_setup.bats' "${CALLS}"
    grep -q 'bats .*/tests/ci/install-script-test-deps.bats' "${CALLS}"
    grep -q 'bats .*/tests/hooks/check-verified.bats' "${CALLS}"
}

@test "fails when the merge produces no report" {
    export STUB_NO_REPORT=1
    PATH="${STUBS}:${PATH}" run bash "${SCRIPT}"
    [ "$status" -ne 0 ]
    [[ "$output" == *"cobertura.xml not found"* ]]
}
