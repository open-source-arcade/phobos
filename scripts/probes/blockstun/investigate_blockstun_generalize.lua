--[[
  Two things at once, per the user's follow-up:

  1. Generalize the strength sweep to kicks too, and to P2 (Morrigan) as the
     blocker instead of just P1 (Demitri) -- does the timer-fixed/
     gap-scales-with-strength pattern hold for a different character and a
     different button family, or is it Demitri/punch-specific?

  2. "Work backward from 0x027138" turned up more than the write itself:
     the real write is 0x027130 (0x027138 is just the following
     instruction -- memory.registerwrite's pc argument lands post-write).
     It's a literal MOVE.L #$02000402 into player+0x4..0x7 (resets the outer
     player-mode switch to 2 "normal body" and clears BLOCKING_OR_HIT_FLAG
     in the same instruction), then bsr 0x27188 (computes guard-pushback
     velocity from a per-character/per-substate table at 0xBD87A, indexed
     by player+0x382, signed by facing, written to player+0x40).

     player+0x382 is the thread running through ALL of this: it indexes the
     0xBD3FA table Status1's dispatcher JSRs into, the 0xBF61A table
     Demitri's own handler (0x026FA0) JSRs into next, AND the 0xBD87A
     pushback table -- and 0x026FB6 checks it against specific values (8,
     0x18) rather than a small 0-3 enum. That reads like an animation-frame-
     relative sub-state counter, not a handful of named "many timers" --
     hypothesis, not yet confirmed: if player+0x382's value AT the moment of
     the reset-to-neutral write scales with elapsed ticks-since-impact
     (~48/58/66 for lp/mp/hp, matching the totals already measured), that's
     consistent with "it's just how long the assigned hit-reaction animation
     is," not a separate multi-timer system. This logs player+0x382's value
     at exactly that moment, across strengths and across both characters, to
     check that directly.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/blockstun/investigate_blockstun_generalize.lua \
      --log investigate_blockstun_generalize.log \
      --marker BLOCKSTUN_GENERALIZE_DONE --timeout 600

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/blockstun/investigate_blockstun_generalize.log.

  SIX REPS, so the timeout is large: three strengths x two defender roles (P1
  Demitri blocking, then P2 Morrigan blocking), each reloading the savestate
  for a fair start. A 300s budget is not enough and times out mid-sweep, which
  looks like a hang.

  EXPECT: SUMMARY: 2 passed, 0 failed -- "every rep completed (no timeouts)"
  and "all reps were attempted" (#results == 6). A run reporting fewer than 6
  results has silently dropped reps, and the per-strength comparison the probe
  exists to make is then being drawn from an incomplete sample.

  WHAT THE NUMBERS MAY NOT BE USED FOR. The recovery-gap table this family of
  probes produced is `[RETRACTED 2026-08-04]` in docs/game-loop.md: every
  figure in it is DOUBLED (a logic-tick vs frame-clock artifact) and the "gap"
  it describes does not exist. The rig still works; what it must not be used
  for is extending that table across characters, which would generalise an
  artefact. Sample on the TICK clock before believing any duration from here.

  `[OPEN]` -- the player+0x382 hypothesis in the header above (that it is an
  animation-frame-relative sub-state counter, not a timer) is untested; the
  sweep logs the value at the reset-to-neutral write so it can be checked, and
  nothing has checked it.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"
local SUBSTATE_OFFSET = 0x382

local run = Dev.begin{
  title = "generalize the recovery-gap sweep to kicks + P2(Morrigan) as blocker, and track player+0x382",
  log = "investigate_blockstun_generalize.log",
  marker = "BLOCKSTUN_GENERALIZE_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)
local keys = { [1] = keys1, [2] = keys2 }

local function base_of(player) return player == 1 and MemoryMap.P1_BASE or MemoryMap.P2_BASE end
local function blockstun_addr(defender)
  return defender == 1 and PA.P1_BLOCK_STUN_TIMER or PA.P2_BLOCK_STUN_TIMER_ALT
end

-- (defender, attacker, strength) reps -- P1(Demitri) blocking P2(Morrigan)'s
-- 6 strengths, then the roles reversed.
local REPS = {}
for _, s in ipairs({"lp","mp","hp","lk","mk","hk"}) do
  REPS[#REPS+1] = {defender = 1, attacker = 2, strength = s}
end
for _, s in ipairs({"lp","mp","hp","lk","mk","hk"}) do
  REPS[#REPS+1] = {defender = 2, attacker = 1, strength = s}
end

local rep_i = 1
local phase = "reload"
local reload_wait = 0
local impact_tick, flag_leave_tick = nil, nil
local rel_start_tick = nil
local p_ticks_left = 0
local results = {}
local done = false
local TICKS_PER_REP_MAX = 900

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local function start_rep()
  local ok = pcall(savestate.load, SAVESTATE)
  if not ok then log("# savestate reload failed") end
  reload_wait = 3
  phase = "settling"
  impact_tick, flag_leave_tick = nil, nil
  rel_start_tick = run.frame
  local r = REPS[rep_i]
  log(("# --- rep %d/%d: defender=P%d attacker=P%d strength=%s ---")
        :format(rep_i, #REPS, r.defender, r.attacker, r.strength))
end

local function finish()
  log("# --- summary ---")
  log("# defender  attacker  strength  blockstun-len  gap(timer0->flagleave)  total  substate_382@flagleave")
  for _, r in ipairs(results) do
    if r.timed_out then
      log(("#   P%d        P%d        %-8s  TIMED OUT"):format(r.defender, r.attacker, r.strength))
    else
      local blockstun_len = r.zero_tick and (r.zero_tick - r.impact_tick) or -1
      log(("#   P%d        P%d        %-8s  %13d  %22d  %5d  %22d%s")
            :format(r.defender, r.attacker, r.strength,
                    blockstun_len, r.gap,
                    r.flag_leave_tick - r.impact_tick, r.substate_at_leave,
                    r.gap_from_impact_not_timer and "  (gap from impact, timer never hit 0 first)" or ""))
    end
  end
  run.streams:emit("blockstun_generalize.result", { results = results })
  local all_ok = true
  for _, r in ipairs(results) do if r.timed_out then all_ok = false end end
  Dev.check(run, all_ok, "every rep completed (no timeouts)")
  Dev.check(run, #results == #REPS, "all reps were attempted")
  Dev.finish(run)
end

local function advance()
  rep_i = rep_i + 1
  if rep_i > #REPS then done = true else start_rep() end
end

start_rep()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  local r = REPS[rep_i]
  local def_base, atk_base = base_of(r.defender), base_of(r.attacker)

  if (run.frame - rel_start_tick) > TICKS_PER_REP_MAX then
    log(("# rep %d timed out"):format(rep_i))
    results[#results+1] = { defender = r.defender, attacker = r.attacker, strength = r.strength, timed_out = true }
    advance()
    if done then finish() end
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close_distance" end
  elseif phase == "close_distance" then
    -- P1 always starts left of P2 in this savestate -- walk toward each
    -- other regardless of attacker/defender role, which only decides who
    -- presses the strength button and who holds block.
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = memory.readword(MemoryMap.P1_BASE + P.X_POS) - memory.readword(MemoryMap.P2_BASE + P.X_POS)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "attacking"; p_ticks_left = 4 end
  elseif phase == "attacking" then
    local facing = memory.readbyte(def_base + P.FACING)
    local away = (facing == 1) and keys[r.defender].left or keys[r.defender].right
    if away then set[away] = true end
    if p_ticks_left <= 0 and (run.frame % 20) == 0 then p_ticks_left = 4 end
    if p_ticks_left > 0 then
      set[keys[r.attacker][r.strength]] = true
      p_ticks_left = p_ticks_left - 1
    end
    if memory.readbyte(blockstun_addr(r.defender)) ~= 0 then
      impact_tick = run.frame
      phase = "recovering"
    end
  elseif phase == "recovering" then
    local facing = memory.readbyte(def_base + P.FACING)
    local away = (facing == 1) and keys[r.defender].left or keys[r.defender].right
    if away then set[away] = true end
    local timer = memory.readbyte(blockstun_addr(r.defender))
    local flag = memory.readbyte(def_base + P.BLOCKING_OR_HIT_FLAG)
    if not results.zero_tick_tmp and timer == 0 then results.zero_tick_tmp = run.frame end
    if not flag_leave_tick and flag ~= 2 then
      flag_leave_tick = run.frame
      local substate = memory.readbyte(def_base + SUBSTATE_OFFSET)
      -- Defensive: if the flag left "blocking" before the timer ever read 0
      -- (untested for kicks -- the punch reps always had zero_tick well
      -- before flag_leave, but that's not guaranteed here), fall back to
      -- impact_tick as the gap's baseline rather than indexing a nil.
      local zt = results.zero_tick_tmp
      local gap_base = zt or impact_tick
      log(("# rep %d: impact=%d zero=%s flag_leave=+%d substate_382=%d%s")
            :format(rep_i, impact_tick, zt and ("+" .. (zt - impact_tick)) or "NEVER (before flag_leave)",
                    flag_leave_tick - impact_tick, substate,
                    zt and "" or "  -- gap measured from impact, not timer-zero"))
      results[#results+1] = {
        defender = r.defender, attacker = r.attacker, strength = r.strength,
        impact_tick = impact_tick, zero_tick = zt,
        flag_leave_tick = flag_leave_tick, gap = flag_leave_tick - gap_base,
        gap_from_impact_not_timer = (zt == nil),
        substate_at_leave = substate, timed_out = false,
      }
      results.zero_tick_tmp = nil
      advance()
      if done then finish() end
    end
  end
  pcall(joypad.set, set)
end)
