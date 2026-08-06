# Per-character data tables in VSAV

A running record of per-character tables found in the ROM, how they were
found, and how far each is actually verified.

Claims are marked `[ROM]` (decoded from the program image), `[MEASURED]`
(confirmed against live capture), `[HYPOTHESIS]` (the shape fits, the meaning
does not yet).

## How these are found `[ROM]`

Per-character data is reached through one recurring instruction shape: load
`CHAR_ID`, double it for a word-sized index, read a table.

```
10 2E 03 82     MOVE.B (A6+$0382),D0     D0 = CHAR_ID  (player + 0x382)
D0 40           ADD.W  D0,D0             x2 -- a WORD table
3D 7B 00 12 ..  MOVE.W (PC,D0.W,disp),.. read it
```

Searching `0x000000-0x060000` for `10 2E 03 82` finds **30 sites** that load
`CHAR_ID`; the ones followed by `D0 40` are word-table lookups. That is the
method -- it generalises, and every table below came out of it.

Two table forms appear: PC-relative (`MOVE.W (PC,D0.W,disp)`) and absolute
(`MOVEA.L #addr` then index), so both are worth matching.

## The `anim_table` is an index, and the index is shared `[ROM]`

Each character's `<XX>_anim_table` is a run of **16-bit offsets from its own
base**, not pointers. It is self-terminating -- the table ends where its own
data begins -- so growing it while every offset still points past the end
finds the boundary with no sentinel.

```
DE_anim_table 0x12C2FE
  [0] +0x0064 -> 0x12C362  DE_idle
  [2] +0x02AC -> 0x12C5AA  DE_walk_forward
  [4] +0x03D0 -> 0x12C6CE  DE_walk_backward
  [9] +0x0524 -> 0x12C822  DE_crouch
```

**THE INDEX IS STABLE ACROSS THE ROSTER `[MEASURED]`.** Demitri's index 0 is
`DE_idle`; Bishamon's index 0 is `BI_idle`. Index 2 is `walk_forward` for
both. Two independent annotation efforts agreeing on the same indices is what
makes a name learned on one character apply to the same index on all fifteen.

That matters because only Demitri and Bishamon are meaningfully annotated --
everyone else has a table and almost no labels, **but the same indices**. All
fifteen tables decode: 48-64 entries each.

`scripts/state/anim-index.lua` carries every character's addresses by index.
`AGREED_NAMES` deliberately lists only indices where **two or more** characters
carry a label: one character's label is that character's label, two agreeing is
evidence about the id.

**Bounding the table by the FIRST offset was wrong** and gave nonsense for five
characters (Aulbath 331 entries, Sasquatch 257) because entry 0 is not always
the lowest. The running minimum fixes it.

`[OPEN]` **Not a complete animation list.** Demitri has 111 named blocks
against 49 table entries, so this covers states reached by index -- movement,
stances -- and not attacks, which hang off a separate `Attacks` table. That
table is the obvious next target.

`[OPEN]` **The idle animation has more sprite slots than the explorer shows.**
Reported from play, not yet investigated.

## Player-struct fields that track motion `[MEASURED]`

From `investigate_position_fields.lua`, which drives still/jump/walk and
reports the RANGE of every word field. The still phase is what makes this
meaningful: 3 fields move while standing and are excluded as timers.

| offset | still | jump | walk | reading |
|---|---|---|---|---|
| `+0x010` | 0 | 0 | 117 | `X_POS` -- confirmed, horizontal only |
| `+0x014` | 0 | 76 | 0 | `Y_POS` -- confirmed. **Height above ground; up is LARGER** |
| `+0x006` | 0 | 4 | 1540 | `ACTION_SUB_STATE` -- swings hugely on a walk |
| `+0x016`, `+0x046` | 0 | 57344 | 0 | range is exactly `0xE000`; flags or a straddled read, not a position |
| `+0x094`, `+0x096` | 0 | 511 / 254 | 0 | hitbox ids per the documented chain, which advance with the animation |
| `+0x044` | 0 | 15 | 0 | moves on a jump -- still unidentified `[OPEN]` |

## The tables

