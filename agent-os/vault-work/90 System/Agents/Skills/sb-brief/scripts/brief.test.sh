#!/usr/bin/env bash
# Tests for brief.sh against a SYNTHETIC vault pair built in a temp dir.
# Never point this at a real vault: nothing here may read or print real notes.
# Run: scripts/brief.test.sh        (or bin/verify.sh for everything)
set -uo pipefail
BRIEF="$(cd "$(dirname "$0")" && pwd)/brief.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
mkdir -p "$HOME"
W="$T/syn-work"; P="$T/syn-personal"; B="$T/syn-big"
fail=0
report() { printf '%-5s %s\n' "$1" "$2"; }
# commit_at <vault> <date> <msg>: add everything and commit with a backdated timestamp
commit_at() { git -C "$1" add -A && GIT_AUTHOR_DATE="$2T12:00:00" GIT_COMMITTER_DATE="$2T12:00:00" git -C "$1" commit -qm "$3"; }
mk() { # mk <vault> <relpath> <status> <type> <created> <body> [extra frontmatter]
  mkdir -p "$(dirname "$1/$2")"
  { printf -- '---\ntype: %s\nstatus: %s\ncreated: %s\n' "$4" "$3" "$5"; [ -z "${7:-}" ] || printf '%s\n' "$7"; printf -- '---\n\n# t\n\n%s\n' "$6"; } > "$1/$2"
}
for v in "$W" "$P" "$B"; do mkdir -p "$v"; git -C "$v" init -q; git -C "$v" symbolic-ref HEAD refs/heads/main; done

# ---- work vault, old history (2020)
mk "$W" "10 Projects/Staleproj.md" active project 2020-01-01 $'## Current status\nNothing recent.'
mk "$W" "10 Projects/Closedproj.md" archived project 2020-01-01 'closed long ago'
mk "$W" "30 Resources/Old Decision.md" superseded resource 2020-01-01 'old text'
mk "$W" "30 Resources/Newer Decision.md" active resource 2020-01-01 'new text' $'supersedes:\n  - "[[Older Plan]]"'
mk "$W" "30 Resources/Modified Only.md" active resource 2020-01-01 'v1'
mk "$W" "30 Resources/Archived Linker.md" archived resource 2020-01-01 'see [[Old Decision]]'
mk "$W" "20 Areas/Area Live.md" active area 2020-01-01 'see [[Old Decision]] and [[30 Resources/Older Plan|the plan]]'
commit_at "$W" 2020-01-01 old
# ---- work vault, recent history
mk "$W" "10 Projects/Alpha.md" active project 2024-03-01 $'## Current status\nWorking.\n\nHandoff 2026-12-01 — tester\n- repo/branch/commit: example/alpha · main · abc1234\n- done: x\n- next action: publish the beta\n\n## Notes\nprivate'
mk "$W" "10 Projects/Freshproj.md" active project 2024-03-01 'no handoff here, touched now'
mk "$W" "10 Projects/Closedhandoff.md" active project 2024-03-01 $'Handoff 2026-11-20\n- next action: none'
mk "$W" "00 Inbox/SECRET-INBOX-TITLE-ONE.md" active source 2025-07-02 'x'
mk "$W" "00 Inbox/SECRET-INBOX-TITLE-TWO.md" active source 2025-07-02 'x'
mk "$W" "30 Resources/Created Recent.md" active resource 2025-07-01 'fresh'
commit_at "$W" 2025-07-01 recent
printf 'v2\n' >> "$W/30 Resources/Modified Only.md"
commit_at "$W" 2025-08-01 edit
touch "$W/10 Projects/Freshproj.md"; echo more >> "$W/10 Projects/Freshproj.md"; commit_at "$W" "$(date +%F)" now

# ---- personal vault
mk "$P" "10 Projects/Personal Stale.md" active project 2020-01-01 'old'
mk "$P" "00 Inbox/SECRET-PERSONAL-INBOX.md" active source 2025-07-02 'x'
commit_at "$P" 2020-01-01 old
mk "$P" "20 Areas/Personal Created.md" active area 2025-09-01 'new'
commit_at "$P" 2025-09-01 new

# ---- big vault: many stale projects to exercise the output cap
for i in $(seq 1 200); do mk "$B" "10 Projects/Big $i.md" active project 2020-01-01 'x'; done
commit_at "$B" 2020-01-01 big

