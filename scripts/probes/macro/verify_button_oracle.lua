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
  scripts/tests/macro_oracle_sweep_spec.lua (35 cases, no emulator). This probe
  is what says they are wired: an offline spec passes perfectly while nothing
  reaches the machine.

  ---------------------------------------------------------------------------
  WHAT IT ACTUALLY DOES

  Records a short take in which P1 WALKS FORWARD AND NEVER ATTACKS, puts the
  machine back on the take's own anchor with macro.seek(0), then asks one
  question seven ways at plan step 12:

    none  the row as recorded, buttons cleared -- THE CONTROL ARM
    LP MP HP LK MK HK   the same row with one button added

  Outcome predicate: P1's IS_ATTACKING becomes non-zero at or after step 12.

  WHY THAT PREDICATE AND NOT "P2 GOT HIT". A hit needs the two characters in
  range, and range is a property of the savestate and of how far the take
  walked -- so a probe gated on a hit would fail for a reason that has nothing
  to do with the oracle, and would have to be re-tuned every time the state
  changed. "The attack started" is guaranteed on any rig by any of the six
  buttons and is decided by the same mechanism. The predicate is a PARAMETER
  of MacroOracle.outcome, so a caller with characters in range passes a
  hitstun watch instead and changes nothing else. Whether a hit predicate
  behaves the same live is [OPEN] -- this probe does not test it. P2's
  MOVE_SUBSTATE is watched and REPORTED per arm anyway, as an observation and
  not a check, because it costs one watch column and it is the real question.

  ---------------------------------------------------------------------------
  RUN IT (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls this probe after "# loading savestate" and times out looking exactly
  like a hang in the probe -- docs/harness.md §1):

    lemalta test vsavj --alongside \
      --lua scripts/probes/macro/verify_button_oracle.lua \
      --log verify_button_oracle.log \
      --marker BUTTON_ORACLE_DONE --timeout 240

  `--log` IS A BARE FILENAME ON PURPOSE: lemalta resolves it beside this
  script, which is where FBNeo's chdir() puts it, and it matches this file's
  own Dev.begin{log=} exactly. The log lands at
  scripts/probes/macro/verify_button_oracle.log.

  ---------------------------------------------------------------------------
  EXPECT

  PASS is `SUMMARY: 22 passed, 0 failed`. The count is NOT the pass condition
  -- the verdict lines below are. A different total means someone added or
  removed a check; a different ANSWER line means something broke.

  THE MEASURED RUN [MEASURED 2026-08-06, cleared rig, twice, identical except
  the `recording is really on (N frames)` figure -- the FIRST macro.record() of
  a session takes ~11 frames to latch its anchor and later ones ~2]:

    plan: 40 step(s) | taken 40 | padded 0 | truncated 9 | closed 0
    DETERMINISM: EQUAL over 40 step(s) x 4 watch(es)
    BASELINE:    P1 never attacks in the take (atk stays 0 for 40 step(s))
    ARM none  EQUAL over 40 step(s) x 4 watch(es)     | did NOT land
    ARM LP    DIVERGE at step 13, watch 2 (atk): 0 -> 1 | 28 of 40 step(s)
              differ                                  | LANDED at step 13
    ARM MP/HP/LK/MK/HK   byte-identical to LP         | LANDED at step 13
    ANSWER: LP/MP/HP/LK/MK/HK (tied) at step 13 | landed 6, missed 1,
            refused 0 | 2 distinct outcome(s)
    # the answer: macro row 11 -> press LP/MP/HP/LK/MK/HK

  THE SIX-WAY TIE IS A REAL RESULT AND ALSO A LIMIT OF THIS WATCH SET, and
  saying which is the point of reporting ties rather than breaking them. All
  six buttons start an attack on step 13 and produce IDENTICAL traces across
  `tick / atk / x / p2sub`, so on these four addresses the six are genuinely
  indistinguishable and `answer` reports a tie instead of inventing a winner
  from array order. `p2sub unchanged` on every arm says why: Morrigan is out of
  range for the whole window, so nothing HITS and the interesting differences
  between a jab and a fierce are not in any watched byte.

  So this run proves the machinery discriminates (control arm vs buttons) and
  is honest about not discriminating further. To rank the six against each
  other the watch set has to carry something that differs per button -- the
  animation id, or P2's health with the characters in range. That is the next
  measurement, not a defect in this one. [OPEN]

  `truncated 9` is correct and not a defect: a 49-row take against a 40-step
  window drops 9 rows and says so.

  Every one of these, and each is a way the run can be wrong rather than a
  restatement of the last:

    * `game_speed 0`, so ONE STEP IS ONE TICK and the answer's step index is
      also a tick index. Above 0 a frame is one to two ticks and every figure
      here is in the wrong unit.
    * `macro.drives(0) = true`. THE INJECTION GATE: injectRow does
      `if (!s_drives[p]) continue;`, so on a take that never moved P1 every
      arm injects NOTHING, every arm is byte-identical, and the sweep comes
      back a clean unanimous "none of them landed". `answer().vacuous` is the
      backstop that catches it if this gate is ever removed.
    * `DETERMINISM: EQUAL` -- two runs of the identical plan from one anchor.
      Disagreement here makes every arm below noise wearing a step number.
    * `BASELINE: P1 never attacks` -- the outcome predicate must be FALSE of
      the take. If it were already true, every arm "lands" at the same early
      step and the sweep distinguishes nothing while reading as unanimity.
      MacroOracle.outcome refuses that per arm; this checks it once, up front,
      where the reason is legible.
    * the CONTROL ARM `none` did NOT land, and the six buttons DID. Those
      point opposite ways on purpose: all-landed is what a broken predicate
      returns, none-landed is what a sweep injecting nothing returns, and only
      both together say the tool discriminates.
    * every landing step is AT OR AFTER step 12 -- the causality check. Earlier
      would mean the plan and the machine are misaligned, and the most likely
      cause is the 0-based macro row read against the 1-based plan step.
    * `answer().vacuous = false` with at least 2 distinct signatures -- the
      sweep's own non-vacuity gate.
    * 8 rollouts really ran and restored (baseline, control, 7 arms is 9; the
      baseline is reused, so 9 calls, 9 restores).
    * the machine hash is identical before and after all of it.

  FAIL LOOKS LIKE:

    * `VACUOUS: ... 1 distinct outcome between them` -- every arm did the same
      thing. Suspect injection: `macro.drives(0)`, or open rows (an open row is
      skipped per player at inject time; MacroOracle.plan closes them and
      reports `closed`, so a non-zero `closed` alongside this is the tell).
    * `ARM none ... LANDED` -- the predicate is true of the take itself. Every
      other verdict in the run is then about the recording, not the candidates.
    * a landing at a step < 12 -- the alignment bug above. Do not treat the
      reported step as a finding.
    * `NO ANSWER: ...` -- the reduction refused, and the reason names which
      structural precondition failed. A sweep of zero candidates is REFUSED
      rather than reported as "no button worked".
    * `NONE of N candidate(s) landed` with `vacuous = false` -- a real negative
      result: the arms did differ from each other, and none produced the
      outcome. Not the same line as VACUOUS, and not the same problem.
    * `DETERMINISM: DIVERGE` -- stop; the rollout is not deterministic from
      this anchor and nothing else in the log means anything.

  MADE TO FAIL ONCE [MEASURED 2026-08-06]. The sweep loop was perturbed to run
  the BASELINE plan for every arm (`roll(base)` instead of `roll(arm.plan)`) --
  which is exactly what injection failing for the varied player produces. It
  came back `SUMMARY: 19 passed, 3 failed`:

    ARM none/LP/MP/HP/LK/MK/HK   EQUAL ...   | did NOT land
    ANSWER: VACUOUS: 7 candidate(s) produced 1 distinct outcome between them
            -- the sweep distinguished nothing
    # FAIL NON-VACUITY: the seven arms produced 1 distinct outcome signature(s)
    # FAIL all six buttons started an attack (0 landed; missing: LP,MP,...)
    # FAIL the answer names a BUTTON, not the control arm (best = nil)

  Note what did NOT fail: every rollout still ran, still restored, and the hash
  round trip was still clean. A run with no sweep-level vacuity gate would have
  reported 22 passed on that build.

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

