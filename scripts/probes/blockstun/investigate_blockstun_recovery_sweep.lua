--[[
  Does the ~20-tick gap between block-stun-timer==0 and
  Player.BLOCKING_OR_HIT_FLAG leaving "blocking" (found by
  investigate_blockstun_actionable.lua, one hit, one character) scale with
  what actually connected? Same real-hit methodology, repeated for P2's
  light/medium/heavy punch in one run, reloading the savestate between reps
  so each strength starts from the identical position/state.

  Ground truth per rep: block-stun timer's own zero-tick, and the tick
  Player.BLOCKING_OR_HIT_FLAG (player+0x005) leaves value 2. Does NOT repeat
  the AIR_STATE/jump-startup cross-check (that confound was already ruled
  out once in investigate_blockstun_actionable.lua for the light-punch case;
  re-verifying it per strength would triple the run length for a check
  that's about jump animation, not about the hit).

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/blockstun/investigate_blockstun_recovery_sweep.lua \
      --log investigate_blockstun_recovery_sweep.log \
      --marker BLOCKSTUN_SWEEP_DONE --timeout 400

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/blockstun/investigate_blockstun_recovery_sweep.log.

  EXPECT: SUMMARY: 2 passed, 0 failed -- "every strength rep completed (no
  timeouts)" and "all strengths were attempted" (#results == 3, lp/mp/hp). The
  savestate is reloaded between reps so each starts from the same distance; a
  rep that times out is usually the attack thrown from out of range, and shows
  up as a perfectly clean recording of nothing connecting.

  ITS HEADLINE RESULT IS RETRACTED, AND THAT IS THE MOST IMPORTANT THING TO
  KNOW BEFORE RE-RUNNING. docs/game-loop.md carries a `[RETRACTED 2026-08-04]`
  banner over this sweep's 20/30/38-tick table: those numbers are DOUBLED (the
  same logic-tick vs frame-clock artifact that corrected the block-stun
  durations to 8/13/16) and the "recovery gap" they describe does not exist.
  docs/hit-interactions-handoff.md repeats the warning: the probe is still a
  working real-hit sweep rig, but must not be used to extend that table across
  characters, which would generalise an artefact.

  So a re-run reproducing ~20/30/38 is NOT a pass -- it is this probe
  reproducing its known measurement error. Sample on the TICK clock
  (docs/harness.md 3-4) before any duration from here is believed.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "sweep P2 hit strength (lp/mp/hp) vs block-stun recovery gap",
  log = "investigate_blockstun_recovery_sweep.log",
  marker = "BLOCKSTUN_SWEEP_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local function x_of(base) return memory.readword(base + P.X_POS) end
local function p1_facing() return memory.readbyte(MemoryMap.P1_BASE + P.FACING) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end
local function blocking_flag() return memory.readbyte(MemoryMap.P1_BASE + P.BLOCKING_OR_HIT_FLAG) end

local STRENGTHS = {"lp", "mp", "hp"}
local results = {}
local strength_i = 1
local phase = "reload"
local reload_wait = 0
local impact_tick = nil
local zero_tick = nil
local flag_leave_tick = nil
local p2_ticks_left = 0
local rel_start_tick = nil
local done = false
local TICKS_PER_STRENGTH_MAX = 900

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local function start_rep()
  local ok = pcall(savestate.load, SAVESTATE)
  if not ok then
    log(("# savestate reload failed for strength '%s'"):format(STRENGTHS[strength_i]))
  end
  reload_wait = 3
  phase = "settling"
  impact_tick, zero_tick, flag_leave_tick = nil, nil, nil
  rel_start_tick = run.frame
  log(("# --- rep %d/%d: strength=%s ---"):format(strength_i, #STRENGTHS, STRENGTHS[strength_i]))
end

local function finish_sweep()
  log("# --- summary ---")
  log("# strength  block-stun-len(ticks)  gap-timer0-to-flagleave(ticks)")
  for _, r in ipairs(results) do
    if r.timed_out then
      log(("#   %-8s  TIMED OUT"):format(r.strength))
    else
      log(("#   %-8s  %20d  %28d"):format(
            r.strength, r.zero_tick - r.impact_tick, r.gap))
    end
  end
  run.streams:emit("blockstun_recovery_sweep.result", { results = results })
  local all_ok = true
  for _, r in ipairs(results) do if r.timed_out then all_ok = false end end
  Dev.check(run, all_ok, "every strength rep completed (no timeouts)")
  Dev.check(run, #results == #STRENGTHS, "all strengths were attempted")
  Dev.finish(run)
end

start_rep()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1

  if (run.frame - rel_start_tick) > TICKS_PER_STRENGTH_MAX then
    log(("# strength=%s timed out without completing -- recording partial result")
          :format(STRENGTHS[strength_i]))
    results[#results + 1] = {
      strength = STRENGTHS[strength_i], impact_tick = impact_tick,
      zero_tick = zero_tick, flag_leave_tick = flag_leave_tick, timed_out = true,
    }
    strength_i = strength_i + 1
    if strength_i > #STRENGTHS then
      done = true
      finish_sweep()
    else
      start_rep()
    end
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close_distance" end
  elseif phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then
      phase = "blocking"
      p2_ticks_left = 4
    end
  elseif phase == "blocking" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_ticks_left <= 0 and (run.frame % 20) == 0 then p2_ticks_left = 4 end
    if p2_ticks_left > 0 then
      set[keys2[STRENGTHS[strength_i]]] = true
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
    if not zero_tick and blockstun() == 0 then zero_tick = run.frame end
    if not flag_leave_tick and blocking_flag() ~= 2 then flag_leave_tick = run.frame end
    if zero_tick and flag_leave_tick then
      log(("# strength=%s impact=%d zero_tick=+%d flag_leave=+%d gap=%d")
            :format(STRENGTHS[strength_i], impact_tick,
                    zero_tick - impact_tick, flag_leave_tick - impact_tick,
                    flag_leave_tick - zero_tick))
      results[#results + 1] = {
        strength = STRENGTHS[strength_i], impact_tick = impact_tick,
        zero_tick = zero_tick, flag_leave_tick = flag_leave_tick,
        gap = flag_leave_tick - zero_tick, timed_out = false,
      }
      strength_i = strength_i + 1
      if strength_i > #STRENGTHS then
        done = true
      else
        start_rep()
      end
    end
  end
  pcall(joypad.set, set)

  if done and not run.marker_emitted then
    run.marker_emitted = true
    finish_sweep()
  end
end)
