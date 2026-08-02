# Disassembly workflow (phobos side)

How to go from "I wonder how X works" to a committed, checked listing — using
only this repo, the ROM, and the annotations. **No emulator anywhere in this
document.**

Scope: the static/ROM side. Driving the running game, hooking, and the FBNeo
debugger are a separate workflow and are not covered here.

Every rule below exists because skipping it produced a confident wrong answer
that then had to be retracted — in several cases from a published wiki page.

---

## 0. Read what exists. This is not a formality.

The single most expensive habit in this repo is deriving something that was
already written down. It has happened at least four times, twice in one day.

```bash
# Code labels and comments
python3 - <<'PY'
import json,re
d=json.load(open("/home/nbee/dev/anita/fbneo-rr/annotations/vsavj.json"))
pat=re.compile(r"YOUR TOPIC", re.I)
for k,v in sorted(d.items()):
    if pat.search(v.get("label","")+" "+v.get("comment","")):
        print(k, v["label"], "|", v["comment"][:80])
PY
```

**Search the TOPIC, not the structure you have in mind, and not a prefix.**

- Annotations are keyed by **address**, and coverage differs *per structure*,
  not just per character. Demitri has 111 named animation blocks and almost no
  named records. Morrigan has 85 named **records** and zero animations. Checking
  one and concluding "undocumented" is wrong in both directions.
- Prefix searches miss real data: Sasquatch's 69 records are `SAS_`, not `SA_`;
  Hyper Zabel's handlers are `HZA_`; Lilith has a lowercase `Li_`; Bulleta's
  and Demitri's record names are largely unprefixed (`5LP`, `LP_Demon_Cradle`).
- **Search by address range** against a known table instead. That is what
  `box_tables_from_rom.py --inventory` does, and it is why it found Sasquatch.

Also check the wiki (`~/dev/anita/vsav-knowledge`). Near/far normals were
decoded from scratch here *after* the Demitri page had documented three of the
thresholds in prose for years.

---

### A hedged annotation is a hypothesis, not a finding

If a Ghidra label ends in `?` — `character_attack_sounds?`, `VBlankHandler?` —
someone was guessing. **If your conclusion depends on it, decode the callee.**

This is not hypothetical. In a controlled test of this document, two agents
decoded the same 8-byte record behind animation frame `+0x16`, reaching
`0x0BF41A` (`character_attack_sounds?`). One accepted the label; the other
overrode it as an object-spawn table and built a four-step conclusion on top.

Following the call settles it in two hops: `0x004CE2` → `0x003316` computes a
screen-X delta, clamps it to `[0, 0x17F]` (383 = the CPS2 screen width) and
indexes a byte table that ramps monotonically 9 → 23. Fifteen stereo pan
positions. **It is audio.** The question mark was doing real work.

## 0b. Which SPACE is this number in? Ask before §1.

§1 asks which *image* to read. This asks something prior: whether the number is
an address in that image at all. A value in this project can live in five
places, and the same number is valid in several of them.

| space | range | what it holds |
|---|---|---|
| 68000 **program** | `0x000000`-`0x0FFFFF` | instructions, **decrypted** on CPS2 |
| 68000 **data** | `0x000000`-`0x0FFFFF` | the same addresses, **raw** bytes |
| program ROM, upper | `0x100000`-`0x3FFFFF` | animation records, sprite lists, per-character tables. **No code** |
| work RAM | `0xFF0000`-`0xFFFFFF` | player structs — `0xFF8400` P1, `0xFF8800` P2, and every `+0xNNN` offset |
| **GFX ROM** | not 68000-addressable | tile pixels, reached by TILE NUMBER, never by address |

**Why the code/data split ends at `0x100000`.** CPS2 encryption applies to
instruction fetches, so a byte reads one way as an opcode and another as data —
but only where instructions exist. `[MEASURED]` scanning the low megabyte for
absolute `jsr`/`jmp` targets finds **11,075 below `0x100000` and 11 at or
above**, and all eleven point outside the 4 MB ROM entirely (`0x8B68B3`,
`0xA05A03`), i.e. they are `4e b9` byte pairs occurring inside data, not
branches. So the two views differ **exactly where code lives**, which is a
consequence rather than a rule to memorise.

**GFX ROM is the sharp break, and the one most likely to waste a day.** It is a
separate chip on a separate bus; the 68000 cannot address it. A sprite piece
stores a 16-bit *tile number*, and the on-screen tile is `page + tile#` where
the page comes from the object-table word (`(w1 & 0x6000) << 3`, one of
`0x00000`/`0x10000`/`0x20000`/`0x30000` — see the knowledge base's animation
pipeline page). So `0x2C2C` in a sprite descriptor is **not an address in any
other row of this table**. Handing it to `dump()` returns bytes, and they mean
nothing.

