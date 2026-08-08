--[[
  scripts/state/airborne.lua -- the AIR_STATE (+0x038) decode.

      lua scripts/tests/run.lua

  PASS is the suite's own "N passed, 0 failed" with these 16 included.

  WHAT THESE TESTS ARE ACTUALLY FOR

  The ROM decode lives in airborne.lua's header and is checkable by reading
  the image. These pin the BEHAVIOUR derived from it -- the specific ways an
  airborne predicate goes wrong, each of which the module is written to
  prevent:

    * testing `== 1`, which drops the 39 `#0xFF` sites (every hit launch) and
      Lilith's `#2` while looking right in every jump screenshot;
    * testing `== 0xFF` for "got launched", which is NARROWER than the ROM --
      0x029210 is a `bpl`, so the whole 0x80..0xFF half-space qualifies. This
      is guard.lua's `ble` trap pointed the other way and it is the reason
      is_launched() exists as a function instead of an equality in a caller;
    * testing `~= 0` for "got launched", which is WIDER than the ROM and
      reports an ordinary jump as a launch;
    * folding an unrecognised value into a named kind, so one of the ~46
      register-fed and table-fed per-character writers this decode did not
      read would never be noticed;
    * reporting airborne from a nil / absent read, which turns "no reading"
      into a confident "grounded";
    * reading airborne off LANDED_STATE, which is the documented Q-Bee Float
      trap -- covered here by asserting the module exposes no such path.

  PERTURBATION CHECK, MEASURED rather than asserted. Each of the three edits
  below was applied to airborne.lua, the suite run, and the edit reverted --
  the counts are what actually came back on 2026-08-07, not what was expected
  (the first two predictions were 4 and 2, and both were wrong, which is the
  reason to run it instead of claiming it):

      is_airborne  `~= 0`      -> `== 1`             5 airborne tests FAIL
      is_launched  `>= 0x80`   -> `== 0xFF`          3 airborne tests FAIL
      kind()       "unknown"   -> "jumped"           2 airborne tests FAIL

  No edit fails zero tests, which is what a check that cannot fail would do.
  Re-run it the same way if you change the module:

      lua scripts/tests/run.lua      # 1390 passed, 0 failed on 2026-08-07
]]

local H = require("harness")
local Airborne = require("scripts.state.airborne")

H.test("airborne: the byte is a zero test, not an equality test", function()
  -- 0x022A48 writes 1 (jump takeoff); 0x025C72 writes 0xFF (hit launch);
  -- 0x04EB42 writes 2 (Lilith). A predicate testing == 1 passes the first
  -- and fails the other two.
  H.assert.eq(Airborne.is_airborne(0), false, "0 is grounded (0x022A7C clears it)")
  H.assert.eq(Airborne.is_airborne(1), true,
    "1 is the takeoff mark (shared 0x022A48, Anakaris 0x0267CC)")
  H.assert.eq(Airborne.is_airborne(0xFF), true,
    "0xFF is a hit launch and is STILL airborne to all 95 zero-tests")
  H.assert.eq(Airborne.is_airborne(2), true,
    "2 is Lilith's mark (0x04EB42) and is still airborne")
end)

H.test("airborne: every non-zero byte counts as airborne", function()
  -- ~46 player-context writers are register-fed or table-fed and were not
  -- read, so the predicate must not enumerate the values it accepts.
  for _, v in ipairs({ 3, 4, 8, 0x18, 0x20, 0x7F, 0x80, 0x81, 0xFE, 0xFF }) do
    H.assert.eq(Airborne.is_airborne(v), true,
      ("%#04x is non-zero and therefore airborne"):format(v))
  end
end)

