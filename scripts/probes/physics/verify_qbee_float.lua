--[[
  Audit the ROM decode of Q-Bee's Float against the running game.

  scripts/state/qbee-float.lua is derived entirely from the program image
  (docs/qbee-float-decoded.md; re-derive with
  `python3 tools/qbee_float_from_rom.py --check`). Nothing in it has been
  observed live. This probe is the other half: it drives Q-Bee's three jumps
  and asserts the four claims that a ROM read cannot settle on its own --
  that Float is entered at all, WHEN, for HOW LONG, and that gravity really
  is suspended rather than merely counteracted.

  FLOAT IS NOT "HOLD UP FROM STANDING". That is Anakaris. Q-Bee jumps
  normally and the float window is ONE tick, at the apex, so a probe that
  merely holds up from the ground and looks for a hover finds nothing and
  reads exactly like a broken input driver. Every rollout below holds up for
  the whole jump and looks for a LANDED_STATE (+0x007) transition, not for a
  velocity change.

    lemalta test --alongside \
      --lua scripts/probes/physics/verify_qbee_float.lua \
      --log verify_qbee_float.log --marker QBEE_FLOAT_DONE --timeout 400

  Output lands beside the script: scripts/probes/physics/verify_qbee_float.log

  NOT YET RUN. `[PREDICTED FROM ROM 2026-08-06]` -- every number below is a
  prediction computed offline from the ROM, not a measurement. The first run
  is therefore evidence about the decode, and a disagreement is a finding
  about docs/qbee-float-decoded.md rather than about this file. Say which it
  was when you record the result here.

  PASS looks like, exactly:

    * `# neutral  apex tick 23  float 24 ticks  variant 0` and the two
      matching lines for forward (apex 22, 32 ticks, variant 1) and back
      (apex 24, 16 ticks, variant 2). Those nine numbers are the decode.
    * `# Y velocity held at <v> for all N float ticks` on each of the three --
      gravity SUSPENDED. If Y velocity moves at all during the float, the
      "no Physics_IntegrateAndGroundTest call in case_8" reading is wrong.
    * `# control: up released before the apex -> LANDED_STATE never reached
      0x10` -- the check that can fail.
    * `# control: Demitri held up for a whole jump -> never reached 0x10`
    * `SUMMARY: <n> passed, 0 failed`

  A WRONG result is recognisable as one:

    * an apex tick off by more than one. The +/-1 allowance is the sampling
      phase of spec.rollout against the tick the handler runs on, and nothing
      else -- an offset of 2 or more means the kinematics or the predicate is
      wrong, not the apparatus. The observed value is printed either way, so
      a systematic one-tick offset across all three is visible as such rather
      than absorbed silently.
    * a float DURATION that is not exactly 24 / 32 / 16. That is a count of
      consecutive samples in one state, so no sampling allowance applies to
      it; a disagreement means the duration table at 0x027498 was misread.
    * all three variants coming back the SAME. The three jumps must produce
      three different durations -- that is the instrument showing it can tell
      them apart, and a uniform result is indistinguishable from a probe that
      only ever performed one jump.
    * EITHER control passing into Float. Releasing up must prevent it (that
      is the whole gate) and Demitri must never reach the state (the compare
      at 0x027446 is a bare CHAR_ID == 0x0C). A control that floats means the
      state byte is being read wrong, not that the cast can float.
    * fewer than 3 jumps measured fails the non-vacuity check outright -- a
      probe whose input never lands reports zero floats, and zero floats
      passes every per-jump check above by never running one.

  THE SAVESTATE. dev-scripts/savestates/vsavj_p1_qbee.fs exists and is the
  one investigate_prejump_sweep.lua used to measure her prejump row, so this
  probe does not need a new one. The Demitri control reuses
  vsavj_p1_demitri.fs. Neither is created here.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Float     = require 'scripts.state.qbee-float'
local CHARS     = require 'scripts.utilities.game_memory'

local run = Dev.begin{
  title = "audit the ROM decode of Q-Bee's Float against the game",
  log = "verify_qbee_float.log", marker = "QBEE_FLOAT_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_qbee.fs",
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

-- +0x026 is a shared byte with three claimants (memory-map.lua names
-- CHARSELECT_TIMER, DOWN_TIMER and FLOAT_TIMER on it). Which one it is
-- depends on the state machine running, so it is only read below while
-- LANDED_STATE says Float.
local FLOAT_TIMER = P.FLOAT_TIMER or P.DOWN_TIMER

local STEPS = 70
local WATCH = {
  { addr = P1 + P.LANDED_STATE, size = 1 },   -- 1
  { addr = P1 + P.AIR_STATE,    size = 1 },   -- 2
  { addr = P1 + P.Y_VELOCITY,   size = 4 },   -- 3
  { addr = P1 + P.X_VELOCITY,   size = 4 },   -- 4
  { addr = P1 + FLOAT_TIMER,    size = 1 },   -- 5
}

local function signed32(v)
  if type(v) ~= "number" then return nil end
  if v >= 2147483648 then return v - 4294967296 end
  return v
end

-- Hold one direction for n steps. `up_for` lets the control release it.
local function hold(dir, n, up_for)
  local rows = {}
  for i = 1, n do
    local d = dir
    if up_for and i > up_for then d = 5 end   -- 5 = neutral stick
    rows[i] = { p1 = { dir = d, buttons = {} } }
  end
  return rows
end

-- One jump, reported as a table of what happened. Returns nil plus a reason
-- rather than a plausible-looking zero, so a state that was never grounded
-- cannot be read as "she did not float".
local function jump(dir, up_for)
  if memory.readbyte(P1 + P.AIR_STATE) ~= 0 then
    return nil, "not grounded at the start (airborne state, e.g. a midjump save)"
  end
  local r = spec.rollout{ steps = STEPS, watch = WATCH,
                          inputs = hold(dir, STEPS, up_for) }
  if not r.restored then return nil, "rollout did not restore" end

  local out = { took_off = nil, float_start = nil, float_ticks = 0,
                y_vel_during = {}, x_vel_at_apex = nil, timer_first = nil }
  for i = 1, #r.rows do
    local row = r.rows[i]
    local landed, air = row[1], row[2]
    if not out.took_off and air ~= 0 then out.took_off = i end
    if landed == Float.LANDED_STATE_FLOAT then
      if not out.float_start then
        out.float_start = i
        out.x_vel_at_apex = signed32(row[4])
        out.timer_first = row[5]
      end
      out.float_ticks = out.float_ticks + 1
      out.y_vel_during[#out.y_vel_during + 1] = signed32(row[3])
    elseif out.float_start and landed ~= Float.LANDED_STATE_FLOAT then
      out.ended_as = landed
      break
    end
  end
  if not out.took_off then return nil, "never left the ground" end
  return out
end

-- The predictions, computed here from the SAME module the probe is auditing
-- rather than retyped -- so a corrected constant moves the expectation with
-- it instead of leaving a stale literal to argue with.
-- Kinematics are the per-character rows of 0x0BDB7A (docs/character-move-data.md).
local JUMPS = {
  { name = "neutral", dir = 8, y_vel = 557056, y_acc = -24576,
    variant = Float.VARIANT.NEUTRAL },
  { name = "forward", dir = 9, y_vel = 532480, y_acc = -24576,
    variant = Float.VARIANT.FORWARD },
  { name = "back",    dir = 7, y_vel = 565248, y_acc = -24576,
    variant = Float.VARIANT.BACK },
}

local id = memory.readbyte(P1 + P.CHAR_ID)
Dev.check(run, id == Float.CHAR_ID,
  ("the savestate is Q-Bee (0x%02X), not %s"):format(
    Float.CHAR_ID, tostring(CHARS.character_names[id])))

local measured, durations = 0, {}

if id == Float.CHAR_ID then
  for _, j in ipairs(JUMPS) do
    local want_apex = Float.apex_tick(j.y_vel, j.y_acc)
    local want_len  = Float.duration_for(j.variant)
    local got, why  = jump(j.dir)
    if not got then
      log(("# %-8s NO RESULT: %s"):format(j.name, tostring(why)))
    elseif not got.float_start then
      log(("# %-8s NEVER FLOATED (took off at sample %d)")
        :format(j.name, got.took_off))
      Dev.check(run, false, ("%s jump enters Float at all"):format(j.name))
    else
      measured = measured + 1
      local apex = got.float_start - got.took_off
      durations[#durations + 1] = got.float_ticks
      log(("# %-8s apex tick %d  float %d ticks  variant %d  (predicted "
           .. "apex %d, %d ticks)")
        :format(j.name, apex, got.float_ticks,
                Float.variant_for(got.x_vel_at_apex or 0,
                                  memory.readbyte(P1 + P.FACING)) or -1,
                want_apex, want_len))

      -- The apex allowance is ONE tick of sampling phase, and no more.
      Dev.check(run, math.abs(apex - want_apex) <= 1,
        ("%s jump reaches the float window on airborne tick %d (+/-1); "
         .. "observed %d"):format(j.name, want_apex, apex))

      -- A count of consecutive samples in one state. No allowance.
      Dev.check(run, got.float_ticks == want_len,
        ("%s float lasts exactly %d ticks; observed %d")
          :format(j.name, want_len, got.float_ticks))

      -- GRAVITY SUSPENDED, not counteracted. case_8 never calls
      -- Physics_IntegrateAndGroundTest, so Y velocity must not move at all.
      local v0, moved = got.y_vel_during[1], false
      for _, v in ipairs(got.y_vel_during) do if v ~= v0 then moved = true end end
      log(("# %-8s Y velocity held at %s for all %d float ticks (%s)")
        :format(j.name, tostring(v0), #got.y_vel_during,
                moved and "MOVED -- decode wrong" or "frozen"))
      Dev.check(run, not moved,
        ("%s float freezes Y velocity outright (gravity suspended, not "
         .. "counteracted)"):format(j.name))

      -- And it returns to the ordinary airborne state, not to the ground.
      if got.ended_as then
        Dev.check(run, got.ended_as == Float.LANDED_STATE_AIRBORNE,
          ("%s float exits to LANDED_STATE %d (airborne), observed %d")
            :format(j.name, Float.LANDED_STATE_AIRBORNE, got.ended_as))
      end
    end
    savestate.library_load("vsavj_p1_qbee.fs")
    for _ = 1, 4 do emu.frameadvance() end
  end

  -- CONTROL 1: the gate. Up released well before the apex must prevent it.
  local ctl = jump(8, 6)
  if ctl then
    log(("# control: up released before the apex -> LANDED_STATE %s reached 0x10")
      :format(ctl.float_start and "DID" or "never"))
    Dev.check(run, not ctl.float_start,
      "releasing up before the apex prevents Float -- the gate is the up bit")
  else
    log("# control: up-release run produced no result")
    Dev.check(run, false, "the up-release control produced a result at all")
  end
end

-- CONTROL 2: the character. The compare at 0x027446 is a bare CHAR_ID ==
-- 0x0C, so no one else can reach the state however long they hold up.
savestate.library_load("vsavj_p1_demitri.fs")
for _ = 1, 4 do emu.frameadvance() end
local other_id = memory.readbyte(P1 + P.CHAR_ID)
local other = jump(8)
if other then
  log(("# control: %s held up for a whole jump -> %s reached 0x10")
    :format(tostring(CHARS.character_names[other_id]),
            other.float_start and "DID" or "never"))
  Dev.check(run, not other.float_start,
    ("%s cannot enter Float -- Hover-Jump compares CHAR_ID against 0x0C alone")
      :format(tostring(CHARS.character_names[other_id])))
else
  log("# control: the cross-character run produced no result")
  Dev.check(run, false, "the cross-character control produced a result at all")
end

-- NON-VACUITY. Zero floats passes every per-jump check above by never running
-- one, and that is exactly what a probe pressing nothing looks like.
Dev.check(run, measured >= 3,
  ("observed Float on enough jumps for the per-jump checks to mean anything "
   .. "(%d of 3)"):format(measured))

-- THE INSTRUMENT MUST BE ABLE TO TELL THE THREE JUMPS APART. Three identical
-- durations is either a real fact contradicting the ROM or a probe that only
-- ever performed one jump, and the two look the same from here.
if #durations == 3 then
  local same = durations[1] == durations[2] and durations[2] == durations[3]
  log(("# durations observed: %d / %d / %d")
    :format(durations[1], durations[2], durations[3]))
  Dev.check(run, not same,
    "the three jump directions produced three different float lengths, so a "
    .. "per-direction duration table is warranted at all")
end

Dev.finish(run)
