--[[
  Guards scripts/dev/tape.lua.

  The tape's whole claim is that after a run you can answer "what did the probe
  press, and on which tick did the game react" without rerunning anything. Three
  properties carry that claim, and each is pinned here:

    * the input label is STABLE (sorted) -- an input column that reshuffles
      between runs cannot be diffed, which would silently defeat
      `correlate.py --diff`;
    * change detection ignores the tick but NOT the input -- a tick where the
      button went down is a transition even when every watched address is
      unchanged, and that is precisely the ordering question the tape exists to
      answer;
    * press() records without patching the global -- patching joypad.set was
      tried and breaks startup outright (CLAUDE.md; hitbox_fingerprint.lua:51),
      so "is the global untouched" is a real regression guard, not a formality.

  Off-emulator: tape.lua reaches for `joypad` only through rawget, so every case
  here runs under plain `lua` with no FBNeo.
]]

local H = require("harness")
local eq, ok, same = H.assert.eq, H.assert.ok, H.assert.same

local Tape = require("scripts.dev.tape")

-- ---------------------------------------------------------------------
-- Labelling
-- ---------------------------------------------------------------------

H.test("tape: an empty press renders as '-' , not as an empty string", function()
  -- "" in the input column is indistinguishable from a missing field once the
  -- row is JSON; "-" reads as "nothing held" at a glance.
  eq(Tape.label({}), "-")
  eq(Tape.label(nil), "-")
end)

H.test("tape: roles replace raw FBNeo key names", function()
  local roles = { ["P1 Weak Punch"] = "lp", ["P1 Right"] = "right" }
  eq(Tape.label({ ["P1 Weak Punch"] = true }, roles), "lp")
  eq(Tape.label({ ["P1 Right"] = true, ["P1 Weak Punch"] = true }, roles), "lp+right")
end)

H.test("tape: an unmapped key still shows, under its raw name", function()
  -- A key the probe pressed but the role table does not know is a finding, not
  -- something to hide: it usually means the role vocabulary and the discovered
  -- keys disagree, which is how a probe presses nothing at all.
  eq(Tape.label({ ["P1 Coin"] = true }, { ["P1 Right"] = "right" }), "P1 Coin")
end)

H.test("tape: the label is sorted, so two runs produce the same string", function()
  -- pairs() order is not stable. Build the same set with the keys inserted in
  -- opposite orders and require an identical label.
  local roles = { a = "lp", b = "right", c = "down" }
  local one, two = {}, {}
  one.a = true; one.b = true; one.c = true
  two.c = true; two.b = true; two.a = true
  eq(Tape.label(one, roles), Tape.label(two, roles))
  eq(Tape.label(one, roles), "down+lp+right")
end)

H.test("tape: a false-valued key counts as not pressed", function()
  eq(Tape.label({ ["P1 Right"] = false }, { ["P1 Right"] = "right" }), "-")
end)

H.test("tape: roles_from_keys inverts the discovered key table", function()
  local roles = Tape.roles_from_keys{ lp = "P1 Weak Punch", right = "P1 Right" }
  eq(roles["P1 Weak Punch"], "lp")
  eq(roles["P1 Right"], "right")
end)

-- ---------------------------------------------------------------------
-- Change detection
-- ---------------------------------------------------------------------

H.test("tape: the signature ignores the tick", function()
  -- If tick were part of the signature every row would differ and change-only
  -- recording would silently become record-everything -- 600 rows for a
  -- 600-tick run, which is the thing this replaces.
  eq(Tape.signature{ tick = 1, phase = "a", input = "lp", values = { x = 1 } },
     Tape.signature{ tick = 99, phase = "a", input = "lp", values = { x = 1 } })
end)

H.test("tape: the signature does NOT ignore the input", function()
  ok(Tape.signature{ phase = "a", input = "lp", values = { x = 1 } }
     ~= Tape.signature{ phase = "a", input = "-", values = { x = 1 } },
     "starting to hold a button must register as a change")
end)

