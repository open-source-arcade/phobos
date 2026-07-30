# Character move data: what we have, for all sixteen

The consolidated answer to "what do we know about character X's moves". Every
number here is derivable with no emulator:

```bash
python3 tools/box_tables_from_rom.py --inventory              # all 16
python3 tools/box_tables_from_rom.py --inventory --char Demitri
python3 tools/box_tables_from_rom.py --inventory --json out.json
```

`docs/move-record-notes.md` is the working log with the derivations and the
dead ends. This is the standing reference. Confidence tags follow the repo
convention: `[ROM]` decoded from the image, `[MEASURED]` seen live and
reproducible, `[OPEN]` a known unknown.

---

## 1. What a character's move data IS

Each character has a **numbered list of 32-byte records**, one per attacking
moment: box geometry, damage, and a set of per-move properties. Field names are
in `scripts/state/memory-map.lua` (`MemoryMap.MoveRecord`); the base pointer is
`Player.MOVE_DATA_TABLE` (`player+0x8C`).

```
record = read_long(player + MOVE_DATA_TABLE) + slot * 32
```

`slot` is the current animation frame's own byte at frame`+0x0A`. Slot 0 is the
no-attack-box placeholder and appears on every non-active frame. `[ROM]`

**1315 records across the roster, 180 of them individually named.**

---

## 2. Per-character table extents `[ROM]`

Bounded by an offset-table terminator immediately following each table (first
`u16` is `0x0040`, `0x0080` for Zabel, then strictly ascending). Reading past
the end returns bytes that still look like a valid record, so this bound is
load-bearing rather than cosmetic.

| character | id | table | slots | character | id | table | slots |
|---|---|---|---|---|---|---|---|
| Bulleta | 0x00 | `0x09250A` | 58 | Sasquatch | 0x0A | `0x0A9822` | 86 |
| Demitri | 0x01 | `0x093EF4` | 83 | Hyper Zabel | 0x0B | `0x0ABA74` | 24 |
| Gallon | 0x02 | `0x095FDE` | 72 | Q-Bee | 0x0C | `0x0AC1AE` | 65 |
| Victor | 0x03 | `0x097D28` | 120 | Lei-Lei | 0x0D | `0x0ADA24` | 72 |
| Zabel | 0x04 | `0x09AF2A` | 94 | Lilith | 0x0E | `0x0AED3E` | 118 |
| Morrigan | 0x05 | `0x09F390` | 100 | Jedah | 0x0F | `0x0B1138` | 70 |
| Anakaris | 0x06 | `0x0A17AE` | 69 | | | | |
| Felicia | 0x07 | `0x0A2B70` | 113 | | | | |
| Bishamon | 0x08 | `0x0A67AA` | 104 | | | | |
| Aulbath | 0x09 | `0x0A828C` | 67 | | | | |

Demitri and Morrigan are confirmed against a live player struct; the other 14
are derived by the same rule and unconfirmed against a running game.

---

## 3. Near/far thresholds `[ROM]`

Standing normals have a **near and a far version** — separately authored moves
with different damage, not variations. Decoded mechanism (`0x048612`):

```
move.b 0x102(a6), d0           ; attack strength
move.w <table>(pc, d0.w), d1   ; THRESHOLD[strength]
cmp.w  0x130(a6), d1           ; vs player+0x130, "Distance from Opponent"
bcc    +                       ; within  -> keep the CLOSE slot
addq.w #1, d0                  ; beyond  -> slot+1 = the FAR variant
```

**Far is literally `close_slot + 1`.** Distance (px) beyond which the far
version plays:

| character | punches L/M/H | kicks L/M/H |
|---|---|---|
| Bulleta | 16 / 48 / 48 | 16 / 48 / 48 |
| Demitri | 28 / 32 / 36 | 40 / 52 / 60 |
| Gallon | 36 / 36 / 32 | 36 / 36 / 36 |
| Victor | 32 / 64 / 64 | 32 / 64 / 64 |
| Morrigan | 36 / 36 / 32 | 36 / 36 / 36 |
| Felicia | 36 / 36 / 32 | 36 / 36 / 36 |
| Bishamon | 36 / 36 / 32 | 36 / 36 / 36 |
| Aulbath | 40 / 40 / 40 | 40 / 40 / 40 |
| Sasquatch | 36 / 36 / 32 | 36 / 36 / 36 |
| Q-Bee | 36 / 36 / 32 | 36 / 36 / 36 |
| Lei-Lei | 40 / 40 / 48 | 40 / 40 / 40 |
| Lilith | 36 / 36 / 32 | 36 / 36 / 36 |
| Jedah | 16 / 48 / 48 | 16 / 48 / 48 |

