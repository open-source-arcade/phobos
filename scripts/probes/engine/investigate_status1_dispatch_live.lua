--[[
  Most basic check, done last rather than first (should have been first):
  does 0x026144 (the Status1==2 case, statically JSR-ing through 0xBD3FA
  indexed by player+0x382) actually EXECUTE during a real block? Everything
  built on top of this (0x2FCC6, the 0x2FCE0 sub-dispatch) assumed yes
  without live confirmation -- and the follow-up hook on 0x2FCD6 never
  fired once, which means either 0x2FCC6 is never reached, or code flow
  never even gets to 0x026144 the way assumed. Checking the foundation.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/engine/investigate_status1_dispatch_live.lua \
      --log investigate_status1_dispatch_live.log \
      --marker STATUS1_DISPATCH_LIVE_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/engine/investigate_status1_dispatch_live.log.

  EXPECT: the two checks are "impact observed" and "at least one dispatch site
  fired" -- and the SECOND ONE IS EXPECTED TO FAIL, which makes this probe
  unusual and makes a naive "SUMMARY: 2 passed" the suspicious result.

  docs/game-loop.md, `[MEASURED]` via investigate_block_entry_singlestep.lua:
  the Status1 dispatch chain at 0x026144 does NOT fire when
  BLOCKING_OR_HIT_FLAG becomes 2 -- 217 exec-hook events over the capture
  window, zero of them 0x026144. The flag is set from collision/hit-application
  code instead, and the dispatch chain only READS it afterwards.

  So: "impact observed" passing and the dispatch check FAILING with 0 events
  is the result consistent with the current RE. If a run reports firings at
  0x026144, that contradicts docs/game-loop.md and is the finding -- confirm
  the hook is filtered to the right player before writing it up, because an
  unfiltered hook counts P2's and every object's traffic too.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local base = MemoryMap.P1_BASE

local run = Dev.begin{
  title = "does 0x026144 (Status1==2 dispatch) actually execute during a real block?",
  log = "investigate_status1_dispatch_live.log",
  marker = "STATUS1_DISPATCH_LIVE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local events = {}
local h1 = cpu.setbreak(0x026144, "exec", function(address, kind, value, pc)
  local oka6, a6 = pcall(cpu.getregister, "a6")
  events[#events+1] = { tick = run.frame, site = "0x026144", a6 = oka6 and a6 or nil }
end)
local h2 = cpu.setbreak(0x02244C, "exec", function(address, kind, value, pc)
  local oka6, a6 = pcall(cpu.getregister, "a6")
  local okd0, d0 = pcall(cpu.getregister, "d0")
  events[#events+1] = { tick = run.frame, site = "0x02244C", a6 = oka6 and a6 or nil, d0 = okd0 and d0 or nil }
end)
log(("# armed 0x026144: %s, 0x02244C: %s"):format(tostring(h1 ~= nil), tostring(h2 ~= nil)))

local function x_of(b) return memory.readword(b + P.X_POS) end
local function p1_facing() return memory.readbyte(base + P.FACING) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end
local function blocking_flag() return memory.readbyte(base + P.BLOCKING_OR_HIT_FLAG) end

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
    pcall(cpu.clearbreak, h1); pcall(cpu.clearbreak, h2)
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
      log(("# %d event(s) recorded (impact tick %d):"):format(#events, impact_tick))
      local shown = 0
      for _, e in ipairs(events) do
        if shown < 40 then
          log(("#   tick %d (rel %d): site=%s a6=0x%06X%s"):format(
                e.tick, e.tick - impact_tick, e.site, e.a6 or 0,
                e.d0 and (" d0=" .. e.d0) or ""))
          shown = shown + 1
        end
      end
      run.streams:emit("status1_dispatch_live.result", { impact_tick = impact_tick, events = events })
      pcall(cpu.clearbreak, h1); pcall(cpu.clearbreak, h2)
      Dev.check(run, impact_tick ~= nil, "impact observed")
      Dev.check(run, #events > 0, "at least one dispatch site fired")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
