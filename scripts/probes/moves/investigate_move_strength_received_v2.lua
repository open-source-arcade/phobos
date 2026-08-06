--[[
  Follow-up to investigate_move_strength_received.lua: reading
  P1_BASE+0x059 at the exact impact tick showed 0 for lp/mp/hp alike --
  either it's written a tick or two later, or the known P1/P2-base swap
  quirk (timers.lua's "the P1-labeled read actually uses P2_BASE and vice
  versa") applies here too. Checks BOTH bases, for several ticks around
  impact, for one strength (lp) first to see which one actually carries a
  nonzero/varying value before repeating across strengths.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/moves/investigate_move_strength_received_v2.lua \
      --log investigate_move_strength_received_v2.log \
      --marker MOVE_STRENGTH_V2_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/moves/investigate_move_strength_received_v2.log.

  ITS SUMMARY LINE CANNOT FAIL -- the final assertion is `Dev.check(run, true,
  "captured around impact")`. The early exit DOES fail honestly ("impact
  observed"), so a run that never connects is caught; a run that connects and
  captures nothing useful is not.

  EXPECT, judged on the LOG BODY: an "# impact at tick N" line, then a nine-row
  table (rel 0..8) with both columns present:

      # rel  P1_BASE+0x59  P2_BASE+0x59

  BOTH COLUMNS ARE THE POINT. This probe exists because reading one base cannot
  tell the attacker's record from the defender's -- if only one column moves,
  that identifies the owner, and if both move the field is not what the name
  says. A table of eighteen zeroes is a null result, not a pass, and the
  SUMMARY will call it a pass anyway.

  `[OPEN]` -- no committed log sits beside this probe, and only lp is driven
  (the header's own scope), so nothing here generalises across strengths.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute

local run = Dev.begin{
  title = "check both P1_BASE/P2_BASE + 0x059 around impact, for lp",
  log = "investigate_move_strength_received_v2.log",
  marker = "MOVE_STRENGTH_V2_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local function x_of(base) return memory.readword(base + P.X_POS) end
local function p1_facing() return memory.readbyte(MemoryMap.P1_BASE + P.FACING) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end

local phase = "close_distance"
local impact_tick = nil
local p2_ticks_left = 0
local capture = {}
local done = false
local TICKS_MAX = 900

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log("# TIMEOUT")
    Dev.check(run, false, "impact observed")
    Dev.finish(run)
    return
  end

  local set = {}
  if phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "blocking"; p2_ticks_left = 4 end
  elseif phase == "blocking" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_ticks_left <= 0 and (run.frame % 20) == 0 then p2_ticks_left = 4 end
    if p2_ticks_left > 0 then
      set[keys2.lp] = true
      p2_ticks_left = p2_ticks_left - 1
    end
    if blockstun() ~= 0 and not impact_tick then
      impact_tick = run.frame
    end
    if impact_tick then
      capture[#capture+1] = {
        rel = run.frame - impact_tick,
        p1 = memory.readbyte(MemoryMap.P1_BASE + 0x059),
        p2 = memory.readbyte(MemoryMap.P2_BASE + 0x059),
      }
      if run.frame - impact_tick >= 8 then
        done = true
        log(("# impact at tick %d"):format(impact_tick))
        log("# rel  P1_BASE+0x59  P2_BASE+0x59")
        for _, c in ipairs(capture) do
          log(("#  %3d  %12d  %12d"):format(c.rel, c.p1, c.p2))
        end
        Dev.check(run, true, "captured around impact")
        Dev.finish(run)
      end
    end
  end
  pcall(joypad.set, set)
end)
