--[[
  THE MACRO ORACLE, LIVE: which input on frame N would have changed the outcome?

  scripts/state/macro-oracle.lua is the pure half -- plan building, variant
  application, divergence comparison -- and it is specced offline in
  scripts/tests/macro_oracle_spec.lua with 32 cases and no emulator. This is
  the other half, and it exists because an offline spec passes perfectly while
  nothing is wired: the plan can be shaped exactly right and still inject
  nothing into a running game.

  WHAT IT ACTUALLY PROVES. Record a short take, put the machine back on the
  take's own anchor with macro.seek, then run the same window three ways:

    baseline   the take as recorded
    identity   a variant that changes NOTHING          -> must be EQUAL
    candidate  one row with a button added             -> must DIVERGE

  Two of those are controls and they point opposite ways, which is the point.
  EQUAL from the identity variant is worthless on its own -- an oracle that
  cannot tell any two states apart returns it too. DIVERGE from the candidate
  is worthless on its own -- a nondeterministic rollout returns that. Only both
  together say the tool works: it distinguishes when it should and does not
  when it should not.

  THE CAUSALITY CHECK IS THE ONE WORTH THE RUN. A counterfactual's first
  divergence must land at or after the step whose input was changed. Nothing
  the machine does before that input can depend on it. A divergence EARLIER
  means the plan and the machine are misaligned -- almost certainly the 0-based
  macro row versus the 1-based plan step (macro.get_row is 0-based, spec.rollout's
  `inputs` is a 1-based Lua array) -- and a misaligned oracle still reports a
  confident step number for the wrong row.

  RUN IT (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls this probe after "# loading savestate" and times out looking exactly
  like a hang in the probe):

    lemalta test vsavj --alongside \
      --lua scripts/probes/macro/verify_macro_oracle.lua \
      --log verify_macro_oracle.log \
      --marker MACRO_ORACLE_DONE --timeout 240

  `--log` IS A BARE FILENAME ON PURPOSE: lemalta resolves it beside this
  script, which is where FBNeo's chdir() puts it. The log lands at
  scripts/probes/macro/verify_macro_oracle.log.

  ---------------------------------------------------------------------------
  EXPECT -- MEASURED 2026-08-06, first run, passed clean on a cleared rig
  (`lemalta status` empty; two instances kill savestate.load and the log stops
  dead at the savestate line -- docs/harness.md §1).

  PASS is SUMMARY: 19 passed, 0 failed. Note 19, not the 16 this header
  originally predicted: that figure was counted from the Dev.check calls by
  hand before the probe had ever run, and was simply wrong. The count is not
  the pass condition -- the eight items below are. A different total means
  someone added or removed a check; a different VERDICT means something broke.

  The measured run, for comparison:

    recorded 49 row(s) over 48 driven frames; x 554 -> 671
    plan: 40 step(s) | taken 40 | padded 0 | truncated 9 | closed 0
    DETERMINISM: EQUAL over 40 step(s) x 4 watch(es)
    IDENTITY:    EQUAL over 40 step(s) x 4 watch(es)
    CANDIDATE:   DIVERGE at step 13, watch 2 (x): 584 -> 581 | 28 of 40 differ
    ORACLE row 3/7/11/19/27 -> DIVERGE at step 5/9/13/21/29, 5 of 5

  `truncated 9` is correct and not a defect: a 49-row take against a 40-step
  window drops 9 rows and says so. The candidate diverging at step 13 for a row
  changed at step 12 is the causality check passing -- one step later, never
  earlier.

  All eight of:

    * game_speed 0, so one step is one tick and the answer's step index is
      also a tick index;
    * `macro.drives(0) = true`. THIS IS THE INJECTION GATE. injectRow does
      `if (!s_drives[p]) continue;`, and s_drives is set from what a recording
      actually touched -- so on a take that never moved P1, every plan row for
      P1 injects NOTHING and every verdict below comes back EQUAL. That is a
      real-sounding, completely wrong finding, and it is the same shape as the
      `hp P2` failure in CLAUDE.md;
    * the plan is 40 rows with taken = 40, padded = 0 -- padding would mean the
      recording was short and the tail is neutral filler rather than the take;
    * `DETERMINISM: EQUAL` -- two runs of the identical plan from one anchor;
    * `IDENTITY: EQUAL` with `changed = false` -- the null hypothesis;
    * `CANDIDATE: DIVERGE at step >= 12` -- an added Strong Punch at plan step
      12 changes the future, and not before step 12;
    * the ORACLE SWEEP prints one line per candidate step and at least one of
      them DIVERGEs;
    * the machine hash is identical before and after all of it.

  FAIL LOOKS LIKE:

    * `IDENTITY: DIVERGE` -- the rollout is not deterministic from this anchor,
      or the watch set includes something that is not machine state (a timer
      the host drives, an uninitialised byte). Every other number in the run is
      then meaningless; stop and fix that first.
    * `CANDIDATE: EQUAL` with `drives(0) = true` -- the input plan is reaching
      the machine and changing nothing, which for a Strong Punch from a
      walking state should be impossible. Suspect `open` rows: an open row is
      skipped per player at inject time, so a take recorded with an open region
      hands those frames back to live input. MacroOracle.plan closes them by
      default and reports `closed`; a non-zero `closed` in the log with an
      EQUAL candidate says the take was open where the variant was applied.
    * `CANDIDATE: DIVERGE at step < 12` -- the causality violation above. Do
      not treat the reported step as a finding; it is an alignment bug.
    * `UNCOMPARABLE: ...` on any line -- the comparison refused, and the reason
      says which structural precondition failed. A zero-step or zero-watch
      comparison is REFUSED rather than reported as EQUAL, deliberately: an
      empty loop finds no differences, which reads as "the input made no
      difference".
]]