export SB_WORK_VAULT="$W" SB_PERSONAL_VAULT="$P"
out="$("$BRIEF" 2>&1)"; rc=$?
has()   { if grep -qF -- "$2" <<<"$3"; then report ok "$1"; else report FAIL "$1"; fail=1; fi; }
hasnt() { if grep -qF -- "$2" <<<"$3"; then report FAIL "$1"; fail=1; else report ok "$1"; fi; }

[ "$rc" -eq 0 ] && report ok "default run exits 0" || { report FAIL "default run exits 0"; fail=1; }
# handoff
has   "handoff: open block shows path"        "10 Projects/Alpha.md" "$out"
has   "handoff: shows date"                   "2026-12-01" "$out"
has   "handoff: shows next action"            "publish the beta" "$out"
hasnt "handoff: closed action not listed"     "Closedhandoff.md — handoff" "$out"
# stale
has   "stale: old active project"             "10 Projects/Staleproj.md" "$out"
has   "stale: personal vault too"             "10 Projects/Personal Stale.md" "$out"
hasnt "stale: recently touched not listed"    "Freshproj" "$out"
hasnt "stale: archived not listed"            "Closedproj" "$out"
short="$("$BRIEF" --stale-days 99999 2>&1)"
hasnt "stale: --stale-days raises the bar"    "Staleproj" "$short"
# inbox: counts only
has   "inbox: work count"                     "work: 2" "$out"
has   "inbox: personal count"                 "personal: 1" "$out"
hasnt "inbox: no title (work)"                "SECRET-INBOX" "$out"
hasnt "inbox: no title (personal)"            "SECRET-PERSONAL" "$out"
# superseded
has   "superseded: status superseded linked"  "30 Resources/Old Decision.md" "$out"
has   "superseded: linked from active note"   "20 Areas/Area Live.md" "$out"
has   "superseded: supersedes: target linked" "Older Plan" "$out"
hasnt "superseded: archived source ignored"   "Archived Linker" "$out"
hasnt "superseded: frontmatter is not a link" "Newer Decision.md" "$out"
# --vault
w="$("$BRIEF" --vault work 2>&1)"; p="$("$BRIEF" --vault personal 2>&1)"
has   "vault work: has work project"          "Staleproj" "$w"
hasnt "vault work: no personal project"       "Personal Stale" "$w"
has   "vault personal: has personal project"  "Personal Stale" "$p"
hasnt "vault personal: no work project"       "Staleproj" "$p"
# --since
s="$("$BRIEF" --since 2025-06-01 2>&1)"
has   "since: created note"                   "30 Resources/Created Recent.md" "$s"
has   "since: modified note"                  "30 Resources/Modified Only.md" "$s"
has   "since: personal created"               "20 Areas/Personal Created.md" "$s"
has   "since: grouped by type"                "#### resource" "$s"
hasnt "since: old untouched note absent"      "Closedproj" "$s"
hasnt "since: no inbox titles"                "SECRET-INBOX" "$s"
has   "since: inbox only counted"             "00 Inbox" "$s"
sl="$("$BRIEF" --since 2025-09-15 --vault personal 2>&1)"
hasnt "since: period excludes earlier note"   "Personal Created" "$sl"
# missing vault
m="$(SB_PERSONAL_VAULT="$T/nope" "$BRIEF" --vault personal 2>&1)"; mrc=$?
[ "$mrc" -eq 0 ] && report ok "missing vault exits 0" || { report FAIL "missing vault exits 0"; fail=1; }
[ "$(wc -l <<<"$m" | tr -d ' ')" -eq 1 ] && report ok "missing vault prints one line" || { report FAIL "missing vault prints one line"; fail=1; }
has   "missing vault says so"                 "not found" "$m"
mb="$(SB_PERSONAL_VAULT="$T/nope" "$BRIEF" 2>&1)"
has   "missing one of two: other still runs"  "Staleproj" "$mb"
has   "missing one of two: notice"            "not found" "$mb"
# cap
big="$(SB_WORK_VAULT="$B" "$BRIEF" --vault work 2>&1)"
n="$(wc -l <<<"$big" | tr -d ' ')"
[ "$n" -le 151 ] && report ok "cap: at most ~150 lines ($n)" || { report FAIL "cap: $n lines"; fail=1; }
has   "cap: truncation notice"                "truncated" "$big"
# bad args
"$BRIEF" --since notadate >/dev/null 2>&1; [ $? -eq 2 ] && report ok "bad --since rejected" || { report FAIL "bad --since rejected"; fail=1; }
"$BRIEF" --vault nope >/dev/null 2>&1; [ $? -eq 2 ] && report ok "bad --vault rejected" || { report FAIL "bad --vault rejected"; fail=1; }
exit $fail
