--[[
  Which values does Demitri's player+0x006 (the field 0x2FCC6's jump table
  at 0x2FCE0 actually dispatches on -- NOT +0x382, which is only the outer
  per-character selector) take during a real block, tick by tick? Needed
  before disassembling any specific case target: the 20 table entries were
  decoded straight from ROM data (dump_data, verified addresses), but WHICH
  of them the game actually visits during blockstun/recovery is an empirical
  question, not something to infer from address proximity -- that exact
  mistake (assuming code adjacent to a table is reached BY the table) is
  what went wrong with 0x270DC and, on a second look, with the code
  right after 0x2FCE0's table too.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/wakeup/investigate_substate_006.lua \
      --log investigate_substate_006.log \
      --marker SUBSTATE_006_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/wakeup/investigate_substate_006.log.

  EXPECT: SUMMARY: 2 passed, 0 failed -- "impact observed" and "substate_006
  changed at least once". The second is the non-vacuity check, and it is the
  one that matters: a field that never moves across a whole block produces an
  empty capture, which reads exactly like a clean run.

  READ THE TRANSITION LIST. player+0x006 is the field scripts/state/
  phase-model.lua and the defender-lane work both key off (0x006 == 2 is
  walking, 0 is pinned -- see scripts/probes/anim/verify_defender_lanes.lua),
  so the sequence of values through a real block is the output, not the count.

  `[OPEN]` -- no committed log sits beside this probe, so there is no recorded
  transition sequence to check a re-run against.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local base = MemoryMap.P1_BASE

local run = Dev.begin{
  title = "track player+0x006 (Demitri's real per-character substate) through a real block",
  log = "investigate_substate_006.log",
  marker = "SUBSTATE_006_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local function x_of(b) return memory.readword(b + P.X_POS) end
local function p1_facing() return memory.readbyte(base + P.FACING) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end
local function blocking_flag() return memory.readbyte(base + P.BLOCKING_OR_HIT_FLAG) end
local function substate_006() return memory.readbyte(base + 0x006) end

local phase = "close_distance"
local impact_tick = nil
local flag_leave_tick = nil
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
    if blockstun() ~= 0 then
      impact_tick = run.frame
      phase = "recovering"
      log(("# tick %d: IMPACT, substate_006=%d"):format(run.frame, substate_006()))
    end
  elseif phase == "recovering" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    local s6 = substate_006()
    local flag = blocking_flag()
    if #capture == 0 or capture[#capture].s6 ~= s6 then
      capture[#capture+1] = { rel = run.frame - impact_tick, s6 = s6, flag = flag }
    end
    if not flag_leave_tick and flag ~= 2 then flag_leave_tick = run.frame end
    if flag_leave_tick and (run.frame - flag_leave_tick) >= 10 then
      done = true
      log("# substate_006 value changes observed (rel, new value, blocking_flag at that tick):")
      for _, c in ipairs(capture) do
        log(("#   rel %3d  substate_006=%3d (0x%02X)  blocking_flag=%d"):format(c.rel, c.s6, c.s6, c.flag))
      end
      run.streams:emit("substate_006.result", { impact_tick = impact_tick, capture = capture })
      Dev.check(run, impact_tick ~= nil, "impact observed")
      Dev.check(run, #capture > 0, "substate_006 changed at least once")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