local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local Frameskip  = require 'scripts.state.frameskip'
local MO         = require 'scripts.state.macro-oracle'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local run = Dev.begin{
  title = "the macro oracle answers which input would have changed the outcome",
  log = "verify_macro_oracle.log",
  marker = "MACRO_ORACLE_DONE",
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

-- STEP == TICK. `watch` samples once per emulated FRAME, and VSAV computes one
-- to two logic ticks per frame -- so above speed 0 a step index is not a tick
-- index and the oracle's answer would be reported in the wrong unit. The
-- harness pins speed to 0; this ASSERTS it rather than trusting it, because
-- the unit of the answer depends on it.
local speed = memory.readbyte(Frameskip.SPEED_ADDR)
Dev.check(run, speed == 0,
  ("game_speed is 0, so one step is one tick and the answer's step index is "
   .. "also a tick index (got %d)"):format(speed))
if speed ~= 0 then Dev.finish(run); return end

local P1   = MemoryMap.P1_BASE
local P    = MemoryMap.Player
local TICK = MemoryMap.SYSTEM_BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER

-- The watch set. The tick counter is in here as the liveness witness: it is
-- incremented once per MainGameLoop iteration, so a rollout that did not really
-- step would show it flat -- which looks exactly like "the future is boring".
local WATCH_SPEC = {
  { key = "tick", addr = TICK,                size = 1 },
  { key = "x",    addr = P1 + P.X_POS,        size = 2 },
  { key = "atk",  addr = P1 + P.IS_ATTACKING, size = 1 },
  { key = "sub",  addr = P1 + P.MOVE_SUBSTATE,size = 1 },
}
local WARG, WNAMES = MO.watch(WATCH_SPEC)

local STEPS        = math.min(spec.max_steps(), 40)
local VARIANT_STEP = 12          -- well inside the window, so a consequence has room
local RECORD_LEN   = STEPS + 8   -- longer than the plan, so `truncated` is exercised

local function frames(n) for _ = 1, n do emu.frameadvance() end end
local function settle(fn, ...) fn(...); frames(3); return macro.last_error() end
local function x_of() return memory.readword(P1 + P.X_POS) end

-- ------------------------------------------------------------ the take ----
--
-- Walking right, then neutral. Deliberately not idle: a take where nothing
-- happened would let a rollout that injected nothing still look plausible.
-- And deliberately not attacking: the CANDIDATE variant adds the only Strong
-- Punch in the run, so a divergence is attributable to it.

local keys1 = joypadKeys.discover(log, 1)
Dev.check(run, keys1.right ~= nil and keys1.hp ~= nil,
  "the joypad key names were DISCOVERED, not invented -- a probe that guessed "
  .. "them presses nothing for the whole run and passes every later check by "
  .. "saying nothing")
if not (keys1.right and keys1.hp) then Dev.finish(run); return end

-- Gate on the state the editor publishes. macro.record() is deferred and the
-- FIRST one in a session takes ~7 frames to take effect (the anchor snapshot);
-- input driven in that window lands BEFORE the anchor, so it changes the
-- machine and is not in the take.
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
-- NON-VACUITY, part one: a take that captured rows of nothing is a take whose
-- rollout will agree with every variant.
Dev.check(run, x_of() ~= x_before,
  "the driven input actually moved the game (x changed) -- a take of nothing "
  .. "makes every verdict below EQUAL by having nothing to differ about")

-- NON-VACUITY, part two, and the one that is invisible without it: injectRow
-- skips a player the macro does not claim. `macro.drives(0)` is set from what
-- the recording touched, so a take that never moved P1 injects nothing for P1
-- and every candidate comes back EQUAL.
local drives_p1 = macro.drives and macro.drives(0)
Dev.check(run, drives_p1 == true,
  ("the macro CLAIMS P1 (macro.drives(0) = %s) -- injectRow skips an unclaimed "
   .. "player entirely, so a false here means every plan row presses NOTHING "
   .. "and every verdict below is a vacuous EQUAL"):format(tostring(drives_p1)))
if drives_p1 ~= true then Dev.finish(run); return end

-- ------------------------------------------------------------- the plan --

local doc = { get_row = macro.get_row, row_count = macro.row_count }
local base = MO.plan(doc, { steps = STEPS, from = 0 })
log(("# plan: %d step(s) | taken %d | padded %d | truncated %s | closed %d")
    :format(base.steps, base.taken, base.padded, tostring(base.truncated), base.closed))

Dev.check(run, #base.rows == STEPS and base.taken == STEPS and base.padded == 0,
  ("the plan is %d rows entirely from the take (taken %d, padded %d) -- padding "
   .. "would mean the tail is neutral filler and not the recording")
  :format(STEPS, base.taken, base.padded))

-- THE ANCHOR HAS TO BE THE TAKE'S OWN. After recording, the machine sits at
-- the END of the take; rolling out from there would apply the take's inputs to
-- a state the recording never saw. macro.seek(0) restores the anchor and
-- re-simulates up to row 0, which is exactly the state plan step 1 runs from.
local seek_err = settle(macro.seek, 0)
Dev.check(run, seek_err == nil or seek_err == "",
  ("the machine is back on the take's anchor (macro.seek(0): %s) -- without "
   .. "this the plan is applied to a state the recording never saw")
  :format(tostring(seek_err)))

local hash_before = savestate.hash()

-- -------------------------------------------------------- the three runs --

local function roll(plan)
  return spec.rollout{ steps = plan.steps, watch = WARG, inputs = plan.rows }
end

local a = roll(base)
Dev.check(run, a and a.restored == true and a.rows and #a.rows == STEPS,
  ("the baseline rollout ran %s step(s) and restored the machine")
  :format(a and a.rows and tostring(#a.rows) or "no"))
if not (a and a.rows) then Dev.finish(run); return end

-- CONTROL 1 -- DETERMINISM. Same anchor, same plan, twice. If these disagree,
-- nothing further in this run means anything: a "divergence" would just be
-- noise wearing a step number.
local det = MO.diverge(a, roll(base), { names = WNAMES })
log("DETERMINISM: " .. MO.describe(det))
Dev.check(run, det.ok and det.equal == true,
  "CONTROL: two runs of the IDENTICAL plan from one anchor agree exactly -- a "
  .. "disagreement here makes every candidate verdict noise")

-- CONTROL 2 -- THE IDENTITY VARIANT. A variant that changes nothing must
-- produce no change. This is a legal variant by design (see macro-oracle.lua,
-- DESIGN DECISION 2) precisely so this control can be run.
local ident = MO.variant(base, VARIANT_STEP, base.rows[VARIANT_STEP])
Dev.check(run, ident.variant.changed == false,
  "the identity variant reports changed = false (it is the null hypothesis, "
  .. "not an error)")
local iv = MO.diverge(a, roll(ident), { names = WNAMES })
log("IDENTITY: " .. MO.describe(iv))
Dev.check(run, iv.ok and iv.equal == true,
  "CONTROL: replacing a row with itself changes nothing about the future")

-- THE COUNTERFACTUAL. One row, one added button.
local hit_row = MO.copy_row(base.rows[VARIANT_STEP])
hit_row.p1.buttons[3] = true              -- LP MP HP LK MK HK -> HP
local cand = MO.variant(base, VARIANT_STEP, hit_row)
Dev.check(run, cand.variant.changed == true,
  "NON-VACUITY: the candidate variant really differs from the recorded row -- "
  .. "an unchanged one would make the DIVERGE below impossible and the EQUAL "
  .. "meaningless")

local cv = MO.diverge(a, roll(cand), { names = WNAMES })
log("CANDIDATE: " .. MO.describe(cv))

-- The comparison must have COMPARED something. A refused or empty comparison
-- has no answer, and `ok` is the gate that says so -- `equal` is nil there,
-- which is falsy and would otherwise read as "diverged".
Dev.check(run, cv.ok == true and cv.steps == STEPS and cv.watches == #WATCH_SPEC,
  ("NON-VACUITY: the comparison covered %s of %d step(s) x %s of %d watch(es) "
   .. "-- a comparison of zero is refused rather than reported as EQUAL")
  :format(tostring(cv.steps), STEPS, tostring(cv.watches), #WATCH_SPEC))
if not cv.ok then log("# comparison refused: " .. tostring(cv.reason)) end

Dev.check(run, cv.ok and cv.equal == false,
  "adding a Strong Punch to one row CHANGES the future -- an EQUAL here with "
  .. "drives(0) true means the plan reached the machine and did nothing, which "
  .. "for a punch from a walk should be impossible")

-- THE CAUSALITY CHECK. Nothing before the changed input can depend on it.
if cv.ok and cv.first then
  Dev.check(run, cv.first.step >= VARIANT_STEP,
    ("the first divergence is at step %d, at or after the changed row (step %d) "
     .. "-- earlier would mean the plan and the machine are misaligned, most "
     .. "likely the 0-based macro row against the 1-based plan step")
    :format(cv.first.step, VARIANT_STEP))
  log(("# first divergence: step %d watch %s (%s -> %s); %d of %d step(s) differ")
      :format(cv.first.step, tostring(cv.first.name),
              tostring(cv.first.a), tostring(cv.first.b),
              cv.differing_steps, cv.steps))
  for w, hit in pairs(cv.per_watch) do
    log(("#   %-5s first differs at step %d (%s -> %s)")
        :format(tostring(WNAMES[w]), hit.step, tostring(hit.a), tostring(hit.b)))
  end
else
  Dev.check(run, false,
    "there is a first divergence to report (no `first` means the candidate "
    .. "produced no change at all)")
end

-- ------------------------------------------------------- the actual product --
--
-- "Which input on frame N would have changed the outcome" -- asked once per
-- candidate row. This is what the feature is FOR; everything above is the
-- machinery that makes these lines trustworthy.

local SWEEP = { 4, 8, 12, 20, 28 }
local diverged = 0
for _, step in ipairs(SWEEP) do
  if step <= STEPS then
    local r = MO.copy_row(base.rows[step])
    r.p1.buttons[3] = true
    local v = MO.diverge(a, roll(MO.variant(base, step, r)), { names = WNAMES })
    if v.ok and v.equal == false then diverged = diverged + 1 end
    log(("ORACLE  macro row %d (plan step %d): %s")
        :format(base.from + step - 1, step, MO.describe(v)))
  end
end

-- NON-VACUITY for the sweep itself: zero divergences across every candidate is
-- what a sweep that pressed nothing looks like, and it passes any check that
-- merely counts lines emitted.
Dev.check(run, diverged > 0,
  ("at least one swept candidate changed the future (%d of %d) -- zero is what "
   .. "a sweep injecting nothing looks like"):format(diverged, #SWEEP))

-- And the machine is still exactly where it started, after every rollout.
Dev.check(run, savestate.hash() == hash_before,
  "after all rollouts the machine is byte-identical to before them")

Dev.finish(run)
