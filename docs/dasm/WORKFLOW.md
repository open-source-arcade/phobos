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

Search the true image for the byte signature of the distinctive instruction:

```python
img = bytes(G.dump(0x000000, 0x100000))
sites = [i for i in range(len(img)-4) if img[i:i+4] == bytes([0xB2,0x6E,0x01,0x30])]
```

**Then apply a discriminator, because a signature alone is not evidence.**
`cmp.w 0x130(a6),d1` matches 30 places and **12 are not what you want** — a
camera test in shared engine code, where `A6` is `SYSTEM_BASE`, sitting above a
`jmp (pc,d1.w)` switch whose offset entries read as a perfectly plausible
3-word threshold table. That published a wrong per-character table.

A good discriminator is *structural and unambiguous*: here, "the block ends by
jumping to one of the two animation loaders". Nothing else does.

Two decoding traps that will bite while doing this:

- **Widen your register scan.** Searching only `d1` missed an entire second
  system (Zabel's fused dash dispatch uses `d2`), and reported him as having
  no proximity dispatch at all.
- **The PC-relative brief extension word's displacement is the LOW 8 BITS,
  signed** — not all 16. Reading 16 bits agrees by luck wherever the high byte
  is zero, which was every site checked first, then silently pointed `0x10000`
  past the table on the one fused site.

---

## 5. Attributing code to a character

Use the per-character anchors, which are the only one-per-character code labels:

```
<XX>_Handle_Special_Attempt   -- 16 of them, one per character, plus OB
```

A site belongs to the character whose anchor is the **next one above it**.

**This rule has no lower bound for the first character.** Everything from
`0x000000` up to Bulleta's anchor — all shared engine code — gets attributed to
her unless you also apply a discriminator. That is precisely how the wrong
table got published.

Validate the rule before trusting it: it should place Demitri's dispatch in
Demitri's block, and his thresholds are independently published on the wiki.

---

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
