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
