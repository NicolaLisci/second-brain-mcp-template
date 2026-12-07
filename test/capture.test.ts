import { readFileSync } from "node:fs";
import { URL } from "node:url";
import { beforeEach, describe, expect, it } from "vitest";
import { capture, type CaptureDeps } from "../src/capture";
import { createDedupToken } from "../src/dedup";
import type { CaptureInput } from "../src/validate";
import { FakeOctokit, FakeVault } from "./fakes";
import { clearSnapshotCache } from "../src/snapshot";
import { searchVault } from "../src/search";

const tpl = (n: string) => readFileSync(new URL(`./fixtures/templates/${n}.md`, import.meta.url), "utf8");
const NOW = new Date("2026-08-29T13:02:00Z");

beforeEach(() => clearSnapshotCache());

function setup() {
  const work = new FakeOctokit(); const personal = new FakeOctokit();
  for (const ok of [work, personal]) for (const t of ["Concept", "Project", "Area", "Source"]) ok.files.set(`90 System/Templates/${t}.md`, tpl(t));
  work.files.set("30 Resources/Annual capacity.md", "---\ntype: concept\ncreated: 2026-08-01\nupdated: 2026-08-01\n---\n\n# Annual capacity\n\n## Summary\n\nAnnual capacity is 1760 hours.\n");
  const deps: CaptureDeps = {
    clients: { work: new FakeVault(work, "work"), personal: new FakeVault(personal, "personal") },
    hmacSecret: "s", denylist: ["acme"], capturedBy: "test", now: () => NOW,
  };
  return { work, personal, deps };
}
const input = (o: Partial<CaptureInput> = {}): CaptureInput => ({
  vault: "work", type: "concept", title: "Soglia di pareggio make/buy", trigger: "auto", mode: "check",
  fields: { summary: "Il pareggio è a 1.285 ore.", sources: [{ kind: "conversation", ref: "Sessione 2026-08-29" }] }, ...o,
});

