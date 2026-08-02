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
