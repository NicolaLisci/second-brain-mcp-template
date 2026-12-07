import type { VaultId } from "./config";
import { extractWikilinks, parseNote, titleOf } from "./frontmatter";
import { stems, tokenize } from "./text";
import type { VaultClient } from "./github";

/** `bodyTokens` holds STEMS, cut once per snapshot: matching re-tokenizes nothing, and both sides of a comparison are stemmed the same way. */
export interface ParsedNote { title: string; type: string; body: string; bodyTokens: Set<string>; tags: string[]; links: string[];
  /** frontmatter `status`, lowercased; only `superseded` and `archived` mean anything to search */
  status: string;
  /** file stems (lowercased) of the notes this one replaces, from frontmatter `supersedes` */
  supersedes: string[];
  /** frontmatter `created`, `updated`, `source_url` as written; "" when absent, never inferred */
  created: string; updated: string; source_url: string }
export interface Snapshot { sha: string; notes: Map<string, ParsedNote> }

/**
 * One parsed copy of each vault per Durable Object isolate, keyed by branch head.
 * Reloading costs a single subrequest, so a stale entry is cheap to replace and a
 * fresh one saves us N Contents calls (the Workers Free plan caps a request at 50).
 */
const cache = new Map<VaultId, Snapshot>();

export function clearSnapshotCache(): void { cache.clear(); }

/** Alias for clearSnapshotCache, named for use as a test beforeEach hook. */
export function resetSnapshotCache(): void { cache.clear(); }

/**
 * `[[Folder/Note|alias]]`, `Note.md` or a plain name, one or many: all reduce to a lowercase file stem.
 * `sb_capture` writes `supersedes: ["[[A]]", "[[B]]"]`, which `parseNote` hands over as the items
 * `"[[A]]"`, quotes included, and split on every comma — so wikilinks are read from the items
 * joined back together (a file name may contain a comma), and plain names lose their quotes.
 */
export function stemsOfRefs(v: string | string[] | undefined): string[] {
  const items = (Array.isArray(v) ? v : v ? [v] : []).map(String);
  const links = [...items.join(", ").matchAll(/\[\[([^\]|#]+)/g)].map((m) => m[1]);
  const plain = items.filter((i) => !i.includes("[[") && !i.includes("]]")).map((i) => i.trim().replace(/^(["'])(.*)\1$/, "$2"));
  const out: string[] = [];
  for (const r of [...links, ...plain]) {
    const stem = r.trim().split("/").pop()!.replace(/\.md$/i, "").toLowerCase();
    if (stem && !out.includes(stem)) out.push(stem);
  }
  return out;
}

const fm = (v: unknown): string => (v == null ? "" : String(v).trim());

export async function getVaultSnapshot(client: VaultClient & { vault: VaultId }): Promise<Snapshot> {
  const sha = await client.headSha();
  const hit = cache.get(client.vault);
  if (hit && hit.sha === sha) return hit;

  const notes = new Map<string, ParsedNote>();
  for (const [path, content] of await client.loadAll(sha)) {
    const { frontmatter, body } = parseNote(content);
    notes.set(path, {
      title: titleOf(content, path),
      type: String(frontmatter.type ?? ""),
      body,
      bodyTokens: new Set(stems(tokenize(body))),
      tags: Array.isArray(frontmatter.tags) ? frontmatter.tags : [],
      links: extractWikilinks(body),
      status: String(frontmatter.status ?? "").trim().toLowerCase(),
      supersedes: stemsOfRefs(frontmatter.supersedes),
      created: fm(frontmatter.created), updated: fm(frontmatter.updated), source_url: fm(frontmatter.source_url),
    });
  }
  const snap: Snapshot = { sha, notes };
  cache.set(client.vault, snap);
  return snap;
}