| id | character | gfx bank | tile page | `+0x44` word | `0x0BE1FA` |
|---|---|---|---|---|---|
| 0x00 | Bulleta | `0x6000` | `0x30000` | -8 | 8 |
| 0x01 | Demitri | `0x6000` | `0x30000` | -8 | 8 |
| 0x02 | Gallon | `0x0000` | `0x00000` | -5 | 8 |
| 0x03 | Victor | `0x2000` | `0x10000` | -5 | 8 |
| 0x04 | Zabel | `0x6000` | `0x30000` | -7 | 8 |
| 0x05 | Morrigan | `0x0000` | `0x00000` | -6 | 3 |
| 0x06 | Anakaris | `0x4000` | `0x20000` | -9 | 0 |
| 0x07 | Felicia | `0x4000` | `0x20000` | -6 | 8 |
| 0x08 | Bishamon | `0x0000` | `0x00000` | -9 | 8 |
| 0x09 | Aulbath | `0x6000` | `0x30000` | -4 | 8 |
| 0x0a | Sasquatch | `0x4000` | `0x20000` | -8 | 4 |
| 0x0b | Q-Bee | `0x6000` | `0x30000` | 0 | 8 |
| 0x0c | Lei-Lei | `0x6000` | `0x30000` | -5 | 8 |
| 0x0d | Lilith | `0x0000` | `0x00000` | -7 | 8 |
| 0x0e | Jedah | `0x0000` | `0x00000` | -9 | 8 |
| 0x0f | Dark Gallon | `0x4000` | `0x20000` | -7 | 8 |
| 0x10 | Oboro Bishamon | `0x6000` | `0x30000` | -8 | 8 |
| 0x11 | Anita | `0x6000` | `0x30000` | -8 | 8 |
| 0x12 | Phobos | `0x0000` | `0x00000` | -5 | 8 |
| 0x13 | (slot 19) | `0x2000` | `0x10000` | -5 | 8 |

### Graphics bank -> tile page `[MEASURED]` -- confirmed live

`investigate_char_tables.lua` read `player+0x18` in a live match as `0x6000`
for Demitri, exactly matching the table. Confirmed, not merely decoded.


`SetPlayerGraphicsBank` (`0x0282B8`), table at **`0x0282D4`**, stored to
**`player + 0x18`**. The tile page is `(bank & 0x6000) << 3`, one of
`0x00000/0x10000/0x20000/0x30000`. An on-screen tile is `page + tile#`, which
is why the 16-bit tile numbers in a piece descriptor mean nothing alone.

Confirmed at both ends against live capture: Demitri (1) renders in `0x30000`,
Morrigan (5) in `0x00000`.

**This corrects a recorded dead end.** `memory-map.lua` and vsav-knowledge's
`animation-pipeline.json` both said `+0x18` is *not* the graphics bank, because
an earlier pass read `0x6000E000` there and judged it nonsense. It is a
**word**, and the top half is the bank. The community label was right; the
disproof was the bug.

### `0x03D664` -> `player + 0x44` `[REOPENED]` -- the refutation was premature

The store site `0x03D64A` is:

```
39 7B 00 12 00 44   MOVE.W (d8,PC,D0.W),(d16,A4)
```

I read the `00 44` displacement as `player + 0x44`. **It is `A4 + 0x44`, and
A4 is not the player base** -- `A6` is, which is where `CHAR_ID` is read from
two instructions earlier. The annotations around `0x03B27A` and `0x05214C`
describe A4 as holding a *graphics RAM bank allocation*, so this table feeds
some other structure entirely.

**That comparison was made at the wrong moment.** `player+0x44` reads `-1` at
REST, which is not the table value -- but over a jump it ranges `-1..-8`, and
**`-8` is exactly Demitri's entry**. The table is not the idle value; it
appears when the character jumps. So the refutation, which compared a standing
character against a table, was premature.

Measured alongside it: ground Y `40`, peak Y `116`, jump height `76`, and Y
reverses at the apex -- so the instrument is sound and the reading is real.

**Still not proven.** One character reaching its own value is weak: these are
small numbers over a small range, and `-8` could be arrived at by accident.
Several characters each reaching THEIR OWN different value could not be.
`$CHAR_TABLES_CHAR` runs the same probe against any savestate, and **Q-Bee
decides it** -- her entry is `0` while every other character's is negative.

The A4-vs-A6 objection also stands unresolved: the store at `0x03D64A` writes
to `A4 + 0x44`, and A4 is not obviously the player base. Both can be true --
the value could reach the player struct by another path -- but that is a
question to answer, not to wave through because the number matched.

**The values are still real** -- `-8 -8 -5 -5 -7 -6 -9 -6 -9 -4 -8 0 -5 -7 -9
-7 -8 -8 -5 -5`, per character, all negative but Q-Bee. What they configure is
open again. Finding out means identifying what A4 points at, at that call site.

**The vertical-offset story was fitted to the numbers, not derived.** All
negative "must mean up", Q-Bee's zero "must mean hovering" -- both plausible,
neither evidence. Worth remembering that the reading survived being written
down and only died on contact with the machine.

### `0x0BE1FA`, six call sites `[HYPOTHESIS]`

Almost every character reads `8`; the exceptions are **Morrigan `3`**,
**Sasquatch `4`**, and **Anakaris `0`**. A small per-character count with a few
low outliers and one zero. Anakaris being the zero is the useful clue -- he is
the character whose normals behave least like everyone else's.

Referenced from six sites, which suggests something consulted often rather
than a one-off.

Not verified.

## What this unlocks

The page table means **every character's tile page is known without playing
them**. Until now it had to be inferred per session from tiles that happened to
be on screen, which required the character to be active and could be defeated
by a single coincidental tile collision with another character -- observed
live, drawing Morrigan's pixels at Demitri's coordinates.

