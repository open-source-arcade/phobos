# VSAV's per-frame game loop, from the disassembly

An ordered walkthrough of one frame, decoded from instructions. Companion to
`frame-order-measured.md`, which records what was *observed* running; this
records what the ROM *says* runs. Where they disagreed, the disassembly won
and three of that document's open questions are closed at the bottom.

**Every claim is marked.**

- `[ROM]` — decoded from instructions in the program image. Not in doubt.
- `[ANNOTATION]` — rests on a Ghidra label or comment and has *not* been
  verified against instructions. Treat as a hypothesis.
- `[MEASURED]` — observed live, from `frame-order-measured.md`.
- `[OPEN]` — a question, not an answer.
- `[RESOLVED]` — was `[OPEN]`, now answered; the entry says how and where.

Addresses are **hardware** addresses. In everything below they are also Ghidra
addresses, because the whole game loop lives under `0x15C000` where the
Ghidra image's drift is `+0` (see `tools/ghidra_rom.py`). Annotation lookups
still need `ghidra_addr()` in general.

---

## 0. Read this before you dump a byte

The mbdcps2 decryption of `vsavj` is the **opcode view**, not the ROM. CPS2
encrypts only `0x000000..0x100000`, and the 68000 sees two different images
there: instruction and PC-relative fetches read the *decrypted* bytes, data
reads read the *raw* bytes. Below `0x100000` the two disagree in 1,044,428 of
1,048,576 bytes. Above `0x100000` they agree (2 bytes differ in the whole
3 MB), which is why every animation-table result this repo has built so far
was unaffected — they all live at `0x112C2C` and above. `[ROM]`

Proof, and the rule it gives you: `[ROM]`

| address | decrypted | raw | what it is |
|---|---|---|---|
| `0x000004` | `0x00000926` | `0x2CE87A67` | reset PC → `main`, correct decrypted |
| `0x00008C` | `0x555255FC` | `0x00001422` | TRAP #3 vector → `_TRAP_3_INSTRUCTION_VECTOR`, correct **raw** |
| `0x008E6C` | `0x00000000` | `0x3E1FB64E` | frameskip pattern 0, read PC-relative → decrypted |
| `0x0BD0FA` | `0xA66382E7` | `0x0002FA08` | per-character table, read `(A0,D0.W)` → **raw** |

So: **decrypted for code and for PC-relative tables; raw for anything reached
through an address register.** The Ghidra program image is a *hybrid* — it
matches the decrypted image in code regions and the raw image in data regions
(46,290 of `0..0x60000` differ from decrypted, 346,153 from raw), which is
what "hand-assembled artifact" means and is why it is right in both places.

`[OPEN]` `ghidra_rom.dump()` returns whichever flat image is cached as
`program-image-true.bin`. If that file is an mbdcps2 *decryption*, every
data-table read below `0x100000` through it is garbage that will look like
plausible bytes. Nothing in the repo currently reads there, but the tool has
no way to warn you.

---

## 1. The frame is a task in a cooperative kernel `[ROM]`

VSAV is not a `while(1)` around a vblank poll. It runs a small multitasking
kernel with **16 task control blocks at `0xFF025C`, stride `0x20`**, current
task pointer at `0xFF0460`, and TRAPs as the system-call interface. The
scheduler tail is at `0x0011FA`.

```
001422  _TRAP_3_INSTRUCTION_VECTOR      (vector 35, from RAW 0x00008C)
001422  MOVEA.L 0xFF0460,A0             ; current TCB
001426  MOVE.W  #$100,D1
00142A  TST.B   D0
00142C  BNE     $1432
00142E  MOVE.W  #$200,D1
001432  OR.W    D1,D0
001434  MOVE.W  D0,(A0)                 ; TCB state = sleeping|reason
001436  MOVE    USP,A1
001438  MOVE.L  A1,$8(A0)               ; save USP
00143C  MOVE.W  (A7)+,$2(A0)            ; save SR
001440  MOVE.L  (A7)+,$4(A0)            ; save PC
001444  BRA     $11FA                   ; -> scheduler
```

`0x001416` is the userland wrapper: `MOVEM.L D0-D7/A0-A6,-(A7); TRAP #3;
MOVEM.L (A7)+; RTS`. **Calling `0x1416` is "sleep until woken".**

Interrupt vectors, read from the **raw** image: `[ROM]`

| vector | address | handler | role |
|---|---|---|---|
| 26 (IRQ2) | `0x000068` | `0x00122C` → `0x00127C` | vblank: commit registers, read pads, tick counters |
| 28 (IRQ4) | `0x000070` | `0x001248` → `0x001372` | mid-screen raster split only (two writes) |
| 30 (IRQ6) | `0x000078` | `0x00125C` | runs both of the above |

IRQ4 is four instructions long — it writes `0x804166` and `0x804112` and
returns. **All per-frame housekeeping is IRQ2.** `[ROM]`

