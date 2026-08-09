--[[
  CAN A PLAYER BE CROUCHING AND AIRBORNE ON THE SAME TICK?

  The question is not academic. scripts/state/body-lane.lua draws ONE 3px row
  for the body vocabulary because the bottom band affords exactly two more
  legend chips, and a proposal exists to make that row a POSTURE lane --
  standing / crouching / airborne, one chip, three colours -- on the premise
  that crouch and airborne never overlap. If they DO overlap, that lane is not
  one property with three values, it is two booleans fighting over a row, and
  it needs a precedence rule that has to be DECIDED rather than assumed.

  THE TWO BYTES, both owned by scripts/state/memory-map.lua and neither
  restated here:

      IS_CROUCHING  (+0x121)  scripts/state/stance.lua,   `~= 0`
      AIR_STATE     (+0x038)  scripts/state/airborne.lua, `~= 0`

  `Stance.contradiction(air, crouch)` is ALREADY the predicate for "both set",
  and this probe calls it rather than re-deriving `a ~= 0 and c ~= 0`. That is
  deliberate: stance.lua exposed it precisely so a probe could FAIL on it, and
  a probe that re-implements the test is testing its own copy.

  ----------------------------------------------------------------------------
  WHAT THE ROM PREDICTS, BEFORE THE RUN  `[ROM 2026-08-08]`
  ----------------------------------------------------------------------------

  Not "they never overlap". The ROM predicts they overlap in ONE family of
  cases and not in the others, and the split is readable in three routines:

  1. A JUMP CLEARS THE CROUCH BYTE, so jump-airborne is exclusive with crouch.
     The shared takeoff clears +0x121 at 0x022A44 and Anakaris's own machine
     clears it at 0x0267C8 -- the two paths stance.lua found.

  2. A LAUNCH DOES NOT. `SetSubstate_04_1` (0x0239A8), the knockdown arm of the
     hit-reaction block, was read instruction by instruction:

         0x0239A8  move.b #4,$140(a6)     ; MOVE_SUBSTATE := 4 (knockdown)
         0x0239AE  move.b #0,$14e(a6)
         0x0239B4  move.b $18b(a6),$0f(a6)
         0x0239BA  move.b #$FF,$38(a6)    ; AIR_STATE := 0xFF -- LAUNCHED
         0x0239C0  clr.b  $190(a6)
         0x0239C4  clr.b  $173(a6)
         0x0239C8  clr.b  $146(a6)
         0x0239CC  clr.b  $11b(a6)
         0x0239D0  addq.b #1,$145(a6)
         ...                              ; GET_HIT_TYPE, then the anim
         0x0239FC  bra.w  SetHurtAnimationById

     Four fields cleared and +0x121 is not one of them. `SetHurtAnimationById`
     (0x027EC0) only loads an animation record -- it does not touch the byte
     either. So whatever the crouch byte held when the hit landed, it still
     holds while AIR_STATE is 0xFF.

  3. NOTHING RE-DERIVES IT WHILE AIRBORNE. `Neutral_RederiveCrouchFromInput`
     (0x028F1C) is the routine that rebuilds +0x121 from the stick, and it is
     gated OUT when airborne, four instructions earlier:

         0x028F0E  tst.b  $38(a6)         ; AIR_STATE
         0x028F12  bne.b  0x028F34        ; -> rts, without touching +0x121
         0x028F14  clr.b  $07(a6)
         0x028F1C  clr.b  $100(a6)
         0x028F20  clr.b  $121(a6)        ; only reached on the GROUND
         0x028F24  btst   #2,$123(a6)     ; DOWN held?
         0x028F30  addq.b #1,$121(a6)

     So a crouch byte carried into the air is not corrected in the air. It
     survives until the landing runs this.

  A mechanical sweep of the code view agrees with the hand read: of the 46
  `move.b #$FF,$38(a6)` sites in the image, the ones in the hit-reaction block
  (0x0239BA, 0x023A20, 0x023A9E..0x025C72) have no `clr.b $121(a6)` anywhere
  near them, and only 9 of 283 non-zero AIR_STATE writes have one within 24
  bytes. (That 46 is an UPPER BOUND and deliberately larger than the 39 in
  airborne.lua -- this sweep does not exclude the object bank, which shares the
  player struct's shape. It is used here only to show the ABSENCE of clears,
  which extra sites cannot manufacture.)

  SO THE PREDICTION IS A SHAPE, not a yes/no, and each half can fail on its
  own:

      jump lane          overlap == 0   (takeoff clears it)
      crouch lane        overlap == 0   (grounded, AIR_STATE 0 by construction)
      sweep-from-crouch  overlap  > 0   (launched with the crouch byte set)
      sweep-from-stand   overlap == 0   (the CONTROL: nothing to carry)

  The last two together are what make this measurement mean something. If the
  crouch lane and the stand lane BOTH overlap, the crouch byte is garbage in
  the air rather than carried, and that is a different finding.

  ----------------------------------------------------------------------------
  HOW THE CASES ARE DRIVEN, AND HOW EACH IS RECOGNISED
  ----------------------------------------------------------------------------

  P1 is the subject and P2 the aggressor -- the same sides
  scripts/probes/anim/verify_defender_lanes.lua uses, and the input driving is
  copied from it because that probe demonstrably lands its hits. P2's walk
  direction comes from RELATIVE X POSITION, never from a facing byte: two
  candidate facing addresses are recorded and neither is confirmed, and a probe
  that guesses wrong walks the aggressor away.

  CATEGORY IS TAKEN FROM MOVE_SUBSTATE (+0x140), which the game publishes, not
  from "row 90 should be a block by now":

      0x12 (18)  AIR BLOCK      -- chosen off AIR_STATE itself at 0x023954
      0x02       ground block   -- the other arm of that same test
      0x04       knockdown      -- the arm that writes AIR_STATE = 0xFF

  and LAUNCH is `Airborne.is_launched()` (`>= 0x80`), the module's own test,
  not `== 0xFF`.

  THE AIR-BLOCK LANE IS THE ONE THE BRIEF SINGLED OUT, because blockstun
  ASSIGNS +0x121 from the opponent (0x024AB2..0x024ACE) -- so an air block is
  the obvious place a non-zero crouch byte could appear on an airborne player.
  Reading the block handler settles what to expect and the run is what decides
  it: 0x023954 tests AIR_STATE and BRANCHES PAST every +0x121 write to
  0x023984, so the air arm should leave the byte alone, while the ground arm at
  0x02395A is the one that clears and re-assigns it. Predicted overlap 0. It is
  driven anyway, because that is a claim about a branch, and the branch is
  cheap to actually take.

  SAMPLING. spec.rollout's `watch` fires once per FRAME. A harness pins
  game_speed to 0, so there is no frameskip in this run and a frame is one
  tick -- but that is a property of the rig, not of the game, so the asymmetry
  is worth stating: an OBSERVED overlap is solid whatever the cadence, and a
  measured ZERO is only as good as the sampling. This probe's headline finding
  is a positive, so it does not lean on that; a null result here would need
  scripts/dev/recorder.lua's per-tick stream before it could be published as
  "never".

  NON-VACUITY IS A GATE, NOT A FOOTNOTE. Every category carries a floor, and if
  any floor is unmet the verdict line prints VERDICT SUPPRESSED and no
  exclusivity claim is made at all. Zero air-block ticks makes "never overlaps
  in an air block" a statement about nothing, and a probe whose joypad.set
  pressed nothing looks exactly like a game in which nothing happens.

  ----------------------------------------------------------------------------

    lemalta test vsavj --alongside \
      --lua scripts/probes/physics/investigate_posture_exclusivity.lua \
      --log posture_exclusivity.log --marker POSTURE_EXCL_DONE --timeout 900

  A PILOT FIRST is cheaper and is how this was developed -- three characters,
  the shared machine plus both known outliers, in about a fifth of the time:

    VSAV_POSTURE_CAST=demitri,anakaris,qbee lemalta test vsavj --alongside \
      --lua scripts/probes/physics/investigate_posture_exclusivity.lua \
      --log posture_exclusivity.log --marker POSTURE_EXCL_DONE --timeout 300

  Output lands beside this script:
  scripts/probes/physics/posture_exclusivity.log

  PASS looks like, exactly:

    * `# N catalogued savestates` FIRST, and N must not be 0. A 0 means the
      savestate library did not resolve and every number below is ABSENT rather
      than zero -- the exact failure that made verify_airborne_state report
      `0 ticks across 0 characters` on 2026-08-08.
    * one line per character per lane:
      `# 0x01 Demitri     sweep-crouch   air=41 crouch=118 overlap=33 launch=33 kd=33 airblk=0`
    * `# floors:` with every category at or above its floor. Any `UNMET` there
      turns the verdict into `VERDICT SUPPRESSED` and nothing may be concluded.
    * `# lane totals` showing overlap 0 for `jump`, `crouch` and `sweep-stand`,
      and overlap > 0 for `sweep-crouch`.
    * `# VERDICT: NOT EXCLUSIVE` with the overlapping lanes named, or
      `# VERDICT: EXCLUSIVE` with every lane at 0.
    * up to 20 `# overlap` sample lines, each carrying the character, the lane,
      the row, and BOTH bytes plus MOVE_SUBSTATE -- so the case is identifiable
      rather than merely counted.
    * `SUMMARY: 6 passed, 0 failed`

  A WRONG result is recognisable as one:

    * `overlap > 0` in the `jump` lane contradicts the takeoff clears at
      0x022A44 / 0x0267C8 and is a REAL finding: name the character, because it
      means that character's takeoff path is not one of the two stance.lua
      found.
    * `overlap > 0` in `sweep-stand` as well as `sweep-crouch` means the byte
      is NOT being carried from a crouch -- it is being written by something in
      the launch path this decode did not read, and the two lanes stop being a
      case and a control.
    * `launch=0` everywhere means no hit ever landed and the whole
      knockdown/air-block half of this run is vacuous -- the floors catch it and
      suppress the verdict.
    * `airblk=0` with `launch > 0` means hits landed but P1 was never airborne
      when one arrived: the air-block branch was never taken and nothing may be
      said about it, which is why it has its own floor rather than being folded
      into a total.
    * fewer than 3 characters measured fails outright.

  Characters with no savestate are skipped with a reason. Hidden slots
  (0x0B Random Select, 0x12 Dark Gallon, 0x18 Oboro) never block the sweep.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Airborne  = require 'scripts.state.airborne'
local Stance    = require 'scripts.state.stance'
local CHARS     = require 'scripts.utilities.game_memory'

local run = Dev.begin{
  title = "can IS_CROUCHING and AIR_STATE both be non-zero on one tick?",
  log = "posture_exclusivity.log", marker = "POSTURE_EXCL_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

if type(spec) ~= "table" or type(spec.rollout) ~= "function"
   or type(savestate.library_load) ~= "function" then
  Dev.check(run, false, "spec.rollout and savestate.library_load are both present")
  Dev.finish(run) return
end

local P  = MemoryMap.Player
local P1 = MemoryMap.P1_BASE
local P2 = MemoryMap.P2_BASE

-- MOVE_SUBSTATE values, named. The comments in memory-map.lua are the source:
-- 2 block, 4 knockdown, and 0x12 the air-block arm 0x023954 selects.
local SUB_GROUND_BLOCK, SUB_KNOCKDOWN, SUB_AIR_BLOCK = 0x02, 0x04, 0x12

-- Watch order is referenced by index below; keep the two in step.
local WATCH = {
  { addr = P1 + P.AIR_STATE,    size = 1 },  -- [1]
  { addr = P1 + P.IS_CROUCHING, size = 1 },  -- [2]
  { addr = P1 + P.MOVE_SUBSTATE, size = 1 }, -- [3]
}
local AIR, CROUCH, SUBSTATE = 1, 2, 3

-- A plan MUST be exactly `steps` rows: past the end nothing is staged and LIVE
-- input applies for the rest of the rollout (docs/harness.md section 4), which
-- is a rollout that completes and reports numbers that mean nothing.
local function plan(steps, fn)
  local rows = {}
  for i = 1, steps do
    local a, b = fn(i)
    rows[i] = { p1 = a or { dir = 5, buttons = {} },
                p2 = b or { dir = 5, buttons = {} } }
  end
  return rows
end

local function roll(steps, fn)
  if memory.readbyte(P1 + P.AIR_STATE) ~= 0 then
    return nil, "not grounded at the start (airborne savestate)"
  end
  local r = spec.rollout{ steps = steps, watch = WATCH, inputs = plan(steps, fn) }
  if not r.restored then return nil, "rollout did not restore" end
  return r
end

-- Totals. Per LANE, because the whole point is that the lanes are predicted to
-- differ -- one grand total would average the case into the control.
local LANES = { "jump", "crouch", "air-block", "sweep-crouch", "sweep-stand" }
local total = {}
for _, n in ipairs(LANES) do
  total[n] = { rows = 0, air = 0, crouch = 0, overlap = 0,
               launch = 0, kd = 0, airblk = 0, gndblk = 0, chars = 0 }
end
local census   = {}   -- AIR_STATE value -> count, every row of every lane
local samples  = {}   -- up to 20 identified overlap rows
local measured = 0

local function absorb(lane, r, id, name)
  local t = total[lane]
  local c = { air = 0, crouch = 0, overlap = 0,
              launch = 0, kd = 0, airblk = 0, gndblk = 0 }
  for i = 1, #r.rows do
    local a, cr, s = r.rows[i][AIR], r.rows[i][CROUCH], r.rows[i][SUBSTATE]
    census[a] = (census[a] or 0) + 1
    if Airborne.is_airborne(a)  then c.air    = c.air + 1 end
    if Stance.is_crouching(cr)  then c.crouch = c.crouch + 1 end
    if Airborne.is_launched(a)  then c.launch = c.launch + 1 end
    if s == SUB_KNOCKDOWN       then c.kd     = c.kd + 1 end
    if s == SUB_AIR_BLOCK       then c.airblk = c.airblk + 1 end
    if s == SUB_GROUND_BLOCK    then c.gndblk = c.gndblk + 1 end
    -- THE QUESTION, asked through stance.lua's own predicate rather than a
    -- copy of it, so a correction there reaches this probe.
    if Stance.contradiction(a, cr) then
      c.overlap = c.overlap + 1
      if #samples < 20 then
        samples[#samples + 1] = ("0x%02X %-11s %-12s row %3d  AIR=%#04x CROUCH=%d SUBSTATE=%#04x")
          :format(id, name, lane, i, a, cr, s)
      end
    end
  end
  t.rows = t.rows + #r.rows
  for k, v in pairs(c) do t[k] = t[k] + v end
  if c.air > 0 or c.crouch > 0 then t.chars = t.chars + 1 end
  return c
end

-- Which characters to sweep. Default is the whole library; the env knob exists
-- so the pilot in the header is one paste rather than an edit.
local only = nil
do
  local want = os.getenv("VSAV_POSTURE_CAST")
  if want and want ~= "" then
    only = {}
    for s in want:gmatch("[^,]+") do only[s:lower()] = true end
  end
end

local lib = savestate.library()
log(("# %d catalogued savestates"):format(#lib))
if only then log("# VSAV_POSTURE_CAST is set: this is a PILOT, not a cast sweep") end

for _, e in ipairs(lib) do
  if e.p1 and e.p1 ~= "" and (not only or only[tostring(e.p1):lower()]) then
    local ok, why = savestate.library_load(e.file)
    if not ok then
      log(("# %-24s SKIP: %s"):format(e.file, tostring(why)))
    else
      for _ = 1, 4 do emu.frameadvance() end

      local id   = memory.readbyte(P1 + P.CHAR_ID)
      local name = CHARS.character_names[id] or e.p1

      -- Direction from RELATIVE POSITION, never from a facing byte. P2 walks
      -- toward P1, and P1 blocks by holding the SAME direction (away from P2).
      local left = memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS)
      local toward, away = left and 4 or 6, left and 4 or 6
      local low_block    = left and 1 or 3

      -- P2's sweep: crouching heavy kick. buttons is a 6-array, LP MP HP LK MK
      -- HK (src/intf/video/win32/input_icons.cpp), so HK is index 6.
      local HK = { false, false, false, false, false, true }
      local function sweeper(i)
        if (i % 24) < 4 then return { dir = 2, buttons = HK } end
        return { dir = toward, buttons = {} }
      end

      -- ANAKARIS NEEDS A LONGER JUMP WINDOW and the number comes from the ROM,
      -- not from tuning: 0x022A0E vectors CHAR_ID 6 out of the shared airborne
      -- machine to 0x0267CC, whose phase 0 arms a Float timer of 0x77 = 119
      -- ticks (docs/qbee-float-decoded.md). Holding up is not a jump for him,
      -- so a 60-row window cannot contain the round trip. 150 is 119 plus
      -- margin -- the same figure verify_airborne_state.lua uses and for the
      -- same reason.
      local jump_steps = (id == 0x06) and 150 or 60

      local lanes = {
        { "jump",         jump_steps,
          function() return { dir = 8, buttons = {} } end },
        { "crouch",       40,
          function() return { dir = 2, buttons = {} } end },
        -- Up for four rows to take off, then hold BACK: back-in-the-air is the
        -- air block, and back-on-the-ground is the ground block, so this lane
        -- exercises both arms of 0x023954 and the cycle repeats.
        { "air-block",    140,
          function(i)
            local d = ((i % 30) < 4) and 8 or away
            return { dir = d, buttons = {} }, sweeper(i)
          end },
        -- THE CASE: crouching and NOT blocking, so the sweep connects.
        { "sweep-crouch", 140,
          function(i) return { dir = 2, buttons = {} }, sweeper(i) end },
        -- THE CONTROL: standing and not blocking. Same sweep, no crouch byte
        -- to carry into the air.
        { "sweep-stand",  140,
          function(i) return { dir = 5, buttons = {} }, sweeper(i) end },
      }

      local any = false
      for _, L in ipairs(lanes) do
        local r, err = roll(L[2], L[3])
        if not r then
          log(("# 0x%02X %-11s %-12s NO RESULT: %s"):format(id, name, L[1], tostring(err)))
        else
          any = true
          local c = absorb(L[1], r, id, name)
          log(("# 0x%02X %-11s %-12s air=%-4d crouch=%-4d overlap=%-4d launch=%-4d kd=%-4d airblk=%-3d gndblk=%d")
            :format(id, name, L[1], c.air, c.crouch, c.overlap,
                    c.launch, c.kd, c.airblk, c.gndblk))
        end
      end
      if any then measured = measured + 1 end
    end
  end
end

log("#")
log("# lane totals")
for _, n in ipairs(LANES) do
  local t = total[n]
  log(("#   %-12s rows=%-5d air=%-5d crouch=%-5d OVERLAP=%-5d launch=%-4d kd=%-4d airblk=%-4d gndblk=%d")
    :format(n, t.rows, t.air, t.crouch, t.overlap, t.launch, t.kd, t.airblk, t.gndblk))
end

do
  local vals = {}
  for v in pairs(census) do vals[#vals + 1] = v end
  table.sort(vals)
  local parts = {}
  for _, v in ipairs(vals) do parts[#parts + 1] = ("%#04x x%d"):format(v, census[v]) end
  log("# AIR_STATE census: " .. table.concat(parts, ", "))
end

-- NON-VACUITY FIRST, and it GATES the verdict rather than sitting beside it.
-- Each floor names a category that must have been genuinely exercised; 0 in
-- any of them passes every downstream check by saying nothing.
local floors = {
  { "characters measured",         measured,                 3 },
  { "airborne ticks (jump lane)",  total["jump"].air,        100 },
  { "crouch ticks (crouch lane)",  total["crouch"].crouch,   100 },
  { "knockdown ticks",             total["sweep-crouch"].kd
                                 + total["sweep-stand"].kd,  5 },
  { "launch ticks (AIR_STATE>=0x80)", total["sweep-crouch"].launch
                                    + total["sweep-stand"].launch, 5 },
  { "air-block ticks (SUBSTATE 0x12)", total["air-block"].airblk, 5 },
}
log("#")
log("# floors:")
local vacuous = false
for _, f in ipairs(floors) do
  local met = f[2] >= f[3]
  if not met then vacuous = true end
  log(("#   %-36s %-6d (floor %d)  %s"):format(f[1], f[2], f[3], met and "ok" or "UNMET"))
end

log("#")
if vacuous then
  log("# VERDICT SUPPRESSED: a category above was never exercised, so the")
  log("#   overlap counts for it are a statement about nothing. Fix the")
  log("#   driving and re-run before reading any number above as a finding.")
else
  local bad = {}
  for _, n in ipairs(LANES) do
    if total[n].overlap > 0 then
      bad[#bad + 1] = ("%s(%d)"):format(n, total[n].overlap)
    end
  end
  if #bad > 0 then
    log("# VERDICT: NOT EXCLUSIVE -- overlap observed in " .. table.concat(bad, ", "))
    log("#   IS_CROUCHING and AIR_STATE are BOTH non-zero on real ticks, so a")
    log("#   shared posture lane needs a decided precedence rule, not a")
    log("#   three-valued property. Do not build it on exclusivity.")
  else
    log("# VERDICT: EXCLUSIVE across every lane driven here.")
  end
end

if #samples > 0 then
  log("#")
  log("# overlap samples (up to 20, identified):")
  for _, s in ipairs(samples) do log("#   " .. s) end
end

-- The checks. NONE of them asserts exclusivity in either direction: this is an
-- `investigate_` probe and the answer is the output, not the exit code. What
-- IS asserted is that the run was capable of answering -- which is the part
-- that can silently fail.
Dev.check(run, measured >= 3,
  ("at least 3 characters measured (got %d)"):format(measured))
Dev.check(run, total["jump"].air >= 100,
  ("the jump lane put players in the air (%d ticks)"):format(total["jump"].air))
Dev.check(run, total["crouch"].crouch >= 100,
  ("the crouch lane put players in a crouch (%d ticks)"):format(total["crouch"].crouch))
Dev.check(run, (total["sweep-crouch"].kd + total["sweep-stand"].kd) >= 5,
  ("P2's sweep actually knocked P1 down (%d ticks in MOVE_SUBSTATE 4)")
    :format(total["sweep-crouch"].kd + total["sweep-stand"].kd))
Dev.check(run, (total["sweep-crouch"].launch + total["sweep-stand"].launch) >= 5,
  ("the launch lane reached AIR_STATE >= 0x80 (%d ticks)")
    :format(total["sweep-crouch"].launch + total["sweep-stand"].launch))
Dev.check(run, total["air-block"].airblk >= 5,
  ("the air-block branch at 0x023954 was actually taken (%d ticks in MOVE_SUBSTATE 0x12)")
    :format(total["air-block"].airblk))

Dev.finish(run)
