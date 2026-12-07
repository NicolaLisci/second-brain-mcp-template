#!/usr/bin/env bash
# Tests for sb-context.sh against a SYNTHETIC vault built in a temp dir.
# Never point this at a real vault: nothing here may read or print real notes.
# Run: bin/sb-context.test.sh        (or bin/verify.sh for everything)
#
#   has / hasnt  assert the behaviour we want and have.
#   todo <card>  documents behaviour that is WRONG today and belongs to a tracked task.
#                It passes while the bug is there and fails once it is fixed, so whoever
#                fixes it must turn it into a has/hasnt with the right expectation.
set -uo pipefail
HOOK="$(cd "$(dirname "$0")" && pwd)/sb-context.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
V="$T/vault-work"
mkdir -p "$HOME/projects/alpha/src" "$HOME/projects/alpha-wt/x" "$HOME/projects/a.b" "$HOME/projects/unknown" \
         "$HOME/projects/my other/src" "$HOME/projects/my proj/src" "$HOME/projects/big" \
         "$V/10 Projects" "$V/20 Areas" "$V/00 Inbox"

note() { printf -- '---\ntype: project\nstatus: active\n---\n\n# %s\n\n%s\n' "$1" "$2"; }
note "Alpha" $'## Current status\nSynthetic status line for alpha. Lives in ~/projects/alpha.\n\n## Notes\nprivate-tail-marker' > "$V/10 Projects/Alpha.md"
note "Axb"   $'## Current status\nSynthetic note about projects/aXb only.' > "$V/10 Projects/Axb.md"
note "A dot b" $'## Current status\nSynthetic note about projects/a.b literal.' > "$V/10 Projects/Adotb.md"
note "Alphabet" $'## Current status\nSynthetic alphabet note about projects/alphabet.' > "$V/10 Projects/Alphabet.md"
note "Spaces" $'## Current status\nSynthetic note about projects/my other and projects/my proj.' > "$V/10 Projects/Spaces.md"
{ printf -- '---\ntype: project\n---\n\n# Big\n\n## Current status\nSynthetic big note about projects/big.\n'
  for i in $(seq 1 80); do printf 'filler line %s for the budget test\n' "$i"; done
  printf 'tail-line-end-marker\n'; } > "$V/10 Projects/Big.md"
note "Inbox one" "synthetic inbox body" > "$V/00 Inbox/2026-01-01 inbox-one.md"

# handoff fixtures: synthetic repos on branch main, plus a project note recording a handoff
mkrepo() { # mkrepo <name> <commits>
  local d="$HOME/projects/$1" i
  mkdir -p "$d"; git -C "$d" init -q; git -C "$d" symbolic-ref HEAD refs/heads/main
  for i in $(seq 1 "$2"); do git -C "$d" commit -qm "c$i" --allow-empty; done
}
handoff_note() { # handoff_note <name> <branch> <sha>
  note "$1" "$(printf '## Current status\nSynthetic status for projects/%s.\n\nHandoff 2026-12-07 — tester\n- repo/branch/commit: example/%s · %s · %s\n- done: x\n- verified: true → ok\n- blocked by: nothing\n- next action: y\n\n## Notes\nprivate' "$1" "$1" "$2" "$3")" > "$V/10 Projects/$1.md"
}
mkrepo hoaligned 2; handoff_note hoaligned main "$(git -C "$HOME/projects/hoaligned" rev-parse --short HEAD)"
mkrepo hoahead 3;   handoff_note hoahead main "$(git -C "$HOME/projects/hoahead" rev-parse --short HEAD~2)"
HOAHEAD_OLD="$(git -C "$HOME/projects/hoahead" rev-parse --short HEAD~2)"
HOAHEAD_NOW="$(git -C "$HOME/projects/hoahead" rev-parse --short HEAD)"
mkrepo hounknown 1; handoff_note hounknown main deadbee
mkrepo hobranch 1;  handoff_note hobranch release "$(git -C "$HOME/projects/hobranch" rev-parse --short HEAD)"
mkdir -p "$HOME/projects/honogit"; handoff_note honogit main deadbee

