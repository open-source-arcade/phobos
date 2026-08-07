--[[
  scripts/state/guard.lua -- the guardability predicate.

      lua scripts/tests/run.lua

  PASS is the suite's own "N passed, 0 failed" with these 16 included.

  WHAT THESE TESTS ARE ACTUALLY FOR

  The ROM decode lives in guard.lua's header and is checkable by reading the
  image. These pin the BEHAVIOUR derived from it -- the specific ways a
  guardability predicate goes wrong:

    * testing `~= 0` on frame+0x0B instead of the ROM's SIGNED `0 < v < 0x80`.
      The ROM branches on `ble` (0x0182FA), so 0xFE is negative and is not a
      guard frame -- and 0xFE is a real value in the tables (Demitri's
      `Knocked_Down?` entry, 0x130D1C). A `~= 0` predicate reports a
      knocked-down player as guarding, which is precisely backwards.
    * folding an unrecognised POSITIVE value into "not guarding", so a fourth
      guard kind in some character's table would never be noticed. is_guard_frame
      is deliberately wider than kind_of, and unexpected_kind() is the gap.
    * answering the air-guard question with the high/low table. Air guard is
      resolved earlier in the ROM and beats an airborne attacker ONLY.
    * returning a guessed outcome from an unreadable byte, which turns "no
      reading" into a confident "hit".
    * treating guardable as actionable -- covered by the blockstun/prejump
      pair below, which are the two cases that come apart.
]]

local H     = require("harness")
local Guard = require("scripts.state.guard")

H.test("guard: the guard-kind byte is a SIGNED test, not a zero test", function()
  -- 0x0182FA `ble.w` -- 0x80..0xFF are negative and are NOT guard frames.
  H.assert.eq(Guard.is_guard_frame(0), false, "0 is not a guard frame")
  H.assert.eq(Guard.is_guard_frame(1), true, "1 is the standing guard")
  H.assert.eq(Guard.is_guard_frame(3), true, "3 is the air guard")
  H.assert.eq(Guard.is_guard_frame(0xFE), false,
    "0xFE reads as -2 under `ble` -- Demitri's Knocked_Down? frame (0x130D1C)")
  H.assert.eq(Guard.is_guard_frame(0x80), false, "0x80 is the first negative byte")
  H.assert.eq(Guard.is_guard_frame(0x7F), true, "0x7F is still positive")
end)

H.test("guard: the three named kinds are the ones found in every table", function()
  H.assert.eq(Guard.kind_of(1), Guard.KIND.standing, "1 -> standing guard")
  H.assert.eq(Guard.kind_of(2), Guard.KIND.crouching, "2 -> crouching guard")
  H.assert.eq(Guard.kind_of(3), Guard.KIND.air, "3 -> air guard")
  H.assert.eq(Guard.kind_of(0), nil, "0 is not a guard frame at all")
end)

H.test("guard: a positive value we cannot name is VISIBLE, not swallowed", function()
  -- The ROM would let 4 past `ble`; no animation table read holds it. The
  -- module must not pretend it is "not guarding" -- that is how a fourth
  -- guard kind in an unscanned character's table would go undetected.
  H.assert.eq(Guard.is_guard_frame(4), true, "the ROM accepts 4")
  H.assert.eq(Guard.kind_of(4), nil, "but this decode cannot name it")
  H.assert.eq(Guard.unexpected_kind(4), true, "so it is reported separately")
  H.assert.eq(Guard.unexpected_kind(1), false, "a named kind is not unexpected")
  H.assert.eq(Guard.unexpected_kind(0), false, "a non-guard frame is not unexpected")
  H.assert.eq(Guard.unexpected_kind(0xFE), false, "a negative byte is not unexpected")
end)

H.test("guard: a non-byte never yields a guessed answer", function()
  H.assert.eq(Guard.kind_of(nil), nil, "nil is not a stance")
  H.assert.eq(Guard.is_guard_frame(nil), false, "nil is not a guard frame")
  H.assert.eq(Guard.kind_of(1.5), nil, "a fractional value is a caller bug")
  H.assert.eq(Guard.kind_of(-1), nil, "a byte is 0..0xFF")
  H.assert.eq(Guard.kind_of(0x100), nil, "a byte is 0..0xFF")
  H.assert.eq(Guard.would_block({ frame_guard_byte = nil }), nil,
    "an unreadable guard byte returns nil, not `hit`")
end)

H.test("guard: lows beat a standing guard, and only those four", function()
  -- 0x018358..0x01837C, the IS_CROUCHING == 0 arm.
  for _, t in ipairs({ 0x02, 0x03, 0x38, 0x39 }) do
    H.assert.eq(Guard.beats_guard(Guard.KIND.standing, t), true,
      ("hit type %#04x defeats a standing guard"):format(t))
  end
  H.assert.eq(Guard.beats_guard(Guard.KIND.standing, 0x04), false,
    "an unlisted type is blocked standing")
  H.assert.eq(Guard.beats_guard(Guard.KIND.standing, 0x4D), false,
    "an OVERHEAD is blocked standing -- that is the whole point of the split")
end)

H.test("guard: overheads beat a crouching guard, and only those six", function()
  -- 0x018384..0x0183BC, the IS_CROUCHING ~= 0 arm.
  for _, t in ipairs({ 0x4D, 0x4A, 0x2C, 0x37, 0x42, 0x48 }) do
    H.assert.eq(Guard.beats_guard(Guard.KIND.crouching, t), true,
      ("hit type %#04x defeats a crouching guard"):format(t))
  end
  H.assert.eq(Guard.beats_guard(Guard.KIND.crouching, 0x02), false,
    "a LOW is blocked crouching")
  H.assert.eq(Guard.beats_guard(Guard.KIND.crouching, 0x01), false,
    "an unlisted type is blocked crouching")
end)

