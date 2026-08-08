--[[
  Spec for scripts/state/body-lane.lua -- the one derived row the phase tape
  draws beneath each player's block.

  WHAT CARRIES THE WEIGHT HERE, and why each of these is a check that has
  already caught a real class of mistake elsewhere in this repo:

    the two SIGNS      -- IS_CROUCHING is tested `~= 0` (a `== 1` drops every
                          crouching normal, which writes 2) and the guard byte
                          is tested SIGNED (`~= 0` reports a knocked-down
                          player, whose frame holds 0xFE, as guarding). Those
                          are opposite mistakes and both are swept here against
                          every byte 0..255, not against a hand-picked few.
    guard WINS         -- the ordering is a decision, so it is asserted at the
                          one input where it is visible: both bytes set.
    the SPLIT fires    -- the disagreement state is the module's only original
                          claim, and a state that can never be produced is a
                          state nobody will notice is broken.
    it can go vacuous  -- `of()` returns nil for an unreadable byte AND for a
                          standing player, and those draw identically. The last
                          group asserts `readable()` tells them apart, because
                          "no ink" is also exactly what a probe pointed at the
                          wrong address produces.

  EVERY CHECK IN HERE WAS MADE TO FAIL ONCE before being committed; the
  perturbation that broke each one is named in a comment beside it, so a reader
  can redo it rather than trust this paragraph.
]]

local H  = require("harness")
local BL = require("scripts.state.body-lane")
local G  = require("scripts.state.guard")
local S  = require("scripts.state.stance")

local A = H.assert

-- ---------------------------------------------------------------- crouch --

H.test("body lane: crouch stance (1) and crouch attack (2) both report crouch",
function()
  -- The trap stance.lua exists for. `== 1` here passes the first of these and
  -- fails the second, which is every crouching NORMAL in the game.
  -- PERTURBED: changing body-lane's call to `o.crouch_byte == 1` fails the
  -- second assertion.
  A.eq(BL.of{ crouch_byte = S.CROUCH_STANCE }, BL.STATE.crouch, "crouch stance")
  A.eq(BL.of{ crouch_byte = S.CROUCH_ATTACK }, BL.STATE.crouch, "crouch attack")
end)

H.test("body lane: a zero crouch byte is not a state", function()
  -- PERTURBED: `Stance.is_crouching` returning true for 0 makes this the
  -- commonest state in the game and the ribbon solid for the whole match.
  A.eq(BL.of{ crouch_byte = 0 }, nil, "standing")
end)

H.test("body lane: every non-zero crouch byte reports crouch, all 255 of them",
function()
  -- A SWEEP, not three samples. stance.lua records 29 register-fed writers in
  -- per-character handlers it did not read, so a third value is possible; the
  -- rule must be the byte being non-zero and nothing narrower.
  for b = 1, 255 do
    A.eq(BL.of{ crouch_byte = b }, BL.STATE.crouch, "crouch byte " .. b)
  end
end)

-- ----------------------------------------------------------------- guard --

H.test("body lane: the three named guard kinds all report guard", function()
  A.eq(BL.of{ frame_guard_byte = G.STANDING }, BL.STATE.guard, "standing guard")
  A.eq(BL.of{ frame_guard_byte = G.CROUCHING }, BL.STATE.guard, "crouching guard")
  A.eq(BL.of{ frame_guard_byte = G.AIR }, BL.STATE.guard, "air guard")
end)

H.test("body lane: the guard test is SIGNED -- 0x80..0xFF is not guarding",
function()
  -- 0xFE is Demitri's Knocked_Down? entry (guard.lua, 0x130D1C). A `~= 0` test
  -- reports a knocked-down player as blocking, which is the exact inverse of
  -- the truth at the moment it matters most.
  -- PERTURBED: swapping `Guard.is_guard_frame` for `~= 0` fails at b = 128.
  for b = 0x80, 0xFF do
    A.eq(BL.of{ frame_guard_byte = b }, nil, "signed-negative byte " .. b)
  end
  A.eq(BL.of{ frame_guard_byte = 0xFE }, nil, "the knocked-down entry")
end)

