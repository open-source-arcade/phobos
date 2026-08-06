--[[
  Do macro triggers fire on the right tick, and do they END when they cannot?

  Build step 6. The two outcomes that matter are "the condition happened" and
  "it never did", and a trigger system that cannot tell them apart is worse
  than none: a run that quietly recorded nothing looks exactly like a run whose
  scenario did not occur.

  So this asserts BOTH directions, deliberately:

    * a predicate that WILL become true  -> reason == "condition"
    * a predicate that never will        -> reason == "bound"

  The second is the one that makes the first mean anything. Without it, a
  trigger that fired on every tick regardless would pass the first check.

  Also asserted: EDGE, not level. A condition that is already true when the
  trigger is armed must NOT fire immediately -- it would capture the tail of
  whatever was already happening. Armed against a permanently-true predicate,
  the trigger must run to its bound instead.

    lemalta test --alongside --lua scripts/probes/macro/verify_macro_triggers.lua \
      --log verify_macro_triggers.log --marker TRIGGERS_DONE --timeout 150

  The log lands beside this script, at
  scripts/probes/macro/verify_macro_triggers.log.

  EXPECT: SUMMARY: 8 passed, 0 failed. Eight Dev.check calls, every one of
  them a real assertion -- there is no early-exit failure branch here and
  none of them is a constant.

  Measured, from that log as it stands on disk (2026-08-03):

    # case 1: recording until the tick counter reads 111 (now 86), bound 180
    #   ended: reason=condition ticks=26 rows=16
    # case 2: recording until a predicate that is never true, bound 40
    #   ended: reason=bound ticks=40
    # case 3: arming against a predicate that is ALREADY true, bound 30
    #   ended: reason=bound ticks=30
    # triggers observed 96 ticks total
    SUMMARY: 8 passed, 0 failed

  The tick figures are the part worth reading, because they check against
  each other rather than merely looking plausible:

    * case 1 must end at 25 or 26 ticks and NOT at 180. The predicate is the
      game's own counter reaching start+25, so the number is set by the
      scenario, not by the trigger; 26 is the 25 plus the tick the arming
      consumed.
    * case 2 must end at EXACTLY its bound, 40.
    * case 3 must end at EXACTLY its bound, 30. That is what "edge, not
      level" means in practice.
    * 26 + 40 + 30 = 96, the total line. If those do not add up, some trigger
      was still counting ticks after it reported having ended.

  CASES 2 AND 3 ARE THE NON-VACUITY CHECKS, and they take an unusual shape:
  negative controls rather than an "it happened at least N times" count. A
  trigger implementation that fired on every tick regardless of its predicate
  passes case 1 perfectly. Only "never true -> bound" and "already true ->
  bound" can catch it. If either ever reports reason=condition, case 1 proved
  nothing, and neither did any macro ever recorded through a trigger.

  Nothing asserts a nonzero tick total, so read "# triggers observed N ticks
  total" yourself: 0 there alongside three "ended" lines would mean the
  triggers ended without having run at all.

  `rows=16` against `ticks=26` on case 1 is not asserted anywhere and is not
  explained here -- recorded so that a change in the recorder's row policy
  shows up as a change rather than as a surprise.

  FAIL LOOKS LIKE: reason=condition on case 2 or case 3; case 1 ending at
  ticks=180, meaning the condition never fired and it hit the bound instead
  (a broken predicate or a frozen tick counter, not a trigger bug); "never
  ended" appearing inside a check message, which means the 300/400-frame wait
  loop gave up and fed nil into the assertion; or a nonzero Triggers.pending()
  at the end, which leaves a recorder armed into whatever runs next.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Triggers = require 'scripts.dev.macro-triggers'

local run = Dev.begin{
  title = "macro triggers fire on an edge and always end",
  log = "verify_macro_triggers.log", marker = "TRIGGERS_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

Dev.check(run, type(macro) == "table" and type(macro.record_frames) == "function",
  "the macro API is present")

local TICK = MemoryMap.SYSTEM_BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER
Triggers.install()

-- ---------------------------------------------------------------- case 1
-- A predicate that becomes true on its own: the game's own clock advancing
-- past a value we read now. Nothing to drive, nothing to time -- it simply
-- will happen, which is what makes it a clean positive control.
local start_tick = memory.readbyte(TICK)
local target = (start_tick + 25) % 256
local fired = nil
Triggers.record_until{
  name = "clock",
  when = function() return memory.readbyte(TICK) == target end,
  max  = 180,
  on_end = function(res) fired = res end,
}
log(("# case 1: recording until the tick counter reads %d (now %d), bound 180")
  :format(target, start_tick))

local waited = 0
while not fired and waited < 400 do emu.frameadvance(); waited = waited + 1 end

if fired then
  log(("#   ended: reason=%s ticks=%d rows=%d"):format(fired.reason, fired.ticks, fired.rows))
end
Dev.check(run, fired ~= nil, "case 1: the trigger ended at all")
Dev.check(run, fired and fired.reason == "condition",
  ("case 1: ended because the CONDITION fired, not the bound (%s)")
    :format(fired and fired.reason or "never ended"))
Dev.check(run, fired and fired.ticks < 180,
  ("case 1: fired well inside the bound (%s ticks)")
    :format(fired and tostring(fired.ticks) or "?"))

-- ---------------------------------------------------------------- case 2
-- THE NEGATIVE CONTROL. A predicate that cannot become true must still end,
-- and must say WHY. If this reports "condition", case 1 proved nothing.
local fired2 = nil
Triggers.record_until{
  name = "impossible",
  when = function() return false end,
  max  = 40,
  on_end = function(res) fired2 = res end,
}
log("# case 2: recording until a predicate that is never true, bound 40")

waited = 0
while not fired2 and waited < 300 do emu.frameadvance(); waited = waited + 1 end

if fired2 then
  log(("#   ended: reason=%s ticks=%d"):format(fired2.reason, fired2.ticks))
end
Dev.check(run, fired2 ~= nil,
  "case 2: a trigger whose condition never fires STILL ends (no hang)")
Dev.check(run, fired2 and fired2.reason == "bound",
  ("case 2: ended on the BOUND and says so (%s)")
    :format(fired2 and fired2.reason or "never ended"))

-- ---------------------------------------------------------------- case 3
-- EDGE, not level: a condition already true at arm time must not fire.
local fired3 = nil
Triggers.record_until{
  name = "already true",
  when = function() return true end,
  max  = 30,
  on_end = function(res) fired3 = res end,
}
log("# case 3: arming against a predicate that is ALREADY true, bound 30")

waited = 0
while not fired3 and waited < 300 do emu.frameadvance(); waited = waited + 1 end

if fired3 then
  log(("#   ended: reason=%s ticks=%d"):format(fired3.reason, fired3.ticks))
end
Dev.check(run, fired3 and fired3.reason == "bound",
  ("case 3: an already-true condition is NOT an edge, so it ran to the bound "
   .. "(%s)"):format(fired3 and fired3.reason or "never ended"))

Dev.check(run, Triggers.pending() == 0, "no triggers left armed at the end")
log(("# triggers observed %d ticks total"):format(Triggers.ticks()))

Dev.finish(run)
