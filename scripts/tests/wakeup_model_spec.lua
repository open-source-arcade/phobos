--[[
  Guards scripts/state/wakeup-model.lua.

  Unit tests with literals, deliberately: "a defender who has just landed from
  the bounce with a 9-tick down-timer and a roll armed" is a state you cannot
  reliably produce by playing, and it is exactly the state the model has to get
  right.

  The numbers this pins are not invented for the test. They were measured on
  2026-08-02 (Demitri 2HK on Morrigan, scripts/probes/wakeup/verify_roll_timeline.lua, 23
  checks over 3 rollouts) and every ROM constant behind them reproduced exactly:

      no roll   landing -> actionable   36 ticks  = 10 down + 1 + 25 getup
      roll away                         55 ticks  =  9 down + 2 + 24 + 20
      roll toward                       56 ticks  (same ROM path; +-1 sampling)

  So this file is a regression test against a live measurement, not against the
  model's own arithmetic.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local M = require("scripts.state.wakeup-model")
local Rom = require("scripts.state.wakeup-rom")

local MORRIGAN = 5

-- The observed tick, as scripts/state/observers.lua produces it.
local function landed(over)
  local s = { char = MORRIGAN, substate = 4, landed = 8, air = 0,
              hit_type = 73, kd_type = 0, timer = 10, roll_dir = 0 }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end

local function kinds(m)
  local out = {}
  for _, l in ipairs(m.lanes) do out[l.kind] = l end
  return out
end

-- ---------------------------------------------------------------------
-- Against the live measurement
-- ---------------------------------------------------------------------

H.test("wakeup: no-roll predicts the measured 36 ticks to actionable", function()
  local m = M.lanes(landed())
  eq(m.actionable.frames, 36)
  ok(m.actionable.exact, "the down-timer is counting, so the claim is exact")
end)

H.test("wakeup: rolling predicts the measured 55 ticks to actionable", function()
  local m = M.lanes(landed({ timer = 9, roll_dir = 0xFF }))
  eq(m.actionable.frames, 55)
  ok(m.actionable.exact)
end)

H.test("wakeup: toward and away take the same time", function()
  -- The ROM branches differ only in animation id and the sign of X velocity,
  -- so a model that produced different totals would be modelling noise. The
  -- live 55/56 split is the instrument, not the game.
  local away = M.lanes(landed({ timer = 9, roll_dir = 0xFF }))
  local toward = M.lanes(landed({ timer = 9, roll_dir = 0x01 }))
  eq(away.actionable.frames, toward.actionable.frames)
end)

H.test("wakeup: rolling costs more than not rolling", function()
  -- The wiki's "you are on the ground longer", as a number.
  local no_roll = M.lanes(landed()).actionable.frames
  local roll = M.lanes(landed({ timer = 9, roll_dir = 0xFF })).actionable.frames
  ok(roll > no_roll, "rolling keeps you down longer (" .. roll .. " vs " .. no_roll .. ")")
  eq(roll - no_roll, 19)
end)

-- ---------------------------------------------------------------------
-- Rule 1: lanes are concurrent, never summed
-- ---------------------------------------------------------------------

H.test("wakeup: span is the longest lane, not the sum", function()
  local m = M.lanes(landed({ timer = 9, roll_dir = 0xFF }))
  local total = 0
  for _, l in ipairs(m.lanes) do total = total + (l.frames or 0) end
  ok(#m.lanes >= 2, "there are several lanes to confuse")
  ok(m.span < total, "span (" .. m.span .. ") is not the sum (" .. total .. ")")
  local longest = 0
  for _, l in ipairs(m.lanes) do
    if (l.frames or 0) > longest then longest = l.frames end
  end
  eq(m.span, longest)
end)

-- ---------------------------------------------------------------------
-- Rule 2: exact or pending, never a number invented to look precise
-- ---------------------------------------------------------------------

H.test("wakeup: airborne makes no exact claim", function()
  -- AIR_STATE spans launch AND bounce, so how far in this tick sits is not
  -- knowable from one sample. The lane carries the total; the claim stays open.
  local m = M.lanes(landed({ air = 0xFF, timer = 0 }))
  eq(m.phase, "airborne")
  eq(m.actionable.frames, nil)
  ok(not m.actionable.exact)
  local k = kinds(m)
  ok(k.airborne ~= nil, "an airborne lane is projected")
  -- NO figure, deliberately. The ROM integration predicts launch 34 + bounce
  -- 11; a per-tick recording of kd_type 0 shows arcs of 45 and 11. The bounce
  -- matches, the launch does not, and the earlier "45, delta 0" was a false
  -- confirmation -- 34 + 11 coincidentally equalled the launch arc's true
  -- length, and only per-tick sampling separated the two arcs.
  eq(k.airborne.frames, nil)
  ok(k.airborne.pending, "and it is marked pending")
end)

H.test("wakeup: the mid-slide countdown IS exact", function()
  -- Phase 6 is the one place inside a roll where the remaining time is known:
  -- +0x26 is the slide's own countdown.
  local m = M.lanes({ char = MORRIGAN, substate = 10, landed = 6,
                      roll_dir = 0xFF, timer = 7 })
  eq(m.actionable.frames, 7 + Rom.DECODED[0x039112].anims.roll_recovery.ticks)
  ok(m.actionable.exact)
end)

H.test("wakeup: a stopped timer offers no figure", function()
  local m = M.lanes(landed({ timer = 0 }))
  eq(m.actionable.frames, nil)
  ok(not m.actionable.exact)
end)

-- ---------------------------------------------------------------------
-- Rule 3: an unknown input projects nothing
-- ---------------------------------------------------------------------

H.test("wakeup: a neutral player projects no lanes at all", function()
  local m = M.lanes({ char = MORRIGAN, substate = 0, landed = 0 })
  eq(#m.lanes, 0)
  eq(m.actionable, nil)
  eq(m.phase, "none")
end)

H.test("wakeup: a blocking player is not a knockdown", function()
  -- MOVE_SUBSTATE 2 is the block machine. Projecting knockdown lanes for it
  -- is precisely the confusion this model exists to end.
  local m = M.lanes({ char = MORRIGAN, substate = 2, landed = 2, timer = 9 })
  eq(#m.lanes, 0)
  eq(m.actionable, nil)
end)

H.test("wakeup: an unknown knockdown type projects no airborne lane", function()
  local m = M.lanes(landed({ air = 0xFF, kd_type = 999 }))
  eq(#m.lanes, 0)
end)

H.test("wakeup: an empty input projects nothing", function()
  local m = M.lanes({})
  eq(#m.lanes, 0)
  eq(m.actionable, nil)
end)

-- ---------------------------------------------------------------------
-- Rule 4: an undecoded handler withholds the figure
-- ---------------------------------------------------------------------

H.test("wakeup: Morrigan's handler is the decoded one", function()
  local dec, handler = M.decoded_for(MORRIGAN)
  eq(handler, 0x039112)
  ok(dec ~= nil, "and it has a decoded record")
  eq(dec.slide, 24)
end)

H.test("wakeup: every OTHER handler withholds the total", function()
  -- The check that stops Morrigan's numbers being published as a property of
  -- the game. It must fail the moment someone adds a decoded record without
  -- reading that character's handler, which is the whole point.
  local withheld, checked = 0, 0
  for id = 0, 15 do
    if id ~= MORRIGAN then
      local dec = M.decoded_for(id)
      if not dec then
        checked = checked + 1
        local m = M.lanes(landed({ char = id }))
        ok(not m.handler_known, "id " .. id .. " reports handler_known = false")
        if m.actionable.frames == nil then withheld = withheld + 1 end
      end
    end
  end
  ok(checked > 0, "there are undecoded handlers to check (" .. checked .. ")")
  eq(withheld, checked, "every undecoded handler withholds a frame count")
end)

H.test("wakeup: the down-time is still known for an undecoded handler", function()
  -- The tables at 0x028BE0/C40/CA0 are SHARED, not per-character, so the
  -- down-time lane is legitimate even when what follows it is not. Withholding
  -- everything would be as wrong as assuming everything.
  local m = M.lanes(landed({ char = 0 }))
  local k = kinds(m)
  ok(k.downtime ~= nil, "a down-time lane is still projected")
  eq(k.downtime.frames, 10)
  eq(m.actionable.frames, nil, "but no total is offered")
end)

-- ---------------------------------------------------------------------
-- The generated tables agree with what was measured live
-- ---------------------------------------------------------------------

H.test("wakeup: the ROM tables carry the measured constants", function()
  local d = Rom.DECODED[0x039112]
  eq(d.slide, 24)
  eq(d.anims.getup.ticks, 25)
  eq(d.anims.roll_recovery.ticks, 20)
  eq(d.anims.roll_toward.ticks, 9)
  eq(d.anims.roll_away.ticks, 9)
  eq(Rom.AIRBORNE[0].launch, 34)
  eq(Rom.AIRBORNE[0].bounce, 11)
  eq(Rom.DOWNTIME.no_roll[73 + 1], 10)
  eq(Rom.DOWNTIME.roll_a[73 + 1], 9)
end)
