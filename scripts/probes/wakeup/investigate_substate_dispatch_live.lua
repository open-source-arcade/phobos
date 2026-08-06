--[[
  Ground truth for what 0x2FCD6 (the JSR inside Demitri's real per-character
  handler, 0x2FCC6) actually jumps to for each observed player+0x006 value
  (0, 2, 4 -- confirmed live by investigate_substate_006.lua). Computing this
  by hand from the table at 0x2FCE0 produced an ODD (invalid) address for
  state 2, which means the indexing assumption (byte value used directly,
  unscaled, as a word-table byte offset) is wrong somewhere -- possibly
  because MOVE.B 0x6(a6),D0 only touches D0's low byte, leaving its upper
  bits (which feed the D0.W index in the JSR's addressing mode) as whatever
  was there before, not necessarily zero. Rather than keep guessing the
  arithmetic, this hooks 0x2FCD6 itself (exec) and reads d0/d1/a6 at the
  exact moment of the jump, computing the target FBNeo actually uses.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/wakeup/investigate_substate_dispatch_live.lua \
      --log investigate_substate_dispatch_live.log \
      --marker SUBSTATE_DISPATCH_LIVE_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/wakeup/investigate_substate_dispatch_live.log.

  EXPECT: SUMMARY: 2 passed, 0 failed -- "impact observed" and "dispatch hook
  fired at least once". Zero firings is the failure this probe exists to
  distinguish from health: an unarmed cpu.setbreak and a genuinely never-taken
  branch produce the same empty log otherwise.

  THE OUTPUT IS THE TARGET TABLE: for each observed player+0x006 value, the
  real jump target read at 0x2FCD6. Cross-check any entry against the existing
  RE before believing it -- `python3 tools/re_search.py <address>` and
  tools/jump_tables.py cover this dispatcher, and gate 1 applies: a target this
  probe "discovers" is very likely already labelled.

  `[OPEN]` -- no committed log sits beside this probe, so no target table from
  a previous run is recorded here to compare against.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local base = MemoryMap.P1_BASE

local run = Dev.begin{
  title = "read the real jump target at 0x2FCD6 for each observed player+0x006 value",
  log = "investigate_substate_dispatch_live.log",
  marker = "SUBSTATE_DISPATCH_LIVE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local events = {}
local handle = cpu.setbreak(0x2FCD6, "exec", function(address, kind, value, pc)
  local oka6, a6 = pcall(cpu.getregister, "a6")
  local okd0, d0 = pcall(cpu.getregister, "d0")
  local okd1, d1 = pcall(cpu.getregister, "d1")
  if oka6 and a6 == base then
    local target = nil
    if okd1 then
      local d1_16 = d1 % 0x10000
      local signed = (d1_16 >= 0x8000) and (d1_16 - 0x10000) or d1_16
      target = 0x2FCE0 + signed
    end
    events[#events+1] = {
      tick = run.frame, d0 = okd0 and d0 or nil, d1 = okd1 and d1 or nil, target = target,
    }
  end
end)
log(("# armed exec-hook on 0x2FCD6: %s"):format(tostring(handle ~= nil)))

local function x_of(b) return memory.readword(b + P.X_POS) end
local function p1_facing() return memory.readbyte(base + P.FACING) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end
local function blocking_flag() return memory.readbyte(base + P.BLOCKING_OR_HIT_FLAG) end
local function substate_006() return memory.readbyte(base + 0x006) end

local phase = "close_distance"
local impact_tick = nil
local flag_leave_tick = nil
local p2_ticks_left = 0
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
    pcall(cpu.clearbreak, handle)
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
    end
  elseif phase == "recovering" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if not flag_leave_tick and blocking_flag() ~= 2 then flag_leave_tick = run.frame end
    if flag_leave_tick and (run.frame - flag_leave_tick) >= 10 then
      done = true
      log(("# %d dispatch event(s) recorded (impact tick %d):"):format(#events, impact_tick))
      -- Only print the first occurrence of each distinct target, to keep
      -- this readable -- the state can dispatch through the same target
      -- for many consecutive ticks.
      local seen = {}
      for _, e in ipairs(events) do
        local key = e.target or -1
        if not seen[key] then
          seen[key] = true
          log(("#   tick %d (rel %d): d0=0x%X d1=0x%X -> target=0x%06X"):format(
                e.tick, e.tick - impact_tick, e.d0 or -1, e.d1 or -1, e.target or -1))
        end
      end
      run.streams:emit("substate_dispatch_live.result", { impact_tick = impact_tick, events = events })
      pcall(cpu.clearbreak, handle)
      Dev.check(run, impact_tick ~= nil, "impact observed")
      Dev.check(run, #events > 0, "dispatch hook fired at least once")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
