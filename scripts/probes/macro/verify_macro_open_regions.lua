--[[
  Does an OPEN region actually leave the input to whoever is playing?

  THE SCENARIO FEATURE. A take replays a situation identically, except for a
  region deliberately left open where a human (or a policy) supplies the input.
  "Wake up and try your reversal" is not expressible without it: today a macro
  answers for every frame it covers, so the reversal is part of the recording.

  Implemented on a seam that already existed. injectRow builds the control block
  from the LIVE inputs and overwrites only the players the macro claims, so an
  unclaimed player already passes live input through. `MacroRow::open` is that
  same skip decided per ROW instead of per macro.

  WHY THIS IS A DIFFERENTIAL TEST. "The open replay looked different" proves
  nothing on its own -- two replays can differ because a replay is not
  deterministic, because the anchor moved, or because the run drifted. And
  "P1 did nothing in the open region" would also be satisfied by a macro that
  had simply stopped working.

  So the same take is replayed TWICE from the same anchor, once closed and once
  with a region opened:

    BEFORE the region      identical    an open flag that leaked backwards -- an
                                        off-by-one range, a stale input left by
                                        the lookahead -- shows up here and
                                        nowhere else
    FROM the region on     differs      the feature. Live input is neutral in a
                                        headless run, so the recorded press
                                        stops happening
    first divergence       inside the opened rows, not before and not late

  NOT "identical after the region", which is what this asked for first and was
  rightly failed on by ten frames. Once the recorded press stops happening the
  character does something different and the consequences keep running -- the
  attack that never started is still not recovering thirty frames later.
  Demanding equality there demands that an open region have no effect.

  THE DETERMINISM CONTROL IS SEPARATE, and it is the one carrying the weight:
  the region is CLOSED again and replayed a third time, which must reproduce the
  first replay frame for frame. If replay were not deterministic that comparison
  could not come back exact either, so it rules out "the two runs differed
  because runs differ" without needing the traces after the region to match.

    lemalta test --alongside --lua scripts/probes/macro/verify_macro_open_regions.lua \
      --log macro_open_regions.log --marker MACRO_OPEN_DONE --timeout 250

  EXPECT: `SUMMARY: 10 passed, 0 failed`, and these four lines are the argument
  -- the other six are the rig proving it is not measuring nothing:

    # ok   before the open region the two replays are IDENTICAL (0 frame(s) differ)
    # ok   ...and there were frames before it to compare (N)
    # ok   from the open region on, the recorded input is NOT applied
    # ok   closing the region again reproduces the original replay exactly (N/N)

  The second is there because "0 differ" is also what comparing an empty range
  looks like, and the fourth is the determinism control that stops "the two
  replays differed" being explained by replay nondeterminism.

  [MEASURED 2026-08-03] `scripts/probes/macro/macro_open_regions.log`, Zabel on
  P1 against Morrigan, speed pinned to 0:

    recorded 41 row(s); the take covers the window
    rows with P1 LP held: 15          -- the press exists to be opened
    opened rows 10..24 for P1: 15 row(s) changed
    both replays produced a full trace (40 / 40)
    before the region:   9 identical, 0 differing
    from the region on:  30 differing
      first difference at frame 11: closed 0/1471588/2 | open 0/1459486/3
    after re-closing:    40 of 40 frames match the original replay

  Frame 11 is INSIDE the opened rows 10..24, which is the fourth check: a
  divergence starting before 10 would be the open flag leaking backwards
  (an off-by-one range, or a stale input left by the lookahead), and one
  starting after 24 would mean the region did not open where it was asked to.

  FAIL LOOKS LIKE: `the range opened something (0 rows)`, which makes every
  comparison below it vacuous -- 0 changed rows and 0 differing frames read as a
  clean pass if you only count. `before the open region ... IDENTICAL` failing
  with a nonzero count is the leak-backwards bug and is the one worth catching.
  `closing the region again reproduces the original replay` failing means replay
  is not deterministic, and NONE of the rest of the run means anything -- read
  that line first when something looks odd.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "an open region leaves the input to whoever is playing",
  log = "macro_open_regions.log", marker = "MACRO_OPEN_DONE",
  savestate = "zabel",
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

if type(macro) ~= "table" or not macro.set_open then
  Dev.check(run, false, "this build exposes macro.set_open")
  Dev.finish(run); return
end

local P1 = MemoryMap.P1_BASE
local P  = MemoryMap.Player

-- What P1 is doing, as one comparable number per frame. The animation pointer
-- moves whenever the character does anything at all, so two traces that agree
-- on it agree about the character.
local function observe()
  return ("%d/%d/%d"):format(memory.readbyte(P1 + P.MOVE_SUBSTATE),
                             memory.readdword(P1 + P.ANIM_FRAME_PTR),
                             memory.readbyte(P1 + P.ANIM_TIMER))
end

local function waitFor(pred, limit)
  for _ = 1, (limit or 30) do
    emu.frameadvance()
    if pred() then return true end
  end
  return false
end

-- ---------------------------------------------------------------- record --
-- A take where P1 presses something partway through, so there IS a difference
-- for an open region to remove. Pressing from frame 1 would leave nothing
-- outside the region to compare.
local PRESS_FROM, PRESS_TO, TOTAL = 10, 24, 40

macro.record()
Dev.check(run, waitFor(function() return macro.is_recording() end),
  ("recording started (%s)"):format(tostring(macro.last_error())))

for i = 1, TOTAL do
  if i >= PRESS_FROM and i <= PRESS_TO then
    pcall(joypad.set, { [key("P1 Weak Punch")] = true })
  else
    pcall(joypad.set, {})
  end
  emu.frameadvance()
end
macro.stop()
waitFor(function() return not macro.is_recording() end)
pcall(joypad.set, {})

log(("# recorded %d row(s)"):format(macro.row_count()))
Dev.check(run, macro.row_count() >= TOTAL,
  ("the take covers the window (%d rows)"):format(macro.row_count()))

-- The take must actually CONTAIN the press, or the whole comparison below is
-- between two recordings of nothing.
local pressed_rows = 0
for i = 0, macro.row_count() - 1 do
  local r = macro.get_row(i)
  if r and r.p1 and r.p1.buttons and r.p1.buttons[1] then pressed_rows = pressed_rows + 1 end
end
log(("# rows with P1 LP held: %d"):format(pressed_rows))
Dev.check(run, pressed_rows > 0,
  ("the take recorded the press (%d row(s)) -- otherwise there is nothing to open")
    :format(pressed_rows))

-- ------------------------------------------------------------- replay x2 --
local function replay(steps)
  local trace = {}
  macro.play()
  waitFor(function() return macro.is_playing() end)
  for _ = 1, steps do
    pcall(joypad.set, {})          -- the "human" presses nothing
    emu.frameadvance()
    trace[#trace + 1] = observe()
  end
  macro.stop()
  waitFor(function() return not macro.is_playing() end)
  return trace
end

local closed = replay(TOTAL)

-- THE SAME TAKE, one region opened. Rows keep their recorded inputs -- open
-- means "do not inject", not "erase".
local OPEN_FROM, OPEN_TO = PRESS_FROM, PRESS_TO
local changed = macro.set_open(OPEN_FROM, OPEN_TO, 0, true)
log(("# opened rows %d..%d for P1: %d row(s) changed"):format(OPEN_FROM, OPEN_TO, changed))
Dev.check(run, changed > 0,
  ("the range opened something (%d rows) -- 0 would make the rest vacuous"):format(changed))

local opened = replay(TOTAL)

Dev.check(run, #closed == #opened and #closed == TOTAL,
  ("both replays produced a full trace (%d / %d)"):format(#closed, #opened))
if #closed ~= #opened then Dev.finish(run); return end

-- ------------------------------------------------------------- compare ----
-- BEFORE the region, not "outside" it.
--
-- The first cut of this asked for equality everywhere outside the opened rows
-- and failed on ten frames AFTER them -- correctly. Once the recorded press
-- stops happening the character does something different, and the consequences
-- keep running: the attack that never started is still not recovering thirty
-- frames later. Demanding equality there would be demanding that an open region
-- have no effect, which is the opposite of the feature.
--
-- So the region divides the trace in two, and each half is asked the question
-- it can actually answer.
local same_before, diff_before, diff_after = 0, 0, 0
local first_diff = nil
for i = 1, #closed do
  local same = (closed[i] == opened[i])
  if not same and not first_diff then first_diff = i end
  if i < OPEN_FROM then
    if same then same_before = same_before + 1 else diff_before = diff_before + 1 end
  elseif not same then
    diff_after = diff_after + 1
  end
end

log(("# before the region: %d identical, %d differing"):format(same_before, diff_before))
log(("# from the region on: %d differing"):format(diff_after))
if first_diff then
  log(("#   first difference at frame %d: closed %s | open %s")
    :format(first_diff, closed[first_diff], opened[first_diff]))
end

-- CONTROL 1: nothing changed before the region. An open flag that leaked
-- backwards -- a range off by one, a stale staged input from the lookahead --
-- would show up here and nowhere else.
Dev.check(run, diff_before == 0,
  ("before the open region the two replays are IDENTICAL (%d frame(s) differ)")
    :format(diff_before))
Dev.check(run, same_before > 0,
  ("...and there were frames before it to compare (%d)"):format(same_before))

-- THE FEATURE. The recorded input stopped being applied from the region on.
Dev.check(run, diff_after > 0,
  "from the open region on, the recorded input is NOT applied -- the region is open")

-- The first divergence must be AT the region, not before it and not late.
Dev.check(run, first_diff ~= nil and first_diff >= OPEN_FROM
               and first_diff <= OPEN_TO,
  ("and the divergence starts inside the opened rows (frame %s, opened %d..%d)")
    :format(tostring(first_diff), OPEN_FROM, OPEN_TO))

-- CONTROL 2, and it is the one that carries the weight: closing the region
-- again reproduces the FIRST replay frame for frame. That is what rules out
-- "the two runs differed because replay is not deterministic" -- if it were
-- not, this comparison could not come back exact either.
macro.set_open(OPEN_FROM, OPEN_TO, 0, false)
local reclosed = replay(TOTAL)
local same_again = 0
for i = 1, #closed do if closed[i] == reclosed[i] then same_again = same_again + 1 end end
log(("# after re-closing: %d of %d frames match the original replay")
  :format(same_again, #closed))
Dev.check(run, same_again == #closed,
  ("closing the region again reproduces the original replay exactly (%d/%d)")
    :format(same_again, #closed))

Dev.finish(run)
