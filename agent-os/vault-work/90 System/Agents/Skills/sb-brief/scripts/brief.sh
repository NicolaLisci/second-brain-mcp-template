#!/usr/bin/env bash
# On-demand briefing over the local vault clones. No network, no notification.
#
# Usage: brief.sh [--vault work|personal|both] [--stale-days N] [--since YYYY-MM-DD]
# Env  : SB_WORK_VAULT, SB_PERSONAL_VAULT (same defaults as bin/sb-context.sh),
#        SB_BRIEF_MAX_LINES (default 150).
# Out  : compact Markdown, every line cites a note path. Inbox: counts only, never titles.
#        Deadlines are never inferred: only what a handoff block writes is shown.
# Exit : 0 even when a vault is missing (one line says so); 2 on invalid arguments.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_VAULT="${SB_WORK_VAULT:-$(cd "$SCRIPT_DIR/../../../../.." && pwd)}"
PERSONAL_VAULT="${SB_PERSONAL_VAULT:-${WORK_VAULT%-work}-personal}"

which_vault=both; stale_days=21; since=""
while [ $# -gt 0 ]; do
  case "$1" in
    --vault) which_vault="${2:-}"; shift 2 || break;;
    --stale-days) stale_days="${2:-}"; shift 2 || break;;
    --since) since="${2:-}"; shift 2 || break;;
    -h|--help) sed -n '2,9p' "${BASH_SOURCE[0]}"; exit 0;;
    *) echo "unknown argument: $1" >&2; exit 2;;
  esac
done
case "$which_vault" in work|personal|both) ;; *) echo "--vault: use work, personal or both" >&2; exit 2;; esac
case "$stale_days" in ''|*[!0-9]*) echo "--stale-days: whole number" >&2; exit 2;; esac
if [ -n "$since" ]; then
  case "$since" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;; *) echo "--since: format YYYY-MM-DD" >&2; exit 2;; esac
fi

TMP="$(mktemp -d)" || exit 0
trap 'rm -rf "$TMP"' EXIT
: > "$TMP/notice"; : > "$TMP/handoff"; : > "$TMP/stale"; : > "$TMP/inbox"; : > "$TMP/super"; : > "$TMP/since"

# date N days ago: GNU date, then BSD date, then perl.
days_ago() {
  date -d "-$1 days" +%F 2>/dev/null || date -v-"$1"d +%F 2>/dev/null \
    || perl -MPOSIX -e 'print strftime("%F",localtime(time-$ARGV[0]*86400))' "$1" 2>/dev/null
}
TODAY="$(date +%F)"
CUTOFF="$(days_ago "$stale_days")" || CUTOFF=""

