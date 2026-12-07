import { describe, expect, it } from "vitest";
import { parseNote, serializeNote, extractWikilinks, titleOf, bumpUpdated, mergeSupersedes } from "../src/frontmatter";

const NOTE = `---
type: concept
created: 2026-08-01
tags: [capacitys, costi]
status: active
---

# Annual capacity

## Summary
Testo con [[Tariffe orarie]] e [[Make or buy|make/buy]].
`;

describe("frontmatter", () => {
  it("parses scalar and inline-array values", () => {
    const { frontmatter, body } = parseNote(NOTE);
    expect(frontmatter.type).toBe("concept");
    expect(frontmatter.tags).toEqual(["capacitys", "costi"]);
    expect(frontmatter.created).toBe("2026-08-01");
    expect(body.startsWith("\n# Annual capacity")).toBe(true);
  });
  it("returns empty frontmatter when absent", () => {
    expect(parseNote("# solo titolo\n")).toEqual({ frontmatter: {}, body: "# solo titolo\n" });
  });
  it("round-trips", () => {
    const { frontmatter, body } = parseNote(NOTE);
    expect(parseNote(serializeNote(frontmatter, body))).toEqual({ frontmatter, body });
  });
  it("serializes empty values as bare keys", () => {
    expect(serializeNote({ created: "", tags: [] }, "x")).toBe("---\ncreated:\ntags: []\n---\nx");
  });
  it("extracts wikilinks without aliases, deduped", () => {
    expect(extractWikilinks("[[A]] [[B|b]] [[A]]")).toEqual(["A", "B"]);
  });
  it("gets the title from the H1, falling back to filename", () => {
    expect(titleOf(NOTE, "30 Resources/x.md")).toBe("Annual capacity");
    expect(titleOf("no heading", "30 Resources/Foo Bar.md")).toBe("Foo Bar");
  });
  it("handles CRLF line endings", () => {
    const { frontmatter, body } = parseNote("---\r\ntype: x\r\n---\r\nbody\r\n");
    expect(frontmatter).toEqual({ type: "x" });
    expect(body).toBe("body\r\n");
  });
  it("does not treat --- inside body as a delimiter", () => {
    const { body } = parseNote("---\na: 1\n---\n\ntext\n\n---\n\nmore\n");
    expect(body).toBe("\ntext\n\n---\n\nmore\n");
  });
  it("preserves colons in values", () => {
    const { frontmatter } = parseNote("---\nurl: http://x.com: extra\n---\n");
    expect(frontmatter.url).toBe("http://x.com: extra");
  });
  it("extracts link target from combined alias and heading", () => {
    expect(extractWikilinks("[[Foo#Sec|Alias]]")).toEqual(["Foo"]);
  });
  it("excludes embeds from wikilinks", () => {
    expect(extractWikilinks("See ![[img.png]] and [[Real]]")).toEqual(["Real"]);
  });
  it("returns empty frontmatter for unclosed frontmatter", () => {
    const { frontmatter, body } = parseNote("---\ntype: x\nno close");
    expect(frontmatter).toEqual({});
    expect(body).toBe("---\ntype: x\nno close");
  });
});

describe("bumpUpdated", () => {
  const BLOCK = `---
type: concept
tags:
  - "quoted tag"
  - costi
# a comment line
updated: 2026-08-01
status: active
---

# Annual capacity

body
`;
  it("replaces updated in place, preserving block-style tags, quotes and comments", () => {
    const out = bumpUpdated(BLOCK, "2026-08-29");
    expect(out).toBe(BLOCK.replace("updated: 2026-08-01", "updated: 2026-08-29"));
    expect(out).toContain('  - "quoted tag"');
    expect(out).toContain("# a comment line");
  });
  it("inserts updated before the closing --- when absent", () => {
    const src = "---\ntype: concept\ntags:\n  - a\n---\n\nbody\n";
    expect(bumpUpdated(src, "2026-08-29")).toBe("---\ntype: concept\ntags:\n  - a\nupdated: 2026-08-29\n---\n\nbody\n");
  });
  it("prepends a frontmatter block when the note has none", () => {
    expect(bumpUpdated("# solo titolo\n", "2026-08-29")).toBe("---\nupdated: 2026-08-29\n---\n# solo titolo\n");
  });
  it("does not touch an updated: line that lives in the body", () => {
    const src = "---\ntype: concept\n---\n\nupdated: 1999-01-01\n";
    expect(bumpUpdated(src, "2026-08-29")).toBe("---\ntype: concept\nupdated: 2026-08-29\n---\n\nupdated: 1999-01-01\n");
  });
  it("is idempotent: bumping twice with the same date changes nothing", () => {
    const once = bumpUpdated(BLOCK, "2026-08-29");
    expect(bumpUpdated(once, "2026-08-29")).toBe(once);
    const noFm = bumpUpdated("# solo titolo\n", "2026-08-29");
    expect(bumpUpdated(noFm, "2026-08-29")).toBe(noFm);
  });
  it("leaves a note that already carries the same date byte-identical", () => {
    const src = "---\ntype: concept\nupdated: 2026-08-29\n---\n\nbody\n";
    expect(bumpUpdated(src, "2026-08-29")).toBe(src);
  });
  it("never inserts a second updated: line", () => {
    let md = "---\ntype: concept\nupdated: 2026-08-29\n---\n\nbody\n";
    for (let i = 0; i < 3; i++) md = bumpUpdated(md, "2026-08-29");
    expect(md.match(/^updated:/gm)!).toHaveLength(1);
  });
  it("handles CRLF frontmatter", () => {
    expect(bumpUpdated("---\r\nupdated: 2020-01-01\r\n---\r\nbody\r\n", "2026-08-29"))
      .toBe("---\r\nupdated: 2026-08-29\r\n---\r\nbody\r\n");
  });
});

