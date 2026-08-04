# Attack-Phase Leads Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close the five ranked leads in `docs/attack-phases-decoded.md` so the live phase visualiser is verified for every lane it draws, on every selectable character, and every figure it withholds is withheld for a written reason.

**Architecture:** Nothing new is built. Each phase extends an existing probe with a flag or re-runs an existing one on a clock that has since been fixed, then writes the result into the doc that asked the question. The one new module (Phase 4) only appears if a decode succeeds; if it does not, the deliverable is a recorded dead end, which is a real result here.

**Tech Stack:** Lua 5.1 / LuaJIT (FBNeo-embedded), stdlib-only Python 3 for ROM tooling, `lemalta` for live runs, `scripts/tests/run.lua` for offline specs.

## Global Constraints

Copied verbatim from `CLAUDE.md` and `docs/measurement.md`. **Every task's requirements implicitly include this section.**

- **`tools/` is stdlib-only.** 25 files, zero third-party imports. `python3 tools/deps.py --check` fails on an undeclared third-party import.
- **`lua scripts/tests/run.lua` must stay 100% passing.** 610 today. Never lower the count to make a change fit.
- **`luac -p <file>`** on every touched Lua file. Lua resolves an undefined local to a nil *global* with no warning; the file compiles and fails only at runtime, 280 seconds into a run.
- **`python3 tools/doc_links.py`** after moving or renaming anything. Every path a doc names must exist.
- **Requires are dotted module names**: `require 'scripts.state.memory-map'`. Not cwd-relative paths.
- **Never restate authoritative data.** `scripts/state/memory-map.lua` owns addresses, `scripts/utilities/game_memory.lua` owns char ids, `scripts/state/game-phase.lua` owns phase. A hand-written char_id table once had Demitri and Morrigan inverted.
- **Every live run goes through `lemalta test --alongside`.** Never a bare `lemalta launch` — its auto-teardown kills every instance of this checkout on every display, and nothing enforces this any more (the PreToolUse hook was removed 2026-08-04; see CLAUDE.md gate 4).
- **A probe's header carries its exact launch command and its expectations.** The `--log` name must match the script's own `Dev.begin{log=}` or lemalta polls a file nobody writes and the run times out with a zero-byte log.
- **Every check must be able to fail — make it fail once, and record how.** A check that cannot fail reads exactly like a passing one.
- **Mark every claim `[ROM]` / `[MEASURED]` / `[OBSERVED]` / `[OPEN]`.**
- **Record dead ends.** An unrecorded dead end gets rediscovered at full price.
- **Commit your own new files the moment they exist.** Two new files were once swept into a concurrent session's commit because they sat untracked. Check `git status` before committing and do not stage another session's changes — `scripts/training_settings.json` is currently modified by someone else and must stay that way.
- **Do not push.** State the branch and what would ride along, and ask.

## Why these steps are not `pytest`-shaped

The repo's test cycle for an investigation is stricter than generic TDD and is what the steps below use:

1. State the prediction **and what a wrong result looks like** before running.
2. Write the check so a wrong result *fails*.
3. **Make it fail once** — perturb an anchor, confirm non-zero exit.
4. Run it.
5. Record the finding *and the command that produced it*, in the same change.

A run whose pass condition was decided afterwards is not evidence.

## File Structure

| file | responsibility | phase |
|---|---|---|
| `scripts/probes/anim/verify_phase_lanes.lua` | modify — add `VSAV_LANE_DUMP`, split the failure buckets | 1 |
| `scripts/probes/anim/verify_defender_lanes.lua` | create — the reacting role, live | 2 |
| `scripts/probes/wakeup/investigate_attacker_actionable.lua` | modify — move onto the fixed tick clock | 3 |
| `scripts/probes/blockstun/investigate_postcurve_gap.lua` | create — sweep the gap across characters | 4 |
| `tools/box_tables_from_rom.py` | modify — `--bit7` census | 5 |
| `docs/attack-phases-decoded.md` | modify — every phase writes its result here | all |

---

# Phase 1 — Why five characters fail `verify_phase_lanes`

**Deliverable:** the failure is decomposed into named causes with counts, the probe passes or fails for a *stated* reason per character, and `docs/attack-phases-decoded.md` §6a says which.

**What is already known** (measured 2026-08-04, do not re-derive):

- Ten characters score 0 wrong. Five do not: Aulbath 99/115, Anakaris 27/79, Felicia 25/89, Jedah 20/95, Lei-Lei 17/98.
- The neutral control is clean for all fifteen (0 lanes across 50 ticks each).
- Four of the five chain two animation blocks inside one attack. The oracle is already split at block boundaries and reports `chained`.
- **Splitting at block boundaries did not fix them**, which is the part to explain.

**What was found while writing this plan, and is NOT yet in the probe:**

Reading each block run's final frame out of ROM separates two endings:

```
aulbath  rows  51..77   final frame 0x1DA974 dur 3 flags 0x00 dwelt 2   REPLACED mid-block
         rows  78..102  final frame 0x1DAB10 dur 6 flags 0x40 dwelt 7   RAN OUT
felicia  rows  52..89   final frame 0x1B414C dur 6 flags 0x40 dwelt 7   RAN OUT
         rows 100..150  final frame 0x1B4464 dur 4 flags 0x40 dwelt 5   RAN OUT
morrigan all three RAN OUT, 0 wrong
```

A block **replaced** mid-frame ends early, so the model's "N ticks left in this block" is right and the observed run is short — the same interruption `verify_anim_dwell.lua` already excludes. That accounts for roughly 65 of Aulbath's 99.

**It does not account for Felicia at all**: both her scored runs ran to completion and 25 of 89 are still wrong. **There is a residual and this plan does not know what it is.** Task 1.1 exists to find out, not to confirm.

### Task 1.1: Dump span-against-truth per tick

