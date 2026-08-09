--[[
  Does an animation frame actually last as long as its ROM byte says?

  THE CHECK docs/wakeup-decoded.md #20 ASKED FOR, AND NOBODY HAS EVER RUN. That
  section says it outright: every startup / active / recovery figure this
  project derives is a sum of animation frame records' `+0x00` durations, and
  `[OPEN] every phase triple. Nothing has checked a startup/active/recovery
  against a running game. They are plausible, and this project has shipped
  plausible before.`

  It also pointed out that the wakeup rig already captures what it needs, and
  it was right: `ANIM_FRAME_PTR` (+0x1C) identifies the current frame record
  and the recorder samples it per TICK, so the observed dwell of every frame is
  already in the stream. This is a REDUCTION over a recording, not a new
  instrument.

      for each run of constant ANIM_FRAME_PTR:
          observed_dwell == byte at (that pointer) + 0x00

  WHY THE TWO SIDES ARE INDEPENDENT, which is the whole value. The left side is
  counted -- how many ticks the cursor sat still. The right side is read -- one
  byte of ROM. Nothing computes one from the other, so agreement is evidence
  and not arithmetic. If they disagree, every phase figure derived from that
  byte is wrong and we would rather know before publishing from them.

  WHAT THE FIRST RUN FOUND, which narrowed the question and then widened the
  answer. Scoring every run gave 16 wrong of 51, all SHORT -- and short, never
  long, is the tell: a frame does not overrun its timer, it gets REPLACED. This
  scenario mashes six buttons, so cancels abandon frames constantly. Separating
  the frames that were allowed to finish gives a clean three-way result, and the
  third part was not expected:

    INTERIOR frames (no terminator, cursor steps to ptr + 0x18)
        dwell == duration EXACTLY.  35 of 35, 5 distinct durations.
        That is #20's question, answered.
    0x80 terminator
        dwell << duration -- the frame is never spent, exactly as
        scripts/state/anim-block.lua's rule says.
    0x40 terminator (loop-back)
        dwell == duration + 1.  MEASURED, Morrigan: 0x17D74C read 7 against a
        ROM 6 on six separate passes, and 0x17D2B4 read 6 against 5.

  THAT LAST ONE IS A FINDING, NOT A TOLERANCE, and it is asserted as `+1
  exactly` so a future run can break it. It is very likely the same +1 that
  docs/wakeup-decoded.md #17 derived from the other direction -- "the exit costs
  one tick MORE than the block" -- now visible directly on the cursor rather
  than inferred from a phase length. It does NOT license changing any published
  block sum: `total` in anim-block.lua is anchored on measured SLIDE lengths
  (Zabel 20, Aulbath 24), which are what a phase handler observes, and a phase
  that tests before animating can exit before that extra tick is spent. Two
  different questions about the same frame. See docs/attack-phases-decoded.md.

  THREE THINGS THAT WOULD MAKE THIS PASS ON NOTHING, all guarded:

    * ZERO RUNS SCORED is a FAILURE, not a pass. A capture where the cursor
      never moved -- a paused game, a savestate that did not load, a wrong
      base -- produces no comparisons at all, and "0 wrong" reads exactly like
      success. The probe demands a floor.
    * THE FIRST AND LAST RUNS ARE TRUNCATED and are skipped and reported, never
      scored. We joined the first frame partway through and the recording ends
      inside the last one. Scoring them measures the recording's edges.
    * HIT-FREEZE STOPS THE ANIMATION CLOCK. A frame overlapping hit-stop dwells
      longer than its duration and would score as WRONG while the ROM byte is
      perfectly correct. Those runs are separated and counted, not quietly
      dropped -- if the frozen bucket is large the run was a poor test, and
      that is a fact about the run rather than about the game.

    lemalta test --alongside \
      --lua scripts/probes/anim/verify_anim_dwell.lua \
      --log anim_dwell-morrigan.log --marker DWELL_DONE --timeout 300

    VSAV_ROLL_CHAR=<slug>   which savestate to load (default morrigan)
    VSAV_DWELL_MIN=<n>      minimum scored runs required (default 20)

  PASS, all four:
    * `scored N, wrong 0` with N >= the floor (35 for Morrigan at 170 ticks);
    * the scored bucket carries >= 2 distinct ROM durations -- a stream of
      identical 4-tick frames cannot tell a correct reading from one that
      always answers 4;
    * every overrun is a 0x40 loop-back by EXACTLY +1, `0 unexplained`;
    * more frames scored than skipped for freeze or an unreadable pointer.

  FAIL LOOKS LIKE: any non-zero wrong count; `0 checked`, which is a capture
  that could not have falsified anything and reads exactly like success; a
  single distinct duration; or an unexplained overrun, which would mean the
  exclusion is hiding a phenomenon rather than naming one.

  Output lands beside this script as anim_dwell-<slug>.ndjson.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'
local Scenario  = require 'scripts.dev.scenario'
local AnimBlock = require 'scripts.state.anim-block'

local want = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end
local MIN_RUNS = tonumber(os.getenv("VSAV_DWELL_MIN") or "") or 20

local run = Dev.begin{
  title = "an animation frame lasts as long as its ROM duration byte says",
  log = "anim_dwell-" .. slug .. ".log", marker = "DWELL_DONE",
  savestate = want,
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- P1 THROWS MOVES, and that choice is the experiment rather than scenery.
-- Idle and walk blocks are long uniform runs of one duration; attack blocks are
-- where the durations VARY (Demitri 5HP far is 2,3,3,3,10,7,7). A capture of a
-- standing character would satisfy "0 wrong" without ever testing whether the
-- byte is read correctly, which is why the distinct-duration floor below
-- exists and why the plan mashes buttons.
local toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
               and 6 or 4

local HORIZON = 170
local plan = {}
for i = 1, HORIZON do
  -- Rotate through the six normals so several different blocks are walked, and
  -- leave gaps so each one runs to its own end rather than being cancelled.
  local phase = i % 24
  plan[i] = Scenario.row{
    p1 = {
      dir = (phase < 3) and toward or 5,
      lp = phase == 4, mp = phase == 8, hp = phase == 12,
      lk = phase == 16, mk = phase == 20, hk = phase == 0,
    },
  }
end

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.PHASES, name = "anim_dwell-" .. slug }
rec:start()
rec:rollout{ steps = HORIZON, inputs = plan }
rec:stop()

log(("recorded %d ticks"):format(#rec.rows))

-- ---------------------------------------------------------------------
-- The reduction
-- ---------------------------------------------------------------------

-- Runs of constant ANIM_FRAME_PTR, in order, each carrying whether hit-freeze
-- was active at any point inside it.
local runs = {}
for i, r in ipairs(rec.rows) do
  local last = runs[#runs]
  if last and last.ptr == r.anim then
    last.dwell = last.dwell + 1
    last.last_row = i
    if (r.freeze or 0) ~= 0 then last.frozen = true end
  else
    runs[#runs + 1] = { ptr = r.anim, dwell = 1, first_row = i, last_row = i,
                        frozen = (r.freeze or 0) ~= 0 }
  end
end

log(("%d runs of constant ANIM_FRAME_PTR"):format(#runs))

-- WHY EVERY RUN IS NOT SCORABLE, and how the game itself says which are.
--
-- The first version of this probe scored all of them and reported 16 wrong of
-- 51, the first being `dwelt 2, ROM says 3` -- short by one. Short, not long,
-- and that is the tell: a frame does not overrun its duration, it gets
-- REPLACED. This scenario mashes six buttons; every cancel and every new move
-- abandons the current frame partway through, and the duration byte is still
-- perfectly correct about how long it WOULD have lasted.
--
-- So the question this probe can honestly ask is narrower than it first looked:
-- *does a frame allowed to run out last exactly its duration?* The
-- discriminator is mechanical rather than a judgement -- the cursor either
-- stepped to the very next record in the block, or it did not:
--
--   next.ptr == ptr + 0x18   the frame timer expired and the block advanced
--   anything else            a new animation was loaded over it
--
-- Terminator frames are excluded as well, and for a different reason: a 0x40
-- loops to the block's start and a 0x80 is NEVER SPENT at all, so neither
-- lands on ptr + 0x18 and neither should be expected to dwell its duration.
--
-- THE EXCLUSION IS ITSELF CHECKED, because "skip what disagrees" is how a
-- check gets fitted until it passes. If interruption is really the cause then
-- every excluded run must dwell LESS than its duration -- a cut-short frame
-- cannot last longer than the full one. Any that overrun are counted
-- separately and FAIL, because that would be a different phenomenon wearing
-- this one's clothes.
local checked, wrong, frozen_skipped, edge_skipped, unreadable = 0, 0, 0, 0, 0
local cut_short, overran = 0, 0
local loop_plus_one, unexplained = 0, 0
local durations = {}
local first_bad, first_overrun = nil, nil

for i, u in ipairs(runs) do
  local nxt = runs[i + 1]
  -- TRUNCATED AT BOTH ENDS. The first run was joined partway through and the
  -- last is cut off by the end of the recording; scoring either measures where
  -- the capture started and stopped, not the game.
  if i == 1 or i == #runs then
    edge_skipped = edge_skipped + 1
  elseif u.frozen then
    -- The animation clock does not advance during hit-stop, so the dwell is
    -- the duration PLUS the freeze. Counted, not dropped: a large bucket here
    -- means the run was a poor test of this question.
    frozen_skipped = frozen_skipped + 1
  elseif type(u.ptr) ~= "number" or u.ptr < 0x100000 then
    -- Animation blocks live above 0x100000. A pointer below it is not one --
    -- a struct sampled mid-write, or a state with no animation -- and reading
    -- a duration out of it would compare against the OPCODE view.
    unreadable = unreadable + 1
  else
    local rom_dur = memory.readbyte(u.ptr + AnimBlock.OFF.DURATION)
    local flags   = memory.readbyte(u.ptr + AnimBlock.OFF.FLAGS)
    local term    = AnimBlock.band(flags, 0xC0) ~= 0
    local advanced = nxt and nxt.ptr == u.ptr + AnimBlock.FRAME_SIZE

    if term or not advanced then
      -- Interrupted, or a terminator. Not scored -- but audited, because the
      -- whole exclusion rests on these being SHORT.
      if u.dwell > rom_dur then
        overran = overran + 1
        -- AN END TERMINATOR OVERRUNS BY EXACTLY ONE, and that is a measured
        -- claim rather than a tolerance. See the header. `[ROM]` the extra
        -- tick is the one where ANIM_TIMER reads 0 and `st.b 0x21(a6)`
        -- (0x01507E) raises ANIM_NEW_FLAG -- the cursor does not move, so the
        -- frame is still on screen for it.
        local ends = AnimBlock.band(flags, AnimBlock.FLAG_END) ~= 0
        if ends and u.dwell == rom_dur + 1 then
          loop_plus_one = loop_plus_one + 1
        else
          unexplained = unexplained + 1
          if not first_overrun then
            first_overrun = ("row %d  ptr 0x%06X  dwelt %d  ROM says %d  flags 0x%02X")
              :format(u.first_row, u.ptr, u.dwell, rom_dur, flags)
          end
        end
      else
        cut_short = cut_short + 1
      end
    else
      checked = checked + 1
      durations[rom_dur] = (durations[rom_dur] or 0) + 1
      if u.dwell ~= rom_dur then
        wrong = wrong + 1
        if not first_bad then
          first_bad = ("row %d  ptr 0x%06X  dwelt %d  ROM says %d")
            :format(u.first_row, u.ptr, u.dwell, rom_dur)
        end
      end
    end
  end
end

local distinct = 0
for _ in pairs(durations) do distinct = distinct + 1 end

log(("scored %d, wrong %d  |  not scored: %d cut short/terminator, %d edge, "
     .. "%d frozen, %d unreadable")
    :format(checked, wrong, cut_short, edge_skipped, frozen_skipped, unreadable))
log(("overran: %d total -- %d are a 0x40 loop-back by EXACTLY +1, %d unexplained")
    :format(overran, loop_plus_one, unexplained))
local shape = {}
for d, n in pairs(durations) do shape[#shape + 1] = ("%dt x%d"):format(d, n) end
table.sort(shape)
log("durations seen: " .. table.concat(shape, "  "))
if first_bad then log("first disagreement: " .. first_bad) end
if first_overrun then log("first OVERRUN: " .. first_overrun) end

-- ---------------------------------------------------------------------
-- The assertions
-- ---------------------------------------------------------------------

-- The one that makes this evidence. Stated before the count so that a run
-- which measured nothing fails LOUDLY rather than reporting a clean zero.
Dev.check(run, checked >= MIN_RUNS,
  ("scored at least %d frame runs (got %d) -- 0 wrong over 0 runs is not a pass")
    :format(MIN_RUNS, checked))

Dev.check(run, distinct >= 2,
  ("the scored frames carry at least 2 distinct ROM durations (got %d) -- a "
   .. "stream of identical frames cannot distinguish a correct read from one "
   .. "that always answers the same number"):format(distinct))

Dev.check(run, wrong == 0,
  ("every scored frame dwelt exactly its ROM duration (%d wrong of %d)%s")
    :format(wrong, checked, first_bad and ("; first: " .. first_bad) or ""))

-- THE CHECK ON THE EXCLUSION. Everything not scored was excluded on the theory
-- that the frame was replaced before its timer ran out -- and a replaced frame
-- can only be SHORTER than a complete one. If any of them overran, that theory
-- is wrong and the scored figure above was arrived at by discarding the
-- evidence against it.
Dev.check(run, unexplained == 0,
  ("every overrun is a 0x40 loop-back frame overrunning by EXACTLY +1 "
   .. "(%d of %d; %d unexplained)%s")
    :format(loop_plus_one, overran, unexplained,
            first_overrun and ("; first: " .. first_overrun) or ""))

-- Not a pass/fail condition, a QUALITY one: if most runs were skipped the
-- headline number is thin, and that should be visible rather than inferred
-- from the log.
Dev.check(run, checked > (frozen_skipped + unreadable),
  ("more frames were scored (%d) than were skipped for freeze or an "
   .. "unreadable pointer (%d + %d)")
    :format(checked, frozen_skipped, unreadable))

Dev.finish(run)