There is more than one top-level loop of the same shape (`0x004E82`,
`0x005050`, `0x008E0C`), each dispatching on `0xFF8000` and ending in a
TRAP #3 yield. `MainGameLoop` at `0x008E0C` is the gameplay one: it is the
only one that runs the frameskip machinery, and `0x8E6A` is already
established as firing once per logic tick in a live match. `[ROM]`+`[MEASURED]`

---

## 2. The spine: `MainGameLoop` at `0x008E0C` `[ROM]`

Decoded byte for byte. This is the whole loop; there is nothing else in it.

```
008E0C  ST.B    $84(A5)          0xFF8084 = FF   "frame-skip possible"
008E10  ADDQ.B  #1,$81(A5)       0xFF8081++      logic tick counter
008E14  BSR.B   $8E32            frameskip decision           (§3)
008E16  JSR     $14E52.L         BufferInput                  (§4)
008E1C  JSR     $91564.L         one object at 0xFF8180       (§5)
008E22  BSR.W   $8F3C            game-mode dispatch           (§6)
008E26  JSR     $14B2.L          credit/coin flags            (§5)
008E2C  BSR.W   $8EB2            frame gate + raw pad read    (§7)
008E30  BRA.B   $8E0C
```

`A5 = 0xFF8000` throughout the game; every `$xxx(A5)` below is
`0xFF8000 + xxx`.

Note what is **not** here: no rendering, no animation pass, no collision pass.
All of that is inside step `0x8E22`.

---

## 3. `0x008E14` — the frameskip decision `[ROM]`

```
008E32  CLR.B  $134(A5)         0xFF8134 = 0   "previous tick was skipped"
008E36  TST.B  $118(A5)         0xFF8118       "skip now", set LAST tick
008E3A  BEQ    $8E46
008E3C  ST.B   $134(A5)         yes -> record it
008E40  CLR.B  $118(A5)         consume it
008E44  BRA    $8E6A            and do NOT decide again this tick
008E46  TST.B  $12D(A5)         determine_if_frameskip: in active battle?
008E4A  BEQ    $8E6A
008E4C  MOVE.B $116(A5),D0      game_speed
008E50  ANDI.W #$F,D0
008E54  LSL.W  #2,D0
008E56  MOVE.L $8E6C(PC,D0.W),D0    16-longword pattern table
008E5A  MOVE.B $81(A5),D1       logic tick counter
008E5E  ANDI.W #$1F,D1          mod 32
008E62  BTST   D1,D0
008E64  BEQ    $8E6A
008E66  ST.B   $118(A5)         0xFF8118 = FF   skip THIS tick
008E6A  RTS
```

This confirms `frameskip-and-hitboxes.md` §1 exactly, and adds the phase: the
flag is set early in tick *N* and **tick *N* is the one that is skipped** —
it builds no sprite list (§9) and does not wait for vblank (§7). Tick *N+1*
converts the flag into `0xFF8134` and does not re-decide. `[ROM]`

`0xFF8118` is read in only **six** places in the image: `0x8E36`, `0x8EB8`,
`0x154CC`, `0x1ABC8`, `0x06282A`, `0x0825B8`. `[ROM]`

---

## 4. Where input is read, and how far ahead `[ROM]`

**The pads are read in the vblank ISR, not in the loop.** `Get_CPS2_Inputs`
(`0x001528`) has exactly one caller: `0x0012F8`, inside the IRQ2 handler.

```
0012F8  JSR $1528.L      Get_CPS2_Inputs
        ...
001340  ADDQ.B #1,$80(A5)    0xFF8080++    video frame counter
001348  CLR.B  $84(A5)       0xFF8084 = 0  clears MainGameLoop's flag
00134C  CLR.B  $95(A5)       0xFF8095 = 0  clears "sprite list already built"
```

`Get_CPS2_Inputs` reads the CPS2 I/O ports and lands the results in RAM: `[ROM]`

| port | RAM | contents |
|---|---|---|
| `0x804001` / `0x804011` | `0xFF8058` (buttons), `0xFF8059` (directions) | P1 |
| `0x804000` / `0x804011` | `0xFF805C`, `0xFF805D` | P2 |
| — | `0xFF805A`, `0xFF805E` | previous tick's copy, shifted at `0x15A2` |
| `0x804020` | `0xFF8060..63` | coin/start, a 4-deep shift register |
| `0x804021` | `0xFF8064..67` | ditto |
| `0x804010` | `0xFF7424`/`0xFF7425` | service, current + previous |

The loop's own step is `BufferInput` (`0x014E52`), five instructions: `[ROM]`

```
014E52  MOVE.W $794(A5),$796(A5)     P1 last frame  -> P1 previous
014E58  MOVE.W $B94(A5),$B96(A5)     P2
014E5E..  pack 0xFF8058 / 0xFF805C / 0xFF8060 into words
014E6C  MOVE.W D1,$794(A5)           0xFF8794 = P1 this tick
014E7A  MOVE.W D2,$B94(A5)           0xFF8B94 = P2 this tick
```