**Files:**
- Modify: `scripts/probes/anim/verify_phase_lanes.lua` (the scoring loop, ~line 240)

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces: `VSAV_LANE_DUMP=1` env flag on that probe, which logs one line per scored tick as `row=<n> anim=0x%06X span=<n> truth=<n> delta=<n>`.

- [ ] **Step 1: State the prediction, in the probe's header, before running anything**

Add to the header block, above `PASS, all seven:`:

```lua
  VSAV_LANE_DUMP=1  logs one line per scored tick: row, cursor, span, truth,
                    delta. For finding WHERE in a run a disagreement starts,
                    which a count cannot say.

  PREDICTION UNDER TEST (Aulbath, Felicia). If mid-block replacement is the
  whole cause, every delta sits in a run whose final frame carries no
  terminator, and runs that RAN OUT show delta 0 throughout. Felicia's two
  scored runs both ran out, so a non-zero delta in either REFUTES that and the
  cause is something else. Refutation is the more useful outcome and is why
  this is stated first.
```

- [ ] **Step 2: Add the dump**

In the per-tick scoring loop, immediately after `local truth = u.last - i`, insert:

```lua
      if DUMP then
        log(("row=%d anim=0x%06X span=%s truth=%d delta=%s ran_out=%s")
            :format(i, s.anim or 0, tostring(s.span), truth,
                    tostring(s.span and (s.span - truth) or "nil"),
                    tostring(u.ran_out)))
      end
```

And near the top, beside the other env reads:

```lua
local DUMP = (os.getenv("VSAV_LANE_DUMP") or "") ~= ""
```

- [ ] **Step 3: Record whether each block run ran out or was replaced**

The dump needs `u.ran_out`, which does not exist yet. After the run-splitting loop, add:

```lua
-- DID THIS BLOCK RUN END BECAUSE THE BLOCK ENDED, OR BECAUSE IT WAS REPLACED?
--
-- The same discriminator verify_anim_dwell.lua uses one layer down. A block
-- swapped out mid-frame ends early, so the model's "N ticks left in this
-- block" is correct and the observed run is short -- the model is not wrong,
-- the run was cut. A block that reached its terminator is a fair comparison.
for _, u in ipairs(runs) do
  local flags = memory.readbyte(u.anim + 0x01)
  u.ran_out = AnimBlock.band(flags, 0xC0) ~= 0
end
```

Add the require at the top:

```lua
local AnimBlock  = require 'scripts.state.anim-block'
```

- [ ] **Step 4: Syntax-check**

Run: `luac -p scripts/probes/anim/verify_phase_lanes.lua`
Expected: no output.

- [ ] **Step 5: Run the dump on the two characters that matter**

```bash
VSAV_LANE_DUMP=1 VSAV_ROLL_CHAR=aulbath lemalta test --alongside \
  --lua scripts/probes/anim/verify_phase_lanes.lua \
  --log phase_lanes-aulbath.log --marker PHASE_DONE --timeout 300

VSAV_LANE_DUMP=1 VSAV_ROLL_CHAR=felicia lemalta test --alongside \
  --lua scripts/probes/anim/verify_phase_lanes.lua \
  --log phase_lanes-felicia.log --marker PHASE_DONE --timeout 300
```

Expected: per-tick lines in `scripts/probes/anim/phase_lanes-<slug>.log`. Aulbath's `ran_out=false` runs should carry non-zero deltas. **Felicia's are all `ran_out=true`** — whatever her deltas are, they are the residual this task exists to name.

- [ ] **Step 6: Write down what the dump says, whatever it says**

Append to `docs/attack-phases-decoded.md` §6a, replacing the `[OPEN]` paragraph. State the delta pattern in one line per character (constant offset / grows through the run / confined to one region), and mark it `[MEASURED]`. If it refutes mid-block replacement as the cause, say so in those words — a refuted hypothesis recorded is worth more than an unrecorded one confirmed.

- [ ] **Step 7: Commit**

```bash
git add scripts/probes/anim/verify_phase_lanes.lua docs/attack-phases-decoded.md
git commit -m "Dump span against truth per tick, and what it says about the five

A count cannot say WHERE a disagreement starts. This adds VSAV_LANE_DUMP=1 and
the ran_out discriminator -- the same one verify_anim_dwell uses one layer down
-- so a block cut short by replacement is distinguishable from one that reached
its terminator.

Prediction was stated before the run and is recorded either way.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

### Task 1.2: Score only comparable runs, and report the rest by name

**Files:**
- Modify: `scripts/probes/anim/verify_phase_lanes.lua`

**Interfaces:**
- Consumes: `u.ran_out` from Task 1.1.
- Produces: the probe's final pass/fail contract — `scored`, `replaced_skipped`, `chained`, and a per-character verdict in its header.

**Do Task 1.1 first and read its result.** If the dump refuted mid-block replacement as the cause, this task's exclusion is *wrong* and the task must be re-scoped to whatever the dump actually showed. Do not apply the exclusion because it is written here.

- [ ] **Step 1: Exclude replaced runs from scoring, and count them**

Replace the scoring guard:

```lua
  if u.first > 1 and u.last < #seen and len >= 8 then
```

with:

```lua
  if u.first > 1 and u.last < #seen and len >= 8 and u.ran_out then
```

and add an `else` branch before the closing `end` of that `if`:

```lua
  elseif u.first > 1 and u.last < #seen and len >= 8 then
    -- Ran, but was REPLACED before its block ended. Not scorable: the model's
    -- claim about this block is not wrong, the run was cut short. Counted so
    -- the exclusion is visible -- a bounded view that does not say it is
    -- bounded reads as complete coverage.
    replaced_skipped = replaced_skipped + 1
```

Declare it beside the other counters:

```lua
local replaced_skipped = 0
```

- [ ] **Step 2: Report it**

Extend the log line:

```lua
log(("%d block runs, %d scored, %d skipped as replaced mid-block; "
     .. "%d ticks checked, %d span wrong, %d total wrong")
    :format(#runs, scored_runs, replaced_skipped, ticks_checked,
            wrong, total_wrong))
