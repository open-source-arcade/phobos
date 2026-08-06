--[[
  Do the phases add up to the whole? Settles the one-tick question.

  THE DISAGREEMENT. Every phase of the downed machine has an exact per-tick
  countdown, checked 343 ticks across fifteen characters with 0 wrong. But the
  model's PROJECTIONS -- what it claims is coming before a phase starts -- use
  the raw animation block length, and those are one short of the measured phase:
  Zabel's recovery blocks 15 and runs 16, Morrigan's get-up blocks 25 and runs
  26. The difference is the exit tick, already derived and already applied to
  the countdowns.

  Adding it to the projections breaks three specs pinned to a live end-to-end
  measurement (36 no-roll, 55 rolling, from verify_roll_timeline.lua). So either
  those totals are wrong, or the per-phase durations are, or the two measurements
  disagree about a boundary. Reasoning cannot separate those; one recording can.

  THE PRIME SUSPECT, and it is named in the other probe's own comments.
  verify_roll_timeline samples ONCE PER DRAWN FRAME:

      "the traces show occasional repeated values (a drawn frame that advanced
       no logic tick) -- which is why one slide read 23 and the other 24 for the
       same ROM constant"

  A frame-clock sample cannot see a tick the game computed but never drew, so it
  under-counts. That is exactly the size and direction of the discrepancy, and it
  is why its 55/56 split was written off as noise. This probe samples the TICK
  clock instead.

  WHAT IT MEASURES, both from ONE recording so no two runs have to be aligned:

    A  end to end -- ticks from entering the downed machine to actionable
    B  the sum of the LANDED_STATE phase run lengths over the same span
    C  what the model PROJECTS at the first downed tick

  A == B says the phases account for all of the time and nothing hides between
  them. C == A says the projection is already right; C == A - 1 says the exit
  tick belongs in the projection, and by how much.

  SETTLED, and not the way it was framed above. The frame-clock suspicion was
  WRONG: on the tick clock the same span reads 54 (rolling) and 27 (no roll)
  against the old probe's 55 and 36 -- a difference of one, the inclusive
  boundary, not the frameskip under-count that would have grown with speed. The
  three pinned specs are right and the per-phase durations are right.

  The defect was localised instead to the pre-slide PROJECTION, which claimed
  slide + recovery and measured 4 short. Fixed by walking the phases:

    morrigan roll    wait 1 + wait 1 + slide 24 + recovery 21 + trailing 1 = 48
    zabel roll       wait 1 + wait 1 + slide 20 + recovery 16 + trailing 1 = 39
    morrigan getup   wait 1 + getup 26 + trailing 1                       = 28

  A == B == C in all three. The get-up runs report C = nil at t0 and that is
  correct: the player has not chosen roll-or-not yet, so there is nothing
  honest to project. See docs/wakeup-decoded.md.

  ACTIONABLE IS REPORTED TWO WAYS, deliberately, because memory-map.lua and the
  ROM disagree about which signal means it -- the same choice verify_roll_timeline
  refused to make by reasoning:

    * Status 1 (+0x005) returning to 0 -- the published back-to-neutral state
    * the tick 0x02020400 lands, i.e. Status 2 (+0x006) == 0x04

  If they differ, that gap IS the boundary convention, and it is the answer.

    VSAV_ROLL_CHAR=morrigan VSAV_WAKEUP_MODE=roll lemalta test --alongside \
      --lua scripts/probes/wakeup/verify_actionable_total.lua \
      --log actionable_total-morrigan-roll.log --marker TOTAL_DONE --timeout 300

  `--log` MUST CARRY BOTH THE CHARACTER AND THE MODE, because `Dev.begin` builds
  it as `("actionable_total-%s-%s.log"):format(slug, mode)`. Until 2026-08-06
  `tools/probe_headers.py` could not compare a `("..."):format(...)` log against
  the header at all, so this line was never audited; it does agree, but change
  both env vars and the `--log` together or lemalta polls a file nothing writes.

  EXPECT: `SUMMARY: 11 passed, 0 failed` on a ROLL run, `10 passed, 0 failed` on
  a get-up run -- the get-up has one fewer because C is nil at t0 and the two
  projection checks are replaced by one "may withhold" check.

  The verdict lines to read, not the count:

    A end-to-end (tick clock) == B sum of phases == C model projection at t0

  All three equal, and the per-tick sweep reporting `0 wrong`, is the pass. The
  down-time branch must reach the same moment: `+0 tick(s)` convention gap.

  [MEASURED 2026-08-03] four runs, logs beside this file:

    char      mode    phases (LANDED_STATE x ticks)             A=B=C  per-tick
    morrigan  roll    0x1 -> 4x1 -> 6x24 -> 2x21 -> 0x1            48   45, 0 wrong
    zabel     roll    0x1 -> 4x1 -> 6x20 -> 2x16 -> 0x1            39   36, 0 wrong
    bulleta   roll    0x1 -> 2x1 -> 4x24 -> 6x5  -> 0x1            32   29, 0 wrong
    morrigan  getup   0x1 -> 2x26 -> 0x1                           28   26, 0 wrong
                                                    (getup: C = nil at t0)

  and the down-time branch, landing -> end of the downed machine, agreeing to
  the tick with `finish - landing` in every one: morrigan roll 54, zabel roll 45,
  bulleta roll 38, morrigan getup 35.

  FAIL LOOKS LIKE: `A != B`, which means a tick inside the machine belongs to no
  LANDED_STATE run and the recording has a hole -- that is a defect in the
  instrument, not a finding about the game. `C < A` is the projection short
  again, and the log prints by how much; `C > A` has never happened and would be
  the dangerous direction, because a projection that over-states tells a player
  they are free when they are not. A nonzero `down-time vs in-machine
  convention` means the panel's countdown jumps a tick as the player crosses out
  of the down time, for no reason they can see.

  THE PHASE TABLE ABOVE IS THE SAME DECOMPOSITION THE PROSE ABOVE STATES
  (`wait 1 + wait 1 + slide 24 + recovery 21 + trailing 1 = 48`), measured, not
  fitted. Note also that `landing -> end of downed machine = 54` for morrigan
  roll is NOT 55: verify_roll_timeline's 36/55/56 are frame-clock figures and
  its own header now retracts them. Quote the tick-clock numbers.

  FOUR STALE LOGS SIT BESIDE THIS FILE AND READ AS FAILURES. `actionable_total-
  morriganroll-.log`, `-morrigangetup-.log`, `-zabelroll-.log` and
  `-zabelgetup-.log` all carry a MALFORMED slug -- the character and mode ran
  together with a trailing hyphen -- from an older naming scheme that fed the
  whole string to the savestate resolver, which then looked for
  `vsavj_p1_morrigan roll.fs`. Every one of them reads
  `SUMMARY: 0 passed, 2 failed / PRECONDITIONS FAILED`, and they are dated the
  same day as the correct runs above. They are records of an ABORT at frame 0,
  not of a result. Judge only the four well-formed `<char>-<mode>` names.

  ITS EARLY-ABORT BRANCHES ARE BROKEN, AND THAT IS A CODE DEFECT, NOT A HEADER
  ONE. `[MEASURED 2026-08-06]` Four of this file's `if not X then ... end`
  guards -- the observable-rollout check, the ROM-decode check, the `t0` check
  and the `finish` check -- each contain a verbatim copy of the "EVERY TICK"
  block that belongs only at the end of the file. Those copies read `t0`,
  `finish` and `landing`, which at that point are undefined globals, so any run
  that trips a precondition raises `'for' initial value must be a number`
  instead of logging the named failure and exiting. `luac -p` passes; the file
  is syntactically fine and semantically wrong. It came in with commit 9d59e7a
  as a replace-all that matched five sites and should have matched one. Only the
  copy at the END of the file (after `local A/B/C`) is reachable in a healthy
  run, which is why every committed log looks clean. Fix by deleting the four
  duplicated blocks and restoring each guard to
  `Dev.check(...); Dev.finish(run); return`. Left alone here deliberately: this
  pass changes headers only.
]]
local Dev         = require 'scripts.dev.harness'
local MemoryMap   = require 'scripts.state.memory-map'
local Observers   = require 'scripts.state.observers'
local Recorder    = require 'scripts.dev.recorder'
local Scenario    = require 'scripts.dev.scenario'
local WakeupModel = require 'scripts.state.wakeup-model'

