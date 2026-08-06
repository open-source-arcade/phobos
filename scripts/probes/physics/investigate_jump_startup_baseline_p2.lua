--[[
  Same measurement as investigate_jump_startup_baseline.lua, but for P2
  (Morrigan) -- don't assume Demitri's 9-tick baseline applies to a
  different character before using it to interpret P2's own
  recovery-to-actionable timing.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/physics/investigate_jump_startup_baseline_p2.lua \
      --log investigate_jump_startup_baseline_p2.log \
      --marker JUMP_BASELINE_P2_DONE --timeout 200

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/physics/investigate_jump_startup_baseline_p2.log.

  THE P2 (MORRIGAN) SIDE of investigate_jump_startup_baseline.lua. It loads the
  same vsavj_p1_demitri.fs -- that state is Demitri vs Morrigan, so P2 IS
  Morrigan and no second savestate is needed. It also carries only the
  reachability check, not the 0 < latency < 30 range check its P1 sibling has.

  EXPECT: SUMMARY: 1 passed, 0 failed -- "jump produced AIR_STATE!=0 within 60
  ticks". Read the latency out of the log body; the assertion does not bound
  it, so an absurd value passes.

  WHAT TO COMPARE IT AGAINST, from docs/game-loop.md `[MEASURED]`: prejump is
  4 ticks for 14 of 15 characters (3 for Anakaris) in ROLLOUT-denominated
  terms, and the live figure is one tick higher because joypad.set from the
  tick hook lands on the following tick's BufferInput. So a live Morrigan
  should read 5, matching Demitri -- this pair of probes exists to check that
  the two sides of the same savestate agree, and a DISAGREEMENT between P1 and
  P2 is the finding, not the absolute number.

  `[OPEN]` -- no committed log sits beside either probe, so the 5/5 agreement
  above is derived from the cast sweep, not observed from these two runs.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local run = Dev.begin{
  title = "baseline: ticks from neutral idle to AIR_STATE!=0 for P2 (Morrigan) on a jump input",
  log = "investigate_jump_startup_baseline_p2.log",
  marker = "JUMP_BASELINE_P2_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local keys2 = joypadKeys.discover(log, 2)
local P = MemoryMap.Player

local function air_state() return memory.readbyte(MemoryMap.P2_BASE + P.AIR_STATE) end

local SETTLE_TICKS = 30
local jump_start_tick = nil
local first_air_tick = nil
local phase = "settle"

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local done = false
frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1

  if phase == "settle" then
    pcall(joypad.set, {})
    if run.frame >= SETTLE_TICKS then
      phase = "jump"
      jump_start_tick = run.frame + 1
      log(("# tick %d: settled (AIR_STATE=%d) -- pressing UP from next tick"):format(run.frame, air_state()))
    end
  elseif phase == "jump" then
    pcall(joypad.set, {[keys2.up] = true})
    if not first_air_tick and air_state() ~= 0 then
      first_air_tick = run.frame
    end
    if first_air_tick or (run.frame - jump_start_tick) > 60 then
      done = true
      if first_air_tick then
        log(("# P2 jump pressed at tick %d, AIR_STATE went nonzero at tick %d -- "
             .. "baseline jump-startup latency = %d tick(s)")
              :format(jump_start_tick, first_air_tick, first_air_tick - jump_start_tick))
      else
        log("# AIR_STATE never went nonzero within 60 ticks of holding UP")
      end
      Dev.check(run, first_air_tick ~= nil, "jump produced AIR_STATE!=0 within 60 ticks")
      Dev.finish(run)
    end
  end
end)
