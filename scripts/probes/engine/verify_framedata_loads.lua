-- Smoke: does framedata still LOAD and observe? It is required at startup
-- (hooks/register-start.lua), so a load failure breaks the whole trainer.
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