`0xFF8794` is `player1 + 0x394`, and the per-player update reads it directly
(§8). So the path is:

```
vblank ISR (0x12F8)            port  -> 0xFF8058
MainGameLoop step 2 (0x8E16)   0xFF8058 -> 0xFF8794  (= P1+0x394)
player update (0x022114)       P1+0x394 -> P1+0x12A / P1+0x122
edge detect (0x02218E)         -> P1+0x126 pressed, P1+0x128 released
move ladder (0x027B6C)         reads the history buffer
```

**Latency from port read to move recognition is well under one frame** —
same tick, a few thousand cycles later. Latency from port read to pixels is
one frame minimum: the sprite list assembled at the end of tick *N* is what
the CPS2 scans out during frame *N+1*.

---

## 5. The two small spine steps

`0x091564` `[ROM]` — a single-slot object driver on `0xFF8180`:
`TST.B (A6)`, then `MOVE.B $2(A6),D0`, `×4`, `MOVEA.L $91582(PC,D0.W),A0`,
`JMP (A0)`. Three valid handlers (`0x91582`..`0x9158D` decode as
`0x9158E`, `0x9169A`, `0x917FE`; the rest of the table is code). `[OPEN]`
what this object is.

`0x0014B2` `[ROM]` — reads `0xFF8076 + 0xFF8073` (credits), sets bits 4 and 5
of `0xFF806B` when the total is ≤ 9. Coin/credit display state, not gameplay.

---

## 6. `0x008E22` — game-mode dispatch to the in-match tick `[ROM]`

Four nested PC-relative word-table switches. Each is
`MOVE.W <state>,D0 / MOVE.W base(PC,D0.W),D1 / JMP base(PC,D1.W)`, the table
sits immediately after the JMP, and the state is used as a **byte** offset —
so state value 4 is case index 2.

```
008F3C  switch on 0xFF8000   table 0x8F48, 2 entries
          state 2  -> 0x0090BA
0090BA  switch on 0xFF8004   table 0x90C6, 8 entries
          state 4  -> 0x009156   (case 2)
009156  switch on 0xFF8008   table 0x9162, 6 entries
          state 4  -> 0x0093CE   (case 2)
0093CE  MOVE.W $C(A5),D0 / JSR 0x93C0(PC,D1.W)   sub-state on 0xFF800C
0093DA  ... falls through into the in-match tick body
```

`0x0093DA` has a **second** entry point: `0x005B64` (`case_1` of the switch at
`0x005A4E`, on `0xFF8008`) does round-timer countdown and then
`JMP $93DA.L`. That chain hangs off the *other* top-level loop (`0x005050`),
not off `MainGameLoop`. `[ROM]` `[OPEN]` which of the two is live during
which phase of a match; the frameskip evidence says `MainGameLoop` is live
during gameplay, so `0x93CE` is presumed the normal path.

### The in-match tick body, `0x0093DA` `[ROM]`

This is the ordered list you came for. Decoded, in order:

```
0093DA  TST.B  $10F(A5)         if set, RTS -- nothing runs
0093E2..93FE  compute 0xFF8137  "this tick is frozen" (hit-stop, below)
009402  TST.B  $134(A5)         previous tick skipped?
009408  ADDQ.B #1,$B4(A5)         no -> 0xFF80B4++ drawn-frame counter
00940C  JSR $D254.L        1  round / HUD / timer bookkeeping
009412  JSR $5D816.L       2  object list 0xFFB400, 8 x 0x80
009418  JSR $2207E.L       3  ** PLAYERS **                     (§8)
00941E  JSR $29BDA.L       4  per-player history ring buffer
009424..942C   0xFF8133 = P1+0x111 | P2+0x111   ("Dark Force")
009430  JSR $1DA3C.L       5  ?_ManageStage&Camera, screen shake
009436  JSR $54458.L       6  update_projectiles, 0xFF9400, 32 x 0x100
00943C  JSR $5E52A.L       7  object list 0xFFB800, 32 x 0x80
009442  JSR $88FE8.L       8  object list 0xFFE800, 6 x 0x200
009448..9450   if 0xFF8124 and 0xFF8133 are both clear:
009452  JSR $7D240.L       9  object list 0xFFC800, 24 x 0x80
009458  JSR $84738.L      10  object list 0xFFE400, 16 x 0x40
00945E  JSR $80A80.L      11  object list 0xFFD400, 32 x 0x80
009464  JSR $17F0C.L      12  ** COLLISION **                   (§9)
00946A  JMP $1ABC8.L      13  ** SPRITE LIST -> object RAM **   (§10)
```

Steps 2 and 6–11 are the *same* driver copy-pasted with different arguments:
`LEA base(A5),A6` / `MOVE.B #count,0xFF80B5` / `TST.B (A6)` /
`MOVE.B $2(A6),D0` / `×4` / `MOVEA.L table(PC,D0.W),A0` / `JSR (A0)` /
`LEA stride(A6),A6` / decrement and loop. The object heap is contiguous: `[ROM]`

