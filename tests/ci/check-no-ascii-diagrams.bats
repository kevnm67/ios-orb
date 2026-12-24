#!/usr/bin/env bats
# Tests for scripts/ci/check-no-ascii-diagrams.py (arrow detection)

SCRIPT="${BATS_TEST_DIRNAME}/../../scripts/ci/check-no-ascii-diagrams.py"

setup() {
    TEST_ROOT="$(mktemp -d "${BATS_TMPDIR}/no-ascii.XXXXXX")"
    cd "${TEST_ROOT}"
}

write_fence() {
    printf '# T\n\n```text\n%s\n%s\n```\n' "$1" "$2" > README.md
}

@test "flags a single-dash arrow in a text fence" {
    write_fence "build" "a -> b"
    run python3 -I "$SCRIPT" README.md
    [ "$status" -ne 0 ]
}

@test "flags a multi-dash arrow in a text fence" {
    write_fence "build" "a ---> b"
    run python3 -I "$SCRIPT" README.md
    [ "$status" -ne 0 ]
}

@test "flags reverse and fat arrows" {
    write_fence "build" "a <-- b"
    run python3 -I "$SCRIPT" README.md
    [ "$status" -ne 0 ]
    write_fence "build" "a ==> b"
    run python3 -I "$SCRIPT" README.md
    [ "$status" -ne 0 ]
}

@test "passes plain prose in a text fence" {
    write_fence "hello world" "second line"
    run python3 -I "$SCRIPT" README.md
    [ "$status" -eq 0 ]
}
