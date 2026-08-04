--[[
  What can be observed about a player, declared once instead of re-typed per probe.

  WHY THIS EXISTS

  Every probe in this repo hand-rolls its own watch list -- a literal table of
  {addr = P2 + 0x140, size = 1} rows, with the offsets spelled out again. That
  is how `verify_roll_timeline.lua` ended up with ten of them, and it has two
  costs that only show up later:

    * A field you did not think to watch is simply absent from the recording,
      and the run has to be repeated to ask a new question. The knockdown
      animation probe was re-run for exactly this reason -- +0x54 had never
      been recorded because earlier probes watched +0x59 and +0x5A instead.
    * Offsets get restated. `memory-map.lua` owns addresses (CLAUDE.md, "Don't
      restate authoritative data"); a hand-written copy is how a char_id table
      got committed with two characters inverted.

  So: an observer names FIELDS OF `MemoryMap.Player`, never raw offsets, and
  every name is checked against the map at definition time. A typo fails loudly
  at require, not silently as a nil read that looks like a zero.

  PURE PLAN, IMPURE READ. `Observers.plan{...}` is a pure function from group
  ids to a flat list of {key, offset, size} -- no emulator globals, so the
  whole resolution layer is unit-testable off-emulator. `Observers.read` is the
  only part that touches `memory.*`, and it fills a caller-supplied table so a
  per-tick recorder allocates nothing after warm-up (the same reason
  dummyState.lua fills in place -- it was measured at ~600 KB/s of garbage
  otherwise).

  USE

    local Observers = require 'scripts.state.observers'

    local plan = Observers.plan{ "action", "knockdown", "roll" }
    local out  = {}
    Observers.read(MemoryMap.P2_BASE, plan, out)
    -- out.substate, out.landed, out.roll_dir, ...

  ADDING A FIELD is one line in an existing group. ADDING A CONCEPT is one
  `define` call. Neither requires touching the recorder.
]]

local MemoryMap = require 'scripts.state.memory-map'

local Observers = {}

-- id -> definition, and a stable order so a plan is deterministic. Two runs of
-- the same probe must produce the same column order or their tapes cannot be
-- diffed (tools/tape.py --diff).
local defs, order = {}, {}

local VALID_SIZES = { [1] = true, [2] = true, [4] = true }

-- ---------------------------------------------------------------------
-- Definition
-- ---------------------------------------------------------------------

-- Observers.define{
--   id     = "knockdown",
--   about  = "the knockdown machine (MOVE_SUBSTATE 4) and its phases",
--   fields = {
--     { key = "substate", at = "MOVE_SUBSTATE", size = 1 },
--     ...
--   },
-- }
--
-- `key` is what appears in the recording; `at` is a MemoryMap.Player field
-- name. They are deliberately separate: keys stay short and stable for the
-- tape even if a field is renamed in the map once it is better understood --
-- which has already happened twice this month (LANDED_STATE, MOVE_SUBSTATE 10).
function Observers.define(d)
  assert(type(d) == "table", "Observers.define takes a table")
  assert(type(d.id) == "string" and d.id ~= "", "an observer needs a string id")
  assert(defs[d.id] == nil, "observer already defined: " .. tostring(d.id))
  assert(type(d.fields) == "table" and #d.fields > 0,
    ("observer %s defines no fields"):format(d.id))

  local seen = {}
  for i, f in ipairs(d.fields) do
    local where = ("observer %s field #%d"):format(d.id, i)
    assert(type(f.key) == "string" and f.key ~= "", where .. " has no key")
    assert(not seen[f.key], where .. (" duplicates key %q"):format(f.key))
    seen[f.key] = true
    assert(type(f.at) == "string", where .. " has no `at` field name")
    -- The check that earns this module its keep: the name must exist in the
    -- authoritative map. A typo here would otherwise read offset nil -> a
    -- runtime error deep inside a per-tick hook, or worse, a plausible zero.
    assert(MemoryMap.Player[f.at] ~= nil,
      ("%s names %q, which is not a MemoryMap.Player field"):format(where, f.at))
    f.size = f.size or 1
    assert(VALID_SIZES[f.size],
      ("%s has size %s; must be 1, 2 or 4"):format(where, tostring(f.size)))
  end

  defs[d.id] = d
  order[#order + 1] = d.id
  return d
end

function Observers.get(id) return defs[id] end
function Observers.ids()
  local out = {}
  for i, id in ipairs(order) do out[i] = id end
  return out
end

-- ---------------------------------------------------------------------
-- Planning -- PURE. No emulator globals below this line until read().
-- ---------------------------------------------------------------------

-- Turn group ids into a flat, ordered list of {key, offset, size, group}.
-- `ids` may be a list, or nil for everything defined.
--
-- Two groups naming the same key is an ERROR, not a silent last-wins: the
-- recording would carry one column whose meaning depended on registration
-- order, which is exactly the kind of thing that reads fine and is wrong.
function Observers.plan(ids)
  ids = ids or Observers.ids()
  local plan, seen = {}, {}
  for _, id in ipairs(ids) do
    local d = defs[id]
    if not d then
      error(("no such observer: %q (have: %s)"):format(
        tostring(id), table.concat(Observers.ids(), ", ")), 2)
    end
    for _, f in ipairs(d.fields) do
      if seen[f.key] then
        error(("observers %s and %s both define key %q")
          :format(seen[f.key], id, f.key), 2)
      end
      seen[f.key] = id
      plan[#plan + 1] = {
        key    = f.key,
        offset = MemoryMap.Player[f.at],
        size   = f.size,
        group  = id,
        at     = f.at,
      }
    end
  end
  return plan
end

-- The watch-list shape spec.rollout takes: {{addr = , size = }, ...}, in plan
-- order. Provided so a rollout and a live recording can share one declaration
-- even though only the live path can sample per TICK (see dev/recorder.lua).
function Observers.watch(plan, base)
  local out = {}
  for i, f in ipairs(plan) do
    out[i] = { addr = base + f.offset, size = f.size }
  end
  return out
end

-- ---------------------------------------------------------------------
-- Reading -- the only part that touches the emulator
-- ---------------------------------------------------------------------

local READERS  -- resolved lazily: `memory` does not exist off-emulator

local function readers()
  READERS = READERS or {
    [1] = memory.readbyte,
    [2] = memory.readword,
    [4] = memory.readdword,
  }
  return READERS
end

-- Fills `out` in place and returns it. `base` is a player struct base
-- (MemoryMap.P1_BASE / P2_BASE, or MemoryMap.addr(n, 0)).
function Observers.read(base, plan, out)
  out = out or {}
  local r = readers()
  for i = 1, #plan do
    local f = plan[i]
    out[f.key] = r[f.size](base + f.offset)
  end
  return out
end

-- ---------------------------------------------------------------------
-- The groups
--
-- Field choices are traceable to docs/wakeup-decoded.md and docs/dasm/roll.asm
-- rather than picked by eye; the comments say which routine reads each one, so
-- a field nobody can justify is visible as one nobody annotated.
-- ---------------------------------------------------------------------

Observers.define{
  id = "identity",
  about = "who this player is",
  fields = {
    { key = "char",   at = "CHAR_ID",  size = 1 },
    { key = "facing", at = "FACING",   size = 1 },
  },
}

Observers.define{
  id = "action",
  about = "the top-level action state machine",
  fields = {
    -- +0x004..0x007 is NOT a dword field; it is four bytes that a `move.l`
    -- happens to write together. Recorded as bytes so a corrected rule can
    -- reinterpret an old capture (the C++ recorder's raw-bytes rule, and the
    -- reason its OFF_ACTION_STATE dword sentinels are documented as wrong).
    { key = "st1",      at = "ACTION_STATE",         size = 1 },
    { key = "st2",      at = "BLOCKING_OR_HIT_FLAG", size = 1 },
    { key = "substate", at = "MOVE_SUBSTATE",        size = 1 },
    { key = "landed",   at = "LANDED_STATE",         size = 1 },
    { key = "attacking", at = "IS_ATTACKING",        size = 1 },
    { key = "freeze",   at = "HITFREEZE_TIMER",      size = 1 },
  },
}

Observers.define{
  id = "knockdown",
  about = "the knockdown machine (MOVE_SUBSTATE 4, dispatch 0x024B24)",
  fields = {
    { key = "air",      at = "AIR_STATE",           size = 1 },
    { key = "hit_type", at = "GET_HIT_TYPE",        size = 1 },  -- indexes 0x028D00
    { key = "kd_type",  at = "KNOCKDOWN_TYPE",      size = 1 },  -- indexes 0x028756
    { key = "strength", at = "MOVE_STRENGTH_RECEIVED", size = 1 },
    -- Loaded by GroundRollCheck (0x027D1A) on landing, counted down by
    -- knockdown state 8. Measure its LENGTH, never its first sampled value.
    { key = "timer",    at = "DOWN_TIMER",          size = 1 },
  },
}

Observers.define{
  id = "roll",
  about = "the tech roll: Set_Player_Roll_Data (0x02986A) and its consumers",
  fields = {
    { key = "roll_dir",   at = "ROLL_DIRECTION",      size = 1 },
    { key = "roll_flag",  at = "GROUND_ROLL_FLAG",    size = 1 },
    { key = "roll_norm",  at = "ROLL_FACING_NORM",    size = 1 },
    { key = "roll_off",   at = "DISABLE_GROUND_ROLL", size = 1 },
    { key = "cpu_latch",  at = "CPU_ROLL_LATCH",      size = 1 },
    { key = "reversal",   at = "REVERSAL",            size = 1 },
    { key = "pursuit",    at = "PURSUIT_COUNT",       size = 1 },
  },
}

Observers.define{
  id = "block",
  about = "the block-recovery machine (MOVE_SUBSTATE 2) and its pushback curve",
  fields = {
    { key = "pushback", at = "PUSHBACK_TIMER", size = 2 },
    { key = "invuln",   at = "INVULN_TIMER",   size = 1 },
  },
}

Observers.define{
  id = "anim",
  about = "the animation cursor -- the spine that resolves to a ROM block",
  fields = {
    { key = "anim",     at = "ANIM_FRAME_PTR", size = 4 },
    { key = "anim_t",   at = "ANIM_TIMER",     size = 1 },
    { key = "anim_new", at = "ANIM_NEW_FLAG",  size = 1 },
  },
}

Observers.define{
  id = "physics",
  about = "position, the floor, and the integrator's (0x0273E2) own inputs",
  fields = {
    { key = "x",     at = "X_POS",   size = 2 },
    { key = "y",     at = "Y_POS",   size = 2 },
    { key = "floor", at = "FLOOR_Y", size = 2 },
    -- The FULL 16.16 Y position, plus the velocity and acceleration the
    -- integrator actually reads. `y` above is the high word -- what the ground
    -- test compares -- and is the right thing to draw, but it cannot be
    -- integrated forward: a fractional velocity moves the full value for
    -- several ticks before the word changes at all. Predicting the remaining
    -- arc needs all three at full width.
    { key = "y_full", at = "Y_POS",          size = 4 },
    { key = "y_vel",  at = "Y_VELOCITY",     size = 4 },
    { key = "y_acc",  at = "Y_ACCELERATION", size = 4 },
  },
}

Observers.define{
  id = "health",
  about = "health, because the knockdown machine branches to KO on it",
  fields = {
    { key = "red",   at = "RED_LIFE",   size = 2 },
    { key = "white", at = "WHITE_LIFE", size = 2 },
  },
}

Observers.define{
  id = "status",
  about = "the byte the recovery window's handler dispatches on",
  fields = {
    -- ACTION_SUB_STATE (+0x006) is the REAL Status 2, and until now it was in
    -- no group at all. memory-map.lua:120-124 says the recovery window lives
    -- inside Status 1 == 0x02 and its handler (0x0237C6) dispatches on Status 2
    -- through a 14-entry table at 0x022614 -- so this is the byte an unmodelled
    -- window is keyed on, and nothing was recording it.
    --
    -- NOTE the key names. The `action` group's `st1` is +0x004 (which is NOT
    -- Status 1) and its `st2` is +0x005 (which IS). Those keys are load-bearing
    -- in five probes and in tools/substate_graph.py, so they are left alone;
    -- these are named for what the memory map calls them, and a reader
    -- comparing the two columns should know they are offset by one byte.
    { key = "status2", at = "ACTION_SUB_STATE", size = 1 },
  },
}

Observers.define{
  id = "cue",
  about = "the per-frame animation cue that several wakeup phases exit on",
  fields = {
    -- +0x023 is byte 3 of the animation frame record, loaded with the rest by
    -- `move.l (a0), 0x20(a6)` at 0x027EEC. In the wakeup handlers it means
    -- "this phase ends here", and it is why the model WITHHOLDS a countdown for
    -- Q-Bee's roll recovery and the get-ups of Victor, Felicia and Q-Bee.
    -- Recording it is the first step to modelling them.
    { key = "cue",     at = "ANIM_FRAME_MARK", size = 1 },
    { key = "anim_b2", at = "ANIM_FRAME_B2",   size = 1 },
  },
}

Observers.define{
  id = "physics_x",
  about = "the X half of the integrator -- the roll SLIDE is an X motion",
  fields = {
    -- The physics group records all three Y fields and neither X. The slide is
    -- horizontal, and the same argument its comment makes for Y applies here:
    -- a fractional velocity moves the full value for several ticks before the
    -- word changes, so `x` alone cannot be integrated forward.
    { key = "x_vel", at = "X_VELOCITY",     size = 4 },
    { key = "x_acc", at = "X_ACCELERATION", size = 4 },
  },
}

Observers.define{
  id = "stun",
  about = "the per-tick decrement ladder at 0x02246E (Reduce_Player_Timers)",
  fields = {
    -- Every one of these is a genuine COUNTDOWN -- the ladder tests each and
    -- subtracts one, with no shared gate, so a value here is ticks remaining.
    --
    -- The ladder is EIGHTEEN fields, not the eight this project had listed, and
    -- a hitfreeze guard at 0x0224C4 skips three of the later ones while
    -- hit-stop runs. These are the ones a wakeup study wants.
    { key = "throw_inv",  at = "THROW_INVULN_TIMER", size = 1 },
    { key = "blockstun",  at = "BLOCK_STUN_TIMER",   size = 1 },
    { key = "techhit",    at = "TECH_HIT_TIMER",     size = 1 },
    -- A WORD. Read as a byte it returns the high half, so almost the whole
    -- countdown reads as 0 -- see memory-map.lua.
    { key = "renda_win",  at = "RENDA_WINDOW",       size = 2 },
    { key = "renda_dec",  at = "RENDA_DECAY_TIMER",  size = 1 },
    -- NOT +0x160. Its mechanism is decoded -- a countdown index into the table
    -- at 0x028AC0 driving a per-frame X jitter (+0x10C) during hit-stop -- but
    -- NO writer anywhere in the image sets it non-zero, so a column for it
    -- would read 0 forever. A mystery number that never moves is worse than no
    -- column. [OPEN]: watch 0xFF8560/0xFF8960 for writes across a full match;
    -- if none fire, it is vestigial and stays out.
  },
}

Observers.define{
  id = "input",
  about = "what the GAME saw the player press, not what a probe asked for",
  fields = {
    -- Until now the only input in a tape was Tape:press() -- what the PROBE
    -- requested. These are the game's own words, computed at 0x02218E every
    -- tick, so a reversal attempt appears in the same tape as the countdown it
    -- was aimed at and the two can be compared without joining anything.
    --
    -- HELD as well as the two edges: the edges alone cannot say "still holding
    -- down-back", and holding is most of what a defender does on wakeup.
    --
    -- Big-endian words, high byte buttons and low byte directions; the payload
    -- is `raw & 0x770F` and post-remap bit 1 is FORWARD, bit 0 BACK, on both
    -- sides. See memory-map.lua at INPUT_HELD for the full layout and for why
    -- these are labelled forward/back rather than left/right.
    { key = "in_held",     at = "INPUT_HELD",     size = 2 },
    { key = "in_pressed",  at = "INPUT_PRESSED",  size = 2 },
    { key = "in_released", at = "INPUT_RELEASED", size = 2 },
  },
}

Observers.define{
  id = "attack",
  about = "the ATTACKER's side: which move, and the table its boxes come from",
  fields = {
    -- The attack phases themselves are NOT here, and cannot be: startup,
    -- active and recovery are sums over the animation BLOCK, which lives in
    -- ROM at the address `anim` already records. scripts/state/anim-block.lua
    -- walks it. What a recording needs is the state that selects the block and
    -- says whether the move is live.
    --
    -- IS_ATTACKING IS NOT HERE, and that is not an oversight: the `action`
    -- group already records it as `attacking`, and Observers.plan REFUSES two
    -- groups naming one key rather than silently letting registration order
    -- decide what the column means. Adding it back here breaks every plan that
    -- asks for both groups -- which PHASES does. Read it from `action`.
    --
    -- Per-character base of the 32-byte move records, so a slot id seen in a
    -- frame can be resolved after the fact without knowing the character. It
    -- is a pointer into ROM below 0x100000 -- record it, do not read through
    -- it live (scripts/probes/engine/verify_threshold_rom_read.lua).
    { key = "movetbl",   at = "MOVE_DATA_TABLE", size = 4 },
  },
}

-- THERE IS NO `hurt` GROUP, and writing one is the mistake to avoid here.
--
-- A defender-side group was drafted with pushback / strength / blockstun /
-- blockflag, and `plan` refused all four in turn -- every one already exists:
--
--     pushback   -> `block`      (PUSHBACK_TIMER, ascending, not a countdown)
--     strength   -> `knockdown`  (MOVE_STRENGTH_RECEIVED, selects the curve)
--     blockstun  -> `stun`       (BLOCK_STUN_TIMER, a real countdown)
--     blockflag  -> `action`     (BLOCKING_OR_HIT_FLAG, recorded as `st2`)
--
-- The duplicate-key guard is what caught it, one field at a time, and that is
-- the guard doing exactly its job: the alternative was four columns whose
-- meaning depended on registration order. So the defender's set is a
-- COMPOSITION of groups that already exist (see Observers.PHASES) rather than
-- a fifth copy of their offsets.
--
-- If you find yourself adding a defender group, check this list first.

-- The set a wakeup recording wants. Named so probes ask for an intent rather
-- than restating a list -- and so adding a field to the study is one edit here.
Observers.WAKEUP = { "identity", "action", "knockdown", "roll", "anim", "physics" }

-- EVERYTHING a wakeup study can currently see. A SUPERSET -- WAKEUP is
-- deliberately left exactly as it was.
--
-- Eleven probes pass WAKEUP verbatim and several have numbers pinned to live
-- measurements; widening it in place would silently change what they record and
-- what their tapes diff against. A recording is evidence, and evidence whose
-- shape moves under it is not.
Observers.WAKEUP_FULL = {
  "identity", "action", "status", "knockdown", "roll",
  "anim", "cue", "physics", "physics_x", "block", "health", "input", "stun",
}

-- What a PHASE study wants: the attacker's move, the defender's stun, and the
-- animation cursor both sides are read through.
--
-- A SEPARATE SET, not a widening of WAKEUP_FULL, for the reason stated above
-- it: eleven probes pass WAKEUP verbatim and several have numbers pinned to
-- live measurements. A recording is evidence, and evidence whose shape moves
-- under it is not.
--
-- `anim` and `cue` are the load-bearing pair here. `anim` carries
-- ANIM_FRAME_PTR, which IS the block address anim-block.lua walks, and
-- ANIM_TIMER, the ticks left in the current frame -- together they are the
-- whole input to a phase projection. `cue` carries +0x23, which is what
-- several phases actually exit on.
-- Every group here already existed except `attack`, which contributes exactly
-- one field. That is the intended ratio: the defender's whole state was
-- already recordable and nobody had asked for it in one place.
Observers.PHASES = {
  "identity", "action", "status", "anim", "cue",
  "attack", "block", "knockdown", "stun", "input",
}

return Observers