**Validated 3/3** against the only published thresholds in existence — the
Demitri wiki page gives 5MP@32, 5HP@36, 5MK@52, and all three read straight out
of these tables.

### Who does NOT have proximity normals `[ROM]`

**Anakaris, Hyper Zabel and Oboro Bishamon have none at all.** Their standing
normals index the animation directly by strength with no variant slot. Oboro's
block contains **zero** references to `LoadCancelableAttackAnimation` — his
normals are one animation per strength (three slots, not six).

**Zabel is the interesting case.** He has no distance-keyed standing normals,
but he *does* have a proximity check on his **dash attack** — a *fused* site at
`0x0358B2` serving punches and kicks from one comparison, thresholds
**48 / 80 / 80** for both. His standing normals do take a two-slot index, but
key it on `0x103(a6)`, an input-derived field written by `TechHit_3Inputs`, not
on distance. What selects it is `[OPEN]`.

**Lilith is the only character with both systems** — standing thresholds above,
plus a dash site at `0x04D988`.

The seven characters sharing `36/36/32` + `36/36/36` are **genuinely separate**:
14 distinct sites with 14 distinct inlined tables, each in the right character's
block, differing in their surrounding code (Bishamon's is preceded by an
entirely different branch; Q-Bee's by a renda guard). The values repeat because
the 12-byte core is copy-pasted per character, not shared.

### This breaks our measurement presets

`Situation`'s `point_blank_hit` uses spacing **36** — exactly the threshold for
seven characters' light and medium punches. Measurements there sit on the
boundary between two different moves for most of the roster. Per-character
presets driven by this table are the fix; a `far` preset must clear 64.

---

## 4. Annotation coverage — uneven per STRUCTURE, not just per character

The single most expensive mistake in this area: checking one structure,
finding nothing, and concluding the character is undocumented.

| character | named records | named anim blocks | named code labels |
|---|---|---|---|
| Bulleta | 9 | 12 | 34 |
| Demitri | 13 | **111** | 29 |
| Gallon | 0 | *no anim_table at all* | 26 |
| Victor | 1 | 0 | 31 |
| Zabel | 1 | 0 | 28 |
| **Morrigan** | **85** | 0 | 35 |
| Anakaris | 1 | 1 | 42 |
| Felicia | 0 | 0 | 31 |
| Bishamon | 1 | 25 | 40 |
| Aulbath | 0 | 0 | 30 |
| **Sasquatch** | **69** | 0 | 29 |
| Hyper Zabel | 0 | 23 | 3 |
| Q-Bee | 0 | 0 | 21 |
| Lei-Lei | 0 | 0 | 24 |
| Lilith | 0 | 0 | 30 |
| Jedah | 0 | 0 | 26 |
| Oboro Bishamon | *not one of the 16 tables* | — | 33 |

**Demitri and Morrigan are exact mirrors** — he has 111 named animations and
almost no named records; she has 85 named records and no named animations.

### Prefix traps that hid data `[ROM]`

A prefix search on the two-letter character code **misses these**:

- **`SAS_`** — Sasquatch's 69 records. A `SA_` search finds none of them.
- **`HZA_`** — Hyper Zabel's handler labels.
- **`Li_`** — lowercase, Lilith's win-pose table.
- Bulleta's and Demitri's record names are mostly **unprefixed** (`5LP`, `5MP`,
  `LP_Demon_Cradle`).

**Search the topic and the address range, not the prefix.**

### Free move→slot maps

**Morrigan** and **Sasquatch** have effectively complete maps. Sasquatch's is
the more useful of the two: it distinguishes neutral from forward jump
(`8J.*` vs `9J.*`, which Morrigan's `D.*` collapses) and it **names individual
hits of multi-hit moves**.

Every character, plus Oboro, has a `<CODE>_Handle_Special_Attempt` dispatcher
followed by a contiguous run of `_Attempt` entries — a complete special-move
dispatch map for all 17, free.

---

## 5. Multi-hit moves `[ROM]`

Sasquatch's annotations name 21 records as specific hits (`SAS_CloseHP2ndHit`,
`SAS_ES-BigBlow1stHit`/`2ndHit`/`3rdHit`, `SAS_HK-BigTyphoon2nd&4thHit`).

**All 11 of the `2ndHit` records sit in the slot immediately after their base
move.** `SAS_CloseHP` at `0x05` → `SAS_CloseHP2ndHit` at `0x06`, and so on for
all eleven, without exception.

**This corrects an earlier claim of ours.** `move-record-notes.md` Phase 12 said
"a move's slots are NOT contiguous and need not be near each other", generalised
from Bishamon's `2MP` (slots `0x15` and `0x3B`, far apart). Adjacency is the
**norm**; Bishamon's 2MP is an outlier, and why it is remains `[OPEN]`.

**What is not derivable: the hit COUNT.** Two separated active windows are
unambiguously two hits, but one long active window is not unambiguously one —
a sustained box can re-hit under rules that live in code, not in this data.
Do not publish a hit count sourced from frame data alone.

---

## 6. Move classes and slot ordering `[ROM]`

For Demitri the list runs normals, then specials, then supers. **This is not a
rule of the game.** Morrigan's super *Darkness Illusion* sits at slot `0x10`,
between `Close-ST.HK3` and `FAR-ST.HK`, with her normals continuing to `0x1E`.

A structural proxy (`FIELD_16`, `FIELD_1A`, `FIELD_1F` all zero marks a normal)
reliably finds the **first non-normal record**. It does not follow that
everything above it is non-normal. Treat a proxy boundary as a **lower bound**
on where the normals reach.

Where records are named, use the names.

---

## 7. The region past Jedah's table — mapped `[ROM]`

Previously `[OPEN]`. It is **not one structure**, and `0x0B9138` was never a
boundary — it is `Jedah_table + 0x8000`, the scan cap our own tool uses for the
last character.

| range | owner | what |
|---|---|---|
| `0x0B19F8`–`0x0B3220` | Jedah | throw-position block |
| `0x0B3220`–`0x0B3350` | Jedah | attack-sound table |
| `0x0B3350`–`0x0B50FA` | **Oboro Bishamon** | complete alternate box block (directory index `0x18`) |
| `0x0B50FA`–`0x0B7220` | 13 characters | **projectile box blocks** |
| `0x0B7220`–`0x0B8140` | — | velocity/vector tables, not boxes |
| `0x0B8140`– | — | `handicap_dmg_modifier`, `defense_bonus_table` |

### Projectile boxes are per-character, same five-slot shape

`SetProjectileBoxes` (`0x0546A4`) is `loadPlayerBoxes` for objects: identical
body, but keyed on `obj+0x9C` (the owner's `CHAR_ID`) into
`CharDirectories.PROJECTILE_BOXES` (`0x0BDA7A`). Same five slots, same swapped
push/attack order, same 32-byte records.

Verified across all 16. The annotated names land on exact 32-byte boundaries
from the independently derived bases — `MO_SoulFist` is slot 1 off `0x0B5766`,
`SAS_EX-BigTrap` slot 1 off `0x0B6500`, `BU_ST.HK` slot 15 off `0x0B513C`.

**Three characters alias their projectile boxes to their own player attack
table**: Demitri (`0x093EF4`), Zabel (`0x09AF2A`), Hyper Zabel (`0x0ABA74`).

Four blocks are unlabelled in the annotations and are now derived: Q-Bee
`0x0B6760`, Lei-Lei `0x0B6902`, Lilith `0x0B6F60`, Jedah `0x0B70AE`.

**Record counts are NOT established.** The `+0x0A/+0x0B` terminator heuristic
overruns into the next character's block, and unlike the player tables there is
no throw block behind them to act as a hard bound. Do not publish counts.

### So can two attack boxes be live at once?

**Not within one object** — a frame carries one slot id, a record holds one
box. **Yes across objects**: a projectile is a separate object with its own
`+0x8C` table, and collision walks the object bucket running attack-vs-hurt per
object. For Demitri, Zabel and Hyper Zabel that second box is drawn from *the
same table as the player's own moves*.

**How the object gets created is `[OPEN]`.** An earlier reading attributed it to
animation frame `+0x16`; that field is the attack-sound id (see §9), so the
spawn path is undetermined.

## 8. What is still open

- Hit counts need live measurement or the re-hit logic decoded.
- Zabel / Anakaris / Hyper Zabel near/far dispatch.
- Bulleta's second threshold pair.
- Whether the seven identical threshold tables are genuinely per-character.
- Bishamon `2MP`'s non-adjacent second hit.
- Whether two attack boxes can be live on one frame — the structure cannot
  express it, but the projectile region above is where to look.
- Gallon has no `anim_table` annotation; `anim-candidates.lua` found his table
  structurally, so it exists and is merely unregistered.
