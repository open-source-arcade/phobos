-- Smoke: does framedata still LOAD and observe? It is required at startup
-- (hooks/register-start.lua), so a load failure breaks the whole trainer.
-- Run (the rig must be EMPTY first -- `lemalta status`):
--
--     lemalta test --alongside \
--       --lua scripts/probes/engine/verify_framedata_loads.lua \
--       --log framedata_loads.log --marker SMOKE_DONE --timeout 120
--
-- `--log` is a BARE FILENAME on purpose: lemalta resolves it beside the script
-- (lemalta.py:4887-4892), which is where FBNeo's chdir() puts it.
-- Log lands at scripts/probes/engine/framedata_loads.log.
--
-- EXPECT, and this one HAS a committed log to cite -- scripts/probes/engine/
-- framedata_loads.log, 2026-08-05 19:20, `[MEASURED]`:
--
--     # ok   scripts.trainers.framedata requires cleanly: ok
--     # ok   figure.lua is reachable from the trainer's context
--     # ok   Figure.of resolves against live speed=0 at=92
--     live: 20 ticks -> 20 frames (0 skipped) | 20t/20f [ROM]
--     SUMMARY: 3 passed, 0 failed
--
-- The `20 ticks -> 20 frames (0 skipped)` line is speed-dependent and NOT a
-- fixed expectation: harnesses pin game_speed to 0, where every tick is drawn,
-- so 0 skipped is what pinning produces rather than a property of Figure.of.
-- The check that must hold at any speed is the third one -- Figure.of resolving
-- against the LIVE speed/counter pair rather than a constant, which is the part
-- no offline spec can cover.
--
-- FAIL LOOKS LIKE: a require error named in check 1 or 2 (framedata is required
-- at startup by hooks/register-start.lua, so that breaks the whole trainer, not
-- just this probe), or `fig == nil` from a speed/counter pair Figure.of does not
-- handle -- which is a real gap, since the value came from live memory.

local Dev = require 'scripts.dev.harness'
local run = Dev.begin{ title = "framedata loads and its Figure wiring is reachable",
                       log = "framedata_loads.log", marker = "SMOKE_DONE" }
if not run then return end

local ok, mod = pcall(require, 'scripts.trainers.framedata')
Dev.check(run, ok, "scripts.trainers.framedata requires cleanly: " .. tostring(not ok and mod or "ok"))

local ok2, Figure = pcall(require, 'scripts.state.figure')
Dev.check(run, ok2 and type(Figure.of) == "function", "figure.lua is reachable from the trainer's context")

-- The conversion the wiring depends on, exercised against the LIVE cycle phase
-- rather than a constant -- that is the part no offline spec can cover.
local Frameskip = require 'scripts.state.frameskip'
local speed = memory.readbyte(Frameskip.SPEED_ADDR)
local at    = memory.readbyte(Frameskip.COUNTER_ADDR)
local fig   = Figure.of(20, speed, at)
Dev.check(run, fig ~= nil,
  ("Figure.of resolves against live speed=%d at=%d"):format(speed, at))
if fig then
  run.log(("live: 20 ticks -> %d frames (%d skipped) | %s")
          :format(fig.frames, #fig.skipped, Figure.describe(fig)))
end
Dev.finish(run)
