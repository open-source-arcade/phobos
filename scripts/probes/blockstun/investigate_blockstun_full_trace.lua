--[[
  Full correlation trace of the defender's own process during a real block,
  rather than inferring anything from the attacker side or borrowing wiki
  frame-data formulas. One real light-punch block (our best-characterized
  case: 28-tick timer, 20-tick gap, 48 total), watched from impact through
  recovery-complete + 10 ticks, on TWO axes at once:

  DECREMENTING TIMERS (write-hooks, byte re-read after each write rather
  than trusting the raw multi-byte value -- learned the hard way in
  investigate_blockflag_writer.lua, PUSHBACK_TIMER/CURSE_TIMER etc. are
  WORDS and BLOCKING_OR_HIT_FLAG is written as part of a packed dword):
    PlayerAbsolute.P1_BLOCK_STUN_TIMER  -- already characterized
    Player.PUSHBACK_TIMER            (0x164, word)
    Player.PUSH_BLOCK_PUSHBACK_TIMER (0x1B0, word)
    Player.CANCEL_TIMER              (0x167, byte)
    Player.INVULN_TIMER              (0x147, byte)
    Player.THROW_INVULN_TIMER        (0x143, byte)
    Player.CURSE_TIMER               (0x156, word)
    player+0x382 -- found FIXED per character (1 for Demitri) in the
      generalize sweep, not a counter -- watched anyway in case it moves
      during THIS specific window even though it didn't at flag-leave time.

  COMPARISONS/BRANCHES (exec-hooks via cpu.setbreak, non-halting -- logs
  tick + the actual d0/d1/d2 register values driving each branch, not just
  that it fired), all found disassembling backward from 0x027130/0x027138
  (investigate_blockflag_writer.lua's write-hook result):
    0x0270DC  entry to what looks like Demitri's per-character "state==2"
              (blocking) handler -- reached via 0x026144's JSR through the
              0xBD3FA per-character table. Fires how often, and does it fire
              for the WHOLE window or only part of it?
    0x0270EC  bne 0x270f8, gating on an OR of 4 flag bytes (+0x8a,+0x10d,
              +0x10e,+0x107) -- what are these draws from, and when do they
              flip?
    0x026FB6  cmpi.b #8,player+0x382 / cmpi.b #0x18,player+0x382 -- specific
              checked VALUES against the (supposedly fixed) 0x382 field
    0x02713E  btst.b #1,player+0x123 -- the bit this file's earlier
              disassembly read as selecting between two pushback-velocity
              cases
    0x027130  the reset-to-neutral write itself (exec, to mark the instant
              precisely, distinct from the write-hook which already logged
              its dword)

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/blockstun/investigate_blockstun_full_trace.lua \
      --log investigate_blockstun_full_trace.log \
      --marker BLOCKSTUN_FULL_TRACE_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/blockstun/investigate_blockstun_full_trace.log.

  EXPECT: SUMMARY: 2 passed, 0 failed -- a real block-stun impact was observed,
  and at least one timer/exec event was recorded. The second is the non-vacuity
  check: this probe arms eight write-hooks and five exec-hooks, and if none of
  them arm the run still completes and says nothing, which reads as success.

  READ THE EVENT STREAM, NOT THE COUNT. All five exec sites listed above
  (0x0270DC, 0x0270EC, 0x026FB6, 0x02713E, 0x027130) should appear at least
  once in a window that contains a real block; a site with zero firings is a
  finding about that site, not a broken run, and 0x0270DC in particular is
  expected to be ABSENT -- investigate_block_entry_singlestep already showed
  the 0x026144 dispatch chain does not fire when the flag is set
  (docs/game-loop.md).

  `[OPEN]` -- no log from this probe is committed beside it, so there is no
  measured per-site count to check a re-run against. The first run that
  produces one should record the counts here.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local base = MemoryMap.P1_BASE

local run = Dev.begin{
  title = "full defender-side trace: timers + comparisons, one real block",
  log = "investigate_blockstun_full_trace.log",
  marker = "BLOCKSTUN_FULL_TRACE_DONE",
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

-- ---- timer write-hooks ----
local TIMER_WATCHES = {
  { name = "block_stun",  addr = PA.P1_BLOCK_STUN_TIMER, size = 1 },
  { name = "pushback",    addr = base + P.PUSHBACK_TIMER, size = 2 },
  { name = "push_block_pb", addr = base + P.PUSH_BLOCK_PUSHBACK_TIMER, size = 2 },
  { name = "cancel",      addr = base + P.CANCEL_TIMER, size = 1 },
  { name = "invuln",      addr = base + P.INVULN_TIMER, size = 1 },
  { name = "throw_invuln", addr = base + P.THROW_INVULN_TIMER, size = 1 },
  { name = "curse",       addr = base + P.CURSE_TIMER, size = 2 },
  { name = "substate_382", addr = base + 0x382, size = 1 },
}
local timer_hooks_armed = 0
for _, w in ipairs(TIMER_WATCHES) do
  local ok = pcall(memory.registerwrite, w.addr, w.size, function(addr, size, value)
    local okpc, pc = pcall(cpu.getregister, "pc")
    local read_fn = (w.size == 2) and memory.readword or memory.readbyte
    local okv, v = pcall(read_fn, w.addr)
    record("timer_write", {
      name = w.name, pc = okpc and pc or nil, value_after = okv and v or nil,
    })
  end)
  if ok then timer_hooks_armed = timer_hooks_armed + 1 end
end
log(("# armed %d/%d timer write-hooks"):format(timer_hooks_armed, #TIMER_WATCHES))

-- ---- comparison/branch exec-hooks (non-halting, via cpu.setbreak) ----
local EXEC_WATCHES = {
  { name = "handler_entry_0x270DC", addr = 0x0270DC },
  { name = "flag_or_check_0x270EC", addr = 0x0270EC },
  { name = "substate_cmp_0x026FB6", addr = 0x026FB6 },
  { name = "bit123_test_0x02713E", addr = 0x02713E },
  { name = "reset_write_0x027130", addr = 0x027130 },
}
local exec_hooks_armed = 0
local exec_handles = {}
for _, w in ipairs(EXEC_WATCHES) do
  local handle, err = cpu.setbreak(w.addr, "exec", function(address, kind, value, pc)
    local ok0, d0 = pcall(cpu.getregister, "d0")
    local ok1, d1 = pcall(cpu.getregister, "d1")
    local ok2, d2 = pcall(cpu.getregister, "d2")
    record("exec", {
      name = w.name,
      d0 = ok0 and d0 or nil, d1 = ok1 and d1 or nil, d2 = ok2 and d2 or nil,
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
          if e.kind == "timer_write" then
            log(("#   rel %3d  WRITE  %-14s value_after=%s  pc=%s")
                  :format(rel, e.detail.name, tostring(e.detail.value_after),
                          e.detail.pc and ("0x%06X"):format(e.detail.pc) or "?"))
          else
            log(("#   rel %3d  EXEC   %-24s d0=0x%X d1=0x%X d2=0x%X")
                  :format(rel, e.detail.name,
                          e.detail.d0 or -1, e.detail.d1 or -1, e.detail.d2 or -1))
          end
        end
      end
      run.streams:emit("blockstun_full_trace.result", { impact_tick = impact_tick, events = events })
      for _, h in ipairs(exec_handles) do pcall(cpu.clearbreak, h) end
      Dev.check(run, impact_tick ~= nil, "a real block-stun impact was observed")
      Dev.check(run, #events > 0, "at least one timer/exec event was observed")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
