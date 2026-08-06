--[[
  Corrected re-run of investigate_blockstun_full_trace.lua. Two fixes:

  1. That trace used memory.registerwrite(addr, size, fn) and fetched
     cpu.getregister("pc") from INSIDE the callback -- which turned out to
     report the instruction AFTER the real write in both cases checked
     (0x027130's write reported as pc=0x027138; a "throw_invuln jumps to 5"
     write reported pc=0x02248C, which disassembles as the MIDDLE of a
     generic per-tick timer-decrement ladder -- not a plausible "set to 5"
     site, meaning that pc was misattributed too, most likely a CPU-prefetch
     artifact). cpu.setbreak(addr, "write", fn) documents its OWN pc
     argument as "the program counter... at the exact access, mid-frame" --
     that should be the accurate one. Using that instead here.

  2. The exec hooks on 0x270DC/0x270EC fired with inconsistent d1/d2 values
     within the same tick, and never checked WHICH object was executing
     (the a6 "self" pointer). If 0x270DC is shared code other objects also
     pass through, some firings could be unrelated noise. Now logs a6 too,
     and flags whether it matches P1_BASE.

  Also confirmed from the FIRST trace, worth carrying forward rather than
  re-deriving: the generic timer-decrement ladder at 0x02246E-0x0224xx
  (TST.B fieldN(A6) / BEQ skip / SUBQ.B #1,fieldN(A6), repeated per field)
  decrements 0x147 (INVULN_TIMER), 0x174, 0x143 (THROW_INVULN_TIMER), 0x158
  (== PA.P1_BLOCK_STUN_TIMER's per-player offset), 0x1AB, 0x15E (word),
  0x160, 0x162 -- ALL as one shared per-tick pass, once per object. This is
  almost certainly the "many timers" mechanism directly: one generic
  decrement-if-nonzero routine serving many named fields, not a bespoke
  per-timer implementation each.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/blockstun/investigate_blockstun_trace_v2.lua \
      --log investigate_blockstun_trace_v2.log \
      --marker BLOCKSTUN_TRACE_V2_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/blockstun/investigate_blockstun_trace_v2.log.

  EXPECT: SUMMARY: 2 passed, 0 failed -- a real block-stun impact was observed,
  and at least one event was recorded. The second check is the non-vacuity one:
  this version replaces memory.registerwrite's post-write pc with cpu.setbreak
  exec-hooks on the real write sites, so a run where no hook arms produces an
  empty event list and still completes cleanly.

  WHAT DISTINGUISHES IT FROM v1 IS THE a6 IDENTITY. Each event carries the a6
  register, which is the player struct the write is acting on -- the whole
  point of the correction, since v1 could not tell P1's writes from P2's. An
  event stream where every a6 is identical, or where a6 matches neither
  P1_BASE nor P2_BASE, means the identity read is wrong and no attribution in
  the capture can be trusted.

  `[OPEN]` -- no committed log sits beside this probe, so there is no measured
  event count or site list to compare a re-run against.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local base = MemoryMap.P1_BASE

local run = Dev.begin{
  title = "corrected defender-side trace: real write PCs (cpu.setbreak) + a6 identity",
  log = "investigate_blockstun_trace_v2.log",
  marker = "BLOCKSTUN_TRACE_V2_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local events = {}
local function record(kind, detail)
  events[#events + 1] = { tick = run.frame, kind = kind, detail = detail }
end

-- ---- timer write-hooks via cpu.setbreak (accurate mid-frame pc) ----
local TIMER_WATCHES = {
  { name = "block_stun",    addr = PA.P1_BLOCK_STUN_TIMER },
  { name = "throw_invuln",  addr = base + P.THROW_INVULN_TIMER },
  { name = "invuln",        addr = base + P.INVULN_TIMER },
  { name = "pushback",      addr = base + P.PUSHBACK_TIMER },
  { name = "blocking_flag", addr = base + P.BLOCKING_OR_HIT_FLAG },
  { name = "substate_382",  addr = base + 0x382 },
}
local write_handles = {}
local timer_hooks_armed = 0
for _, w in ipairs(TIMER_WATCHES) do
  local handle, err = cpu.setbreak(w.addr, "write", function(address, kind, value, pc)
    local oka6, a6 = pcall(cpu.getregister, "a6")
    record("write", {
      name = w.name, pc = pc, value = value,
      a6 = oka6 and a6 or nil, is_p1 = oka6 and (a6 == base) or nil,
    })
  end)
  if handle then
    timer_hooks_armed = timer_hooks_armed + 1
    write_handles[#write_handles + 1] = handle
  else
    log(("# WARNING: could not arm write-hook %s: %s"):format(w.name, tostring(err)))
  end
end
log(("# armed %d/%d timer write-hooks (cpu.setbreak)"):format(timer_hooks_armed, #TIMER_WATCHES))

-- ---- exec hooks, now with a6 identity ----
local EXEC_WATCHES = {
  { name = "handler_entry_0x270DC", addr = 0x0270DC },
  { name = "reset_write_0x027130",  addr = 0x027130 },
}
local exec_handles = {}
local exec_hooks_armed = 0
for _, w in ipairs(EXEC_WATCHES) do
  local handle, err = cpu.setbreak(w.addr, "exec", function(address, kind, value, pc)
    local oka6, a6 = pcall(cpu.getregister, "a6")
    local ok1, d1 = pcall(cpu.getregister, "d1")
    record("exec", {
      name = w.name, a6 = oka6 and a6 or nil, is_p1 = oka6 and (a6 == base) or nil,
      d1 = ok1 and d1 or nil,
    })
  end)
  if handle then
    exec_hooks_armed = exec_hooks_armed + 1
    exec_handles[#exec_handles + 1] = handle
  else
    log(("# WARNING: could not arm exec-hook %s: %s"):format(w.name, tostring(err)))
  end
end
log(("# armed %d/%d exec hooks"):format(exec_hooks_armed, #EXEC_WATCHES))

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
    Dev.check(run, false, "scenario completed before timeout")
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
      log(("# tick %d: IMPACT"):format(run.frame))
    end
  elseif phase == "recovering" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if not flag_leave_tick and blocking_flag() ~= 2 then flag_leave_tick = run.frame end
    if flag_leave_tick and (run.frame - flag_leave_tick) >= 10 then
      done = true
      log(("# %d event(s) recorded from impact (tick %d) through flag_leave+10:")
            :format(#events, impact_tick))
      for _, e in ipairs(events) do
        if e.tick >= impact_tick then
          local rel = e.tick - impact_tick
          if e.kind == "write" then
            log(("#   rel %3d  WRITE  %-14s value=0x%X  pc=0x%06X  a6=0x%06X%s")
                  :format(rel, e.detail.name, e.detail.value or -1, e.detail.pc or 0,
                          e.detail.a6 or 0, e.detail.is_p1 == false and "  <-- NOT P1!" or ""))
          else
            log(("#   rel %3d  EXEC   %-24s a6=0x%06X%s  d1=0x%X")
                  :format(rel, e.detail.name, e.detail.a6 or 0,
                          e.detail.is_p1 == false and "  <-- NOT P1!" or "", e.detail.d1 or -1))
          end
        end
      end
      run.streams:emit("blockstun_trace_v2.result", { impact_tick = impact_tick, events = events })
      for _, h in ipairs(exec_handles) do pcall(cpu.clearbreak, h) end
      for _, h in ipairs(write_handles) do pcall(cpu.clearbreak, h) end
      Dev.check(run, impact_tick ~= nil, "a real block-stun impact was observed")
      Dev.check(run, #events > 0, "at least one event was observed")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
