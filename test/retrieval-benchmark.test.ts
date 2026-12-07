import { beforeEach, describe, expect, it } from "vitest";
import { ANSWER_COVERAGE, searchVault } from "../src/search";
import { clearSnapshotCache } from "../src/snapshot";
import { FakeOctokit, FakeVault } from "./fakes";

/**
 * Retrieval benchmark on a SYNTHETIC vault (no real notes, nothing confidential).
 *
 * "Found" mirrors what the Telegram bot does: only results with coverage >= ANSWER_COVERAGE count
 * as an answer, top K. A case with no `expected` passes only if nothing clears that bar.
 *
 * `limit: true` marks a known limit of lexical search (synonyms): it is MEASURED and reported but
 * does not fail the suite. If it ever starts passing, the baseline improved — flip the flag.
 */
const K = 3;
const note = (title: string, tags: string[], body: string) =>
  `---\ntype: concept\ntags: [${tags.join(", ")}]\n---\n\n# ${title}\n\n${body}\n`;

const NOTES: Record<string, string> = {
  "30 Resources/AI OS.md": note("AI OS", ["ai-os"], "Sistema operativo personale per assistenti AI: identità, memoria e configurazione condivise tra i client."),
  "10 Projects/Build Personal Second Brain.md": note("Build Personal Second Brain", ["second-brain"], "Progetto per costruire il second brain personale su vault Markdown e GitHub. Prossima azione: collegare Telegram."),
  "30 Resources/Server MCP su Cloudflare.md": note("Server MCP su Cloudflare", ["mcp", "cloudflare"], "Un Worker Cloudflare espone gli strumenti MCP. Il piano free limita le subrequest per richiesta."),
  "30 Resources/Quote mensili personali.md": note("Quote mensili personali", ["finanza"], "### Quota mensile\nOgni mese versiamo 500 euro per le spese di casa."),
  "30 Resources/Mutuo casa.md": note("Mutuo casa", ["finanza", "casa"], "Il mutuo ha tasso fisso e rata di 700 euro."),
  "20 Areas/Salute.md": note("Salute", ["salute"], "Visite mediche annuali e allenamento tre volte a settimana."),
  "30 Resources/Stremio AI recommendations.md": note("Stremio AI recommendations", ["stremio", "media"], "Suggerimenti di film basati sulla libreria Stremio e sul catalogo Cinemeta."),
  "30 Resources/Skill GameDev condivise.md": note("Skill GameDev condivise", ["skill", "gamedev"], "Le skill di sviluppo giochi sono condivise tra Codex e Claude Code."),
  "30 Resources/Decisione hosting.md": note("Decisione hosting", ["decisioni"], "Scelto Cloudflare Workers invece di un VPS: costo zero e nessuna manutenzione del server."),
  "30 Resources/Graphify valutato.md": note("Graphify valutato", ["graph"], "Graphify non adottato: il grafo dei wikilink basta per il vault attuale."),
  "10 Projects/SmartGarden.md": note("SmartGarden", ["giardino"], "Irrigazione automatica del giardino con sensori di umidità e valvole."),
  "30 Resources/Telegram bot Memoria.md": note("Telegram bot Memoria", ["telegram"], "Il bot Memoria cattura note dal telefono e le salva nell'inbox del vault."),
  "30 Resources/Template da regalare.md": note("Template AI OS da regalare", ["template"], "Versione pubblica e anonima del sistema, senza dati personali."),
  "00 Inbox/Spesa settimanale.md": note("Spesa settimanale", [], "Latte, pane, uova e frutta."),
};

interface Case { id: string; category: string; query: string; expected: string[]; limit?: boolean }
const p = (s: string) => Object.keys(NOTES).find((k) => k.endsWith(`/${s}.md`))!;

