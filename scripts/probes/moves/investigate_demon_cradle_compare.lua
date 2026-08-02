--[[
  Compare Demitri's "DP" special (Demon Cradle, 623+P, char-moves/demitri.lua
  value=0x04) against the lp/mp/hp normal-attack findings, on P2 (Morrigan)
  as the defender this time -- Demitri is now the attacker.

  Also resolves the still-open question from investigate_move_strength_received*.lua
  properly instead of continuing to guess: rather than trust that the
  pushback-table selector 0x027DEA reads is the SAME field as the named
  "MOVE_STRENGTH_RECEIVED" (0x059) just because the offsets match --
  timers.lua's own comment about that field being P1/P2-swapped is reason
  enough not to trust it uncritically -- this hooks 0x027DEA directly (exec,
  with a6 identity check) and reads d0 right after the fetch, giving the
  REAL selector value the pushback code actually uses, for whichever player
  it fires on, not an assumed-equivalent named field polled asynchronously.

  "Point blank range" per the user -- Demon Cradle is a 623 (down, down-
  forward, forward) motion + punch, should connect from adjacency without
  needing normal-attack spacing.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute

local run = Dev.begin{
  title = "Demon Cradle (623+P) vs P2 -- compare pushback/recovery to normals",
  log = "investigate_demon_cradle_compare.log",
  marker = "DEMON_CRADLE_COMPARE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

-- 623+P: down, down-forward, forward+punch. P1 faces right in this
-- savestate (confirmed earlier: P1 X=554 facing=1, P2 X=728 facing=0).
local DP_PROGRAM = {
  {3, {"down"}}, {3, {"down", "right"}}, {4, {"right", "lp"}}, {30, {}},
}

local selector_events = {}
local handle = cpu.setbreak(0x027DEA, "exec", function(address, kind, value, pc)
  local oka6, a6 = pcall(cpu.getregister, "a6")
  local okd0, d0 = pcall(cpu.getregister, "d0")
  selector_events[#selector_events + 1] = {
    tick = run.frame, a6 = oka6 and a6 or nil, d0 = okd0 and d0 or nil,
    is_p1 = oka6 and (a6 == MemoryMap.P1_BASE) or nil,
    is_p2 = oka6 and (a6 == MemoryMap.P2_BASE) or nil,
  }
end)
log(("# armed exec-hook on 0x27DEA (pushback-selector fetch): %s"):format(tostring(handle ~= nil)))

local function x_of(base) return memory.readword(base + P.X_POS) end
local function p2_facing() return memory.readbyte(MemoryMap.P2_BASE + P.FACING) end
local function blockstun_p2() return memory.readbyte(PA.P2_BLOCK_STUN_TIMER_ALT) end
local function blocking_flag_p2() return memory.readbyte(MemoryMap.P2_BASE + P.BLOCKING_OR_HIT_FLAG) end

local phase = "close_distance"
local dp_step, dp_step_frame = 1, 0
local impact_tick = nil
local flag_leave_tick = nil
local done = false
local TICKS_MAX = 900

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log(("# TIMEOUT -- final phase: %s"):format(phase))
    pcall(cpu.clearbreak, handle)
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
    if dx <= 36 then
      phase = "attacking"
      log(("# tick %d: point-blank (dx=%d) -- P2 blocking, P1 attempts Demon Cradle"):format(run.frame, dx))
    end
  elseif phase == "attacking" then
    -- P2 holds block (away from P1) throughout.
    local facing = p2_facing()
    local away = (facing == 1) and keys2.left or keys2.right
    if away then set[away] = true end
    -- Drive P1's DP motion.
    local s = DP_PROGRAM[dp_step]
    if s then
      for _, role in ipairs(s[2]) do
        if keys1[role] then set[keys1[role]] = true end
      end
      dp_step_frame = dp_step_frame + 1
      if dp_step_frame >= s[1] then dp_step, dp_step_frame = dp_step + 1, 0 end
    end
    if blockstun_p2() ~= 0 then
      impact_tick = run.frame
      phase = "recovering"
      log(("# tick %d: IMPACT on P2 (block-stun timer=%d)"):format(run.frame, blockstun_p2()))
    elseif dp_step > #DP_PROGRAM then
      -- Motion finished with no block-stun observed -- didn't connect.
      done = true
      log("# Demon Cradle motion completed but P2's block-stun timer never went nonzero -- move did not connect")
      pcall(cpu.clearbreak, handle)
      Dev.check(run, false, "Demon Cradle connected")
      Dev.finish(run)
      return
    end
  elseif phase == "recovering" then
    local facing = p2_facing()
    local away = (facing == 1) and keys2.left or keys2.right
    if away then set[away] = true end
    if not flag_leave_tick and blocking_flag_p2() ~= 2 then flag_leave_tick = run.frame end
    if flag_leave_tick and (run.frame - flag_leave_tick) >= 5 then
      done = true
      log(("# total: impact=%d flag_leave=+%d ticks"):format(impact_tick, flag_leave_tick - impact_tick))
      log(("# %d pushback-selector fetch(es) recorded:"):format(#selector_events))
      for _, e in ipairs(selector_events) do
        if e.tick >= impact_tick - 2 then
          log(("#   tick %d (rel %d): a6=0x%06X (%s)  d0=0x%X"):format(
                e.tick, e.tick - impact_tick, e.a6 or 0,
                e.is_p1 and "P1" or (e.is_p2 and "P2" or "OTHER"), e.d0 or -1))
        end
      end
      run.streams:emit("demon_cradle_compare.result", {
        impact_tick = impact_tick, flag_leave_tick = flag_leave_tick, selector_events = selector_events,
      })
      pcall(cpu.clearbreak, handle)
      Dev.check(run, impact_tick ~= nil, "Demon Cradle connected on P2")
      Dev.check(run, flag_leave_tick ~= nil, "P2 recovered (flag left blocking) within the window")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
