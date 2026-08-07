--[[
  WHICH BUTTON ON FRAME N WOULD HAVE MADE IT LAND? -- the search half, live.

  scripts/probes/macro/verify_macro_oracle.lua proved the counterfactual
  machinery: a macro's rows are a rollout input plan, one edit produces a
  bit-exact divergence, and the machine comes back unchanged. It answers "does
  THIS edit matter", one edit at a time, and it reports a DIVERGENCE.

  That is not the question the feature was asked for. *"Which button on frame
  34 would have made this reversal land"* needs two things that a divergence
  is not:

    WHICH   a candidate SET evaluated at one fixed step, not one variant.
    LAND    an OUTCOME predicate. A button that changes the future and still
            whiffs reports DIVERGE in exactly the same words as one that hits,
            so ranking candidates by divergence answers a question nobody
            asked.

  MacroOracle.sweep / .outcome / .answer are that half, specced offline in
  scripts/tests/macro_oracle_sweep_spec.lua (40 cases, no emulator). This probe
  is what says they are wired: an offline spec passes perfectly while nothing
  reaches the machine.

  ---------------------------------------------------------------------------
  WHAT CHANGED ON 2026-08-07, AND WHY IT IS NOT "THE TIE IS FIXED"

  The 2026-08-06 run ended:

    ANSWER: LP/MP/HP/LK/MK/HK (tied) at step 13 | landed 6, missed 1

  All six buttons started an attack on step 13 and produced BYTE-IDENTICAL
  traces across `tick / atk / x / p2sub`, so the oracle correctly reported a
  six-way tie: on those four addresses the six really are indistinguishable.
  Morrigan was out of range for the whole window, so nothing connected and the
  differences between a jab and a fierce were not in any watched byte.

  THE TRAP IN FIXING THAT, stated before the fix because it is the whole
  difficulty: ANY column that merely VARIES breaks the tie. Add an RNG-fed
  byte, a drifting counter, a position, and the six-way tie disappears, the
  oracle starts naming a winner, and the probe looks repaired while ranking
  noise. Recognising a motion CONSUMES the shared RNG at 0xFF80D4, so an
  RNG-fed value differs between arms for a reason that has nothing to do with
  what the button does -- it is disqualified even though it "varies per arm".

  So the bar is not "the tie broke". The bar is that each added column is
  CAUSALLY DOWNSTREAM of which button was pressed, and that the run can still
  report a tie when a tie is the truth. Two columns were added:

    p1anim   P1's ANIM_FRAME_PTR (+0x01C, longword, 0xFF841C).
             WHY IT IS CAUSAL, not incidental: a button selects a move, the
             move's animation is loaded from that character's own animation
             table, and the pointer is where the cursor lands. Demitri's six
             standing normals are six DISJOINT address ranges  [ROM]:

               5LP 0x12D272 / 0x12D2BA      5LK 0x12D55A / 0x12D5BA
               5MP 0x12D302 / 0x12D37A      5MK 0x12D61A / 0x12D6AA
               5HP 0x12D40A / 0x12D4B2      5HK 0x12D752 / 0x12D7FA

               python3 tools/anim_names_from_rom.py --char DE
               python3 tools/box_tables_from_rom.py --phases --char demitri

             (two blocks per button: the close and far proximity variants;
             both carry the same label, so the check below is on the LETTER,
             not on which of the pair fired.) No RNG is read on that path --
             the animation is a table index, and this probe checks the claim
             rather than asserting it: each arm's pointer must resolve to a
             block whose Ghidra label NAMES the button that produced it.

    p2hp     P2's WHITE_LIFE (+0x050, word, 0xFF8850) -- the hit predicate.
             WHY IT IS CAUSAL: it moves only when damage registers, by the
             connecting move's WHITE_DAMAGE, a per-move ROM constant. It is
             also what makes the RANKING mean anything: all six start on the
             same step, but they CONNECT on different steps, ordered by each
             move's ROM startup.

  THE ANIMATION COLUMN AND THE HIT COLUMN DO DIFFERENT JOBS and neither
  replaces the other. p1anim separates the six at the attack's FIRST step,
  before anything has connected and whether or not anything ever does. p2hp is
  what "landed" means, and it is what orders them.

  ---------------------------------------------------------------------------
  THE THREE CONTROLS THAT SAY THIS IS SIGNAL AND NOT NOISE

  1. THE TIE IS REPRODUCED, LOCALLY. At the step the attack starts, the four
     OLD columns are byte-identical across all six arms -- the 2026-08-06
     result, still true, now shown to be a property of the WATCH SET rather
     than of the buttons. On that same step the p1anim column is pairwise
     distinct. That is the tie-break in isolation.

  2. A GENUINE TIE STILL TIES. One arm is run a SECOND time and compared
     against its own first run over all six columns. A column that separates
     six different buttons must not separate one button from itself; if it
     does, the ranking is reading something that is not a consequence of the
     input. `answer` over that pair must report ONE signature.

  3. THE ORDER IS PREDICTED FROM ROM, NOT READ OFF THE RUN. Demitri's standing
     normals have startups LP 3, LK 4, MP 5-6, MK 5-6, HP 7-8, HK 9
     (box_tables_from_rom.py --phases). Both chains are strictly increasing
     across close/far, so the connect steps must satisfy

         LP < MP < HP      and      LK < MK < HK

     A ranking off a column that varies for unrelated reasons has no reason to
     come out in that order; four adjacent pairs is a 1-in-16 coincidence.

  ---------------------------------------------------------------------------
  WHAT IT ACTUALLY DOES

  Walks P1 into Morrigan until the game stops him -- gating on the published
  distance, not on a frame count -- backs off a few frames so the take has
  somewhere to walk, then records a take in which P1 WALKS FORWARD AND NEVER
  ATTACKS and which ENDS AT POINT-BLANK RANGE. That last part is what makes
  the hit predicate evaluable at all; the 2026-08-06 take ended out of range,
  which is why P2 never moved in it.

  It then puts the machine back on the take's own anchor with macro.seek(0)
  and asks one question seven ways at plan step 12:

    none  the row as recorded, buttons cleared -- THE CONTROL ARM
    LP MP HP LK MK HK   the same row with one button added

  Outcome predicate: P2's WHITE_LIFE drops below what it was at the anchor, at
  or after step 12. P1's IS_ATTACKING is still evaluated per arm as a SECOND
  outcome, because "the attack started" and "the attack connected" are
  different facts and the run needs both -- all six starting and only some
  connecting is a real and interesting result, not a failure.

  ---------------------------------------------------------------------------
  RUN IT (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls this probe after "# loading savestate" and times out looking exactly
  like a hang in the probe -- docs/harness.md §1):

    lemalta test vsavj --alongside \
      --lua scripts/probes/macro/verify_button_oracle.lua \
      --log verify_button_oracle.log \
      --marker BUTTON_ORACLE_DONE --timeout 300

  `--log` IS A BARE FILENAME ON PURPOSE: lemalta resolves it beside this
  script, which is where FBNeo's chdir() puts it, and it matches this file's
  own Dev.begin{log=} exactly. The log lands at
  scripts/probes/macro/verify_button_oracle.log.

  The timeout is 300 rather than 240 because the run grew: the approach adds
  up to ~300 live frames and there are now TEN rollouts rather than nine.

  DELETE THE OLD LOG FIRST, or at least know it is there:

    rm -f scripts/probes/macro/verify_button_oracle.log

  a `SUMMARY: 22 passed` sitting at that path is the 2026-08-06 run, and if
  this one times out the poller will hand it back looking live. It is
  recognisable -- this revision reports 41 checks, not 22 -- but only if you
  are looking.

  ---------------------------------------------------------------------------
  EXPECT

  PASS is `SUMMARY: 41 passed, 0 failed`. The count is NOT the pass condition
  -- the verdict lines are. A different total means someone added or removed a
  check; a different ANSWER line means something broke.

  `[NOT YET RUN 2026-08-07]` -- this revision has not been run live, because
  the session that wrote it was barred from launching anything. The numbered
  expectations below are PREDICTIONS from ROM plus the 2026-08-06 measurement,
  and the first run should be read as testing them. Say so if they disagree;
  do not quietly adjust them.

    # approach: gap 218 -> 62 over 84 frame(s), wall after 8 stalled
    # take: 48 row(s), x 245 -> 302, gap at anchor 62 -> 74 -> 60
    plan: 40 step(s) | taken 40 | padded 0 | truncated 9 | closed 0
    DETERMINISM: EQUAL over 40 step(s) x 6 watch(es)
    BASELINE:    P1 never attacks in the take (atk stays 0 for 40 step(s))
    BASELINE HP: P2's health never moves in the take
    ARM none  EQUAL over 40 step(s) x 6 watch(es)   | no attack | no hit
    ARM LP    DIVERGE at step 13, watch 5 (p1anim)  | attack at 13 | HIT at 16
    ARM MP    DIVERGE at step 13, watch 5 (p1anim)  | attack at 13 | HIT at 18
    ARM HP    ...                                   | attack at 13 | HIT at 20
    ARM LK/MK/HK likewise, connecting later than their punch counterparts
    TIE-BREAK at step 13: old columns 13/1/302/0 on all six; p1anim
              LP 5LP@0x12D272  MP 5MP@0x12D302  HP 5HP@0x12D40A
              LK 5LK@0x12D55A  MK 5MK@0x12D61A  HK 5HK@0x12D752
    TIE CONTROL: LP run twice is EQUAL over 40 step(s) x 6 watch(es) | 1 sig
    ROM ORDER: 4 adjacent pair(s) checked, 0 out of order
    ANSWER: LP at step 16 | landed 6, missed 1, refused 0 | 7 distinct
    # the answer: macro row 11 -> press LP

  The exact step numbers, the gap figures and the x values are rig-dependent
  and are NOT the expectation. These are:

    * the six arms are PAIRWISE DISTINCT over the six columns, and at the
      attack's first step they are identical on the OLD four and distinct on
      p1anim. Both halves. Distinct-on-everything would mean the tie was never
      a property of the watch set; identical-on-everything means nothing was
      added.
    * every arm's animation block LABEL contains its own button's letters.
      That is the causality claim, checked rather than asserted. A mismatch is
      a finding either way: the Ghidra label is wrong, or the button produced
      a move nobody expected. It is not a pass.
    * the tie control: one arm run twice is EQUAL, and `answer` over the pair
      reports ONE signature. This is the check that would go red if a column
      were carrying something that is not a function of the input.
    * at least 3 of the six CONNECTED. Fewer means the take did not end in
      range and every ranking below it is about startup that never mattered.
    * `LP < MP < HP` and `LK < MK < HK` on the connect steps, with at least 2
      adjacent pairs evaluable.
    * the control arm `none` neither attacked nor hit.
    * `answer().vacuous = false`, and MORE THAN ONE distinct signature -- the
      point of the whole change is that it is no longer 1.
    * 10 rollouts really ran and restored, and the machine hash is identical
      before and after all of them.

  `truncated 9` is correct and not a defect: a 49-row take against a 40-step
  window drops 9 rows and says so.

  FAIL LOOKS LIKE:

    * `TIE-BREAK: the six arms share N animation(s)` -- two buttons landed in
      one block. Either the input for one arm never reached the machine, or
      p1anim is not being read where the attack is loaded.
    * `TIE CONTROL: ... DIVERGE` -- STOP. A candidate has been separated from
      ITSELF, so at least one watched address is not a function of the input
      and every ranking in the run is noise. This is the most important red
      line in the file.
    * `fewer than 3 arms connected` -- the approach did not put them in range.
      Read nothing into the ranking; the answer is about attacks that whiffed.
    * `ROM ORDER: N out of order` -- the measured order contradicts the ROM
      startups. Either the labels are wrong, the close/far variant assumption
      is wrong, or the connect step is not the first active frame. All three
      are findings; none of them is "adjust the check".
    * `VACUOUS: ... 1 distinct outcome between them` -- every arm did the same
      thing. Suspect injection: `macro.drives(0)`, or open rows (an open row is
      skipped per player at inject time; MacroOracle.plan closes them and
      reports `closed`, so a non-zero `closed` alongside this is the tell).
    * `ARM none ... HIT` -- the predicate is true of the take itself. Every
      other verdict in the run is then about the recording, not the candidates.
    * a landing at a step < 12 -- the alignment bug. MacroOracle.outcome
      refuses it, so it surfaces as REFUSED rather than as an early winner.
    * `DETERMINISM: DIVERGE` -- stop; the rollout is not deterministic from
      this anchor and nothing else in the log means anything.

  MADE TO FAIL, THREE WAYS, OFFLINE [MEASURED 2026-08-07]. The reduction this
  probe drives is specced, so the perturbations are cheap and repeatable --
  see the "breaking a six-way tie" section of
  scripts/tests/macro_oracle_sweep_spec.lua, which records each edit and the
  case it turns red: every arm given the same animation address (the tie-break
  case), the connect steps shuffled so HP lands before LP (the ROM-order
  case), and the replica arm given a different connect step (the tie control).
  Three perturbations, three different cases red, one each.

  The earlier live perturbation still stands and is the one that covers the
  wiring: the sweep loop was made to run the BASELINE plan for every arm --
  what injection failing for the varied player produces -- and came back
  `19 passed, 3 failed` with `VACUOUS: 7 candidate(s) produced 1 distinct
  outcome between them`, while every rollout still ran, still restored, and
  the hash round trip stayed clean [MEASURED 2026-08-06].

  A FLAKE TO EXPECT, and how to tell it from a real failure. Two runs timed out
  at 240s with the log stopping dead at `# ok recording is really on` -- and
  `lemalta status` afterwards showed TWO instances of this checkout on :3. That
  is the co-tenant hazard in docs/harness.md §1 presenting a few lines later
  than it does for a savestate load. The unperturbed probe passed immediately
  on a cleared rig, on the same binary. `lemalta nuke --on :3`, then retry;
  never conclude anything from a run whose log stops before `plan:`.
]]