```

- [ ] **Step 3: Guard the exclusion, exactly as `verify_anim_dwell` guards its own**

Add a check, so "skip what disagrees" cannot quietly become the answer:

```lua
Dev.check(run, scored_runs >= replaced_skipped,
  ("at least as many runs were SCORED (%d) as were skipped for replacement "
   .. "(%d) -- if most runs are excluded the headline figure is thin, and "
   .. "narrowing an oracle until the failures disappear is how this repo has "
   .. "published plausible before"):format(scored_runs, replaced_skipped))
```

- [ ] **Step 4: Syntax-check and run the full cast**

```bash
luac -p scripts/probes/anim/verify_phase_lanes.lua
for c in morrigan demitri zabel bulleta victor bishamon sasquatch lilith gallon qbee \
         aulbath anakaris felicia jedah leilei; do
  printf "%-10s " "$c"
  VSAV_ROLL_CHAR=$c lemalta test --alongside \
    --lua scripts/probes/anim/verify_phase_lanes.lua \
    --log phase_lanes-$c.log --marker PHASE_DONE --timeout 300 2>&1 \
    | grep -E 'block runs|SUMMARY'
done
```

Expected: the ten already-clean characters unchanged at 0 wrong (this must not move them — if it does, the exclusion is eating real evidence). The five either join them or fail with a *smaller, explained* residual.

- [ ] **Step 5: Make it fail once**

Invert the guard so replaced runs are scored and completed ones are not:

```lua
  ... and not u.ran_out then
```

Run Morrigan. Expected: a non-zero wrong count on a character that was clean, proving the discriminator is load-bearing rather than decorative. Revert.

- [ ] **Step 6: Update the probe header's MEASURED table**

Replace the ten-and-five table with the new per-character numbers, and state plainly which characters remain unverified and why. **If any still fail, leave the probe failing.** A green check across a cast it does not cover is worth less than a red one that names the gap.

- [ ] **Step 7: Update `docs/attack-phases-decoded.md` §6a and its lead list**

If Phase 1 closed the question, strike lead 1 and say what the answer was. If it did not, re-rank with what is now known.

- [ ] **Step 8: Commit**

```bash
git add scripts/probes/anim/verify_phase_lanes.lua docs/attack-phases-decoded.md
git commit -m "Score only block runs that ran to their terminator, and say how many did not

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

# Phase 2 — The reacting role, live

**Deliverable:** a probe that drives a real hit and confirms the defender's `reaction`, `pushback` and `blockstun` lanes reach the panel, with the neutral stretch as the control.

**Why this is needed:** both existing probes drive an *attacker*. `phase_model_spec.lua` checks the reacting role with literals, so the rules are tested but the *wiring* is not. If `phase-feed.lua`'s `observe()` read `PUSHBACK_TIMER` at the wrong width — it is a **word**, and reading it as a byte returns the high half, so almost the whole countdown reads 0 — every offline spec still passes and the panel silently shows one lane instead of three.

### Task 2.1: Drive a hit and assert the defender's lanes

**Files:**
- Create: `scripts/probes/anim/verify_defender_lanes.lua`
- Test: the probe is the test.

**Interfaces:**
- Consumes: `PhaseModel.lanes`, `Feed.publish`, `Feed.observe` (all existing).
- Produces: nothing later tasks depend on.

- [ ] **Step 1: Write the probe, header first**

The header states the command and the expectations *before* the body exists.

```lua
--[[
  Do the DEFENDER's lanes reach the panel on a real hit?

  Both existing phase probes drive an ATTACKER. phase_model_spec checks the
  reacting role with literals, so its rules are tested and its WIRING is not.
  That gap has a specific shape here: PUSHBACK_TIMER (+0x164) is a WORD, and
  read as a byte it returns the high half -- almost the whole curve would read
  0, every offline spec would still pass, and the panel would quietly draw one
  lane where there should be three.

  THE SIDES ARE SWAPPED from the wakeup probes. P2 attacks, P1 defends, which
  is the convention scripts/dev/scenario.lua documents for the wakeup rig and
  the side Dev.begin derives its character precondition from.

  THE CONTROL IS THE NEUTRAL APPROACH, as everywhere else here: P1 must publish
  NOTHING before the hit lands. "There were lanes during blockstun" is worth
  nothing on its own -- a feed emitting one fixed lane per tick would pass it.

  WHAT IS DELIBERATELY NOT ASSERTED: any time-to-actionable figure. The gap
  after the pushback curve is measured 20/30/38 for one character and its
  encoding is unknown, so phase-model.lua withholds it by rule 4. This probe
  asserts the WITHHOLDING -- demanding a number everywhere is how a wrong one
  gets added to make a test pass, and it already had.

    VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
      --lua scripts/probes/anim/verify_defender_lanes.lua \
      --log defender_lanes-morrigan.log --marker DEFENDER_DONE --timeout 300

  PASS, all six:
    * at least 20 genuinely neutral ticks observed on P1;
    * 0 lanes across every one of them;
    * at least 10 ticks observed with Status 1 == 0x02 (the hit landed at all);
    * `pushback` appears and its value DECREASES over the reaction, never grows;
    * `blockstun` appears with a value that is a real countdown;
    * `then a gap` appears with NO length, and `actionable` is nil throughout.

  FAIL LOOKS LIKE: any lane during the neutral approach; 0 reacting ticks,
  which reads exactly like success; a pushback figure that grows (the index
  ASCENDS -- reading it as a countdown is the bug); or any actionable figure at
  all for a defender.
]]
```

- [ ] **Step 2: Write the body**

