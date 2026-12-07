#!/usr/bin/env bash
# Print the second-brain context for a working folder.
#
# Used as SessionStart hook by Claude Code (~/.claude/settings.json) and Codex
# (~/.codex/hooks.json); both add stdout to the model context. Any other agent
# can run it by hand:   sb-context.sh [folder]
#
# Input : $1 = working folder, or hook JSON on stdin (field "cwd").
# Output: the vault project note(s) matching the folder (a note declaring
#         `folder: [name, …]` in its frontmatter wins over a text mention of projects/<name>;
#         work and personal vaults are both searched, two declaring notes = ambiguity line), the Inbox count
#         (titles only when a project note was found), and the standing rules.
#         When a note records a handoff ("repo/branch/commit:") that is stale for the
#         current repo, one notice line comes first and is never truncated.
#         Capped at SB_CONTEXT_MAX_CHARS (default 9000, hook limit is 10k): when
#         exceeded the middle is cut and the rules block is kept.
# Env   : SB_WORK_VAULT, SB_PERSONAL_VAULT (default: next to this vault),
#         SB_PULL_TIMEOUT (seconds, default 8), SB_CONTEXT_MAX_CHARS,
#         SB_FORCE_PORTABLE_TIMEOUT (tests: skip the system `timeout`).
# Exit  : always 0. A hook must never block or break a session.
set -uo pipefail

# run_with_timeout <secs> <cmd...>: `timeout` does not exist on macOS, so fall back to
# gtimeout, then perl alarm, then a background watchdog.
run_with_timeout() {
  local secs="$1"; shift
  if [ -z "${SB_FORCE_PORTABLE_TIMEOUT:-}" ]; then
    if command -v timeout >/dev/null 2>&1; then timeout "$secs" "$@"; return; fi
    if command -v gtimeout >/dev/null 2>&1; then gtimeout "$secs" "$@"; return; fi
  fi
  if command -v perl >/dev/null 2>&1; then
    perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$secs" "$@"; return
  fi
  local pid watcher rc
  "$@" & pid=$!
  ( sleep "$secs"; kill "$pid" 2>/dev/null ) & watcher=$!
  wait "$pid"; rc=$?
  kill "$watcher" 2>/dev/null
  return $rc
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_VAULT="${SB_WORK_VAULT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
PERSONAL_VAULT="${SB_PERSONAL_VAULT:-${WORK_VAULT%-work}-personal}"
[ -d "$WORK_VAULT/.git" ] || exit 0

if [ -n "${1:-}" ]; then
  cwd="$1"
else
  payload="$(cat 2>/dev/null || true)"
  cwd="$(printf '%s' "$payload" | grep -oE '"cwd"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')"
  [ -n "$cwd" ] || cwd="$PWD"
fi

case "$cwd" in "$WORK_VAULT"*|"$PERSONAL_VAULT"*) exit 0;; esac

# Refresh the clones quietly; never block a session on the network (8s by default).
# The personal pull runs in the background, so both together still take at most $secs.
secs="${SB_PULL_TIMEOUT:-8}"; case "$secs" in ''|*[!0-9]*) secs=8;; esac
pull() { GIT_TERMINAL_PROMPT=0 run_with_timeout "$secs" git -C "$1" pull -q --ff-only >/dev/null 2>&1; }
last_commit() { git -C "$1" log -1 --date=short --format=%cd 2>/dev/null || true; }
ppid_pull=""
if [ -d "$PERSONAL_VAULT/.git" ]; then pull "$PERSONAL_VAULT" & ppid_pull=$!; fi
stale=""
if ! pull "$WORK_VAULT"; then
  lc="$(last_commit "$WORK_VAULT")"
  stale="Vault not updated (last commit: ${lc:-unknown})"
fi
if [ -n "$ppid_pull" ] && ! wait "$ppid_pull"; then
  lc="$(last_commit "$PERSONAL_VAULT")"
  stale="${stale:+$stale$'\n'}Personal vault not updated (last commit: ${lc:-unknown})"
fi

# Project name: the main repo's directory name (also from a linked worktree, whose
# common git dir is <main repo>/.git); outside git, the first component under
# ~/projects, else the basename, with the worktree suffix stripped.
proj=""
common="$(cd "$cwd" 2>/dev/null && git rev-parse --git-common-dir 2>/dev/null)" || common=""
if [ -n "$common" ]; then
  common="$(cd "$cwd" && cd "$common" 2>/dev/null && pwd -P)" || common=""
  if [ "$(basename "$common")" = ".git" ]; then proj="$(basename "$(dirname "$common")")"; fi