-- The tick counter is the liveness witness: incremented once per MainGameLoop
-- iteration, so a rollout that did not really step shows it flat -- which is
-- indistinguishable from "the future is boring".
local WATCH_SPEC = {
  { key = "tick",  addr = TICK,                  size = 1 },
  { key = "atk",   addr = P1 + P.IS_ATTACKING,   size = 1 },
  { key = "x",     addr = P1 + P.X_POS,          size = 2 },
  { key = "p2sub", addr = P2 + P.MOVE_SUBSTATE,  size = 1 },
}
local WARG, WNAMES = MO.watch(WATCH_SPEC)

local STEPS        = math.min(spec.max_steps(), 40)
local VARIANT_STEP = 12          -- well inside the window, so startup has room
local RECORD_LEN   = STEPS + 8   -- longer than the plan, so `truncated` is real

local function frames(n) for _ = 1, n do emu.frameadvance() end end
local function settle(fn, ...) fn(...); frames(3); return macro.last_error() end
local function x_of() return memory.readword(P1 + P.X_POS) end

-- ------------------------------------------------------------- the take ----
--
-- Walking forward and NEVER ATTACKING. Both halves matter: a take of nothing
-- makes every arm agree by having nothing to differ about, and a take that
-- already attacked would make the outcome predicate true of the baseline, so
-- every arm would "land" at the same early step.

local keys1 = joypadKeys.discover(log, 1)
Dev.check(run, keys1.right ~= nil,
  "the joypad key names were DISCOVERED, not invented -- a probe that guessed "
  .. "them presses nothing for the whole run and passes every later check by "
  .. "saying nothing")
