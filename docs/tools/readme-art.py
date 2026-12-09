#!/usr/bin/env python3
"""Build the README visuals as pure SVG (no raster layers, so GitHub renders them directly).

The note shown in the hero is example content, not a real vault note.
    python3 docs/tools/readme-art.py
"""
from pathlib import Path

OUT = Path(__file__).resolve().parents[2] / 'docs' / 'images' / 'readme'
FONT = 'font-family="-apple-system, BlinkMacSystemFont, Segoe UI, Helvetica, Arial, sans-serif"'
MONO = 'font-family="ui-monospace, SFMono-Regular, Menlo, monospace"'
INK, NIGHT, PAPER, VIOLET, ORANGE, MUTED, LINE = '#1b1830', '#141225', '#f6f4fb', '#7b61ff', '#f38020', '#6b6880', '#d9d4ea'


def svg(w, h, title, desc, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" role="img" aria-labelledby="t d" {FONT}>\n'
            f'<title id="t">{title}</title>\n<desc id="d">{desc}</desc>\n{body}\n</svg>\n')


def pill(x, y, text, w, fill, color, size=20):
    return (f'<rect x="{x}" y="{y}" width="{w}" height="40" rx="20" fill="{fill}"/>'
            f'<text x="{x + w / 2}" y="{y + 27}" font-size="{size}" font-weight="600" fill="{color}" text-anchor="middle" {MONO}>{text}</text>')


# ------------------------------------------------------------------ hero
folders = [('00', 'Inbox', False), ('10', 'Projects', True), ('20', 'Areas', False), ('30', 'Resources', False), ('90', 'System', False)]
tree = []
for i, (n, name, hot) in enumerate(folders):
    y = 128 + i * 44
    if hot:
        tree.append(f'<rect x="652" y="{y - 28}" width="208" height="40" rx="10" fill="{VIOLET}" fill-opacity=".28"/>')
    tree.append(f'<text x="668" y="{y}" font-size="20" fill="{VIOLET if hot else "#8d88a8"}" {MONO}>{n}</text>'
                f'<text x="706" y="{y}" font-size="20" font-weight="{700 if hot else 500}" fill="{"#fff" if hot else "#c9c5dc"}">{name}</text>')
note_lines = [('---', '#8d88a8'), ('type: concept', '#c9c5dc'), ('tags: [decision]', '#c9c5dc'), ('---', '#8d88a8'),
              ('# Hosting decision', '#ffffff'), ('Workers, not a VPS:', '#c9c5dc'), ('nothing to patch.', '#c9c5dc')]
note = ''.join(f'<text x="902" y="{132 + i * 30}" font-size="18" fill="{c}" {MONO}>{t}</text>' for i, (t, c) in enumerate(note_lines))
hero = svg(1200, 500, 'Second Brain MCP', 'One shared memory for every AI assistant: a Cloudflare Worker exposes sb_search, sb_get and sb_capture over MCP and keeps your notes as Markdown in your own GitHub vaults. The note shown is an example.', f'''
<rect width="1200" height="500" rx="28" fill="{NIGHT}"/>
<rect x="636" y="64" width="508" height="300" rx="20" fill="{INK}" stroke="#2e2a48" stroke-width="2"/>
<circle cx="664" cy="84" r="6" fill="#ff5f57"/><circle cx="684" cy="84" r="6" fill="#febc2e"/><circle cx="704" cy="84" r="6" fill="#28c840"/>
<line x1="876" y1="100" x2="876" y2="340" stroke="#2e2a48" stroke-width="2"/>
{''.join(tree)}
{note}
<text x="902" y="352" font-size="16" fill="#8d88a8" {MONO}>example note</text>
{pill(636, 392, 'sb_search', 150, VIOLET, '#fff')}{pill(800, 392, 'sb_get', 120, VIOLET, '#fff')}{pill(934, 392, 'sb_capture', 162, ORANGE, '#fff')}
<text x="64" y="112" font-size="17" font-weight="600" fill="#a998ff" letter-spacing="3" {MONO}>MCP · CLOUDFLARE WORKERS · GITHUB</text>
<text x="60" y="198" font-size="76" font-weight="800" fill="#fff" letter-spacing="-2">Second Brain</text>
<text x="60" y="276" font-size="76" font-weight="800" fill="{VIOLET}" letter-spacing="-2">MCP</text>
<text x="64" y="336" font-size="27" font-weight="500" fill="#dcd8ee">One memory for every AI assistant.</text>
<text x="64" y="372" font-size="27" font-weight="500" fill="#dcd8ee">Your notes, in your own GitHub.</text>
<text x="64" y="440" font-size="18" fill="#8d88a8" {MONO}>Claude Code · Codex · Claude · ChatGPT · Telegram</text>''')

# ------------------------------------------------------------------ architecture
clients = ['Claude Code', 'Codex', 'Claude', 'ChatGPT', 'Telegram']
arch = [f'<rect width="1200" height="520" rx="28" fill="{PAPER}"/>',
        f'<text x="64" y="66" font-size="26" font-weight="800" fill="{INK}">One server between every client and your vaults</text>']
for i, c in enumerate(clients):
    y = 112 + i * 72
    arch.append(f'<rect x="64" y="{y}" width="200" height="52" rx="14" fill="#fff" stroke="{LINE}" stroke-width="2"/>'
                f'<text x="164" y="{y + 33}" font-size="20" font-weight="600" fill="{INK}" text-anchor="middle">{c}</text>'
                f'<path d="M264 {y + 26} C 330 {y + 26}, 330 266, 392 266" fill="none" stroke="{VIOLET}" stroke-width="2.5" stroke-opacity=".7"/>')