local mode = (os.getenv("VSAV_WAKEUP_MODE") or "roll"):lower()
local want = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "do the wakeup phases add up to the measured whole?",
  log = ("actionable_total-%s-%s.log"):format(slug, mode), marker = "TOTAL_DONE",
  savestate = want,
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs observable-rollout support"); -- EVERY TICK, not only the first.
--
-- Checking the projection at t0 alone leaves the branches BEHIND it unchecked,
-- and they are different code: the model answers from a different branch once
-- the slide is armed, and again once the recovery is running. A t0-only check
-- passed while both of those were short, which is exactly the shape of a check
-- that cannot fail where the bug is.
--
-- The oracle needs no model: at row i the machine has `finish - i` ticks left,
-- because `finish` is measured. So every exact claim has a right answer and it
-- is arithmetic on the recording.
local checked, wrong, withheld = 0, 0, 0
local firstBad = nil
for i = t0, finish - 1 do
  local row = rec.rows[i]
  if row.substate == 10 then
    local m = WakeupModel.lanes(row)
    local a = m.actionable
    if a and a.exact and a.frames then
      checked = checked + 1
      local truth = finish - i
      if a.frames ~= truth then
        wrong = wrong + 1
        if not firstBad then
          firstBad = ("row %d  LANDED_STATE %s  claimed %d, truth %d")
            :format(i, tostring(row.landed), a.frames, truth)
        end
      end
    else
      withheld = withheld + 1
    end
  end