if not keys1.right then Dev.finish(run); return end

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
  pcall(joypad.set, (i <= RECORD_LEN - 8) and { [keys1.right] = true } or {})
  emu.frameadvance()
end
pcall(joypad.set, {})
settle(macro.stop)

local rows = macro.row_count()
log(("# recorded %d row(s) over %d driven frames; x %d -> %d")
    :format(rows, RECORD_LEN, x_before, x_of()))

Dev.check(run, rows >= STEPS,
  ("the take covers the whole plan window (%d rows, need %d)"):format(rows, STEPS))
Dev.check(run, x_of() ~= x_before,
  "the driven input actually moved the game (x changed) -- a take of nothing "
  .. "makes every arm below agree by having nothing to differ about")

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

-- THE PREDICATE MUST BE FALSE OF THE TAKE. This is the check that makes the
-- whole sweep mean something: if P1 is already attacking, every arm "lands" at
-- the same early step and the result reads as a clean unanimous answer.
-- MacroOracle.outcome refuses that per arm; checking it once here puts the
-- reason where it is legible.
local baseline_out = MO.outcome(a, { names = WNAMES, key = "atk",
                                     test = MO.becomes_nonzero, from = 1 })
log(("BASELINE: %s")
    :format(baseline_out.ok and baseline_out.landed
            and ("P1 ALREADY ATTACKS in the take, from step "
                 .. tostring(baseline_out.step))
            or baseline_out.ok
            and ("P1 never attacks in the take (atk stays 0 for %d step(s))")
                :format(STEPS)
            or ("UNEVALUABLE: " .. tostring(baseline_out.reason))))
Dev.check(run, baseline_out.ok == true and baseline_out.landed == false,
  "the outcome predicate is FALSE of the take -- a take that already attacked "
  .. "would make every arm 'land' at the same early step, which distinguishes "
  .. "nothing and reads as unanimity")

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

local entries = {}
for _, arm in ipairs(arms) do
  local r = roll(arm.plan)
  local v = MO.diverge(a, r, { names = WNAMES })
  local o = MO.outcome(r, { names = WNAMES, key = "atk",
                            test = MO.becomes_nonzero, from = VARIANT_STEP })
  entries[#entries + 1] = {
    label = arm.label, ok = o.ok, landed = o.landed, step = o.step,
    diverge_step = v.ok and v.first and v.first.step or nil,
    reason = o.reason,
  }

  -- P2's sub-state across the arm, as an OBSERVATION. This is the real
  -- question -- did it hit -- and it is reported rather than checked, because
  -- whether the characters are in range is a property of the savestate.
  local p2_moved = v.ok and v.per_watch[4] and v.per_watch[4].step or nil

  log(("ARM %-4s %-58s | %s%s")
      :format(arm.label, MO.describe(v),
              o.ok and (o.landed and ("LANDED at step " .. tostring(o.step))
                                  or "did NOT land")
                   or ("REFUSED: " .. tostring(o.reason)),
              p2_moved and ("  [p2sub first moves at step " .. p2_moved .. "]")
                        or "  [p2sub unchanged]"))
end

-- Every rollout in the run: baseline, determinism control, seven arms.
local EXPECTED_ROLLOUTS = 2 + #arms
Dev.check(run, rollouts == EXPECTED_ROLLOUTS,
  ("NON-VACUITY: %d of %d rollouts really ran a full %d-step plan -- a sweep "
   .. "that logged seven lines having performed zero passes any check that "
   .. "counts lines"):format(rollouts, EXPECTED_ROLLOUTS, STEPS))
Dev.check(run, restored_all,
  "every rollout reported restored = true -- one that silently failed to put "
  .. "the machine back poisons every measurement after it")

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

-- THE TWO CONTROLS, POINTING OPPOSITE WAYS.
local landed_set = {}
for _, l in ipairs(ans.landed) do landed_set[l] = true end

Dev.check(run, landed_set["none"] ~= true,
  "CONTROL: the `none` arm did NOT land -- pressing nothing must not start an "
  .. "attack, and it landing means the predicate is true of the take rather "
  .. "than of the candidate")

local missing = {}
for _, b in ipairs(MO.BUTTONS) do
  if not landed_set[b] then missing[#missing + 1] = b end
end
Dev.check(run, #missing == 0,
  ("all six buttons started an attack (%d landed; missing: %s) -- a button that "
   .. "did not land while `none` also did not is an arm whose input never "
   .. "reached the machine")
  :format(#ans.landed, #missing > 0 and table.concat(missing, ",") or "-"))

-- CAUSALITY. Nothing before the changed input can depend on it.
local early = {}
for _, e in ipairs(entries) do
  if e.landed and e.step and e.step < VARIANT_STEP then
    early[#early + 1] = ("%s@%d"):format(e.label, e.step)
  end
end
Dev.check(run, #early == 0,
  ("every landing is at or after the varied step %d (%s) -- earlier would mean "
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
