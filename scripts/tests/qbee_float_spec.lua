--[[
  Spec for scripts/state/qbee-float.lua -- Q-Bee's apex hover.

    lua scripts/tests/run.lua        # runs this with everything else

  PASS: every test below reports ok, and the suite total goes UP by the number
  of tests here. A wrong result looks like a named failure line quoting the
  variant, the tick or the character id that disagrees.

  WHAT THESE TESTS ARE ACTUALLY FOR. Almost every number in the module is a
  small integer, so a transcription slip stays plausible. The ROM audit
  (`python3 tools/qbee_float_from_rom.py --check`) is what pins the constants
  to the image; these pin the BEHAVIOUR that is derived from them, which the
  audit cannot see:

    * the apex predicate's two boundary cases are NOT symmetric. `bpl` skips
      on zero, `bmi` does not, so "velocity is exactly zero" is not the apex
      but "the previous tick was exactly zero" is. Q-Bee's back jump lands
      exactly on that seam, so writing the two comparisons the same way round
      moves her back-jump window by a whole tick and nothing else changes.
    * the float window is ONE tick, at a different time for each of her three
      jumps -- 22 forward, 23 neutral, 24 back. A single hardcoded number
      would be right for one jump and silently wrong for the other two.
    * the variant comes from MOMENTUM, not from the direction held, and the
      test is on the whole-pixel part of X velocity only. A sub-pixel drift
      reads as neutral.
    * the bob sums to zero only over its FULL period, so two of the three
      floats end partway up the wave and gain height. Treating it as "a
      cosmetic wobble that cancels" loses 2.25 px and 4.00 px.
    * Float is a LANDED_STATE value, and that byte is a phase index in four
      different sub-state machines. is_floating must need the character too.
]]

local H     = require("harness")
local Float = require("scripts.state.qbee-float")
local GameMem = require("scripts.utilities.game_memory")

-- Q-Bee's three jumps, from the per-character kinematics table at 0x0BDB7A.
-- Transcribed from docs/character-move-data.md, which extracted and VERIFIED
-- that table against the running game; not re-derived here.
local QBEE_JUMPS = {
  neutral = { x_vel =       0, x_acc =     0, y_vel = 557056, y_acc = -24576 },
  forward = { x_vel =  262144, x_acc = -1280, y_vel = 532480, y_acc = -24576 },
  back    = { x_vel = -163840, x_acc =  1280, y_vel = 565248, y_acc = -24576 },
}

H.test("qbee-float: the char id agrees with the authoritative roster", function()
  H.assert.eq(GameMem.character_names[Float.CHAR_ID], "Q-Bee",
    "0x0C is Q-Bee in scripts.utilities.game_memory")
end)

H.test("qbee-float: Float is a distinct LANDED_STATE, not airborne", function()
  H.assert.eq(Float.LANDED_STATE_FLOAT, 0x10, "Float is LANDED_STATE 0x10")
  H.assert.eq(Float.LANDED_STATE_AIRBORNE, 0x02, "airborne is LANDED_STATE 2")
  H.assert.ok(Float.LANDED_STATE_FLOAT ~= Float.LANDED_STATE_AIRBORNE,
    "the whole point: floating is not the airborne state")
end)

H.test("qbee-float: is_floating needs the character AND the state", function()
  H.assert.eq(Float.is_floating(0x0C, 0x10), true, "Q-Bee in state 0x10 floats")
  -- The same byte is a phase index in the block, knockdown and wakeup
  -- machines, and three unrelated routines write 0x10 into it.
  H.assert.eq(Float.is_floating(0x01, 0x10), false,
    "Demitri in state 0x10 is NOT floating -- it is another machine's phase")
  H.assert.eq(Float.is_floating(0x0C, 0x02), false, "Q-Bee airborne is not floating")
  H.assert.eq(Float.is_floating(nil, 0x10), false, "no character, no float")
end)

H.test("qbee-float: the apex predicate's zero cases are not symmetric", function()
  local acc = -24576
  -- Exactly zero velocity: `bpl` is taken, so this is NOT the apex.
  H.assert.eq(Float.is_apex(0, acc), false,
    "Y velocity exactly 0 is not the apex -- bpl skips on zero")
  -- Previous tick exactly zero (v - acc == 0): `bmi` is NOT taken, so it is.
  H.assert.eq(Float.is_apex(acc, acc), true,
    "previous velocity exactly 0 IS the apex -- bmi skips only on negative")
  -- Still rising.
  H.assert.eq(Float.is_apex(16384, acc), false, "still rising is not the apex")
  -- Already falling for more than one tick.
  H.assert.eq(Float.is_apex(-40960, acc), false,
    "already falling is not the apex -- the window is one tick")
end)

