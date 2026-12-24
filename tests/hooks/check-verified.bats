#!/usr/bin/env bats
# Tests for .claude/hooks/check-verified.sh

SCRIPT="${BATS_TEST_DIRNAME}/../../.claude/hooks/check-verified.sh"

setup() {
    WORK="$(mktemp -d "${BATS_TMPDIR}/cv_work.XXXXXX")"
    ORIGIN="$(mktemp -d "${BATS_TMPDIR}/cv_origin.XXXXXX")"
    rmdir "${ORIGIN}"

    # Build WORK first (with an explicit -b main so this is deterministic
    # regardless of the runner's init.defaultBranch), commit, THEN create
    # ORIGIN as a bare clone of that non-empty repo. Cloning an empty bare
    # repo (init --bare, then commit, then push) triggers git's "You appear
    # to have cloned an empty repository" warning and was flaky on CI.
    git init -q -b main "${WORK}"
    git -C "${WORK}" config user.email "test@test.com"
    git -C "${WORK}" config user.name "test"

    mkdir -p "${WORK}/src/commands" "${WORK}/tests/scripts"
    echo "readme" > "${WORK}/README.md"
    git -C "${WORK}" add -A
    git -C "${WORK}" commit -q -m "init"

    git clone -q --bare "${WORK}" "${ORIGIN}"
    git -C "${WORK}" remote add origin "${ORIGIN}"
    git -C "${WORK}" push -q -u origin main

    export CLAUDE_PROJECT_DIR="${WORK}"
}

# Feed the hook a PreToolUse payload for the given Bash command.
run_hook() {
    local payload
    payload="$(jq -n --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}}')"
    run bash "${SCRIPT}" <<< "${payload}"
}

# Put an unverified src/ commit on the branch.
unverified_change() {
    echo "params: {}" >> "${WORK}/src/commands/swiftlint.yml"
    git -C "${WORK}" add -A
    git -C "${WORK}" commit -q -m "change src"
}

teardown() {
    rm -rf "${ORIGIN}" "${WORK}"
}

@test "allows when no src/ or tests/ changes vs origin/main" {
    echo "more" >> "${WORK}/README.md"
    git -C "${WORK}" commit -qam "docs only"

    run_hook "git push -u origin HEAD"
    [ "${status}" -eq 0 ]
    [ -z "${output}" ]
}

@test "denies when src/ changed and no marker exists" {
    echo "params: {}" >> "${WORK}/src/commands/swiftlint.yml"
    git -C "${WORK}" add -A
    git -C "${WORK}" commit -qam "change src"

    run_hook "git push -u origin HEAD"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *'"permissionDecision": "deny"'* ]]
    [[ "${output}" == *"no verification marker"* ]]
}

@test "denies when marker is older than the latest src/ commit" {
    touch "${WORK}/.git/.claude-verified"
    sleep 1
    echo "params: {}" >> "${WORK}/src/commands/swiftlint.yml"
    git -C "${WORK}" add -A
    git -C "${WORK}" commit -qam "change src after marker"

    run_hook "git push -u origin HEAD"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *'"permissionDecision": "deny"'* ]]
    [[ "${output}" == *"newer than the last verified"* ]]
}

@test "allows when marker is newer than the latest src/ commit" {
    echo "params: {}" >> "${WORK}/src/commands/swiftlint.yml"
    git -C "${WORK}" add -A
    git -C "${WORK}" commit -qam "change src"
    sleep 1
    touch "${WORK}/.git/.claude-verified"

    run_hook "git push -u origin HEAD"
    [ "${status}" -eq 0 ]
    [ -z "${output}" ]
}

@test "allows when tests/ changed and marker is fresh" {
    echo "@test \"x\" { true; }" >> "${WORK}/tests/scripts/foo.bats"
    git -C "${WORK}" add -A
    git -C "${WORK}" commit -qam "change tests"
    sleep 1
    touch "${WORK}/.git/.claude-verified"

    run_hook "git push -u origin HEAD"
    [ "${status}" -eq 0 ]
    [ -z "${output}" ]
}

@test "allows when there is no origin/main baseline" {
    git -C "${WORK}" remote remove origin

    run_hook "git push -u origin HEAD"
    [ "${status}" -eq 0 ]
    [ -z "${output}" ]
}

@test "allows when origin exists but origin/main was never fetched" {
    # A remote configured but with no matching remote-tracking ref at all
    # (e.g. origin/main was pruned, or the remote's default branch differs).
    git -C "${WORK}" remote remove origin
    git -C "${WORK}" remote add origin "${ORIGIN}"

    run_hook "git push -u origin HEAD"
    [ "${status}" -eq 0 ]
    [ -z "${output}" ]
}

@test "gates every form of git push" {
    unverified_change
    local cmd
    for cmd in "git push" "git -C /tmp/x push origin b" "cd /tmp && git push -f" \
        "GIT_CONFIG_GLOBAL=/dev/null git -c credential.helper= push" \
        'bash -c "git push"' $'git \\\n  push' "true; (git push)" "git send-pack origin b"; do
        run_hook "${cmd}"
        [[ "${output}" == *'"permissionDecision": "deny"'* ]] || { echo "not gated: ${cmd}"; return 1; }
    done
}

@test "does not decide on commands that are not a push" {
    unverified_change
    local cmd
    for cmd in "ls" "git status" "git log --oneline" "echo pushed"; do
        run_hook "${cmd}"
        [ "${status}" -eq 0 ]
        [ -z "${output}" ] || { echo "gated: ${cmd}"; return 1; }
    done
}

@test "fails closed when the hook input is unreadable" {
    unverified_change
    run bash "${SCRIPT}" <<< "not json"
    [[ "${output}" == *'"permissionDecision": "deny"'* ]]
}

@test "denies a push chained with a command that changes commits" {
    local cmd
    for cmd in "git commit -am x && git push" $'git rebase main\ngit push' \
        "git -C /tmp/x cherry-pick abc; git -C /tmp/x push" "git switch other && git push"; do
        run_hook "${cmd}"
        [[ "${output}" == *"as its own command"* ]] || { echo "not gated: ${cmd}"; return 1; }
    done
}
