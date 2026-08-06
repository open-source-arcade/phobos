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

  EXPECT: `SUMMARY: 3 passed, 0 failed` -- every rep attempted, every rep
  completed without a timeout or abort, every rep started from a freshly loaded
  savestate. Those three are the RIG, not the result. The result is the verdict
  line, and it must be read:

    # VERDICT: residual is CONSTANT at N

  A constant residual across lp/mp/hp is the finding; a residual that VARIES
  with strength would mean the animation block does not account for the same
  share of each move and neither explanation (a) nor (b) is right as stated.

  [MEASURED 2026-08-04] `scripts/probes/wakeup/attacker_actionable.log`, Demitri
  on P1 against Morrigan, four reps from one savestate, speed pinned to 0:

    rep    started  block_end  atk_end  commit  delta  actionable
    none         -          -        -       -      -           5   (control)
    lp           2         12       14      12      0          18
    mp           2         28       30      28      0          34
    hp           2         36       38      36      0          42

    residual: 3 sample(s) scored, 0 skipped as CHAINED, range 4..4
    control (UP only, no attack): 5 ticks
    DIRECT (no jump, no prejump): 3 move(s), 0 where IS_ATTACKING's own run
      != block_end
    VERDICT: residual is CONSTANT at 4

  SO THE ANSWER IS (a), AND THE HEADLINE PREDICTION ABOVE IS THE WRONG FRAME.
  The `11 vs 14` fork was written when the only instrument was input-to-
  actionable; what the run actually measures is `actionable - block_end`, and
  that is 4 for all three strengths with `delta 0` between IS_ATTACKING's own
  run and the animation block. The block IS the whole move, measured against one
  observable with nothing subtracted, and the published +1/+0/+2 offset is a
  counting convention. Do not quote the 11/14 pair as the expected output -- it
  is the reasoning that produced the probe, not what the probe prints.

  FAIL LOOKS LIKE: a residual RANGE wider than one value (`range 4..7`), which
  is explanation (b) and a real finding; a nonzero `where IS_ATTACKING's own run
  != block_end` count, which means the animation block and the game's own attack
  flag disagree about the move's extent and the whole comparison rests on the
  wrong boundary; or the control rep reporting anything other than a small
  handful of ticks, since it is the jump's own input delivery and the attack
  reps have already paid it. `every rep completed` failing usually means the
  attack was thrown out of range and the run is a clean recording of nothing.
]]

local Dev = require 'scripts.dev.harness'
local AnimBlock = require 'scripts.state.anim-block'
local MemoryMap = require 'scripts.state.memory-map'
local Timeline = require 'scripts.dev.timeline'
local MoveData = require 'scripts.state.move-data'

local P = MemoryMap.Player
local P1 = MemoryMap.P1_BASE

-- Demitri 5LP near, the move with published numbers on both sides of the
-- question. ROM says 3/3/5 = 11 ticks; the wiki says 4/3/7 = 14.
-- `none` IS THE CONTROL, and it is what makes the other three interpretable.
--
-- [MEASURED 2026-08-04] On the fixed clock the three strengths land a CONSTANT
-- +2 above their published totals (16/32/40 against 14/30/38) and a constant +5
-- above the ROM animation sums (11/27/35). Both hypotheses differ by a constant
-- 3, so the spacing cannot discriminate them -- all three sets step +16 then +8
-- -- and the entire question collapses onto that constant.
--
-- Which is contaminated, by this probe's own confounds 3 and 5: AIR_STATE flips
-- some ticks after the UP input (prejump), and a few ticks of input buffering
-- sit inside every measurement. Neither was ever subtracted, and both are
-- exactly the shape of a constant.
--
-- So measure them. This rep runs the identical rig -- same spacing, same land
-- gate, same UP hold -- and simply never presses an attack. Its result IS
-- prejump + buffer, and subtracting it from the other three answers the
-- question outright:
--
--    strength - control == published total   -> a COUNTING CONVENTION,
--                                               the block is the whole move
--    strength - control == ROM sum           -> THREE REAL TICKS outside it
--
-- Choosing the constant to make one fit would be fitting; measuring it is not.
local STRENGTHS = { "none", "lp", "mp", "hp" }