git -C "$V" init -q && git -C "$V" add -A && git -C "$V" commit -qm init
# a reachable remote, so a normal pull succeeds; a copy of the vault gets a remote that does not exist
git init -q --bare "$T/remote.git" && git -C "$V" remote add origin "$T/remote.git" && git -C "$V" push -q -u origin HEAD 2>/dev/null
cp -R "$V" "$T/broken-work" && git -C "$T/broken-work" remote set-url origin "$T/does-not-exist.git"

# a real git repo with a linked worktree that lives OUTSIDE ~/projects under another name
git -C "$HOME/projects/alpha" init -q && git -C "$HOME/projects/alpha" commit -qm init --allow-empty
git -C "$HOME/projects/my proj" init -q && git -C "$HOME/projects/my proj" commit -qm init --allow-empty
git -C "$HOME/projects/alpha" worktree add -q "$T/elsewhere/feature-branch" -b feature >/dev/null 2>&1

run() { SB_WORK_VAULT="${VAULT:-$V}" SB_PERSONAL_VAULT="${PVAULT:-$T/vault-personal}" "$HOOK" "$1" 2>&1; }
fail=0
report() { printf '%-5s %s\n' "$1" "$2"; }
has()   { if grep -qF -- "$3" <<<"$(run "$2")"; then report ok "$1"; else report FAIL "$1 (missing: $3)"; fail=1; fi; }
hasnt() { if grep -qF -- "$3" <<<"$(run "$2")"; then report FAIL "$1 (unexpected: $3)"; fail=1; else report ok "$1"; fi; }
todo()  { # todo <card> <name> <cwd> <text present only while the bug exists>
  if grep -qF -- "$4" <<<"$(run "$3")"; then report "todo" "$2 [$1]"
  else report FAIL "$2: fixed — turn this case into has/hasnt and drop the todo [$1]"; fail=1; fi; }

has   "project note found from ~/projects/<name>"        "$HOME/projects/alpha"        "Synthetic status line for alpha"
has   "found from a subdirectory"                        "$HOME/projects/alpha/src"    "Synthetic status line for alpha"
has   "-wt suffix maps to the parent project"            "$HOME/projects/alpha-wt/x"   "Synthetic status line for alpha"
hasnt "the Notes section is never injected"              "$HOME/projects/alpha"        "private-tail-marker"
has   "unknown project says so"                          "$HOME/projects/unknown"      "No vault project note declares"
has   "unknown project suggests the folder: field"       "$HOME/projects/unknown"      "folder: unknown"
has   "standing rules always printed"                    "$HOME/projects/unknown"      "run \`sb_search\` before re-deriving"
if [ -z "$(run "$V/10 Projects")" ]; then report ok "silent inside the vault"; else report FAIL "silent inside the vault"; fail=1; fi
if out="$(printf '{"cwd":"%s"}' "$HOME/projects/alpha" | SB_WORK_VAULT="$V" "$HOOK" 2>&1)" && grep -qF "Synthetic status line" <<<"$out"; then report ok "cwd read from hook JSON on stdin"; else report FAIL "cwd read from hook JSON on stdin"; fail=1; fi
if out="$(SB_WORK_VAULT="$T/no-such-vault" "$HOOK" "$HOME/projects/alpha" 2>&1)" && [ -z "$out" ]; then report ok "no work vault: silent, exit 0"; else report FAIL "no work vault: silent, exit 0"; fail=1; fi

