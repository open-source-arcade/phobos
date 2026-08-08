--[[
  Guards scripts/dev/timeline.lua.

  What is pinned here is the part that must work with NO emulator: normalisation
  (which rejects the two mistakes that produce a hanging run), the dry-run plan
  (the whole point of the feature -- a plan you cannot read is not a plan), and
  result rendering. The tick driver itself is verified live, by
  investigate_move_advantage_sweep.lua reproducing its committed numbers, since
  a stub cannot tell you whether the per-tick ORDER matches what the game does.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local Dev = require("scripts.dev.harness")
local Timeline = require("scripts.dev.timeline")

local function lines_of(spec)
  local out = {}
  Timeline.plan(spec, function(s) out[#out + 1] = s end)
  return out, table.concat(out, "\n")
end

-- Deliberately defaults no `desc`: several tests below turn on what an
-- undescribed gate does, and a default would mask it.
local function phase(over)
  local p = { name = "p", until_ = function() return true end, timeout = 10 }
  for k, v in pairs(over or {}) do p[k] = v end
  return p
end

H.test("timeline: a phase with no until_ is refused, not run", function()
  -- A phase with no exit condition can only be left by timing out, which reads
  -- as "the game did not do the thing" rather than "the probe never asked".
  local okc, err = pcall(Timeline.normalize,
    { name = "t", phases = { { name = "forever", timeout = 10 } } })
  eq(okc, false, "must refuse rather than accept")
  ok(tostring(err):find("until_ is mandatory", 1, true) ~= nil)
end)

H.test("timeline: a phase with no timeout is refused", function()
  local okc, err = pcall(Timeline.normalize,
    { name = "t", phases = { { name = "ungated", until_ = function() end } } })
  eq(okc, false)
  ok(tostring(err):find("timeout is mandatory", 1, true) ~= nil)
end)

H.test("timeline: the plan lists phases in order, with gate and timeout", function()
  local _, blob = lines_of{
    name = "t",
    reps = {"lp", "mp"},
    phases = {
      phase{name = "settle", until_ = Dev.after_ticks(3), timeout = 60},
      phase{name = "close", hold = {"right"}, desc = "|dx| <= 36", timeout = 300},
    },
  }
  ok(blob:find("timeline: 2 phases x 2 reps (lp, mp)", 1, true) ~= nil,
     "header names the phase and rep counts")
  ok(blob:find("1. settle", 1, true) ~= nil)
  ok(blob:find("2. close", 1, true) ~= nil)
  ok(blob:find("after_ticks(3)", 1, true) ~= nil,
     "a tick-count gate renders as itself, not as an anonymous number")
  ok(blob:find("P1:right", 1, true) ~= nil, "held roles are visible")
  ok(blob:find("|dx| <= 36", 1, true) ~= nil)
  ok(blob:find("timeout 300", 1, true) ~= nil)
  -- Ordering is the thing a reader checks in seconds; assert it explicitly.
  ok(blob:find("1. settle", 1, true) < blob:find("2. close", 1, true))
end)

H.test("timeline: the plan says so when a gate cannot be read", function()
  -- An undescribed predicate renders as "<predicate @file:12>". Printing that
  -- and calling the plan done would defeat the feature quietly.
  local _, blob = lines_of{
    name = "t", phases = { phase{desc = false} },
  }
  ok(blob:find("<predicate @", 1, true) ~= nil, "falls back to a source location")
  ok(blob:find("1 gate is undescribed", 1, true) ~= nil,
     "and says the plan is not fully reviewable")
end)

H.test("timeline: planning touches no emulator global", function()
  -- The dry run's entire value is running with no FBNeo, no ROM, no window.
  -- Stub the host globals with tripwires and confirm none is reached.
  local touched = {}
  local saved = {}
  for _, name in ipairs{"memory", "joypad", "savestate", "emu", "cpu"} do
    saved[name] = rawget(_G, name)
    _G[name] = setmetatable({}, {__index = function(_, k)
      touched[#touched + 1] = name .. "." .. tostring(k)
      return function() end
    end})
  end
  lines_of{
    name = "t",
    phases = { phase{name = "a", until_ = Dev.after_ticks(2), desc = nil, timeout = 5},
               phase{name = "b", hold = {"lp"}, timeout = 5} },
  }
  -- RESTORE OVER THE NAME LIST, NOT OVER `saved`. `pairs()` never visits a nil
  -- value, and offline every one of these globals IS nil before the stub -- so
  -- `for name, v in pairs(saved)` restored NOTHING and left five catch-all
  -- tripwires installed in _G for every spec registered after this one. They
  -- answer any key with a function, so a later spec asking "does this build
  -- have emu.<anything>" got "yes, and it is callable".
  -- `[MEASURED 2026-08-08]` transport_spec's "step refuses on a build without
  -- the binding" passed alone and failed in the suite for exactly this reason.
  -- It is the same nil-in-pairs trap hotkey_bindings_spec's fixture documents.
  for _, name in ipairs{"memory", "joypad", "savestate", "emu", "cpu"} do
    _G[name] = saved[name]
  end
  eq(#touched, 0, "plan reached: " .. table.concat(touched, ", "))
end)

H.test("timeline: after_ticks fires only once the count is reached", function()
  local g = Dev.after_ticks(3)
  eq(g.desc, "after_ticks(3)")
  eq(g.pred{phase_tick = 0}, false)
  eq(g.pred{phase_tick = 2}, false)
  eq(g.pred{phase_tick = 3}, true, "fires at exactly the requested count")
  eq(g.pred{phase_tick = 4}, true)
end)

H.test("timeline: hold rendering covers list, computed and none", function()
  local _, blob = lines_of{
    name = "t",
    phases = {
      phase{name = "none"},
      phase{name = "list", hold = {"down", "right"}},
      phase{name = "fn",   hold = function() return {} end},
      phase{name = "both", hold = {"lp"}, hold2 = {"up"}},
      phase{name = "said", hold = function() return {} end, hold_desc = "P1:<rep> (4tk)"},
    },
  }
  ok(blob:find("down+right", 1, true) ~= nil, "a multi-role hold shows both")
  ok(blob:find("P1:<computed>", 1, true) ~= nil, "a computed hold says so")
  ok(blob:find("P1:lp P2:up", 1, true) ~= nil, "two players render separately")
  ok(blob:find("P1:<rep> (4tk)", 1, true) ~= nil, "hold_desc wins when given")
end)

H.test("timeline: results render as an aligned table in the given column order", function()
  local out = {}
  local log = function(s) out[#out + 1] = s end
  Timeline.render_results(
    { { rep = "lp", startup = 8, atkrecov = 18, hitstun = 30, advantage = 12 },
      { rep = "mp", startup = 10, atkrecov = 22, hitstun = 34, advantage = 12 } },
    { columns = {"rep", "startup", "atkrecov", "hitstun", "advantage"},
      fmt = { advantage = function(v) return ("%+d"):format(v) end } },
    log)
  local blob = table.concat(out, "\n")
  ok(blob:find("rep", 1, true) ~= nil and blob:find("advantage", 1, true) ~= nil,
     "a header row names the columns")
  ok(blob:find("+12", 1, true) ~= nil, "fmt is applied")
  -- Header and body must line up, or the table is harder to read than the raw
  -- values it replaced.
  eq(#out[1], #out[2], "header and first row are the same width")
  eq(#out[2], #out[3], "rows are the same width")
end)

H.test("timeline: a timed-out rep renders the phase AND the gate's value", function()
  -- "phase close_distance timed out; |dx| was 84, needed <= 36" is the message
  -- that saves the next session. "TIMED OUT" is the one that costs it.
  local out = {}
  Timeline.render_results(
    { { rep = "hp", timed_out = true, phase = "close_distance",
        gate_value = "|dx| was 84, needed <= 36" } },
    { columns = {"rep"} },
    function(s) out[#out + 1] = s end)
  local blob = table.concat(out, "\n")
  ok(blob:find("close_distance", 1, true) ~= nil, "names the phase that stalled")
  ok(blob:find("|dx| was 84, needed <= 36", 1, true) ~= nil,
     "and the gate's actual value against what it needed")
end)

H.test("timeline: an aborted rep renders its reason", function()
  local out = {}
  Timeline.render_results(
    { { rep = "lp", abort = "WHIFFED (no hit registered)" } },
    { columns = {"rep"} },
    function(s) out[#out + 1] = s end)
  ok(table.concat(out, "\n"):find("WHIFFED", 1, true) ~= nil)
end)

H.test("timeline: the timeout line names the phase, the budget and the gate", function()
  local line = Timeline.timeout_line("close_distance", 300, "|dx| <= 36",
                                     "|dx| was 84, needed <= 36")
  ok(line:find("phase 'close_distance' timed out after 300 ticks", 1, true) ~= nil,
     "the phase name and its budget, so the reader knows WHICH gate stalled")
  ok(line:find("|dx| <= 36", 1, true) ~= nil, "what the gate was waiting for")
  ok(line:find("|dx| was 84", 1, true) ~= nil, "and what it actually saw")
end)

H.test("timeline: a gate with no readable value still names the phase", function()
  -- gate_value is optional, and a nil one must not append a dangling ", nil".
  local line = Timeline.timeout_line("impossible", 20, "some gate", nil)
  ok(line:find("phase 'impossible' timed out after 20 ticks", 1, true) ~= nil)
  eq(line:find("nil", 1, true), nil, "an absent gate value appends nothing")
end)

--[[ THE PROBE WHOSE ENTIRE PASS CONDITION IS TWO GREPS.

  scripts/probes/engine/verify_impossible_gate.lua is supposed to FAIL, and what
  it asserts is the CONTENT of the failure -- via two `grep -q` in its header,
  run in the shell after lemalta. Nothing checked that those greps matched what
  the code emits, and one of them did not: it searched for "no distance is
  negative" while the gate emits "no distance is EVER negative". One word. The
  documented pass condition could therefore never be met, by a correct run or an
  incorrect one, which makes it exactly as uninformative as a check that cannot
  fail.

  This is that coupling, made testable, and NOTHING HERE IS RESTATED. Both
  sides are read out of the probe: the grep strings out of its header, and the
  phase's name/desc/timeout/gate_value out of its Lua. A copy in this file would
  be one more thing that can drift, and drift is the entire defect -- an earlier
  version of this test did restate the gate_value, and it passed happily when
  that text was changed in the probe, which is exactly the hole it exists to
  plug.

  The extraction is pattern-matched, so a big reformatting of the probe can
  break it. That FAILS LOUDLY with the field it could not find, which is the
  right outcome: it means someone should look at whether the greps still hold.
]]
local PROBE = "scripts/probes/engine/verify_impossible_gate.lua"

H.test("timeline: the impossible-gate line contains what its header greps for", function()
  -- Read from the checkout root, which is where run.lua's package.path says the
  -- suite runs from. A missing file FAILS rather than skipping: a check that
  -- quietly does nothing is the exact shape this test exists to catch.
  local fh = io.open(PROBE, "rb")
  ok(fh ~= nil, "cannot read " .. PROBE .. " -- run the suite from the checkout root")
  if not fh then return end
  local src = fh:read("*a"); fh:close()

  -- The header's pass condition, as written.
  local greps = {}
  for s in src:gmatch('grep %-q "([^"]+)"') do greps[#greps + 1] = s end
  eq(#greps, 2, "the header must still carry exactly its two grep assertions")

  -- The phase, as written. Scoped to the `phases` table so the outer
  -- `name = "impossible_gate"` cannot be picked up instead of the phase's own.
  local phases_src = src:match("phases%s*=%s*(%b{})")
  ok(phases_src ~= nil, "could not find the phases table in " .. PROBE)
  if not phases_src then return end

  local pname = phases_src:match('name%s*=%s*"([^"]+)"')
  local pdesc = phases_src:match('desc%s*=%s*"([^"]+)"')
  local ptimeout = tonumber(phases_src:match("timeout%s*=%s*(%d+)"))
  local gvfmt = phases_src:match('gate_value%s*=%s*function.-%("([^"]+)"%)')
  ok(pname and pdesc and ptimeout and gvfmt,
     "could not read the phase's name/desc/timeout/gate_value out of " .. PROBE
     .. " -- if it was reformatted, re-check the header's greps by hand")
  if not (pname and pdesc and ptimeout and gvfmt) then return end

  -- The line that phase actually produces on timeout. 174 is arbitrary: the
  -- greps deliberately assert the message SHAPE, not a distance.
  local line = Timeline.timeout_line(pname, ptimeout, pdesc, gvfmt:format(174))

  for i, g in ipairs(greps) do
    ok(line:find(g, 1, true) ~= nil,
       ("grep %d in %s's header does not match the line the probe emits: %q")
         :format(i, PROBE, g))
  end

  -- AND THE OLD SPELLING MUST STAY BROKEN, so a "helpful" revert to the short
  -- phrase is caught rather than quietly reinstated.
  eq(line:find("no distance is negative", 1, true), nil,
     "the phrase the header used to grep for is genuinely absent from the line")
end)
