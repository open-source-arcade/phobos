--[[
  scripts/state/stance.lua -- the standing/crouching/airborne predicate.

      lua scripts/tests/run.lua

  PASS is the suite's own "N passed, 0 failed" with these 14 included.

  WHAT THESE TESTS ARE ACTUALLY FOR

  The ROM decode lives in stance.lua's header and is checkable by reading the
  image. These pin the BEHAVIOUR derived from it -- the specific ways a stance
  predicate goes wrong, each of which the module is written to prevent:

    * testing `== 1` instead of `~= 0`, which silently drops every crouching
      NORMAL (the byte is 2 on that path, 0x027502) while looking right in
      every idle-crouch screenshot;
    * folding an unrecognised non-zero value into "stance" or "attack", so a
      third writer this decode did not read would never be noticed;
    * reporting a stance from a nil / absent read, which turns "no reading"
      into a confident "standing";
    * hiding the airborne-and-crouching contradiction inside Stance.of()
      instead of leaving it assertable, which is what lets a takeoff path that
      forgets to clear the flag go undetected;
    * reading crouch off LANDED_STATE, which is the documented Q-Bee Float
      trap -- covered here by asserting the module exposes no such path.
]]

local H      = require("harness")
local Stance = require("scripts.state.stance")

H.test("stance: the crouch byte is a zero test, not an equality test", function()
  -- 0x027104 writes 1 (crouch stance); 0x027502 writes 2 (crouching normal).
  -- A predicate testing == 1 passes the first and fails the second.
  H.assert.eq(Stance.is_crouching(0), false, "0 is not crouching")
  H.assert.eq(Stance.is_crouching(1), true,
    "1 is the crouch stance written by Enter_Crouch (0x027104)")
  H.assert.eq(Stance.is_crouching(2), true,
    "2 is a crouching NORMAL (0x027502) and is still crouching")
end)

H.test("stance: any non-zero byte counts as crouching", function()
  -- 29 register-fed writers sit in per-character handlers this decode did not
  -- read, so the predicate must not enumerate the values it accepts.
  for _, v in ipairs({ 3, 4, 0x7F, 0x80, 0xFF }) do
    H.assert.eq(Stance.is_crouching(v), true,
      ("byte 0x%02X is non-zero, so it is crouching"):format(v))
  end
end)

H.test("stance: crouch_kind names the two known writers and flags the rest", function()
  H.assert.eq(Stance.crouch_kind(0), nil, "not crouching has no crouch kind")
  H.assert.eq(Stance.crouch_kind(1), "stance", "1 is the crouch stance")
  H.assert.eq(Stance.crouch_kind(2), "attack", "2 is a crouching attack")
  H.assert.eq(Stance.crouch_kind(3), "unknown",
    "a value with no decoded writer must surface as unknown, not be folded "
    .. "into one of the two known kinds")
end)

H.test("stance: the named constants match the values the ROM writes", function()
  H.assert.eq(Stance.CROUCH_STANCE, 1, "0x027104 writes #1")
  H.assert.eq(Stance.CROUCH_ATTACK, 2, "0x027500/0x02754A write #2")
end)

H.test("stance: airborne is AIR_STATE, and is Float-safe", function()
  H.assert.eq(Stance.is_airborne(0), false, "AIR_STATE 0 is grounded")
  H.assert.eq(Stance.is_airborne(1), true, "AIR_STATE 1 is airborne")
  -- docs/qbee-float-decoded.md: AIR_STATE stays 1 through Q-Bee's Float while
  -- LANDED_STATE leaves 2 for 0x10. A predicate built on LANDED_STATE == 2
  -- would report false here; this one cannot, because it never sees that byte.
  H.assert.eq(Stance.is_airborne(0xFF), true,
    "0x0239BA writes AIR_STATE 0xFF; non-zero is airborne")
end)

H.test("stance: of() returns the three kinds", function()
  H.assert.eq(Stance.of(0, 0), "standing", "grounded, not crouching")
  H.assert.eq(Stance.of(0, 1), "crouching", "grounded, crouch stance")
  H.assert.eq(Stance.of(0, 2), "crouching", "grounded, crouching normal")
  H.assert.eq(Stance.of(1, 0), "airborne", "airborne")
end)

H.test("stance: of() reports airborne when the crouch byte is also set", function()
  -- This used to be captioned "if the crouch flag is STALE" and to cite [ROM]
  -- as saying it was unreachable. Both were wrong, and the caption was the
  -- more misleading half: the byte is not stale, the player really is
  -- crouching AND really is airborne. See the measured case below.
  H.assert.eq(Stance.of(1, 1), "airborne",
    "airborne wins over a set crouch flag")
  H.assert.eq(Stance.contradiction(1, 1), true,
    "and the disagreement stays assertable rather than being swallowed")
end)