```lua
local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local Observers  = require 'scripts.state.observers'
local Recorder   = require 'scripts.dev.recorder'
local Scenario   = require 'scripts.dev.scenario'
local Feed       = require 'scripts.state.phase-feed'
local PhaseModel = require 'scripts.state.phase-model'

local want = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "the defender's lanes reach the panel on a real hit",
  log = "defender_lanes-" .. slug .. ".log", marker = "DEFENDER_DONE",
  savestate = want, streams = true, require = { in_match = true },
}
if not run then return end
local log = run.log

if type(vsav) ~= "table" or not vsav.publishlanes or not vsav.publishedlanes then
  Dev.check(run, false, "this build exposes vsav.publishlanes / publishedlanes")
  Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- Direction from RELATIVE POSITION, never from a facing byte: memory-map
-- records two candidate facing addresses that have never been confirmed, and a
-- probe that guesses wrong drives the defender INTO the attack while calling
-- it a block.
local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6

local NEUTRAL, HORIZON = 50, 120
local plan = {}
for i = 1, NEUTRAL do plan[i] = Scenario.row{ p2 = { dir = p2_toward } } end
for i = 1, HORIZON do
  plan[NEUTRAL + i] = Scenario.row{ p2 = { dir = 5, hp = i < 4 } }
end

local rec = Recorder.open{ run = run, base = P1, observers = Observers.PHASES,
                           name = "defender_lanes-" .. slug }

local seen = {}
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end
local unsub = frameskip.get_current_frame_frameskip_data():subscribe(function()
  Feed.publish()
  local got = vsav.publishedlanes(0, 8)
  local labels, byname = {}, {}
  if got then
    for _, l in ipairs(got.lanes) do
      labels[#labels + 1] = l.label
      byname[l.label] = l.frames
    end
  end
  local m = PhaseModel.lanes(Feed.observe(P1),
                             function(a) return memory.readbyte(a) end)
  seen[#seen + 1] = {
    st2       = memory.readbyte(P1 + P.BLOCKING_OR_HIT_FLAG),
    substate  = memory.readbyte(P1 + P.MOVE_SUBSTATE),
    attacking = memory.readbyte(P1 + P.IS_ATTACKING),
    n         = got and #got.lanes or 0,
    labels    = table.concat(labels, "+"),
    pushback  = byname["pushback"],
    blockstun = byname["blockstun"],
    has_gap   = byname["then a gap"] ~= nil
                or (got and (function()
                     for _, l in ipairs(got.lanes) do
                       if l.label == "then a gap" then return true end
                     end
                     return false end)()) or false,
    actionable = m.actionable and m.actionable.frames or nil,
    role      = m.role,
  }
end)

rec:start()
rec:rollout{ steps = NEUTRAL + HORIZON, inputs = plan }
rec:stop()
if unsub then pcall(unsub) end

log(("recorded %d ticks, %d publications"):format(#rec.rows, #seen))
```

- [ ] **Step 3: Write the reduction and the six checks**

```lua
local neutral_ticks, neutral_lanes = 0, 0
for i = 1, math.min(NEUTRAL, #seen) do
  local s = seen[i]
  if (s.attacking or 0) == 0 and (s.substate or 0) == 0 and (s.st2 or 0) == 0 then
    neutral_ticks = neutral_ticks + 1
    neutral_lanes = neutral_lanes + s.n
  end
end

local reacting, pushback_seen, blockstun_seen, gap_seen = 0, 0, 0, 0
local actionable_claims, pushback_grew = 0, 0
local prev_pb = nil
for _, s in ipairs(seen) do
  if s.role == "reacting" then
    reacting = reacting + 1
    if s.pushback then
      pushback_seen = pushback_seen + 1
      -- THE INDEX ASCENDS, so the REMAINDER must shrink. A figure that grows
      -- as the curve runs out is the bug, and it is invisible in a total.
      if prev_pb and s.pushback > prev_pb then pushback_grew = pushback_grew + 1 end
      prev_pb = s.pushback
    else
      prev_pb = nil
    end
    if s.blockstun then blockstun_seen = blockstun_seen + 1 end
    if s.has_gap then gap_seen = gap_seen + 1 end
    if s.actionable ~= nil then actionable_claims = actionable_claims + 1 end
  end
end

log(("neutral %d ticks / %d lanes | reacting %d ticks: pushback %d, "
     .. "blockstun %d, gap %d, actionable claims %d, pushback grew %d")
    :format(neutral_ticks, neutral_lanes, reacting, pushback_seen,
            blockstun_seen, gap_seen, actionable_claims, pushback_grew))

Dev.check(run, neutral_ticks >= 20,
  ("observed at least 20 genuinely neutral ticks (got %d) -- the control has "
   .. "to happen for its silence to mean anything"):format(neutral_ticks))

Dev.check(run, neutral_lanes == 0,
  ("the panel held NOTHING through the neutral approach (%d lanes)")
    :format(neutral_lanes))

Dev.check(run, reacting >= 10,
  ("the hit actually landed -- at least 10 reacting ticks (got %d); 0 reads "
   .. "exactly like success"):format(reacting))

Dev.check(run, pushback_seen > 0 and pushback_grew == 0,
  ("the pushback remainder appeared (%d ticks) and never GREW (%d did) -- "
   .. "PUSHBACK_TIMER ascends, so a remainder that grows is the bug")
    :format(pushback_seen, pushback_grew))

Dev.check(run, gap_seen > 0,
  ("the unencoded gap lane was drawn (%d ticks) -- it is a hedge, not an "
   .. "absence, and dropping it would hide the model's own"):format(gap_seen))

Dev.check(run, actionable_claims == 0,
  ("NO time-to-actionable was claimed for the defender (%d claims) -- the "
   .. "post-curve gap is 20 to 38 ticks and unencoded, so a total omitting "
   .. "it would be wrong by most of the answer, in the dangerous direction")
    :format(actionable_claims))

Dev.finish(run)
```

- [ ] **Step 4: Syntax-check**

Run: `luac -p scripts/probes/anim/verify_defender_lanes.lua`
Expected: no output.

- [ ] **Step 5: Commit the file before running it**

New files get swept into a concurrent session's commit if they sit untracked.