H.test("guard: the two height tables are disjoint", function()
  -- If a type appeared in both, no stance could block it and it would be an
  -- unblockable -- which is a different mechanism (0x2D, tested earlier).
  for t in pairs(Guard.BEATS_STANDING) do
    H.assert.eq(Guard.BEATS_CROUCHING[t], nil,
      ("hit type %#04x must not defeat both stances"):format(t))
  end
end)

H.test("guard: hit type 0x2D is never blocked, whatever the stance", function()
  -- 0x0182E8, tested BEFORE the guard frame is read.
  H.assert.eq(Guard.UNBLOCKABLE_HIT_TYPE, 0x2D, "the sentinel from 0x0182E8")
  H.assert.eq(Guard.beats_guard(Guard.KIND.standing, 0x2D), true, "beats standing")
  H.assert.eq(Guard.beats_guard(Guard.KIND.crouching, 0x2D), true, "beats crouching")
  H.assert.eq(Guard.would_block({ frame_guard_byte = 1, hit_type = 0x2D }), false,
    "and it beats the whole predicate")
end)

H.test("guard: an air guard stops an AIRBORNE attacker and nothing else", function()
  -- 0x018322/0x018326 -- attacker on the ground -> HIT.
  H.assert.eq(Guard.air_guard_beaten(1, 0), false,
    "an airborne attacker is air-blocked")
  H.assert.eq(Guard.air_guard_beaten(0, 0), true,
    "a GROUNDED attacker beats an air guard -- you cannot air-block ground normals")
end)

H.test("guard: a move flagged at 0xFF801D refuses air guard even in the air", function()
  -- 0x018314/0x018318.
  H.assert.eq(Guard.air_guard_beaten(1, 1), true,
    "the move property overrides the airborne attacker")
  H.assert.eq(Guard.air_guard_beaten(1, 0), false, "and 0 does not")
end)

H.test("guard: air guard is not answered by the high/low table", function()
  -- Passing the air kind to beats_guard must not silently use a ground table.
  H.assert.eq(Guard.beats_guard(Guard.KIND.air, 0x02), false,
    "a LOW does not 'beat' an air guard -- the question is the attacker's height")
  H.assert.eq(Guard.beats_guard(Guard.KIND.air, 0x4D), false,
    "nor does an OVERHEAD")
end)

H.test("guard: would_block routes the air kind through the air rule", function()
  H.assert.eq(Guard.would_block({
    frame_guard_byte = 3, attacker_air_state = 1, hit_type = 0x02,
  }), true, "air guard vs an airborne attacker blocks, even a LOW hit type")
  H.assert.eq(Guard.would_block({
    frame_guard_byte = 3, attacker_air_state = 0, hit_type = 0x01,
  }), false, "air guard vs a grounded attacker is a hit")
  H.assert.eq(Guard.would_block({ frame_guard_byte = 3, attacker_air_state = nil }), nil,
    "without the attacker's air state there is no answer")
end)

H.test("guard: would_block on the ground kinds", function()
  H.assert.eq(Guard.would_block({ frame_guard_byte = 1, hit_type = 0x01 }), true,
    "standing guard blocks a mid")
  H.assert.eq(Guard.would_block({ frame_guard_byte = 1, hit_type = 0x38 }), false,
    "standing guard loses to a low")
  H.assert.eq(Guard.would_block({ frame_guard_byte = 2, hit_type = 0x38 }), true,
    "crouching guard blocks that same low")
  H.assert.eq(Guard.would_block({ frame_guard_byte = 2, hit_type = 0x4A }), false,
    "crouching guard loses to an overhead")
end)

H.test("guard: a non-guard frame is a hit before any other byte is consulted", function()
  -- This is the ROM's first gate and the whole "you cannot guard once you
  -- have committed" finding. No hit type is needed to answer it.
  H.assert.eq(Guard.would_block({ frame_guard_byte = 0 }), false,
    "a non-guard frame is hit, and needs no hit type to say so")
  H.assert.eq(Guard.would_block({ frame_guard_byte = 0xFE }), false,
    "so is a negative one")
end)

H.test("guard: PREJUMP and BLOCKSTUN are the cases guardable != actionable", function()
  -- Prejump: committed, frame+0x0B == 0, and the proximity-guard entry is not
  -- reached from the prejump machine. Not actionable, not guardable.
  H.assert.eq(Guard.would_block({ frame_guard_byte = 0, hit_type = 0x01 }), false,
    "prejump frames carry 0 -- committed and unguarded")
  -- Blockstun: not actionable, but the guard animation is still on screen, so
  -- the next attack of a blockstring is blocked too. That is jailing, and
  -- 0x027688 tests this same byte to keep proximity block engaged.
  H.assert.eq(Guard.would_block({ frame_guard_byte = 1, hit_type = 0x01 }), true,
    "blockstun frames still carry 1 -- not actionable, still guarding")
end)

H.test("guard: the caveat this module refuses to model is stated, not hidden", function()
  -- 0x01831C's attacker +0x008 bypasses the airborne requirement. The byte is
  -- unnamed and unestablished, so the module must advertise the gap rather
  -- than quietly implement a guess.
  H.assert.eq(type(Guard.AIR_GUARD_CAVEAT), "string", "the caveat is exposed")
  H.assert.eq(Guard.AIR_GUARD_CAVEAT:find("0x008", 1, true) ~= nil, true,
    "and it names the byte a reader would need to chase")
end)
