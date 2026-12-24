#!/usr/bin/env bash
# .claude/hooks/check-verified.sh
#
# PreToolUse gate (matcher: Bash): blocks `git push` when src/ or tests/ have
# commits (vs origin/main) newer than the last successful pack + validate run.
# The marker is stamped by .claude/hooks/pack-validate.sh (PostToolUse on
# Edit|Write) after `cd src && ./pack.sh` succeeds.
#
# Reads tool_input.command from the PreToolUse stdin JSON and gates only
# commands that push (the `if` filter on a hook registration is not reliable).
# Unreadable input is treated as a push (fail closed).
#
# Never emits "allow": that would skip the user's own permission prompt for the
# whole command. Passing the gate means no decision (exit 0, no output).
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(pwd)}"

INPUT_JSON=""
if [[ ! -t 0 ]]; then
    INPUT_JSON="$(cat)"
fi
COMMAND="$(jq -r '.tool_input.command // empty' <<<"${INPUT_JSON}" 2>/dev/null || true)"

# One line, without quotes, backslashes or line continuations.
normalize() {
    local cmd="$1"
    cmd="${cmd//$'\\\n'/}"
    cmd="${cmd//$'\n'/ ; }"
    cmd="${cmd//[\'\"\\]/}"
    printf '%s' "${cmd}"
}

# True for `git ... push` in any position: global options, env prefixes,
# chains, subshells, `bash -c "..."`, and line continuations.
is_push() {
    local re='(^|[^[:alnum:]_])git([^[:alnum:]_].*)?[^[:alnum:]_](push|send-pack)([^[:alnum:]_]|$)'
    [[ "$(normalize "$1")" =~ ${re} ]]
}

# True when the command also creates or moves commits. The hook runs before
# the command, so it could not judge what such a push would send.
moves_head() {
    local re='(^|[^[:alnum:]_])git[[:space:]]([^;&|]*[[:space:]])?(commit|merge|rebase|cherry-pick|revert|am|pull|reset|switch|checkout)([^[:alnum:]_.-]|$)'
    [[ "$(normalize "$1")" =~ ${re} ]]
}

pass() {
    exit 0
}

deny() {
    local reason="$1"
    jq -n --arg reason "${reason}" '{
        hookSpecificOutput: {
            hookEventName: "PreToolUse",
            permissionDecision: "deny",
            permissionDecisionReason: $reason
        }
    }'
    exit 0
}

if [[ -n "${COMMAND}" ]] && ! is_push "${COMMAND}"; then
    pass
fi

cd "${PROJECT_DIR}"

# Not a git repo (shouldn't happen for this repo, but never block blindly).
if ! git rev-parse --git-dir &>/dev/null; then
    pass
fi

BASE_REF="origin/main"
if ! git rev-parse --verify --quiet "${BASE_REF}" &>/dev/null; then
    # No remote baseline to diff against — nothing to gate on.
    pass
fi

if [[ -n "${COMMAND}" ]] && moves_head "${COMMAND}"; then
    deny "Run git push as its own command: this one also changes commits or branches, which the gate cannot check in advance. For a commit message that mentions push, use git commit -F <file>."
fi

CHANGED_FILES="$(git diff --name-only "${BASE_REF}"...HEAD -- src tests 2>/dev/null || true)"

if [[ -z "${CHANGED_FILES}" ]]; then
    pass
fi

GIT_DIR="$(git rev-parse --absolute-git-dir 2>/dev/null || true)"
if [[ -z "${GIT_DIR}" ]]; then
    # Should be unreachable (the git-dir check above already passed), but
    # never hard-fail the hook over an unexpected git quirk — fail open.
    pass
fi
MARKER="${GIT_DIR}/.claude-verified"

if [[ ! -f "${MARKER}" ]]; then
    deny "src/ or tests/ changed vs origin/main but no verification marker (${MARKER}) exists yet. Edit a file under src/{commands,jobs,executors,examples}/ or src/@orb.yml to trigger the pack-validate hook before pushing."
fi

# GNU stat first: on Linux `stat -f %m` is filesystem mode (prints the mount
# point and SUCCEEDS), so BSD-first ordering silently returns garbage there.
MARKER_MTIME="$(stat -c %Y "${MARKER}" 2>/dev/null || stat -f %m "${MARKER}" 2>/dev/null || echo 0)"
LATEST_COMMIT_TS="$(git log -1 --format=%ct "${BASE_REF}"...HEAD -- src tests 2>/dev/null || echo 0)"
LATEST_COMMIT_TS="${LATEST_COMMIT_TS:-0}"

# POSIX test instead of (( )): a false arithmetic command trips `set -e`
# (GNU bash 5 on cimg/base) and killed the deny path with exit 1.
if [ "${MARKER_MTIME}" -gt "${LATEST_COMMIT_TS}" ]; then
    pass
fi

deny "src/ or tests/ have commits newer than the last verified pack/validate run (${MARKER}). Edit an orb source file again to re-trigger the pack-validate hook before pushing."