describe("capture", () => {
  it("check with no candidates writes a new inbox note", async () => {
    const { work, deps } = setup();
    const r = await capture(input(), deps);
    expect(r).toMatchObject({ status: "created", vault: "work", path: "00 Inbox/2026-08-29 1302 soglia-di-pareggio-make-buy.md" });
    const msg = work.commits.at(-1)!.message;
    expect(msg.split("\n")[0]).toBe("Add concept: Soglia di pareggio make/buy");
    expect(msg).toBe("Add concept: Soglia di pareggio make/buy\n\ncaptured_by: test\ntrigger: auto");
    expect(work.files.get((r as any).path)).toContain("Il pareggio è a 1.285 ore.");
  });
  it("check with candidates does not write and returns a token", async () => {
    const { work, deps } = setup();
    const before = work.commits.length;
    const r = await capture(input({ title: "Annual capacity", fields: { summary: "Annual capacity", sources: [{ kind: "url", ref: "x" }] } }), deps);
    expect(r.status).toBe("candidates");
    expect((r as any).candidates[0].path).toBe("30 Resources/Annual capacity.md");
    expect(typeof (r as any).dedup_token).toBe("string");
    expect(work.commits.length).toBe(before);
  });
  it("new with a valid token writes even when candidates exist", async () => {
    const { work, deps } = setup();
    const c = await capture(input({ title: "Annual capacity", fields: { summary: "Annual capacity", sources: [{ kind: "url", ref: "x" }] } }), deps) as any;
    const r = await capture(input({ title: "Annual capacity", mode: "new", dedup_token: c.dedup_token, fields: { summary: "Annual capacity", sources: [{ kind: "url", ref: "x" }] } }), deps);
    expect(r.status).toBe("created");
    expect(work.files.has((r as any).path)).toBe(true);
  });
  it("update appends a dated section and bumps updated", async () => {
    const { work, deps } = setup();
    const c = await capture(input({ title: "Annual capacity", fields: { summary: "Dato 2026", sources: [{ kind: "jira", ref: "TICKET-1" }] } }), deps) as any;
    const r = await capture(input({ title: "Annual capacity", mode: "update", dedup_token: c.dedup_token, target_path: "30 Resources/Annual capacity.md", fields: { summary: "Dato 2026", sources: [{ kind: "jira", ref: "TICKET-1" }] } }), deps);
    expect(r).toMatchObject({ status: "updated", path: "30 Resources/Annual capacity.md" });
    const md = work.files.get("30 Resources/Annual capacity.md")!;
    expect(md).toContain("updated: 2026-08-29");
    expect(md).toContain("Annual capacity is 1760 hours.");            // body preserved
    expect(md).toMatch(/## Update 2026-08-29\n\nDato 2026/);
    expect(work.commits.at(-1)!.message).toMatch(/^Update concept: Annual capacity\n\ncaptured_by: test\ntrigger: auto$/);
  });
  it("rejects an invalid token", async () => {
    const { deps } = setup();
    await expect(capture(input({ mode: "new", dedup_token: "bad.token" }), deps)).rejects.toThrow(/bad signature|malformed/);
  });
  it("explicit trigger writes to the PARA folder and refuses to overwrite in mode check", async () => {
    const { work, deps } = setup();
    const r = await capture(input({ trigger: "explicit", title: "Nuovo concetto", type: "concept" }), deps);
    expect((r as any).path).toBe("30 Resources/Nuovo concetto.md");
    // something unrelated already occupies the target path, so dedup does not flag it first
    work.externalWrite("30 Resources/Altro titolo.md", "---\ntype: concept\n---\n\n# Tutt'altro argomento\n\nCorpo scollegato.\n");
    await expect(
      capture(input({ trigger: "explicit", title: "Altro titolo", type: "concept" }), deps)
    ).rejects.toThrow(/already exists/);
    expect(work.files.has("30 Resources/Nuovo concetto.md")).toBe(true);
  });
  it("explicit mode \"new\" files a repeated title alongside instead of stranding it", async () => {
    const { work, deps } = setup();
    const c = await capture(input({ title: "Annual capacity" }), deps) as any; // check → candidates + real token
    const r = await capture(input({ trigger: "explicit", mode: "new", dedup_token: c.dedup_token, title: "Annual capacity" }), deps);
    // the caller has already answered "not a duplicate": suffix, never overwrite, never refuse
    expect(r).toMatchObject({ status: "created", path: "30 Resources/Annual capacity-2.md" });
    expect(work.files.get("30 Resources/Annual capacity.md")).toContain("Annual capacity is 1760 hours.");
  });
  it("does not treat an earlier Telegram capture as a duplicate of an unrelated one", async () => {
    const { work, deps } = setup();
    // a note the bot itself wrote: provenance tags, and "telegram" inside the source ref
    work.files.set("00 Inbox/2026-08-30 0152 ciao.md",
      "---\ntype: source\ncreated: 2026-08-30\ntags: [telegram, auto, vault-work]\ncaptured_by: telegram\ntrigger: auto\n---\n\n# ciao\n\n## Source\n\n- conversation: telegram:1:2\n\n## Key points\n\nciao\n");
    work.searchResults = ["00 Inbox/2026-08-30 0152 ciao.md"]; // code search matches it too
    const text = "ho creato un bot telegram per il mio second brain";
    const r = await capture(input({
      trigger: "auto", title: text,
      fields: { summary: text, sources: [{ kind: "conversation", ref: "telegram:1:9" }], tags: ["telegram", "auto", "vault-work"] },
    }), deps);
    expect(r.status).toBe("created");
  });
  it("falls back to the source template when the type's template is missing, and says so", async () => {
    const { work, deps } = setup();
    work.files.delete("90 System/Templates/Concept.md");
    const r = await capture(input(), deps) as any;
    expect(r.status).toBe("created");
    expect(r.warning).toMatch(/Concept\.md not found.*saved as a source note/);
    // it really is a source note now: the source template's own sections, and type in frontmatter
    expect(work.files.get(r.path)).toContain("## Key points");
    expect(work.files.get(r.path)).toContain("type: source");
  });
  it("fails clearly when even the source template is missing", async () => {
    const { work, deps } = setup();
    work.files.delete("90 System/Templates/Concept.md");
    work.files.delete("90 System/Templates/Source.md");
    await expect(capture(input(), deps)).rejects.toThrow(/template Concept\.md not found in 90 System\/Templates/);
  });
  it("sends an explicit capture to the inbox when the channel asks for it", async () => {
    const { deps } = setup();
    const base = { trigger: "explicit" as const, destination: "inbox" as const, title: "Cattura dal telefono" };
    const r = await capture(input(base), deps) as any;
    expect(r.path).toBe("00 Inbox/2026-08-29 1302 cattura-dal-telefono.md");
    // the same capture forced through again suffixes instead of erroring: the inbox never refuses one
    const c = await capture(input(base), deps) as any;
    expect(c.status).toBe("candidates");
    const again = await capture(input({ ...base, mode: "new", dedup_token: c.dedup_token }), deps) as any;
    expect(again.path).toBe("00 Inbox/2026-08-29 1302 cattura-dal-telefono-2.md");
  });
  it("survives a long summary, which used to blow past GitHub's search query limit", async () => {
    const { work, deps } = setup();
    // GitHub rejects a query over 256 characters; reported from the field as a capture that
    // failed outright with "query exceeds max length" instead of just losing the code-search hit
    work.rest.search.code = async ({ q }: any) => {
      if (q.length > 256) { const e: any = new Error("query exceeds max length"); e.status = 414; throw e; }
      return { data: { items: [] } };
    };
    const summary = "Ripartizione delle spese condivise annualizzate, con quote personali e scostamenti rispetto al target. ".repeat(8);
    const r = await capture(input({ title: "Spese condivise e ripartizione familiare", fields: { summary, sources: [{ kind: "conversation", ref: "chat" }] } }), deps);
    expect(r.status).toBe("created");
    expect(work.files.get((r as any).path)).toContain("Ripartizione delle spese condivise");
  });
  it("blocks denylisted content into personal", async () => {
    const { deps } = setup();
    await expect(capture(input({ vault: "personal", fields: { summary: "con ACME", sources: [{ kind: "url", ref: "x" }] } }), deps)).rejects.toThrow(/cannot enter personal/);
  });
  it("rejects update whose target_path was not among the token's candidates", async () => {
    const { deps } = setup();
    const c = await capture(input({ title: "Annual capacity", fields: { summary: "Annual capacity", sources: [{ kind: "url", ref: "x" }] } }), deps) as any;
    await expect(
      capture(input({ title: "Annual capacity", mode: "update", dedup_token: c.dedup_token, target_path: "30 Resources/Some Other Note.md" }), deps)
    ).rejects.toThrow(/not among the candidates/);
  });
  it("rejects update against a candidate path that no longer exists", async () => {
    const { work, deps } = setup();
    const c = await capture(input({ title: "Annual capacity", fields: { summary: "Annual capacity", sources: [{ kind: "url", ref: "x" }] } }), deps) as any;
    work.files.delete("30 Resources/Annual capacity.md");
    await expect(
      capture(input({ title: "Annual capacity", mode: "update", dedup_token: c.dedup_token, target_path: "30 Resources/Annual capacity.md" }), deps)
    ).rejects.toThrow(/does not exist/);
  });
  it("rejects a target_path pointing into a system directory", async () => {
    const { deps } = setup();
    const token = await createDedupToken(deps.hmacSecret, {
      vault: "work", title: "Annual capacity", candidates: ["90 System/Templates/Concept.md"], now: NOW,
    });
    await expect(
      capture(input({ title: "Annual capacity", mode: "update", dedup_token: token, target_path: "90 System/Templates/Concept.md" }), deps)
    ).rejects.toThrow(/bad_target|system directory|target_path/);
  });
});

describe("capture update preserves user frontmatter", () => {
  it("keeps block-style tags, comments and quoting byte-for-byte", async () => {
    const { work, deps } = setup();
    const original = `---
type: concept
tags:
  - "quoted tag"
  - costi
# nota per me
updated: 2026-08-01
---

# Annual capacity

## Summary

Annual capacity is 1760 hours.
`;
    work.files.set("30 Resources/Annual capacity.md", original);
    const c = await capture(input({ title: "Annual capacity", fields: { summary: "Dato 2026", sources: [{ kind: "jira", ref: "TICKET-1" }] } }), deps) as any;
    await capture(input({ title: "Annual capacity", mode: "update", dedup_token: c.dedup_token, target_path: "30 Resources/Annual capacity.md", fields: { summary: "Dato 2026", sources: [{ kind: "jira", ref: "TICKET-1" }] } }), deps);
    const md = work.files.get("30 Resources/Annual capacity.md")!;
    const expectedFm = original.slice(0, original.indexOf("\n---\n", 3) + 5).replace("updated: 2026-08-01", "updated: 2026-08-29");
    expect(md.startsWith(expectedFm)).toBe(true);
    expect(md).toContain('  - "quoted tag"');
    expect(md).toContain("# nota per me");
    expect(md).toMatch(/## Update 2026-08-29\n\nDato 2026/);
  });
  it("inserts updated when the note has none", async () => {
    const { work, deps } = setup();
    work.files.set("30 Resources/Annual capacity.md", "---\ntype: concept\n---\n\n# Annual capacity\n\nAnnual capacity.\n");
    const c = await capture(input({ title: "Annual capacity", fields: { summary: "Dato", sources: [{ kind: "jira", ref: "TICKET-1" }] } }), deps) as any;
    await capture(input({ title: "Annual capacity", mode: "update", dedup_token: c.dedup_token, target_path: "30 Resources/Annual capacity.md", fields: { summary: "Dato", sources: [{ kind: "jira", ref: "TICKET-1" }] } }), deps);
    expect(work.files.get("30 Resources/Annual capacity.md")!.startsWith("---\ntype: concept\nupdated: 2026-08-29\n---\n")).toBe(true);
  });
});

describe("auto capture collisions", () => {
  it("suffixes instead of overwriting a same-minute same-slug inbox note", async () => {
    const { work, deps } = setup();
    const first = await capture(input(), deps) as any;
    expect(first.path).toBe("00 Inbox/2026-08-29 1302 soglia-di-pareggio-make-buy.md");
    const c = await capture(input(), deps) as any;               // now finds the note it just wrote
    expect(c.status).toBe("candidates");
    const second = await capture(input({ mode: "new", dedup_token: c.dedup_token }), deps) as any;
    expect(second.path).toBe("00 Inbox/2026-08-29 1302 soglia-di-pareggio-make-buy-2.md");
    expect(work.files.has(first.path)).toBe(true);
    expect(work.files.has(second.path)).toBe(true);
  });
  it("gives up after 20 suffixes", async () => {
    const { work, deps } = setup();
    const base = "00 Inbox/2026-08-29 1302 soglia-di-pareggio-make-buy";
    work.files.set(`${base}.md`, "x");
    for (let i = 2; i <= 20; i++) work.files.set(`${base}-${i}.md`, "x");
    const c = await capture(input(), deps) as any;
    await expect(capture(input({ mode: "new", dedup_token: c.dedup_token }), deps)).rejects.toThrow(/exists/);
  });
});

describe("capture with supersedes", () => {
  const OLD_PATH = "30 Resources/Cache choice 2025.md";
  // filename and H1 differ on purpose: the link must name the file
  const OLD = "---\ntype: concept\ncreated: 2025-03-01\nupdated: 2025-03-01\n---\n\n# In-memory session cache\n\n## Summary\n\nSessions stay in the memory of the process.\n";
  const fresh = (o: Partial<CaptureInput["fields"]> = {}): Partial<CaptureInput> => ({
    title: "Sessions on shared store", trigger: "explicit",
    fields: { summary: "From 2026 state lives in a shared store.", sources: [{ kind: "conversation", ref: "Session 2026-08-29" }], supersedes: ["In-memory session cache"], ...o },
  });

  it("marks the old note superseded in search without rewriting it", async () => {
    const { work, deps } = setup();
    work.files.set(OLD_PATH, OLD);
    const before = await searchVault(deps.clients.work, "sessions memory process", 10);
    expect(before.find((x) => x.path === OLD_PATH)!.superseded).toBe(false);

    const res = await capture(input(fresh()), deps) as any;
    expect(res).toMatchObject({ status: "created", path: "30 Resources/Sessions on shared store.md" });
    expect(res.warning).toBeUndefined();
    expect(work.files.get(res.path)).toContain('\nsupersedes: ["[[Cache choice 2025]]"]\n');

    const after = await searchVault(deps.clients.work, "sessions memory process", 10);
    expect(after.find((x) => x.path === OLD_PATH)!.superseded).toBe(true);
    expect(after.find((x) => x.path === res.path)!.superseded).toBe(false);
    // the old note is history, not a draft: same bytes, and the commit touched one file only
    expect(work.files.get(OLD_PATH)).toBe(OLD);
    expect(Object.keys(work.commits.at(-1)!.files)).toEqual([res.path]);
  });
  it("drops a title that does not exist and reports it in the warning", async () => {
    const { work, deps } = setup();
    work.files.set(OLD_PATH, OLD);
    const r = await capture(input(fresh({ supersedes: ["In-memory session cache", "Decision never made"] })), deps) as any;
    expect(r.status).toBe("created");
    expect(r.warning).toMatch(/supersedes.*"Decision never made".*not found/);
    expect(work.files.get(r.path)).toContain('\nsupersedes: ["[[Cache choice 2025]]"]\n');
    expect(work.files.get(r.path)).not.toContain("Decision never made");
  });
  it("keeps the template warning and the supersedes warning together", async () => {
    const { work, deps } = setup();
    work.files.delete("90 System/Templates/Concept.md");
    const r = await capture(input(fresh({ supersedes: ["Decision never made"] })), deps) as any;
    expect(r.warning).toMatch(/Concept\.md not found/);
    expect(r.warning).toMatch(/"Decision never made"/);
  });
  it("works in mode new, when the check found candidates first", async () => {
    const { work, deps } = setup();
    work.files.set(OLD_PATH, OLD);
    const same = { ...fresh(), title: "In-memory session cache" };
    const c = await capture(input(same), deps) as any;
    expect(c.status).toBe("candidates");
    const r = await capture(input({ ...same, mode: "new", dedup_token: c.dedup_token }), deps) as any;
    // a replacement may carry the very title it replaces: it still points at the old FILE
    expect(work.files.get(r.path)).toContain('\nsupersedes: ["[[Cache choice 2025]]"]\n');
    expect(work.files.get(OLD_PATH)).toBe(OLD);
  });
  it("update merges supersedes into the frontmatter and leaves every other byte alone", async () => {
    const { work, deps } = setup();
    work.files.set(OLD_PATH, OLD);
    const target = "30 Resources/One FTE.md";
    const original = `---
type: concept
tags:
  - "quoted tag"
# my note
supersedes: [[Old estimate]]
updated: 2026-08-01
---

# One FTE

1 FTE = 1760 h/year.
`;
    work.files.set(target, original);
    const f = { summary: "2026 figure", sources: [{ kind: "jira" as const, ref: "PROJ-1" }], supersedes: ["In-memory session cache", "One FTE", "Decision never made"] };
    const c = await capture(input({ title: "One FTE", fields: f }), deps) as any;
    const r = await capture(input({ title: "One FTE", mode: "update", dedup_token: c.dedup_token, target_path: target, fields: f }), deps) as any;
    expect(r.status).toBe("updated");
    const md = work.files.get(target)!;
    const expectedFm = original.slice(0, original.indexOf("\n---\n", 3) + 5)
      .replace("updated: 2026-08-01", "updated: 2026-08-29")
      // the legacy unquoted line is rewritten as a valid YAML list when it is extended
      .replace("supersedes: [[Old estimate]]", 'supersedes: ["[[Old estimate]]", "[[Cache choice 2025]]"]');
    expect(md.startsWith(expectedFm)).toBe(true);
    // the target never supersedes itself, and the invented title is reported
    expect(r.warning).toMatch(/"Decision never made"/);
    expect(r.warning).toMatch(/"One FTE"/);
    expect(work.files.get(OLD_PATH)).toBe(OLD);
    const after = await searchVault(deps.clients.work, "sessions memory process", 10);
    expect(after.find((x) => x.path === OLD_PATH)!.superseded).toBe(true);
    expect((await searchVault(deps.clients.work, "FTE", 10)).find((x) => x.path === target)!.superseded).toBe(false);
  });
  it("update adds the line when the note has none, and does not repeat one already there", async () => {
    const { work, deps } = setup();
    work.files.set(OLD_PATH, OLD);
    const target = "30 Resources/One FTE.md";
    work.files.set(target, "---\ntype: concept\ncreated: 2026-08-01\nupdated: 2026-08-01\n---\n\n# One FTE\n\n1 FTE = 1760 h/year.\n");
    const f = { summary: "2026 figure", sources: [{ kind: "jira" as const, ref: "PROJ-1" }], supersedes: ["In-memory session cache"] };
    for (let i = 0; i < 2; i++) {
      const c = await capture(input({ title: "One FTE", fields: f }), deps) as any;
      await capture(input({ title: "One FTE", mode: "update", dedup_token: c.dedup_token, target_path: target, fields: f }), deps);
    }
    const md = work.files.get(target)!;
    expect(md.startsWith('---\ntype: concept\ncreated: 2026-08-01\nupdated: 2026-08-29\nsupersedes: ["[[Cache choice 2025]]"]\n---\n')).toBe(true);
    expect(md.match(/Cache choice 2025/g)).toHaveLength(1);
  });
  it("update extends a list already in the quoted form, and search sees both notes as superseded", async () => {
    const { work, deps } = setup();
    work.files.set(OLD_PATH, OLD);
    work.files.set("30 Resources/Old estimate.md", "---\ntype: concept\n---\n\n# Old estimate\n\nOne FTE vale 1600 ore.\n");
    const target = "30 Resources/One FTE.md";
    work.files.set(target, '---\ntype: concept\nsupersedes: ["[[Old estimate]]"]\nupdated: 2026-08-01\n---\n\n# One FTE\n\n1 FTE = 1760 h/year.\n');
    const f = { summary: "2026 figure", sources: [{ kind: "jira" as const, ref: "PROJ-1" }], supersedes: ["In-memory session cache"] };
    const c = await capture(input({ title: "One FTE", fields: f }), deps) as any;
    const r = await capture(input({ title: "One FTE", mode: "update", dedup_token: c.dedup_token, target_path: target, fields: f }), deps) as any;
    expect(r.warning).toBeUndefined();
    expect(work.files.get(target)!.startsWith('---\ntype: concept\nsupersedes: ["[[Old estimate]]", "[[Cache choice 2025]]"]\nupdated: 2026-08-29\n---\n')).toBe(true);
    expect((await searchVault(deps.clients.work, "sessions memory process", 10)).find((x) => x.path === OLD_PATH)!.superseded).toBe(true);
    expect((await searchVault(deps.clients.work, "estimate 1600 hours", 10)).find((x) => x.path === "30 Resources/Old estimate.md")!.superseded).toBe(true);
  });
  it("update leaves a block-style supersedes list untouched and says so", async () => {
    const { work, deps } = setup();
    work.files.set(OLD_PATH, OLD);
    const target = "30 Resources/One FTE.md";
    work.files.set(target, '---\ntype: concept\nsupersedes:\n  - "[[Old estimate]]"\nupdated: 2026-08-01\n---\n\n# One FTE\n\n1 FTE.\n');
    const f = { summary: "2026 figure", sources: [{ kind: "jira" as const, ref: "PROJ-1" }], supersedes: ["In-memory session cache"] };
    const c = await capture(input({ title: "One FTE", fields: f }), deps) as any;
    const r = await capture(input({ title: "One FTE", mode: "update", dedup_token: c.dedup_token, target_path: target, fields: f }), deps) as any;
    expect(work.files.get(target)).toContain('supersedes:\n  - "[[Old estimate]]"\nupdated: 2026-08-29\n---');
    expect(work.files.get(target)).not.toContain("Cache choice 2025");
    expect(r.warning).toMatch(/supersedes.*not written/);
  });
});