has   "worktree outside ~/projects resolves to the main repo name" "$T/elsewhere/feature-branch" "Synthetic status line for alpha"
has   "git repo path with spaces"                        "$HOME/projects/my proj/src"  "projects/my other and projects/my proj"
has   "non-git path with spaces (fallback)"              "$HOME/projects/my other/src" "projects/my other and projects/my proj"
has   "project name is literal: a.b finds its own note"  "$HOME/projects/a.b"           "Synthetic note about projects/a.b literal"
hasnt "project name is literal: a.b does not match aXb"  "$HOME/projects/a.b"           "Synthetic note about projects/aXb"
hasnt "word boundary kept: alpha does not match alphabet" "$HOME/projects/alpha"       "Synthetic alphabet note"
has   "Inbox count shown when no project matched"        "$HOME/projects/unknown"      "Inbox waiting for promotion (1)"
has   "Inbox header points to sb-review"                 "$HOME/projects/unknown"      "— run sb-review"
hasnt "Inbox titles hidden when no project matched"      "$HOME/projects/unknown"      "- Inbox one"
has   "Inbox titles shown when a project matched"        "$HOME/projects/alpha"        "- Inbox one"
hasnt "no stale warning when the pull works"             "$HOME/projects/alpha"        "not updated"
BROKEN_DATE="$(git -C "$T/broken-work" log -1 --date=short --format=%cd)"
VAULT="$T/broken-work" has "pull failure prints one warning with last commit date" "$HOME/projects/alpha" "Vault not updated (last commit: $BROKEN_DATE)"
VAULT="$T/broken-work" has "pull failure still prints project context"            "$HOME/projects/alpha" "Synthetic status line for alpha"
if [ "$(VAULT="$T/broken-work" run "$HOME/projects/alpha" | grep -c 'Vault not updated')" = 1 ]; then report ok "warning printed exactly once"; else report FAIL "warning printed exactly once"; fail=1; fi
if [ -z "$(VAULT="$T/broken-work" run "$T/broken-work/10 Projects")" ]; then report ok "no pull and no warning inside the vault"; else report FAIL "no pull and no warning inside the vault"; fail=1; fi

# a pull that hangs must be cut at SB_PULL_TIMEOUT (system timeout, then the portable fallback)
mkdir "$T/fakebin"; REALGIT="$(command -v git)"
printf '#!/bin/sh\nfor a in "$@"; do [ "$a" = pull ] && exec sleep 30; done\nexec "%s" "$@"\n' "$REALGIT" > "$T/fakebin/git"; chmod +x "$T/fakebin/git"
for mode in "" 1; do
  start=$SECONDS
  out="$(PATH="$T/fakebin:$PATH" SB_PULL_TIMEOUT=2 SB_FORCE_PORTABLE_TIMEOUT=$mode run "$HOME/projects/alpha")"; took=$((SECONDS - start))
  label="hanging pull is cut at the timeout${mode:+ (portable fallback)}"
  if [ "$took" -le 5 ] && grep -qF "Vault not updated" <<<"$out" && grep -qF "Synthetic status line" <<<"$out"; then report ok "$label"; else report FAIL "$label (took ${took}s)"; fail=1; fi
done

# output budget: the rules block survives the cut
SB_CONTEXT_MAX_CHARS=700 has   "budget: truncation notice printed"  "$HOME/projects/big" "output truncated"
SB_CONTEXT_MAX_CHARS=700 has   "budget: rules block survives"       "$HOME/projects/big" "run \`sb_search\` before re-deriving"
SB_CONTEXT_MAX_CHARS=700 has   "budget: rules block survives whole" "$HOME/projects/big" "next actions before leaving unfinished work."
SB_CONTEXT_MAX_CHARS=700 hasnt "budget: tail of the note is cut"    "$HOME/projects/big" "tail-line-end-marker"
len="$(SB_CONTEXT_MAX_CHARS=700 run "$HOME/projects/big" | wc -m)"
if [ "$len" -le 720 ]; then report ok "budget: output stays within the limit ($len chars)"; else report FAIL "budget: output $len chars"; fail=1; fi
hasnt "budget: default is not hit by a small note"       "$HOME/projects/alpha" "output truncated"
SB_CONTEXT_MAX_CHARS=abc has "budget: invalid value falls back to the default" "$HOME/projects/alpha" "Synthetic status line for alpha"