end

log(("# per-tick: %d exact claim(s), %d wrong, %d withheld")
  :format(checked, wrong, withheld))
if firstBad then log("#   first disagreement: " .. firstBad) end

-- Withholding is allowed and is not what this measures -- rule 2 says a model
-- that cannot say should say nothing. What is NOT allowed is saying a number
-- and having it be the wrong number.
Dev.check(run, checked > 0,
  ("the model made exact claims to check (%d)"):format(checked))
Dev.check(run, wrong == 0,
  ("every exact countdown to actionable is right (%d wrong of %d)")
    :format(wrong, checked))

-- THE DOWN-TIME BRANCH, measured the same way.
--
-- Everything above covers MOVE_SUBSTATE 10. The model answers from a different
-- branch during substate 4 -- the down time, before the machine starts -- and
-- that branch is pinned by three specs to 36 (no roll) and 55 (rolling), taken
-- from verify_roll_timeline's FRAME-clock sampling.
--
-- On the tick clock the same span measures one less, and the doc calls that the
-- inclusive/exclusive boundary. That was a fine place to leave it while the two
-- branches were never compared; it is not now, because the in-machine branches
-- are measured against `finish - i` and answer in that unit. If this branch
-- answers in the other, the panel's countdown jumps by a tick as the player
-- crosses from the down time into the machine -- from one branch to the next,
-- for no reason the player can see.
--
-- ASSERTED, now that the gap turned out not to be a convention at all: the
-- branch was short by the same two ticks the mid-slide branch was short by --
-- the recovery's exit tick and the trailing tick -- and `finish - landing` is
-- an oracle from the recording, not from the model.
if landing then
  local m = WakeupModel.lanes(rec.rows[landing])
  local a = m.actionable
  local truth = finish - landing
  log(("# down-time branch at landing: claims %s, machine ends in %d")
    :format(a and a.frames and tostring(a.frames) or "nothing", truth))
  if a and a.frames then
    log(("# down-time vs in-machine convention: %+d tick(s)")
      :format(a.frames - truth))
  end
  Dev.check(run, a ~= nil and a.frames == truth,
    ("the down-time branch reaches the same moment (%s vs %d)")
      :format(a and tostring(a.frames) or "nothing", truth))
end

Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6
local APPROACH, HORIZON = 30, 160
local plan = {}
for i = 1, APPROACH do plan[i] = Scenario.row{ p2 = { dir = p2_toward } } end
for i = 1, HORIZON do
  local p1 = (mode == "roll" and i > 12)
             and { dir = p2_toward, lp = (i % 2 == 0) } or nil
  plan[APPROACH + i] = Scenario.row{
    p1 = p1, p2 = { dir = i < 4 and 2 or 5, hk = i < 4 },
  }