| base | slots | stride | driver |
|---|---|---|---|
| `0xFF9400` | 32 | `0x100` | `0x54458` `update_projectiles` |
| `0xFFB400` | 8 | `0x80` | `0x5D816` |
| `0xFFB800` | 32 | `0x80` | `0x5E52A` `UpdateGraphicsBankGraphics?` `[ANNOTATION]` |
| `0xFFC800` | 24 | `0x80` | `0x7D240` |
| `0xFFD400` | 32 | `0x80` | `0x80A80` |
| `0xFFE400` | 16 | `0x40` | `0x84738` (early-outs on `0xFF8134`) |
| `0xFFE800` | 6 | `0x200` | `0x88FE8` |

### Hit-stop is decoded here `[ROM]`

```
0093E2  MOVEQ  #0,D0
0093E4  TST.B  $11C(A5)          freeze counter
0093E8  BEQ    $93FE             not frozen -> D0 = 0
0093EA  MOVEQ  #1,D0
0093EC  SUBQ.B #1,$11D(A5)       freeze sub-timer
0093F0  BNE    $93FE             still counting -> D0 stays 1
0093F2  SUBQ.B #1,$11C(A5)
0093F6  MOVE.B $11E(A5),$11D(A5) reload sub-timer from period
0093FC  MOVEQ  #0,D0             this tick runs
0093FE  MOVE.B D0,$137(A5)       0xFF8137
```

`0xFF8137` gates **step 3 (players)** at `0x02207E` and **step 12
(collision)** at `0x017F0C` — both `TST.B $137(A5); BNE <rts>` as their first
instruction. Every other step in the list runs regardless. So a super-freeze
is not a freeze: it runs player logic and collision on one tick in every
`0xFF811E`, while the stage, projectiles and effects keep ticking at full
rate. `[ROM]` (20 sites read `0xFF8137`; the rest are individual move
handlers.)

---

## 7. `0x008E2C` — the frame gate, which is not a renderer `[ROM]`

The label `DrawFrame_Rendering` is wrong. `0x008EB2` renders nothing.

```
008EB2  TST.B $84(A5)      0xFF8084 -- still set => vblank has NOT happened yet
008EB6  BEQ   $8ECC        already cleared => we are late, do not wait
008EB8  TST.B $118(A5)     this tick is a skip?
008EBC  BNE   $8ECC        => do not wait
008EBE  JSR   $2A9C.L      per-displayed-frame counter, below
008EC4  MOVEQ #1,D0
008EC6  JMP   $1416.L      TRAP #3: sleep until vblank; tail call, so the
                           wake returns straight to MainGameLoop
008ECC  <label eeprom_read -- also wrong>
008ECC..8F3A   read 0x804020 / 0x804011 / 0x804001 / 0x804000 directly and
               write 0xFF8058/59/5A/5C/5D/5E/60
008F3A  RTS
```

Two things fall out. `[ROM]`

1. **This is where the frame's wall-clock pacing happens.** One iteration of
   `MainGameLoop` per vblank, except on a skipped tick, where it does not
   wait and immediately runs another tick inside the same video frame.
2. **The fall-through at `0x8ECC` is a second, duplicate pad reader**, used
   only on the paths that do *not* wait — the skipped tick and the
   running-late tick. It is `Get_CPS2_Inputs` minus the watchdog and the
   `0x804021`/`0x804030` reads, and crucially it re-shifts
   `0xFF8058 -> 0xFF805A`, so the extra tick gets its own current/previous
   pair and edge detection still works on it. This is why
   `Get_CPS2_Inputs` measures at exactly **1.00 per drawn frame** rather than
   per tick.

`0x002A9C` `[ROM]`: gated on `0xFF8086`; increments a 32-bit value held in
triplicate at `0x661030`, `0x662030`, `0x663030` via `MOVEP.L`, then calls
`0x002718`, which clamps all three to `0x127A3980`. Byte-wide peripheral,
triple-redundant, clamped, incremented once per *displayed* frame.
`[OPEN]` what it is — a play-time/RTC counter in battery-backed cart RAM is
the obvious guess and is *not* verified.

---

## 8. Step 3 — the player update, and where moves are checked `[ROM]`

```
02207E  TST.B $137(A5) / BNE rts                 hit-stop gate
022086  BSR $22268                               clear stale opponent pointers
02209A  JSR $14E8A.L  Get_Next_RNG
0220A0  BTST #0,D0
0220A4  BNE $220CC                               ** RNG parity picks the order **
0220A6  LEA $400(A5),A6  / BSR $22114            P1 first
0220B4  LEA $800(A5),A6  / BSR $22114            then P2
0220C2  BSR $2228E                               who is in front (0xFF8127)
0220C6  JMP $1926A.L     PushboxCollision
```

**Which player updates first is decided by a coin flip every tick.** `[ROM]`

`0x022114`, per player (`A6` = `0xFF8400` or `0xFF8800`):

