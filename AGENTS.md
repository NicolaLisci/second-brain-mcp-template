# AGENTS.md

Read CLAUDE.md and docs/ARCHITECTURE.md before changing this project.

This repository is both an implementation and a reusable public template.

Rules:
- Do not introduce account-specific data, real company/client names, private domains, access tokens, user IDs or infrastructure identifiers.
- Installation-specific values belong in environment variables, Wrangler secrets or explicit placeholders.
- Preserve the separation between work and personal vaults.
- Preserve the sb_capture check -> inspect candidates -> update/new protocol.
- Models may propose semantic content but must not invent sources or unverified wikilinks.
- Run `npm run verify` (tests + type-check) before considering a change complete. CI runs the same checks.
- When setup behavior changes, update docs/SETUP.md and docs/AGENT-INSTALLER.md.

Working method:
- One change, one branch, one pull request. Never commit to main directly.
- Write the failing test first: tests pin the decision (scoring weights, routing matrix, what is accepted from a model), not the implementation. Reproduce a bug before fixing it.
- Tests use synthetic data only. Never put real vault content in fixtures, logs or commit messages.
- MCP tool contracts change by addition only: do not remove or rename existing fields.
- Every path that depends on Workers AI keeps a deterministic fallback.
- No new dependency, binding or service without a stated need.
- Report what you verified and what you did not: problem, change, evidence, tests run, remaining limits.

For installing the system for a non-technical user, follow docs/AGENT-INSTALLER.md.