H.test("tape: an unchanged tick is dropped, a changed one is kept", function()
  local t = Tape.open{ name = "probe" }
  eq(t:row{ tick = 1, phase = "attack", values = { hurt = 0 } }, true)
  eq(t:row{ tick = 2, phase = "attack", values = { hurt = 0 } }, false,
     "identical content must not produce a second row")
  eq(t:row{ tick = 3, phase = "attack", values = { hurt = 1 } }, true,
     "a changed watch must produce a row")
  eq(#t.rows, 2)
  eq(t.ticks, 3)
  eq(t.dropped, 1)
end)

H.test("tape: the tick of a change is preserved, so no timing is lost", function()
  -- Change-only recording drops repetition, never information: the tick each
  -- transition happened on is the whole point of the artifact.
  local t = Tape.open{ name = "probe" }
  t:row{ tick = 10, values = { hurt = 0 } }
  t:row{ tick = 11, values = { hurt = 0 } }
  t:row{ tick = 38, values = { hurt = 1 } }
  eq(#t.rows, 2)
  eq(t.rows[1].tick, 10)
  eq(t.rows[2].tick, 38, "the transition is stamped with the tick it occurred on")
end)

H.test("tape: a phase change alone is a change", function()
  local t = Tape.open{ name = "probe" }
  t:row{ tick = 1, phase = "close_distance", values = { hurt = 0 } }
  eq(t:row{ tick = 2, phase = "attack", values = { hurt = 0 } }, true)
end)

-- ---------------------------------------------------------------------
-- press() -- the wrapper, not a patch
-- ---------------------------------------------------------------------

H.test("tape: press records the input and leaves the global alone", function()
  -- THE regression guard. Patching global joypad.set before the stack loads
  -- breaks startup outright and samples zero frames; this asserts the tape
  -- never acquires that habit.
  local saved = rawget(_G, "joypad")
  local pressed = nil
  local original = function(set) pressed = set end
  _G.joypad = { set = original }

  local t = Tape.open{ name = "probe", roles = { ["P1 Weak Punch"] = "lp" } }
  local label = t:press{ ["P1 Weak Punch"] = true }

  eq(label, "lp", "press returns what it recorded")
  ok(pressed ~= nil, "the input was actually driven, not just recorded")
  ok(rawequal(joypad.set, original), "joypad.set must still be the caller's own")

  _G.joypad = saved
end)

H.test("tape: press works with no joypad global at all", function()
  -- Off-emulator (this spec, and any reducer) recording must still work rather
  -- than throwing, or the tape becomes untestable without a rig.
  local saved = rawget(_G, "joypad")
  _G.joypad = nil
  local t = Tape.open{ name = "probe" }
  eq(t:press{ ["P1 Right"] = true }, "P1 Right")
  _G.joypad = saved
end)

H.test("tape: a press is consumed by the next row, not smeared across ticks", function()
  -- A tap held for one tick must not look like a button held for twenty.
  local saved = rawget(_G, "joypad")
  _G.joypad = { set = function() end }

  local t = Tape.open{ name = "probe", roles = { ["P1 Weak Punch"] = "lp" } }
  t:press{ ["P1 Weak Punch"] = true }
  t:row{ tick = 1, values = { x = 0 } }
  eq(t.rows[1].input, "lp")
  t:row{ tick = 2, values = { x = 1 } }
  eq(t.rows[2].input, "-", "the press belonged to tick 1 only")

  _G.joypad = saved
end)

H.test("tape: release records the empty set as a transition", function()
  local saved = rawget(_G, "joypad")
  _G.joypad = { set = function() end }

  local t = Tape.open{ name = "probe", roles = { ["P1 Weak Punch"] = "lp" } }
  t:press{ ["P1 Weak Punch"] = true }
  t:row{ tick = 1, values = { x = 0 } }
  t:release()
  eq(t:row{ tick = 2, values = { x = 0 } }, true,
     "letting go is a change even when nothing else moved")
  eq(t.rows[2].input, "-")

  _G.joypad = saved
end)

-- ---------------------------------------------------------------------
-- Emission
-- ---------------------------------------------------------------------

local function fake_streams()
  local s = { emitted = 0, records = {} }
  function s:emit(tag, data)
    self.emitted = self.emitted + 1
    self.records[#self.records + 1] = { tag = tag, data = data }
  end
  return s
end

H.test("tape: rows emit under a '<name>.tape' tag with values flattened", function()
  local s = fake_streams()
  local t = Tape.open{ name = "sweep", streams = s }
  t:row{ tick = 33, phase = "attack", rep = "lp",
         values = { p2_hurt = 0, box_id = 1 } }

  eq(#s.records, 1)
  eq(s.records[1].tag, "sweep.tape")
  local d = s.records[1].data
  eq(d.tick, 33); eq(d.phase, "attack"); eq(d.rep, "lp")
  eq(d.p2_hurt, 0, "watch values are columns, not a nested object")
  eq(d.box_id, 1)
end)

H.test("tape: a watch cannot overwrite a structural column", function()
  -- A probe that happens to watch something called "tick" must not be able to
  -- make the tape's own clock unreadable.
  local s = fake_streams()
  local t = Tape.open{ name = "sweep", streams = s }
  t:row{ tick = 7, phase = "attack", values = { tick = 999, phase = "nonsense" } }
  eq(s.records[1].data.tick, 7)
  eq(s.records[1].data.phase, "attack")
end)

H.test("tape: dropped rows are not emitted", function()
  local s = fake_streams()
  local t = Tape.open{ name = "sweep", streams = s }
  t:row{ tick = 1, values = { x = 1 } }
  t:row{ tick = 2, values = { x = 1 } }
  eq(s.emitted, 1)
end)

H.test("tape: the summary reports ticks, records and suppression", function()
  local t = Tape.open{ name = "probe" }
  t:row{ tick = 1, values = { x = 1 } }
  t:row{ tick = 2, values = { x = 1 } }
  t:row{ tick = 3, values = { x = 2 } }
  local s = t:summary()
  ok(s:find("3 tick", 1, true) ~= nil, "says how many ticks were seen: " .. s)
  ok(s:find("2 recorded", 1, true) ~= nil, s)
  ok(s:find("1 unchanged", 1, true) ~= nil, s)
end)

H.test("tape: recording touches no emulator global beyond joypad.set", function()
  -- Same tripwire shape as timeline_spec's dry-run test. A tape that reached
  -- for `memory` would stop working in a reducer.
  local touched, saved = {}, {}
  for _, name in ipairs{ "memory", "savestate", "emu", "cpu", "gui" } do
    saved[name] = rawget(_G, name)
    _G[name] = setmetatable({}, { __index = function(_, k)
      touched[#touched + 1] = name .. "." .. tostring(k)
      return function() end
    end })
  end
  local t = Tape.open{ name = "probe" }
  t:row{ tick = 1, phase = "a", values = { x = 1 } }
  t:summary()
  -- Over the NAME LIST, not over `saved` -- see the identical note in
  -- timeline_spec.lua. `pairs()` skips a nil value, so restoring from `saved`
  -- restored nothing and leaked five catch-all tripwires into every later spec.
  for _, name in ipairs{ "memory", "savestate", "emu", "cpu", "gui" } do
    _G[name] = saved[name]
  end
  same(touched, {}, "tape reached: " .. table.concat(touched, ", "))
end)
