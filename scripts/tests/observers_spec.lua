--[[
  Guards scripts/state/observers.lua -- the declarative observer registry.

  The module deliberately splits `plan` (pure) from `read` (touches memory.*)
  so this file can exist: the resolution layer, where the mistakes actually
  live, is testable with no emulator at all.

  The checks that carry the weight here are the REFUSALS. A registry that
  accepts a typo'd field name is worse than no registry -- it reads as
  evidence, resolves the offset to nil, and either errors deep inside a
  per-tick hook long after the mistake or returns a plausible zero. Every
  refusal below is asserted by making it happen, not by inspection.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local Observers = require("scripts.state.observers")
local MemoryMap = require("scripts.state.memory-map")

local function throws(fn) return not (pcall(fn)) end

-- unique ids, so a spec that defines one does not collide with a re-run
local n = 0
local function fresh(prefix) n = n + 1; return prefix .. "_spec_" .. n end

-- ---------------------------------------------------------------------
-- Resolution
-- ---------------------------------------------------------------------

H.test("observers: field names resolve to memory-map offsets, not restated literals", function()
  local plan = Observers.plan({ "knockdown" })
  ok(#plan > 0, "the knockdown group plans something")
  local by_key = {}
  for _, f in ipairs(plan) do by_key[f.key] = f end
  eq(by_key.air.offset, MemoryMap.Player.AIR_STATE)
  eq(by_key.timer.offset, MemoryMap.Player.DOWN_TIMER)
  eq(by_key.hit_type.offset, MemoryMap.Player.GET_HIT_TYPE)
end)

H.test("observers: plan order is deterministic", function()
  -- Two runs of a probe must emit the same column order or their tapes cannot
  -- be diffed (tools/tape.py --diff, tools/correlate.py --diff).
  local a = Observers.plan({ "action", "roll" })
  local b = Observers.plan({ "action", "roll" })
  eq(#a, #b)
  for i = 1, #a do eq(a[i].key, b[i].key) end
end)

H.test("observers: watch() produces the spec.rollout shape", function()
  local plan = Observers.plan({ "identity" })
  local w = Observers.watch(plan, 0xFF8800)
  eq(#w, #plan)
  eq(w[1].addr, 0xFF8800 + plan[1].offset)
  ok(w[1].size == 1 or w[1].size == 2 or w[1].size == 4, "size is a real read width")
end)

-- ---------------------------------------------------------------------
-- Refusals -- each one made to happen
-- ---------------------------------------------------------------------

H.test("observers: an unknown group is refused rather than planned as empty", function()
  ok(throws(function() Observers.plan({ "no-such-group" }) end),
    "planning an undefined group raises")
end)

H.test("observers: a field name absent from MemoryMap.Player is refused at definition", function()
  -- The check the module exists for.
  ok(throws(function()
    Observers.define({
      id = fresh("bogus"),
      fields = { { key = "x", at = "NOT_A_REAL_FIELD", size = 1 } },
    })
  end), "defining over a non-existent field raises at require time, not at read time")
end)

H.test("observers: a size that is not a read width is refused", function()
  ok(throws(function()
    Observers.define({
      id = fresh("badsize"),
      fields = { { key = "x", at = "AIR_STATE", size = 3 } },
    })
  end), "there is no memory.read3")
end)

H.test("observers: two groups cannot claim the same output key", function()
  -- Last-wins would leave one column in the recording whose meaning depended
  -- on registration order.
  local id = fresh("dupe")
  Observers.define({ id = id, fields = { { key = "air", at = "AIR_STATE", size = 1 } } })
  ok(throws(function() Observers.plan({ "knockdown", id }) end),
    "planning two groups that both define `air` raises")
end)

H.test("observers: a duplicate id is refused", function()
  ok(throws(function()
    Observers.define({ id = "knockdown",
      fields = { { key = "zz", at = "AIR_STATE", size = 1 } } })
  end), "redefining an existing observer raises rather than silently replacing it")
end)

-- ---------------------------------------------------------------------
-- The set the wakeup study actually needs
-- ---------------------------------------------------------------------

H.test("observers: the WAKEUP set covers the decoded chain", function()
  local plan = Observers.plan(Observers.WAKEUP)
  local keys = {}
  for _, f in ipairs(plan) do keys[f.key] = true end
  -- Each is load-bearing in docs/wakeup-decoded.md #11: the machine selector,
  -- its phase index, the down-timer, the roll direction, the animation cursor.
  -- A recording missing any one cannot reconstruct the timeline -- which is
  -- exactly the re-run that motivated this module (+0x54 was absent from an
  -- earlier capture because nobody had thought to watch it).
  for _, k in ipairs({ "substate", "landed", "timer", "roll_dir", "roll_flag",
                       "anim", "air", "hit_type", "facing" }) do
    ok(keys[k], "WAKEUP includes " .. k)
  end
end)

-- ---------------------------------------------------------------------
-- WAKEUP_FULL: the superset, and the promise that WAKEUP did not move
-- ---------------------------------------------------------------------

H.test("observers: WAKEUP is UNCHANGED by the arrival of WAKEUP_FULL", function()
  -- THE REGRESSION THAT MATTERS. Eleven probes pass WAKEUP verbatim and several
  -- have numbers pinned to live measurements; a field added to it silently
  -- changes what they record and what their tapes diff against. Widening the
  -- study had to be a NEW name, and this is what says so.
  local want = { "identity", "action", "knockdown", "roll", "anim", "physics" }
  H.assert.eq(#Observers.WAKEUP, #want, "no group was added to WAKEUP")
  for i, id in ipairs(want) do
    H.assert.eq(Observers.WAKEUP[i], id, ("WAKEUP[%d] is still %s"):format(i, id))
  end
end)

H.test("observers: WAKEUP_FULL plans, and every field resolves", function()
  -- Observers.define resolves `at` against MemoryMap.Player when the module
  -- loads, so a typo is a load-time raise rather than a column of zeros. This
  -- asserts the whole set plans together -- which is where a DUPLICATE key
  -- between two groups would surface instead.
  local plan = Observers.plan(Observers.WAKEUP_FULL)
  ok(#plan > 0, "the set plans")
  for _, f in ipairs(plan) do
    -- A plan entry carries the OFFSET; the base is applied later by
    -- Observers.watch/read. A nil offset is what a typo'd `at` looks like, and
    -- it would read as a column of zeros rather than raising.
    ok(type(f.offset) == "number",
      ("%s (%s) resolved to an offset"):format(f.key, f.at))
    ok(f.size == 1 or f.size == 2 or f.size == 4,
      ("%s has a real width (%s)"):format(f.key, tostring(f.size)))
  end
end)

-- ---------------------------------------------------------------------
-- PHASES: the attacker and the defender, composed from what already existed
-- ---------------------------------------------------------------------

H.test("observers: PHASES plans, and every field resolves", function()
  -- This is where a duplicate key between two groups surfaces, and it did:
  -- a drafted `hurt` group was refused four times over -- pushback, strength,
  -- blockstun and blockflag all already existed in `block`, `knockdown`,
  -- `stun` and `action`. The set is a composition, and this asserts the
  -- composition holds together.
  local plan = Observers.plan(Observers.PHASES)
  ok(#plan > 0, "the set plans")
  for _, f in ipairs(plan) do
    ok(type(f.offset) == "number",
      ("%s (%s) resolved to an offset"):format(f.key, f.at))
  end
end)

H.test("observers: PHASES carries both sides of a hit", function()
  local keys = {}
  for _, f in ipairs(Observers.plan(Observers.PHASES)) do keys[f.key] = true end

  -- The ATTACKER's projection is a walk of the animation block, so the cursor
  -- and its frame timer are the whole input -- anim-block.lua needs nothing
  -- else. `movetbl` resolves a slot id to a move record after the fact.
  for _, k in ipairs({ "anim", "anim_t", "attacking", "movetbl" }) do
    ok(keys[k], "PHASES includes " .. k .. " (attacker)")
  end

  -- The DEFENDER's: the pushback index (ascending, so remaining is derived
  -- against the curve length), the strength that SELECTS that curve, and the
  -- block-stun countdown -- which is NOT the same thing as time to actionable.
  for _, k in ipairs({ "pushback", "strength", "blockstun", "st2" }) do
    ok(keys[k], "PHASES includes " .. k .. " (defender)")
  end

  -- And the cue several phases actually exit on.
  ok(keys["cue"], "PHASES includes cue (+0x23)")
end)

H.test("observers: PHASES leaves WAKEUP and WAKEUP_FULL alone", function()
  -- Same regression as the WAKEUP_FULL one above, one set later. Eleven probes
  -- pass WAKEUP verbatim; a third study arriving must not move them.
  local wf = { "identity", "action", "status", "knockdown", "roll",
               "anim", "cue", "physics", "physics_x", "block", "health",
               "input", "stun" }
  H.assert.eq(#Observers.WAKEUP, 6, "WAKEUP is still six groups")
  H.assert.eq(#Observers.WAKEUP_FULL, #wf, "WAKEUP_FULL did not grow")
  for i, id in ipairs(wf) do
    H.assert.eq(Observers.WAKEUP_FULL[i], id,
      ("WAKEUP_FULL[%d] is still %s"):format(i, id))
  end
end)

H.test("observers: WAKEUP_FULL is a SUPERSET of WAKEUP", function()
  -- Otherwise "full" is a lie and a probe switching to it would lose columns.
  local full, base = {}, Observers.plan(Observers.WAKEUP)
  for _, f in ipairs(Observers.plan(Observers.WAKEUP_FULL)) do full[f.key] = true end
  for _, f in ipairs(base) do
    ok(full[f.key], ("WAKEUP_FULL still carries %s"):format(f.key))
  end
end)

H.test("observers: WAKEUP_FULL adds the columns nobody was recording", function()
  local keys = {}
  for _, f in ipairs(Observers.plan(Observers.WAKEUP_FULL)) do keys[f.key] = true end
  -- Each of these was named in memory-map.lua and in no observer group:
  --   status2  the real Status 2 (+0x006), where the recovery window dispatches
  --   cue      +0x023, the exit condition that makes the model withhold a
  --            countdown for five characters
  --   x_vel    the roll SLIDE is an X motion and neither X field was recorded
  --   invuln   defined in `block`, which was never in a wakeup set
  for _, k in ipairs({ "status2", "cue", "anim_b2", "x_vel", "x_acc",
                       "invuln", "pushback", "red",
                       "in_held", "in_pressed", "in_released" }) do
    ok(keys[k], "WAKEUP_FULL includes " .. k)
  end
end)