fi
if [ -z "$proj" ]; then
  rel="${cwd#$HOME/projects/}"
  if [ "$rel" != "$cwd" ]; then proj="${rel%%/*}"; else proj="$(basename "$cwd")"; fi
  proj="${proj%-wt}"
fi

# Fixed-string match of projects/<proj>, followed by a char outside [A-Za-z0-9_-] or end of line.
mentions_project() {
  PAT="projects/$1" awk 'BEGIN{pat=ENVIRON["PAT"]; n=length(pat)}
    { s=$0; while ((i=index(s,pat))>0) { c=substr(s,i+n,1)
        if (c=="" || c !~ /[A-Za-z0-9_-]/) { found=1; exit }
        s=substr(s,i+1) } }
    END{exit !found}' "$2" 2>/dev/null
}
# folder: frontmatter. True when the note's frontmatter (between the first two --- lines)
# declares `folder:` as a single value or an inline list containing $1 EXACTLY (whole item,
# case-sensitive). Values may be quoted. No YAML library.
declares_folder() {
  NAME="$1" awk 'BEGIN{name=ENVIRON["NAME"]}
    { sub(/\r$/,"") }
    NR==1 { if ($0!="---") exit; fm=1; next }
    fm==1 && $0=="---" { exit }
    fm==1 && /^folder[[:space:]]*:/ {
      v=$0; sub(/^folder[[:space:]]*:[[:space:]]*/,"",v)
      sub(/^\[/,"",v); sub(/\][[:space:]]*$/,"",v)
      n=split(v,a,",")
      for (i=1;i<=n;i++) { x=a[i]; gsub(/^[[:space:]]+|[[:space:]]+$/,"",x)
        if (x ~ /^".*"$/ || x ~ /^'"'"'.*'"'"'$/) x=substr(x,2,length(x)-2)
        if (x==name) { found=1; exit } }
      exit }
    END{exit !found}' "$2" 2>/dev/null
}

