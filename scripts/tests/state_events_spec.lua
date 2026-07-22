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
