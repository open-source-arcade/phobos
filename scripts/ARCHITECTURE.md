# Architecture: generalizing away from VSAV

This project currently supports exactly one game (Vampire Savior on CPS2). This
doc captures what's already game-agnostic, what's VSAV-specific but cleanly
isolated, what's VSAV-logic tangled into control flow, and the target shape
for generalizing further — grounded by comparing against
[peon2/fbneo-training-mode](https://github.com/peon2/fbneo-training-mode) (a
100+ game training-mode script for the same emulator) and this project's own
native FBNeo fork. It's a design reference, not a task list — most of what it
describes is *not yet built*; see each section for what's real today vs. target.

## Current state: three tiers of coupling

**Fully generic today** — would work unchanged for any fighting game:
`scripts/core/*` (reactive.lua, state-events.lua's engine, safe.lua,
hotkey-events.lua, ringbuffer.lua, game-loop.lua, garbage-collector.lua,
capabilities.lua), `scripts/state/player-roles.lua`, most of `scripts/utilities/`,
and the menu framework (`scripts/ui/menu/render.lua`/`navigation.lua`/`widgets/*.lua`).
This is the largest tier by file count — a real asset, not a gap.

**VSAV-specific but cleanly isolated as data** — `scripts/state/memory-map.lua`
(pure named-offset tables, no logic), `scripts/ui/stage-data.lua`, and —
notably — `scripts/state/cps2-hitboxes.lua` and `scripts/trainers/framedata.lua`,
which already implement a working multi-game **profile-table driver
convention** (see below). These are the reference pattern for how a per-game
seam should look in this codebase.

**VSAV logic tangled into control flow** — concentrated almost entirely in
`scripts/state/dummyState.lua`: character-ID branches interleaved directly
into functions (`set_lei_lei_stun_item`, `get_anak_projectile`,
`set_lilith_gloomy_puppet_show`), and a VSAV-specific status-string vocabulary
(`"Hurt or Block"`, guard-action option codes) that gets consumed *by name*
throughout `guardCancel.lua`, `autoguard.lua`, `healthAndMeter.lua`, and
`throwTech.lua` — so the coupling propagates outward even into files that
otherwise look clean. `scripts/ui/menu/tree.lua`'s *content* (not its widget
framework) has the same character-name/option-code string-equality-gating
pattern. `scripts/hooks/register-before.lua`'s frame pipeline *shape* ("read
state → snapshot/broadcast → compute dummy input → apply") is itself generic;
only the specific list of trainer modules it wires together is VSAV-specific.

## The profile-table driver convention (real, in use today)

`cps2-hitboxes.lua` and `framedata.lua` both keep a `profile` list of
per-game entries:

```lua
local profile = {
	{ games = {"vsav", "vhunt2", "vsav2"}, address = {...}, ... },
}
```

...matched against `emu.romname()`/`emu.parentname()` at startup to pick the
active entry. Only VSAV is populated; `vhunt2`/`vsav2` are declared but never
selected — a real, if single-entry, multi-game seam. `framedata.lua`'s
frame-advantage algorithm is written entirely against `game.*` function
calls, never a raw address — genuine engine/driver separation already.

This is the pattern to extend, not reinvent, when adding new per-game seams.
A shared "find the profile entry matching the active ROM" helper was
considered but **not extracted** — the two files' matching loops need
slightly different things out of a match (`cps2-hitboxes.lua`'s clone-ROM
breakpoint resolution needs the specific matched ROM shortname, not just the
matched profile entry), so unifying them risked silently changing that
fallback behavior. Worth revisiting if a third file adopts this convention
and the divergence turns out not to matter for it.

## Two-level target architecture