end

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.WAKEUP, name = slug }
rec:start()
local r = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()

Dev.check(run, r and r.restored, "the rollout restored the machine")

local defender = memory.readbyte(P1 + P.CHAR_ID)
local dec = WakeupModel.decoded_for(defender)
Dev.check(run, dec ~= nil, "the ROM decode covers this character")
if not dec then -- EVERY TICK, not only the first.
--
-- Checking the projection at t0 alone leaves the branches BEHIND it unchecked,
-- and they are different code: the model answers from a different branch once
-- the slide is armed, and again once the recovery is running. A t0-only check
-- passed while both of those were short, which is exactly the shape of a check
-- that cannot fail where the bug is.
--
-- The oracle needs no model: at row i the machine has `finish - i` ticks left,
-- because `finish` is measured. So every exact claim has a right answer and it
-- is arithmetic on the recording.
local checked, wrong, withheld = 0, 0, 0
local firstBad = nil
for i = t0, finish - 1 do
  local row = rec.rows[i]
  if row.substate == 10 then
    local m = WakeupModel.lanes(row)
    local a = m.actionable
    if a and a.exact and a.frames then
      checked = checked + 1
      local truth = finish - i
      if a.frames ~= truth then
        wrong = wrong + 1
        if not firstBad then
          firstBad = ("row %d  LANDED_STATE %s  claimed %d, truth %d")
            :format(i, tostring(row.landed), a.frames, truth)
        end
      end
    else
      withheld = withheld + 1
    end
  end
end

log(("# per-tick: %d exact claim(s), %d wrong, %d withheld")
  :format(checked, wrong, withheld))
if firstBad then log("#   first disagreement: " .. firstBad) end

-- Withholding is allowed and is not what this measures -- rule 2 says a model
-- that cannot say should say nothing. What is NOT allowed is saying a number
-- and having it be the wrong number.
Dev.check(run, checked > 0,
  ("the model made exact claims to check (%d)"):format(checked))
Dev.check(run, wrong == 0,
  ("every exact countdown to actionable is right (%d wrong of %d)")
    :format(wrong, checked))

-- THE DOWN-TIME BRANCH, measured the same way.
--
-- Everything above covers MOVE_SUBSTATE 10. The model answers from a different
-- branch during substate 4 -- the down time, before the machine starts -- and
-- that branch is pinned by three specs to 36 (no roll) and 55 (rolling), taken
-- from verify_roll_timeline's FRAME-clock sampling.
--
-- On the tick clock the same span measures one less, and the doc calls that the
-- inclusive/exclusive boundary. That was a fine place to leave it while the two
-- branches were never compared; it is not now, because the in-machine branches
-- are measured against `finish - i` and answer in that unit. If this branch
-- answers in the other, the panel's countdown jumps by a tick as the player
-- crosses from the down time into the machine -- from one branch to the next,
-- for no reason the player can see.
--
-- ASSERTED, now that the gap turned out not to be a convention at all: the
-- branch was short by the same two ticks the mid-slide branch was short by --
-- the recovery's exit tick and the trailing tick -- and `finish - landing` is
-- an oracle from the recording, not from the model.
if landing then
  local m = WakeupModel.lanes(rec.rows[landing])
  local a = m.actionable
  local truth = finish - landing
  log(("# down-time branch at landing: claims %s, machine ends in %d")
    :format(a and a.frames and tostring(a.frames) or "nothing", truth))
  if a and a.frames then
    log(("# down-time vs in-machine convention: %+d tick(s)")
      :format(a.frames - truth))
  end
  Dev.check(run, a ~= nil and a.frames == truth,
    ("the down-time branch reaches the same moment (%s vs %d)")
      :format(a and tostring(a.frames) or "nothing", truth))
end

Dev.finish(run); return end

-- Did the intended branch happen? A get-up run where P1 rolled anyway would
-- measure the wrong chain and look perfectly consistent doing it.
local saw_roll = false
for _, row in ipairs(rec.rows) do
  if (row.roll_dir or 0) ~= 0 then saw_roll = true end
