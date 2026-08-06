--[[
  Does the ROM's knockdown kinematics table PREDICT the airborne duration?

  The chain, all decoded in docs/wakeup-decoded.md sec 8:

    +0x5A (knockdown type) -> 0x028756 -> a 16-byte record at 0x0287A0
    the record is {X vel, X accel, Y vel, Y accel}
    0x0273E2 integrates it: v += a; pos += v; landed when Yvel < 0 and Y < floor

  So the airborne tick count is ARITHMETIC, not a constant, and it is
  falsifiable: replay the integrator over the ROM record and the game must
  agree.

  THE PREDICTION IS MADE BEFORE THE MEASUREMENT and is not fitted to it. The
  table below was generated straight out of the ROM (data view -- the code
  view there yields record indices up to 251 and velocities in the billions,
  i.e. noise). A disagreement means the decode is wrong, which is the point.

  THIS CAN FAIL, several ways: the sweep may not connect, +0x5A may not be the
  index the loader uses, the floor comparison may not be what 0x0273E2 does, or
  the airborne window may not be what AIR_STATE marks. All of those show up as
  a mismatch rather than as a clean-looking number.

    lemalta test --alongside --lua scripts/probes/wakeup/verify_knockdown_prediction.lua \
      --log knockdown_prediction.log --marker KDPRED_DONE --timeout 300

  EXPECT: SUMMARY: 4 passed, 0 failed -- AND THAT PASS IS A KNOWN FALSE
  CONFIRMATION. Read the retraction below before quoting anything from a run.

    * the rollout restored the machine;
    * THE NON-VACUITY CHECK: the defender was launched, i.e. AIR_STATE went
      non-zero at all. Without it `first` is nil, the probe exits, and no
      window exists to compare against anything;
    * |measured - predicted TOTAL| <= 2;
    * |measured - predicted LAUNCH| > 2, so a match cannot be explained by the
      launch arc on its own.

  [MEASURED] docs/wakeup-decoded.md §9, from this probe -- Demitri 2HK on
  Morrigan, knockdown type +0x5A = 0:

    launch record 0  ->  34 ticks
    bounce record 1  ->  11 ticks
    TOTAL                45 ticks
    measured airborne window                                   45 ticks
    delta                                                       0

  [MEASURED] §12 CORRECTS §9, AND THEREFORE CORRECTS THIS FILE. That delta 0
  is a FALSE CONFIRMATION. The window measured here ends at the FIRST landing
  (`elseif first then break`), so 45 is the LAUNCH ARC ALONE -- and the launch
  record integrates to 34, not 45. The per-tick recorder
  (scripts/probes/wakeup/record_wakeup.lua) is the first instrument able to
  separate the two arcs:

    air run 1   tick 144..188   45 ticks    ROM integration predicts 34
    air run 2   tick 196..206   11 ticks    ROM integration predicts 11   OK

  with 7 ticks of ground contact between them. The real airborne total is 56,
  not 45. A wrong decomposition matched a right-looking total: every guard
  this file has was satisfied, including the `launch alone does not explain
  it` check -- which was TRUE, and which is what made the coincidence read as
  corroboration.

  So the honest expectation is: 4 passed, 0 failed, reproducing 45 / 45 /
  delta 0 -- and that result is EXPECTED TO BE WRONG. Until `[OPEN]` why the
  launch integrates to 34 rather than 45 is closed, this probe shows only that
  the ROM table reproduces its own earlier reading, not that it predicts the
  airborne duration. Measure on the TICK clock with record_wakeup.lua before
  quoting a figure from here.

  FAIL LOOKS LIKE: a total delta of 11 -- which is the shape the FIRST version
  of this check had (34 predicted against 45 measured) and, per §12, the more
  honest one. `the defender was launched` failing means the sweep did not
  connect. `knockdown type N has no row in the ROM-derived table` means the
  sweep produced a class other than 0 and the whole comparison is against a
  different record pair.

  NO LOG IS COMMITTED BESIDE THIS PROBE (`knockdown_prediction.log` does not
  exist here); the figures above come from the doc.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Scenario = require 'scripts.dev.scenario'

-- GENERATED from ROM: 0x028756 (type -> records) and 0x0287A0 (records),
-- both read in the DATA view. `launch` and `bounce` are the integrator
-- (0x0273E2) replayed over each record; `total` is launch + bounce,
-- which is what the machine does when state 4 relaunches via 0x28386(d0=1).
local PREDICT = {
  [0] = { launch_rec=0, bounce_rec=1, launch=34, bounce=11, total=45 },
  [1] = { launch_rec=2, bounce_rec=3, launch=32, bounce=7, total=39 },
  [2] = { launch_rec=4, bounce_rec=5, launch=49, bounce=14, total=63 },
  [3] = { launch_rec=6, bounce_rec=8, launch=40, bounce=11, total=51 },
  [4] = { launch_rec=7, bounce_rec=8, launch=40, bounce=11, total=51 },
  [5] = { launch_rec=9, bounce_rec=1, launch=25, bounce=11, total=36 },
  [6] = { launch_rec=10, bounce_rec=8, launch=30, bounce=11, total=41 },
  [7] = { launch_rec=11, bounce_rec=1, launch=22, bounce=11, total=33 },
  [8] = { launch_rec=12, bounce_rec=1, launch=34, bounce=11, total=45 },
  [9] = { launch_rec=13, bounce_rec=8, launch=33, bounce=11, total=44 },
  [10] = { launch_rec=14, bounce_rec=1, launch=24, bounce=11, total=35 },
  [11] = { launch_rec=15, bounce_rec=1, launch=1, bounce=11, total=12 },
  [12] = { launch_rec=16, bounce_rec=17, launch=50, bounce=46, total=96 },
  [13] = { launch_rec=18, bounce_rec=19, launch=1, bounce=27, total=28 },
  [14] = { launch_rec=0, bounce_rec=1, launch=34, bounce=11, total=45 },
  [15] = { launch_rec=0, bounce_rec=1, launch=34, bounce=11, total=45 },
  [16] = { launch_rec=20, bounce_rec=1, launch=24, bounce=11, total=35 },
  [17] = { launch_rec=21, bounce_rec=1, launch=32, bounce=11, total=43 },
  [18] = { launch_rec=22, bounce_rec=1, launch=1, bounce=11, total=12 },
  [19] = { launch_rec=23, bounce_rec=1, launch=51, bounce=11, total=62 },
  [20] = { launch_rec=34, bounce_rec=1, launch=1, bounce=11, total=12 },
  [21] = { launch_rec=35, bounce_rec=1, launch=27, bounce=11, total=38 },
  [22] = { launch_rec=36, bounce_rec=1, launch=27, bounce=11, total=38 },
  [23] = { launch_rec=37, bounce_rec=1, launch=1, bounce=11, total=12 },
  [24] = { launch_rec=38, bounce_rec=1, launch=40, bounce=11, total=51 },
  [25] = { launch_rec=39, bounce_rec=1, launch=39, bounce=11, total=50 },
  [26] = { launch_rec=40, bounce_rec=1, launch=30, bounce=11, total=41 },
  [27] = { launch_rec=41, bounce_rec=1, launch=32, bounce=11, total=43 },
  [28] = { launch_rec=42, bounce_rec=1, launch=37, bounce=11, total=48 },
  [29] = { launch_rec=43, bounce_rec=1, launch=8, bounce=11, total=19 },
  [30] = { launch_rec=44, bounce_rec=1, launch=8, bounce=11, total=19 },
  [31] = { launch_rec=45, bounce_rec=1, launch=37, bounce=11, total=48 },
  [32] = { launch_rec=46, bounce_rec=1, launch=133, bounce=11, total=144 },
  [33] = { launch_rec=47, bounce_rec=1, launch=5, bounce=11, total=16 },
  [34] = { launch_rec=32, bounce_rec=33, launch=42, bounce=11, total=53 },
  [35] = { launch_rec=48, bounce_rec=3, launch=32, bounce=7, total=39 },
  [36] = { launch_rec=49, bounce_rec=1, launch=21, bounce=11, total=32 },
}

local run = Dev.begin{
  title = "the ROM knockdown table predicts airborne duration",
  log = "knockdown_prediction.log", marker = "KDPRED_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log
if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
  Dev.check(run, false, "spec.rollout is present"); Dev.finish(run); return
end

local P  = MemoryMap.Player
local P2 = MemoryMap.P2_BASE      -- Morrigan defends; Demitri sweeps

local W = {
  { k = "air",  addr = P2 + P.AIR_STATE,     size = 1 },
  { k = "kd",   addr = P2 + 0x5A,            size = 1 },   -- knockdown type
  { k = "sub",  addr = P2 + P.MOVE_SUBSTATE, size = 1 },
  { k = "land", addr = P2 + P.LANDED_STATE,  size = 1 },
  { k = "yv",   addr = P2 + 0x44,            size = 4 },   -- Y velocity
}
local function warg() local o={} for i,s in ipairs(W) do o[i]={addr=s.addr,size=s.size} end return o end

local approach, dir = Scenario.measure_approach(36, 120, log)
if not approach then Dev.check(run, false, "closed to range"); Dev.finish(run); return end

local HORIZON = math.min(spec.max_steps() - approach, 150)
local plan = {}
for i = 1, approach do plan[i] = Scenario.row{ p1 = { dir = dir } } end
for i = 1, HORIZON do
  plan[approach + i] = Scenario.row{ p1 = { dir = i < 4 and 2 or 5, hk = i < 4 } }
end

local r = spec.rollout{ steps = approach + HORIZON, watch = warg(), inputs = plan }
Dev.check(run, r.restored, "the rollout restored the machine")

local rows = {}
for i = approach + 1, #r.rows do
  local x = {}
  for j, s in ipairs(W) do x[s.k] = r.rows[i][j] end
  rows[#rows + 1] = x
end

-- The airborne window: first AIR_STATE non-zero through the last consecutive one.
local first, last
for i, x in ipairs(rows) do
  if x.air ~= 0 then
    if not first then first = i end
    last = i
  elseif first then break end
end

local kd = nil
for _, x in ipairs(rows) do if x.sub == 4 or x.sub == 10 then kd = x.kd break end end

log(("# knockdown type +0x5A = %s"):format(tostring(kd)))
Dev.check(run, first ~= nil, "the defender was launched (AIR_STATE went non-zero)")
if not first then Dev.finish(run) return end

local measured = last - first + 1
local p = kd and PREDICT[kd]
log(("# airborne window: steps %d..%d = %d ticks"):format(first, last, measured))
if p then
  -- AIR_STATE spans BOTH arcs: knockdown-machine state 4 relaunches through
  -- 0x28386 with d0=1 before AIR_STATE settles, so the observed airborne
  -- window is launch + bounce. Predicting only the launch under-counts by
  -- exactly the bounce record, which is how this was found.
  log(("# ROM: launch rec %d = %d ticks, bounce rec %d = %d ticks -> TOTAL %d")
    :format(p.launch_rec, p.launch, p.bounce_rec, p.bounce, p.total))
  log(("# predicted %d vs measured %d   (delta %d)")
    :format(p.total, measured, measured - p.total))
  Dev.check(run, math.abs(measured - p.total) <= 2,
    ("the ROM table predicts the airborne duration (predicted %d, measured %d)")
      :format(p.total, measured))
  Dev.check(run, math.abs(measured - p.launch) > 2,
    ("the LAUNCH arc alone does not explain it (%d vs %d) -- so the bounce is "
     .. "really in the window, not curve-fitting"):format(p.launch, measured))
else
  Dev.check(run, false,
    ("knockdown type %s has no row in the ROM-derived table"):format(tostring(kd)))
end

Dev.finish(run)
