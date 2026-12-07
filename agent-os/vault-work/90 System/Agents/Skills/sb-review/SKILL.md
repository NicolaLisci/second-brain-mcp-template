---
name: sb-review
description: Review the second-brain Inbox and promote its notes into their PARA place, in clusters when the Inbox is large, row by row with the owner's approval. Triggers; "sb-review", "svuota l'inbox del SB", "promuovi le note in inbox", "rivedi il second brain", "triage dell'inbox".
---

# Second brain — promotion review

Agents capture into `00 Inbox` of the `work` and `personal` vaults without asking
(see `AGENT.md`). This skill is the human gate: nothing leaves the Inbox without
the owner's yes.

1. `git pull --ff-only` in both local clones, list `00 Inbox/` of each and say the
   count per vault. Read notes with `sb_get` (or the clone).
   - **≤ ~15 notes in a vault**: one row per note, as a cluster of 1.
   - **> ~15 notes**: CLUSTER mode. Group notes that share title words, thematic
     tags or wikilinks. Provenance tags (`telegram`, `auto`, `explicit`,
     `vault-*`, `forwarded`, `link`) never make a group.
2. Find targets with `sb_search`, not by eye: query each cluster's note titles in
   the same vault. A hit **outside `00 Inbox`** with `score >= 3` is a merge
   candidate; a hit with `superseded: true` is never a target. Hits inside the
   Inbox are cluster members, not targets. When the cluster contradicts or
   replaces its target rather than adding to it, propose `supersedes`; use
   `updated`/`created` to tell which is newer.
3. Present **one table row per cluster**:
   `cluster (N notes) → action → target → vault`, action one of:
   - `promote to <10 Projects / 20 Areas / 30 Resources / 40 Archives>`;
   - `merge into <existing note>`;
   - `supersedes <existing note>` (new note lists the old one in `supersedes`;
     the old note is kept);
   - `discard`.
   Under each row list its member notes. Mark each row **SOLID** (verified,
   stable) or **PROVISIONAL** (still moving: propose to leave it in the Inbox and
   say why). **At most ~12 rows per round**, largest clusters first; the rest wait
   for the next round.
4. **Stop and wait for approval row by row. Write nothing before the owner says yes.**
5. On approval, per row:
   - **merge**: `sb_capture` `mode: "check"` on the target title, then
     `mode: "update"` with `target_path` and the returned `dedup_token`. The
     update must carry the cluster's durable content and **cite every merged
     Inbox note** (title, or its source) so nothing is lost; check it in the
     result before removing anything.
   - **supersedes**: new note via `sb_capture` with `fields.supersedes:
     [<old title>]` (read its `warning`: unknown titles are dropped and reported).
     Never edit or delete the old note.
   - **promote**: `git mv` into the folder, keeping wikilinks valid.
   - **discard**: `git rm`.
   Only after the merged content is in the target, `git pull --ff-only`, then
   `git rm` the merged Inbox files; commit as `sb-review: <what moved>` and push.
6. End of round: report Inbox count **before → after** per vault, and how many
   rows are left for the next round.

If both Inboxes are empty, say so in one line and stop.