# (a) notes that declare folder: <proj>, in Projects and Areas of both vaults (a missing
# personal vault is skipped by the -f test); (b) only if none, the text mention in the work vault.
notes=(); matches=(); note_root="$WORK_VAULT"; ambiguous=""
for root in "$WORK_VAULT" "$PERSONAL_VAULT"; do
  for f in "$root/10 Projects"/*.md "$root/20 Areas"/*.md; do
    [ -f "$f" ] || continue
    declares_folder "$proj" "$f" && matches+=("$f")
  done
done
if [ ${#matches[@]} -eq 1 ]; then
  notes=("${matches[0]}")
  case "${matches[0]}" in "$WORK_VAULT"/*) ;; *) note_root="$PERSONAL_VAULT";; esac
elif [ ${#matches[@]} -gt 1 ]; then
  list=""
  for f in "${matches[@]}"; do
    case "$f" in "$WORK_VAULT"/*) l="work/${f#$WORK_VAULT/}";; *) l="personal/${f#$PERSONAL_VAULT/}";; esac
    list="${list:+$list, }$l"
  done
  ambiguous="Ambiguous project: $proj is declared in ${#matches[@]} notes ($list)"
else
  for f in "$WORK_VAULT/10 Projects"/*.md "$WORK_VAULT/20 Areas"/*.md; do
    [ -f "$f" ] || continue
    mentions_project "$proj" "$f" && notes+=("$f")
    [ ${#notes[@]} -ge 2 ] && break
  done
fi

# Handoff staleness: a project note whose "repo/branch/commit:" line (recorded by the
# previous session) no longer matches the repo we are in. Local git only, never fails.
handoff_notice() {
  local f line branch sha cur head full now n
  [ -n "$(git -C "$cwd" rev-parse --git-dir 2>/dev/null)" ] || return 0
  # bash 3.2 (macOS) aborts under `set -u` when an EMPTY array is expanded: never loop one unguarded.
  [ ${#notes[@]} -gt 0 ] || return 0
  for f in "${notes[@]}"; do
    line="$(awk '/^## Notes/{exit} /repo\/branch\/commit:/{print; exit}' "$f" 2>/dev/null)" || continue
    [ -n "$line" ] || continue
    line="${line#*repo/branch/commit:}"
    # "<owner/repo> · <branch> · <sha>"
    sha="$(printf '%s' "$line" | awk -F' · ' 'NF>=3{gsub(/[[:space:]]/,"",$NF); print $NF}')"
    branch="$(printf '%s' "$line" | awk -F' · ' 'NF>=3{print $(NF-1)}')"
    case "$sha" in ''|*[!0-9a-fA-F]*) continue;; esac
    [ "${#sha}" -ge 4 ] && [ "${#sha}" -le 40 ] && [ -n "$branch" ] || continue
    cur="$(git -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null)" || cur=""
    if [ "$cur" != "$branch" ]; then
      echo "Handoff recorded on branch $branch, you are on ${cur:-a detached HEAD}"; continue
    fi
    full="$(git -C "$cwd" rev-parse -q --verify "$sha^{commit}" 2>/dev/null)" || full=""
    if [ -z "$full" ]; then echo "Handoff: commit $sha not found in this repo"; continue; fi
    head="$(git -C "$cwd" rev-parse HEAD 2>/dev/null)" || continue
    [ "$full" != "$head" ] || continue
    git -C "$cwd" merge-base --is-ancestor "$full" "$head" 2>/dev/null || continue
    n="$(git -C "$cwd" rev-list --count "$full..$head" 2>/dev/null)" || continue
    now="$(git -C "$cwd" rev-parse --short "$head" 2>/dev/null)" || continue
    echo "Handoff outdated by $n commits (recorded $sha, now $now)"
  done
}
handoff="$(handoff_notice 2>/dev/null)" || handoff=""
[ -z "$handoff" ] || handoff="$handoff"$'\n'

body="$(
  echo "## Second brain — context for \`$proj\`"
  [ -z "$stale" ] || echo "$stale"
  echo
  if [ -n "$ambiguous" ]; then
    echo "$ambiguous"
  elif [ ${#notes[@]} -eq 0 ]; then
    echo "No vault project note declares \`folder: $proj\` or mentions \`projects/$proj\`. If this folder is a"
    echo "real project, capture a project note (sb_capture, type project, folder: $proj) the first time something durable emerges."
  else
    for f in "${notes[@]}"; do
      if [ "$note_root" = "$WORK_VAULT" ]; then rel="${f#$WORK_VAULT/}"; else rel="personal:${f#$PERSONAL_VAULT/}"; fi
      echo "### $(basename "${f%.md}")  (\`$rel\`)"
      # Body without frontmatter and without the trailing Notes section; capped.
      awk 'BEGIN{fm=0} NR==1&&/^---$/{fm=1;next} fm==1{if(/^---$/){fm=2};next} /^## Notes/{exit} {print}' "$f" \
        | sed '/^# /d' | awk 'NF||p{print} {p=NF}' | head -90
      echo
    done
  fi

  inbox=()
  for f in "$note_root/00 Inbox"/*.md; do [ -f "$f" ] && inbox+=("$f"); done
  if [ ${#inbox[@]} -gt 0 ]; then
    echo "### Inbox waiting for promotion (${#inbox[@]}) — run sb-review"
  else
    echo "### Inbox waiting for promotion (0)"
  fi
  if [ ${#notes[@]} -gt 0 ] && [ ${#inbox[@]} -gt 0 ]; then
    for f in "${inbox[@]}"; do
      t="$(grep -m1 '^# ' "$f" | sed 's/^# //')"
      echo "- ${t:-$(basename "${f%.md}")}"
    done | head -15
  fi
  echo
)" || body=""

rules="$(cat <<'TXT'
Rules (full text in AGENT.md): run `sb_search` before re-deriving a decision; capture
durable decisions, constraints, facts and corrections with `sb_capture`
(trigger auto) and announce each in one line; update the project note's status and
next actions before leaving unfinished work.
TXT
)"

# Output budget: cut the body, never the rules block.
max="${SB_CONTEXT_MAX_CHARS:-9000}"; case "$max" in ''|*[!0-9]*) max=9000;; esac
if [ $((${#handoff} + ${#body} + ${#rules} + 2)) -gt "$max" ]; then
  notice="[output truncated to SB_CONTEXT_MAX_CHARS=$max characters]"
  avail=$((max - ${#rules} - ${#notice} - ${#handoff} - 3))
  [ "$avail" -gt 0 ] || avail=0
  body="${body:0:avail}"
  case "$body" in *$'\n'*) body="${body%$'\n'*}";; esac
  body="$body"$'\n'"$notice"
fi
printf '%s%s\n\n%s\n' "$handoff" "$body" "$rules"
exit 0