describe("wikilink values in frontmatter", () => {
  it("keeps `supersedes: [[A]], [[B]]` as a string, not a broken list, and round-trips it", () => {
    const md = "---\ntype: concept\nsupersedes: [[A]], [[B|alias]]\n---\nbody\n";
    const { frontmatter, body } = parseNote(md);
    expect(frontmatter.supersedes).toBe("[[A]], [[B|alias]]");
    expect(serializeNote(frontmatter, body)).toBe(md);
  });
  it("parses the quoted flow list sb_capture writes, round-trips it, and stemsOfRefs reads the stems", async () => {
    const { stemsOfRefs } = await import("../src/snapshot");
    const md = '---\ntype: concept\nsupersedes: ["[[A]]", "[[Folder/Note Two|x]]"]\n---\nbody\n';
    const { frontmatter, body } = parseNote(md);
    expect(frontmatter.supersedes).toEqual(['"[[A]]"', '"[[Folder/Note Two|x]]"']);
    expect(serializeNote(frontmatter, body)).toBe(md);
    expect(stemsOfRefs(frontmatter.supersedes)).toEqual(["a", "note two"]);
    // a comma inside a file name is split by the parser; the stem must survive it
    expect(stemsOfRefs(parseNote('---\nsupersedes: ["[[Costs, 2025]]", "[[B]]"]\n---\n').frontmatter.supersedes)).toEqual(["costs, 2025", "b"]);
    // quoted plain names, without wikilinks
    expect(stemsOfRefs(parseNote('---\nsupersedes: ["Three.md", \'Four\']\n---\n').frontmatter.supersedes)).toEqual(["three", "four"]);
  });
  it("stemsOfRefs reduces wikilinks, paths and lists to lowercase file stems", async () => {
    const { stemsOfRefs } = await import("../src/snapshot");
    expect(stemsOfRefs("[[Folder/Note One|x]], [[Two]]")).toEqual(["note one", "two"]);
    expect(stemsOfRefs(["Three.md", "Four"])).toEqual(["three", "four"]);
    expect(stemsOfRefs(undefined)).toEqual([]);
  });
});

describe("mergeSupersedes", () => {
  it("adds the line as a YAML flow list of quoted wikilinks, touching nothing else", () => {
    expect(mergeSupersedes("---\ntype: concept\n# mine\n---\nbody\n", ["A", "B"]))
      .toEqual({ md: '---\ntype: concept\n# mine\nsupersedes: ["[[A]]", "[[B]]"]\n---\nbody\n', ok: true });
    expect(mergeSupersedes("---\nsupersedes:\ntype: concept\n---\nbody\n", ["A"]).md)
      .toBe('---\nsupersedes: ["[[A]]"]\ntype: concept\n---\nbody\n');
    expect(mergeSupersedes("---\nsupersedes: []\n---\nbody\n", ["A"]).md).toBe('---\nsupersedes: ["[[A]]"]\n---\nbody\n');
  });
  it("extends the quoted form, keeping paths and aliases, and skips what is already listed", () => {
    expect(mergeSupersedes('---\nsupersedes: ["[[Folder/A|x]]", \'[[C]]\']\ntype: concept\n---\nbody\n', ["a", "B"]).md)
      .toBe('---\nsupersedes: ["[[Folder/A|x]]", "[[C]]", "[[B]]"]\ntype: concept\n---\nbody\n');
  });
  it("extends the legacy unquoted line and rewrites it in the quoted form", () => {
    expect(mergeSupersedes("---\nsupersedes: [[Folder/A|x]], [[C]]\ntype: concept\n---\nbody\n", ["a", "B"]).md)
      .toBe('---\nsupersedes: ["[[Folder/A|x]]", "[[C]]", "[[B]]"]\ntype: concept\n---\nbody\n');
  });
  it("is a no-op with nothing to add, and keeps CRLF and empty or missing frontmatter intact", () => {
    for (const md of ['---\nsupersedes: ["[[A]]"]\n---\nbody\n', "---\nsupersedes: [[A]]\n---\nbody\n"]) {
      expect(mergeSupersedes(md, [])).toEqual({ md, ok: true });
      expect(mergeSupersedes(md, ["A"])).toEqual({ md, ok: true });
    }
    expect(mergeSupersedes("---\r\ntype: concept\r\n---\r\nbody\r\n", ["A"]).md)
      .toBe('---\r\ntype: concept\r\nsupersedes: ["[[A]]"]\r\n---\r\nbody\r\n');
    expect(mergeSupersedes("---\n\n---\nbody\n", ["A"]).md).toBe('---\nsupersedes: ["[[A]]"]\n---\nbody\n');
    expect(mergeSupersedes("body\n", ["A"]).md).toBe('---\nsupersedes: ["[[A]]"]\n---\nbody\n');
  });
  it("refuses a block list or a value that is not a list of wikilinks rather than corrupt it", () => {
    for (const md of [
      '---\nsupersedes:\n  - "[[A]]"\n---\nbody\n',
      '---\nsupersedes: ["[[A]]", Nota]\n---\nbody\n',
      "---\nsupersedes: Nota vecchia\n---\nbody\n",
    ]) expect(mergeSupersedes(md, ["C"])).toEqual({ md, ok: false });
  });
});