Ask what FETCHED the number, not what it looks like:

```
movea.l (a0,d0.w),a0        address register   -> DATA view      (§1)
move.w  0x6(pc,d0.w),d1     PC-relative        -> CODE view      (§1's exception)
+0x26 within a player base  work RAM           -> not ROM at all
tile# inside a sprite piece GFX ROM            -> needs a page, not a ROM read
```

Every one of these returns plausible bytes for the wrong choice. None errors.

---

## 1. Pick the right image. Getting this wrong returns plausible garbage.

```python
import sys; sys.path.insert(0,'tools')
import ghidra_rom as G
G.dump(a, b)        # TRUE / decrypted image -- INSTRUCTIONS
G.dump_data(a, b)   # DATA view              -- TABLES the game reads
```

Below `0x100000` these are **different bytes entirely** (1,044,428 of 1,048,576
differ). Above `0x100002` they are identical. So:

- Disassembling? `dump()`.
- Reading a table the game indexes? `dump_data()`.
- The per-character box/anim directories (`0x0BCE7A`…`0x0BD97A`) are **data**
  below `0x100000` — the disassembler's view of them is noise.

Neither call errors on the wrong choice. Both return bytes that look fine.

### The exception: the ADDRESSING MODE decides, not the address

"Below `0x100000` → data view" is a good default and it is not the rule. The
rule is which space the 68000 issues the fetch in, and **a PC-relative read goes
to program space**, so it sees the decrypted (code) view even down there.

Both conventions appear inside one routine. In `Set_Player_Roll_Data`
(`0x02986A`) the CPU roll table is read `(pc,Dn)` and the down-time tables are
read `(a0,Dn)`:

| table | mode | correct view | wrong view returns |
|---|---|---|---|
| `random_roll_table` | `(pc,d0.w)` | **code** | `0101…`, noise |
| down-time tables `0x028BE0`… | `(a0,d0.w)` | **data** | noise |

Read both views and let the **domain** decide when unsure: the roll table came
back as `0x01` ×12 and `0xFF` ×4 — exactly the roll-direction domain, and a
75/25 CPU weighting — while the data view was meaningless. The down-time tables
went the other way, 32/32 plausible from `dump_data`.

So: check how the table is addressed before choosing a view. Getting this
backwards returns plausible bytes, never an error.

### Confirmed LIVE, not just offline `[MEASURED]`

`scripts/probes/engine/verify_rom_tables_live.lua` resolves three tables through
the running emulator's `memory.*` and compares them against the offline values.
The result splits exactly along the addressing mode:

| table | how the game reads it | live read |
|---|---|---|
| assigner `0x02385C` | `jmp (pc,d1.w)` | **disagrees** |
| sub-state dispatch `0x0247FE` | `jmp (pc,d1.w)` | **disagrees** |
| `Roll_Handlers 0x0BD47A` | `movea.l (a0,d0.w)` | **agrees** |

A Lua `memory.read*` is a DATA-space read, so it always returns the raw image.
The two PC-relative tables are fetched in program space and see the decrypted
one. **One of three agreeing is the correct answer**, and the probe asserts that
shape rather than "all three agree" — if a PC-relative table ever started
agreeing, decryption or the read path changed underneath us.

The practical consequence for anything reading tables inside the emulator (a
C++ panel, say): it needs `CpsCode` for PC-relative tables and `CpsRom` for
address-register ones. There is no single buffer that is right for both.

---

## 2. Know which address convention you are holding

The annotations are **Ghidra-keyed**. Ghidra's image is shifted against the
hardware above `0x15C000`: `+0x00` below it, `+0x1C` to `0x1CBE00`, `+0xF4`
beyond.

```python
G.true_addr(ghidra_addr)   # -> hardware
G.ghidra_addr(hw_addr)     # -> Ghidra
```

Symptoms of getting it wrong, both silent:

- Reading animation data 28 or 244 bytes short.
- `anim_table_for()` handed a Ghidra address returns **0 entries**, no error.

Anything below `0x15C000` is unaffected, which is exactly why this stays
invisible until you touch a late character. Demitri is below; Bishamon is not.

---

## 3. Disassemble with the tool, not by hand

```bash
python3 tools/m68k_english.py 0x048612 --max-insns 22
```

It resolves symbols, merges the annotations, infers base registers, and prints
plain-English glosses. It also flags when `A6` is the *system* base rather than
a player struct — which is the difference between reading a player field and
reading a camera edge.