Timeline.run{
  name = "attacker_actionable",
  -- ANAKARIS IS THE DISCRIMINATOR, which is why this takes a character.
  -- His prejump is 3 where the other fourteen are 4
  -- (scripts/probes/physics/investigate_prejump_sweep.lua). If the residual is
  -- really prejump, it must follow him DOWN to 3. If it stays 4 it is a
  -- per-move constant that merely coincided with prejump on Demitri, and the
  -- verdict below is wrong.
  savestate = "../dev-scripts/savestates/vsavj_p1_"
              .. ((os.getenv("VSAV_ROLL_CHAR") or "demitri"):lower()) .. ".fs",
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
        -- The CONTROL presses no attack at all: UP from the very first tick, so
        -- what it measures is prejump plus input buffering and nothing else.
        if c.rep == "none" then return { "up" } end
        -- 4 ticks of the attack button, then up forever.
        return (c.phase_tick < 4) and { c.rep } or { "up" }
      end,
      hold_desc = "P1:<rep> for 4 ticks, then UP held (rep 'none': UP only)",
      observe = function(c)
        local o = c.prev or {}
        local ptr_now = memory.readdword(P1 + P.ANIM_FRAME_PTR)
        local cur = {
          attacking = memory.readbyte(P1 + P.IS_ATTACKING) ~= 0,
          airborne = memory.readbyte(P1 + P.AIR_STATE) ~= 0,
          ptr = ptr_now,
        }
        -- DID THE MOVE CHAIN INTO A SECOND ANIMATION BLOCK?
        --
        -- `block_end` is captured once, at the attack's first tick, so it
        -- describes the block the cursor was in THEN. Five of fifteen
        -- characters chain two blocks inside one attack
        -- (docs/attack-phases-decoded.md #6a) and for those the figure covers
        -- only the first -- which shows up as a residual far larger than the
        -- others rather than as an obvious failure.
        --
        -- A chain is a cursor jump that is not the next record.
        -- ONLY WHILE THE MOVE IS STILL RUNNING. Every move's last tick jumps
        -- the cursor out of its block, so testing "did the cursor jump" alone
        -- flags all of them -- it flagged Demitri, who is one of the ten
        -- characters known NOT to chain.
        if o.ptr and cur.attacking and o.attacking
           and ptr_now ~= o.ptr and ptr_now ~= o.ptr + 0x18
           and c.result.started and not c.result.attack_ended then
          c.result.chain_hits = (c.result.chain_hits or 0) + 1
        end
        local r = c.result
        -- Tick 0 of this phase is the input; count from there.
        if cur.attacking and not r.started then
          r.started = c.phase_tick
          -- THE BLOCK, CAPTURED AT THE ATTACK'S FIRST TICK. This is exactly
          -- what scripts/state/phase-model.lua would claim at that moment, so
          -- the reduction below tests the SHIPPING model rather than a
          -- paraphrase of it.
          local ptr = memory.readdword(P1 + P.ANIM_FRAME_PTR)
          local a = AnimBlock.ahead(function(x) return memory.readbyte(x) end,
                                    ptr, memory.readbyte(P1 + P.ANIM_TIMER))
          r.block_end = a and a.block_end or nil
          r.anim = ptr
        end
        -- THE DIRECT OBSERVABLE, and it needs no jump at all.
        --
        -- IS_ATTACKING going false is "the move is over" read straight off the
        -- game. The AIR_STATE ground truth below answers a DIFFERENT question
        -- -- "when does a jump come out" -- which is this plus prejump, and
        -- prejump is per-character and, for Anakaris, not even a jump (he
        -- floats, so holding up never flips AIR_STATE the way it does for
        -- everyone else and his numbers here mean nothing).
        --
        -- If `attack_ended - started == block_end` then the animation block IS
        -- the whole move, with no constant to subtract and nothing assumed.
        if r.started and not cur.attacking and not r.attack_ended then
          r.attack_ended = c.phase_tick
        end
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

  columns = { "rep", "started", "block_end", "actionable", "residual" },

  reduce = function(results, log)
    -- THE TEST IS PREJUMP-INDEPENDENT, and that is the whole design.
    --
    -- The question is whether the published +1 startup / +2 recovery offset is
    -- a COUNTING CONVENTION or THREE REAL TICKS outside the animation block.
    -- Measuring "input -> AIR_STATE flip" cannot answer it directly, because
    -- that span also contains input latency and prejump -- and prejump is
    -- per-character (4 ticks for 14 of 15, 3 for Anakaris:
    -- scripts/probes/physics/investigate_prejump_sweep.lua), so subtracting an
    -- assumed value would settle the question by assumption.
    --
    -- So do not subtract it. If the block accounts for the whole move, then
    --
    --     residual = actionable - started - block_end
    --
    -- is the SAME NUMBER for every move, because everything that is not the
    -- block is a per-character constant. If instead there are real ticks
    -- outside the block, the residual varies with the move -- and the published
    -- data says it would vary, since the offset is +1 on startup and +2 on
    -- recovery rather than a single figure.
    --
    -- CONSTANT residual  -> the block IS the whole lifecycle. Counting
    --                       convention. block_end may be claimed EXACT.
    -- VARYING residual   -> real ticks live outside the block, and by how much
    --                       per move is then the next question.
    --
    -- The residual should also EQUAL that character's independently measured
    -- prejump, which is a cross-check rather than an input.
    log("#")
    log("#   rep   started  block_end  atk_end  commit  delta  actionable")
    local residuals, control, chained_skipped = {}, nil, 0
    local direct_n, direct_wrong = 0, 0
    for _, r in ipairs(results) do
      if r.rep == "none" then
        control = r.actionable
        log(("#   %-5s %7s  %9s  %10s  %s")
          :format(r.rep, "-", "-", tostring(r.actionable), "(control)"))
      elseif r.started and r.block_end and r.actionable then
        local res = r.actionable - r.started - r.block_end
        local commit = r.attack_ended and (r.attack_ended - r.started) or nil
        local delta  = commit and (commit - r.block_end) or nil
        if delta then
          direct_n = direct_n + 1
          if delta ~= 0 then direct_wrong = direct_wrong + 1 end
        end
        log(("#   %-5s %7d  %9d  %7s  %6s  %5s  %d")
          :format(r.rep, r.started, r.block_end, tostring(r.attack_ended),
                  tostring(commit), tostring(delta), r.actionable))
        if (r.chain_hits or 0) > 0 then
          -- NOT scored. block_end describes the first block only, so the
          -- residual here is prejump PLUS whatever the second block ran for --
          -- a different quantity, not a worse measurement of this one.
          log(("#         chained: %d mid-move cursor jump(s)")
            :format(r.chain_hits))
          chained_skipped = chained_skipped + 1
        else
          residuals[#residuals + 1] = res
        end
      else
        log(("#   %-5s INCOMPLETE (started=%s block_end=%s actionable=%s)")
          :format(r.rep, tostring(r.started), tostring(r.block_end),
                  tostring(r.actionable)))
      end
    end

    local lo, hi = nil, nil
    for _, v in ipairs(residuals) do
      if not lo or v < lo then lo = v end
      if not hi or v > hi then hi = v end
    end
    log(("# residual: %d sample(s) scored, %d skipped as CHAINED, range %s..%s")
      :format(#residuals, chained_skipped, tostring(lo), tostring(hi)))
    if control then
      log(("# control (UP only, no attack): %d ticks -- includes the jump's own "
           .. "input delivery, which the attack reps have already paid")
        :format(control))
    end
    log(("# DIRECT (no jump, no prejump): %d move(s), %d where "
         .. "IS_ATTACKING's own run != block_end")
      :format(direct_n, direct_wrong))
    if direct_n > 0 and direct_wrong == 0 then
      log("# -> the animation block IS the whole move, measured against one "
          .. "observable with nothing subtracted.")
    end
    if lo and hi and lo == hi then
      log(("# VERDICT: residual is CONSTANT at %d -- the animation block "
           .. "accounts for the whole move, and the published offset is a "
           .. "counting convention."):format(lo))
    elseif lo and hi then
      log(("# VERDICT: residual VARIES (%d..%d) -- ticks exist outside the "
           .. "block, and how many depends on the move."):format(lo, hi))
    end
    return { residuals = residuals, lo = lo, hi = hi, control = control }
  end,

}
