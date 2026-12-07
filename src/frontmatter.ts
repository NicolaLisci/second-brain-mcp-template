export type Frontmatter = Record<string, string | string[]>;

const FM_RE = /^---\r?\n([\s\S]*?)\r?\n---\r?\n?/;

export function parseNote(md: string): { frontmatter: Frontmatter; body: string } {
  const m = md.match(FM_RE);
  if (!m) return { frontmatter: {}, body: md };
  const frontmatter: Frontmatter = {};
  for (const line of m[1].split(/\r?\n/)) {
    const kv = line.match(/^([A-Za-z_][\w-]*):\s*(.*)$/);
    if (!kv) continue;
    const [, key, raw] = kv;
    const v = raw.trim();
    // An unquoted `[[Note]]` is a wikilink value, not a YAML list: the legacy hand-written
    // `supersedes: [[A]], [[B]]` stays a string. The form sb_capture writes, `["[[A]]", "[[B]]"]`,
    // IS a list and takes the branch below: its items keep their quotes (`"[[A]]"`), which
    // serializeNote writes back unchanged and stemsOfRefs (snapshot.ts) reads through.
    if (v.startsWith("[") && !v.startsWith("[[") && v.endsWith("]")) {
      frontmatter[key] = v.slice(1, -1).split(",").map((s) => s.trim()).filter(Boolean);
    } else {
      frontmatter[key] = v;
    }
  }
  return { frontmatter, body: md.slice(m[0].length) };
}

export function serializeNote(frontmatter: Frontmatter, body: string): string {
  const lines = Object.entries(frontmatter).map(([k, v]) => {
    if (Array.isArray(v)) return `${k}: [${v.join(", ")}]`;
    return v === "" ? `${k}:` : `${k}: ${v}`;
  });
  return `---\n${lines.join("\n")}\n---\n${body}`;
}

export function extractWikilinks(body: string): string[] {
  const out: string[] = [];
  for (const m of body.matchAll(/(?<!!)\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|[^\]]*)?\]\]/g)) {
    const t = m[1].trim();
    if (t && !out.includes(t)) out.push(t);
  }
  return out;
}

export function titleOf(md: string, path: string): string {
  const h1 = parseNote(md).body.match(/^#\s+(.+)$/m);
  if (h1) return h1[1].trim();
  return path.split("/").pop()!.replace(/\.md$/, "");
}

/**
 * Set `updated: <date>` in a note's frontmatter WITHOUT parsing or re-serializing it.
 * Every other byte of the file is preserved (block-style lists, comments, quoting, CRLF).
 */
export function bumpUpdated(md: string, date: string): string {
  const m = md.match(FM_RE);
  if (!m) return `---\nupdated: ${date}\n---\n${md}`;
  const eol = m[0].startsWith("---\r\n") ? "\r\n" : "\n";
  const inner = m[1];
  // Test for the match, not for a difference: re-bumping with the same date leaves the
  // string identical, and a value comparison would read that as "no updated: line" and
  // append a second one on every same-day update.
  const has = /^updated:.*$/m.test(inner);
  const newInner = has
    ? inner.replace(/^updated:.*$/m, `updated: ${date}`)
    : inner === ""
      ? `updated: ${date}`
      : `${inner}${eol}updated: ${date}`;
  const lead = m[0].slice(0, eol.length + 3);
  const trailer = m[0].slice(lead.length + inner.length);
  return `${lead}${newInner}${trailer}${md.slice(m[0].length)}`;
}

/** One frontmatter item per file stem, quoted: `["[[A]]", "[[B]]"]` is valid YAML and Obsidian reads it as a list of links. */
export const quotedWikilinks = (targets: string[]) => targets.map((t) => `"[[${t}]]"`);

const LINK = String.raw`\[\[[^\]]+\]\]`;
const QUOTED = String.raw`(?:"${LINK}"|'${LINK}')`;
/** `["[[A]]", "[[B]]"]` — what sb_capture writes — or an empty `[]`. */
const FLOW_LIST_RE = new RegExp(String.raw`^\[\s*(?:${QUOTED}(?:\s*,\s*${QUOTED})*)?\s*\]$`);
/** `[[A]], [[B]]` — the unquoted one-line form notes written by hand may still carry. */
const LEGACY_LIST_RE = new RegExp(String.raw`^${LINK}(?:\s*,\s*${LINK})*$`);

/**
 * Add file stems to a note's `supersedes:` line, like `bumpUpdated`: no parse, no re-serialize,
 * every other byte kept. Stems already listed are not repeated, and a line with nothing to add is
 * left exactly as it is. A line that is extended comes out as `supersedes: ["[[A]]", "[[B]]"]`,
 * existing targets kept with their path and alias — which also turns the legacy unquoted
 * `[[A]], [[B]]` into valid YAML. `ok` is false, and the note is returned untouched, when the
 * existing value is neither of those two one-line forms (a YAML block list, plain names):
 * appending to it blind could corrupt the frontmatter.
 */
export function mergeSupersedes(md: string, stems: string[]): { md: string; ok: boolean } {
  if (!stems.length) return { md, ok: true };
  const line = (targets: string[]) => `supersedes: [${quotedWikilinks(targets).join(", ")}]`;
  const m = md.match(FM_RE);
  if (!m) return { md: `---\n${line(stems)}\n---\n${md}`, ok: true };
  const eol = m[0].startsWith("---\r\n") ? "\r\n" : "\n";
  const lines = m[1] === "" ? [] : m[1].split(eol);
  const at = lines.findIndex((l) => /^supersedes:/.test(l));
  if (at < 0) lines.push(line(stems));
  else {
    const value = lines[at].slice("supersedes:".length).trim();
    const block = value === "" && /^\s+\S/.test(lines[at + 1] ?? "");
    if (block || (value !== "" && !FLOW_LIST_RE.test(value) && !LEGACY_LIST_RE.test(value))) return { md, ok: false };
    const existing = [...value.matchAll(/\[\[([^\]]+)\]\]/g)].map((x) => x[1]);
    const have = existing.map((t) => t.split(/[|#]/)[0].trim().split("/").pop()!.replace(/\.md$/i, "").toLowerCase());
    const add = stems.filter((s) => !have.includes(s.toLowerCase()));
    if (!add.length) return { md, ok: true };
    lines[at] = line([...existing, ...add]);
  }
  const lead = m[0].slice(0, eol.length + 3);
  const trailer = m[0].slice(lead.length + m[1].length);
  return { md: `${lead}${lines.join(eol)}${trailer}${md.slice(m[0].length)}`, ok: true };
}