H.test("body lane: a positive guard byte with no name still reports guard",
function()
  -- WIDER THAN kind_of ON PURPOSE. The ROM's gate is `0 < v < 0x80`, so a value
  -- in 4..0x7F would block; narrowing to the three named kinds would report
  -- "not guarding" for a frame the game blocks with.
  -- PERTURBED: using `Guard.kind_of(...) ~= nil` in `of()` fails every b here.
  for b = 4, 0x7F do
    A.eq(BL.of{ frame_guard_byte = b }, BL.STATE.guard, "unnamed guard byte " .. b)
  end
  A.eq(BL.detail{ frame_guard_byte = 0x40 }.unexpected, true, "and it is flagged")
  A.eq(BL.detail{ frame_guard_byte = 0x40 }.guard_kind, nil, "with no kind")
end)

-- ------------------------------------------------------------ the ordering --

H.test("body lane: guard beats crouch when both are set", function()
  -- The design decision, asserted at the only input where it shows. Crouch
  -- blocking is the commonest tick on which both bytes are set.
  -- PERTURBED: swapping the two branches in `of()` fails this and nothing else,
  -- which is why it is asserted rather than left to the header.
  A.eq(BL.of{ crouch_byte = 1, frame_guard_byte = G.CROUCHING },
       BL.STATE.guard, "crouch-blocking is guarding")
end)

H.test("body lane: the states are mutually exclusive -- `of` returns one word",
function()
  -- The property the single ribbon depends on: every combination of the two
  -- bytes resolves to exactly one of three answers, never a pair.
  local seen = {}
  for c = 0, 255 do
    for _, g in ipairs({ 0, 1, 2, 3, 0x40, 0xFE }) do
      local v = BL.of{ crouch_byte = c, frame_guard_byte = g }
      A.ok(v == nil or v == BL.STATE.guard or v == BL.STATE.crouch,
           "unexpected state " .. tostring(v))
      seen[tostring(v)] = true
    end
  end
  -- NON-VACUITY: a loop that only ever produced nil would satisfy every
  -- assertion above by saying nothing.
  A.eq(seen["nil"], true, "saw the empty state")
  A.eq(seen[BL.STATE.guard], true, "saw guard")
  A.eq(seen[BL.STATE.crouch], true, "saw crouch")
end)

-- --------------------------------------------------------------- the split --

H.test("body lane: agreement is NOT a split, on all three named kinds",
function()
  -- The control. guard.lua says the two reads agree in practice, so these are
  -- the combinations the game is expected to produce and none may be flagged.
  A.eq(BL.detail{ frame_guard_byte = G.STANDING, crouch_byte = 0 }.split, false,
       "standing guard, not crouching")
  A.eq(BL.detail{ frame_guard_byte = G.CROUCHING, crouch_byte = 1 }.split, false,
       "crouching guard, crouching")
  A.eq(BL.detail{ frame_guard_byte = G.CROUCHING, crouch_byte = 2 }.split, false,
       "crouching guard, crouch-attack byte")
  A.eq(BL.detail{ frame_guard_byte = G.AIR, crouch_byte = 0 }.split, false,
       "air guard, not crouching -- every takeoff path clears it")
end)

H.test("body lane: the split FIRES when the two reads disagree", function()
  -- The module's only original claim, and the reason it is exposed at all: if
  -- this ever fires live, the finding is which of the ROM's two reads (0x0182F6
  -- and 0x018352) is stale.
  -- PERTURBED: hard-coding `out.split = false` fails all three of these and
  -- nothing in the group above, which is the pairing that makes both real.
  A.eq(BL.detail{ frame_guard_byte = G.STANDING, crouch_byte = 1 }.split, true,
       "standing guard while crouching")
  A.eq(BL.detail{ frame_guard_byte = G.CROUCHING, crouch_byte = 0 }.split, true,
       "crouching guard while not crouching")
  A.eq(BL.detail{ frame_guard_byte = G.AIR, crouch_byte = 1 }.split, true,
       "air guard while crouching")
end)

H.test("body lane: a split needs a NAMED kind and an actual guard", function()
  -- An unnamed kind has no expectation to disagree with, and a player who is
  -- merely crouching is not making two reads at all. Either would be a
  -- disagreement invented out of one measurement.
  A.eq(BL.detail{ frame_guard_byte = 0x40, crouch_byte = 1 }.split, false,
       "unnamed guard kind")
  A.eq(BL.detail{ crouch_byte = 1 }.split, false, "crouching, not guarding")
  A.eq(BL.detail{ frame_guard_byte = 0xFE, crouch_byte = 1 }.split, false,
       "knocked down, not guarding")
end)

