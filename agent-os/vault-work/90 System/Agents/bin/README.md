# Developing the agent tooling

This folder holds the hooks and scripts every agent session runs (`AGENT.md` explains what they
are for). This page is for an agent that has to **change** them.

| need | where |
| --- | --- |
| how to check your change | `bin/verify.sh` — one command, synthetic data only, prints `verify: ok` |
| what a hook prints and when | `AGENT.md`, sections *Session state* and *Second brain* |

## Rules

- **One change, one branch.** Never commit tooling changes together with note changes.
- **Never read, print or copy real notes** in a test, a fixture, a commit message or a report.
  Tests build a synthetic vault in a temp directory and point the script at it with
  `SB_WORK_VAULT` / `SB_PERSONAL_VAULT`.
- **Test first.** Add the case to the matching `*.test.sh`, watch it fail, then change the script.
  A `todo <task>` case documents behaviour that is wrong today: fixing it means turning
  it into a `has` / `hasnt` with the right expectation, not deleting it.
- **A hook must never block or break a session**: exit 0 on any failure, no network wait beyond
  the existing timeout, no new dependency. Say what went wrong in one line of output instead of
  failing silently.
- **Portable**: macOS and Linux. `timeout`, `find -printf`, `stat -c`, `date -r`, `date -d` need a fallback.
  macOS ships **bash 3.2**: no associative arrays, no `mapfile`, no `${x,,}`, and under `set -u`
  expanding an empty array (`"${arr[@]}"`) aborts the script — guard every such loop with a count check.
- **Output is context an agent pays for** on every session start. Adding a line needs a reason;
  keep the whole output inside the hook limit.
- Changing what a hook prints or when it fires? Update `AGENT.md` in the same branch.
- Notes in `00 Inbox` … `40 Archives` are knowledge, not tooling: a tooling change never edits them.

## Files

| file | role | test |
| --- | --- | --- |
| `sb-context.sh` | SessionStart: project note, Inbox, standing rules | `sb-context.test.sh` |
| `sb-stop.sh` | Stop: periodic capture check + reusable-correction question | `sb-stop.test.sh` |
| `install.sh` | links this configuration into Claude Code and Codex | syntax check only (it writes to `$HOME`) |
| `verify.sh` | syntax of every script, then every test | — |
| `../Skills/*/scripts/*.test.sh` | tests of skill scripts (e.g. `sb-brief`) | run by `verify.sh` too |