H.test("qbee-float: the window is one tick, and a different one per jump",
function()
  local j = QBEE_JUMPS
  H.assert.eq(Float.apex_tick(j.neutral.y_vel, j.neutral.y_acc), 23,
    "neutral jump: apex on airborne tick 23")
  H.assert.eq(Float.apex_tick(j.forward.y_vel, j.forward.y_acc), 22,
    "forward jump: apex on airborne tick 22")
  -- The seam. 565248 == 23 * 24576 exactly, so tick 23 has Y velocity 0 and
  -- is rejected; the apex is 24.
  H.assert.eq(Float.apex_tick(j.back.y_vel, j.back.y_acc), 24,
    "back jump: 565248 is exactly 23 ticks of gravity, so the apex is 24")
  -- And exactly one tick satisfies it.
  local hits = 0
  for n = 1, 60 do
    if Float.is_apex(j.neutral.y_vel + n * j.neutral.y_acc, j.neutral.y_acc) then
      hits = hits + 1
    end
  end
  H.assert.eq(hits, 1, "exactly one tick of the neutral jump is the apex")
end)

H.test("qbee-float: entry needs Q-Bee, the apex, and up held", function()
  local acc = -24576
  local UP, FORWARD_ONLY = 0x0008, 0x0002
  H.assert.eq(Float.can_enter(0x0C, acc, acc, UP), true, "all three conditions")
  H.assert.eq(Float.can_enter(0x0C, acc, acc, UP + 0x0002), true,
    "up-forward (9) still contains the up bit")
  H.assert.eq(Float.can_enter(0x0C, acc, acc, FORWARD_ONLY), false,
    "forward alone does not float")
  H.assert.eq(Float.can_enter(0x0C, acc, acc, 0x7700), false,
    "all six buttons and no direction does not float")
  H.assert.eq(Float.can_enter(0x0F, acc, acc, UP), false,
    "Jedah does not float -- the compare is a bare CHAR_ID == 0x0C")
  H.assert.eq(Float.can_enter(0x06, acc, acc, UP), false,
    "Anakaris does not reach this routine at all")
  H.assert.eq(Float.can_enter(0x0C, 16384, acc, UP), false,
    "up held while still rising does not float")
end)

H.test("qbee-float: the variant comes from momentum, not the direction held",
function()
  local V = Float.VARIANT
  -- FACING is 0 on one side and non-zero on the other, and it flips the sign
  -- test -- exactly as Jump_StartUp negates the table's X fields.
  H.assert.eq(Float.variant_for(0, 1), V.NEUTRAL, "no X velocity -> neutral")
  H.assert.eq(Float.variant_for(0, 0), V.NEUTRAL, "no X velocity, either facing")
  H.assert.eq(Float.variant_for(262144, 1), V.FORWARD, "+X facing right -> forward")
  H.assert.eq(Float.variant_for(262144, 0), V.BACK, "+X facing left -> back")
  H.assert.eq(Float.variant_for(-262144, 0), V.FORWARD, "-X facing left -> forward")
  H.assert.eq(Float.variant_for(-262144, 1), V.BACK, "-X facing right -> back")
  -- tst.w reads the HIGH word only, so anything under a whole pixel is zero.
  H.assert.eq(Float.variant_for(65535, 1), V.NEUTRAL,
    "0.99998 px/tick reads as no X velocity at all -- tst.w is the high word")
  H.assert.eq(Float.variant_for(-1, 1), V.BACK,
    "a negative sub-pixel velocity floors to -1, which is NOT zero")
end)

H.test("qbee-float: her three jumps still pick the right variant at the apex",
function()
  local V = Float.VARIANT
  local facing = 1   -- facing right, so forward is +X
  for name, want in pairs({ neutral = V.NEUTRAL, forward = V.FORWARD, back = V.BACK }) do
    local j = QBEE_JUMPS[name]
    local n = Float.apex_tick(j.y_vel, j.y_acc)
    -- X_VELOCITY += X_ACCELERATION every tick, so air drag has bled some off
    -- by the apex. It must not have bled off enough to change the sign.
    local x = j.x_vel + n * j.x_acc
    H.assert.eq(Float.variant_for(x, facing), want,
      name .. " jump still reads as its own variant at the apex")
  end
end)