H.test("body lane: detail carries the guard kind the ribbon cannot draw",
function()
  -- The hi/lo/air distinction is deliberately not on the ribbon (there is no
  -- legend chip for it). This is the assertion that it was KEPT rather than
  -- discarded -- without it, "it is still on the wire" is an empty claim.
  A.eq(BL.detail{ frame_guard_byte = G.STANDING }.guard_kind, G.KIND.standing)
  A.eq(BL.detail{ frame_guard_byte = G.CROUCHING }.guard_kind, G.KIND.crouching)
  A.eq(BL.detail{ frame_guard_byte = G.AIR }.guard_kind, G.KIND.air)
  A.eq(BL.detail{ crouch_byte = 1 }.guard_kind, nil, "not guarding, no kind")
end)

-- ------------------------------------------------- unreadable vs standing --

H.test("body lane: an unreadable byte draws nothing, exactly like standing",
function()
  -- Stated as a test rather than only in prose, because it is a deliberate
  -- collapse and a reader is entitled to see it asserted.
  A.eq(BL.of{ crouch_byte = nil, frame_guard_byte = nil }, nil, "nothing read")
  A.eq(BL.of{ crouch_byte = 0, frame_guard_byte = 0 }, nil, "standing")
  A.eq(BL.of(nil), nil, "no table at all")
  A.eq(BL.of("0"), nil, "a string is not a table")
end)

H.test("body lane: readable() is what tells those two apart", function()
  -- THE NON-VACUITY HOOK. Without this, a probe reading the wrong address
  -- produces an all-blank ribbon that satisfies every other check by saying
  -- nothing -- the failure CLAUDE.md names as "0 passes every downstream check".
  -- PERTURBED: making `readable` return true unconditionally passes the first
  -- two of these and fails the last three.
  A.eq(BL.readable{ crouch_byte = 0, frame_guard_byte = 0 }, true, "standing IS a reading")
  A.eq(BL.readable{ crouch_byte = 1 }, true, "one byte is enough")
  A.eq(BL.readable{}, false, "no bytes at all")
  A.eq(BL.readable{ crouch_byte = 1.5 }, false, "a fraction is not a byte")
  A.eq(BL.readable{ crouch_byte = 256 }, false, "out of range is not a byte")
end)

H.test("body lane: a fractional or out-of-range byte is never a state",
function()
  -- Both delegated modules reject these; asserted here so a future local
  -- shortcut in `of()` cannot quietly accept a value the caller computed rather
  -- than read.
  for _, bad in ipairs({ 1.5, -1, 256, 1e9 }) do
    A.eq(BL.of{ crouch_byte = bad }, nil, "crouch " .. bad)
    A.eq(BL.of{ frame_guard_byte = bad }, nil, "guard " .. bad)
  end
end)

-- ------------------------------------------------------------- the wire ----

H.test("body lane: the wire codes round-trip, and 0 is the empty state",
function()
  A.eq(BL.CODE.none, 0, "0 is what an unset byte already holds")
  A.eq(BL.NAME[BL.CODE.crouch], BL.STATE.crouch, "crouch round-trips")
  A.eq(BL.NAME[BL.CODE.guard], BL.STATE.guard, "guard round-trips")
  A.eq(BL.code_of(BL.STATE.guard), BL.CODE.guard, "name -> code")
end)

H.test("body lane: an unrecognised name becomes `none`, never a paintable state",
function()
  -- The same rule the scrub row keeps: a name the far side does not know must
  -- become "nothing to say", never a colour it would draw.
  -- PERTURBED: `return BodyLane.CODE[name] or BodyLane.CODE.guard` fails here.
  A.eq(BL.code_of("airborne"), BL.CODE.none, "a state that does not exist yet")
  A.eq(BL.code_of(nil), BL.CODE.none, "nil")
  A.eq(BL.code_of(42), BL.CODE.none, "not even a string")
end)

