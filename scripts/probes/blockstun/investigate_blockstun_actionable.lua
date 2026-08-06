--[[
  Does the block-stun timer hitting zero mean the player can act, or is
  there a lag? User's framing: "the proof will be being actionable, not a
  guess." So this drives a REAL block (not a synthetic RAM injection),
  then compares the block-stun timer's countdown against an unambiguous
  ground-truth actionability signal, tick by tick.

  Ground truth chosen: the instant P1's block-stun ends, switch its held
  input from "block" (hold away) to "up" (jump) and watch AIR_STATE flip
  0 -> nonzero. AIR_STATE is already an established, unambiguous predicate
  elsewhere in this codebase (self_airborne). A jump input can't partially
  succeed -- either the game accepts it and the character leaves the
  ground, or it doesn't -- so this avoids the ambiguity a "did position
  move" test would have (pushback could move X_POS independent of whether
  input is being read yet).

  Also logs Player.BLOCKING_OR_HIT_FLAG (0x005) and the per-character
  sub-state at 0x382 (case game-loop.md's "Status 1" switch table dispatches
  through: value 2 == blocking/hit, which then JSRs a PER-CHARACTER function
  pointer indexed by +0x382 -- so recovery timing is expected to be
  character-specific, not one shared formula).

  METHOD
    1. Savestate: P1 Demitri, P2 Morrigan, already in a live match.
    2. Drive both players together until they're close (abs(dx) <= 40).
    3. P1 holds block (away from P2, per Player.FACING); P2 presses one
       light-punch tap (4 ticks) then releases -- exactly one hit, so
       there's one clean block-stun window to observe recovery from.
    4. The tick P1's block-stun timer FIRST becomes nonzero is "impact".
       From impact+1 onward, P1's held input switches from block to "up",
       held continuously.
    5. Log every tick from impact to impact+60 (or 5 ticks past the first
       AIR_STATE!=0 tick, whichever first): block-stun timer, AIR_STATE,
       BLOCKING_OR_HIT_FLAG, the +0x382 sub-state.
    6. Compare: the tick the timer FIRST reads 0 vs the tick AIR_STATE
       FIRST goes nonzero. Equal means "no lag"; a gap means recovery lags
       the timer by that many ticks.

  THE GAP IS NOT THE LAG, AND IT USED TO BE REPORTED AS THOUGH IT WERE.
  `[CORRECTED 2026-08-06]`

  Step 6's ground truth is a JUMP, and a jump is not instantaneous: it spends
  PREJUMP ticks on the ground between the input being accepted and AIR_STATE
  flipping. So the measured gap is at least

      gap  =  (recovery lag past timer==0)  +  prejump

  and the old log line called the whole gap "actionable LAGS the timer",
  which inflates the answer by 3 or 4 ticks depending on the character.
  docs/game-loop.md did this subtraction BY HAND in prose, against a
  one-character baseline; scripts/state/prejump.lua now holds the figure for
  the whole cast, so the probe does it itself and reports both terms.

  THE RESIDUAL IS REPORTED, NOT ASSERTED. Only two of the three terms are
  bound to an observable here: `gap` is measured and `prejump` is a committed
  per-character measurement, so the residual is arithmetic, not an observation.
  It is labelled `[OPEN]` in the log for the reason wakeup-decoded.md #12
  gives -- a matching total is not a confirmed decomposition. What would close
  it is a second observable for the recovery boundary that does not involve a
  jump at all.

  WHICH PREJUMP FIGURE APPLIES IS ITSELF `[OPEN]`. The committed rows are
  rollout figures, measured with the input STAGED into the frame's own input
  record. Here UP is HELD continuously from impact+1, so by the time the
  player is actionable the stick is already down and there is no edge to
  buffer -- which argues for the rollout figure and not the +1 live one. That
  reasoning has not been measured in THIS rig, so the log prints both.

  RUN IT

    lemalta test --alongside \
      --lua scripts/probes/blockstun/investigate_blockstun_actionable.lua \
      --log investigate_blockstun_actionable.log \
      --marker BLOCKSTUN_ACTIONABLE_DONE --timeout 300

  Output lands beside the script:
  scripts/probes/blockstun/investigate_blockstun_actionable.log

  PASS looks like: a per-tick table from impact, then `block-stun timer first
  reads 0`, `AIR_STATE first goes nonzero`, and a `GAP:` line that now
  decomposes into `prejump N` plus a residual. The two Dev.checks that must
  hold are "a real block-stun impact was observed" and "P1 became actionable
  within the capture window"; a run reporting either as failed measured
  nothing and its numbers mean nothing. The check added with this correction
  -- `the gap is at least the prejump` -- failing would mean AIR_STATE flipped
  sooner than a jump can physically leave the ground, i.e. the ground truth is
  not measuring what it claims.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'
local Prejump = require 'scripts.state.prejump'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute

local run = Dev.begin{
  title = "does block-stun-timer==0 mean actionable, or is there a lag?",
  log = "investigate_blockstun_actionable.log",
  marker = "BLOCKSTUN_ACTIONABLE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true, inputs = false },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)
if not (keys1.left and keys1.right and keys1.up and keys2.lp) then
  log("# PRECONDITION FAILED: could not resolve required joypad keys")
  log(("#   p1 keys: %s"):format(table.concat((function() local t={} for k in pairs(keys1) do t[#t+1]=k end table.sort(t) return t end)(), ",")))
  log(("#   p2 keys: %s"):format(table.concat((function() local t={} for k in pairs(keys2) do t[#t+1]=k end table.sort(t) return t end)(), ",")))
  log("SUMMARY: 0 passed, 1 failed")
  log(run.marker)
  return
end

local function p1_facing() return memory.readbyte(MemoryMap.P1_BASE + P.FACING) end
local function x_of(base) return memory.readword(base + P.X_POS) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end
local function air_state() return memory.readbyte(MemoryMap.P1_BASE + P.AIR_STATE) end
local function blocking_flag() return memory.readbyte(MemoryMap.P1_BASE + P.BLOCKING_OR_HIT_FLAG) end
local function substate_382() return memory.readbyte(MemoryMap.P1_BASE + 0x382) end

local phase = "close_distance"
local capture = {}
local impact_tick = nil
local first_air_tick = nil
local p2_punch_ticks_left = 0
local done = false

local TICKS_MAX = 900

local function set_inputs()
  local set = {}
  if phase == "close_distance" then
    -- Walk toward each other. P1 walks in whatever direction faces P2;
    -- approximate with "right" for P1 and "left" for P2 and let the
    -- distance check decide when to stop -- if they started with P2 to
    -- P1's left this just fails the distance check and times out cleanly
    -- rather than producing a wrong-looking capture.
    set[keys1.right] = true
    set[keys2.left] = true
  elseif phase == "blocking" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_punch_ticks_left > 0 then
      set[keys2.lp] = true
      p2_punch_ticks_left = p2_punch_ticks_left - 1
    end
  elseif phase == "post_impact" then
    if keys1.up then set[keys1.up] = true end
  end
  pcall(joypad.set, set)
end

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log("# TIMEOUT before the scenario completed -- see phase/last state below")
    log(("# final phase: %s"):format(phase))
    Dev.check(run, false, "scenario completed before timeout")
    Dev.finish(run)
    return
  end

  set_inputs()

  if phase == "close_distance" then
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if run.frame % 20 == 0 then
      log(("# tick %d: P1 X=%d P2 X=%d dx=%d"):format(
            run.frame, x_of(MemoryMap.P1_BASE), x_of(MemoryMap.P2_BASE), dx))
    end
    if dx <= 36 then
      phase = "blocking"
      p2_punch_ticks_left = 4
      log(("# tick %d: distance closed (dx=%d) -- P1 blocking, P2 throws jabs"):format(run.frame, dx))
    end
  elseif phase == "blocking" then
    -- Re-arm P2's jab periodically in case the first one whiffs (unknown
    -- exact hitbox range/startup at this distance) -- empirical, not
    -- pre-computed, per this doc's "measure, don't guess" discipline.
    if p2_punch_ticks_left <= 0 and (run.frame % 20) == 0 then
      p2_punch_ticks_left = 4
    end
    if blockstun() ~= 0 then
      impact_tick = run.frame
      phase = "post_impact"
      log(("# tick %d: IMPACT -- P1's block-stun timer went nonzero (%d). "
           .. "Switching P1's held input to UP from next tick."):format(run.frame, blockstun()))
    end
  elseif phase == "post_impact" then
    local row = {
      tick = run.frame, rel = run.frame - impact_tick,
      blockstun = blockstun(), air_state = air_state(),
      blocking_flag = blocking_flag(), substate_382 = substate_382(),
    }
    capture[#capture + 1] = row
    if not first_air_tick and row.air_state ~= 0 then
      first_air_tick = run.frame
    end
    local stop_at_air = first_air_tick and (run.frame >= first_air_tick + 5)
    if stop_at_air or (run.frame - impact_tick) >= 60 then
      done = true
      log(("# %d ticks captured from impact (tick %d) onward"):format(#capture, impact_tick))
      log("# rel  blockstun  air_state  blocking_flag  substate_382")
      for _, r in ipairs(capture) do
        log(("#  %3d  %9d  %9d  %13d  %12d")
              :format(r.rel, r.blockstun, r.air_state, r.blocking_flag, r.substate_382))
      end
      local zero_tick = nil
      for _, r in ipairs(capture) do
        if r.blockstun == 0 then zero_tick = r.tick; break end
      end
      log(("# block-stun timer first reads 0 at tick %s (impact+%s)")
            :format(tostring(zero_tick), zero_tick and tostring(zero_tick - impact_tick) or "?"))
      log(("# AIR_STATE first goes nonzero at tick %s (impact+%s)")
            :format(tostring(first_air_tick), first_air_tick and tostring(first_air_tick - impact_tick) or "?"))
      -- THE CHARACTER IS READ, NOT ASSUMED. The savestate is P1 Demitri, but a
      -- probe that hardcodes that reports Demitri's prejump for whoever is
      -- actually loaded -- and the whole point of the table is that the value
      -- is per-character.
      local char_id = memory.readbyte(MemoryMap.P1_BASE + P.CHAR_ID)
      local prejump = Prejump.ticks_for(char_id)

      local residual = nil
      if zero_tick and first_air_tick then
        local gap = first_air_tick - zero_tick
        log(("# GAP: %d tick(s) from timer==0 to AIR_STATE going nonzero"):format(gap))

        if prejump then
          residual = gap - prejump
          log(("#   of which PREJUMP (char 0x%02X, committed table, measured %s)"
               .. " = %d"):format(char_id, Prejump.MEASURED_ON, prejump))
          log(("#   residual = %d tick(s)  <- the recovery lag past timer==0")
                :format(residual))
          log(("#   [OPEN] arithmetic, not an observation: only `gap` and"))
          log(("#     `prejump` are bound to observables. If the held-input"))
          log(("#     reasoning is wrong and the live figure (%d) applies"
               .. " instead, the residual is %d.")
                :format(Prejump.live_ticks_for(char_id), gap - Prejump.live_ticks_for(char_id)))
          if residual == 0 then
            log("#   residual 0: timer==0 IS the actionable tick, and the whole")
            log("#     gap was the jump's own prejump.")
          elseif residual < 0 then
            log("#   residual NEGATIVE: AIR_STATE flipped sooner than a jump can")
            log("#     leave the ground. The ground truth is not measuring what")
            log("#     it claims -- do not read the numbers above as recovery.")
          end
        else
          log(("#   char 0x%02X has NO committed prejump row, so the gap cannot"
               .. " be decomposed. It is an UPPER BOUND on the recovery lag,"
               .. " not the lag."):format(char_id))
        end
      end

      -- A check that can fail, and says something different from the two below:
      -- they establish that the run measured anything at all, this one
      -- establishes that what it measured is consistent with a jump being the
      -- ground truth. A gap shorter than prejump means it is not.
      if zero_tick and first_air_tick and prejump then
        Dev.check(run, (first_air_tick - zero_tick) >= prejump,
          ("the gap (%d) is at least the prejump (%d) -- a jump cannot reach"
           .. " AIR_STATE sooner than that")
            :format(first_air_tick - zero_tick, prejump))
      end

      run.streams:emit("blockstun_actionable.result", {
        impact_tick = impact_tick, zero_tick = zero_tick, first_air_tick = first_air_tick,
        char_id = char_id, prejump = prejump, residual = residual,
        capture = capture,
      })

      Dev.check(run, impact_tick ~= nil, "a real block-stun impact was observed")
      Dev.check(run, first_air_tick ~= nil, "P1 became actionable (AIR_STATE) within the capture window")
      Dev.finish(run)
    end
  end
end)