```
022114  MOVE.W $122(A6),$124(A6)   held buttons -> previous
02211A  MOVE.W $394(A6),$122(A6)   <- BufferInput's word
022120  MOVE.W $12A(A6),$12C(A6)
022126  MOVE.W $394(A6),$12A(A6)
02212C  BSR $22140    opponent pointer -> +0x32, player index -> +0x108
022130  BSR $22160    which side am I on -> +0x120
022134  BSR $2218E    edge detect: +0x126 pressed, +0x128 released,
                      +0x1AC/+0x1AE mirrored; when facing left the low two
                      attack bits are remapped through the 4-byte table
                      at 0x221C8 (00 02 01 03), i.e. swapped
022138  BSR $22218    distance to opponent -> +0x130
02213C  BRA $222AC
0222AC  MOVE.B $4(A6),D0 / JSR 0x222C0(PC,D1.W)    switch on player+0x04
0222BA  JMP $2A7C8.L
```

`player+0x04` state 2 → `0x02239E`, the normal in-match player body:

```
02239E  character-specific hook (id 0x0A only)
0223AC  TST.B $3B4(A6)                        human vs CPU
0223B4  BSR.W $27B6C   ** HandleSpecialAttempt **
0223DC  BSR.W $27ACC   Pursuit / chain-cancel eligibility
0223E0  BSR.W $275CE   DetermineTechHitSuccess
0223EC  JSR $29F12.L   INPUT_66_Check  -> +0x113 forward-dash flag
0223F8  JSR $29F1C.L   INPUT_44_Check  -> +0x114 back-dash flag
022420  BSR.W $2246E
02244C  MOVE.B $5(A6),D0 / JMP 0x2245A(PC,D1.W)   switch on "Status 1",
                                                  11 cases Status1_0..Status1_12
```

### The 48 motion recognisers are polled from a per-character ladder `[ROM]`

`0x029DC2..0x029F42`, 48 entries, 8 bytes apart. Each is a trampoline:

```
029DCA  LEA $2A616(PC),A3       <INPUT_236+P_Check>   ; the pattern descriptor
029DCE  BRA.W $29F4A            <CheckArcInput>       ; the shared matcher
```

Shared matchers: `0x29F4A CheckArcInput`, `0x2A030 Check2SpecialInput`,
`0x2A0C8 CheckCommandEXInput`, `0x2A1B4 Check360720Input`,
`0x2A2EA Check4628Input`, `0x2A42E CheckMashInput`, `0x2A4C8 Check6644Input`.

`HandleSpecialAttempt` at `0x027B6C` is the single entry: `[ROM]`

```
027B6C  MOVE.B $382(A6),D0      character id
027B70  EXT.W  D0
027B72  LSL.W  #2,D0
027B74  MOVEA.L #$000BD57A,A0   per-character table, 4 bytes per character
027B7A  MOVEA.L (A0,D0.W),A0
027B7E  JMP (A0)
```

and the thing it jumps to is **straight-line code**, not a table: `[ROM]`

```
02DF84  LEA   $330(A6),A4                 ; charge/state slot for this move
02DF88  JSR   $29E2A.L  INPUT_4123+K_Check
02DF8E  BNE   <take the move>
02DF92  LEA   $348(A6),A4
02DF96  JSR   $29E22.L  INPUT_4123+P_Check
02DF9C  BNE   ...
02DFA0  LEA   $338(A6),A4
02DFA4  JSR   $29E32.L  INPUT_6324+P_Check
        ... 12 more, then INPUT_2+KK_Check and INPUT_Taunts_Check, then RTS
```

So the answer to "one dispatch site or many" is **neither**: one dispatch
site per player per tick, feeding a hand-written ladder that calls
*every* recogniser its character owns, in a fixed order, until one returns
true. Character 0's ladder invokes 12 of the 48, in this order: `4123+K`, `4123+P`,
`6324+P`, `6324+K`, `214+P`, `623+K`, `623+P`, `Charge46+P`, `Charge46+K`,
`Charge28+P`, `2+KK`, `Taunts`. Across the image, the 48
stubs are referenced 145 times, clustering into about sixteen address ranges
(`0x2DF8A`, `0x2FF4A`, `0x31D00`, `0x344xx`, `0x368xx`, `0x397xx`, `0x3B8xx`,
`0x3F1xx`, `0x417xx`, `0x44Axx`, `0x46Cxx`, `0x4920x`, `0x4B3xx`, `0x4DCxx`,
`0x50Bxx`, `0x535xx`) — one per character. `[ROM]`

That is exactly the shape the measurement saw: `0.51 fires per handler per
tick` is what you get when a handler sits in some characters' ladders and not
others, evaluated twice a tick, with the ladder short-circuiting on a match.
**"The last handler to fire before the animation changed" is ladder order and
nothing else.** `[ROM]` confirming `[MEASURED]`

### Where the animation advances `[ROM]`

There is **no global animation pass**. Two primitives with identical bodies:

```
027F70  Animate_Frame          SUBQ.B #1,$20(A6)   ; animation timer
027F74  BNE rts
027F76  MOVEA.L $1C(A6),A0     ; animation pointer
027F7A  MOVE.B $1(A0),D0       ; step flags
        ... advance A0 by 0x18, or follow the longword at $18(A0) to loop,
            or set +0x21 "animation initiation" ...
        -> 0x27EE8

015030  ReduceAnimationTimer   identical, step 0x08 / $8(A0)
01509C  (third variant)        identical, step 0x10 / $10(A0)
015084  LoadAnimationById      D0 &= 0xFF; D0 *= 2; A0 += (A0+D0)   -- falls
                               THROUGH into:
015092  SetPlayerAnimation     MOVE.L A0,$1C(A6); MOVE.L (A0),$20(A6)
```

Call-site distribution, from a whole-image scan for `4E B9` + target: `[ROM]`

| primitive | sites | all located in |
|---|---|---|
| `Animate_Frame` `0x27F70` | 1313 | `0x02xxxx`–`0x05xxxx` — player/character move code |
| `ReduceAnimationTimer` `0x15030` | 507 | `0x05xxxx`–`0x08xxxx` — projectile/effect/stage code |

Both are invoked from inside an object's own state handler. So the animation
advances **during step 3 for players and during steps 6–11 for everything
else** — i.e. before collision and before the sprite list is built, which is
what `frame-order-measured.md` observed and now has a mechanism.

---

## 9. Step 12 — collision, at `0x017F0C` `[ROM]`

```
017F0C  TST.B $137(A5) / BNE rts        hit-stop gate
017F12  JSR   $1A728.L                  pairwise pass over the object bucket
017F18  BSR.W $193B8                    every object's attack vs P1/P2
017F1C  BSR.W $17F22                    the explicit player/partner pairs
```

`0x01A728` — O(n²) over the bucket list at `0xFF7982` (count `0xFF79C5`),
skipping same-team pairs (`+0x70`), testing **`+0x94` id `<<3` against the
`+0x80` table on both sides** — vulnerability box against vulnerability box,
not attack against hurt. On overlap it dispatches through `0x1A790`. `[ROM]`

`0x0193B8` walks the same list backwards and, per object, calls `0x18054`
against P1 (`0xFF8400`) and P2 (`0xFF8800`). `0x017F22` calls `0x17FF4` for
the fixed slot pairs `0xFF8400/0xFF8800/0xFF8C00/0xFF9000`, gated on bits in
`+0x508` / `+0x908`. Both converge on the same body, which is where the real
attack-vs-hurt test lives: `[ROM]`

```
0180A6  MOVE.B  $A(A0),D0      A0 = attacker's animation pointer (+0x1C);
0180AA  BEQ     no-attack      attack box id at anim+0x0A
0180AE  LSL.W   #5,D0          << 5
0180B0  MOVEA.L $8C(A6),A3     attack box table at attacker+0x8C
0180B4  LEA     (A3,D0.W),A3

018104  MOVEA.L $68(A1),A2     defender's box-id record (from its animation)
018108  MOVE.L  (A2),0xFF343E  four hurt-box ids at once
018110  MOVE.B  0xFF343E,D0 / LSL.W #3 / MOVEA.L $80(A1),A2 / LEA (A2,D0.W)
018124  BSR.W   $19172         -> if overlap, ORs bit 1 into 0xFF3470
018166  ...     0xFF343F, table $84(A1)                  bit 2
0181BC  ...     0xFF3440, table $88(A1)                  bit 4
```

**This is a byte-exact confirmation of the pointer chain in
`scripts/state/cps2-hitboxes.lua`**: attack box = `player+0x8C` table +
`(anim[+0x0A] << 5)`; vulnerability boxes = `player+0x80/0x84/0x88` tables +
`(id << 3)`. It also explains where `player+0x94..0x97` come from —
`UniqueGetHitAnimations` at `0x027FE4` writes `MOVE.L A0,$68(A4)` and
`MOVE.L (A0),$94(A4)`, so `+0x94..0x97` is a *cached copy* of the four ids the
animation carries, and `+0x68` is the live pointer. `[ROM]`

`Attack_Did_Hit_Opponent_Hurtbox` (`0x019172`) is a **pure AABB overlap
primitive**, not an event: `[ROM]`

```
019172  MOVE.W (A3),D0         attacker box centre x   (negate if A6 faces left)
01917E  MOVE.W (A2),D1         defender box centre x   (negate if A1 faces left)
01918A  add each object's world x (+0x10)
019192  stash both to 0xFF344A / 0xFF344E
01919A  D1 = |x1 - x2|
0191A2  D0 = rad_x(A3) + rad_x(A2)
0191AC  BHI  -> miss           <-- caller tests with BHI/BLS
0191B6  same on y, +0x14 and +0x02/+0x06
0191E0  RTS                    condition codes carry the answer
```