H.test("body lane: airborne is absent, and absent for a stated reason", function()
  -- THE SLOT IS DELIBERATE AND THE REASON MOVED. It was "airborne is not
  -- decoded"; scripts/state/airborne.lua now exists, so the reason is the band
  -- (there is no third legend chip at the rig's width -- see the margin_tape
  -- spec, which measures it) plus provenance: airborne is [ROM] while crouch
  -- and guard are [MEASURED] live, and one 3px row means one apparent
  -- confidence.
  --
  -- Asserted so that adding a third state is a test failure rather than a
  -- silent publication -- the chip budget has to be re-measured first.
  A.eq(BL.STATE.airborne, nil, "no airborne state in the vocabulary")
  A.eq(BL.CODE.airborne, nil, "and no code for one")
  A.eq(BL.code_of("airborne"), BL.CODE.none, "nor a way in through the wire")
  A.ok(type(BL.AIRBORNE_OPEN) == "string" and #BL.AIRBORNE_OPEN > 0,
       "the reservation is named")
  -- The note must still warn off the known-wrong rebuild. A reservation that
  -- stops saying WHY gets filled in wrongly by the next reader.
  A.ok(BL.AIRBORNE_OPEN:find("LANDED_STATE") ~= nil,
       "and it still names the wrong answer it exists to prevent")
end)

-- ------------------------------------------- the ring -> row walker --------

H.test("body lane: row_from keys the NEWEST tick at offset 0", function()
  -- The offset convention, asserted because an off-by-one here slides the whole
  -- ribbon one tick against the cells above it -- a class of error a photograph
  -- cannot settle. Same convention as Scrub.classify_all, deliberately.
  -- PERTURBED: `local i = n + off - 1` fails all three of these.
  local cells = { { body = "crouch" }, { body = nil }, { body = "guard" } }
  local row = BL.row_from(cells)
  A.eq(row[0], "guard", "the newest entry is offset 0")
  A.eq(row[-1], nil, "the hole is omitted, not written as a word")
  A.eq(row[-2], "crouch", "the oldest is the furthest back")
end)

H.test("body lane: row_from omits neutral ticks rather than naming them",
function()
  -- The map is sparse and the packer fills the holes. Writing "none" per
  -- neutral tick would cost a table entry on most ticks of most matches to say
  -- exactly what a hole already says.
  local cells = {}
  for i = 1, 50 do cells[i] = { body = nil } end
  cells[50] = { body = "guard" }
  local row = BL.row_from(cells)
  local n = 0
  for _ in pairs(row) do n = n + 1 end
  A.eq(n, 1, "one entry for one non-neutral tick")
  A.eq(row[0], "guard", "and it is the right one")
end)

H.test("body lane: a history with nothing in it is nil, not an empty row",
function()
  -- An empty map packs to no row, and "no row" is what the renderer must draw
  -- as no ribbon -- so returning {} would publish a measurement never made.
  -- PERTURBED: `return out` unconditionally fails all four of these.
  A.eq(BL.row_from(nil), nil, "no cells")
  A.eq(BL.row_from({}), nil, "an empty history")
  A.eq(BL.row_from({ { body = nil }, { body = nil } }), nil, "all neutral")
  A.eq(BL.row_from("not a table"), nil, "not even a table")
end)

H.test("body lane: row_from ignores a word that is not in the vocabulary",
function()
  -- The ring is written by phase-feed and read here; a state added on one side
  -- and not the other must not reach the wire as a colour the far end invents.
  local row = BL.row_from({ { body = "airborne" }, { body = "guard" } })
  A.eq(row[-1], nil, "an unknown word is not carried")
  A.eq(row[0], "guard", "and the real one still is")
end)

H.test("body lane: row_from respects its limit and stops at the ring's end",
function()
  local cells = {}
  for i = 1, 100 do cells[i] = { body = "crouch" } end
  local row = BL.row_from(cells, 10)
  A.eq(row[0], "crouch", "the newest is in")
  A.eq(row[-9], "crouch", "the tenth back is in")
  A.eq(row[-10], nil, "the eleventh is not")
  -- A limit longer than the history does not walk off the front.
  local short = BL.row_from({ { body = "guard" } }, 50)
  A.eq(short[0], "guard", "the one entry")
  A.eq(short[-1], nil, "and nothing before it")
end)