```bash
git add scripts/probes/anim/verify_defender_lanes.lua
git commit -m "Probe: the defender's lanes on a real hit, with the neutral control

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

- [ ] **Step 6: Run it**

```bash
VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
  --lua scripts/probes/anim/verify_defender_lanes.lua \
  --log defender_lanes-morrigan.log --marker DEFENDER_DONE --timeout 300
```

Expected: `SUMMARY: 6 passed, 0 failed`. If `reacting` is 0 the hit never landed — check the scenario, not the model. If `blockstun_seen` is 0 that is *not* a failure on its own (P1 is being hit, not blocking) and is why blockstun has no check of its own; note it in the header if it never appears.

- [ ] **Step 7: Make it fail once**

In `scripts/state/phase-model.lua`, give the gap lane Demitri's measured figures:

```lua
      local GUESS = { [0] = 20, [1] = 20, [2] = 30, [3] = 38 }
      add(lane(PhaseModel.KIND.gap, TO_ACTIONABLE, GUESS[s.strength or 0] or 30,
               { start = ends, exact = true }))
```

and set `out.actionable = { frames = ends + 30, exact = true }` beside it. Re-run. Expected: the actionable-claims check FAILS. Revert both edits and confirm `lua scripts/tests/run.lua` is back to 610.

- [ ] **Step 8: Run three more characters and record the result**

```bash
for c in demitri zabel bulleta; do
  printf "%-10s " "$c"
  VSAV_ROLL_CHAR=$c lemalta test --alongside \
    --lua scripts/probes/anim/verify_defender_lanes.lua \
    --log defender_lanes-$c.log --marker DEFENDER_DONE --timeout 300 2>&1 \
    | grep -E 'reacting|SUMMARY'
done
```

Add a `MEASURED` block to the probe header with the per-character tick counts, and a subsection to `docs/attack-phases-decoded.md` §6a recording that the reacting role is now live-verified (or which parts are not).

- [ ] **Step 9: Commit**

```bash
git add scripts/probes/anim/verify_defender_lanes.lua docs/attack-phases-decoded.md
git commit -m "The defender's lanes, measured: pushback shrinks, and no total is claimed

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

# Phase 3 — Settle the attacker's `+2`

**Deliverable:** the published data's constant `+1` startup / `+2` recovery offset is either a counting convention or three real ticks, `[MEASURED]`, and `phase-model.lua`'s `actionable` is marked exact or stays flagged with the reason updated.

**This is a RE-RUN, not new work, and the reason it needs re-running is the interesting part.** `scripts/probes/wakeup/investigate_attacker_actionable.lua` already exists with both predictions written into its header. It was run (`move-record-notes.md` Phase 22) and its numbers were then **invalidated by Phase 23**: the tick stream was firing ~1.937 times per logic tick, so every duration measured through it was roughly doubled. Phase 22's own scaled table is marked *"provisional, and a reason to re-measure rather than a correction to trust"*.

**That clock is now sound.** Today's runs recorded exactly 170 ticks for 170 rollout steps at speed 0, and `scripts/probes/engine/verify_recorder_ticks.lua` exists to assert it (60/60 at speed 0, 80/80 at turbo).

### Task 3.1: Confirm the clock before trusting anything measured on it

**Files:**
- Modify: none. This runs an existing probe.

- [ ] **Step 1: Run the tick-coverage check, turbo leg included**

```bash
lemalta test --alongside --lua scripts/probes/engine/verify_recorder_ticks.lua \
  --log recorder_ticks.log --marker RECORDER_DONE --timeout 250
```

Expected: `60 ticks over 60 steps` at speed 0 **and** `80 ticks over 60 steps` at turbo. **Speed 0 cannot fail this check** — one frame is one tick — so a run that only reports the speed-0 leg has proven nothing. If the turbo leg is missing or wrong, stop: Phase 3 cannot proceed and that is the finding.

- [ ] **Step 2: Record the result in the plan's own terms**

If it passes, note in `docs/move-record-notes.md` Phase 23 that the double-fire is resolved as of this date and Phase 22's numbers may be re-measured. If it fails, write that instead and stop Phase 3.

### Task 3.2: Re-run the attacker-actionable measurement

**Files:**
- Modify: `scripts/probes/wakeup/investigate_attacker_actionable.lua` (header only, unless it still uses a doubled clock)

**Interfaces:**
- Consumes: Task 3.1's confirmation.
- Produces: a settled value for the `+3` residual, consumed by Task 3.3.

- [ ] **Step 1: Read the probe and check which clock it samples on**

Run: `grep -n "frameskip\|registerbefore\|Timeline.run\|logical_frame" scripts/probes/wakeup/investigate_attacker_actionable.lua`

If it samples through `frameskip.get_current_frame_frameskip_data()` it is already on the fixed clock and needs no change. If it counts frames another way, port it to `scripts/dev/recorder.lua` — which is the tick clock, gated forward-only against repeats and rollbacks — before running.

- [ ] **Step 2: Confirm the `--log` name matches the script's own**

The header's command says `--log investigate_attacker_actionable.log`. `move-record-notes.md` records that this exact probe already lost a run to a mismatch: `Timeline.run{name = "attacker_actionable"}` derives `attacker_actionable.log`. Check which the body actually uses and make the header match the body.

Expected on a mismatch: a zero-byte log and a timeout, with no error.

- [ ] **Step 3: Run it**

```bash
lemalta test --alongside \
  --lua scripts/probes/wakeup/investigate_attacker_actionable.lua \
  --log <the name the body actually derives> \
  --marker ATTACKER_ACTIONABLE_DONE --timeout 300
```

Expected, from the probe's own header — the predictions are already written and must not be adjusted after seeing the result:

```
Demitri 5LP:  11 ticks  -> the offset is a COUNTING CONVENTION, and the
                           animation block IS the whole lifecycle
                14 ticks -> THREE REAL TICKS exist outside the block
                neither  -> the model is wrong in a way neither covers,
                           which is the most useful of the three
```

`AIR_STATE` flipping is the ground truth, borrowed from
`investigate_blockstun_actionable.lua` rather than invented: a jump cannot
partially succeed.

