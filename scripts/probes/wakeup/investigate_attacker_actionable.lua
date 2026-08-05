--[[
  When is the ATTACKER actionable again, and does the animation predict it?

  Phase 21 found that a move's phases are sums of its animation frame
  durations. It validated 9/9 against the published frame data with a CONSTANT
  offset -- startup +1, active +0, recovery +2 -- and then asserted that the
  offset is "counting conventions (the input frame, and returning to neutral)".

  THAT ASSERTION WAS NEVER TESTED. Two explanations fit the same evidence:

    (a) a counting convention -- the published data starts numbering at the
        input frame and counts two extra frames of returning to neutral that
        the animation block does not contain; or
    (b) REAL FRAMES that exist and are not in the block -- a wind-up or
        reel-back before the animation, a transition after it -- which happen
        to total a constant 3.

  ROM cannot separate these. Demitri's 5LP block is exactly 3 frames
  (dur 3/3/5 = 11 ticks) and frame 2 carries the 0xFF end marker, with the
  next 24 bytes already being the FAR variant's first frame -- so there is no
  hidden fourth frame in the block. The published total is 14. Three ticks are
  unaccounted for either way; what is in dispute is whether they are ticks at
  all or an artefact of how someone counted.

  A live measurement separates them, because it counts ticks rather than rows.

  GROUND TRUTH, borrowed from investigate_blockstun_actionable.lua rather than
  invented: hold "up" from the tick the attack starts and watch AIR_STATE flip
  0 -> nonzero. A jump cannot partially succeed -- the character either leaves
  the ground or does not -- so unlike "did X_POS move" it cannot be confused
  with pushback, and unlike a flag read it cannot be confused with the game
  merely bookkeeping.

  PREDICTIONS, so this can actually fail:

    animation-only    input -> actionable == startup + active + recovery
                      Demitri 5LP: 11 ticks
    with the offset   == that + 3
                      Demitri 5LP: 14 ticks

  Landing on 11 supports (a): the offset is a counting convention and the
  animation IS the whole lifecycle. Landing on 14 supports (b): three real
  ticks exist outside the block and the model is incomplete. Landing on
  neither means the model is wrong in a way neither explanation covers, which
  is the most useful outcome of the three.

      lemalta test --alongside \
        --lua scripts/probes/wakeup/investigate_attacker_actionable.lua \
        --log attacker_actionable.log \
        --marker ATTACKER_ACTIONABLE_DONE --timeout 300

  THE LOG NAME IS `attacker_actionable.log`, NOT the script's own name. It is
  derived by `Timeline.run{name = "attacker_actionable"}` below, and lemalta
  POLLS whatever `--log` says -- so a mismatch is a zero-byte file and a full
  timeout with no error. This exact probe lost a run to this exact mismatch
  once already (docs/move-record-notes.md, "Process note"); the header said the
  script's name and the body derives the take's.

  ITS CLOCK IS SOUND AGAIN, and that is why this is worth re-running.
  `[MEASURED 2026-08-04]` Phase 23 found the tick stream firing ~1.937 times per
  logic tick, which roughly DOUBLED every duration measured through it --
  including this probe's, whose numbers are recorded as provisional for that
  reason. `Timeline.run` subscribes to `frameskip.get_current_frame_frameskip_
  data()`, and `verify_recorder_ticks.lua` now scores that service 60 ticks over
  60 steps at speed 0 and 80 over 60 at turbo (1.333), counter span matching in
  both. The turbo leg is the one that can fail -- speed 0 cannot, since one
  frame is one tick there -- and it passes.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Timeline = require 'scripts.dev.timeline'
local MoveData = require 'scripts.state.move-data'

local P = MemoryMap.Player
local P1 = MemoryMap.P1_BASE

-- Demitri 5LP near, the move with published numbers on both sides of the
-- question. ROM says 3/3/5 = 11 ticks; the wiki says 4/3/7 = 14.
local STRENGTHS = { "lp", "mp", "hp" }

Timeline.run{
  name = "attacker_actionable",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  reps = STRENGTHS,

  phases = {
    { name = "settle", until_ = Dev.after_ticks(3), timeout = 60 },

    -- Deliberately NOT point-blank. At 36px Demitri's 5HP sits exactly on its
    -- near/far threshold, so a pixel of drift changes which move is measured.
    { name = "space_out",
      hold = {"left"},
      until_ = function(c) return c.cur.dx >= 90 end,
      desc = "|p1.x-p2.x| >= 90 -- clear of every near/far threshold",
      gate_value = function(c) return ("|dx| = %d"):format(c.cur.dx or -1) end,
      observe = function()
        local d = memory.readword(P1 + P.X_POS)
              - memory.readword(MemoryMap.P2_BASE + P.X_POS)
        return { dx = d < 0 and -d or d }
      end,
      timeout = 300 },

    -- MUST be grounded before the measurement starts. Each rep ends with the
    -- character holding UP, so without this gate reps 2 and 3 begin mid-jump,
    -- AIR_STATE is already non-zero, and the probe reports "actionable at
    -- tick 0" -- a jump that happened before the attack, scored as though the
    -- attack caused it. That is exactly what the first run of this probe did.
    { name = "land",
      until_ = function(c) return c.cur.airborne == false end,
      desc = "AIR_STATE == 0 -- on the ground before we start counting",
      gate_value = function(c)
        return ("airborne=%s"):format(tostring(c.cur and c.cur.airborne))
      end,
      observe = function()
        return { airborne = memory.readbyte(P1 + P.AIR_STATE) ~= 0 }
      end,
      timeout = 200 },

    -- Attack into thin air, then hold UP from the same tick. The jump can only
    -- come out once the attack has fully released the character.
    { name = "attack_then_jump",
      hold = function(c)
        -- 4 ticks of the attack button, then up forever.
        return (c.phase_tick < 4) and { c.rep } or { "up" }
      end,
      hold_desc = "P1:<rep> for 4 ticks, then UP held",
      observe = function(c)
        local o = c.prev or {}
        local cur = {
          attacking = memory.readbyte(P1 + P.IS_ATTACKING) ~= 0,
          airborne = memory.readbyte(P1 + P.AIR_STATE) ~= 0,
        }
        local r = c.result
        -- Tick 0 of this phase is the input; count from there.
        if cur.attacking and not r.started then r.started = c.phase_tick end
        if cur.airborne and not r.actionable then
          r.actionable = c.phase_tick
        end
        return cur
      end,
      until_ = function(c) return c.result.actionable ~= nil end,
      desc = "AIR_STATE flips 0 -> nonzero (the jump finally comes out)",
      gate_value = function(c)
        return ("attacking=%s airborne=%s"):format(
          tostring(c.cur and c.cur.attacking), tostring(c.cur and c.cur.airborne))
      end,
      timeout = 400 },
  },

  columns = { "rep", "started", "actionable", "anim_total", "predict_anim",
              "predict_offset", "verdict" },

  reduce = function(results, log)
    log("#")
    log("# input -> AIR_STATE flip, against the two competing predictions.")
    for _, r in ipairs(results) do
      -- The animation's own total for whichever slot actually came out is not
      -- knowable here without the slot, so the published Demitri figures are
      -- used as the reference and stated as such.
      log(("#   %s: actionable at tick %s"):format(
        r.rep, tostring(r.actionable)))
    end
    log("#")
    log("# Demitri, published (far variants): 5LP 4/3/7 = 14, 5MP 7/3/20 = 30,")
    log("# 5HP 9/3/26 = 38.  ROM animation sums: 11, 27, 35 -- each exactly 3")
    log("# less. If the measured value tracks the ROM sum the offset is a")
    log("# counting convention; if it tracks the published total there are 3")
    log("# real ticks outside the animation block.")
  end,
}