**Prefer the instruction over the annotation prose when they disagree.**
`0x008E5E`'s comment says "% 31"; the instruction is `ANDI.W #$001F` — mod 32.
That single assumption cost an afternoon and skewed a measured rate from 0.250
to 0.258.

---

## 4. Finding every site of a pattern

Search the true image for the byte signature of the distinctive instruction,
then **apply a discriminator**, because a signature alone is not evidence.

The discriminator is not a judgement call. Find it mechanically:

1. Take the handful of matches you are *sure* about.
2. Ask what they all end with, or all reach. Usually a `jmp`/`jsr` to a
   specific routine.
3. Require it of every candidate.

Worked example: `cmp.w 0x130(a6),d1` matches 30 places and **12 are not
proximity dispatch** — a camera test in shared engine code where `A6` is
`SYSTEM_BASE`, sitting above a `jmp (pc,d1.w)` switch whose offset entries read
as a plausible 3-word threshold table. All the real ones end by jumping to one
of two animation loaders. Nothing else does. That filter is exact.

Two decoding traps while doing this:

- **Widen the register scan.** Searching only `d1` missed a whole second
  system (Zabel's fused dash dispatch uses `d2`) and reported him as having
  none.
- **The PC-relative brief extension word's displacement is the LOW 8 BITS,
  signed** — not all 16. Reading 16 agrees by luck wherever the high byte is
  zero, which was every site checked first.

## 4b. Jump tables: why a target can have ZERO xrefs

**Ghidra does not understand either of VSAV's dispatch idioms.** This is not a
quirk of our project — it was reported by MBD in 2023 and is the main thing
wrong with the analyzer on CPS2. Budget for it.

The consequence that will bite you: **a jump-table target has no
cross-references at all.** Searching the image for the address finds nothing,
because the tables store *offsets*, not addresses.

That already cost a session here. Looking for what invokes `0x025FBA
RecoverFromHitstun`, a scan of the whole true image below `0x100000` for
`jsr.l` / `jmp.l` / `bsr.w` / `bsr.b` returned **zero** callers and the lead was
written off as a dead end. Nothing was wrong with the scan; the routine is
simply not reached that way.

```
1.  PC-relative offset table          2.  Absolute pointer table
    move.b  (d16,A6),D0                   move.b  0x382(A6),D0   ; CHAR_ID
    move.w  (d8,PC,D0.w),D1               lsl.w   #2,D0
    jmp     (d8,PC,D1.w)                  movea.l #imm32,A0
                                          movea.l (A0,D0.w),A0
                                          jmp     (A0)
```

**There are THREE forms, not two.** The PC-relative dispatch exists as both
`jmp (d8,PC,Xn)` (`0x4EFB`) and `jsr (d8,PC,Xn)` (`0x4EBB`). Scanning only for
`jmp` hides 308 dispatches — including the one that reaches
`RecoverFromHitstun` — and a *calling* dispatch means its table entries are
subroutines that return, not tail-called states.

`tools/jump_tables.py` resolves all of it — `--scan`, `--at`, `--find`,
`--pattern2 --resolve`, and `--selftest` first. **1,721** pattern-1 dispatches
(1,413 `jmp` + 308 `jsr`), **20** pattern-2 sites, **11,651** distinct targets.
Of those targets **6,499 have no annotation entry at all** — code entry points
nothing else in the project knows are code.

**Run `--emit` once, then ask `re_search.py` instead.** It writes
`annotations/vsavj-dispatch.json` (a regenerated sibling, gitignored, the same
shape as `rewrite_annotations_hw.py`'s output) and `re_search.py --addr X`
gains a `dispatch` source answering *who reaches X* — the question Ghidra
structurally cannot answer. Deliberately not a standing Ghidra dependency:
consumers read the JSON and need no ROM, no Ghidra and no disassembler.

Four traps, every one of which produces plausible output rather than an error:

- **The `(d8,PC,Xn)` displacement is the LOW 8 BITS, signed.** Reading 16
  agrees by luck wherever the high byte is zero. The base is the address of
  the **extension word**, not of the opcode. Misreading it turns table
  `0x02245A` into `0x02345A`, which still disassembles.
- **A table ends at the first ODD target.** A 68000 cannot execute there. This
  is a rule, not a heuristic, and it independently reproduces the Status 1
  result: 11 entries, terminating on `0x0225A1`.
- **Pattern-2 tables are DATA below `0x100000`.** Read them with `dump_data()`.
  The instruction view of that region is different bytes entirely.
- **Pattern-2 tables are NOT 16 entries.** They are `0x80` apart = 32
  longwords, and ids `0x10`–`0x1B` resolve to their base character's behaviour —
  but by **two different mechanisms**, and conflating them has produced two
  contradictory writeups of the same table. Dark Gallon (`0x12`) holds Gallon's
  address **outright**. Oboro (`0x18`) holds his **own** address, pointing at a
  **one-instruction thunk** (`0x05348E: jmp 0x041684` for pursuit, `0x053CC0:
  jmp 0x042F2E` for the roll) straight into Bishamon's. So comparing addresses
  says Oboro is independent; following the jump says he aliases Bishamon. Both
  readings are looking at something real, and only "own entry, Bishamon's
  behaviour" is the whole of it. A 16-row read
  truncates exactly at the specials, which is where nearly every generalisation
  in this project has died. Verify the index really is `CHAR_ID` before
  labelling rows with character names; `index_is_char_id()` is the mechanical
  discriminator, and it reports `INDEX UNVERIFIED` rather than guessing.

## 5. Attributing code to a character

Use the per-character anchors — the only one-per-character code labels:

```
<XX>_Handle_Special_Attempt
```

A site belongs to the character whose anchor is the **next one above it**.

**This rule has no lower bound for the first character.** Everything from
`0x000000` up to Bulleta's anchor — all shared engine code — is attributed to
her unless you also apply step 4's discriminator. That is exactly how a wrong
per-character table got published.

Validate the rule before trusting it: it should place Demitri's dispatch in
Demitri's block, and his thresholds are independently published on the wiki.

## 6. Write the listing, with byte columns

Commit to `docs/dasm/<topic>.asm` in this shape:

```
0x048612  b26e0130       cmp.w   0x130(a6), d1     ; vs DISTANCE_TO_OPPONENT
```

The byte column is what makes the file a **falsifiable claim** rather than a
note. Include:

- **What the block IS**, above it, in one paragraph.
- **Why anything surprising is surprising** — a no-op that is a branch target,
  a table that disassembles as `ori.b` because it is data.
- **Negative results.** A block proving something *doesn't* exist (Oboro's
  four-instruction dispatch) is as valuable as one proving it does, and far
  cheaper than someone re-searching for it.
- Confidence tags: `[ROM]` `[MEASURED]` `[ANNOTATION]` `[OPEN]`.

---

## 7. Check it, and make the check fail once

```bash
python3 tools/verify_dasm.py --check
```

Verifies every byte column in `docs/dasm/` against the program image, and
reports which addresses the pseudocode cites with **no** committed listing.

Before trusting it, corrupt one byte of one line and confirm it goes red naming
that address. A check that cannot fail reads exactly like a passing one — this
repo has shipped one of those before.

---

## 8. Name what you found

- **Addresses** → `scripts/state/memory-map.lua`. Confirmed things get real
  names; anything unestablished keeps `FIELD_<offset>` with what *is* known in
  the comment. A confident name on an unconfirmed field is how `+0x1C` spent a
  year mislabelled as a recovery constant.
- **A decoded mechanism** → `docs/game-loop/*.c` as pseudocode, pointing at the
  listing.
- **A fact about the game** → the wiki as well, per `CLAUDE.md`. Commit freely
  there; **do not push without asking.**
- **Dead ends and negative results** → write them down too. An unrecorded dead
  end is rediscovered at full price.

---

## Two behaviours that mattered more than any rule here

This document was tested: two agents, same task, one given it and one denied
it. Both were byte-accurate; both scored full marks on a pre-registered oracle.
**The agent WITH the document made the more consequential error.**

What separated them was not knowledge, it was restraint — and neither behaviour
was in the doc until now:

1. **Refuse to publish what you cannot bound.** The control declined to give
   projectile record counts at all, because the terminator heuristic overruns
   into the next block and nothing bounds those tables from behind. A count with
   a caveat still gets quoted without the caveat.
2. **Grade your own corroboration.** It ran a structural cross-check, measured
   it against a control, found 8,384/8,445 versus 8,307/8,445 — and reported it
   as *too weak to be evidence, read the code instead*. That is the honest call,
   and it is the opposite of what a plausible number invites.

## The recurring failure, stated once

Nearly every retraction in `docs/move-record-notes.md` is the same shape:

> **One character's arrangement, published as a property of the game.**

The `+0x1E` "ES marker" (absent in 12 of 16 characters). The class ordering
(broken by Morrigan's super sitting among her normals). Multi-hit slot
adjacency (generalised from Bishamon before Sasquatch's named records showed
the opposite). Each survived because it fit the sample, and each died to a
second independent source.

**Find the second source before generalising.** In every one of those cases it
already existed and cost nothing to check.