end
Dev.check(run, (mode == "roll") == saw_roll,
  ("mode '%s' and ROLL_DIRECTION agree (rolled = %s)"):format(mode, tostring(saw_roll)))

-- The span: entering the downed machine, through to actionable.
local t0 = nil
for i, row in ipairs(rec.rows) do
  if row.substate == 10 then t0 = i; break end
end
Dev.check(run, t0 ~= nil, "P1 entered the downed/get-up machine")
if not t0 then -- EVERY TICK, not only the first.
--
-- Checking the projection at t0 alone leaves the branches BEHIND it unchecked,
-- and they are different code: the model answers from a different branch once
-- the slide is armed, and again once the recovery is running. A t0-only check
-- passed while both of those were short, which is exactly the shape of a check
-- that cannot fail where the bug is.
--
-- The oracle needs no model: at row i the machine has `finish - i` ticks left,
-- because `finish` is measured. So every exact claim has a right answer and it
-- is arithmetic on the recording.
local checked, wrong, withheld = 0, 0, 0
local firstBad = nil
for i = t0, finish - 1 do
  local row = rec.rows[i]
  if row.substate == 10 then
    local m = WakeupModel.lanes(row)
    local a = m.actionable
    if a and a.exact and a.frames then
      checked = checked + 1
      local truth = finish - i
      if a.frames ~= truth then
        wrong = wrong + 1
        if not firstBad then
          firstBad = ("row %d  LANDED_STATE %s  claimed %d, truth %d")
            :format(i, tostring(row.landed), a.frames, truth)
        end
      end
    else
      withheld = withheld + 1
    end
  end
end

log(("# per-tick: %d exact claim(s), %d wrong, %d withheld")
  :format(checked, wrong, withheld))
if firstBad then log("#   first disagreement: " .. firstBad) end

-- Withholding is allowed and is not what this measures -- rule 2 says a model
-- that cannot say should say nothing. What is NOT allowed is saying a number
-- and having it be the wrong number.
Dev.check(run, checked > 0,
  ("the model made exact claims to check (%d)"):format(checked))
Dev.check(run, wrong == 0,
  ("every exact countdown to actionable is right (%d wrong of %d)")
    :format(wrong, checked))

-- THE DOWN-TIME BRANCH, measured the same way.
--
-- Everything above covers MOVE_SUBSTATE 10. The model answers from a different
-- branch during substate 4 -- the down time, before the machine starts -- and
-- that branch is pinned by three specs to 36 (no roll) and 55 (rolling), taken
-- from verify_roll_timeline's FRAME-clock sampling.
--
-- On the tick clock the same span measures one less, and the doc calls that the
-- inclusive/exclusive boundary. That was a fine place to leave it while the two
-- branches were never compared; it is not now, because the in-machine branches
-- are measured against `finish - i` and answer in that unit. If this branch
-- answers in the other, the panel's countdown jumps by a tick as the player
-- crosses from the down time into the machine -- from one branch to the next,
-- for no reason the player can see.
--
-- ASSERTED, now that the gap turned out not to be a convention at all: the
-- branch was short by the same two ticks the mid-slide branch was short by --
-- the recovery's exit tick and the trailing tick -- and `finish - landing` is
-- an oracle from the recording, not from the model.
if landing then
  local m = WakeupModel.lanes(rec.rows[landing])
  local a = m.actionable
  local truth = finish - landing
  log(("# down-time branch at landing: claims %s, machine ends in %d")
    :format(a and a.frames and tostring(a.frames) or "nothing", truth))
  if a and a.frames then
    log(("# down-time vs in-machine convention: %+d tick(s)")
      :format(a.frames - truth))
  end
  Dev.check(run, a ~= nil and a.frames == truth,
    ("the down-time branch reaches the same moment (%s vs %d)")
      :format(a and tostring(a.frames) or "nothing", truth))
end

Dev.finish(run); return end