Two independent research passes (this project's native FBNeo fork, and
peon2's cross-game driver contract) converged on the same conclusion: the
right granularity is **per-game data**, not a coarser hardware-family bucket.
FBNeo's own `guard_stun_detector.cpp` needed a per-ROM-name whitelist and
deliberately excludes `vsav2` even though it shares the "vsav" name prefix,
because addresses aren't guaranteed to match even within a nominal game
family — the same reason `cps2-hitboxes.lua`/`framedata.lua`'s `profile` is
keyed by an explicit game list, not "CPS2."

That said, some logic genuinely *is* shared at the hardware-family level —
`cps2-hitboxes.lua`'s box-pointer/table-structure decode logic is CPS2
knowledge, not VSAV-only, even though today it only ever runs for VSAV. The
target shape is **two levels**:

1. A CPS2-hardware-family layer holding logic that's true for the whole
   family (box-geometry decode conventions, shared memory-layout patterns).
2. Per-game driver data on top (addresses, character rosters, movelists,
   status vocabulary) — the `profile`-table shape above, generalized.

Native precedent for the mechanism (not the granularity): FBNeo's own
`BurnDriver::Hardware` field + `HARDWARE_*` bitmask constants +
`BurnDrvGetHardwareCode()` (`burnint.h`/`burn.h`/`burn.cpp` in the fbneo-rr
fork) is the real, decades-old root abstraction this whole emulator is built
on. This project's native tile-viewer (`src/burn/tile_gfx_source.cpp`) is the
only place so far that uses it as a *feature gate* (clean `Available()`
checks, graceful "unavailable" fallthrough for unimplemented families) rather
than just UI display text — a pattern worth mirroring on the Lua side once
there's a second family to gate against.

## Target: capability-probe + orchestration-gated wiring

Not implemented at the orchestration layer — there's only one driver (VSAV),
so there's nothing to gate against yet. Documented here as the seam future
driver-adding work should build toward, based on how peon2 actually solves
this (not a rigid required interface, a three-part convention):

**One real step already taken in this spirit**: `scripts/core/state-events.lua`'s
`StateEvents.deltas` used to only serve a fixed `TRACKED_FIELDS` array; it now
lazily creates a delta subject for *any* field name on first access via a
metatable, seeded correctly from existing stream history even when created
late. Any future driver's fields become trackable without editing this file
at all — a small, real instance of "probe/gate on what's actually provided,
don't require a fixed interface," done ahead of the bigger orchestration-layer
work below. Also fixed while auditing the shared services:
`scripts/trainers/rolling.lua` cached its roll-write address once at module
load, hardcoded to P2, instead of resolving `PlayerRoles.dummy_num()` fresh —
a real bug (wrong side after the "P1 Coin" toggle), not just a style
inconsistency, now fixed and regression-tested.

1. **Capability-probe table**, built once at load time by checking whether a
   driver defines each of a known list of *optional* hooks (peon2's
   `checkGameFunctions()` — nothing is required, everything is probed).
2. **All feature-wiring gated on that table at the orchestration layer**
   (the equivalent of `register-before.lua`/`ui/menu/tree.lua`, not the
   generic engine modules), with a clear message naming exactly which
   prerequisite is missing when a feature can't be enabled for the active
   driver — peon2 does this via plain `write()` console messages at startup.
3. **A generic config skeleton that per-driver config deep-merges onto**, so
   an undefined field degrades to an inert default instead of a nil-error —
   plus an *open extension API* (peon2's `createHUDElement`/`createConfigItem`)
   any driver can call to bolt on entirely game-specific concepts (a stun
   gauge, a V-Trigger meter) the generic engine has no advance knowledge of.
   This is the mechanism that would let a VSAV-only concept (Dark Force,
   say) stay isolated in a VSAV driver file without the generic engine
   needing to know it exists.

Sampling peon2's own driver files (Street Fighter, KOF '98, Garou, Samurai
Shodown, 3rd Strike, Alpha 3, Super Turbo — spanning CPS1/CPS2/CPS3/Neo Geo)
showed this degrades gracefully in practice, not just in theory: the original
Street Fighter driver has no hitstun-detection function at all (a real,
game-design-driven gap, not an oversight), and peon2's engine detects this
and simply disables the combo counter with a console message rather than
crashing. Driver depth scales purely with how much reverse-engineering effort
went into that specific game — from a 1.8KB driver (Street Fighter) to a
153KB+40KB+32KB one (Super Street Fighter II Turbo, which pushes per-character
quirks into their own dedicated file) — there's no architectural ceiling.

## Target: `dummyState.lua`'s eventual split

Not implemented — this is the biggest, riskiest coupling point in the
codebase and deserves its own careful incremental pass, not a big-bang
rewrite. Target shape, for whenever that pass happens:

- Separate the generic **shape** ("read raw state → compute derived
  per-frame booleans") from VSAV's specific logic.
- VSAV's character-branch functions (`set_lei_lei_stun_item`,
  `get_anak_projectile`, `set_lilith_gloomy_puppet_show`, ...) become
  per-driver **extension registrations** — matching peon2's open
  `createHUDElement`/`createConfigItem` pattern — rather than being
  something a generic engine needs to know about in advance.
- VSAV's raw byte-layout and status-vocabulary strings become driver data
  that downstream trainers (`guardCancel.lua`, `autoguard.lua`, etc.)
  reference *through* the driver, not as inline string literals scattered
  through their own control flow.
- Recommended approach when this is tackled: extract one self-contained
  function at a time into the new convention, each with tests, rather than
  splitting the whole file at once — matches this project's established
  small-verified-commit discipline.

### Full inventory (as of the 662-line file, read in full for this spec)

**A. Module-scope cached state** (`dummy_knocked_down_addr`, `p2_facing_addr`,
`p1_facing_addr`, `p1_base_addr`, `p2_base_addr`, `p1_can_pursuit`/
`p2_can_pursuit`/`p1_ground_special`/`p2_ground_special`): the four address
locals are correctly cached at load time (unlike the `rolling.lua` bug fixed
above) — this file always operates on *both physical sides* every frame, so
there's no dummy/player role-resolution to go stale. The four booleans are
genuine cross-function mutable state (written by `set_pursuit_hooks()`/
`set_ground_special()`, read by `get_pursuit_ok()`/`get_dummy_state()`) —
whatever module ends up owning ground-special/pursuit detection needs to own
this state too, it can't be split across files without becoming a shared
mutable (worse).

**B. Pure per-game data + lookup functions** — real driver-data candidates,
clean to relocate as-is:
- `STATUS_1_NAMES`/`parse_status_1`, `STATUS_2_NAMES`/`parse_status_2` — the
  core VSAV animation-state vocabulary (`"Hurt or Block"`, `"Be Thrown"`,
  `"Proximity Block"`, ...). Consumed by string literal in exactly three
  other files: `scripts/trainers/autoguard.lua:89` (`"Hurt or Block"`),
  `scripts/trainers/throwTech.lua:11` (`"Be Thrown"`),
  `scripts/trainers/guardCancel.lua:113` (`"Hurt or Block"`, twice, via
  frame-lookback). **Internal inconsistency worth fixing in the same pass**:
  `get_dummy_state()` doesn't consistently use these tables for its own
  derived booleans — e.g. `p1_proxy_block = ... == 0x0C` re-derives what
  `STATUS_2_NAMES[0x0C] = "Proximity Block"` already names, instead of
  comparing `parse_status_2(...) == "Proximity Block"`. Worth reconciling
  when this table moves, not just relocating it as-is.
- `CHARACTER_NAMES`/`get_character` — the **second of three** independently-
  duplicated character-ID tables (see the `get_character` section below).
  Must be relocated verbatim, preserving its exact values (including its
  `0x0B = "Random Select"` entry) — do not reconcile with the other two
  copies.
- `GC_BUTTON_TYPES`, `GUARD_ACTION_NAMES`, `PB_TYPE_NAMES`,
  `COUNTER_ATTACK_BUTTON_NAMES`, `COUNTER_ATTACK_STICK_NAMES`,
  `RECORDING_SLOT_NAMES`, `REVERSAL_STRENGTH_VALUES` — config-option-code to
  display-name/value lookup tables. Simple data, but note `GUARD_ACTION_NAMES`
  encodes VSAV's specific defensive-options taxonomy (gc/pb/reversal/counter)
  as a *shape*, not just values — a different game's defense system wouldn't
  reuse this table's keys meaningfully, only its lookup-table *pattern*.

**C. Character-specific "extension" functions** — the clearest match for
peon2-style per-driver extension registration (self-contained, each already
early-returns if the active character doesn't match, called unconditionally
every frame from `registerBefore()`, no dependency on this file's own
`get_character`/`CHARACTER_NAMES` — they call `globals.modules.getCharacter`
instead, the same character resolver `scripts/ui/menu/tree.lua`'s
character-gated menu entries already use):
- `set_lei_lei_stun_item()` — Lei-Lei only.
- `get_anak_projectile()` + `apply_anak_projectile_move()` +
  `ANAK_PROJECTILE_MOVES` — Anakaris only (his "steal another character's
  projectile" mechanic).
- `set_lilith_gloomy_puppet_show()` + `PUPPET_SHOW_VALUES` +
  `resolve_puppet_show_from_config()` — Lilith only.

**D. VSAV-mechanic logic with no data-table abstraction** — the genuinely
hard-to-generalize remainder:
- `set_ground_special()` — ~45 duplicated (P1/P2) lines of boolean-OR'd
  `ACTION_SUB_STATE`/`ACTION_STATE` magic-number comparisons, the least
  portable logic in the file. Determines `p1_ground_special`/
  `p2_ground_special` (consumed by `scripts/trainers/timers.lua`'s pursuit/
  ground-special HUD indicators and `get_pursuit_ok()`).
- `set_min_pb_inputs()` — installs a `memory.registerexec` hook that reads/
  writes CPU register `d0` directly; a genuine 68k-machine-code-level patch
  (pushblock input-count gating), about as VSAV/CPS2-specific as this
  codebase gets.
- `set_pursuit_hooks()`/`a6_contains_p1()` — two more unconditional
  `registerexec` hooks (register `a6`/`d1`), toggling the pursuit booleans.
  Re-registers the same hooks every single frame (called from
  `registerBefore()`, not `registerStart()`) — an existing-behavior detail
  worth understanding before touching, not necessarily a bug to fix in the
  same pass.
- `setShouldRoll()` — a VSAV-quirky reuse: "knocked down" is not a distinct
  flag, it re-reads `BLOCKING_OR_HIT_FLAG` under a different name/meaning
  (`== 2`) than `p1_is_blocking_or_hit`'s own read of the same field.
- **The exec-hook install/remove pattern itself** (conditionally register or
  clear a `memory.registerexec` callback based on character/config) appears
  three times (`set_min_pb_inputs`, `set_lilith_gloomy_puppet_show`,
  `set_pursuit_hooks`) with near-identical shape — a candidate for a tiny
  shared helper *independent* of the driver-split question, similar in
  spirit to (but smaller than) the profile-selection duplication noted above
  for `cps2-hitboxes.lua`/`framedata.lua`.

**E. `get_p1_facing()`/`get_p2_facing()`/`get_p1_towards()`/`get_p1_away()`/
`get_p2_towards()`/`get_p2_away()`** — facing detection (generic shape: read
a byte, map 0/1 to left/right) fused with VSAV's input-button-naming
convention (`"P1 Right"`/`"P1 Left"` are literal joypad-key names consumed by
the macro/input system elsewhere). A driver interface would need these as two
separable pieces: "read facing" (data-driven) and "map facing to move-toward/
-away input names" (needs to match whatever the active input system's
key-naming convention is).

**F. `get_dummy_state()` itself** — the aggregator, ~70 fields. Its *shape*
("flat table of booleans/values describing current dummy state, rebuilt
every frame") is genuinely generic; nearly every individual field's
*derivation* is an inline VSAV magic-number comparison. This is the
highest-value, highest-risk target — every consumer (`healthAndMeter.lua`,
`guardCancel.lua`, `autoguard.lua`, `throwTech.lua`, `timers.lua`,
`bishamon_ubk_trainer.lua`, `push_distance.lua`, `state-capture.lua`,
`training_data.lua`, `rolling.lua` — 9+ files, confirmed via grep) depends on
its exact field names, so splitting this specifically must preserve the
output schema byte-for-byte even as the *derivation* logic moves to a driver
layer underneath it — a schema-compatibility constraint, not just a code
move. `training_data.lua:11`'s `globals.state.dummy.refresh_dummy()` also
depends on the returned table carrying its own re-invocation function
(`refresh_dummy = get_dummy_state` at the bottom of the table) — easy to
lose by accident if this table's construction is refactored carelessly.

### Recommended extraction order (small, independently-testable steps)

1. **DONE** — Character extensions (C above) → `scripts/state/vsav-character-quirks.lua`
   (`5226145`). Zero behavior change, zero schema impact (these functions
   don't feed `get_dummy_state()`'s output at all, they're direct memory
   pokes) — the safest possible first step. 10 new tests.
2. **DONE (partially)** — Status/character vocabulary (the `STATUS_1_NAMES`/
   `STATUS_2_NAMES`/`CHARACTER_NAMES` triple in B) → `scripts/state/vsav-status-vocab.lua`
   (`19ccbff`). Pure relocation via local aliases, `get_dummy_state()`'s call
   sites untouched. 5 new tests. **NOT done**: reconciling
   `get_dummy_state()`'s redundant inline magic-number booleans
   (`p1_proxy_block` etc.) to go through `parse_status_2()` by name instead —
   this changes derivation logic feeding 9+ consumer files' behavior and
   hasn't been live-verified, left for a pass where that's possible.
3. **DONE** — The remaining option-code lookup tables (rest of B) →
   `scripts/state/vsav-option-vocab.lua` (`7e1e6c2`). Same safe pattern, done
   anyway despite being lower architectural priority. 7 new tests.
   `dummyState.lua`: 662 → 425 lines after steps 1-3, zero regressions
   (73/73 passing).
4. **Not started** — `set_ground_special()`/pursuit (D) → highest-risk, most
   tangled; needs live verification before touching, not safe to do
   unsupervised.
5. **Not started** — `get_dummy_state()`'s own split → last, once its
   dependencies have already moved and the schema-preservation constraint
   can be tested directly against the 9+ known consumers (also needs live
   verification).

## The hard case: `get_character` / char_id `0x0B`

Three independently-duplicated `get_character(base_addr)` functions exist
(`scripts/utilities/game_memory.lua`, `scripts/state/dummyState.lua`,
`scripts/state/charMoves.lua`), and two of them *deliberately* disagree at
`char_id 0x0B` — `"Random Select"` in two call sites, `"Zabel"` in the third,
because Zabel genuinely occupies two char_id slots depending on context
(menu/select-screen vs. in-match) — a real VSAV quirk, not a bug to reconcile.

This resists even a clean per-game data-table swap: a future driver interface
would need **context-aware character resolution** (the caller's context, not
just the raw byte, determines the right name), not a single named-constant
mapping. Worth designing deliberately if `dummyState.lua`'s split ever reaches
this function, rather than assuming a data swap will just work.

## What this doc deliberately doesn't include

- A concrete second game/driver — none is targeted yet. This is a structural
  design reference, validated by inspection and the test suite, not by a
  second working driver.
- Wiring the peon2-port modules (`scripts/trackers/combo-tracker.lua`,
  `scripts/trainers/meterLock.lua`/`roundTimer.lua`,
  `scripts/ui/hud/combo-counter.lua`) into the live pipeline — a separate,
  orthogonal decision.
- Any timeline or phasing commitment for the `dummyState.lua` split — it's
  described here so the target is clear whenever that work is picked up, not
  because it's scheduled.
