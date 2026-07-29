--[[
  Control measurement for investigate_blockstun_actionable.lua's result.

  That capture found a 3-stage recovery: block-stun timer hits 0 (rel 28) ->
  BLOCKING_OR_HIT_FLAG leaves value 2 (rel 48, +20 ticks) -> AIR_STATE goes
  nonzero (rel 56, +8 more ticks). The last +8 could just be ordinary jump
  startup (leaving the ground isn't instant even from neutral idle), which
  would mean the AIR_STATE-based "actionable" gap overstates the real
  recovery lag by however many ticks a ROUTINE jump takes to leave the
  ground. This measures that baseline directly: from neutral idle (no prior
  hit/block), hold "up" and count ticks until AIR_STATE != 0.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local run = Dev.begin{
  title = "baseline: ticks from neutral idle to AIR_STATE!=0 on a jump input",
  log = "investigate_jump_startup_baseline.log",
  marker = "JUMP_BASELINE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local P = MemoryMap.Player

local function air_state() return memory.readbyte(MemoryMap.P1_BASE + P.AIR_STATE) end

-- Let the state from savestate load settle a few ticks with no input first,
-- confirming truly neutral/idle (not mid-animation from the load itself).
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
    pcall(joypad.set, {[keys1.up] = true})
    if not first_air_tick and air_state() ~= 0 then
      first_air_tick = run.frame
    end
    if first_air_tick or (run.frame - jump_start_tick) > 60 then
      done = true
      if first_air_tick then
        log(("# jump pressed at tick %d, AIR_STATE went nonzero at tick %d -- "
             .. "baseline jump-startup latency = %d tick(s)")
              :format(jump_start_tick, first_air_tick, first_air_tick - jump_start_tick))
      else
        log("# AIR_STATE never went nonzero within 60 ticks of holding UP -- jump input may not be registering")
      end
      Dev.check(run, first_air_tick ~= nil, "jump produced AIR_STATE!=0 within 60 ticks")
      Dev.finish(run)
    end
  end
end)
