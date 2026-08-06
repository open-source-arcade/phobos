--[[
  The tech roll: does Morrigan roll, and when is she actionable again?

  Companion to verify_knockdown_prediction.lua (airborne phase, verified 45
  ticks) and verify_knockdown_animation.lua (the no-tech pose). This one
  covers what happens AFTER she stops bouncing -- the part the earlier runs
  left open, because the knockdown machine hands off to a different machine.

  THE CHAIN, from the ROM (docs/dasm/roll.asm):

    knockdown state 6  landing from the bounce
      0x024C52  bsr GroundRollCheck (0x27D1A)
                  +0x26 = TIMER_<variant>[GET_HIT_TYPE]   <- the down-time
                  variant picked by +0x1A8 and ROLL_DIRECTION
    knockdown state 8  0x024CA4
      +0x26 -= 1 each tick; Set_Player_Roll_Data polled EVERY tick
      at zero: bsr 0x27D52 -> ACTION_STATE = 0x02020200, MOVE_SUBSTATE = 10
               (the longword write also zeroes +0x007, so the next machine
                enters at phase 0 -- that is why LANDED_STATE is not 8 there)
    MOVE_SUBSTATE 10   0x024E5C
      PURSUIT_COUNT += 1, then jmp Roll_Handlers[CHAR_ID]  (0x0BD47A)
      Morrigan (id 5) -> 0x039112, its own 4-phase machine on +0x007:
        phase 0  ROLL_DIRECTION == 0 -> anim 0x44, phase 2      (no roll)
                 ROLL_DIRECTION  > 0 -> anim 0x45, phase 4, Xvel -6.00
                 ROLL_DIRECTION  < 0 -> anim 0x47, phase 4, Xvel +6.00
        phase 4  waits on +0x23, then +0x26 = 0x18 (24), applies FACING to Xvel
        phase 6  slides 24 ticks, then anim 0x46, phase 2
        phase 2  when the animation ends: ACTION_STATE = 0x02020400,
                 REVERSAL(+0x174) = 5

  WHAT THIS MEASURES, AND WHY IT IS NOT A GUESS

  "Actionable" is deliberately NOT read off 0x02020400. memory-map.lua's
  comment calls that value "hit" and 0x02020200 "waking", which is the
  opposite polarity to where the ROM writes them (0x02020200 on the way IN to
  the downed state, 0x02020400 at the END of getup beside a reversal timer).
  Rather than pick a side by reasoning, this reports BOTH:

    - Status 1 (+0x004) returning to 0x00 "Normal", the published 11-entry
      state table -- the unambiguous back-to-neutral signal.
    - the tick 0x02020400 lands (+0x006 == 0x04).

  If they differ, the gap is the answer to which one means actionable.

  TWO ROLLOUTS, and the control is free. Run A drives P1's sweep and gives P2
  no input at all; run B is byte-identical except P2 mashes from after the
  launch tick. Same start state, same attacker plan, so any difference is the
  roll. Run A also tells us whether the dummy rolls on its OWN -- if P2 is
  CPU-controlled (+0x3B4 non-zero) Set_Player_Roll_Data takes the RNG path at
  0x0298A6 instead of the input path, and every entry of random_roll_table is
  non-zero, so a CPU dummy ALWAYS rolls. That would make run A not a control,
  and the probe says so rather than reporting a clean pair.

    lemalta test --alongside --lua scripts/probes/wakeup/verify_roll_timeline.lua \
      --log roll_timeline.log --marker ROLL_DONE --timeout 300

  EXPECT, from the run sitting beside this file --
  scripts/probes/wakeup/roll_timeline.log, dated 2026-08-02:

    SUMMARY: 23 passed, 0 failed

  and these figures, three rollouts from one savestate after an approach that
  closed the gap 174 -> 36 in 47 ticks:

    down-time (landing -> MOVE_SUBSTATE 10):  A 10   B 9   C 9
    ROM tables for hit type 73:  no-roll 10   roll 9 / 9
    ROLL_DIRECTION:  mash away -> 255    mash toward -> 1
    roll animation:  away -> 0x47   toward -> 0x45   (run A -> 0x44, no roll)
    slide:           away 23 ticks  toward 24 ticks  (ROM 0x18 = 24)
    landing -> 0x02020400:  no-roll 36   away 55   toward 56

  THE NON-VACUITY CHECKS ARE THE THREE `launched and landed` GATES, one per
  run, plus `run A entered the no-roll getup block 0x44`. That last one is what
  makes run A a control at all: had A entered 0x45/0x47 the dummy rolled by
  itself and every A-versus-B comparison below is meaningless. A run where
  nothing connected reports `never landed` and exits rather than reporting
  three tidy zeroes.

  TWO CLAIMS ABOVE THAT THE LOG CONTRADICTS. THE LOG WINS.

  1. Status 1 (+0x004) returning to 0x00 "Normal" is described above as the
     unambiguous back-to-neutral signal. IT NEVER FIRES. The run reports
     `landing -> Status1 Normal: no-roll nil   away nil   toward nil`, and
     docs/wakeup-decoded.md §11 confirms +0x004 stays 0x02 throughout all
     three runs, so it is NOT a usable signal. The behavioural evidence
     favours 0x02020400 instead: in B and C, Morrigan -- who is mashing --
     acts (+0x006 -> 0x0A) 2-3 ticks after it and never before. Expect the
     Status1 column to be nil; that is not a failure.

  2. The opening line calls verify_knockdown_prediction's airborne phase
     "verified 45 ticks". §12 retracts that -- 45 is the launch arc alone and
     the real airborne total is 56. Nothing here depends on it (everything is
     anchored on the landing), but do not carry the 45 forward.

  AND THE 36 / 55 / 56 FIGURES ARE THE INSTRUMENT, NOT THE GAME. [MEASURED],
  docs/wakeup-decoded.md, "The 36 / 55 figures were the instrument, and are
  now 38 / 57": this probe samples once per DRAWN frame and stops at the end
  of the recovery ANIMATION -- two separate one-tick under-counts in the same
  direction, neither visible as a total that looks odd. On the tick clock
  verify_actionable_total.lua measures 38 (no roll) and 57 (rolling), built as
  `down timer + measured machine` (10 + 28, 9 + 48) rather than fitted to a
  model. Every RELATIVE check in this file still holds -- rolling costs ~19-20
  ticks, away and toward agree to within 1 -- so REPRODUCE 36/55/56 here, and
  quote 38/57 anywhere the absolute number matters.

  FAIL LOOKS LIKE: `run A ... did NOT enter block 0x44` -- the dummy rolled on
  its own, and the first two log lines (+0x3B4, +0x11B) say which branch of
  Set_Player_Roll_Data was reachable. Away and toward returning the SAME
  ROLL_DIRECTION means the direction bits are not reaching 0x029896 and the
  mash is not landing. A down-time of 10 in run B or C means the roll tables
  are not being selected. An away-vs-toward delta above 1 tick is the one
  result the ROM says cannot happen -- the two branches differ only in
  animation id and the sign of X velocity -- so it is a real finding, not
  sampling noise.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Scenario = require 'scripts.dev.scenario'

-- GENERATED from ROM 0x28BE0 (data view), 96 entries by GET_HIT_TYPE
local TIMER_NO_ROLL = {
  [0]=10, [1]=10, [2]=10, [3]=7, [4]=10, [5]=10, [6]=10, [7]=10, [8]=10, [9]=10, [10]=10, [11]=10,
  [12]=10, [13]=10, [14]=10, [15]=10, [16]=10, [17]=10, [18]=10, [19]=10, [20]=10, [21]=10, [22]=10, [23]=10,
  [24]=10, [25]=10, [26]=10, [27]=10, [28]=10, [29]=10, [30]=10, [31]=10, [32]=10, [33]=10, [34]=10, [35]=10,
  [36]=10, [37]=10, [38]=10, [39]=10, [40]=10, [41]=10, [42]=10, [43]=10, [44]=10, [45]=10, [46]=10, [47]=10,
  [48]=10, [49]=10, [50]=10, [51]=10, [52]=10, [53]=10, [54]=10, [55]=10, [56]=10, [57]=10, [58]=10, [59]=10,
  [60]=10, [61]=10, [62]=10, [63]=10, [64]=10, [65]=10, [66]=10, [67]=10, [68]=10, [69]=10, [70]=10, [71]=10,
  [72]=10, [73]=10, [74]=10, [75]=10, [76]=10, [77]=10, [78]=10, [79]=10, [80]=10, [81]=10, [82]=10, [83]=10,
  [84]=10, [85]=10, [86]=10, [87]=10, [88]=10, [89]=10, [90]=10, [91]=10, [92]=10, [93]=10, [94]=10, [95]=10,
}
-- GENERATED from ROM 0x28C40 (data view) -- roll, +0x1A8 clear
local TIMER_ROLL_A = {
  [0]=9, [1]=9, [2]=9, [3]=6, [4]=9, [5]=9, [6]=9, [7]=9, [8]=9, [9]=9, [10]=9, [11]=9,
  [12]=9, [13]=9, [14]=9, [15]=9, [16]=9, [17]=9, [18]=9, [19]=9, [20]=9, [21]=9, [22]=9, [23]=9,
  [24]=9, [25]=9, [26]=9, [27]=9, [28]=9, [29]=9, [30]=9, [31]=9, [32]=9, [33]=9, [34]=9, [35]=9,
  [36]=9, [37]=9, [38]=9, [39]=9, [40]=9, [41]=9, [42]=9, [43]=9, [44]=9, [45]=9, [46]=9, [47]=9,
  [48]=9, [49]=9, [50]=9, [51]=9, [52]=9, [53]=9, [54]=9, [55]=9, [56]=9, [57]=9, [58]=9, [59]=9,
  [60]=9, [61]=9, [62]=9, [63]=9, [64]=9, [65]=9, [66]=9, [67]=9, [68]=9, [69]=9, [70]=9, [71]=9,
  [72]=9, [73]=9, [74]=9, [75]=9, [76]=9, [77]=9, [78]=9, [79]=9, [80]=9, [81]=9, [82]=9, [83]=9,
  [84]=9, [85]=9, [86]=9, [87]=9, [88]=9, [89]=9, [90]=9, [91]=9, [92]=9, [93]=9, [94]=9, [95]=9,
}
-- GENERATED from ROM 0x28CA0 (data view) -- roll, +0x1A8 set
local TIMER_ROLL_B = {
  [0]=9, [1]=9, [2]=9, [3]=2, [4]=9, [5]=9, [6]=9, [7]=9, [8]=9, [9]=9, [10]=9, [11]=9,
  [12]=9, [13]=9, [14]=9, [15]=9, [16]=9, [17]=9, [18]=9, [19]=9, [20]=9, [21]=9, [22]=9, [23]=9,
  [24]=9, [25]=9, [26]=9, [27]=9, [28]=9, [29]=9, [30]=9, [31]=9, [32]=9, [33]=9, [34]=9, [35]=9,
  [36]=9, [37]=9, [38]=9, [39]=9, [40]=9, [41]=9, [42]=9, [43]=9, [44]=9, [45]=9, [46]=9, [47]=9,
  [48]=9, [49]=9, [50]=9, [51]=9, [52]=9, [53]=9, [54]=9, [55]=9, [56]=9, [57]=9, [58]=9, [59]=9,
  [60]=9, [61]=9, [62]=9, [63]=9, [64]=9, [65]=9, [66]=9, [67]=9, [68]=9, [69]=9, [70]=9, [71]=9,
  [72]=9, [73]=9, [74]=9, [75]=9, [76]=9, [77]=9, [78]=9, [79]=9, [80]=9, [81]=9, [82]=9, [83]=9,
  [84]=9, [85]=9, [86]=9, [87]=9, [88]=9, [89]=9, [90]=9, [91]=9, [92]=9, [93]=9, [94]=9, [95]=9,
}
-- GENERATED: Morrigan (char id 5) hurt-anim blocks for the roll/getup ids,
-- table 0x17AEA2 reached through 0x0BCF7A[5*4]
local RANIM = {
  [0x44] = { block = 0x17B504, frames = 7, ticks = 25, what = "getup, no roll" },
  [0x45] = { block = 0x17B5AC, frames = 4, ticks =  9, what = "roll toward" },
  [0x46] = { block = 0x17B66C, frames = 5, ticks = 20, what = "roll recovery" },
  [0x47] = { block = 0x17B60C, frames = 4, ticks =  9, what = "roll away" },
}
-- 0x03919A: move.b #0x18, 0x26(a6) -- the slide, in ticks
local ROLL_SLIDE_TICKS = 0x18

local run = Dev.begin{
  title = "the tech roll: Morrigan's timeline back to neutral",
  log = "roll_timeline.log", marker = "ROLL_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log
if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
  Dev.check(run, false, "spec.rollout is present"); Dev.finish(run); return
end

local P  = MemoryMap.Player
local P2 = MemoryMap.P2_BASE

-- Which branch of Set_Player_Roll_Data can even run. Read live, reported
-- either way: a CPU-controlled dummy takes the RNG path and rolls on its own,
-- which would make run A not a control.
local lock   = memory.readbyte(P2 + P.INPUT_LOCK_2)   -- +0x3B4
local norollf = memory.readbyte(P2 + 0x11B)           -- Disable Ground-Roll
log(("# P2 +0x3B4 (INPUT_LOCK_2) = %d -> Set_Player_Roll_Data takes the %s path")
  :format(lock, lock ~= 0 and "CPU/RNG (0x0298A6)" or "input (0x029880)"))
log(("# P2 +0x11B (Disable Ground-Roll) = %d%s")
  :format(norollf, norollf ~= 0 and "  *** rolls are DISABLED, the routine returns early ***" or ""))

local W = {
  { k = "sub",  addr = P2 + P.MOVE_SUBSTATE, size = 1 },  -- +0x140
  { k = "lst",  addr = P2 + P.LANDED_STATE,  size = 1 },  -- +0x007
  { k = "roll", addr = P2 + P.ROLL_DIRECTION,size = 1 },  -- +0x00A
  { k = "t26",  addr = P2 + 0x026,           size = 1 },  -- down-time / slide
  { k = "anim", addr = P2 + P.ANIM_FRAME_PTR,size = 4 },  -- +0x01C
  { k = "air",  addr = P2 + P.AIR_STATE,     size = 1 },  -- +0x038
  { k = "st1",  addr = P2 + 0x004,           size = 1 },  -- Status 1
  { k = "as",   addr = P2 + 0x006,           size = 1 },  -- ACTION_SUB_STATE
  { k = "f186", addr = P2 + 0x186,           size = 1 },  -- Ground Roll Flag
  { k = "hit",  addr = P2 + P.GET_HIT_TYPE,  size = 1 },  -- +0x054
}
local function warg() local o={} for i,s in ipairs(W) do o[i]={addr=s.addr,size=s.size} end return o end

local approach, dir = Scenario.measure_approach(36, 120, log)
if not approach then Dev.check(run, false, "closed to range"); Dev.finish(run); return end

-- P1 walks in, then sweeps. P2's plan is filled in per run.
log(("# spec.max_steps() = %d, approach = %d"):format(spec.max_steps(), approach))
local HORIZON = math.min(spec.max_steps() - approach, 240)
-- `dir` walks P1 TOWARD P2, so the same numeric direction walks P2 AWAY from
-- P1, and the mirror walks P2 toward. Derived from the measured approach
-- direction rather than a facing byte, per Scenario.toward's warning.
local DIR_AWAY   = dir
local DIR_TOWARD = (dir == 6) and 4 or 6

local function build_plan(p2_from, p2_dir)
  local plan = {}
  for i = 1, approach do plan[i] = Scenario.row{ p1 = { dir = dir } } end
  for i = 1, HORIZON do
    local p1 = { dir = i < 4 and 2 or 5, hk = i < 4 }
    local p2 = nil
    if p2_from and i >= p2_from then
      -- Mash: a direction held plus a button toggled every other tick, so
      -- +0x126 (INPUT_PRESSED) sees a fresh press, which the input branch of
      -- Set_Player_Roll_Data requires.
      p2 = { dir = p2_dir, lp = (i % 2 == 0) }
    end
    plan[approach + i] = Scenario.row{ p1 = p1, p2 = p2 }
  end
  return plan
end

local function collect(r)
  local rows = {}
  for i = approach + 1, #r.rows do
    local x = {}
    for j, s in ipairs(W) do x[s.k] = r.rows[i][j] end
    rows[#rows + 1] = x
  end
  return rows
end

-- Everything downstream is measured from the SECOND landing (the end of the
-- bounce), because that is where GroundRollCheck runs. Gate on the game's own
-- AIR_STATE rather than a settle count.
local function analyse(tag, rows)
  local a = { tag = tag }
  local launched, air_runs = nil, 0
  local prev_air = nil
  for i, x in ipairs(rows) do
    if x.air ~= 0 and not launched then launched = i end
    if prev_air ~= nil and prev_air ~= 0 and x.air == 0 then
      air_runs = air_runs + 1
      if air_runs == 1 then a.land1 = i end
      if air_runs == 2 then a.land2 = i end
    end
    prev_air = x.air
  end
  a.launched = launched
  -- The final landing is where the down-timer is loaded; if the bounce never
  -- happened, fall back to the first landing and say so.
  a.landed = a.land2 or a.land1
  if not a.landed then return a end

  a.hit = rows[a.landed].hit
  -- The down-time, measured as the LENGTH of the countdown rather than the
  -- first value sampled. The first sample is sampling-phase dependent (run A
  -- read 9 for a table value of 10), but the span from the landing to the
  -- MOVE_SUBSTATE 10 handoff is exactly the number of ticks state 8 ran.
  for i = a.landed, math.min(a.landed + 3, #rows) do
    if rows[i].t26 ~= 0 then a.t26_first = rows[i].t26 break end
  end
  for i = a.landed, #rows do
    if rows[i].roll ~= 0 then a.roll_dir = rows[i].roll; a.roll_at = i break end
  end
  for i = a.landed, #rows do
    if rows[i].sub == 10 then a.substate10_at = i; a.down_ticks = i - a.landed break end
  end
  for i = a.landed, #rows do
    if rows[i].f186 ~= 0 then a.f186_at = i break end
  end
  -- Which getup/roll animation block was entered, from the ROM blocks.
  for i = a.landed, #rows do
    for id, an in pairs(RANIM) do
      if rows[i].anim >= an.block and rows[i].anim < an.block + an.frames * 0x18 then
        a.anims = a.anims or {}
        if not a.anims[id] then a.anims[id] = i end
      end
    end
  end
  -- Back to neutral: Status 1 returns to 0x00 "Normal".
  for i = a.landed, #rows do
    if rows[i].st1 == 0x00 then a.neutral_at = i break end
  end
  -- The 0x02020400 write: Status 1 still 0x02, ACTION_SUB_STATE becomes 0x04.
  for i = a.landed, #rows do
    if rows[i].st1 == 0x02 and rows[i].as == 0x04 then a.act0400_at = i break end
  end
  return a
end

-- The raw sequence around the landing. Two numbers came back off-by-one from
-- what the ROM tables say (+0x26 loaded, and the slide reload never showing
-- its literal value), and both are consistent with the watch sampling AFTER
-- the state machine ran that tick. That is a claim about the instrument, so
-- print the actual ticks instead of correcting for it.
local function trace(tag, rows, from, n)
  log(("# trace %s  (step: lst sub t26 roll air st1/as anim)"):format(tag))
  local line = {}
  for i = from, math.min(from + n, #rows) do
    local x = rows[i]
    line[#line+1] = ("%d:%d/%d/%d/%d/%d/%02X%02X"):format(i, x.lst, x.sub, x.t26, x.roll, x.air, x.st1, x.as)
    if #line == 8 then log("#   " .. table.concat(line, "  ")); line = {} end
  end
  if #line > 0 then log("#   " .. table.concat(line, "  ")) end
end

local function report(a)
  log(("# --- %s"):format(a.tag))
  if not a.landed then log("#   never landed"); return end
  log(("#   launched %s, landings at %s / %s (measuring from %d)")
    :format(tostring(a.launched), tostring(a.land1), tostring(a.land2), a.landed))
  log(("#   GET_HIT_TYPE = %d   +0x26 first seen = %s   down-time = %s ticks   ROLL_DIRECTION = %s (at %s)")
    :format(a.hit, tostring(a.t26_first), tostring(a.down_ticks), tostring(a.roll_dir), tostring(a.roll_at)))
  log(("#   MOVE_SUBSTATE 10 at %s   +0x186 (Ground Roll Flag) at %s")
    :format(tostring(a.substate10_at), tostring(a.f186_at)))
  for id, at in pairs(a.anims or {}) do
    log(("#   entered anim 0x%02X (%s, ROM %d ticks) at step %d")
      :format(id, RANIM[id].what, RANIM[id].ticks, at))
  end
  local function span(x) return x and (x - a.landed) or nil end
  log(("#   landing -> 0x02020400 : %s ticks    landing -> Status1 Normal : %s ticks")
    :format(tostring(span(a.act0400_at)), tostring(span(a.neutral_at))))
end

-- ---------------------------------------------------------------- run A
local rA = spec.rollout{ steps = approach + HORIZON, watch = warg(), inputs = build_plan(nil) }
Dev.check(run, rA.restored, "run A restored the machine")
local rowsA = collect(rA)
local A = analyse("run A: control, P2 gives NO input", rowsA)
Dev.check(run, A.landed ~= nil, "run A: the defender launched and landed")
if not A.landed then Dev.finish(run); return end
report(A)
trace("A", rowsA, A.landed - 2, 48)

-- ------------------------------------------------------- runs B and C
-- Mash from just after the launch, never before: holding a direction while
-- the sweep is still active would BLOCK it and there would be no knockdown.
local mash_from = (A.launched or 1) + 2
log(("# rolling runs mash P2 from step %d (launch was %s); away = dir %d, toward = dir %d")
  :format(mash_from, tostring(A.launched), DIR_AWAY, DIR_TOWARD))

local function rolling_run(tag, p2_dir)
  local r = spec.rollout{ steps = approach + HORIZON, watch = warg(),
                          inputs = build_plan(mash_from, p2_dir) }
  Dev.check(run, r.restored, tag .. " restored the machine")
  local rows = collect(r)
  local a = analyse(tag, rows)
  Dev.check(run, a.landed ~= nil, tag .. ": the defender launched and landed")
  if a.landed then report(a); trace(tag, rows, a.landed - 2, 60) end
  return a, rows
end

local B, rowsB = rolling_run("run B: mash AWAY", DIR_AWAY)
local C, rowsC = rolling_run("run C: mash TOWARD", DIR_TOWARD)
if not (B.landed and C.landed) then Dev.finish(run); return end

-- ---------------------------------------------------------------- verdicts
--
-- Every check below can fail against a real alternative, and several would
-- fail loudly if the decode were wrong rather than passing quietly.

-- 1. Both rolls actually happened, and in the direction that was MASHED.
--    0x029892/0x02989C: the input branch sets +1 then negates it when the
--    direction bit is clear, so away and toward must land on DIFFERENT signs.
--    If they came back equal, the input is not reaching the branch at all.
for _, a in ipairs({ B, C }) do
  Dev.check(run, (a.roll_dir or 0) ~= 0,
    ("%s set ROLL_DIRECTION (got %s); if 0, +0x3B4=%d and +0x11B=%d say which "
     .. "branch of Set_Player_Roll_Data was reachable"):format(a.tag, tostring(a.roll_dir), lock, norollf))
  Dev.check(run, a.substate10_at ~= nil, a.tag .. " reached MOVE_SUBSTATE 10 (Roll_Handlers dispatch)")
end
log(("# ROLL_DIRECTION:  mash away -> %s    mash toward -> %s")
  :format(tostring(B.roll_dir), tostring(C.roll_dir)))
Dev.check(run, (B.roll_dir or 0) ~= (C.roll_dir or 0),
  "mashing away and mashing toward produced DIFFERENT roll directions -- if "
  .. "they matched, the direction bits are not reaching 0x029896")

-- 2. Each direction takes its own branch of Morrigan's phase 0, and those
--    write different animation blocks: 0x45 toward, 0x47 away (0x039142 /
--    0x03915E). Assert the pairing, which a sign error would break.
if A.anims then
  Dev.check(run, A.anims[0x44] ~= nil,
    "run A entered the no-roll getup block 0x44 -- if it entered 0x45/0x47 the "
    .. "dummy rolled on its own and run A is NOT a control")
end
local function anim_of(a)
  if not a.anims then return nil end
  if a.anims[0x45] then return 0x45 end
  if a.anims[0x47] then return 0x47 end
  return nil
end
local animB, animC = anim_of(B), anim_of(C)
log(("# roll animation:  away -> %s    toward -> %s")
  :format(animB and ("0x%02X"):format(animB) or "none",
          animC and ("0x%02X"):format(animC) or "none"))
Dev.check(run, animB ~= nil and animC ~= nil,
  "both rolling runs entered a ROLL animation block, not the getup 0x44")
Dev.check(run, animB ~= animC,
  "away and toward played DIFFERENT roll animations, as 0x039126 branches")

-- 3. The down-time matches the table GroundRollCheck selects. The no-roll and
--    roll tables differ by exactly one tick here (10 vs 9), so this only has
--    force because the two runs are otherwise identical -- and because it is
--    measured as the countdown's LENGTH, which the first-sample value is not.
log(("# down-time (landing -> MOVE_SUBSTATE 10):  A %s   B %s   C %s")
  :format(tostring(A.down_ticks), tostring(B.down_ticks), tostring(C.down_ticks)))
log(("# ROM tables for hit type %d:  no-roll %s   roll %s / %s")
  :format(A.hit, tostring(TIMER_NO_ROLL[A.hit]), tostring(TIMER_ROLL_A[A.hit]), tostring(TIMER_ROLL_B[A.hit])))
Dev.check(run, A.down_ticks == TIMER_NO_ROLL[A.hit],
  ("run A's down-time was TIMER_NO_ROLL[%d] = %s (got %s)")
    :format(A.hit, tostring(TIMER_NO_ROLL[A.hit]), tostring(A.down_ticks)))
for _, a in ipairs({ B, C }) do
  Dev.check(run, a.down_ticks == TIMER_ROLL_A[a.hit] or a.down_ticks == TIMER_ROLL_B[a.hit],
    ("%s's down-time came from a ROLL table (%s/%s), not the no-roll %s (got %s)")
      :format(a.tag, tostring(TIMER_ROLL_A[a.hit]), tostring(TIMER_ROLL_B[a.hit]),
              tostring(TIMER_NO_ROLL[a.hit]), tostring(a.down_ticks)))
end

-- 3b. The ROM says away and toward differ ONLY in animation id and the sign of
--     X velocity -- same down-time, same 24-tick slide, same 0x46 recovery. So
--     their totals must MATCH. This is the check that would catch a real
--     asymmetry, and equally stops a 1-tick sampling artefact being reported
--     as one.
if B.down_ticks and C.down_ticks then
  Dev.check(run, B.down_ticks == C.down_ticks,
    "away and toward had the same down-time, as the ROM requires")
end

-- 4. The slide is 24 ticks, straight from 0x03919A. The first version of this
--    looked for the literal 0x18 and never found it, because the watch samples
--    AFTER the tick's decrement. So find the RELOAD (the value jumping up) and
--    count the countdown, which does not depend on catching the initial value.
local function slide_span(a, rows)
  if not a.substate10_at then return nil end
  local reload_at, peak = nil, 0
  for i = a.substate10_at + 1, #rows do
    if rows[i].t26 > rows[i-1].t26 and rows[i].t26 > 10 then reload_at = i; peak = rows[i].t26 break end
  end
  if not reload_at then return nil end
  local n = 0
  for i = reload_at, #rows do
    if rows[i].t26 ~= 0 then n = n + 1 else break end
  end
  return n, reload_at, peak
end
for _, pair in ipairs({ { B, rowsB }, { C, rowsC } }) do
  local a, rows = pair[1], pair[2]
  local n, at, peak = slide_span(a, rows)
  if n then
    log(("# %s: +0x26 reloaded (seen as %d) at step %d, counted down over %d ticks")
      :format(a.tag, peak, at, n))
    Dev.check(run, math.abs(n - ROLL_SLIDE_TICKS) <= 1,
      ("%s slide ran %d ticks against the ROM's %d (0x03919A)"):format(a.tag, n, ROLL_SLIDE_TICKS))
  else
    log(("# %s: no +0x26 reload seen -- the slide phase was not entered"):format(a.tag))
  end
end

-- 5. THE HEADLINE. The wiki says rolling leaves you on the ground LONGER.
--    Reported against both signals, because which one means "actionable" is
--    exactly what memory-map.lua and the ROM disagree about.
local function spans(a)
  return a.act0400_at and (a.act0400_at - a.landed), a.neutral_at and (a.neutral_at - a.landed)
end
local a4, an = spans(A)
local b4, bn = spans(B)
local c4, cn = spans(C)
log(("# landing -> 0x02020400:  no-roll %s   away %s   toward %s"):format(tostring(a4), tostring(b4), tostring(c4)))
log(("# landing -> Status1 Normal: no-roll %s   away %s   toward %s"):format(tostring(an), tostring(bn), tostring(cn)))
if a4 and b4 then
  log(("# roll away costs %+d ticks against not rolling"):format(b4 - a4))
  Dev.check(run, b4 > a4,
    ("rolling away keeps Morrigan down LONGER than not rolling (%d vs %d) -- "
     .. "the wiki's claim, as a number"):format(b4, a4))
end
if a4 and c4 then
  log(("# roll toward costs %+d ticks against not rolling"):format(c4 - a4))
  Dev.check(run, c4 > a4,
    ("rolling toward keeps Morrigan down LONGER than not rolling (%d vs %d)"):format(c4, a4))
end
if b4 and c4 then
  log(("# away vs toward: %d vs %d ticks (delta %+d)"):format(b4, c4, c4 - b4))
  -- The rollout samples once per DRAWN frame, and the traces show occasional
  -- repeated values (a drawn frame that advanced no logic tick) -- which is
  -- why one slide read 23 and the other 24 for the same ROM constant. So a
  -- 1-tick gap here is the instrument, not the game: the ROM gives the two
  -- directions identical durations. Allow 1, fail on more.
  Dev.check(run, math.abs(c4 - b4) <= 1,
    ("away and toward take the same time to within sampling noise (%d vs %d); "
     .. "the ROM branches differ only in animation id and X-velocity sign"):format(b4, c4))
end

Dev.finish(run)
