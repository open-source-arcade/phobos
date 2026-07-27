# Animation → sprite/hitbox mapping: where this stands

Handoff for whoever picks this up. Read
`docs/frameskip-and-hitboxes.md` first for the frameskip and hitbox
findings this builds on.

Claims are marked `[ROM]` (decoded, not in doubt), `[MEASURED]`
(observed live, reproducible), `[OBSERVED]` (seen once, not
generalised), `[OPEN]` (a question).

---

## The goal

An animation table per character: for each animation frame, the sprite
tiles that compose it and the hitboxes attached to it. That is the
foundation for a "visualise every animation in the game" tool, and for
frame data that is derived rather than transcribed.

## The key decision: derive, don't decode

The game's own sprite structures are **barely reverse engineered**.
vsav-knowledge and the Ghidra annotations have six `?_`-prefixed guesses
(`?_LoadSpriteData`, `?_DE_sprite_animation_struct`,
`?_DE_animation_sprite_offsets`, `sprite_data?_pointer_table`) with no
layout comments — unlike frameskip (fully documented, one ROM read) or
the hitbox pointer chain (already navigated by `cps2-hitboxes.lua`).

So don't decode them. **The emulator already resolves animation → tiles
every frame in order to draw**, and `cps_obj_tap` captures the result:
per frame, every on-screen object's tile, screen position, palette,
flip, size and priority, taken from the hardware-faithful
double-buffered list. It is already exposed to Lua
(`objtap.enable/count/get/all`) — **no emulator patch is needed**.

Attempts to read the game's structures directly went nowhere useful:
hooking `?_LoadSpriteData` (`0x01AF9E`) confirmed it is on the live path
(fired on 63 of 85 sampled states) and showed `a1` holding a constant
`0x2AA66E` — a fixed table base, the one genuine lead — but the hook
fires for *every* object, so nothing could be attributed to P1.

---

## What is established

### The animation pointer is at `player + 0x1C` `[MEASURED]`

Driving known inputs and recording which pointers appear
(`scripts/investigate_named_anims.lua`, Morrigan):

| move | pointers | first |
|---|---|---|
| idle | 9 | `0x17902E` |
| walk_fwd | 12 | `0x1791CA` |
| walk_back | 12 | `0x17940E` |
| crouch | 7 | `0x17965A` |
| jump_up | 9 | `0x1799C2` |
| jump_fwd | 9 | `0x179796` |

**58 pointers, zero shared between moves.** Each move is a *contiguous
ascending block* at a **`0x18` stride** — so an animation is an array of
24-byte frame records and each move owns a run. Frame counts match
intuition (9-frame idle, 12-frame walk cycle).

This needed no RE at all: hold forward, and whatever animates is the
walk cycle.

### Tiles correlate with the animation, by palette `[OBSERVED]`

`scripts/investigate_anim_tiles.lua`, Morrigan mid-jump, 900 ticks, 18
palettes on screen:

```
palette  1 : 25 anim_ptrs,  0 ambiguous   <- function of the animation
palette 22 : 25 anim_ptrs,  0 ambiguous
palette 24 : 25 anim_ptrs,  0 ambiguous
palette 25 : 25 anim_ptrs,  0 ambiguous
palette 26 : 25 anim_ptrs,  0 ambiguous
the other 13 : 14-22 ambiguous, as scenery should be
```

**Five palettes, not one** — a CPS2 character is composed from several
(body, effects; Morrigan's wings and bats are separately palettized).
The group differs per character, so it must be *discovered*, which is
what `scripts/state/sprite-map.lua` does. Nothing tells it which palette
is P1's: the palettes that track P1's animation *are* P1's sprite.

An earlier attempt filtered by screen proximity to P1 and resolved
**0 of 25** — in a mirror match at close range, distance means nothing.
Palette is the right discriminator and is already in the captured data.

### The hitbox chain `[MEASURED]`

From `cps2-hitboxes.lua`'s own navigation:

```
player + 0x1C   animation pointer
player + 0x8C   attack box table       id @ +0x0A, << 5
player + 0x80/0x84/0x88  vulnerability tables  ids @ +0x94/95/96, << 3
player + 0x90   pushbox table          id @ +0x97, << 3

box address = table + (id << shift)
box = { val_x @0, val_y @2, rad_x @4, rad_y @6 }   signed words
```

Boxes are **centre + radii** — drawn size is *twice* the radius.

Over 900 ticks: 25 animation pointers, each mapping to exactly one
attack box id; one table each for attack/vulnerability/pushbox (fixed
per character, only ids move); zero pointers whose dimensions varied.

---

## What is NOT done, and why

`[OPEN]` **The two halves have never run together.** Named pointers came
from a match-start state; the tile correlation from a mid-jump state.
Both work; neither run produced both.

`[OPEN]` **`investigate_named_anims.lua` returns no palette group.** It
samples from match start, through the round-start freeze, so P1's
palette is constant and `sprite-map`'s "must vary" guard correctly
refuses it. **This is the next thing to fix**, and the fix is known:

> Gate sampling on the game's own state rather than a tick count.
> `scripts/state/game-phase.lua` owns match/CSS phase, and annotation
> `0x12D` is *"In-Match, No Active Battle Indicator"* — precisely the
> round-start freeze. Wait for a live battle **plus ~120 frames**, then
> sample.

`[OPEN]` **Dash is not covered.** It is ~5 frames and needs a *tap*
(forward, release, forward), but the driver holds one key set for a
whole phase — it cannot express taps, and a 5-frame move finishes inside
a 90-tick phase and blends into idle. Phases need a **per-tick input
function** instead of a static key set.

`[OPEN]` **One character only.** The palette group and stride are
Morrigan's. Sweeping the 15 baseline savestates is mechanical once the
above is fixed.

---

## Suggested order

1. Gate on in-battle state + 120 frames (fixes the empty palette group).
2. Per-tick input scripts, so dash and other short moves work.
3. Re-run named-anims: you should get named pointers *and* a palette
   group in one pass.
4. Sweep the 15 savestates; emit a committed animation table the way
   `frameskip.lua` / `css-grid-map.lua` are committed, with a tool that
   re-derives and audits it.
5. Then a viewer — by which point you know exactly what it must show.

---

## Tools you already have

| purpose | tool |
|---|---|
| search existing RE | `tools/re_search.py` |
| read ROM | `tools/ghidra_rom.py` (content-resolved, cached) |
| decode/audit a ROM table | `tools/frameskip_from_rom.py` (pattern to copy) |
| RAM/CPU experiments | `scripts/dev/investigate.lua` |
| palette group + animation table | `scripts/state/sprite-map.lua` |
| walk the hitbox chain live | `scripts/playground_pointers.lua` |
| hitbox display lag | `scripts/playground_hitbox_sync.lua` |

Existing investigations: `investigate_named_anims`, `investigate_anim_tiles`,
`investigate_anim_hitbox`, `investigate_sprite_load`.
