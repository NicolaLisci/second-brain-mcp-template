<p align="center">
<img src="docs/images/readme/hero.svg" alt="Second Brain MCP: one memory for every AI assistant, with your notes kept in your own GitHub. Three MCP tools: sb_search, sb_get and sb_capture." width="100%">
</p>

<p align="center">
<img alt="MCP" src="https://img.shields.io/badge/protocol-MCP-7b61ff?style=flat-square">
<img alt="Cloudflare Workers" src="https://img.shields.io/badge/runs%20on-Cloudflare%20Workers-f38020?style=flat-square">
<img alt="Storage" src="https://img.shields.io/badge/storage-GitHub%20·%20Markdown-1b1830?style=flat-square">
<img alt="Tests" src="https://img.shields.io/badge/tests-233%20passing-7b61ff?style=flat-square">
</p>

<p align="center">
Every AI assistant you use remembers different things and follows different rules.<br>
This self-hosted MCP server gives them <b>one shared, durable memory</b>:<br>
two Obsidian-compatible GitHub repositories, one for work and one for personal knowledge.
</p>

## What your assistants get

Three tools, the same for every client:

| Tool | What it does |
|---|---|
| `sb_search` | Searches both vaults in three passes: titles and frontmatter, full text, one hop of `[[wikilinks]]`. Results carry their dates and flag notes replaced by a newer decision. |
| `sb_get` | Reads one note: frontmatter, body, outgoing links, git sha and provenance fields. |
| `sb_capture` | Writes durable knowledge, but only after a duplicate check, and in the format of your own vault templates. |

A capture is a two-step conversation. The first call never writes: it returns any
possible duplicates and a short-lived signed token.

```text
{ "status": "candidates", "candidates": [ … ], "dedup_token": "…",
  "hint": "Possible duplicates found. Read them with sb_get, then call sb_capture again …" }
```

The client reads the candidates, decides whether this is the same knowledge, and calls
again with the token to update the existing note or create a new one:

```text
{ "status": "created", "vault": "personal",
  "path": "00 Inbox/2026-12-09 1547 hosting-decision.md", "commit": "…" }
```

<p align="center">
<img src="docs/images/readme/capture-flow.svg" alt="Capture flow in four steps: sb_capture checks for duplicates and returns a signed short-lived token, sb_get reads each candidate, the client decides same or distinct, then writes an update or a new note with the token." width="100%">
</p>

## How it fits together

<p align="center">
<img src="docs/images/readme/architecture.svg" alt="Claude Code, Codex, Claude, ChatGPT and Telegram call one stateless Cloudflare Worker. The Worker searches, deduplicates, renders notes with the vault templates and routes them to a work or a personal GitHub vault. Workers AI and KV are optional." width="100%">
</p>

- **One place for the rules.** Where knowledge goes, how work and personal stay apart,
  how duplicates are caught, how notes are formatted, how search works and who may log
  in: all of it lives in the server, so every client behaves the same.
- **Your notes stay yours.** The vaults are plain Markdown in your GitHub repositories,
  readable in Obsidian, with full git history. The Worker is stateless and keeps no copy;
  KV only holds OAuth state and short-lived clarifications.
- **Work stays out of personal.** The two-vault split is a trust boundary: a capture that
  matches a denylist term is refused from the personal vault.
- **Formatting belongs to the vault.** The server fills the templates in
  `90 System/Templates/` of the destination vault, so you can change the format without
  touching any client prompt.
- **Search quality is measured.** `test/retrieval-benchmark.test.ts` runs 21 queries on a
  synthetic vault: Recall@3 0.83, MRR 0.83, no-answer accuracy 1.00. Known lexical limits
  (synonyms, cross-language queries) are reported, not hidden.

More detail: [Architecture](docs/ARCHITECTURE.md) · [Security model](docs/SECURITY.md).

## Start here

You do not need to read the source code to install it.

1. Read [docs/QUICKSTART.md](docs/QUICKSTART.md).
2. Open this repository with an AI coding agent such as Claude Code or Codex.
3. Ask the agent to follow [docs/AGENT-INSTALLER.md](docs/AGENT-INSTALLER.md). It guides
   you through each external step and verifies it before moving on.

In Italian: [Installazione semplice](docs/INSTALLAZIONE-SEMPLICE-IT.md).

**The full kit.** [`agent-os/`](agent-os/README.md) adds the other half: vault seeds and a
single agent configuration for every AI (`AGENT.md`, `Me.md`, `MEMORY.md`, second-brain
skills, Claude Code and Codex hooks, a macOS installer). On a Mac, open this repository
with Claude Code and ask it to follow [`agent-os/INSTALLA.md`](agent-os/INSTALLA.md); it
runs the server installer as one of its phases.

## You will need

- a GitHub account and two repositories for your vaults (work and personal);
- a Cloudflare account;
- Node.js and npm on the machine used for setup;
- optionally Telegram, for capture from your phone.

Each vault needs these folders and templates:

```text
00 Inbox/
10 Projects/
20 Areas/
30 Resources/
90 System/Templates/Concept.md
90 System/Templates/Project.md
90 System/Templates/Area.md
90 System/Templates/Source.md
```

Example templates are in the [setup guide](docs/SETUP.md) and in
[`agent-os/vault-work`](agent-os/vault-work).

## Configure, test, deploy

```bash
cp .dev.vars.example .dev.vars   # then fill in your own values
npm install
npm run verify                   # tests + type-check, the same gate CI runs on every push
npm run dev
```

The main settings are `ALLOWED_LOGIN`, `GITHUB_OWNER`, `WORK_VAULT_REPO`,
`PERSONAL_VAULT_REPO`, `VAULT_BRANCH`, `CAPTURE_TIMEZONE` and `DENYLIST_TERMS`. In
production, store secrets with `wrangler secret put`. Never commit `.dev.vars`, tokens,
passwords or URLs containing credentials.

To deploy, create a Cloudflare KV namespace, replace `00000000000000000000000000000000`
in `wrangler.jsonc` with its id, set the secrets, then:

```bash
npx wrangler deploy
```

Your MCP endpoint is normally `https://<your-worker>.<your-subdomain>.workers.dev/mcp`.
An unauthenticated request must return an authentication challenge, never the tools.
Client setup for Claude Code, Codex, Claude and ChatGPT: [client-config](client-config/README.md).

## Capture from your phone (optional)

Send a normal message to a Telegram bot: the Worker classifies it, picks the vault,
structures it and saves it. The MCP server works without Telegram.

After deploying, send `/help` to the bot once. It publishes its command menu (`/ask`,
`/askpersonal`, `/askwork`, `/save`, `/work`, `/help`), which Telegram then shows when
you type `/`.

## Before you make your fork public

Every deployment has its own secrets and organisational constraints:

- run a secret scanner such as Gitleaks;
- keep private deny terms in the `DENYLIST_TERMS` Worker secret, never in the repository;
- check that no real company or client names slipped into examples;
- check that no Worker URL, repository name or account id identifies private infrastructure;
- never commit `.dev.vars`.

See [docs/SECURITY.md](docs/SECURITY.md). Stuck? [Troubleshooting](docs/TROUBLESHOOTING.md) ·
[Glossary](docs/GLOSSARY.md).

## For agents changing this project

Read [AGENTS.md](AGENTS.md) and [CLAUDE.md](CLAUDE.md) before changing code. They
describe invariants that are not obvious from individual files.

<sub>README visuals are pure SVG generated by [`docs/tools/readme-art.py`](docs/tools/readme-art.py); the note in the hero is example content.</sub>