Boxes are centre + radius, all signed words, which matches the existing doc.
The world-space centres it leaves at `0xFF344A/4C/4E/50` are a ready-made
read for a hitbox viewer.

### Correction to `frame-order-measured.md`

Hooking the **entry** of `0x019172` does not mean a hit landed. Entry is
reached whenever an attack box is live *and* the defender has a nonzero
hurt-box id — a candidate test. `18 firings in 240 frames` while one player
idled and the other held LP at range is the count of *active attack frames*,
not of hits: no hit could have landed in that capture. To detect a hit, hook
the fall-through at `0x018128` (BHI **not** taken) or watch `0xFF3470`. `[ROM]`

**Position in the frame:** collision is step 12 of 13, *after* every object
has moved and advanced its animation, and immediately *before* the sprite
list is built. So a hit detected on tick *N* is reacted to on tick *N+1*.
`[ROM]`

---

## 10. Step 13 — the sprite list, at `0x01ABC8` `[ROM]`

```
01ABC8  TST.B $118(A5)     skip flag  -> BNE 0x1AC60, build nothing
01ABD0  TST.B $95(A5)      already built this video frame? -> BNE 0x1AC60
01ABE0  LEA   $708000.L,A2        ** CPS2 object RAM **
01ABE6  MOVEM.L D0-D3,(A2)        zero the first 32 bytes
01ABF4  MOVE.W #$380,D7           sprite budget
01ABF8  MOVE.W D7,$11A(A5)
01ABFC..1AC48   20 x BSR -- one per priority bucket, in draw order
01AC4C  SUB.W D7,$11A(A5)         0xFF811A = sprites actually emitted
01AC50  MOVE.L #$8000,(A2)+       terminator
01AC56  EORI.B #1,$94(A5)         flip the object-RAM bank
01AC5C  ST.B  $95(A5)             mark built (ISR clears it at 0x134C)
01AC60  JMP   $16D2C.L            reset the bucket list pointers
```

Each of the 20 `BSR`s drains one bucket, e.g.

```
01AD42  MOVE.B $79D3(A5),D6       count
01AD4C  MOVEA.L $79BA(A5),A3      list head
01AD50  MOVEA.W (A3)+,A6
01AD52  BSR.W $1B7E8              emit this object's sprites into (A2)
```

The buckets live at `0xFF310E` upward, `0x40` apart. `0x016D2C` rewrites
**seventeen** head pointers (`0xFF7982..0xFF79BA`, plus one at `0xFF34FE`)
back to their bases and zeroes **fifteen** counts (`0xFF79C5..0xFF79D3`) --
that is the per-tick reset.
So objects *append themselves* to a priority bucket during their update
(steps 3–11), and step 13 walks the buckets into object RAM. `[ROM]`

**Nothing is drawn on a skipped tick** — the object RAM keeps the previous
tick's contents and the same bank is scanned out again. This is the ROM-level
statement of the consequence `frameskip-and-hitboxes.md` §2 measured. `[ROM]`

---

## 11. The frame, in one list

```
   vblank (IRQ2, 0x00127C)
     commit scroll/priority registers to 0x8041xx
     Get_CPS2_Inputs  0x001528   ports -> 0xFF8058 / 0xFF805C
     0xFF8080++ ; 0xFF8084 = 0 ; 0xFF8095 = 0
     -> wakes MainGameLoop out of its TRAP #3

   MainGameLoop 0x008E0C
     0xFF8084 = FF ; 0xFF8081++
  1  frameskip decision                 0x008E32 / 0x008E46
  2  BufferInput                        0x014E52   0xFF8058 -> 0xFF8794
  3  single object at 0xFF8180          0x091564
  4  mode dispatch                      0x008F3C -> 0x0090BA -> 0x009156
                                                 -> 0x0093CE -> 0x0093DA
        a  hit-stop flag 0xFF8137
        b  round/HUD                    0x00D254
        c  objects 0xFFB400             0x05D816
        d  PLAYERS (RNG-ordered)        0x02207E
             input history, edge detect, distance
             HandleSpecialAttempt       0x027B6C -> per-character ladder
                                                 -> INPUT_*_Check x n
             per-state handler          Status1_*  -> Animate_Frame 0x027F70
             PushboxCollision           0x01926A
        e  player history ring          0x029BDA
        f  stage & camera               0x01DA3C
        g  projectiles 0xFF9400         0x054458 -> ReduceAnimationTimer
        h  objects 0xFFB800/E800/C800/E400/D400
        i  COLLISION                    0x017F0C -> 0x019172
        j  SPRITE LIST -> 0x708000      0x01ABC8   (skipped if 0xFF8118)
  5  credit flags                       0x0014B2
  6  frame gate                         0x008EB2
        wait for vblank (TRAP #3), unless late or skipping,
        in which case re-read the pads at 0x008ECC and loop immediately
```

---

## 12. What `frame-order-measured.md` asked, answered from ROM