- [ ] **Step 4: Watch for the three recorded confounds**

`move-record-notes.md` lists them and they are not hypothetical:

1. **Prejump** — `AIR_STATE` flips some ticks after the up input. Constant, so it inflates every row but cannot produce a ratio.
2. **The move may not be the one predicted** — the probe backs up holding LEFT to get the FAR variant, which is what the published figures are, but a held direction can select something else.
3. **`started` was tick 2-3, not 0** — a few ticks of input buffering sit inside the measurement.

If the answer lands between 11 and 14 rather than on one, these are where to look first, and the honest report is a range with the confound named.

- [ ] **Step 5: Repeat three times and check the control**

Two runs of identical code disagreeing is the cheapest check there is. Run the same command three times. Expected: identical results. A spread means the measurement is not yet gated on state the game publishes.

- [ ] **Step 6: Write the result into all three places that ask the question**

- `docs/move-record-notes.md` — Phase 22's provisional table gets a `[MEASURED <date>]` successor or a correction.
- `docs/attack-phases-decoded.md` §6 — the attacker's `[OPEN]` paragraph.
- The probe's own header — replace the two predictions with the outcome.

- [ ] **Step 7: Commit**

```bash
git add scripts/probes/wakeup/investigate_attacker_actionable.lua docs/
git commit -m "Re-run the attacker-actionable measurement on a clock that is not doubled

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

### Task 3.3: Act on the answer

**Files:**
- Modify: `scripts/state/phase-model.lua`, `scripts/tests/phase_model_spec.lua`
- Modify: `scripts/ui/phase-strip.lua` (only if the answer is 11)

**Interfaces:**
- Consumes: Task 3.2's measured value.

- [ ] **Step 1: If the answer is 11 (counting convention), make the claim exact**

In `phase-model.lua`, change:

```lua
      if ahead.block_end then
        out.actionable = { frames = ahead.block_end, exact = false }
      end
```

to:

```lua
      -- [MEASURED <date>] The published +1/+2 is a COUNTING CONVENTION: the
      -- block IS the whole lifecycle. investigate_attacker_actionable.lua
      -- measured input -> AIR_STATE flip at <n> against a block of <n>, three
      -- repetitions, on the tick clock.
      if ahead.block_end then
        out.actionable = { frames = ahead.block_end, exact = true }
      end
```

- [ ] **Step 2: If the answer is 14 (three real ticks), keep it flagged and say why in one line**

Do **not** add 3 to the figure. Three ticks that exist outside the block are not modelled, and adding a constant to make a total match is the fitting this repo has retracted over. Update the comment to name the residual as a known, quantified gap and leave `exact = false`.

- [ ] **Step 3: Update the spec, keeping both numbers visible**

In `phase_model_spec.lua`, the test `"the attacker's actionable claim is NOT marked exact"` must be renamed and rewritten to whatever is now true. Keep the assertion that the lanes still sum to 35 while `actionable` is 36 — that split is independent of this answer.

- [ ] **Step 4: Run the suite**

Run: `lua scripts/tests/run.lua`
Expected: `610 passed, 0 failed` (or higher if a test was added; never lower).

- [ ] **Step 5: If and only if the answer is 11, let the strip draw the marker**

`phase-strip.lua` draws no free-at marker because the feed passes only exact figures. Making the claim exact is sufficient — no strip change is needed, and that is the design working. Verify by re-running `verify_phase_lanes.lua` and confirming `actionable` now arrives.

- [ ] **Step 6: Commit**

```bash
git add scripts/state/phase-model.lua scripts/tests/phase_model_spec.lua
git commit -m "The attacker's actionable claim, settled by measurement

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

# Phase 4 — The defender's post-curve gap

**Deliverable:** either the encoding of the gap between the pushback curve ending and the defender being actionable, or a recorded dead end naming what was excluded and how.

**Expect a dead end and plan for it.** This is the largest unknown in the hit-reaction system. What is already established and must not be re-derived:

- **Measured 20 / 30 / 38 ticks** for light / medium / heavy, Demitri defending against Morrigan's LP/MP/HP, via real hits rather than RAM pokes.
- **The block-stun timer's own duration (28) does not change across strengths.** All the scaling lives in the post-timer gap, which the obvious assumption gets backwards.
- **`+0x1C` is DISCONFIRMED.** It matched 20/20 and 30/30 and looked like the answer; instrumenting its only read site (`0x0182B4`) showed it never fires on an isolated hit, only during renda chains.
- **Seven strength-scaling fields were surveyed and none encodes it.** `+0x0C`, `+0x0D`, `+0x11`, `+0x12`, `+0x14`, `+0x19`, `+0x1C` are byte-identical between the punch and kick of the same tier, so no *normal* from any character can individually identify them. That is why a special or command move is needed.

### Task 4.1: Widen the measurement before hunting for its encoding

**Files:**
- Create: `scripts/probes/blockstun/investigate_postcurve_gap.lua`

**Interfaces:**
- Produces: a table of `(defender_char, attacker_strength) -> gap ticks`, consumed by Task 4.2.

**Do this first, and do not skip to the ROM.** Three numbers from one character is not enough to recognise an encoding when you see one: 20/30/38 is consistent with a table lookup, with `10 * tier + k`, and with a per-character constant plus a tier offset, and those are indistinguishable on one character.

- [ ] **Step 1: Reuse the existing sweep rather than writing a new one**

Run: `sed -n '1,80p' scripts/probes/blockstun/investigate_blockstun_recovery_sweep.lua`

That probe produced the original 20/30/38. `docs/hit-interactions-handoff.md` says of it: *"Extend by looping over more characters/savestates."* If it takes a character by env var, use it directly and skip to Step 4. Only write a new probe if it is hardcoded to Demitri in a way a flag cannot reach.

- [ ] **Step 2: State the prediction before running**

Write into the probe's header, verbatim:

