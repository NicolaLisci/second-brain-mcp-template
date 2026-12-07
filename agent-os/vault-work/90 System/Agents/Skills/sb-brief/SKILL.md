---
name: sb-brief
description: >-
  On-demand briefing over the two local vaults: open handoffs, stale projects, Inbox
  counts, superseded notes still linked, and a timeline for a period.
  Triggers: "briefing", "cosa c'è in sospeso", "cosa è fermo", "review del mese",
  "cosa è cambiato da…", "timeline", "what's pending", "what changed since",
  "monthly review", "weekly review".
---

# sb-brief

On demand only: never a notification, never scheduled by this skill. Work content is
never sent to Telegram or any other external channel; the briefing stays in the session.

## Steps

1. Refresh each vault clone: `git -C "$SB_WORK_VAULT" pull --ff-only` and the same for
   `$SB_PERSONAL_VAULT` (defaults as in `bin/sb-context.sh`: the work vault that holds this
   skill, and `second-brain-personal` next to it). If a pull fails, say so in one line and
   go on with the local state.
2. Run `bash <skill dir>/scripts/brief.sh` (no network). Flags: `--vault work|personal|both`,
   `--stale-days N` (default 21), `--since YYYY-MM-DD` for the timeline / periodic review
   ("what changed since…", "monthly review": pass the start date of the period).
3. Read the output: open handoffs (date + next action), stale active projects, Inbox counts,
   superseded notes still linked from active notes, and with `--since` the notes created and
   modified per vault and type. Every line cites a note path; open the note only if needed.
4. Present 3-5 actionable points in the owner's language (see `Me.md`), each citing its note
   path. Prefer: open handoffs, then the stalest projects, then superseded links to fix, then
   Inbox to promote (with `sb-review`).

## Rules

- Never invent dates, deadlines or commitments: report only what the notes say. A handoff
  without a written date has no deadline.
- Handoffs are read from the block described in `AGENT.md` (*Session state*): the line
  `Handoff YYYY-MM-DD — <agent>` and its `next action:` key. A `next action: none` is closed.
- Inbox is counts only; never list or quote Inbox titles.
- Personal and Work stay separate in the report; do not copy Work material into Personal.
- The script exits 0 and prints one line when a vault is missing; relay that line.
- Output is capped at about 150 lines (`SB_BRIEF_MAX_LINES`); if it says "truncated", narrow
  with `--vault` or `--since`.
