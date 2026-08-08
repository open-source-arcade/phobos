--[[
  A TAKE, LIVE: does one action record the inputs AND the frame data, and is the
  join between them the FRAME NUMBER rather than a ring index?

  This settles the `[OPEN]` in docs/panel-cannibalisation.md §4.2. The deleted
  VSAV Timeline panel's Puppet control latched `s_takeRingBase =
  VsavTimelineRecordCount()` on the recording edge and joined "macro row r =
  ring index base + r". That rule stopped being true on 2026-08-02 (fbneo-rr
  5b72e0994 put the recorder on the game's own tick clock) and nobody noticed,
  because EVERY HARNESS PINS game_speed 0 -- the one setting where a frame is
  exactly one logic tick and the two rules coincide.

  So this probe deliberately runs the SAME take twice, in two regimes:

    phase A   game_speed 0   one tick per frame     -> the two rules AGREE
    phase B   game_speed 8   one or two per frame   -> the index rule BREAKS

  Phase A is not a warm-up. It is the demonstration that the discredited rule
  passes cleanly in the regime it was always tested in, which is the whole
  reason it survived five days. A probe that only ran phase B would prove the
  rule wrong without explaining why nobody caught it.

  ---------------------------------------------------------------------------
  RUN IT

      mkdir -p /home/nbee/dev/anita/phobos/scripts/probes/macro/logs

      lemalta test --alongside --lua \
        /home/nbee/dev/anita/phobos/scripts/probes/macro/verify_macro_take.lua \
        --log macro_take.log --marker MACRO_TAKE_DONE --timeout 240

  The `mkdir` is a PREREQUISITE, not tidying: vsav.recordsave() writes the
  RELATIVE path logs/vsav-timeline-lastrun.bin, resolved against the process
  working directory, which during a Lua callback is this script's own directory
  because FBNeo chdir()s there. Without it the save leg fails with no other
  symptom, and `logs/` is gitignored so it never survives a clone.

  Output lands in scripts/probes/macro/macro_take.log.

  ---------------------------------------------------------------------------
  WHAT A PASS LOOKS LIKE -- specific enough that a wrong result is recognisable

      SUMMARY: 35 passed, 0 failed

  35 = 26 assertion sites, 9 of which (common_checks) run once per phase. A
  SMALLER number is not a partial pass -- the probe returns early on a failed
  precondition, an arm that never landed, or a failed save, so a short SUMMARY
  names the leg that stopped it.

  and, more to the point, these lines:

      # A/speed0: armed after N frames (2..4 expected, NOT a constant)
      # A/speed0: 60 rows: 60 covered, 0 empty, 0 with >1 sample (max 1); ...
      # A/speed0: the index rule agreed on 60 of 60 rows -- CORRECT at speed 0
      # B/speed8: 60 rows: 60 covered, 0 empty, ~20 with >1 sample (max 2); ...
      # B/speed8: the index rule disagreed on M of 60 rows, first at row R:
        index names frame F, the frame join names F'
      # both phases agree on a stamp shift of 0

  The number that carries the finding is `M > 0` in phase B beside `0` in phase
  A. `max 2` in B and `max 1` in A is the mechanism: two logic ticks inside one
  emulated frame both stamp the same SpecConfirmedFrame
  (`vsav_timeline_record.cpp:556-557`), so the ring gains two samples where the
  macro gains one row.

  TWO NUMBERS PREDICTED IN ADVANCE, so phase B is judged rather than described:

  - `[ROM]` **`max 2` is a bound, not a range someone hedged.** Speed 8's skip
    pattern is `0x22222222` (frameskip.lua, ROM 0x8E6C+4*8) -- bits 1,5,9,…,
    never two in a row. No pattern in the table of 16 has adjacent bits, so no
    emulated frame at any speed carries three logic ticks. `max 3` would mean
    the pattern table is wrong, not that the join is.
  - `[ROM]` **~80 samples over 60 rows, ~20 of them doubled.** 8 of 32 bits set
    is a quarter of ticks skipped, so 60 drawn frames carry 60/0.75 = 80 ticks.
    `inside` well under 70 means the regime barely engaged even if the gate
    passed; well over 90 means something other than frameskip added samples.

  A WRONG RESULT, and what each means:

    `phase B: the turbo regime engaged` FAILS -- 0xFF8116 did not take, or the
      game rewrote it. EVERYTHING BELOW IT IN PHASE B IS THEN VACUOUS: the index
      rule cannot be refuted in a regime where it is true. Read the run as "not
      tested", never as "the rule is fine".
    `the index rule DISAGREES above speed 0` FAILS while the regime check
      passed -- the real finding would be that the ring and the macro stay in
      lockstep at speed 8, which contradicts frameskip.lua's measured 64 frames
      -> 85 ticks. Re-run before believing it.
    `the two clocks advanced together` FAILS -- macro.frame() (nCurrentFrame)
      and emu.frame_confirmed() (SpecConfirmedFrame) parted company mid-take.
      That is run-ahead or a rollback re-advance, and it is a REAL finding: the
      break list names the frames. It does not invalidate the frame join, it
      bounds it.
    `every row has at least one sample` FAILS with a non-zero `empty` list --
      the recorder dropped ticks, or the take outran the ring (18000 samples).
    `the take recorded actual inputs` FAILS -- joypad.set pressed nothing and
      the whole run is vacuous, which is what a probe with a wrong key name
      looks like. This is the check that catches it.
    A TIMEOUT IS NOT A RESULT. The emulator has an intermittent spin; only a
      PASS is trustworthy. Re-run.

  ---------------------------------------------------------------------------
  WHY THIS PROBE UNPINS THE SPEED, WHICH NO OTHER ONE DOES

  `normal_speed = false` on Dev.begin. The pin is normally right and this is the
  one measurement it would destroy -- the harness's own comment says a rate
  counted under an unknown frameskip regime is meaningless, and here the regime
  IS the independent variable. Both phases therefore set 0xFF8116 explicitly and
  the log says which regime produced each number, and the byte is put back at
  the end so the next run is not silently in turbo.

  [OPEN] NOT YET RUN. Written 2026-08-08; the user had a training instance open
  and live runs were forbidden for the session. Every number quoted above as
  "expected" comes from source (fbneo-rr run.cpp:407, vsav_timeline_record.cpp
  :556-557) or from scripts/state/frameskip.lua's already-measured tick rates --
  none of it from this probe, which has produced nothing yet.
]]

local Dev       = require 'scripts.dev.harness'
local Puppet    = require 'scripts.dev.puppet'
local MacroTake = require 'scripts.state.macro-take'
local Frameskip = require 'scripts.state.frameskip'

local run = Dev.begin{
  title = "a take: one action records inputs and frame data, joined on the frame number",
  log = "macro_take.log", marker = "MACRO_TAKE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true, inputs = true },
  -- The regime is the independent variable here; see the header.
  normal_speed = false,
}
if not run then return end
local log, keys = run.log, run.keys

-- ------------------------------------------------------------- capability
local ok_cap, why = Puppet.available()
Dev.check(run, ok_cap, "the macro and recorder bindings exist"
  .. (ok_cap and "" or " -- " .. tostring(why)))
if not ok_cap then Dev.finish(run); return end

-- A probe that presses nothing runs to completion, passes its controls and
-- reports a take that recorded neutral for sixty frames. Resolve the key ONCE
-- and fail here rather than there.
Dev.check(run, type(keys) == "table" and type(keys.lp) == "string",
  ("a P1 punch key resolved (%s) -- without it the take records neutral and "
   .. "every join below is vacuous"):format(tostring(keys and keys.lp)))
if not (keys and keys.lp) then Dev.finish(run); return end

local SPEED_ADDR = Frameskip.SPEED_ADDR
local prior_speed = memory.readbyte(SPEED_ADDR)
log(("# game_speed on entry: %d (restored at the end)"):format(prior_speed))

local FRAMES = 60

--[[ One phase: set the regime, arm a take, drive an input through it, and
  report the join. Returns a table of everything the assertions need, so the
  two phases are compared rather than each being judged alone.

  THE INPUT PATTERN is 4 frames on, 6 off, repeating. Not held: a held button
  records one held row after another and `macro.drives` would still go true, so
  a held press is a WEAKER non-vacuity witness than an alternating one, which
  also proves the rows track the frame they were pressed on.
]]
local function phase(tag, speed)
  memory.writebyte(SPEED_ADDR, speed)
  -- Let the regime take hold before arming; the skip decision is made per tick
  -- off a counter, so a single frame is not enough to see its cadence.
  for _ = 1, 8 do emu.frameadvance() end
  local seen = memory.readbyte(SPEED_ADDR)
  log(("# %s: game_speed byte reads %d after writing %d"):format(tag, seen, speed))

  local ring_before = vsav.recordcount()
  local take, arm_err = Puppet.arm(FRAMES)
  if not take then
    log(("# %s: arm refused: %s"):format(tag, tostring(arm_err)))
    return nil
  end
  log(("# %s: armed at confirmed frame %d, ring held %d")
    :format(tag, take.armed_at, ring_before))

  local budget, n, pressed = FRAMES + MacroTake.ARM_TIMEOUT_FRAMES + 60, 0, 0
  while n < budget do
    n = n + 1
    local press = (take.state == "recording") and ((n % 10) < 4)
    if press then pressed = pressed + 1 end
    pcall(joypad.set, press and { [keys.lp] = true } or {})
    emu.frameadvance()
    Puppet.poll(take)
    -- Re-freezes the round timer only; the speed pin is off for this run, so
    -- this cannot undo the regime being measured.
    Dev.hold(run)
    if take.state == "done" or take.state == "failed" then break end
  end
  Puppet.hold_ring()

  -- READ THE REGIME AGAIN, AFTER THE TAKE. The game rewrites 0xFF8116 on round
  -- start and menu transitions, so the value that matters is the one that was
  -- in force at the END -- a byte checked only before the take could have been
  -- overwritten on frame two and nothing would say so.
  local seen_after = memory.readbyte(SPEED_ADDR)
  if seen_after ~= seen then
    log(("# %s: WARNING game_speed moved during the take: %d -> %d")
      :format(tag, seen, seen_after))
  end

  local samples = Puppet.samples("ring")
  local shift, rep, zero = MacroTake.best_shift(take, samples)
  local idx = MacroTake.index_join_disagrees(take, samples, shift)
  local breaks = MacroTake.offset_breaks(take)

  -- Rows that actually carry a press. macro.get_row is 0-BASED.
  local rows_with_input = 0
  for r = 0, (MacroTake.row_count(take) or 0) - 1 do
    local row = macro.get_row(r)
    if row and row.p1 and row.p1.buttons then
      for _, b in ipairs(row.p1.buttons) do
        if b then rows_with_input = rows_with_input + 1; break end
      end
    end
  end

  log(("# %s: state=%s latency=%s rows=%s frames polled=%d, pressed on %d")
    :format(tag, take.state, tostring(take.latency), tostring(take.rows), n, pressed))
  log(("# %s: %s"):format(tag, MacroTake.describe_join(rep)))
  log(("# %s: stamp shift %+d (coverage %d at that shift, %d at 0)")
    :format(tag, shift, rep.covered, zero.covered))
  log(("# %s: the index rule %s on %d of %d rows%s"):format(tag,
    idx.disagreements == 0 and "agreed" or "DISAGREED",
    idx.disagreements == 0 and idx.checked or idx.disagreements, idx.checked,
    idx.first and (", first at row %d: index names frame %s, the frame join names %s")
      :format(idx.first.row, tostring(idx.first.index_frame), tostring(idx.first.frame_join))
      or ""))
  log(("# %s: %d rows carry a press; macro.drives P1=%s P2=%s")
    :format(tag, rows_with_input, tostring(macro.drives(0)), tostring(macro.drives(1))))
  log(("# %s: %s"):format(tag, Puppet.describe()))

  return {
    tag = tag, take = take, samples = samples, rep = rep, zero = zero,
    shift = shift, idx = idx, breaks = breaks, polled = n,
    rows_with_input = rows_with_input, speed_seen = seen_after,
  }
end

-- Assertions common to both phases. Kept together so the two regimes are held
-- to the SAME standard and a difference between them is attributable to the
-- regime rather than to a laxer check.
local function common_checks(p)
  local t, rep = p.take, p.rep
  local rows = MacroTake.row_count(t) or 0
  Dev.check(run, t.state == "done",
    ("%s: the take completed (state %s%s)"):format(p.tag, t.state,
      t.reason and (": " .. t.reason) or ""))
  Dev.check(run, t.latency ~= nil and t.latency >= 1 and t.latency <= 12,
    ("%s: the deferred arm landed in a plausible %s frames -- 2 to 4 measured "
     .. "on the panel, and it is NOT a constant"):format(p.tag, tostring(t.latency)))
  Dev.check(run, rows == FRAMES,
    ("%s: the engine recorded the %d rows it was armed for, got %d")
      :format(p.tag, FRAMES, rows))

  -- NON-VACUITY. A take that recorded nothing satisfies "the rows match the
  -- samples" by saying nothing, and that is exactly what a wrong key name
  -- produces: a clean run reporting zero of everything.
  Dev.check(run, p.rows_with_input >= 10,
    ("%s: the take recorded ACTUAL INPUTS -- %d of %d rows carry a press")
      :format(p.tag, p.rows_with_input, rows))
  Dev.check(run, macro.drives(0) == true,
    ("%s: the take claims P1, derived from what was touched"):format(p.tag))
  Dev.check(run, rep.inside > 0,
    ("%s: the recorder captured something inside the take -- %d samples")
      :format(p.tag, rep.inside))

  Dev.check(run, #p.breaks == 0,
    ("%s: the macro clock and the confirmed-frame clock advanced together "
     .. "(%d break%s)%s"):format(p.tag, #p.breaks, #p.breaks == 1 and "" or "s",
      p.breaks[1] and (" -- first at confirmed frame %d, offset %d not %d")
        :format(p.breaks[1].cframe, p.breaks[1].offset, p.breaks[1].expected) or ""))
  Dev.check(run, math.abs(p.shift) <= 1,
    ("%s: the two stamps sit within one frame of each other (shift %+d) -- a "
     .. "larger one is not a stamping difference, it is a wrong base")
      :format(p.tag, p.shift))
  Dev.check(run, rep.covered == rows,
    ("%s: EVERY row has at least one sample under the frame join -- %d of %d, "
     .. "empty: %s"):format(p.tag, rep.covered, rows,
      #rep.empty == 0 and "none" or table.concat(rep.empty, ",", 1,
        math.min(8, #rep.empty))))
end

-- ============================================================= phase A: speed 0
log("# ---- phase A: game_speed 0, one logic tick per emulated frame ----")
local A = phase("A/speed0", 0)
Dev.check(run, A ~= nil, "A/speed0: the take armed at all")
if not A then
  memory.writebyte(SPEED_ADDR, prior_speed); Dev.finish(run); return
end
common_checks(A)

Dev.check(run, A.rep.max_per_row == 1 and A.rep.multi == 0,
  ("A/speed0: exactly one sample per row (max %d, %d doubled) -- this is the "
   .. "regime where a frame IS a tick"):format(A.rep.max_per_row, A.rep.multi))
Dev.check(run, A.idx.checked == MacroTake.row_count(A.take),
  ("A/speed0: the index rule was evaluated on all %d rows, not skipped")
    :format(A.idx.checked))
-- NOT A FAILURE. The discredited rule is genuinely correct here, and asserting
-- otherwise would be asserting a bug into existence.
Dev.check(run, A.idx.disagreements == 0,
  "A/speed0: the index rule AGREES here, which is correct and is why it "
  .. "survived five days of testing")

-- ============================================================= phase B: speed 8
log("# ---- phase B: game_speed 8, one or two logic ticks per emulated frame ----")
local B = phase("B/speed8", 8)
Dev.check(run, B ~= nil, "B/speed8: the take armed at all")
if not B then
  memory.writebyte(SPEED_ADDR, prior_speed); Dev.finish(run); return
end
common_checks(B)

-- THE GATE. Everything after this is void if the regime did not engage: the
-- index rule cannot be refuted in a regime where it is true, and a run that
-- silently stayed at speed 0 would report a clean pass for a rule that is
-- broken. frameskip.lua measured 64 frames -> 85 ticks at speed 8.
local engaged = B.rep.inside > B.rep.rows and B.rep.multi > 0
Dev.check(run, B.speed_seen % 16 == 8,
  ("B/speed8: 0xFF8116 still reads %d -- the game rewrites this byte on round "
   .. "start"):format(B.speed_seen))
Dev.check(run, engaged,
  ("B/speed8: THE TURBO REGIME ENGAGED -- %d samples over %d rows, %d rows "
   .. "doubled. If this fails every check below it is VACUOUS, not passing")
    :format(B.rep.inside, B.rep.rows, B.rep.multi))
-- `[ROM]` A BOUND, not a hedge: no pattern in frameskip.lua's table of 16 has
-- two adjacent bits, so no emulated frame at any speed carries three ticks. A
-- max of 3 indicts the pattern table, not this join.
Dev.check(run, B.rep.max_per_row == 2,
  ("B/speed8: a row owns at most TWO samples (max %d) -- two ticks inside one "
   .. "frame both stamp the same confirmed frame, and 0x22222222 has no "
   .. "adjacent skip bits"):format(B.rep.max_per_row))

-- THE FINDING.
Dev.check(run, (not engaged) or B.idx.disagreements > 0,
  ("B/speed8: the index rule DISAGREES above speed 0 -- %d of %d rows%s")
    :format(B.idx.disagreements, B.idx.checked,
      B.idx.first and (", first at row %d where it names frame %s instead of %s")
        :format(B.idx.first.row, tostring(B.idx.first.index_frame),
                tostring(B.idx.first.frame_join)) or ""))
Dev.check(run, B.idx.base_index ~= nil,
  "B/speed8: the index rule was given row 0's OWN index -- the most favourable "
  .. "base there is, so a disagreement cannot be written off as an off-by-one")

-- The shift is a fact about where each clock is read, not about the regime. If
-- it moved between phases, the base derivation is regime-dependent and the join
-- would need a different correction at every speed -- which would be a defect.
Dev.check(run, A.shift == B.shift,
  ("both phases agree on a stamp shift of %+d (A %+d, B %+d)")
    :format(A.shift, A.shift, B.shift))

-- ======================================================= the take as a file
--
-- The product-level claim: a take survives as a file WITH ITS JOIN INTACT. Not
-- a duplicate of verify_record_store_roundtrip (which proves the bytes survive)
-- -- this proves the JOIN survives, which is the thing a take is.
local saved, save_err, n_saved = Puppet.save()
Dev.check(run, saved,
  ("the take saved (%s)"):format(saved and (n_saved .. " samples")
    or tostring(save_err)))
if saved then
  local loaded, load_err, n_loaded = Puppet.load()
  Dev.check(run, loaded, ("the take loaded back (%s)")
    :format(loaded and (n_loaded .. " samples") or tostring(load_err)))
  if loaded then
    local frep = MacroTake.join(B.take, Puppet.samples("loaded"), B.shift)
    log(("# from file: %s"):format(MacroTake.describe_join(frep)))
    Dev.check(run, frep.covered == B.rep.covered and frep.inside == B.rep.inside
                   and frep.multi == B.rep.multi and #frep.empty == #B.rep.empty,
      ("the join over the FILE is the join over the ring: covered %d vs %d, "
       .. "inside %d vs %d, doubled %d vs %d"):format(frep.covered, B.rep.covered,
        frep.inside, B.rep.inside, frep.multi, B.rep.multi))
    -- Non-vacuity for this leg specifically: an empty file joins to nothing and
    -- would match an empty ring perfectly.
    Dev.check(run, frep.inside > 0,
      ("the loaded file has samples inside the take (%d) -- an empty file "
       .. "would match an empty ring and prove nothing"):format(frep.inside))
  end
end

-- Put the regime back. A probe that leaves the game in turbo silently changes
-- the next run's results, and nothing downstream would say so.
memory.writebyte(SPEED_ADDR, prior_speed)
log(("# game_speed restored to %d"):format(memory.readbyte(SPEED_ADDR)))
vsav.recordenabled(true)
Dev.finish(run)