--[[ THE COMBINATION THE GAME ACTUALLY PRODUCES, in the bytes it produces it in.

  `[MEASURED 2026-08-08]` A crouching player who is SWEPT keeps IS_CROUCHING
  set for the whole airborne reaction: 731 ticks across all 15 characters, two
  byte-identical cast runs, every one of them AIR_STATE = 0xFF and
  IS_CROUCHING = 1 (scripts/probes/physics/investigate_posture_exclusivity.lua).
  A launch is not a takeoff -- 0x0239A8 writes 0xFF and does not clear +0x121,
  and 0x028F1C is gated out while airborne.

  THE VALUE MATTERS AND IS WHY THIS IS NOT A DUPLICATE OF THE TEST ABOVE. That
  one uses AIR_STATE = 1, the JUMP mark, which is exactly the combination the
  ROM does prevent. The reachable case is the LAUNCH mark, 0x80..0xFF, and a
  predicate written as `== 1` or `> 0 and < 0x80` would pass every assertion
  above and fail on every real tick this was measured on.
]]
H.test("stance: the measured launch-from-crouch case, in its real bytes", function()
  H.assert.eq(Stance.of(0xFF, 1), "airborne",
    "swept out of a crouch: airborne is the stance")
  H.assert.eq(Stance.contradiction(0xFF, 1), true,
    "and both bytes being set is visible, not swallowed")
  H.assert.eq(Stance.is_crouching(1), true,
    "the crouch byte is still a true crouch reading")
  H.assert.eq(Stance.is_airborne(0xFF), true,
    "and 0xFF is airborne -- every zero-test in the ROM sees it")
  -- The control that makes the pair a measurement: swept while STANDING gives
  -- 0 overlap, so the byte is CARRIED rather than being noise in the air.
  H.assert.eq(Stance.contradiction(0xFF, 0), false,
    "swept while standing is not a contradiction")
end)

H.test("stance: contradiction() is false for every consistent combination", function()
  H.assert.eq(Stance.contradiction(0, 0), false, "standing is consistent")
  H.assert.eq(Stance.contradiction(0, 1), false, "crouching is consistent")
  H.assert.eq(Stance.contradiction(0, 2), false, "crouch attack is consistent")
  H.assert.eq(Stance.contradiction(1, 0), false, "airborne is consistent")
end)

H.test("stance: KIND values are the three strings, and distinct", function()
  H.assert.eq(Stance.KIND.standing, "standing", "standing")
  H.assert.eq(Stance.KIND.crouching, "crouching", "crouching")
  H.assert.eq(Stance.KIND.airborne, "airborne", "airborne")
  H.assert.ok(Stance.KIND.standing ~= Stance.KIND.crouching
              and Stance.KIND.crouching ~= Stance.KIND.airborne,
    "three distinct kinds, so a caller switching on them cannot collapse two")
end)

H.test("stance: a missing reading is never reported as a stance", function()
  -- The specific failure this prevents: memory.readbyte returning nil off a
  -- bad base, and the tape drawing a confident "standing" lane from it.
  H.assert.eq(Stance.of(nil, 0), nil, "nil AIR_STATE yields no stance")
  H.assert.eq(Stance.of(0, nil), nil, "nil IS_CROUCHING yields no stance")
  H.assert.eq(Stance.of(nil, nil), nil, "two nils yield no stance")
end)

H.test("stance: garbage never comes back as a stance or a true predicate", function()
  for _, v in ipairs({ "1", {}, true, -1, 256, 1.5 }) do
    H.assert.eq(Stance.is_crouching(v), false,
      "a non-byte is not crouching: " .. tostring(v))
    H.assert.eq(Stance.is_airborne(v), false,
      "a non-byte is not airborne: " .. tostring(v))
    H.assert.eq(Stance.of(v, 0), nil,
      "a non-byte AIR_STATE yields no stance: " .. tostring(v))
  end
end)

H.test("stance: 0/0 is standing and is not confused with an unreadable pair", function()
  -- These two must not be the same answer, which is why of() returns nil
  -- rather than "standing" on a bad read.
  H.assert.eq(Stance.of(0, 0), "standing", "a real grounded neutral reading")
  H.assert.ok(Stance.of(0, 0) ~= Stance.of(nil, nil),
    "'standing' and 'no reading' are different answers")
end)

H.test("stance: the module exposes no LANDED_STATE path at all", function()
  -- The Q-Bee Float trap, asserted structurally: LANDED_STATE means
  -- "standing" (2) in the ground machine and "airborne" (2) in the air one,
  -- so a stance predicate must never accept it. If someone adds a
  -- landed_state argument later, this fails and they have to read the header.
  for name in pairs(Stance) do
    H.assert.ok(not tostring(name):lower():find("landed"),
      "no member mentions LANDED_STATE: " .. tostring(name))
  end
end)

H.test("stance: is_crouching agrees with move-conditions' inline test", function()
  -- move-conditions.lua:68 has read `IS_CROUCHING ~= 0` since before this
  -- module existed. The decode CONFIRMED that line, so the two must not drift.
  for v = 0, 0xFF do
    H.assert.eq(Stance.is_crouching(v), (v ~= 0),
      ("byte 0x%02X matches the inline `~= 0` test"):format(v))
  end
end)