const CASES: Case[] = [
  { id: "r01", category: "exact-title", query: "Mutuo casa", expected: [p("Mutuo casa")] },
  { id: "r02", category: "exact-title", query: "SmartGarden", expected: [p("SmartGarden")] },
  { id: "r03", category: "exact-title", query: "Graphify valutato", expected: [p("Graphify valutato")] },
  { id: "r04", category: "acronym", query: "AI OS", expected: [p("AI OS")] },
  { id: "r05", category: "acronym", query: "ai os", expected: [p("AI OS")] },
  { id: "r06", category: "acronym", query: "Come funziona il mio AI OS?", expected: [p("AI OS")] },
  { id: "r07", category: "acronym", query: "MCP", expected: [p("Server MCP su Cloudflare")] },
  { id: "r08", category: "natural-it", query: "quanto verso ogni mese per le spese di casa", expected: [p("Quote mensili personali")] },
  { id: "r09", category: "natural-it", query: "che tipo di tasso ha il mutuo?", expected: [p("Mutuo casa")] },
  { id: "r10", category: "natural-it", query: "perché ho scelto Cloudflare invece di un VPS", expected: [p("Decisione hosting")] },
  { id: "r11", category: "natural-it", query: "cosa devo fare per il second brain", expected: [p("Build Personal Second Brain")] },
  { id: "r12", category: "cross-language", query: "how does the Telegram bot capture notes", expected: [p("Telegram bot Memoria")], limit: true }, // EN query on an IT note: capture/cattura, notes/note never meet
  { id: "r13", category: "natural-en", query: "Cloudflare subrequest limit", expected: [p("Server MCP su Cloudflare")] },
  { id: "r14", category: "project-term", query: "Cinemeta catalog", expected: [p("Stremio AI recommendations")] },
  { id: "r15", category: "project-term", query: "skill condivise tra Codex e Claude Code", expected: [p("Skill GameDev condivise")] },
  { id: "r16", category: "ambiguous", query: "template", expected: [p("Template da regalare")] },
  { id: "r17", category: "synonym", query: "assistente virtuale per i film", expected: [p("Stremio AI recommendations")], limit: true },
  { id: "r18", category: "synonym", query: "abitazione finanziamento", expected: [p("Mutuo casa")], limit: true },
  { id: "r19", category: "no-answer", query: "ricetta della carbonara", expected: [] },
  { id: "r20", category: "no-answer", query: "formula uno risultati gran premio", expected: [] },
  { id: "r21", category: "no-answer", query: "quando è la scadenza del passaporto", expected: [] },
];

async function run(c: Case, vault: FakeVault) {
  const r = (await searchVault(vault, c.query, 10)).filter((x) => x.coverage >= ANSWER_COVERAGE).slice(0, K);
  const paths = r.map((x) => x.path);
  const rank = c.expected.length ? Math.min(...c.expected.map((e) => paths.indexOf(e)).map((i) => (i < 0 ? Infinity : i + 1))) : 0;
  const ok = c.expected.length ? rank !== Infinity : paths.length === 0;
  return { ok, rank, paths };
}

beforeEach(() => clearSnapshotCache());

describe("retrieval benchmark (synthetic vault)", () => {
  it("reports Recall@K, MRR and no-answer accuracy, and holds every non-limit case", async () => {
    const ok = new FakeOctokit();
    for (const [path, content] of Object.entries(NOTES)) ok.files.set(path, content);
    const vault = new FakeVault(ok, "personal");

    const rows = [];
    for (const c of CASES) rows.push({ c, ...(await run(c, vault)) });

    const answerable = rows.filter((r) => r.c.expected.length);
    const none = rows.filter((r) => !r.c.expected.length);
    const recall = answerable.filter((r) => r.ok).length / answerable.length;
    const mrr = answerable.reduce((s, r) => s + (r.rank === Infinity ? 0 : 1 / r.rank), 0) / answerable.length;
    const noAns = none.filter((r) => r.ok).length / none.length;
    console.log(
      `\nretrieval benchmark: ${rows.length} queries, K=${K}\n` +
      `  Recall@${K} ${recall.toFixed(2)}  MRR ${mrr.toFixed(2)}  no-answer accuracy ${noAns.toFixed(2)}\n` +
      rows.filter((r) => !r.ok).map((r) => `  MISS ${r.c.id} [${r.c.category}${r.c.limit ? ", known limit" : ""}] "${r.c.query}" -> ${r.paths.join(" | ") || "(nothing)"}`).join("\n"),
    );

    const failures = rows.filter((r) => !r.ok && !r.c.limit).map((r) => `${r.c.id} ${r.c.query}`);
    expect(failures).toEqual([]);
  });
});