- **`check_frameskip` at exactly 3.00 while `determine_if_frameskip` is at
  1.00.** `0x0154CC` has nothing to do with the frame decision. It reads
  `0xFF8118` as a shortcut and then compares the object's x against the camera
  at `0xFF8290` — it is a per-object *on-screen* test, and all 29 of its call
  sites are in `0x07D396`–`0x080870`, the stage-object handlers. `3.00` is
  three active stage objects. **The name is wrong.** `[ROM]`
- **`Get_CPS2_Inputs` once per drawn frame, not per tick.** It lives in the
  vblank ISR. Skipped ticks get their pads from the duplicate reader at
  `0x008ECC` instead. `[ROM]`
- **`SetPlayerAnimation` at 2.75, not a clean multiple of two players.**
  `0x015092` is a shared tail: `LoadAnimationById` (`0x015084`) *falls
  through* into it, and `ReduceAnimationTimer` *branches* to it at `0x01504C`
  and `0x015052`. Its count is the sum of two different callers. `[ROM]`
- **`Attack_Did_Hit_Opponent_Hurtbox` is "the first genuine event hook".**
  It is not. See §9. `[ROM]`
- **23 distinct orderings for a deterministic loop.** At least one real source
  found: `0x0220A0` flips a coin on `Get_Next_RNG` and updates P1-then-P2 or
  P2-then-P1 accordingly, every tick. `[ROM]`

---

## 13. Open questions

1. `[OPEN]` **Which top-level loop owns a live match.** `0x008E0C`
   (`MainGameLoop`) and `0x005050` both increment `0xFF8081` and both reach
   `0x0093DA`, by different state-machine chains. The frameskip evidence puts
   `MainGameLoop` in gameplay, but the `0x005B64` path (round timer →
   `JMP $93DA`) is real code and is reached from the other one. Resolving this
   decides whether the round timer runs inside or outside the tick this
   document describes. One breakpoint on `0x005B64` during a match settles it.
2. `[RESOLVED]` **`ghidra_rom.dump()` silently returns the opcode view below
   `0x100000`.** Confirmed exactly as described: any data table there — the
   per-character pointer tables at `0xBCE7A` and its four siblings — read as
   noise under the decrypted/opcode view (1,044,428 of the first 1,048,576
   bytes differ between the two views). Fixed with `ghidra_rom.dump_data()` /
   `data_image()`: a second flat image, byte-swapped per 16-bit word from the
   raw `vsavj.zip` ROMs, resolved by content (`FBNEO_RR_REPO` override or a
   `roms/vsavj.zip` search, not a hardcoded path). This existed once already
   as a private copy inside `tools/anim_names_from_rom.py` — the fix other
   tools most needed to find lived somewhere they had no reason to look —
   and is now promoted into the shared module. Use `dump_data()`, never
   `dump()`, for any table below `0x100000`.
3. `[OPEN]` **The scheduler's wake path.** `0x001422` puts a task to sleep and
   `0x0011FA` restores the supervisor stack, but what marks a sleeping task
   runnable at vblank was not decoded. It matters because it is the only thing
   standing between "one loop iteration per vblank" and an actual proof of it.
4. `[OPEN]` `0x002A9C` / `0x002718` — a triple-redundant 32-bit counter at
   `0x661030/0x662030/0x663030`, `MOVEP`-accessed, clamped to `0x127A3980`,
   incremented once per displayed frame. Purpose unverified.
5. `[OPEN]` `0x091564`'s single object at `0xFF8180`, and `0x00D254`'s six
   `BSR`s, are the only spine members not identified.

---

## Appendix: how the call graph was built

Everything above that is marked `[ROM]` came from three cheap whole-image
scans, not from reading functions top to bottom.

- **Strict callers.** Scan all 4 MB at 2-byte alignment for `4E B9` (JSR
  `<abs>.L`) and `4E F9` (JMP `<abs>.L`) and index by the following longword.
  Unambiguous wherever it appears, including inside data, and it runs in
  0.4 s. This is what produced the caller sets for `0x019172` (4 sites),
  `0x0154CC` (29), `Animate_Frame` (1313) and `ReduceAnimationTimer` (507),
  and the 145 references to the 48 `INPUT_*_Check` stubs.
- **Switch tables.** VSAV dispatches with `MOVE.W base(PC,D0.W),D1` /
  `JMP base(PC,D1.W)` (`4E FB` / `4E BB`), table immediately after the JMP.
  Table length = `min(offset) / 2` over the entries — the naive "first entry
  is the length" rule works for the simple ones and is **wrong** for
  `0x02DF34`, where it claims 32 entries and there are 13. Verify per table.
- **BSR.** `61 xx` decoded at every even offset is noisy and was never used to
  infer a function boundary; BSR edges were only trusted after the containing
  function had actually been disassembled.

Disassembly was capstone `CS_ARCH_M68K` over the mbdcps2 decryption, with
operands and addresses cross-referenced against the 16,453-entry annotation
set through `ghidra_addr()`. The scripts were throwaway and live in
`/tmp/vsavloop/`; the technique, not the scripts, is the reusable part.
