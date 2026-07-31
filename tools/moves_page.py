#!/usr/bin/env python3
"""Render the move-data findings as one self-contained HTML page.

WHY THIS EXISTS
---------------
`--inventory` prints the same facts, but a terminal dump is not something you
can hand to someone. This is the shareable form: the per-character near/far
thresholds, the move records with their annotated names where they exist, and
the decoded dispatch that produces them.

It consumes `box_tables_from_rom.py`'s own inventory rather than re-deriving
anything, so the page and the tool cannot disagree. If a number here is wrong,
it is wrong in the ROM reader too, and `--verify` will say so.

    python3 tools/moves_page.py -o moves.html
    python3 tools/moves_page.py --char Demitri -o demitri.html

Self-contained: no external CSS, fonts or scripts. It opens from a file:// URL
with no network at all.
"""

from __future__ import annotations

import argparse
import html
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import box_tables_from_rom as B

# Characters with no proximity dispatch at all -- an absence we decoded, not a
# gap in the data. Naming them stops the page reading as "13 of 16 done".
NO_PROXIMITY = {
    "Anakaris": "no proximity normals — one animation per strength",
    "Hyper Zabel": "no proximity normals",
}

BUTTONS = ["LP", "MP", "HP", "LK", "MK", "HK"]

CSS = """
:root{--bg:#12141a;--fg:#dfe3ea;--dim:#8b93a3;--line:#262a34;--near:#8fe388;
--far:#82beff;--hot:#ffc857;--bad:#ff6b6b;--card:#171a21}
@media (prefers-color-scheme:light){:root{--bg:#fbfbfd;--fg:#1b1f27;
--dim:#5d6675;--line:#e2e5ec;--card:#fff;--near:#1a7f37;--far:#0b62d0}}
:root[data-theme=dark]{--bg:#12141a;--fg:#dfe3ea;--dim:#8b93a3;--line:#262a34;
--card:#171a21;--near:#8fe388;--far:#82beff}
:root[data-theme=light]{--bg:#fbfbfd;--fg:#1b1f27;--dim:#5d6675;--line:#e2e5ec;
--card:#fff;--near:#1a7f37;--far:#0b62d0}
*{box-sizing:border-box}
body{margin:0;padding:2rem 1.25rem 4rem;background:var(--bg);color:var(--fg);
font:15px/1.6 ui-sans-serif,system-ui,-apple-system,"Segoe UI",sans-serif}
main{max-width:60rem;margin:0 auto}
h1{font-size:1.6rem;margin:0 0 .25rem}
h2{font-size:1.15rem;margin:2.5rem 0 .75rem;padding-bottom:.35rem;
border-bottom:1px solid var(--line)}
h3{font-size:1rem;margin:1.75rem 0 .5rem}
.sub{color:var(--dim);margin:0 0 2rem}
code,.m{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:.9em}
.scroll{overflow-x:auto;-webkit-overflow-scrolling:touch}
table{border-collapse:collapse;width:100%;min-width:34rem}
th,td{text-align:left;padding:.35rem .6rem;border-bottom:1px solid var(--line);
white-space:nowrap}
th{color:var(--dim);font-weight:600;font-size:.82rem;text-transform:uppercase;
letter-spacing:.04em}
td.n{text-align:right;font-family:ui-monospace,monospace}
.card{background:var(--card);border:1px solid var(--line);border-radius:10px;
padding:1rem 1.15rem;margin:1rem 0}
.note{color:var(--dim);font-size:.9rem}
.tag{display:inline-block;font-size:.72rem;padding:.1rem .45rem;border-radius:4px;
border:1px solid var(--line);color:var(--dim);margin-left:.4rem}
pre{background:var(--card);border:1px solid var(--line);border-radius:10px;
padding:.9rem 1rem;overflow-x:auto;font-size:.85rem;line-height:1.5}
.bad{color:var(--bad)}
"""


def esc(s) -> str:
    return html.escape(str(s))


def threshold_rows(inv) -> tuple[list[int] | None, list[int] | None, str]:
    """(punch, kick, note) for one character's standing proximity tables."""
    standing = [n for n in inv["near_far"] if n.get("kind") == "standing"]
    dash = [n for n in inv["near_far"] if n.get("kind") == "dash"]
    note = ""
    if dash and not standing:
        note = (f"dash attacks only — fused site 0x{dash[0]['site']:06X}, "
                f"{'/'.join(str(x) for x in dash[0]['thresholds'])}")
    elif dash:
        note = f"also has a dash site at 0x{dash[0]['site']:06X}"
    if len(standing) >= 2:
        return standing[0]["thresholds"], standing[1]["thresholds"], note
    return None, None, note or NO_PROXIMITY.get(inv["name"], "")


