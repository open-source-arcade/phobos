--[[
  Wakeup, measured -- but only after proving the instrument can see it.

  THE ROM SAYS (scripts/../docs/wakeup-decoded.md for the full reconstruction):

    0x024996 "Wake-Up Status" sets MOVE_SUBSTATE (+0x140) = 0x30 (48) at
             0x0249BA, AIR_STATE = 0xFF, and a launch velocity.
    +0x007   LANDED_STATE drives a 4-phase machine (dispatch 0x024A22,
             states 0/2/4/6).
    state 2  runs the PUSHBACK CURVE at 0x027DE4: index +0x164 into a
             per-received-strength table selected via 0x0285DE, one byte
             added to X each tick, terminated by a NEGATIVE SENTINEL. Its
             length is therefore data-driven per hit strength, not a
             constant.
    state 6  is a COUNTDOWN on +0x26 (subq.b #1, 0x26(a6)).
    state 4  clears +0x117/+0x118/+0x18E/+0x184/+0x170/+0x1AB and writes
             ACTION_STATE 0x02020400 -- the getup completing.

  This file does NOT assume any of that shows up live. It is in two parts and
  the SECOND ONE ONLY RUNS IF THE FIRST PASSES:

  PART 1 -- VALIDATE THE INSTRUMENT. Before any number is reported, prove the
  harness can actually observe a knockdown: the defender must leave neutral,
  MOVE_SUBSTATE must move, and LANDED_STATE must take more than one value. A
  probe that watched the wrong player, the wrong offset, or a scenario where
  nothing connected would otherwise report a confident table of zeros. The
  repo has published exactly that kind of table before.

  PART 2 -- MEASURE. Only phases the capture actually contains get a duration.
  A phase that never appeared is reported as absent, not as zero.

    lemalta test --alongside --lua scripts/probes/wakeup/investigate_wakeup_frames.lua \
      --log wakeup_frames.log --marker WAKEUP_DONE --timeout 300

  EXPECT: SUMMARY: 5 passed, 0 failed.

    * the rollout restored the machine;
    * THE NON-VACUITY GATE IS THE WHOLE OF PART 1, all four of them, and
      nothing in PART 2 is worth reading without it: the defender left
      neutral, MOVE_SUBSTATE took more than one value, LANDED_STATE took more
      than one value, and the defender was airborne at some point. If any
      fails the probe prints `INSTRUMENT NOT VALIDATED` and reports NO
      durations. That is the correct outcome, not a broken run;
    * the pushback-span check is CONDITIONAL and did NOT fire in the measured
      take (below), so 5 is the full-pass count, not 6.

  [MEASURED] docs/wakeup-decoded.md §4, from this probe -- Demitri 2HK
  sweeping Morrigan, 150 ticks after a measured 47-tick approach, all four
  validations passed:

    MOVE_SUBSTATE path : 0(11t) -> 4(73t) -> 10(27t) -> 0(39t)
    LANDED_STATE  path : 2(10t) 0(1t) 2(10t) 0(1t) 2(34t) 4(7t) 6(11t) 8(10t)
                         0(1t) 2(25t) 0(3t) 2(37t)
    MOVE_SUBSTATE 48   : NOT seen
    +0x164             : stayed 0 for the whole window, while +0x59 read 2 and
                         vsav.curvelen(2) reports 20

  +0x164 staying 0 is exactly why the span check never fires: i_lo is nil, so
  the `fits the ROM curve length` line is absent from a correct run.

  FAIL LOOKS LIKE: any PART 1 validation failing -- the capture did not contain
  a knockdown, so check who is in P2 and whether the sweep connected, rather
  than reading the paths. A MOVE_SUBSTATE path with no 4 and no 10 means the
  sweep landed as something else entirely. Seeing 48 in the value list would be
  the interesting failure: §7 and §18 hold that it is unreachable dead code, so
  a sighting overturns both.

  NO LOG IS COMMITTED BESIDE THIS PROBE (`wakeup_frames.log` does not exist
  here); the paths above come from the doc.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Scenario = require 'scripts.dev.scenario'

local run = Dev.begin{
  title = "wakeup: validate the instrument, then measure the phases",
  log = "wakeup_frames.log", marker = "WAKEUP_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log

if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
  Dev.check(run, false, "spec.rollout is present")
  Dev.finish(run) return
end

local P  = MemoryMap.Player
local P2 = MemoryMap.P2_BASE     -- the DEFENDER; P1 Demitri sweeps
local P1 = MemoryMap.P1_BASE

-- Every field the ROM reconstruction names, on the defender.
local W = {
  { key = "sub",    addr = P2 + P.MOVE_SUBSTATE,        size = 1 },
  { key = "landed", addr = P2 + P.LANDED_STATE,         size = 1 },
  { key = "st1",    addr = P2 + P.BLOCKING_OR_HIT_FLAG, size = 1 },
  { key = "air",    addr = P2 + P.AIR_STATE,            size = 1 },
  { key = "t26",    addr = P2 + 0x26,                   size = 1 },  -- state-6 countdown
  { key = "i164",   addr = P2 + 0x164,                  size = 2 },  -- pushback index
  { key = "str",    addr = P2 + 0x59,                   size = 1 },  -- received strength
}
local function warg() local o={} for i,s in ipairs(W) do o[i]={addr=s.addr,size=s.size} end return o end
local function named(r)
  local out={}
  for s=1,#r.rows do local x={} for i,sp in ipairs(W) do x[sp.key]=r.rows[s][i] end out[s]=x end
  return out
end

-- Walk into range, then sweep. Approach is measured, not guessed.
local approach, dir = Scenario.measure_approach(40, 120, log)
if not approach then
  Dev.check(run, false, "closed to sweeping range")
  Dev.finish(run) return
end

local HORIZON = math.min(spec.max_steps() - approach, 150)
local plan = {}
for i = 1, approach do plan[i] = Scenario.row{ p1 = { dir = dir } } end
for i = 1, HORIZON do
  plan[approach + i] = Scenario.row{ p1 = { dir = i < 4 and 2 or 5, hk = i < 4 } }
end

local r = spec.rollout{ steps = approach + HORIZON, watch = warg(), inputs = plan }
Dev.check(run, r.restored, "the rollout restored the machine")

local all = named(r)
local rows = {}
for i = approach + 1, #all do rows[#rows+1] = all[i] end
log(("# %d ticks captured after a %d-tick approach"):format(#rows, approach))

-- ============================================================ PART 1
-- The instrument must prove it saw a knockdown before any number below means
-- anything.
local distinct_sub, distinct_landed = {}, {}
local left_neutral, saw_air = false, false
for _, x in ipairs(rows) do
  distinct_sub[x.sub] = (distinct_sub[x.sub] or 0) + 1
  distinct_landed[x.landed] = (distinct_landed[x.landed] or 0) + 1
  if x.st1 ~= 0 then left_neutral = true end
  if x.air ~= 0 then saw_air = true end
end
local function count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end

local sub_list, landed_list = {}, {}
for k, v in pairs(distinct_sub) do sub_list[#sub_list+1] = ("%d(x%d)"):format(k, v) end
for k, v in pairs(distinct_landed) do landed_list[#landed_list+1] = ("%d(x%d)"):format(k, v) end
table.sort(sub_list); table.sort(landed_list)
log(("# MOVE_SUBSTATE values seen : %s"):format(table.concat(sub_list, " ")))
log(("# LANDED_STATE  values seen : %s"):format(table.concat(landed_list, " ")))

local ok1 = Dev.check(run, left_neutral, "VALIDATE: the defender left neutral (a hit connected)")
local ok2 = Dev.check(run, count(distinct_sub) > 1,
  ("VALIDATE: MOVE_SUBSTATE actually moved (%d distinct values)"):format(count(distinct_sub)))
local ok3 = Dev.check(run, count(distinct_landed) > 1,
  ("VALIDATE: LANDED_STATE actually moved (%d distinct values); one value means "
   .. "the field is not being driven and every duration below would be noise")
    :format(count(distinct_landed)))
local ok4 = Dev.check(run, saw_air, "VALIDATE: the defender was airborne at some point")

if not (ok1 and ok2 and ok3 and ok4) then
  log("# INSTRUMENT NOT VALIDATED -- no durations reported. A table of numbers")
  log("#   from a capture that did not contain a knockdown is worse than none.")
  Dev.finish(run)
  return
end

-- ============================================================ PART 2
-- Run-length encode both machines, in ticks.
local function segments(key)
  local segs, prev = {}, nil
  for _, x in ipairs(rows) do
    if prev == nil or x[key] ~= prev then
      segs[#segs+1] = { v = x[key], ticks = 1 }
      prev = x[key]
    else segs[#segs].ticks = segs[#segs].ticks + 1 end
  end
  return segs
end
local function segstr(segs)
  local p = {}
  for _, s in ipairs(segs) do p[#p+1] = ("%d(%dt)"):format(s.v, s.ticks) end
  return table.concat(p, " -> ")
end

log("#")
log(("# MOVE_SUBSTATE path : %s"):format(segstr(segments("sub"))))
log(("# LANDED_STATE  path : %s"):format(segstr(segments("landed"))))

-- The ROM's specific claims, each reported as confirmed-or-not from THIS
-- capture rather than restated.
log("#")
log("# ROM claims, checked against this capture:")
log(("#   MOVE_SUBSTATE 48 (the Wake-Up Status value, written at 0x0249BA): %s")
  :format(distinct_sub[48] and ("SEEN, " .. distinct_sub[48] .. " ticks") or "NOT seen"))
for _, s in ipairs({0, 2, 4, 6}) do
  log(("#   LANDED_STATE %d: %s"):format(s,
    distinct_landed[s] and (distinct_landed[s] .. " ticks") or "not seen"))
end

-- The pushback index is the thing LANDED_STATE 2 waits on. Report its span
-- and the strength that selected the curve, so the duration can be tied to
-- the ROM table rather than asserted.
local i_lo, i_hi, strength = nil, nil, nil
for _, x in ipairs(rows) do
  if x.i164 and x.i164 > 0 then
    if not i_lo then i_lo = x.i164 end
    i_hi = x.i164
  end
  if x.str and x.str ~= 0 then strength = x.str end
end
log(("#   pushback index +0x164 spanned %s..%s   received strength +0x59 = %s")
  :format(tostring(i_lo), tostring(i_hi), tostring(strength)))
if strength and type(vsav) == "table" and type(vsav.curvelen) == "function" then
  local cl = vsav.curvelen(strength)
  log(("#   vsav.curvelen(%d) = %d  (the emulator's own read of the same ROM table)")
    :format(strength, cl))
  if i_lo and i_hi then
    Dev.check(run, cl < 0 or (i_hi - i_lo + 1) <= cl + 2,
      ("the observed pushback span (%d) fits the ROM curve length (%d)")
        :format(i_hi - i_lo + 1, cl))
  end
end

-- The +0x26 countdown drives LANDED_STATE 6. Report whether it moved at all;
-- if state 6 never occurred it should not have.
local t26_lo, t26_hi = math.huge, -math.huge
for _, x in ipairs(rows) do
  if x.t26 < t26_lo then t26_lo = x.t26 end
  if x.t26 > t26_hi then t26_hi = x.t26 end
end
log(("#   +0x26 countdown ranged %d..%d"):format(t26_lo, t26_hi))

Dev.finish(run)