H.test("airborne: a non-byte reads as false, never as a measured 'grounded'", function()
  for _, v in ipairs({ 0.5, 1.5, -1, 256, 1000 }) do
    H.assert.eq(Airborne.is_airborne(v), false,
      ("%s is not a byte read"):format(tostring(v)))
  end
  H.assert.eq(Airborne.is_airborne(nil), false, "nil is not a reading")
  H.assert.eq(Airborne.is_airborne("1"), false, "a string is not a reading")
  H.assert.eq(Airborne.kind(nil), nil, "kind() reports nil rather than a kind")
  H.assert.eq(Airborne.as_signed(nil), nil, "as_signed() reports nil")
end)

H.test("airborne: is_launched is the SIGN test the ROM makes, not == 0xFF", function()
  -- 0x02920C tst.b $38(A6) / 0x029210 bpl.w -- falls through only when the
  -- byte is negative. Equality with 0xFF would be narrower than the game.
  H.assert.eq(Airborne.is_launched(0xFF), true, "0xFF is negative")
  H.assert.eq(Airborne.is_launched(0x80), true,
    "0x80 is negative too -- `bpl` does not test equality")
  H.assert.eq(Airborne.is_launched(0x7F), false, "0x7F is positive")
  H.assert.eq(Airborne.is_launched(1), false,
    "an ordinary jump is NOT a launch, so `~= 0` is the wrong test here")
  H.assert.eq(Airborne.is_launched(2), false, "Lilith's 2 is not a launch")
  H.assert.eq(Airborne.is_launched(0), false, "grounded is not a launch")
end)

H.test("airborne: is_launched agrees with the sign across the whole byte", function()
  -- The sweep is the point: a predicate that happened to be right at 0xFF and
  -- wrong at 0x80 passes a spot check and fails here.
  for v = 0, 0xFF do
    local negative = Airborne.as_signed(v) < 0
    H.assert.eq(Airborne.is_launched(v), negative,
      ("%#04x: is_launched must match the sign bit"):format(v))
  end
end)

H.test("airborne: as_signed renders the byte the way `tst.b` sees it", function()
  H.assert.eq(Airborne.as_signed(0), 0, "0")
  H.assert.eq(Airborne.as_signed(1), 1, "1")
  H.assert.eq(Airborne.as_signed(0x7F), 127, "0x7F is the largest positive")
  H.assert.eq(Airborne.as_signed(0x80), -128, "0x80 is the most negative")
  H.assert.eq(Airborne.as_signed(0xFF), -1, "0xFF is -1, which is why `bpl` skips it")
end)

H.test("airborne: kind names the four decoded marks and nothing else", function()
  H.assert.eq(Airborne.kind(0x00), "grounded", "clr.b at the landing idiom")
  H.assert.eq(Airborne.kind(0x01), "jumped",   "0x022A48 / 0x0267CC")
  H.assert.eq(Airborne.kind(0x02), "lilith",   "0x04EB42, read back at 0x04D8CE")
  H.assert.eq(Airborne.kind(0xFF), "launched", "0x025C72 and 38 others")
end)

H.test("airborne: an undecoded value is 'unknown', never renamed to a known one", function()
  -- 0x03EB68 copies ANIM_FRAME_MARK into this byte and 0x044648 writes it
  -- from a ROM table; neither value is known. Folding those into "jumped"
  -- would publish a guess.
  for _, v in ipairs({ 3, 4, 8, 0x18, 0x20, 0x7F, 0x80, 0xFE }) do
    H.assert.eq(Airborne.kind(v), "unknown",
      ("%#04x has no decoded writer and must say so"):format(v))
  end
end)

H.test("airborne: kind and is_airborne never disagree", function()
  for v = 0, 0xFF do
    local grounded = (Airborne.kind(v) == "grounded")
    H.assert.eq(Airborne.is_airborne(v), not grounded,
      ("%#04x: exactly the 'grounded' kind is not airborne"):format(v))
  end
end)

