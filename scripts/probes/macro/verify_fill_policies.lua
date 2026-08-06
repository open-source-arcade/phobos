--[[
  Do the fill policies actually reach the game through an open row?

  An open row means the macro declines to answer, so live input flows. A POLICY
  is whatever supplies input there instead of a human -- a dummy, a second take,
  or a deliberate nothing. That only works if a Lua write lands in the control
  block `injectRow` builds from the live inputs, and reading the C++ cannot
  settle that by itself: the ordering comment in run.cpp is about RECORDING.

  So this settles it by construction, with a POSITIVE control that is hard to
  pass by accident. One take, three replays from one anchor:

    1. CLOSED           the baseline. The macro answers for every frame.
    2. OPEN + take(own) the region is opened, and refilled from the take's OWN
                        recorded rows. Must reproduce (1) FRAME FOR FRAME.
    3. OPEN + live      opened, and nobody presses anything. Must DIFFER.

  (2) is the whole argument. Passing it means the input went out through Lua,
  through the open seam, into the machine, and produced exactly what the
  recording did -- which nothing but a working path can fake. (3) is what stops
  (2) being satisfied by the open flag simply not working: if opening changed
  nothing, (3) would match the baseline too.

    lemalta test --alongside --lua scripts/probes/macro/verify_fill_policies.lua \
      --log fill_policies.log --marker FILL_DONE --timeout 250

  EXPECT: `SUMMARY: 12 passed, 0 failed`. The one line that is the argument:

    # ok   refilling an open region from the take's OWN rows reproduces the
    #      closed replay exactly (0 frame(s) differ)

  Zero differing frames THERE is the pass. Everywhere else zero is a failure --
  the empty, other-policy, live-human and live-vs-neutral comparisons must all
  report a nonzero difference, or the region never opened and "0 differ" is
  measuring nothing. This probe is the clearest case in the tree of a number
  meaning opposite things on adjacent lines; read the sentence, not the digit.

  [MEASURED 2026-08-03] `scripts/probes/macro/fill_policies.log`, Zabel on P1
  against Morrigan, one take of 41 rows, region rows 10..24 opened for P1:

    rows with P1 LP held                                    15
    open + refill from the take's own rows                   0 differing   PASS
    ISOLATION: raw joypad.set, same shape as the recording    0 differing
    open + nobody pressing                                  30 differing
    open + a policy pressing HP instead of LP               30 differing
    open + a human holding HP, policy = live                30 differing
    open + a human holding HP, policy = neutral             30 differing
      neutral vs nobody-pressing-at-all                      0 differing
    live vs neutral, head to head                           30 differing
    after re-closing                                         0 differing

  The re-close at 0 is the determinism control and it is what makes the 30s
  attributable to the policies rather than to replay drift. `neutral vs
  nobody-pressing-at-all == 0` is what proves NEUTRAL actually suppresses the
  human rather than merely changing the outcome.

  FAIL LOOKS LIKE: the refill comparison nonzero -- Lua input is not reaching
  the game through the open seam, and the log's ISOLATION line then says whether
  the fault is in the input path or in the policy module (a raw `joypad.set`
  that reproduces the baseline localises it to the policy). `the range opened
  something (0)` makes every line under it vacuous. And `after re-closing`
  nonzero invalidates the entire run, because then two replays of the same
  closed take differ and no comparison in the file means anything.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local FP        = require 'scripts.state.fill-policy'

local run = Dev.begin{
  title = "fill policies reach the game through an open row",
  log = "fill_policies.log", marker = "FILL_DONE",
  savestate = "zabel",
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

if type(macro) ~= "table" or not macro.set_open then
  Dev.check(run, false, "this build exposes macro.set_open"); Dev.finish(run); return
end

local P1 = MemoryMap.P1_BASE
local P  = MemoryMap.Player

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

-- SNAPSHOT THE ROWS before anything is opened. The C++ side holds one macro at
-- a time, so a "second take" has to be carried in Lua -- and here the second
-- take IS this one, which is what makes the control positive.
local snapshot = {}
for i = 0, macro.row_count() - 1 do snapshot[i + 1] = macro.get_row(i) end

local pressed = 0
for _, r in ipairs(snapshot) do
  if r.p1 and r.p1.buttons and r.p1.buttons[1] then pressed = pressed + 1 end
end
log(("# rows with P1 LP held: %d"):format(pressed))
Dev.check(run, pressed > 0,
  ("the take recorded the press (%d rows) -- else every replay is of nothing")
    :format(pressed))

-- ------------------------------------------------------------- replay x3 --
-- The policy is stepped every frame, and what it produces goes to joypad.set.
-- In the training stack this would mutate the shared key table instead
-- (FillPolicy.apply_to_keys); a bare probe has no such table.
local reportedErr = nil
local trace_index = nil
local function replay(policy, steps, human)
  local trace, filled = {}, 0
  macro.play()
  waitFor(function() return macro.is_playing() end)
  for step = 1, steps do
    -- The "human" presses first; the policy is applied ON TOP, which is the
    -- real ordering -- a policy that fills an open region has to be able to
    -- override whoever is holding the stick, or `neutral` cannot exist.
    local keys = human and human(step) or {}
    local head = macro.playhead and macro.playhead() or -1
    filled = filled + FP.step(policy, function(player, intent)
      FP.apply_to_keys(keys, player, intent, key)
      if trace_index and #trace_index < 6 then
        trace_index[#trace_index + 1] =
          ("step %d -> playhead %d, lp=%s"):format(step, head,
            tostring(intent.buttons and intent.buttons.lp))
      end
    end)
    -- NOT a bare pcall. Swallowing the error here is how "the input never
    -- arrived" looks identical to "the input arrived and did nothing".
    local ok, err = pcall(joypad.set, keys)
    if not ok and not reportedErr then
      reportedErr = tostring(err)
      local names = {}
      for k2 in pairs(keys) do names[#names + 1] = tostring(k2) end
      table.sort(names)
      log("# joypad.set RAISED: " .. reportedErr)
      log("#   keys offered: " .. table.concat(names, ", "))
    end
    emu.frameadvance()
    trace[#trace + 1] = observe()
  end
  macro.stop()
  waitFor(function() return not macro.is_playing() end)
  return trace, filled
end

local function differences(a, b)
  local n = 0
  for i = 1, math.min(#a, #b) do if a[i] ~= b[i] then n = n + 1 end end
  return n
end

local baseline = replay(FP.live(), TOTAL)          -- nothing is open yet

local changed = macro.set_open(PRESS_FROM, PRESS_TO, 0, true)
log(("# opened rows %d..%d for P1: %d changed"):format(PRESS_FROM, PRESS_TO, changed))
Dev.check(run, changed > 0, "the range opened something")

-- 2. THE POSITIVE CONTROL. Refill the opened region from the take's own rows.
trace_index = {}
local refilled, nFilled = replay(FP.take(snapshot), TOTAL)
for _, line in ipairs(trace_index) do log("#   " .. line) end
trace_index = nil
log(("# take-policy filled %d player-frame(s)"):format(nFilled))
Dev.check(run, nFilled > 0,
  ("the policy actually ran (%d player-frames filled)"):format(nFilled))

local dRefill = differences(baseline, refilled)
log(("# baseline vs refilled-from-own-rows: %d differing frame(s)"):format(dRefill))

-- WHICH KIND OF WRONG IS IT? "30 frames differ" is the same number whether the
-- input never arrived or arrived one frame late -- a one-frame shift in when an
-- attack starts moves ANIM_TIMER on every frame after it, so the tail diverges
-- either way. Comparing against the baseline SHIFTED tells them apart, and the
-- answer decides whether this is a wiring bug or an offset.
-- SCAN the offset rather than testing one guess. If ANY shift reproduces the
-- baseline, this is an alignment problem and the number says by how much; if
-- none does, the input is genuinely not arriving and no amount of re-indexing
-- will fix it.
local best, bestK = math.huge, nil
for k = 0, 4 do
  local shifted = {}
  for i = 1 + k, #baseline do shifted[i - k] = baseline[i] end
  local d = differences(shifted, refilled)
  log(("#   offset %d: %d differing frame(s)"):format(k, d))
  if d < best then best, bestK = d, k end
end
log(("#   -> best offset %d with %d differing"):format(bestK, best))
log(("#   -> %s"):format(
  best == 0 and "ALIGNED at that offset -- an indexing problem, not a wiring one"
  or "no offset reproduces the baseline: the input is not reaching the game"))
Dev.check(run, dRefill == 0,
  ("refilling an open region from the take's OWN rows reproduces the closed "
   .. "replay exactly (%d frame(s) differ) -- so Lua input DOES reach the game "
   .. "through an open row"):format(dRefill))

-- ISOLATION CONTROL: bypass the policy module entirely and press LP the exact
-- way the RECORDING loop did -- one key, nothing else in the table. If this
-- moves the run and the policy path does not, the fault is in this module. If
-- neither moves it, the fault is in the open-row input path.
local rawTrace = {}
do
  macro.play()
  waitFor(function() return macro.is_playing() end)
  for i = 1, TOTAL do
    if i >= PRESS_FROM and i <= PRESS_TO then
      pcall(joypad.set, { [key("P1 Weak Punch")] = true })
    else
      pcall(joypad.set, {})
    end
    emu.frameadvance()
    rawTrace[#rawTrace + 1] = observe()
  end
  macro.stop()
  waitFor(function() return not macro.is_playing() end)
  pcall(joypad.set, {})
end
local dRaw = differences(baseline, rawTrace)
log(("# ISOLATION: raw joypad.set, same shape as the recording: %d differing")
  :format(dRaw))
log(("#   -> %s"):format(dRaw == 0
  and "the raw press REPRODUCES the baseline -- the input path works, so the "
      .. "fault is in the policy module"
  or  "even a raw press does not reproduce it -- the fault is in the open-row "
      .. "input path, not in this module"))

-- 3. THE NEGATIVE CONTROL. Without it, (2) would also pass if opening a region
-- did nothing at all.
local empty = replay(FP.live(), TOTAL)
local dEmpty = differences(baseline, empty)
log(("# baseline vs open-and-nobody-pressing: %d differing frame(s)"):format(dEmpty))
Dev.check(run, dEmpty > 0,
  ("...and with nothing filling it, the same region DIFFERS (%d frame(s)) -- "
   .. "so the region really was open"):format(dEmpty))

-- A POLICY PRESSING SOMETHING ELSE changes the run.
--
-- The first version of this check held LP -- which is exactly what the
-- recording held there -- so it reproduced the baseline and the check failed
-- while everything was working. Pressing the same thing is not evidence of
-- anything; it has to press something DIFFERENT.
local otherTrace = replay({
  name = "other", fill = function() return { dir = 5, buttons = { hp = true } } end,
}, TOTAL)
local dOther = differences(baseline, otherTrace)
log(("# baseline vs a policy pressing HP instead of LP: %d differing frame(s)")
  :format(dOther))
Dev.check(run, dOther > 0,
  ("a policy pressing something different changes the run (%d frame(s))")
    :format(dOther))

-- NEUTRAL IS NOT LIVE, and the difference is only visible when there is
-- something to suppress. With a human holding HP through the open region:
--
--   live    declines -> the human's HP reaches the game
--   neutral writes all-false -> the human is overridden, nothing is pressed
--
-- Without a human pressing, the two are indistinguishable, which is why the
-- earlier replays could not tell them apart and why this one exists.
local function humanHP(step)
  if step >= PRESS_FROM and step <= PRESS_TO then
    return { [key("P1 Strong Punch")] = true }
  end
  return {}
end

local liveHuman    = replay(FP.live(), TOTAL, humanHP)
local neutralHuman = replay(FP.neutral(), TOTAL, humanHP)

local dLiveHuman    = differences(baseline, liveHuman)
local dNeutralHuman = differences(baseline, neutralHuman)
local dEmptyVsNeutral = differences(empty, neutralHuman)
log(("# with a human holding HP:  live -> %d differing, neutral -> %d differing")
  :format(dLiveHuman, dNeutralHuman))
log(("#   neutral vs nobody-pressing-at-all: %d differing"):format(dEmptyVsNeutral))

Dev.check(run, dLiveHuman > 0,
  ("LIVE lets the human's input through (%d frame(s) differ from the baseline)")
    :format(dLiveHuman))
Dev.check(run, dEmptyVsNeutral == 0,
  ("NEUTRAL suppresses the human -- identical to nobody pressing at all "
   .. "(%d frame(s) differ)"):format(dEmptyVsNeutral))
-- COMPARE THE TRACES, NOT THE COUNTS. This asked whether the two differed from
-- the baseline by different AMOUNTS, and both came back 30 -- not because the
-- runs are the same but because the metric saturates: once the character does
-- something else, every frame after it differs, whatever the "something else"
-- was. Two very different runs score identically against a third.
local dLiveVsNeutral = differences(liveHuman, neutralHuman)
log(("#   live vs neutral, head to head: %d differing frame(s)")
  :format(dLiveVsNeutral))
Dev.check(run, dLiveVsNeutral > 0,
  ("so live and neutral are genuinely different policies, not two names for "
   .. "one (%d frame(s) differ head to head)"):format(dLiveVsNeutral))

-- And closing the region restores the baseline, which no amount of "it
-- differed" can establish on its own.
macro.set_open(PRESS_FROM, PRESS_TO, 0, false)
local reclosed = replay(FP.live(), TOTAL)
local dReclosed = differences(baseline, reclosed)
log(("# after re-closing: %d differing frame(s)"):format(dReclosed))
Dev.check(run, dReclosed == 0,
  ("closing the region reproduces the baseline exactly (%d differ) -- so none "
   .. "of the above is replay nondeterminism"):format(dReclosed))

Dev.finish(run)