```lua
--  PREDICTIONS, so this can fail:
--
--    A  the gap is a PER-STRENGTH CONSTANT      every character reads 20/30/38
--    B  the gap is PER-CHARACTER x strength     characters differ, tiers scale
--    C  the gap depends on the ATTACKER's move  the same defender differs by
--                                              which move hit them
--
--  A and B are distinguished by sweeping DEFENDERS. B and C are distinguished
--  by holding the defender fixed and varying the attacker's move within one
--  strength tier. Landing on none of the three is the most useful outcome and
--  means the gap is not a property of the hit at all.
```

- [ ] **Step 3: Sweep defenders at a fixed attacker move**

```bash
for c in demitri morrigan zabel bulleta felicia; do
  printf "%-10s " "$c"
  VSAV_ROLL_CHAR=$c lemalta test --alongside \
    --lua scripts/probes/blockstun/investigate_postcurve_gap.lua \
    --log postcurve_gap-$c.log --marker GAP_DONE --timeout 300 2>&1 \
    | grep -E 'gap|SUMMARY'
done
```

Expected: five rows of three numbers. **All five identical → hypothesis A**, and the encoding is a three-entry table indexed by strength, which is small enough to find by scanning ROM for the byte sequence. **Differing → hypothesis B**, and it is per-character data like every other per-character table here.

- [ ] **Step 4: Record the table whatever it says, before interpreting it**

Add a `[MEASURED]` block to `docs/hit-interactions-handoff.md` under open item 3, with the command that produced it.

- [ ] **Step 5: Commit**

```bash
git add scripts/probes/blockstun/ docs/hit-interactions-handoff.md
git commit -m "Sweep the post-curve gap across defenders, and say which hypothesis it kills

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

### Task 4.2: Search the ROM for whatever shape Task 4.1 found

**Files:**
- Modify: `tools/box_tables_from_rom.py` (a `--gap-search` flag) **or** none, if a `re_search` hit answers it.

- [ ] **Step 1: Gate 1 first — read the RE that already exists**

```bash
python3 tools/re_search.py "block stun recovery"
python3 tools/re_search.py "guard recover"
python3 tools/annotations_xref.py 0x027138
```

`0x027138` is the recovery-complete write site (`scripts/dev/blockstun_recovery_break.lua` breakpoints it). **Read what writes the value it compares against before scanning for byte patterns.** The single most expensive lesson in this repo is four probes written to rediscover something the annotations already documented.

- [ ] **Step 2: If Task 4.1 gave a constant table, search for its bytes**

```bash
python3 tools/ghidra_rom.py --data --find "14 1E 26"   # 20 30 38 hex
```

Expected: zero or a handful of hits. Zero is informative — it means the values are computed rather than tabled, and the next step is the instructions around `0x027138`, not a wider scan.

- [ ] **Step 3: If it is per-character, look where every other per-character table lives**

The directory at `0x0BD97A` (box tables) and `0x0BCE7A` / `0x0BCF7A` (animations) are indexed `CHAR_ID*4`. Check whether a sibling slot holds this. `tools/dispatch_map.py` and `tools/jump_tables.py` exist for exactly this and must be used before hand-walking bytes.

- [ ] **Step 4: Verify a dispatch's length against its first target before trusting a count**

`dispatch_map.py`'s entry count is a heuristic and it under-reported a table by 16 entries once — the assigner table read 64 where the real answer is 80, and everything measured used hit type 73, which a 64-entry reading places outside the table entirely.

- [ ] **Step 5: If nothing is found, write the dead end**

This is a real deliverable, not a failure. In `docs/hit-interactions-handoff.md`, record: which searches were run, with the exact commands; what each excluded; and what remains unexcluded (an indexed or register-indirect write with a runtime-computed pointer is invisible to a static scan, and saying so is the honest boundary).

- [ ] **Step 6: Commit**

```bash
git add tools/ docs/hit-interactions-handoff.md
git commit -m "The post-curve gap: what the search excluded, and what it did not

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

### Task 4.3: Only if 4.2 succeeded — teach the model the gap

**Files:**
- Modify: `scripts/state/phase-model.lua`, `scripts/tests/phase_model_spec.lua`

- [ ] **Step 1: Replace the withheld lane with a derived one**

Only if the encoding is decoded and reproduces all five characters' measured values from Task 4.1 *without being told them*. If it reproduces three of five, it is not decoded — publish nothing and say which two disagree.

- [ ] **Step 2: Update the spec's withholding test**

`"a defender gets exact lanes and NO actionable figure"` becomes a test of the new figure. **Keep a withholding case**: `phase-model.lua` rule 4 must stay exercised, the same way `wakeup-model.lua` keeps a synthetic record removal alive now that no shipping character exercises that path.

- [ ] **Step 3: Re-run Phase 2's probe**

Its `actionable_claims == 0` check will now correctly fail and must be inverted, with the measured figure asserted per tick against an oracle from the recording — the `last - i + 1` shape used everywhere else here.

- [ ] **Step 4: Run the suite and commit**