def render(data: list[dict], per_char: bool) -> str:
    out = [f"<style>{CSS}</style>", "<main>"]
    out.append("<h1>Vampire Savior — move data</h1>")
    out.append('<p class="sub">Decoded from the ROM, no emulator. '
               'Regenerate with <code>tools/moves_page.py</code>; every number '
               'comes from <code>box_tables_from_rom.py --inventory</code>, so '
               'this page cannot disagree with the tool.</p>')

    # --- thresholds ----------------------------------------------------
    out.append("<h2>Near / far thresholds</h2>")
    out.append('<p class="note">A standing normal plays a <b>different move</b> '
               'depending on range — separately authored, with its own damage. '
               'Distance in pixels below which the NEAR version plays. The '
               'dispatch compares strictly greater, so at exactly the threshold '
               'you still get the near version.</p>')
    out.append('<div class="scroll"><table><thead><tr><th>character</th>'
               + "".join(f"<th>{b}</th>" for b in BUTTONS)
               + "<th></th></tr></thead><tbody>")
    for inv in data:
        p, k, note = threshold_rows(inv)
        if p and k:
            cells = "".join(f'<td class="n">{v}</td>' for v in (*p, *k))
        else:
            cells = f'<td class="n" colspan="6">—</td>'
        out.append(f"<tr><td>{esc(inv['name'])}</td>{cells}"
                   f'<td class="note">{esc(note)}</td></tr>')
    out.append("</tbody></table></div>")
    out.append('<p class="note">Validated against the only independently '
               'published figures that exist — the Demitri page gives 5MP at 32, '
               '5HP at 36 and 5MK at 52. All three come straight out of these '
               'tables.</p>')

    # --- how it works --------------------------------------------------
    out.append("<h2>How the game does it</h2>")
    out.append("<pre>"
               "move.b 0x102(a6), d0            ; attack strength\n"
               "move.w &lt;table&gt;(pc, d0.w), d1    ; THRESHOLD[strength]\n"
               "cmp.w  0x130(a6), d1            ; vs distance to opponent\n"
               "bcc    +                        ; within  -&gt; keep the CLOSE slot\n"
               "addq.w #1, d0                   ; beyond  -&gt; slot+1 = the FAR variant\n"
               "+ jmp  0x027E86                 ; LoadCancelableAttackAnimation"
               "</pre>")
    out.append('<p class="note">The far variant is literally '
               '<code>close_slot + 1</code>, which is why near/far pairs sit '
               'adjacent in the record table.</p>')

    # --- tables ---------------------------------------------------------
    out.append("<h2>Attack tables</h2>")
    out.append('<div class="scroll"><table><thead><tr><th>character</th>'
               '<th>table</th><th>records</th><th>named</th><th>bound</th>'
               "</tr></thead><tbody>")
    for inv in data:
        out.append(
            f"<tr><td>{esc(inv['name'])}</td>"
            f'<td class="m">0x{inv["table"]:06X}</td>'
            f'<td class="n">{inv["extent"]}</td>'
            f'<td class="n">{inv["named_records"] or ""}</td>'
            f'<td class="note">{esc(inv["bound_method"])}</td></tr>')
    out.append("</tbody></table></div>")
    out.append('<p class="note">Reading past a table\'s end returns bytes that '
               'still look like a valid record, so the bound is load-bearing '
               'rather than cosmetic.</p>')

    # --- per-character records -----------------------------------------
    if per_char:
        for inv in data:
            named = [s for s in inv["slots"] if s["name"]]
            if not named:
                continue
            out.append(f"<h3>{esc(inv['name'])} — named records</h3>")
            out.append('<div class="scroll"><table><thead><tr><th>slot</th>'
                       "<th>move</th><th>red</th><th>white</th><th>renda_step</th>"
                       "</tr></thead><tbody>")
            for s in named:
                out.append(
                    f'<tr><td class="m">0x{s["slot"]:02X}</td>'
                    f"<td>{esc(s['name'])}</td>"
                    f'<td class="n">{s["red"]}</td>'
                    f'<td class="n">{s["white"]}</td>'
                    f'<td class="n">{s["renda"]}</td></tr>')
            out.append("</tbody></table></div>")

    out.append('<h2>What is still open</h2><ul class="note">'
               "<li>How a projectile object is created — the field previously "
               "credited with it is the attack-sound id.</li>"
               "<li>Hit counts. Two separated active windows are two hits; one "
               "long window is not necessarily one.</li>"
               "<li>What selects Zabel's standing-normal variant — it is keyed "
               "on an input-derived field, not distance.</li></ul>")
    out.append("</main>")
    return "\n".join(out)


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-o", "--out", default="moves.html", help="output file")
    ap.add_argument("--char", help="only this character")
    ap.add_argument("--no-records", action="store_true",
                    help="skip the per-character named-record tables")
    a = ap.parse_args()

    ids = sorted(B.all_extents())
    if a.char:
        want = next((i for i, n in B.CHAR_NAMES.items()
                     if n.lower() == a.char.lower()), None)
        if want is None:
            print(f"error: unknown character {a.char!r}", file=sys.stderr)
            return 2
        ids = [want]

    data = [B.inventory(c) for c in ids]
    Path(a.out).write_text(render(data, not a.no_records))
    print(f"wrote {a.out}  ({len(data)} character(s), "
          f"{sum(len(d['slots']) for d in data)} records)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
