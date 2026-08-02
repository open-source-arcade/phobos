--[[
  End-to-end check of the training-mode char-select driver
  (scripts/state/char-select.lua) -- the same module the Matchup menu
  calls, ticked the same way hooks/register-after.lua ticks it, minus the
  menu. Requests Felicia vs Sasquatch (never picked by any harness before)
  and verifies who loads.

  RUN:
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_feature_check.lua \
      --log css_feature_check.log --marker CSS_FEATURE_DONE --timeout 200
]]

local Dev        = require 'scripts.dev.harness'
local CharSelect = require 'scripts.state.char-select'
local GamePhase  = require 'scripts.state.game-phase'

local run = Dev.begin{
  title = "char-select driver: request Felicia vs Sasquatch, tick, verify",
  log = "css_feature_check.log",
  marker = "CSS_FEATURE_DONE",
  require = { in_match = true, inputs = true },
}
if not run then return end
local log = run.log

Dev.check(run, not CharSelect.active(), "driver starts idle")
Dev.check(run, CharSelect.request(0x07, 0x0A), "request accepted")
Dev.check(run, not CharSelect.request(0x01, 0x05), "second request refused while busy")

local frames = 0
emu.registerafter(function()
  run.frame = run.frame + 1
  frames = frames + 1
  CharSelect.tick()

  if not CharSelect.active() and frames > 60 then
    log("# driver went idle after " .. frames .. " frames: " .. CharSelect.status())
    Dev.check(run, GamePhase.in_match(1), "ended in a live match")
    Dev.check(run, Dev.character(1) == "Felicia",
      string.format("P1 is %s (wanted Felicia)", tostring(Dev.character(1))))
    Dev.check(run, Dev.character(2) == "Sasquatch",
      string.format("P2 is %s (wanted Sasquatch)", tostring(Dev.character(2))))
    Dev.finish(run)
    emu.registerafter(nil)
  elseif frames > 6000 then
    log("# driver never went idle: " .. CharSelect.status())
    Dev.check(run, false, "driver completed within 6000 frames")
    Dev.finish(run)
    emu.registerafter(nil)
  end
end)