More broadly, the search pattern is a general method: anything the game varies
per character is reachable this way, and the table contents alone often
suggest the meaning before any code is read.

## Open

- **What does A4 point at** at `0x03D64A`? That is what the `0x03D664` table
  actually configures. The annotations suggest a graphics RAM bank structure.
- `0x0BE1FA` is still untested. It is ROM, so it cannot be poked; testing it
  needs a hook at one of its six call sites.
- ~~A working Y measurement~~ **RESOLVED, and the fault was mine.**
  `player+0x014` works: `investigate_position_fields.lua` measured a range of
  **76** during a jump and **0** while standing. `+0x010` likewise moves
  **117** on a walk and **0** on a jump. Both documented offsets are correct.

  The earlier "dead instrument" was a sign error: I assumed screen
  coordinates and took the MINIMUM as the peak of a jump. **`+0x014` is
  height above ground -- up is LARGER** -- so the minimum is the ground value,
  returned every time. "The instrument is broken" and "I read it upside down"
  look identical from the outside, and only one is about the game.
- The scan covered `0x000000-0x060000` only. Higher code was not searched.
- Absolute-form lookups (`MOVEA.L #addr`) were spotted but not enumerated;
  `0x0BE1FA` is the one that recurs.

### Prejump length `[MEASURED 2026-08-01]` -- committed, not ROM-derived

`scripts/state/prejump.lua`, accessor `Prejump.ticks_for(char_id)`. Ticks from
the jump input to `AIR_STATE` going non-zero: **4 for fourteen characters, 3 for
Anakaris**, who is the only exception and is *faster* despite having the
slowest jump physics in the game.

The rows, the refuted ROM route and the re-run commands are in
`docs/character-move-data.md`. Recorded here because this file is the running
index for per-character tables, and because prejump is the one on this list
that is **not** `[ROM]`: the natural derivation — prejump as an animation-block
sum, since the jump state machine advances on the animation mark `+0x23` rather
than a countdown — was tested across all 48 shared `AnimIndex.BY_CHAR` indices
under three rules and refuted. Eleven of fifteen characters have *zero*
main-table blocks totalling their own prejump value, so it is not a main-table
block sum at all. The block pointer the prejump phase actually loads is the
open lead.

Measured by `scripts/probes/physics/investigate_prejump_sweep.lua`; audited
against the game by `scripts/probes/physics/verify_prejump_table.lua`; checked
off-emulator by `scripts/tests/prejump_spec.lua`.

### `[CORRECTED 2026-08-06]` The id column above is mislabelled from `0x0b` on

**The bank and tile-page VALUES are right; the NAMES beside them are shifted by
one past `0x0a`.** The table omits the Random Select slot, so every name from
`0x0b` down belongs to the id above it. Copying a row out of it into anything
keyed by `char_id` arms the wrong character — the failure `CLAUDE.md` records
for a hand-written char_id table that had Demitri and Morrigan inverted.

`scripts/state/gfx-banks.lua` is generated from ROM and is the authority;
`scripts/utilities/game_memory.lua` owns the id -> name map. Against those:

| id | this table says | actually |
|---|---|---|
| `0x0b` | Q-Bee | Random Select |
| `0x0c` | Lei-Lei | Q-Bee |
| `0x0d` | Lilith | Lei-Lei |
| `0x0e` | Jedah | Lilith |
| `0x0f` | Dark Gallon | Jedah |
| `0x12` | Phobos | Dark Gallon |
| `0x18` | (absent) | Oboro |

The bank/page columns are untouched by this: all 20 rows agree with
`gfx-banks.lua` on `bank` and `page`, which is what makes "the names slipped a
row" the reading rather than "the data is wrong". Shown by:

```bash
python3 - <<'PY'
import re
doc = open('docs/per-character-tables.md').read()
rows = re.findall(r'^\| (0x[0-9a-f]{2}) \| ([^|]+?) \| (`0x[0-9A-F]{4}`)', doc, re.M)
gfx = open('scripts/state/gfx-banks.lua').read()
g = {int(m.group(1), 16): (m.group(2), m.group(3))
     for m in re.finditer(r'\[(0x[0-9A-F]{2})\] = \{ bank = (0x[0-9A-F]{4}), '
                          r'page = 0x[0-9A-F]{5}, name = "([^"]*)"', gfx)}
for idh, name, bank in rows:
    i = int(idh, 16)
    if i in g:
        print(f"{idh} {name.strip():16} bank {bank.strip('`')} "
              f"{'ok' if bank.strip('`') == g[i][0] else 'BANK DIFFERS':13} "
              f"| gfx-banks: {g[i][1]}")
PY
```

Left as a correction note rather than an edit to the table above, because the
table is cited from other documents by row position and a silent renumbering is
how the next reader inherits this exact problem.
