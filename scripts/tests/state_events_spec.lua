--[[
  Guards the state-events migration to the lean reactive core.

  state-events is the frame-cadence delta bus every tracker subscribes to.
  It has no host-global deps (push just forwards a table), so its bus can
  be driven directly off-emulator.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local SE = require("./scripts/core/state-events")
SE.registerStart() -- builds StateEvents.deltas[key] for the tracked fields

local function push(tbl) SE.push(tbl) end

H.test("state-events: delta reflects current/previous for a tracked field", function()
  push({ p1_guarding = false, frame = 1 })
  push({ p1_guarding = true, frame = 2 })
  local d = SE.deltas["p1_guarding"]:getValue()
  eq(d.current, true)
  eq(d.previous, false)
  eq(d.frame, 2)
end)

H.test("state-events: subscribers fire on push (tracker path)", function()
  local seen
  SE.deltas["p1_is_dashing"]:subscribe(function(v) seen = v end)
  push({ p1_is_dashing = false })
  push({ p1_is_dashing = true })
  ok(seen ~= nil)
  eq(seen.current, true)
  eq(seen.previous, false)
end)

H.test("state-events: latest() returns the full current snapshot", function()
  push({ p1_guarding = true, p1_in_air = false, frame = 9 })
  local snap = SE.latest()
  eq(snap.p1_guarding, true)
  eq(snap.p1_in_air, false)
  eq(snap.frame, 9)
end)

H.test("state-events: every tracked field has a delta subject", function()
  -- a representative sample of TRACKED_FIELDS
  for _, k in ipairs({ "p1_facing", "p2_guarding", "p1_pushback_timer",
                       "p1_is_attacking", "p1_tech_hit" }) do
    ok(SE.deltas[k] ~= nil, "missing delta for " .. k)
  end
end)

H.test("state-events: an untracked field lazily gets a delta subject on first access", function()
  push({ some_new_driver_field = false, frame = 20 })
  push({ some_new_driver_field = true, frame = 21 })
  local d = SE.deltas["some_new_driver_field"]:getValue()
  eq(d.current, true)
  eq(d.previous, false)
  eq(d.frame, 21)
end)

H.test("state-events: a lazily-created delta subject seeds from existing history, not just future pushes", function()
  push({ another_new_field = "a", frame = 30 })
  push({ another_new_field = "b", frame = 31 })
  -- first access happens AFTER both pushes above -- must still see them.
  local d = SE.deltas["another_new_field"]:getValue()
  eq(d.current, "b")
  eq(d.previous, "a")
end)

H.test("state-events: repeated access to the same lazily-created key returns the same delta subject", function()
  local first = SE.deltas["yet_another_field"]
  local second = SE.deltas["yet_another_field"]
  ok(first == second, "expected the same delta subject on repeated access")
end)