local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local Frameskip  = require 'scripts.state.frameskip'
local MO         = require 'scripts.state.macro-oracle'
local AnimNames  = require 'scripts.state.anim-names'
local AnimBlock  = require 'scripts.state.anim-block'
local GameMemory = require 'scripts.utilities.game_memory'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local run = Dev.begin{
  title = "which button on frame N would have made it land",
  log = "verify_button_oracle.log",
  marker = "BUTTON_ORACLE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

-- --------------------------------------------------------------- the rig --

local have = type(spec) == "table" and type(spec.rollout) == "function"
         and type(macro) == "table" and type(macro.get_row) == "function"
Dev.check(run, have, "this build exposes spec.rollout and macro.get_row")
if not have then Dev.finish(run); return end

-- STEP == TICK. `watch` samples once per emulated FRAME and VSAV computes one
-- to two logic ticks per frame, so above speed 0 the step index this probe
-- reports as "the frame the button would have landed on" is in the wrong unit.
-- The harness pins speed to 0; this ASSERTS it, because the unit of the answer
-- depends on it.
local speed = memory.readbyte(Frameskip.SPEED_ADDR)
Dev.check(run, speed == 0,
  ("game_speed is 0, so one step is one tick and a landing step is also a "
   .. "tick index (got %d)"):format(speed))
if speed ~= 0 then Dev.finish(run); return end

local P1   = MemoryMap.P1_BASE
local P2   = MemoryMap.P2_BASE
local P    = MemoryMap.Player
local TICK = MemoryMap.SYSTEM_BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER

-- THE WATCH SET, and which column is doing what.
--
--   tick    the liveness witness: incremented once per MainGameLoop iteration,
--           so a rollout that did not really step shows it flat -- which is
--           indistinguishable from "the future is boring".
--   atk     did an attack START. True of all six on the same step, which is
--           exactly why the four original columns could not rank them.
--   x       P1's position; the take's own motion.
--   p2sub   P2's move sub-state. Kept as the diagnostic it has always been:
--           if p2hp never moves but p2sub does, one of those two addresses is
--           being read wrongly and the log says which.
--   p1anim  ADDED 2026-08-07. THE DISCRIMINATOR -- see the header. A longword,
--           because the field is a pointer and a byte of it is a coincidence.
--   p2hp    ADDED 2026-08-07. THE HIT PREDICATE, and the ranking.
--
-- ORDER IS LOAD-BEARING TWICE OVER: MacroOracle.watch pairs names to columns
-- positionally, and the four ORIGINAL columns are deliberately first so the
-- tie-break check below can compare arms on "the old watch set" by taking a
-- prefix rather than by naming addresses a second time.
local OLD_WATCHES = 4
local WATCH_SPEC = {
  { key = "tick",   addr = TICK,                    size = 1 },
  { key = "atk",    addr = P1 + P.IS_ATTACKING,     size = 1 },
  { key = "x",      addr = P1 + P.X_POS,            size = 2 },
  { key = "p2sub",  addr = P2 + P.MOVE_SUBSTATE,    size = 1 },
  { key = "p1anim", addr = P1 + P.ANIM_FRAME_PTR,   size = 4 },
  { key = "p2hp",   addr = P2 + P.WHITE_LIFE,       size = 2 },
}
local WARG, WNAMES = MO.watch(WATCH_SPEC)

-- Column indices BY NAME. Nothing below indexes a watch by a number it
-- remembered; inserting a column would otherwise silently re-point every check.
local COL = {}
for i, n in ipairs(WNAMES) do COL[n] = i end

local STEPS        = math.min(spec.max_steps(), 40)
local VARIANT_STEP = 12          -- well inside the window, so startup has room
local RECORD_LEN   = STEPS + 8   -- longer than the plan, so `truncated` is real
local HIT_MIN      = 3           -- below this the ranking is not a measurement
local BACKOFF      = 6           -- frames of retreat, so the take has room to walk

local function frames(n) for _ = 1, n do emu.frameadvance() end end
local function settle(fn, ...) fn(...); frames(3); return macro.last_error() end
local function x_of() return memory.readword(P1 + P.X_POS) end
local function gap()
  local a, b = x_of(), memory.readword(P2 + P.X_POS)
  return (a > b) and (a - b) or (b - a)
end

-- THE LABELS ARE DEMITRI'S. scripts/state/anim-names.lua carries the DE
-- animation table and nothing else, so a run on another character resolves
-- every pointer to nil and the causality check below becomes unevaluable.
-- Asserted rather than skipped: a check that quietly stops applying is the
-- failure mode this whole file is written against.
local who = GameMemory.get_character(P1)
Dev.check(run, who == "Demitri",
  ("P1 is Demitri (%s) -- anim-names.lua holds the DE animation table only, so "
   .. "on any other character the animation column still SEPARATES the arms but "
   .. "nothing can say the LP arm loaded LP"):format(tostring(who)))

-- ------------------------------------------------------------ the approach --
--
-- GET THEM IN RANGE FIRST, and gate on what the game publishes rather than on
-- a frame count. The 2026-08-06 take ended far apart, so nothing connected and
-- the only outcome available was "an attack started" -- which all six do, on
-- the same step, which is the tie.
--
-- The stop condition is the pushbox wall: walk forward until the gap stops
-- closing. That is a state the game publishes and it needs no guessed distance
-- threshold, which is the same reason docs/measurement.md forbids "wait N
-- frames then sample".

local keys1 = joypadKeys.discover(log, 1)
Dev.check(run, keys1.right ~= nil and keys1.left ~= nil,
  "the joypad key names were DISCOVERED, not invented -- a probe that guessed "
  .. "them presses nothing for the whole run and passes every later check by "
  .. "saying nothing")
if not (keys1.right and keys1.left) then Dev.finish(run); return end

-- Direction from RELATIVE POSITION, never from a facing byte: memory-map records
-- two candidate facing addresses that have never been confirmed.
local p1_left = x_of() < memory.readword(P2 + P.X_POS)
local toward  = p1_left and keys1.right or keys1.left
local away    = p1_left and keys1.left  or keys1.right

local APPROACH_MAX, STALL_N = 300, 8
local gap_start, stalled, walked = gap(), 0, 0
while walked < APPROACH_MAX and stalled < STALL_N do
  local before = gap()
  pcall(joypad.set, { [toward] = true })
  emu.frameadvance()
  walked = walked + 1
  if gap() < before then stalled = 0 else stalled = stalled + 1 end
end
pcall(joypad.set, {})
emu.frameadvance()
local gap_wall = gap()

log(("# approach: gap %d -> %d over %d frame(s), %d stalled at the end")
    :format(gap_start, gap_wall, walked, stalled))

Dev.check(run, gap_wall < gap_start,
  ("the approach CLOSED the gap (%d -> %d) -- if it grew, `toward` is pointing "
   .. "away and the take ends further out than it started")
  :format(gap_start, gap_wall))
Dev.check(run, stalled >= STALL_N,
  ("the approach stopped because THE GAME stopped it (%d stalled frame(s) of "
   .. "%d needed), not because it ran out of its %d-frame budget -- a budget "
   .. "expiry means point-blank was never reached and the hit predicate is "
   .. "about to be unevaluable"):format(stalled, STALL_N, APPROACH_MAX))

-- Back off, so the take has somewhere to walk. Without this P1 is already
-- against the wall, holding forward moves him nothing, and the "the driven
-- input actually moved the game" check below -- which is the take's own
-- non-vacuity gate -- would go red for the right reason at the wrong time.
for _ = 1, BACKOFF do
  pcall(joypad.set, { [away] = true })
  emu.frameadvance()
end
pcall(joypad.set, {})
emu.frameadvance()
local gap_anchor = gap()

-- ------------------------------------------------------------- the take ----
--
-- Walking forward and NEVER ATTACKING, ending point-blank. All three matter: a
-- take of nothing makes every arm agree by having nothing to differ about; a
-- take that already attacked would make the outcome predicate true of the
-- baseline, so every arm would "land" at the same early step; and a take that
-- ends out of range makes the hit predicate unevaluable, which is the state
-- this revision exists to leave.

-- Gate on the state the editor publishes. macro.record() is deferred and the
-- FIRST one in a session takes ~7 frames (the anchor snapshot); input driven in
-- that window lands BEFORE the anchor, so it changes the machine and is not in
-- the take.
macro.record()
local waited = 0
while not macro.is_recording() and waited < 120 do
  emu.frameadvance(); waited = waited + 1
end
Dev.check(run, macro.is_recording(),
  ("recording is really on before any input is driven (%d frames)"):format(waited))

local x_before = x_of()
for i = 1, RECORD_LEN do
  pcall(joypad.set, (i <= RECORD_LEN - 8) and { [toward] = true } or {})
  emu.frameadvance()
end
pcall(joypad.set, {})
settle(macro.stop)

local rows = macro.row_count()
log(("# take: %d row(s) over %d driven frames; x %d -> %d; gap %d -> %d")
    :format(rows, RECORD_LEN, x_before, x_of(), gap_anchor, gap()))

Dev.check(run, rows >= STEPS,
  ("the take covers the whole plan window (%d rows, need %d)"):format(rows, STEPS))
Dev.check(run, x_of() ~= x_before,
  "the driven input actually moved the game (x changed) -- a take of nothing "
  .. "makes every arm below agree by having nothing to differ about")
Dev.check(run, gap() <= gap_wall,
  ("the take ENDS AT LEAST AS CLOSE as the wall the approach found (%d vs %d) "
   .. "-- the whole point of the approach is that the varied step happens in "
   .. "range, and a take that walked away from it leaves the hit predicate "
   .. "measuring nothing"):format(gap(), gap_wall))

local drives_p1 = macro.drives and macro.drives(0)
Dev.check(run, drives_p1 == true,
  ("the macro CLAIMS P1 (macro.drives(0) = %s) -- injectRow skips an unclaimed "
   .. "player entirely, so a false here means every arm presses NOTHING and the "
   .. "sweep returns a clean unanimous 'none of them landed'")
  :format(tostring(drives_p1)))
if drives_p1 ~= true then Dev.finish(run); return end

-- -------------------------------------------------------------- the plan ----

local doc = { get_row = macro.get_row, row_count = macro.row_count }
local base = MO.plan(doc, { steps = STEPS, from = 0 })
log(("# plan: %d step(s) | taken %d | padded %d | truncated %s | closed %d")
    :format(base.steps, base.taken, base.padded, tostring(base.truncated), base.closed))

Dev.check(run, #base.rows == STEPS and base.taken == STEPS and base.padded == 0,
  ("the plan is %d rows entirely from the take (taken %d, padded %d) -- padding "
   .. "would mean the tail is neutral filler and not the recording")
  :format(STEPS, base.taken, base.padded))

-- THE ANCHOR HAS TO BE THE TAKE'S OWN. After recording the machine sits at the
-- END of the take; rolling out from there applies the take's inputs to a state
-- the recording never saw.
local seek_err = settle(macro.seek, 0)
Dev.check(run, seek_err == nil or seek_err == "",
  ("the machine is back on the take's anchor (macro.seek(0): %s) -- without "
   .. "this the plan is applied to a state the recording never saw")
  :format(tostring(seek_err)))

local hash_before = savestate.hash()

-- NON-VACUITY, counted rather than assumed: every spec.rollout that really ran
-- and really restored. A sweep that emitted seven log lines having performed
-- zero rollouts passes any check that counts lines.
local rollouts, restored_all = 0, true
local function roll(plan)
  local r = spec.rollout{ steps = plan.steps, watch = WARG, inputs = plan.rows }
  if r and r.rows and #r.rows == plan.steps then rollouts = rollouts + 1 end
  if not (r and r.restored == true) then restored_all = false end
  return r
end

-- ------------------------------------------------------------- baseline ----

local a = roll(base)
Dev.check(run, a and a.rows and #a.rows == STEPS,
  ("the baseline rollout ran %s step(s)")
  :format(a and a.rows and tostring(#a.rows) or "no"))
if not (a and a.rows) then Dev.finish(run); return end

-- CONTROL -- DETERMINISM. Same anchor, same plan, twice.
local det = MO.diverge(a, roll(base), { names = WNAMES })
log("DETERMINISM: " .. MO.describe(det))
Dev.check(run, det.ok and det.equal == true,
  "CONTROL: two runs of the IDENTICAL plan from one anchor agree exactly -- a "
  .. "disagreement here makes every arm below noise wearing a step number")

-- THE HIT PREDICATE, bound to the anchor's own health rather than to a
-- literal. `<` and not `~=`: health can be RESTORED by nothing in a 40-tick
-- window, but writing the predicate as "changed" would also fire on a
-- regeneration tick and call it a hit.
local HP0 = a.rows[1][COL.p2hp]
local function hit_test(v) return v ~= nil and v < HP0 end

-- BOTH PREDICATES MUST BE FALSE OF THE TAKE. This is the pair of checks that
-- makes the whole sweep mean something: if either is already true, every arm
-- "lands" at the same early step and the result reads as a clean unanimous
-- answer. MacroOracle.outcome refuses that per arm; checking it here puts the
-- reason where it is legible.
local baseline_atk = MO.outcome(a, { names = WNAMES, key = "atk",
                                     test = MO.becomes_nonzero, from = 1 })
log(("BASELINE:    %s")
    :format(baseline_atk.ok and baseline_atk.landed
            and ("P1 ALREADY ATTACKS in the take, from step "
                 .. tostring(baseline_atk.step))
            or baseline_atk.ok
            and ("P1 never attacks in the take (atk stays 0 for %d step(s))")
                :format(STEPS)
            or ("UNEVALUABLE: " .. tostring(baseline_atk.reason))))
Dev.check(run, baseline_atk.ok == true and baseline_atk.landed == false,
  "the ATTACK predicate is FALSE of the take -- a take that already attacked "
  .. "would make every arm 'land' at the same early step, which distinguishes "
  .. "nothing and reads as unanimity")

local baseline_hit = MO.outcome(a, { names = WNAMES, key = "p2hp",
                                     test = hit_test, from = 1 })
log(("BASELINE HP: %s")
    :format(baseline_hit.ok and baseline_hit.landed
            and ("P2 ALREADY LOSES HEALTH in the take, from step "
                 .. tostring(baseline_hit.step))
            or baseline_hit.ok
            and ("P2's health never moves in the take (stays %d)"):format(HP0)
            or ("UNEVALUABLE: " .. tostring(baseline_hit.reason))))
Dev.check(run, baseline_hit.ok == true and baseline_hit.landed == false,
  ("the HIT predicate is FALSE of the take -- P2's health must be flat at %d "
   .. "across all %d steps of the recording, or every arm 'hits' at the step "
   .. "the recording did"):format(HP0, STEPS))

-- ---------------------------------------------------------------- sweep ----
--
-- THE PRODUCT. One question, seven ways, at one step.

local cands = MO.button_candidates(base.rows[VARIANT_STEP], "p1")
local arms  = MO.sweep(base, VARIANT_STEP, cands)

Dev.check(run, #arms == 7 and arms[1].label == "none" and arms[1].changed == false,
  ("the sweep is the control arm plus six buttons (%d arms; arm 1 is %q, "
   .. "changed = %s) -- on a take that pressed nothing there, `none` IS the "
   .. "identity variant and must report changed = false")
  :format(#arms, tostring(arms[1] and arms[1].label),
          tostring(arms[1] and arms[1].changed)))

local results, entries, atk_of, hit_of, plan_of = {}, {}, {}, {}, {}
for _, arm in ipairs(arms) do
  local r = roll(arm.plan)
  results[arm.label] = r
  plan_of[arm.label] = arm.plan

  local v  = MO.diverge(a, r, { names = WNAMES })
  local oa = MO.outcome(r, { names = WNAMES, key = "atk",
                             test = MO.becomes_nonzero, from = VARIANT_STEP })
  local oh = MO.outcome(r, { names = WNAMES, key = "p2hp",
                             test = hit_test, from = VARIANT_STEP })
  atk_of[arm.label] = oa
  hit_of[arm.label] = oh

  -- THE ANSWER IS RANKED ON THE HIT, not on the attack and not on the
  -- divergence. All six change the future and all six start an attack; only
  -- the connect step is a fact about which button it was.
  entries[#entries + 1] = {
    label = arm.label, ok = oh.ok, landed = oh.landed, step = oh.step,
    diverge_step = v.ok and v.first and v.first.step or nil,
    reason = oh.reason,
  }

  -- p2sub stays a DIAGNOSTIC and not a check: if the health column never moves
  -- while P2's sub-state does, one of the two addresses is being read wrongly,
  -- and that is a much more useful line than a bare "no hit".
  local p2_moved = v.ok and v.per_watch[COL.p2sub] and v.per_watch[COL.p2sub].step or nil

  log(("ARM %-4s %-56s | %s | %s%s")
      :format(arm.label, MO.describe(v),
              oa.ok and (oa.landed and ("attack at " .. tostring(oa.step))
                                    or "no attack")
                    or ("attack REFUSED: " .. tostring(oa.reason)),
              oh.ok and (oh.landed and ("HIT at " .. tostring(oh.step))
                                    or "no hit")
                    or ("hit REFUSED: " .. tostring(oh.reason)),
              p2_moved and ("  [p2sub first moves at step " .. p2_moved .. "]")
                        or "  [p2sub unchanged]"))
end

-- ------------------------------------------------------------ tie control ----
--
-- ONE ARM, RUN A SECOND TIME. A column that separates six different buttons
-- must NOT separate one button from itself. This is the check that catches the
-- specific way this change could be wrong -- a watched address carrying
-- something that is not a function of the input -- and it is why the run has
-- ten rollouts rather than nine.
local rep_label = nil
for _, b in ipairs(MO.BUTTONS) do
  if hit_of[b] and hit_of[b].ok and hit_of[b].landed then rep_label = b; break end
end
rep_label = rep_label or MO.BUTTONS[1]

local rep   = roll(plan_of[rep_label])
local rep_v = MO.diverge(results[rep_label], rep, { names = WNAMES })
local rep_o = MO.outcome(rep, { names = WNAMES, key = "p2hp",
                                test = hit_test, from = VARIANT_STEP })
local rep_ans = MO.answer{
  { label = rep_label .. "#1", ok = hit_of[rep_label].ok,
    landed = hit_of[rep_label].landed, step = hit_of[rep_label].step,
    diverge_step = nil },
  { label = rep_label .. "#2", ok = rep_o.ok, landed = rep_o.landed,
    step = rep_o.step, diverge_step = nil },
}
log(("TIE CONTROL: %s run twice is %s | %d signature(s), %d tied")
    :format(rep_label, MO.describe(rep_v), rep_ans.signatures, #rep_ans.tied))

Dev.check(run, rep_v.ok and rep_v.equal == true,
  ("TIE CONTROL: %s run twice from one anchor is byte-identical over %d "
   .. "watch(es). A DIVERGENCE here means a watched address is not a function "
   .. "of the input, so the six-way separation below is noise and nothing in "
   .. "this run should be believed"):format(rep_label, #WNAMES))
Dev.check(run, rep_ans.signatures == 1,
  ("TIE CONTROL: the reduction reports ONE signature for the same candidate "
   .. "twice (got %d) -- a watch set that ranks a button above itself would "
   .. "rank anything"):format(rep_ans.signatures))

-- Every rollout in the run: baseline, determinism control, seven arms, replica.
local EXPECTED_ROLLOUTS = 2 + #arms + 1
Dev.check(run, rollouts == EXPECTED_ROLLOUTS,
  ("NON-VACUITY: %d of %d rollouts really ran a full %d-step plan -- a sweep "
   .. "that logged seven lines having performed zero passes any check that "
   .. "counts lines"):format(rollouts, EXPECTED_ROLLOUTS, STEPS))
Dev.check(run, restored_all,
  "every rollout reported restored = true -- one that silently failed to put "
  .. "the machine back poisons every measurement after it")

-- -------------------------------------------------------- the tie-break ----
--
-- WHERE THE SIX STOP BEING THE SAME. Everything here is at ONE step, because
-- that is the honest form of the claim: the four original columns tie there,
-- and the animation column does not.

local atk_step = {}
local same_atk, atk_step_common = true, nil
for _, b in ipairs(MO.BUTTONS) do
  local o = atk_of[b]
  local s = (o and o.ok and o.landed) and o.step or nil
  atk_step[b] = s
  if s == nil then same_atk = false
  elseif atk_step_common == nil then atk_step_common = s
  elseif s ~= atk_step_common then same_atk = false end
end

Dev.check(run, same_atk,
  ("all six buttons start their attack on the SAME step (%s) -- this is not a "
   .. "formality, it is the REASON the P1-side columns cannot rank them, and if "
   .. "it stops being true the tie this run is about has a different cause")
  :format(atk_step_common and tostring(atk_step_common)
          or table.concat({ tostring(atk_step.LP), tostring(atk_step.MP),
                            tostring(atk_step.HP), tostring(atk_step.LK),
                            tostring(atk_step.MK), tostring(atk_step.HK) }, "/")))

-- THE STEP TO COMPARE AT. The animation is expected on the same tick as
-- IS_ATTACKING, but "expected" is not "asserted": the first step at or after
-- it on which ALL SIX differ from the baseline is used, and the log says which
-- step that was. A fixed offset would be exactly the assumption
-- docs/panel-cannibalisation.md §4.2 warns about for macro arming.
local TIE_STEP = nil
if atk_step_common then
  for s = atk_step_common, math.min(atk_step_common + 3, STEPS) do
    local all = true
    for _, b in ipairs(MO.BUTTONS) do
      local r = results[b]
      local v = r and r.rows and r.rows[s] and r.rows[s][COL.p1anim]
      if v == nil or v == a.rows[s][COL.p1anim] then all = false end
    end
    if all then TIE_STEP = s; break end
  end
end

Dev.check(run, TIE_STEP ~= nil,
  ("every arm's animation pointer differs from the baseline's on some step in "
   .. "%s..%s -- an arm still sharing the take's animation there did not "
   .. "produce a move at all")
  :format(tostring(atk_step_common),
          tostring(atk_step_common and atk_step_common + 3)))

if TIE_STEP then
  -- (1) THE TIE, REPRODUCED. On the four columns the 2026-08-06 run watched,
  -- all six arms are the same tuple at this step.
  local old_sig, old_same = nil, {}
  for _, b in ipairs(MO.BUTTONS) do
    local parts = {}
    for w = 1, OLD_WATCHES do parts[w] = tostring(results[b].rows[TIE_STEP][w]) end
    local sig = table.concat(parts, "/")
    old_sig = old_sig or sig
    if sig ~= old_sig then old_same[#old_same + 1] = b .. "=" .. sig end
  end
  Dev.check(run, #old_same == 0,
    ("TIE: at step %d the four ORIGINAL columns are identical across all six "
     .. "arms (%s)%s -- if they are not, the six-way tie this run is about has "
     .. "another cause and the animation column is not what broke it")
    :format(TIE_STEP, tostring(old_sig),
            #old_same > 0 and (" -- differing: " .. table.concat(old_same, " ")) or ""))

  -- (2) THE BREAK. Six distinct animation pointers on the same step.
  local anim_at, seen_anim, dupes = {}, {}, {}
  for _, b in ipairs(MO.BUTTONS) do
    local ptr = results[b].rows[TIE_STEP][COL.p1anim]
    anim_at[b] = ptr
    if seen_anim[ptr] then dupes[#dupes + 1] = seen_anim[ptr] .. "=" .. b end
    seen_anim[ptr] = b
  end
  Dev.check(run, #dupes == 0,
    ("TIE-BREAK: the six arms hold six DISTINCT animation pointers at step %d "
     .. "(%d shared: %s) -- two buttons in one block means one arm's input never "
     .. "reached the machine, not that the moves are the same")
    :format(TIE_STEP, #dupes,
            #dupes > 0 and table.concat(dupes, " ") or "none"))

  -- (3) THE CAUSALITY CLAIM, checked. A pointer resolving into the block the
  -- annotations call 5HP, on the arm that pressed HP, is what makes this
  -- column a consequence of the button rather than a number that varies.
  --
  -- A LABEL IS ONE INPUT, so the block it names is verified as a real frame
  -- record run first: AnimBlock.walk must find a terminator. A generator that
  -- trusted a label's pointer without testing the record header wrote 33
  -- pieces of nothing into anim-names.lua, and that is the check it lacked.
  local rb = function(addr) return memory.readbyte(addr) end
  local named, unnamed, mislabelled, unwalkable = {}, {}, {}, {}
  for _, b in ipairs(MO.BUTTONS) do
    local blk, idx = AnimNames.lookup(anim_at[b])
    if not blk then
      unnamed[#unnamed + 1] = ("%s@0x%06X"):format(b, anim_at[b])
    else
      named[#named + 1] = ("%s %s@0x%06X+%d"):format(b, blk.label, blk.addr, idx - 1)
      if not blk.label:find(b, 1, true) then
        mislabelled[#mislabelled + 1] = ("%s->%s"):format(b, blk.label)
      end
      local walked_blk = AnimBlock.walk(rb, blk.addr)
      if not (walked_blk and walked_blk.terminator) then
        unwalkable[#unwalkable + 1] = ("%s@0x%06X"):format(blk.label, blk.addr)
      end
    end
  end
  log(("TIE-BREAK at step %d: old columns %s on all six; p1anim %s")
      :format(TIE_STEP, tostring(old_sig), table.concat(named, "  ")))

  Dev.check(run, #unnamed == 0,
    ("every arm's animation pointer falls inside a KNOWN Demitri block (%d "
     .. "outside: %s) -- a pointer that names no block is not an animation "
     .. "cursor, and a column that is not one has no business ranking anything")
    :format(#unnamed, #unnamed > 0 and table.concat(unnamed, " ") or "none"))

  Dev.check(run, #unwalkable == 0,
    ("every named block's RECORD HEADER walks to a terminator (%d that do not: "
     .. "%s) -- the label is a human's annotation and the bytes are the source "
     .. "of truth; a label pointing at a non-block is how 33 empty entries got "
     .. "generated once")
    :format(#unwalkable, #unwalkable > 0 and table.concat(unwalkable, " ") or "none"))

  Dev.check(run, #mislabelled == 0,
    ("CAUSALITY: each arm's animation block NAMES the button that produced it "
     .. "(%d that do not: %s). This is the claim that the added column is a "
     .. "consequence of the input rather than a value that happens to vary. A "
     .. "mismatch is a finding either way -- the annotation is wrong, or the "
     .. "button produced a different move -- and neither is a pass")
    :format(#mislabelled,
            #mislabelled > 0 and table.concat(mislabelled, " ") or "none"))
end

-- (4) THE WIDER CLAIM: pairwise distinct over the WHOLE trace, not just at one
-- step. Weaker per-pair than the tie-break above and broader in reach; both are
-- worth having, because one says WHERE they separate and one says THAT they do.
local ident_pairs = {}
for i = 1, #MO.BUTTONS do
  for j = i + 1, #MO.BUTTONS do
    local bi, bj = MO.BUTTONS[i], MO.BUTTONS[j]
    local v = MO.diverge(results[bi], results[bj], { names = WNAMES })
    if not (v.ok and v.equal == false) then
      ident_pairs[#ident_pairs + 1] = bi .. "=" .. bj
    end
  end
end
Dev.check(run, #ident_pairs == 0,
  ("all 15 pairs of the six buttons DIFFER somewhere in the %d-step trace (%d "
   .. "identical: %s) -- this is the sentence the 2026-08-06 run could not say")
  :format(STEPS, #ident_pairs,
          #ident_pairs > 0 and table.concat(ident_pairs, " ") or "none"))

-- ----------------------------------------------------------- the landings --

local started, no_start = {}, {}
for _, b in ipairs(MO.BUTTONS) do
  if atk_of[b] and atk_of[b].ok and atk_of[b].landed then started[#started + 1] = b
  else no_start[#no_start + 1] = b end
end
Dev.check(run, #no_start == 0,
  ("all six buttons started an attack (%d did; missing: %s) -- a button that "
   .. "did not start while `none` also did not is an arm whose input never "
   .. "reached the machine")
  :format(#started, #no_start > 0 and table.concat(no_start, ",") or "-"))

local hits, whiffs = {}, {}
for _, b in ipairs(MO.BUTTONS) do
  if hit_of[b] and hit_of[b].ok and hit_of[b].landed then hits[#hits + 1] = b
  else whiffs[#whiffs + 1] = b end
end
Dev.check(run, #hits >= HIT_MIN,
  ("HIT NON-VACUITY: %d of 6 buttons CONNECTED (need %d; missed: %s) -- 0 hits "
   .. "passes every downstream check by saying nothing, and fewer than %d means "
   .. "the take did not end in range, so the ranking is about startup that "
   .. "never mattered")
  :format(#hits, HIT_MIN,
          #whiffs > 0 and table.concat(whiffs, ",") or "-", HIT_MIN))

Dev.check(run, not (atk_of["none"] and atk_of["none"].landed),
  "CONTROL: the `none` arm did NOT start an attack -- pressing nothing must not, "
  .. "and it doing so means the predicate is true of the take rather than of "
  .. "the candidate")
Dev.check(run, not (hit_of["none"] and hit_of["none"].landed),
  "CONTROL: the `none` arm did NOT connect -- a hit on the arm that pressed "
  .. "nothing means P2's health is moving for a reason this run does not model, "
  .. "and every ranking below it is measuring that reason")

-- THE ROM ORDER. Demitri's standing normals, from
-- tools/box_tables_from_rom.py --phases --char demitri: LP 3, LK 4, MP 5-6,
-- MK 5-6, HP 7-8, HK 9 ticks of startup. Both chains are strictly increasing
-- across the close/far pair, so the connect steps must be too. This is the
-- check that separates a ranking from a shuffle: a column varying for reasons
-- unrelated to the button has no reason to come out in the ROM's order.
local CHAINS = { { "LP", "MP", "HP" }, { "LK", "MK", "HK" } }
local order_pairs, order_bad = 0, {}
for _, chain in ipairs(CHAINS) do
  for k = 1, #chain - 1 do
    local lo, hi = chain[k], chain[k + 1]
    local sl = hit_of[lo] and hit_of[lo].ok and hit_of[lo].landed and hit_of[lo].step
    local sh = hit_of[hi] and hit_of[hi].ok and hit_of[hi].landed and hit_of[hi].step
    if sl and sh then
      order_pairs = order_pairs + 1
      if not (sl < sh) then
        order_bad[#order_bad + 1] = ("%s@%d !< %s@%d"):format(lo, sl, hi, sh)
      end
    end
  end
end
log(("ROM ORDER: %d adjacent pair(s) checked, %d out of order%s")
    :format(order_pairs, #order_bad,
            #order_bad > 0 and (" -- " .. table.concat(order_bad, " ")) or ""))

Dev.check(run, order_pairs >= 2,
  ("the ROM startup order is EVALUABLE on at least 2 adjacent pairs (%d were) "
   .. "-- with fewer, 'no violations' is a statement about an empty loop")
  :format(order_pairs))
Dev.check(run, #order_bad == 0,
  ("the connect steps follow the ROM startup order LP<MP<HP and LK<MK<HK (%d "
   .. "violation(s): %s) -- a ranking that contradicts the ROM is ranking "
   .. "something other than the move that came out")
  :format(#order_bad, #order_bad > 0 and table.concat(order_bad, " ") or "none"))

-- --------------------------------------------------------------- answer ----

local ans = MO.answer(entries)
-- No prefix: describe_answer already leads with ANSWER / NONE / VACUOUS /
-- NO ANSWER, and adding one produced `ANSWER: NO ANSWER: ...` in the first
-- measured run -- a line whose two labels say opposite things.
log(MO.describe_answer(ans))

Dev.check(run, ans.ok == true,
  ("the reduction produced an answer (%s)"):format(tostring(ans.reason)))

-- THE SWEEP'S OWN NON-VACUITY GATE. One distinct signature across seven arms
-- is what injection failing looks like, and it otherwise reads as unanimity.
Dev.check(run, ans.vacuous == false and ans.signatures >= 2,
  ("NON-VACUITY: the seven arms produced %d distinct outcome signature(s) -- "
   .. "one would mean every arm did the same thing, which is what a sweep "
   .. "injecting nothing looks like"):format(ans.signatures))

-- CAUSALITY. Nothing before the changed input can depend on it.
local early = {}
for _, e in ipairs(entries) do
  if e.landed and e.step and e.step < VARIANT_STEP then
    early[#early + 1] = ("%s@%d"):format(e.label, e.step)
  end
end
Dev.check(run, #early == 0,
  ("every connect is at or after the varied step %d (%s) -- earlier would mean "
   .. "the plan and the machine are misaligned, most likely the 0-based macro "
   .. "row read against the 1-based plan step")
  :format(VARIANT_STEP, #early > 0 and table.concat(early, " ") or "none earlier"))

Dev.check(run, ans.best ~= nil and ans.best.label ~= "none",
  ("the answer names a BUTTON, not the control arm (best = %s at step %s)")
  :format(tostring(ans.best and ans.best.label),
          tostring(ans.best and ans.best.step)))

if ans.best then
  log(("# the answer: macro row %d -> press %s | tied: %s | missed: %s")
      :format(base.from + VARIANT_STEP - 1,
              (#ans.tied > 1) and table.concat(ans.tied, "/") or ans.best.label,
              table.concat(ans.tied, ","),
              #ans.missed > 0 and table.concat(ans.missed, ",") or "-"))
end

Dev.check(run, savestate.hash() == hash_before,
  "after all rollouts the machine is byte-identical to before them")

Dev.finish(run)