```bash
lua scripts/tests/run.lua
git add scripts/state/phase-model.lua scripts/tests/phase_model_spec.lua \
        scripts/probes/anim/verify_defender_lanes.lua
git commit -m "The defender gets a countdown, derived rather than measured

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

# Phase 5 — Bit 7 of the move record

**Deliverable:** a census of bit 7 across all sixteen characters and a verdict on whether it means "does not damage on its own", which would settle the hit-count question §22 and §23 left open.

**What is known:** bit 7 of `+0x08`/`+0x09` is set on **27 of 100** Morrigan records and **23 of 100** Demitri records, clustered in the high box ids where specials and supers live. Morrigan's 13-box super sums to **1552 permanent damage** if each record applied, which no super deals — and twelve of the thirteen carry `0x81/0x80` while only the last carries a plain `0x04/0x06`.

**The hypothesis is one fitted to two characters**, which is exactly the shape this repo has retracted before. It needs a move whose real damage is known independently.

### Task 5.1: Census bit 7 across all sixteen characters

**Files:**
- Modify: `tools/box_tables_from_rom.py` — add `--bit7`

**Interfaces:**
- Produces: `--bit7` printing, per character, the count of in-bounds records with bit 7 set and their box-id distribution.

- [ ] **Step 1: Add the flag**

```python
def bit7_report(want: int | None) -> int:
    """Census of bit 7 in +0x08/+0x09 across the in-bounds move records.

    IN-BOUNDS ONLY, and that is load-bearing: a survey of "936 records" was
    used to claim +0x0C/+0x0D/+0x19 are separable fields and then half-retracted
    when divergence climbed 6% -> 16% -> 32% with box id, which is exactly what
    reading past each table's end looks like. attack_extent() is the bound.
    """
    ext = all_extents()
    print(f"{'char':11s} {'recs':>5s} {'bit7':>5s} {'pct':>5s}  first..last box id with it")
    for cid in sorted(c for c in CHAR_NAMES if c < NUM_ENTRIES):
        if want is not None and cid != want:
            continue
        e = ext[cid]
        base, n = e["start"], e["extent"]
        raw = g.dump_data(base, base + n * 0x20)
        hits = []
        for slot in range(n):
            r = raw[slot * 0x20:(slot + 1) * 0x20]
            if len(r) < 0x20:
                break
            if (r[0x08] & 0x80) or (r[0x09] & 0x80):
                hits.append(slot)
        pct = (100.0 * len(hits) / n) if n else 0.0
        span = f"0x{hits[0]:02X}..0x{hits[-1]:02X}" if hits else "-"
        print(f"{CHAR_NAMES.get(cid, '?'):11s} {n:5d} {len(hits):5d} {pct:4.0f}%  {span}")
    return 0
```

Wire it beside `--phases`:

```python
    ap.add_argument("--bit7", action="store_true",
                    help="census of bit 7 in the move records' +0x08/+0x09, "
                         "which is NOT damage and is clustered where specials "
                         "and supers live")
```

and in `main()`, next to the `--phases` branch:

```python
    if a.bit7:
        return bit7_report(want)
```

- [ ] **Step 2: Run it**

```bash
python3 tools/box_tables_from_rom.py --bit7
```

Expected: sixteen rows. Morrigan ~27 and Demitri ~23 must reproduce, or the reader is wrong before any conclusion is drawn — those two are the anchor.

- [ ] **Step 3: Check the prediction the hypothesis makes**

If bit 7 means "continues the previous box / does not damage on its own", then **within a single multi-hit block, all but the last carrying box should have it set**. `_anim_windows` already returns the box ids per window. Cross-reference:

```bash
python3 tools/box_tables_from_rom.py --phases --char Morrigan | grep -E "0x1800E8|13 hits|,"
```

Expected on the hypothesis: Morrigan's 13-box block shows bit 7 on twelve of thirteen. A block where it is set on the *last* box refutes it.

- [ ] **Step 4: Record the census and the verdict — including "still open"**

Add to `docs/wakeup-decoded.md` §23's `[OPEN]` paragraph. If the census supports the hypothesis across sixteen characters, say so and say plainly that it is still **one hypothesis fitted to data, not a decoded meaning** — the confirming evidence remains a move whose real damage is known independently, and that has not been found.

- [ ] **Step 5: Verify tooling constraints**

```bash
python3 tools/deps.py --check      # stdlib-only must hold
python3 tools/doc_links.py
```

- [ ] **Step 6: Commit**

```bash
git add tools/box_tables_from_rom.py docs/wakeup-decoded.md
git commit -m "Census bit 7 across all sixteen, and say what it still does not prove

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

# Closing task: reconcile the docs

- [ ] **Step 1: Re-rank the leads in `docs/attack-phases-decoded.md` §8**

Strike what closed. For anything still open, the entry must name the *next concrete step*, not the topic.

- [ ] **Step 2: Run every gate**

```bash
lua scripts/tests/run.lua
python3 tools/box_tables_from_rom.py --check-phases
python3 tools/doc_links.py
python3 tools/deps.py --check
```

- [ ] **Step 3: Check `git status` before the final commit**

`scripts/training_settings.json` is modified by another session and must remain uncommitted. Stage files by name, not `git add -A`.

- [ ] **Step 4: Report the branch and ask before any push**

State the branch, its upstream, and what would ride along. Do not push without asking.

---

## Self-Review

**Spec coverage.** All five leads from `docs/attack-phases-decoded.md` §8 have tasks: lead 1 → Phase 1, lead 2 → Phase 3, lead 3 → Phase 4, lead 4 → Phase 2, lead 5 → Phase 5. Phases are ordered by what bounds the tool's honesty rather than by lead number — Phase 2 is early because it is self-contained and its absence means a whole role is unverified.

**Known gaps, stated rather than hidden:**

- **Phase 1 Task 1.2 may be the wrong fix.** It is written on a hypothesis that Task 1.1 might refute, and it says so at the top. Read 1.1's result before doing 1.2.
- **Phase 4 is the least likely to land.** Its deliverable is explicitly "or a recorded dead end", and Task 4.3 is conditional on 4.2 succeeding.
- **Phase 3 Task 3.3 branches on a value nobody has yet.** Both branches are written out because the executor may see only their own task.
- **The two hidden characters (Shadow, Oboro Bishamon) are out of scope**, as everywhere else in this repo. Every "whole cast" claim here means the fifteen selectable.

**Type consistency.** `AnimBlock.band` (Task 1.1) exists and is exported. `u.ran_out` is produced in Task 1.1 Step 3 and consumed in Task 1.2 Step 1. `Feed.observe` and `PhaseModel.lanes(s, read_byte)` (Phase 2) match the live signatures. `attack_extent` / `all_extents` / `CHAR_NAMES` / `NUM_ENTRIES` / `g.dump_data` (Phase 5) are all existing names in `tools/box_tables_from_rom.py`.
