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

  RESULT 2026-08-01: 5 ticks. This file previously reported 9, and the 9 was
  an artifact of its own clock, not a fact about the game.

  It used to count `run.frame` -- a counter incremented once per STREAM
  EMISSION. Before 2026-07-31 the tick stream fired about twice per logical
  tick (run-ahead stepped every displayed frame twice and both steps reached
  Lua), so every duration measured this way came out roughly doubled. The same
  artifact was already caught and corrected for the block-stun durations
  (20/30/38 -> 8/13/16, see the wiki); this measurement was missed.

  It now counts LOGICAL_FRAME_COUNTER (0xFF8081) deltas -- the game's own
  clock, incremented once per MainGameLoop iteration at 0x008E10, which cannot
  be inflated by how often anything samples it. Emission counting was the bug;
  denominating in the machine's own counter is the fix that stays fixed.

  Cross-check: driving the same jump through spec.rollout measures 4 ticks
  (scripts/probes/wakeup/investigate_pursuer_gate_rollout.lua). The one-tick difference is
  input delivery, not disagreement -- a staged input record is applied at the
  START of the step it was staged for, while joypad.set issued from inside the
  tick hook lands a tick later, after that tick's BufferInput has already run.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/physics/investigate_jump_startup_baseline.lua \
      --log investigate_jump_startup_baseline.log \
      --marker JUMP_BASELINE_DONE --timeout 200

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/physics/investigate_jump_startup_baseline.log.

  EXPECT: SUMMARY: 2 passed, 0 failed -- the latency lands in 0 < latency < 30,
  and AIR_STATE went nonzero within 60 ticks.

  THE MEASURED FIGURE, `[MEASURED]` in docs/game-loop.md: from a neutral idle
  with no prior hit, holding up takes 5 TICKS to make AIR_STATE nonzero FOR
  DEMITRI. That is the number a re-run should reproduce.

  DO NOT GENERALISE IT -- PREJUMP IS PER-CHARACTER, and this probe measures one
  character. The cast-wide answer is already measured by
  scripts/probes/physics/investigate_prejump_sweep.lua (one savestate per
  character via savestate.library_load, input staged through spec.rollout):
  4 ticks for 14 of 15 characters, and 3 for Anakaris -- the only exception,
  and faster than everyone else despite the slowest jump physics in the game.

  WHY 5 HERE AND 4 THERE, so the discrepancy is not re-investigated: those are
  ROLLOUT-denominated figures and the live number is one tick higher across the
  board, because joypad.set from inside the tick hook lands on the FOLLOWING
  tick's BufferInput. 5 live == 4 rollout. A live run reporting 4, or a rollout
  reporting 5, is the thing to look into.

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

-- The game's own clock. Durations are denominated in THIS, never in how many
-- times this script's callback happened to run -- that is what produced the
-- retracted 9.
local TICK = MemoryMap.SYSTEM_BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER
local function game_tick() return memory.readbyte(TICK) end
local function ticks_between(a, b) return (b - a) % 256 end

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
      -- jump_start_tick is NOT predicted here. The press happens in the next
      -- callback, and guessing "current tick + 1" is exactly the off-by-one
      -- that turns a measurement into a wrong constant. It is recorded below,
      -- on the tick the press is actually issued.
      log(("# tick %d: settled (AIR_STATE=%d) -- pressing UP from next tick"):format(run.frame, air_state()))
    end
  elseif phase == "jump" then
    if not jump_start_tick then jump_start_tick = game_tick() end
    pcall(joypad.set, {[keys1.up] = true})
    if not first_air_tick and air_state() ~= 0 then
      first_air_tick = game_tick()
    end
    if first_air_tick or ticks_between(jump_start_tick, game_tick()) > 60 then
      done = true
      if first_air_tick then
        local latency = ticks_between(jump_start_tick, first_air_tick)
        log(("# jump pressed at game tick %d, AIR_STATE went nonzero at game tick %d"
             .. " -- baseline jump-startup latency = %d tick(s)")
              :format(jump_start_tick, first_air_tick, latency))
        log("#   Denominated in LOGICAL_FRAME_COUNTER, not in stream emissions.")
        log("#   Measured from the tick the press is ISSUED. joypad.set from inside")
        log("#   the tick hook lands on the following tick's BufferInput, so this")
        log("#   includes one tick of input delivery that a staged input record")
        log("#   does not -- which is the whole 5-vs-4 difference against the")
        log("#   spec.rollout measurement, and not a disagreement about the game.")
        Dev.check(run, latency > 0 and latency < 30,
          ("latency is a plausible prejump length (%d ticks); the retracted 9 came"
           .. " from counting emissions on a doubled clock"):format(latency))
      else
        log("# AIR_STATE never went nonzero within 60 ticks of holding UP -- jump input may not be registering")
      end
      Dev.check(run, first_air_tick ~= nil, "jump produced AIR_STATE!=0 within 60 ticks")
      Dev.finish(run)
    end
  end
end)