H.test("airborne: an unknown value can still be a launch, and both answers stand", function()
  -- The asymmetry is deliberate. 0x80 is negative, so the ROM's one signed
  -- reader accepts it; no writer for it was found, so it has no name. A
  -- module that resolved this by naming 0x80 "launched" would be inventing a
  -- writer, and one that made is_launched(0x80) false would contradict `bpl`.
  H.assert.eq(Airborne.kind(0x80), "unknown", "0x80 has no decoded writer")
  H.assert.eq(Airborne.is_launched(0x80), true, "0x80 is still negative")
  H.assert.eq(Airborne.is_airborne(0x80), true, "0x80 is still non-zero")
end)

H.test("airborne: the marks are the values the ROM writes", function()
  H.assert.eq(Airborne.MARK.GROUNDED,   0x00, "clr.b")
  H.assert.eq(Airborne.MARK.JUMPED,     0x01, "move.b #1")
  H.assert.eq(Airborne.MARK.LILITH_AIR, 0x02, "move.b #2")
  H.assert.eq(Airborne.MARK.LAUNCHED,   0xFF, "move.b #0xFF")
  H.assert.eq(Airborne.NEGATIVE,        0x80, "the sign boundary `bpl` uses")
end)

H.test("airborne: contradiction fires only for airborne inside the GROUND machine", function()
  -- ACTION_SUB_STATE (+0x006) indexes the table at 0x0225EE via
  -- `move.b $06(A6),d0` at 0x0225C4: arm 0 is the neutral ground machine
  -- (0x02260C), arm 6 the airborne one (0x022A0E).
  H.assert.eq(Airborne.contradiction(1, 0), true,
    "airborne while the ground machine is running is the invariant break")
  H.assert.eq(Airborne.contradiction(0xFF, 0), true, "same for a launch mark")
  H.assert.eq(Airborne.contradiction(1, 6), false,
    "airborne inside the airborne machine is ordinary")
  H.assert.eq(Airborne.contradiction(0, 0), false, "grounded on the ground is ordinary")
  H.assert.eq(Airborne.contradiction(0, 6), false,
    "the takeoff tick has not written the byte yet -- not a contradiction")
end)

H.test("airborne: contradiction does not fire on an unreadable byte", function()
  H.assert.eq(Airborne.contradiction(nil, 0), false, "no reading is not a finding")
  H.assert.eq(Airborne.contradiction(1, nil), false, "no sub-state read is not a finding")
end)

H.test("airborne: the module exposes no LANDED_STATE path", function()
  -- The Q-Bee Float trap, asserted structurally: Float is LANDED_STATE 0x10
  -- and this byte survives it, so nothing here may invite a caller to read
  -- +0x007 for airborne. qbee-float.lua owns LANDED_STATE.
  for name in pairs(Airborne) do
    H.assert.eq(tostring(name):lower():find("landed") == nil, true,
      ("Airborne.%s must not be a LANDED_STATE accessor"):format(tostring(name)))
  end
end)

H.test("airborne: Q-Bee's Float and a jump are indistinguishable in this byte", function()
  -- The Float arm (0x022DDA) never writes +0x038, so the byte still reads 1
  -- from the takeoff at 0x022A48. That is the whole reason to prefer it to
  -- LANDED_STATE, and it means Float is NOT a sub-state of this byte.
  H.assert.eq(Airborne.is_airborne(Airborne.MARK.JUMPED), true,
    "floating reads exactly like jumping here, and both are airborne")
  H.assert.eq(Airborne.kind(Airborne.MARK.JUMPED), "jumped",
    "the byte cannot name Float -- read LANDED_STATE via qbee-float.lua")
end)

H.test("airborne: air block is chosen off this byte, so the predicate is the game's", function()
  -- 0x023954 `tst.b $38(A6)` picks MOVE_SUBSTATE 18 (air block) over 2
  -- (ground block). Anything non-zero takes the air arm.
  for _, v in ipairs({ 1, 2, 0xFF }) do
    H.assert.eq(Airborne.is_airborne(v), true,
      ("%#04x takes the air-block arm at 0x023954"):format(v))
  end
  H.assert.eq(Airborne.is_airborne(0), false, "0 falls through to ground block at 0x02395A")
end)