H.test("qbee-float: forward is the long float, back the short one", function()
  local V, D = Float.VARIANT, Float.duration_for
  H.assert.eq(D(V.NEUTRAL), 24, "neutral float is 24 ticks")
  H.assert.eq(D(V.FORWARD), 32, "forward float is 32 ticks")
  H.assert.eq(D(V.BACK),    16, "back float is 16 ticks")
  H.assert.ok(D(V.FORWARD) > D(V.NEUTRAL) and D(V.NEUTRAL) > D(V.BACK),
    "forward > neutral > back, which is the order the wiki describes")
  H.assert.eq(D(3), nil, "there is no fourth variant")
end)

H.test("qbee-float: the bob cancels over its period but not over a float",
function()
  local total = 0
  for i = 1, 32 do total = total + Float.BOB[i] end
  H.assert.eq(total, 0, "the full 32-tick wave sums to exactly zero")
  H.assert.eq(#Float.BOB, 32, "32 entries, one per index of `timer & 0x1F`")

  -- Only the forward float runs the whole period.
  H.assert.eq(Float.net_rise(32), 0, "the 32-tick forward float nets zero")
  H.assert.eq(Float.net_rise(24), 147456, "the 24-tick neutral float rises 2.25 px")
  H.assert.eq(Float.net_rise(16), 262144, "the 16-tick back float rises 4.00 px")
  -- The shorter float rises MORE, which is the counterintuitive part.
  H.assert.ok(Float.net_rise(16) > Float.net_rise(24),
    "the SHORTER float gains more height")
end)

H.test("qbee-float: the bob is indexed by the timer mod 32", function()
  H.assert.eq(Float.bob_at(0), 0, "index 0 is the zero crossing")
  H.assert.eq(Float.bob_at(8), 32768, "index 8 is the peak, half a pixel")
  H.assert.eq(Float.bob_at(24), -32768, "index 24 is the trough")
  H.assert.eq(Float.bob_at(32), Float.bob_at(0), "index wraps at 32")
  H.assert.eq(Float.bob_at(33), Float.bob_at(1), "and keeps wrapping")
end)

H.test("qbee-float: the air-dash masks name who else is special", function()
  -- Float is NOT one of these -- it is a bare CHAR_ID compare. These are the
  -- only per-character dispatch in the same ladder, recorded because they
  -- answer the cast-wide question in one place.
  H.assert.same(Float.chars_in_mask(Float.AIR_DASH_MASK_DASH_INPUT),
    { 0x04, 0x0B, 0x0D, 0x14, 0x1B, 0x1D },
    "Zabel, Hyper-Zabel, Lei-Lei, and their three EX aliases at +0x10")
  H.assert.same(Float.chars_in_mask(Float.AIR_DASH_MASK_FLAG_GATED),
    { 0x0C, 0x0F, 0x1C, 0x1F },
    "Q-Bee, Jedah, and their two EX aliases at +0x10")
  H.assert.eq(Float.air_dash_kind(0x0C), "flag", "Q-Bee air-dashes off a flag")
  H.assert.eq(Float.air_dash_kind(0x04), "dash_input", "Zabel off a dash input")
  H.assert.eq(Float.air_dash_kind(0x01), nil, "Demitri has no air dash")
  H.assert.eq(Float.air_dash_kind(0x06), nil, "Anakaris has no air dash")
end)

H.test("qbee-float: nothing that is not a number comes back as a number",
function()
  H.assert.eq(Float.variant_for(nil, 1), nil, "nil X velocity is nil")
  H.assert.eq(Float.is_apex(nil, -1), false, "nil velocity is not the apex")
  H.assert.eq(Float.holds_up(nil), false, "nil input is not up")
  H.assert.eq(Float.apex_tick(65536, 0), nil, "zero gravity never reaches an apex")
  H.assert.eq(Float.apex_tick(65536, 1024), nil, "upward gravity never does either")
  H.assert.eq(Float.net_rise(0), nil, "a zero-tick float is not a float")
end)