arch.append(f'<text x="164" y="484" font-size="18" fill="{MUTED}" text-anchor="middle" {MONO}>MCP + OAuth · webhook</text>')
arch.append(f'<rect x="392" y="112" width="380" height="316" rx="20" fill="#fff" stroke="{ORANGE}" stroke-width="3"/>'
            f'<text x="582" y="156" font-size="24" font-weight="800" fill="{INK}" text-anchor="middle">Cloudflare Worker</text>'
            f'<text x="582" y="184" font-size="18" fill="{MUTED}" text-anchor="middle">stateless · /mcp</text>')
for i, (a, b) in enumerate([('search', 'titles, full text, wikilinks'), ('dedup', 'signed token before a write'),
                            ('render', 'your vault templates'), ('route', 'work or personal, denylist')]):
    y = 222 + i * 50
    arch.append(f'<text x="420" y="{y}" font-size="20" font-weight="700" fill="{ORANGE}">{a}</text>'
                f'<text x="744" y="{y}" font-size="18" fill="{MUTED}" text-anchor="end">{b}</text>')
arch.append(f'<rect x="432" y="448" width="140" height="44" rx="12" fill="{ORANGE}" fill-opacity=".12"/><text x="502" y="477" font-size="18" fill="{INK}" text-anchor="middle">Workers AI</text>'
            f'<rect x="592" y="448" width="140" height="44" rx="12" fill="{ORANGE}" fill-opacity=".12"/><text x="662" y="477" font-size="18" fill="{INK}" text-anchor="middle">KV state</text>'
            f'<text x="582" y="512" font-size="16" fill="{MUTED}" text-anchor="middle">optional</text>')
for i, (v, sub) in enumerate([('work vault', 'GitHub repo'), ('personal vault', 'GitHub repo')]):
    y = 160 + i * 150
    arch.append(f'<path d="M772 270 C 830 270, 830 {y + 50}, 880 {y + 50}" fill="none" stroke="{INK}" stroke-width="2.5" stroke-opacity=".5"/>'
                f'<rect x="880" y="{y}" width="256" height="100" rx="18" fill="{INK}"/>'
                f'<text x="908" y="{y + 42}" font-size="22" font-weight="700" fill="#fff">{v}</text>'
                f'<text x="908" y="{y + 72}" font-size="18" fill="#c9c5dc" {MONO}>00 10 20 30 90</text>')
arch.append(f'<text x="1008" y="432" font-size="18" fill="{MUTED}" text-anchor="middle">Markdown, Obsidian-ready,</text>'
            f'<text x="1008" y="456" font-size="18" fill="{MUTED}" text-anchor="middle">full git history</text>')
architecture = svg(1200, 520, 'Architecture', 'Claude Code, Codex, Claude, ChatGPT and Telegram call one stateless Cloudflare Worker over MCP with OAuth. The Worker searches, deduplicates, renders notes with the vault templates and routes them to a work or a personal GitHub vault. Workers AI and KV are optional.', '\n'.join(arch))

# ------------------------------------------------------------------ capture flow
steps = [('check', 'sb_capture finds', 'possible duplicates'), ('read', 'sb_get on each', 'candidate'),
         ('decide', 'same knowledge', 'or distinct'), ('write', 'update or new,', 'with the token')]
flow = [f'<rect width="1200" height="300" rx="28" fill="{PAPER}"/>',
        f'<text x="64" y="62" font-size="24" font-weight="800" fill="{INK}">Every write goes through a duplicate check</text>',
        f'<text x="1136" y="62" font-size="18" fill="{MUTED}" text-anchor="end" {MONO}>dedup_token: short-lived, signed</text>',
        f'<line x1="160" y1="140" x2="1040" y2="140" stroke="{VIOLET}" stroke-width="3" stroke-dasharray="10 8"/>']
for i, (a, b, c) in enumerate(steps):
    cx = 160 + i * 293
    last = i == len(steps) - 1
    flow.append(f'<circle cx="{cx}" cy="140" r="34" fill="{ORANGE if last else "#fff"}" stroke="{ORANGE if last else VIOLET}" stroke-width="3"/>'
                f'<text x="{cx}" y="148" font-size="22" font-weight="800" fill="{"#fff" if last else VIOLET}" text-anchor="middle">{i + 1}</text>'
                f'<text x="{cx}" y="212" font-size="22" font-weight="700" fill="{INK}" text-anchor="middle">{a}</text>'
                f'<text x="{cx}" y="240" font-size="18" fill="{MUTED}" text-anchor="middle">{b}</text>'
                f'<text x="{cx}" y="264" font-size="18" fill="{MUTED}" text-anchor="middle">{c}</text>')
capture = svg(1200, 300, 'Capture flow', 'sb_capture first checks for duplicates and returns a signed short-lived token; the client reads each candidate with sb_get, decides whether it is the same knowledge, then updates it or writes a new note presenting the token.', '\n'.join(flow))

OUT.mkdir(parents=True, exist_ok=True)
for name, s in (('hero', hero), ('architecture', architecture), ('capture-flow', capture)):
    (OUT / f'{name}.svg').write_text(s)
    print(OUT / f'{name}.svg')