# handoff staleness notice
hasnt "handoff: aligned prints no notice"                "$HOME/projects/hoaligned"    "Handoff outdated"
hasnt "handoff: aligned prints no other notice"          "$HOME/projects/hoaligned"    "not found"
has   "handoff: aligned note is still injected"          "$HOME/projects/hoaligned"    "Synthetic status for projects/hoaligned"
has   "handoff: two commits ahead"                       "$HOME/projects/hoahead"      "Handoff outdated by 2 commits (recorded $HOAHEAD_OLD, now $HOAHEAD_NOW)"
has   "handoff: unknown sha"                             "$HOME/projects/hounknown"    "Handoff: commit deadbee not found in this repo"
has   "handoff: other branch"                            "$HOME/projects/hobranch"     "Handoff recorded on branch release, you are on main"
hasnt "handoff: no git repo, no notice"                  "$HOME/projects/honogit"      "Handoff outdated"
hasnt "handoff: no git repo, no not-found"               "$HOME/projects/honogit"      "not found"
hasnt "handoff: note without handoff is unchanged"       "$HOME/projects/alpha"        "Handoff"
SB_CONTEXT_MAX_CHARS=100 has "handoff: notice survives a tiny budget" "$HOME/projects/hoahead" "Handoff outdated by 2 commits"
SB_CONTEXT_MAX_CHARS=100 has "handoff: rules survive a tiny budget"   "$HOME/projects/hoahead" "next actions before leaving unfinished work."

# folder: frontmatter. Synthetic personal vault next to the work one.
P="$T/vault-personal"
mkdir -p "$P/10 Projects" "$P/20 Areas" "$P/00 Inbox" "$HOME/projects/fl" "$HOME/projects/fl-handoff" \
         "$HOME/projects/fsingle" "$HOME/projects/fquoted" "$HOME/projects/fq2" "$HOME/projects/fwin" "$HOME/projects/famb" \
         "$HOME/projects/fpers" "$HOME/projects/fnone"
fnote() { # fnote <file> <title> <frontmatter folder line> <body>
  printf -- '---\ntype: project\n%s\n---\n\n# %s\n\n%s\n' "$3" "$2" "$4" > "$1"; }
fnote "$V/10 Projects/Flist.md"   "Flist"   'folder: [fl, fl-other]'   $'## Current status\nSynthetic folder-list body.'
fnote "$V/10 Projects/Fsingle.md" "Fsingle" 'folder: fsingle'          $'## Current status\nSynthetic single-value body.'
fnote "$V/10 Projects/Fquoted.md" "Fquoted" "folder: [\"fquoted\", 'fq2']" $'## Current status\nSynthetic quoted body.'
fnote "$V/10 Projects/Falias.md"  "Falias"  'folder: [fl-handoff]'     $'## Current status\nSynthetic alias body.'
fnote "$V/10 Projects/Fwin.md"    "Fwin"    'folder: [fwin]'           $'## Current status\nSynthetic winner body.'
fnote "$V/20 Areas/Fmention.md"   "Fmention" 'status: active'          $'## Current status\nSynthetic mention body about projects/fwin.'
fnote "$V/10 Projects/Famb1.md"   "Famb1"   'folder: [famb]'           $'## Current status\nSynthetic ambiguous body one.'
fnote "$P/10 Projects/Famb2.md"   "Famb2"   'folder: famb'             $'## Current status\nSynthetic ambiguous body two.'
fnote "$P/10 Projects/Fpers.md"   "Fpers"   'folder: [fpers]'          $'## Current status\nSynthetic personal body.'
fnote "$V/10 Projects/Falphabet.md" "Falphabet" 'folder: [alphabet]'   $'## Current status\nSynthetic folder-alphabet body.'
note "Personal inbox one" "synthetic personal inbox body" > "$P/00 Inbox/2026-01-02 pinbox-one.md"
# the Work Inbox gets a distinctive title too, to prove it is not shown for personal projects
note "Work inbox marker" "x" > "$V/00 Inbox/2026-01-03 work-marker.md"
git -C "$V" add -A && git -C "$V" commit -qm folders