-- WHERE THE WAIT ENDS: the tick MOVE_SUBSTATE leaves 10.
--
-- The two dword sentinels were the obvious choice and are not available here --
-- 0x02020400 puts its 0x04 at +0x006, which the observer set does not capture
-- (it records +0x004 and +0x005 as st1/st2, and +0x007 as `landed`). Rather
-- than widen the recording for a byte whose MEANING is itself unsettled
-- (memory-map.lua and the ROM disagree about which sentinel means actionable),
-- use the boundary that is not in dispute: the downed machine is finished when
-- the game stops dispatching to it.
--
-- That is also the boundary the model is claiming about -- its actionable
-- figure at the first downed tick covers the phases of THIS machine -- so
-- measuring the machine's own length compares like with like.
local finish = nil
for i = t0 + 1, #rec.rows do
  if rec.rows[i].substate ~= 10 then finish = i; break end
end
Dev.check(run, finish ~= nil, "the downed machine ended within the recording")
if not finish then -- EVERY TICK, not only the first.
--
-- Checking the projection at t0 alone leaves the branches BEHIND it unchecked,
-- and they are different code: the model answers from a different branch once
-- the slide is armed, and again once the recovery is running. A t0-only check
-- passed while both of those were short, which is exactly the shape of a check
-- that cannot fail where the bug is.
--
-- The oracle needs no model: at row i the machine has `finish - i` ticks left,
-- because `finish` is measured. So every exact claim has a right answer and it
-- is arithmetic on the recording.
local checked, wrong, withheld = 0, 0, 0
local firstBad = nil
for i = t0, finish - 1 do
  local row = rec.rows[i]
  if row.substate == 10 then
    local m = WakeupModel.lanes(row)
    local a = m.actionable
    if a and a.exact and a.frames then
      checked = checked + 1
      local truth = finish - i
      if a.frames ~= truth then
        wrong = wrong + 1
        if not firstBad then
          firstBad = ("row %d  LANDED_STATE %s  claimed %d, truth %d")
            :format(i, tostring(row.landed), a.frames, truth)
        end
      end
    else
      withheld = withheld + 1
    end
  end
end

log(("# per-tick: %d exact claim(s), %d wrong, %d withheld")
  :format(checked, wrong, withheld))
if firstBad then log("#   first disagreement: " .. firstBad) end

-- Withholding is allowed and is not what this measures -- rule 2 says a model
-- that cannot say should say nothing. What is NOT allowed is saying a number
-- and having it be the wrong number.
Dev.check(run, checked > 0,
  ("the model made exact claims to check (%d)"):format(checked))
Dev.check(run, wrong == 0,
  ("every exact countdown to actionable is right (%d wrong of %d)")
    :format(wrong, checked))

-- THE DOWN-TIME BRANCH, measured the same way.
--
-- Everything above covers MOVE_SUBSTATE 10. The model answers from a different
-- branch during substate 4 -- the down time, before the machine starts -- and
-- that branch is pinned by three specs to 36 (no roll) and 55 (rolling), taken
-- from verify_roll_timeline's FRAME-clock sampling.
--
-- On the tick clock the same span measures one less, and the doc calls that the
-- inclusive/exclusive boundary. That was a fine place to leave it while the two
-- branches were never compared; it is not now, because the in-machine branches
-- are measured against `finish - i` and answer in that unit. If this branch
-- answers in the other, the panel's countdown jumps by a tick as the player
-- crosses from the down time into the machine -- from one branch to the next,
-- for no reason the player can see.
--
-- ASSERTED, now that the gap turned out not to be a convention at all: the
-- branch was short by the same two ticks the mid-slide branch was short by --
-- the recovery's exit tick and the trailing tick -- and `finish - landing` is
-- an oracle from the recording, not from the model.
if landing then
  local m = WakeupModel.lanes(rec.rows[landing])
  local a = m.actionable
  local truth = finish - landing
  log(("# down-time branch at landing: claims %s, machine ends in %d")
    :format(a and a.frames and tostring(a.frames) or "nothing", truth))
  if a and a.frames then
    log(("# down-time vs in-machine convention: %+d tick(s)")
      :format(a.frames - truth))
  end
  Dev.check(run, a ~= nil and a.frames == truth,
    ("the down-time branch reaches the same moment (%s vs %d)")
      :format(a and tostring(a.frames) or "nothing", truth))
end

Dev.finish(run); return end
log(("#   downed machine ends at row %d (substate %s)")
  :format(finish, tostring(rec.rows[finish].substate)))

