#!/usr/bin/env bash
# Tests for sb-stop.sh: turn counting, when it blocks, and what the reminder says.
# State goes to a temp XDG_STATE_HOME; nothing real is read. Run: bin/sb-stop.test.sh
set -uo pipefail
HOOK="$(cd "$(dirname "$0")" && pwd)/sb-stop.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export XDG_STATE_HOME="$T/state" SB_WORK_VAULT="$T/vault-work" SB_PERSONAL_VAULT="$T/vault-personal"
export SB_FIRST=6 SB_EVERY=12
mkdir -p "$T/cwd"; cd "$T/cwd" || exit 1
fail=0
report() { printf '%-5s %s\n' "$1" "$2"; }
LAST_OUT=""; LAST_RC=0
stop() {  # stop <session_id> [stop_hook_active]
  LAST_OUT="$(printf '{"session_id":"%s","stop_hook_active":%s}' "$1" "${2:-false}" | "$HOOK" 2>&1)"; LAST_RC=$?
}
expect_rc() { if [ "$LAST_RC" -eq "$2" ]; then report ok "$1"; else report FAIL "$1 (rc $LAST_RC, want $2)"; fail=1; fi; }
expect_has() { if grep -qF -- "$2" <<<"$LAST_OUT"; then report ok "$1"; else report FAIL "$1 (missing: $2)"; fail=1; fi; }

for i in 1 2 3 4 5; do stop a; [ "$LAST_RC" -eq 0 ] || break; done
expect_rc "no block before turn SB_FIRST (turns 1-5)" 0

stop a
expect_rc  "blocks exactly at SB_FIRST (turn 6)" 2
expect_has "reminder asks for the capture check" "sb_capture"
expect_has "reminder asks whether the owner corrected you reusably" "correct you in a reusable way"
expect_has "reminder asks for ONE MEMORY.md line with scope" "ONE line for Memory/MEMORY.md"
expect_has "reminder names the scope" "global / project / client"
expect_has "reminder waits for the owner's yes" "wait for"
expect_has "one-off must not become global" "one-off"

for i in 7 8 9 10 11 12 13 14 15 16 17; do stop a; [ "$LAST_RC" -eq 0 ] || { report FAIL "unexpected block at turn $i"; fail=1; }; done
expect_rc "quiet between checkpoints (turns 7-17)" 0
stop a
expect_rc  "blocks again SB_EVERY turns later (turn 18)" 2
expect_has "second reminder has the correction question too" "correct you in a reusable way"

for i in 1 2 3 4 5 6 7 8; do stop h true; [ "$LAST_RC" -eq 0 ] || { report FAIL "stop_hook_active blocked"; fail=1; }; done
expect_rc "stop_hook_active=true never blocks" 0
stop h
expect_rc "stop_hook_active does not advance the counter (first real turn is quiet)" 0

for i in 1 2 3 4 5; do stop b; done
expect_rc "separate session keeps its own counter (b turn 5 quiet)" 0
stop b
expect_rc "separate session blocks at its own turn 6" 2

# silent inside a vault
LAST_OUT="$(printf '{"session_id":"v","cwd":"%s"}' "$T/vault-work/10 Projects" | SB_FIRST=1 "$HOOK" 2>&1)"; LAST_RC=$?
expect_rc "never blocks inside the vault" 0
exit $fail