has   "folder: list match"                         "$HOME/projects/fl"         "Synthetic folder-list body"
has   "folder: single value match"                 "$HOME/projects/fsingle"    "Synthetic single-value body"
has   "folder: double-quoted value"                "$HOME/projects/fquoted"    "Synthetic quoted body"
has   "folder: single-quoted value"                "$HOME/projects/fq2"        "Synthetic quoted body"
has   "folder: alias directory maps to the same note" "$HOME/projects/fl-handoff" "Synthetic alias body"
hasnt "folder: alias note is not injected for the main directory" "$HOME/projects/fl" "Synthetic alias body"
has   "folder match wins over a text mention"      "$HOME/projects/fwin"       "Synthetic winner body"
hasnt "folder match wins: mention note not injected" "$HOME/projects/fwin"     "Synthetic mention body"
has   "folder: ambiguity line"                     "$HOME/projects/famb"       "Ambiguous project: famb is declared in 2 notes (work/10 Projects/Famb1.md, personal/10 Projects/Famb2.md)"
hasnt "folder: ambiguity injects no body (work)"   "$HOME/projects/famb"       "Synthetic ambiguous body one"
hasnt "folder: ambiguity injects no body (personal)" "$HOME/projects/famb"     "Synthetic ambiguous body two"
has   "folder: ambiguity keeps count-only Inbox"   "$HOME/projects/famb"       "Inbox waiting for promotion (2)"
hasnt "folder: ambiguity prints no Inbox titles"   "$HOME/projects/famb"       "- Work inbox marker"
has   "folder: ambiguity keeps the rules"          "$HOME/projects/famb"       "run \`sb_search\` before re-deriving"
has   "folder: personal match injects the note"    "$HOME/projects/fpers"      "Synthetic personal body"
has   "folder: personal header shows the vault"    "$HOME/projects/fpers"      "personal:10 Projects/Fpers.md"
has   "folder: personal match shows personal Inbox" "$HOME/projects/fpers"     "- Personal inbox one"
has   "folder: personal Inbox count is personal's" "$HOME/projects/fpers"      "Inbox waiting for promotion (1)"
hasnt "folder: personal match hides Work Inbox titles" "$HOME/projects/fpers"  "- Work inbox marker"
has   "folder: work match shows work Inbox"        "$HOME/projects/fl"         "- Work inbox marker"
hasnt "folder: work match hides personal Inbox"    "$HOME/projects/fl"         "- Personal inbox one"
hasnt "folder: [alphabet] does not match alpha (folder)" "$HOME/projects/alpha" "Synthetic folder-alphabet body"
has   "folder: alpha still resolves by text mention" "$HOME/projects/alpha"    "Synthetic status line for alpha"
has   "nothing matched: work Inbox count only"     "$HOME/projects/fnone"      "Inbox waiting for promotion (2)"
hasnt "nothing matched: no Inbox titles"           "$HOME/projects/fnone"      "- Work inbox marker"
PVAULT="$T/no-such-personal" has "missing personal vault: work folder match works" "$HOME/projects/fl" "Synthetic folder-list body"
PVAULT="$T/no-such-personal" has "missing personal vault: text fallback works"     "$HOME/projects/alpha" "Synthetic status line for alpha"
PVAULT="$T/no-such-personal" has "missing personal vault: no match is fine"        "$HOME/projects/fnone" "No vault project note declares"
PVAULT="$T/no-such-personal" hasnt "missing personal vault: no ambiguity"          "$HOME/projects/famb" "Ambiguous project"
has   "folder: handoff notice still works on a folder match" "$HOME/projects/hoahead" "Handoff outdated by 2 commits"

# personal vault refresh: pulled too (in the background), its own stale line
hasnt "personal vault without git: no personal warning"  "$HOME/projects/fpers" "Personal vault not updated"
git -C "$P" init -q && git -C "$P" add -A && git -C "$P" commit -qm init
git -C "$P" remote add origin "$T/does-not-exist-personal.git"
P_DATE="$(git -C "$P" log -1 --date=short --format=%cd)"
has   "personal pull failure prints its own warning"     "$HOME/projects/fpers" "Personal vault not updated (last commit: $P_DATE)"
has   "personal pull failure still prints the note"      "$HOME/projects/fpers" "Synthetic personal body"
if run "$HOME/projects/fpers" | grep -q '^Vault not updated'; then report FAIL "personal pull failure is not a work warning"; fail=1; else report ok "personal pull failure is not a work warning"; fi
if [ -z "$(run "$P/10 Projects")" ]; then report ok "silent inside the personal vault"; else report FAIL "silent inside the personal vault"; fail=1; fi

exit $fail
