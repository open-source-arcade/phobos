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

### Graphics bank -> tile page `[MEASURED]`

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

### `0x03D664` -> `player + 0x44` `[HYPOTHESIS]`

Small negative words, `-8` to `-4`, with one `0` (Q-Bee). Every value is
negative except that outlier, which is the shape of a **vertical offset or an
upward velocity** -- screen Y grows downward, so "up" is negative. Q-Bee at `0`
is suggestive given she is the character who hovers rather than jumps.

Not verified. The store site is `0x03D64A`.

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

- The two `[HYPOTHESIS]` tables need a live check: change the value, watch what
  changes.
- The scan covered `0x000000-0x060000` only. Higher code was not searched.
- Absolute-form lookups (`MOVEA.L #addr`) were spotted but not enumerated;
  `0x0BE1FA` is the one that recurs.