-- B: the phases summed over the same span. Equal to A unless a tick inside the
-- machine belongs to no LANDED_STATE run, which would mean the recording has a
-- hole -- worth asserting rather than assuming.
local runs, prev = {}, nil
for i = t0, finish - 1 do
  local row = rec.rows[i]
  if row.substate == 10 then
    local st = row.landed or 0
    if prev and prev.state == st and prev.last == i - 1 then
      prev.last = i
    else
      runs[#runs + 1] = { state = st, first = i, last = i }
      prev = runs[#runs]
    end
  end
end

local phase_sum = 0
log("# phases over that span:")
for _, r0 in ipairs(runs) do
  local n = r0.last - r0.first + 1
  phase_sum = phase_sum + n
  log(("#   LANDED_STATE %-2d  %d tick(s)"):format(r0.state, n))
end

-- THE CONTROL: the same span the OLD probe measured, on the tick clock.
--
-- verify_roll_timeline reported landing -> actionable as 36 (no roll) and 55
-- (rolling), and those numbers are what three specs pin. It sampled once per
-- DRAWN FRAME, which cannot see a tick the game computed but never presented,
-- so it can only under-count. Measuring the same span here says whether those
-- totals are the game or the instrument -- and that decides whether the model
-- or the spec is the thing to change.
--
-- Landing = the first grounded tick of the knockdown machine: substate 4 with
-- AIR_STATE back to 0.
-- The LAST airborne tick before the downed machine, plus one. Not the first
-- grounded one: the launch and the bounce are two arcs separated by about seven
-- GROUNDED ticks, so a first-match search lands in that gap and over-counts the
-- wait by the whole bounce. (docs/wakeup-decoded.md, the airborne decomposition:
-- 12 freeze + 33 flight, then ground contact, then an 11-tick bounce.)
local landing = nil
for i = t0 - 1, 1, -1 do
  if (rec.rows[i].air or 0) ~= 0 then landing = i + 1; break end
end
if landing then
  log(("# landing (substate 4, grounded) at row %d"):format(landing))
  log(("# landing -> end of downed machine = %d tick(s)  [old frame-clock probe: 36 no-roll / 55 rolling]")
    :format(finish - landing))
else
  log("# no grounded knockdown tick found before the downed machine")
end

local A = finish - t0
local B = phase_sum
local C = (function()
  local m = WakeupModel.lanes(rec.rows[t0])
  return m.actionable and m.actionable.frames or nil
end)()

log(("# A end-to-end (tick clock) = %d"):format(A))
log(("# B sum of phases           = %d"):format(B))
log(("# C model projection at t0  = %s"):format(tostring(C)))

-- THE THREE ANSWERS THIS RUN CAN GIVE.
--
-- A == B  nothing hides between the phases: every tick of the wait belongs to
--         a LANDED_STATE run, so the per-phase durations ARE the decomposition.
-- C == A  the projection is already correct and the exit tick does not belong.
-- C < A   the projection is short by exactly that much.
Dev.check(run, A == B,
  ("the phases account for the whole wait (A %d == B %d)"):format(A, B))

if C then
  log(("# projection is short by %d tick(s)"):format(A - C))

  -- WHICH DIRECTION IS SAFE. A projection that OVER-states leaves the player
  -- waiting; one that UNDER-states tells them they are free when they are not,
  -- and gets them counter-hit. The under-statement is a known, measured
  -- shortfall (see wakeup-decoded.md); over-stating would be new and worse.
  Dev.check(run, C <= A,
    ("the projection never over-states (C %d <= A %d)"):format(C, A))

  -- AND IT IS NOT SHORT EITHER. This was a logged-but-unasserted shortfall of 4
  -- while the pre-slide projection claimed only slide + recovery. It now walks
  -- the phases instead -- the one-tick waits ahead, the slide, the recovery
  -- PHASE (block plus exit tick) and the trailing tick -- and each of those
  -- four terms is visible in the per-phase dump above rather than being a
  -- number tuned until the total landed.
  --
  -- Asserted equal, in both directions, because "never over-states" alone
  -- passes for a projection that says 1.
  Dev.check(run, C == A,
    ("the projection IS the machine (C %d == A %d)"):format(C, A))
else
  -- A NIL PROJECTION IS A RESULT, so it gets an assertion rather than a skipped
  -- block. Every check above this point still passes when C is nil, which means
  -- a get-up run reported "all passed" while verifying no projection at all --
  -- and so would a roll run whose model silently stopped answering.
  --
  -- Withholding is CORRECT here and only here: at the first downed tick the
  -- player has not chosen roll-or-not, and the two chains differ by more than
  -- twenty ticks, so there is no honest figure to give. Rule 2.
  log("# C is nil -- the model declined to project at the first downed tick")
  Dev.check(run, mode ~= "roll",
    ("a '%s' run may withhold at t0; a roll run may not"):format(mode))
end

-- EVERY TICK, not only the first.
--
-- Checking the projection at t0 alone leaves the branches BEHIND it unchecked,
-- and they are different code: the model answers from a different branch once
-- the slide is armed, and again once the recovery is running. A t0-only check
-- passed while both of those were short, which is exactly the shape of a check
-- that cannot fail where the bug is.
--
-- The oracle needs no model: at row i the machine has `finish - i` ticks left,
-- because `finish` is measured. So every exact claim has a right answer and it
-- is arithmetic on the recording.
local checked, wrong, withheld = 0, 0, 0
local firstBad = nil
for i = t0, finish - 1 do
  local row = rec.rows[i]
  if row.substate == 10 then
    local m = WakeupModel.lanes(row)
    local a = m.actionable
    if a and a.exact and a.frames then
      checked = checked + 1
      local truth = finish - i
      if a.frames ~= truth then
        wrong = wrong + 1
        if not firstBad then
          firstBad = ("row %d  LANDED_STATE %s  claimed %d, truth %d")
            :format(i, tostring(row.landed), a.frames, truth)
        end
      end
    else
      withheld = withheld + 1
    end
  end
end

log(("# per-tick: %d exact claim(s), %d wrong, %d withheld")
  :format(checked, wrong, withheld))
if firstBad then log("#   first disagreement: " .. firstBad) end

-- Withholding is allowed and is not what this measures -- rule 2 says a model
-- that cannot say should say nothing. What is NOT allowed is saying a number
-- and having it be the wrong number.
Dev.check(run, checked > 0,
  ("the model made exact claims to check (%d)"):format(checked))
Dev.check(run, wrong == 0,
  ("every exact countdown to actionable is right (%d wrong of %d)")
    :format(wrong, checked))

-- THE DOWN-TIME BRANCH, measured the same way.
--
-- Everything above covers MOVE_SUBSTATE 10. The model answers from a different
-- branch during substate 4 -- the down time, before the machine starts -- and
-- that branch is pinned by three specs to 36 (no roll) and 55 (rolling), taken
-- from verify_roll_timeline's FRAME-clock sampling.
--
-- On the tick clock the same span measures one less, and the doc calls that the
-- inclusive/exclusive boundary. That was a fine place to leave it while the two
-- branches were never compared; it is not now, because the in-machine branches
-- are measured against `finish - i` and answer in that unit. If this branch
-- answers in the other, the panel's countdown jumps by a tick as the player
-- crosses from the down time into the machine -- from one branch to the next,
-- for no reason the player can see.
--
-- ASSERTED, now that the gap turned out not to be a convention at all: the
-- branch was short by the same two ticks the mid-slide branch was short by --
-- the recovery's exit tick and the trailing tick -- and `finish - landing` is
-- an oracle from the recording, not from the model.
if landing then
  local m = WakeupModel.lanes(rec.rows[landing])
  local a = m.actionable
  local truth = finish - landing
  log(("# down-time branch at landing: claims %s, machine ends in %d")
    :format(a and a.frames and tostring(a.frames) or "nothing", truth))
  if a and a.frames then
    log(("# down-time vs in-machine convention: %+d tick(s)")
      :format(a.frames - truth))
  end
  Dev.check(run, a ~= nil and a.frames == truth,
    ("the down-time branch reaches the same moment (%s vs %d)")
      :format(a and tostring(a.frames) or "nothing", truth))
end

Dev.finish(run)
