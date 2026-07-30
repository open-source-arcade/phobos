# VSAV game loop, in pseudocode

The per-frame loop translated 1:1 from decoded 68000 instructions — **not** from
Ghidra prose. Where an annotation and the instructions disagree, the
instructions win; that is not a style preference, it is the rule that cost an
afternoon when `0x008E5E`'s comment said "% 31" and the instruction was
`ANDI.W #$001F`.

Split out of the former single `docs/game_loop_pseudocode.c` so a section can
be read, cited and corrected on its own. The prose companion with the full
derivations is `docs/game-loop.md`.

## Index

| file | what it covers |
|---|---|
| `01-scheduler.c` | Cooperative kernel — 16 TCBs at `0xFF025C`, traps, task kill |
| `02-main-loop.c` | `MainGameLoop` (`0x008E0C`) — the whole spine |
| `03-mode-dispatch.c` | Game-mode dispatch, the nested PC-relative jump tables |
| `04-frame-gate.c` | Frame gate / pacing (`0x008EB2`) — *not* a renderer |
| `05-player-update.c` | Player update (`0x02207E`), special-attempt ladders, hit/block registration |
| `06-collision.c` | Collision (`0x017F0C`), attack-vs-hurt, AABB overlap |
| `07-sprites.c` | Sprite list build (`0x01ABC8`) |
| `08-move-record.h` | The 32-byte per-move record — what an attack *is* |
| `09-attack-dispatch.c` | Button press → animation, including **proximity (near/far) normals** |

## The link to the disassembly is checked, not asserted

`docs/dasm/` holds commented listings for the routines these models came from.
Each listing line carries a byte column, which makes it a falsifiable claim
about the ROM rather than a note:

```
0x048612  b26e0130       cmp.w   0x130(a6), d1
```

```bash
python3 tools/verify_dasm.py --check    # every byte column vs the program image
```

A prose cross-reference between pseudocode and disassembly rots silently -- an
address gets typo'd, a listing gets hand-edited, a claim outlives the
instruction it described. This one goes red instead. It also reports which
addresses the pseudocode cites that have **no** committed listing, which is how
you find the parts of the loop that were modelled without ever being read: as
of writing that is 93 of 95, nearly all of them in the scheduler and main-loop
sections inherited from an earlier session.

## Confidence tags

Used throughout, and they mean what they say:

- `[ROM]` — decoded from instructions. Not in doubt.
- `[MEASURED]` — observed live, reproducibly.
- `[ANNOTATION]` — a Ghidra label, unverified.
- `[OPEN]` — not yet decoded, or decoded and still unexplained.
- `[DISPROVED]` — was believed, then tested and killed. **Kept, not deleted** —
  an unrecorded dead end gets rediscovered at full price.

Address comments are **hardware** addresses throughout.

## Where the authority lives

Pseudocode is a reading aid, not a source of truth. When these disagree with
something below, the something below wins:

| thing | owner |
|---|---|
| RAM addresses and field names | `scripts/state/memory-map.lua` |
| Per-move record values | the ROM, via `tools/box_tables_from_rom.py --inventory` |
| Table extents | `tools/box_tables_from_rom.py --bounds` |
| Character move data, consolidated | `docs/character-move-data.md` |
| Working log, derivations, dead ends | `docs/move-record-notes.md` |

## Recent corrections worth knowing before you read

Two things this pseudocode asserted for a long time and got wrong:

1. **`field_0x1C` is not a recovery constant.** Its `20/30/40` ladder matched a
   measured `20/30/38` recovery gap — coincidence, because *seven* fields in the
   record scale with strength. Its only reader (`0x0182B4`) sits behind a gate
   that never opens on an isolated hit. Now `renda_step`, in `08-move-record.h`.

2. **Nothing covered attack dispatch at all**, so proximity normals were absent
   from the model despite being a per-character, per-strength, distance-keyed
   branch that changes which move comes out. Now `09-attack-dispatch.c`.

Both are the same failure: a gap in the loop model is invisible, whereas a wrong
line at least invites contradiction.