# One pass over the notes: M (meta), L (wikilinks of live notes), H (last open handoff).
cat > "$TMP/scan.awk" <<'AWK'
function trim(s) { gsub(/^[ \t\r]+|[ \t\r]+$/, "", s); return s }
function unq(s) { s = trim(s); gsub(/^["']|["']$/, "", s); return s }
function stemof(t,   n, a) {
  sub(/\|.*/, "", t); sub(/#.*/, "", t); t = trim(t)
  n = split(t, a, "/"); t = a[n]; sub(/\.md$/, "", t); return trim(t)
}
function addsup(v,   s, t, st, found, n, a, i) {
  s = v; found = 0
  while (match(s, /\[\[[^]]+\]\]/)) {
    t = substr(s, RSTART + 2, RLENGTH - 4); s = substr(s, RSTART + RLENGTH)
    st = stemof(t); found = 1
    if (st != "" && !(st in ownsup)) { ownsup[st] = 1; sup = sup (sup == "" ? "" : ";") st }
  }
  if (!found) {
    v = unq(v); gsub(/^\[|\]$/, "", v); n = split(v, a, ",")
    for (i = 1; i <= n; i++) { st = stemof(unq(a[i])); if (st != "" && !(st in ownsup)) { ownsup[st] = 1; sup = sup (sup == "" ? "" : ";") st } }
  }
}
function flush(   k, low) {
  if (file == "") return
  print "M\t" file "\t" stt "\t" ty "\t" cr "\t" sup
  if (stt != "superseded" && stt != "archived") {
    for (k = 1; k <= nl; k++) if (!(links[k] in ownsup)) print "L\t" file "\t" links[k]
    low = tolower(ha)
    if (hd != "" && ha != "" && low !~ /^(none|nothing|n\/a|-|—)[.]?$/) print "H\t" file "\t" hd "\t" ha
  }
}
FNR == 1 {
  flush(); file = substr(FILENAME, length(root) + 1)
  fm = 0; stt = ""; ty = ""; cr = ""; sup = ""; nl = 0; hd = ""; ha = ""; inh = 0; inlist = 0
  split("", ownsup); split("", seenl)
  first = 1
}
{
  line = $0; sub(/\r$/, "", line)
  if (first) { first = 0; if (line == "---") { fm = 1; next } else fm = 2 }
  if (fm == 1) {
    if (line == "---") { fm = 2; next }
    if (match(line, /^[A-Za-z_-]+:/)) {
      key = tolower(substr(line, 1, RLENGTH - 1)); val = substr(line, RLENGTH + 1); inlist = 0
      if (key == "status") stt = tolower(unq(val))
      else if (key == "type") ty = tolower(unq(val))
      else if (key == "created") cr = substr(unq(val), 1, 10)
      else if (key == "supersedes") { inlist = 1; addsup(val) }
    } else if (inlist && line ~ /^[ \t]*-/) { sub(/^[ \t]*-[ \t]*/, "", line); addsup(line) }
    next
  }
  # body: handoff block and wikilinks
  h = line; sub(/^[#*_ \t-]+/, "", h); h = tolower(h)
  if (h ~ /^handoff [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) { hd = substr(h, 9, 10); ha = ""; inh = 1 }
  else if (line ~ /^#/) inh = 0
  else if (inh && ha == "" && (i = index(tolower(line), "next action:")) > 0) {
    v = substr(line, i + 12); gsub(/\*\*/, "", v); v = trim(v)
    if (length(v) > 160) v = substr(v, 1, 157) "..."
    ha = v
  }
  s = line
  while (match(s, /\[\[[^]]+\]\]/)) {
    t = substr(s, RSTART + 2, RLENGTH - 4); s = substr(s, RSTART + RLENGTH)
    st = stemof(t)
    if (st != "" && !(st in seenl)) { seenl[st] = 1; links[++nl] = st }
  }
}
END { flush() }
AWK

scan_vault() { # scan_vault <vault dir> -> $TMP/scan.<name>
  local v="$1" out="$2"
  : > "$out"
  find "$v" \( -name .git -o -name .obsidian -o -name '90 System' \) -prune -o -type f -name '*.md' -print 2>/dev/null \
    | LC_ALL=C sort > "$TMP/list"
  [ -s "$TMP/list" ] || return 0
  tr '\n' '\0' < "$TMP/list" | xargs -0 awk -v root="$v/" -f "$TMP/scan.awk" >> "$out" 2>/dev/null
}

brief_vault() { # brief_vault <name> <dir>
  local name="$1" v="$2" scan="$TMP/scan.$1" haveg=1 n p d
  git -C "$v" rev-parse --git-dir >/dev/null 2>&1 || haveg=0
  scan_vault "$v" "$scan"
  [ "$haveg" -eq 1 ] || echo "[$name] is not a git repo: stale projects and --since unavailable" >> "$TMP/notice"

  # open handoffs
  awk -F'\t' -v n="$name" '$1=="H"{printf "- [%s] %s — handoff %s — next action: %s\n", n, $2, $3, $4}' "$scan" >> "$TMP/handoff"

  # stale active projects
  if [ "$haveg" -eq 1 ] && [ -n "$CUTOFF" ]; then
    awk -F'\t' '$1=="M" && $3=="active" && index($2,"10 Projects/")==1 {print $2}' "$scan" | while IFS= read -r p; do
      d="$(git -C "$v" log -1 --date=short --format=%cd -- "$p" 2>/dev/null)" || d=""
      [ -n "$d" ] && [[ "$d" < "$CUTOFF" ]] && printf '%s\t- [%s] %s — last commit %s\n' "$d" "$name" "$p" "$d"
    done | LC_ALL=C sort | cut -f2- >> "$TMP/stale"
  fi

  # inbox: counts only
  n="$(find "$v/00 Inbox" -type f -name '*.md' 2>/dev/null | wc -l | tr -d ' ')"
  echo "- $name: $n notes in 00 Inbox" >> "$TMP/inbox"

  # superseded notes still linked from live notes
  awk -F'\t' '
    $1=="M" { p=$2; s=p; sub(/.*\//,"",s); sub(/\.md$/,"",s); if(!(s in path)) path[s]=p
              if($3=="superseded") sup[s]=1
              m=split($6,a,";"); for(i=1;i<=m;i++) if(a[i]!="") sup[a[i]]=1 }
    $1=="L" { rows[++nr]=$2 "\t" $3 }
    END { for(i=1;i<=nr;i++) { split(rows[i],r,"\t"); src=r[1]; st=r[2]
            me=src; sub(/.*\//,"",me); sub(/\.md$/,"",me)
            if((st in sup) && me!=st) { c[st]++; if(c[st]<=3) list[st]=list[st] (c[st]>1?", ":"") src; else more[st]=c[st]-3 } }
          for(st in c) printf "%s\037%s\037%s%s\n", st, (st in path)?path[st]:"", list[st], (st in more)?" (+" more[st] ")":"" }' "$scan" \
    | LC_ALL=C sort | while IFS=$'\037' read -r st pth srcs; do
        if [ -n "$pth" ]; then printf -- '- [%s] %s — still linked from: %s\n' "$name" "$pth" "$srcs"
        else printf -- '- [%s] [[%s]] (note not found, named in supersedes:) — still linked from: %s\n' "$name" "$st" "$srcs"; fi
      done >> "$TMP/super"

  # period timeline
  if [ -n "$since" ] && [ "$haveg" -eq 1 ]; then
    git -C "$v" -c core.quotepath=false log --since="$since 00:00:00" --name-only --format= --diff-filter=AMR -- '*.md' 2>/dev/null \
      | LC_ALL=C sort -u | while IFS= read -r p; do
          case "$p" in "90 System/"*|.obsidian/*) continue;; esac
          [ -f "$v/$p" ] && printf '%s\n' "$p"
        done > "$TMP/mod"
    awk -F'\t' -v since="$since" '
      FILENAME==ARGV[1] { if($1=="M"){ ty[$2]=$4; cr[$2]=$5 } next }
      { p=$1; kind="modified"; if((p in cr) && cr[p]!="" && cr[p]>=since) kind="created" }
      END { }
      { print kind "\t" ((p in ty && ty[p]!="")?ty[p]:"no type") "\t" p }' "$scan" "$TMP/mod" > "$TMP/mod.kinds"
    # notes created in the period but not (any longer) in the git window still count
    awk -F'\t' -v since="$since" '$1=="M" && $5!="" && $5>=since {print $2 "\t" (($4!="")?$4:"no type")}' "$scan" \
      | while IFS=$'\t' read -r p t; do
          case "$p" in "90 System/"*) continue;; esac
          grep -qF "	$p" "$TMP/mod.kinds" || printf 'created\t%s\t%s\n' "$t" "$p" >> "$TMP/mod.kinds"
        done
    {
      echo "### $name"
      local ni
      ni="$(grep -c '	00 Inbox/' "$TMP/mod.kinds" || true)"
      if [ ! -s "$TMP/mod.kinds" ]; then echo "- no notes in the period"; else
        grep -v '	00 Inbox/' "$TMP/mod.kinds" | LC_ALL=C sort -t$'\t' -k2,2 -k1,1 -k3,3 | awk -F'\t' -v n="$name" '
          { key=$2 " — " $1; if(key!=last){ printf "#### %s (%s)\n", $2, $1; last=key } printf "- [%s] %s\n", n, $3 }'
        [ "${ni:-0}" -eq 0 ] || echo "- 00 Inbox: $ni notes in the period (count only)"
      fi
    } >> "$TMP/since"
  fi
}

want=()
case "$which_vault" in work) want=(work);; personal) want=(personal);; both) want=(work personal);; esac
shown=0
for name in "${want[@]}"; do
  if [ "$name" = work ]; then dir="$WORK_VAULT"; else dir="$PERSONAL_VAULT"; fi
  if [ ! -d "$dir" ]; then echo "Vault $name not found: $dir" >> "$TMP/notice"; continue; fi
  brief_vault "$name" "$dir"; shown=$((shown + 1))
done

section() { # section <title> <file> : title, then the body or "- none"
  echo "## $1"
  if [ -s "$2" ]; then cat "$2"; else echo "- none"; fi
  echo
}
{
  cat "$TMP/notice"
  if [ "$shown" -gt 0 ]; then
    echo "# Briefing $TODAY (only what the notes say, no deadline inferred)"
    echo
    section "Open handoffs" "$TMP/handoff"
    section "Active projects idle for more than $stale_days days" "$TMP/stale"
    echo "## Inbox (counts only)"; cat "$TMP/inbox"; echo
    section "Superseded notes still linked from live notes" "$TMP/super"
    if [ -n "$since" ]; then echo "## Since $since (created / modified)"; cat "$TMP/since"; echo; fi
  fi
} > "$TMP/out"

max="${SB_BRIEF_MAX_LINES:-150}"; case "$max" in ''|*[!0-9]*) max=150;; esac
total="$(wc -l < "$TMP/out" | tr -d ' ')"
if [ "$total" -gt "$max" ]; then
  head -n $((max - 1)) "$TMP/out"
  echo "[output truncated to $max lines: $((total - max + 1)) omitted, narrow with --vault or --since]"
else
  cat "$TMP/out"
fi
exit 0
