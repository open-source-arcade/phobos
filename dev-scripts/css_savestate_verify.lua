--[[
  Round-trip the savestate css_make_savestate.lua just produced.

  The maker verified P1 before SAVING; this loads the file back fresh and
  checks what a consumer will actually get. Dev.begin does all the work:
  load the state, then require P1=Morrigan in a live match with inputs
  responding -- if any of that fails, the savestate is mislabelled or stale
  and this fails in seconds naming the cause.

  RUN:
    lemalta test --lua /home/nbee/dev/anita/phobos/dev-scripts/css_savestate_verify.lua \
      --log css_savestate_verify.log --marker CSS_SSVERIFY_DONE --timeout 200
]]

local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "round-trip verify savestates/vsavj_p1_morrigan.fs",
  log = "css_savestate_verify.log",
  marker = "CSS_SSVERIFY_DONE",
  savestate = "savestates/vsavj_p1_morrigan.fs",
  require = { character = {[1] = "Morrigan"}, in_match = true, inputs = true },
}
if not run then return end
local log = run.log

-- Preconditions passing IS the verification; hold a few frames so the loaded
-- state is demonstrably running, not a frozen snapshot that happened to parse.
local frames = 0
emu.registerafter(function()
  frames = frames + 1
  if frames < 60 then return end
  Dev.check(run, GamePhase.in_match(1), "still in a live match 60 frames after load")
  Dev.check(run, Dev.character(1) == "Morrigan", "P1 still Morrigan 60 frames after load")
  Dev.finish(run)
  emu.registerafter(nil)
end)
