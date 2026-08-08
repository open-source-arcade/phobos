--[[
  THE TOP HUD, ELEMENT BY ELEMENT -- which sprite entries belong to which part
  of the life-bar strip, and the arithmetic for hiding one without touching
  anything the game reads.

  Full decode with byte citations: docs/hud-elements-decoded.md
  Why this is game-side at all:    docs/video-layers-decoded.md  (the HUD is
  sprites and no nSpriteEnable band cuts it finer -- `[MEASURED 2026-08-06]`).

  OFFLINE CHECK
    lua scripts/tests/run.lua        # hud_elements_spec

  WHAT THIS MODULE IS
    The game builds the whole top HUD into ONE list in work RAM every frame,
    and the list has a fixed layout `[ROM]`:

      0xFF5D92  word   sprite-program opcode, always 4
      0xFF5D94  word   capacity reservation
      0xFF5D96  word   ENTRY COUNT MINUS ONE      (it is a dbra counter)
      0xFF5D98  ...    entries, 8 bytes each: tile, attr, Xoff, Yoff

    ELEMENTS is where each part starts and how many entries it owns. The
    numbers come from the three emitters, not from counting pixels:

      0x089370  name plates + a 10-entry block copied from ROM 0x089834
      0x0893FA  one nine-entry life gauge, called once per player
      0x089736  the round timer and an appended block  -- NOT modelled here,
                because its offset depends on everything before it and that
                is `[OPEN]`.

    12 + 9 + 9 = 30 entries, and the game's own counter reads 0x1D = 29 =
    30 - 1. The layout agrees with the count the game keeps, which is the
    check that the decomposition is real rather than a sum that matched.

  WHAT IT IS NOT
    It reads and writes NO memory of its own. `locate` and `plan` take a
    reader function; the caller supplies it. That is what lets the spec drive
    every branch, including the ones a live rig would make hard to reach --
    a list that is not there yet, a count that is short, an object that moved.

  THE HIDE PRIMITIVE, AND WHY IT IS THIS ONE
    `[ROM]` 0x01BB0A computes an entry's screen position as

      screen_x = (Xoff + 0x40  + objX) & 0x3FF
      screen_y = (Yoff + 0x100 - objY) & 0x3FF

    and hiding adds HIDE_SHIFT (0x200) to the Yoff the game wrote, which puts
    the entry at the ANTIPODE of where it was in the 0x400 coordinate space.
    That is deliberately a RELATIVE rule -- see HIDE_SHIFT below for the
    absolute one that was tried first and was wrong.

    Writing the Y and nothing else matters: the tile, the palette and the X
    are left exactly as the game wrote them, so restoring is one word, and a
    hidden element that the game rebuilds mid-hide comes back correct rather
    than corrupt.

    THE ALTERNATIVES WERE WORSE, and both are the kind that look fine until
    they do not. Zeroing the tile assumes tile 0 is blank, which is nowhere
    established for this game's GFX ROM. Shortening the count at 0xFF5D96
    only ever hides the TAIL of the list, so it cannot express "the bar but
    not the plates" -- which is the whole request.

  THE WRITE HAS TO LAND MID-FRAME
    The game builds this list AND consumes it inside one emulated frame, so
    emu.registerbefore and emu.registerafter both sit outside the window and
    neither can suppress an element that is rebuilt every frame. That is the
    same race docs/video-layers-decoded.md warns about for object RAM at
    0x708000. memory.hookexec is the way in; HOOK_SITES below is where.
--]]

local HudElements = {}

-- The list, and the three words of header in front of the entries. `[ROM]`
-- 0x0891E0: `lea -0x226E(a5),a1` with A5 = 0xFF8000, then three `move.w #n,(a1)+`.
HudElements.LIST_BASE     = 0xFF5D92
HudElements.LIST_OPCODE   = HudElements.LIST_BASE + 0x00  -- always 4
HudElements.LIST_CAPACITY = HudElements.LIST_BASE + 0x02
HudElements.LIST_COUNT    = HudElements.LIST_BASE + 0x04  -- entry count MINUS ONE
HudElements.ENTRY_BASE    = HudElements.LIST_BASE + 0x06  -- 0xFF5D98

-- The program opcode the interpreter at 0x01BA6A dispatches on for this list.
-- Written once at 0x0891E8 and never again, so it doubles as the signature
-- that says "the HUD list is set up" -- see `locate`.
HudElements.PROGRAM_OPCODE = 4

HudElements.ENTRY_BYTES = 8      -- tile, attr, Xoff, Yoff
HudElements.WORD_TILE   = 0
HudElements.WORD_ATTR   = 2
HudElements.WORD_XOFF   = 4
HudElements.WORD_YOFF   = 6

-- The six HUD task slots. `[ROM]` 0x088FE8: base 0xFFE800, stride 0x200, six
-- of them. Two of the six carry annotations naming them for what they hold
-- (0xFFF000 super meters, 0xFFF200 life bar) but WHICH slot runs which
-- handler is `[OPEN]`, so nothing here indexes by slot number -- `locate`
-- finds the top-HUD object by its signature instead.
HudElements.SLOT_BASE   = 0xFFE800
HudElements.SLOT_STRIDE = 0x200
HudElements.SLOT_COUNT  = 6

-- Object fields this module reads. `[ROM]` 0x01BA6A / 0x01BA2E.
HudElements.OBJ_DRAW_ENABLE = 0x01   -- byte; zero -> the object emits nothing
HudElements.OBJ_X           = 0x10   -- word
HudElements.OBJ_Y           = 0x14   -- word
HudElements.OBJ_PROGRAM     = 0x1C   -- longword; == LIST_BASE on the top HUD

-- Where a mid-frame write must be hooked. `[ROM]` both are the instruction
-- immediately after the last gauge emitter returns, on the two paths that
-- build this list: case_1's steady state and case_4's round-start build.
HudElements.HOOK_SITES = { 0x089310, 0x0892AE }

-- The screen-position arithmetic from 0x01BB1E..0x01BB3A, and the mask it
-- applies. Named rather than inlined because the spec asserts on them.
HudElements.POS_MASK  = 0x3FF
HudElements.X_BIAS    = 0x40
HudElements.Y_BIAS    = 0x100

--[[ How far a hidden entry is moved: HALF the coordinate space, so it lands
  at the ANTIPODE of wherever it was.

  THIS IS A RELATIVE RULE ON PURPOSE, and the first version of it was an
  absolute one that was wrong. That version parked entries at a fixed
  "off-screen" Y of 0x300 and asserted 0x300 > 224 lines -- but the value the
  ROM computes here is not a pixel row. Between it and a scanline sit the
  CPS2 global sprite Y offset at 0xFF803E and FBNeo's own nShiftY
  (docs/video-layers-decoded.md section 6), and NEITHER is modelled here. The
  give-away was the game's own name plate: Yoff 0xFFF8 comes out of this
  expression as 248, which the absolute rule called off-screen for something
  that is plainly drawn at the top of the screen. `[OPEN]` what the absolute
  mapping is; nothing below needs it.

  The antipode needs no mapping at all. Everything this list draws sits in
  one HUD strip, far narrower than 0x200 of the 0x400 space, so moving an
  entry 0x200 away is guaranteed to leave that strip: the circular distance
  is 0x200, the strip is under 0x100 wide, and 0x200 is the maximum
  separation two points can have in a 0x400 space -- there is no shift that
  does better and none that can wrap back.
--]]
HudElements.HIDE_SHIFT = 0x200

--[[ THE ELEMENTS.

  `offset` is bytes from ENTRY_BASE; `entries` is how many 8-byte entries the
  element owns. Both are `[ROM]` -- see docs/hud-elements-decoded.md §4 for
  the instruction behind each row.

  THE FOUR ORNAMENT ROWS ARE NAMED FOR THEIR POSITION, NOT FOR WHAT THEY
  DRAW, and that is deliberate. Their counts, tiles, attribute words and X/Y
  offsets are byte-cited; what the tiles DEPICT has not been photographed,
  and a tile number does not name a picture. Naming them from the geometry
  would publish a guess in a menu label, which is the exact failure mode this
  repo keeps paying for. verify_hud_elements.lua photographs one group at a
  time; one run names them and these labels are expected to change once.
--]]
HudElements.ELEMENTS = {
	{ kind = "p1_name", offset = 0x00, entries = 1,
	  label = "P1 Name Plate",
	  note = "tile from the per-character table at ROM 0x089884, attr 0x112A, "
	      .. "X -56, Y -8. Rebuilt only when a character changes." },
	{ kind = "p2_name", offset = 0x08, entries = 1,
	  label = "P2 Name Plate",
	  note = "same, mirrored: attr 0x1110, X +24, Y -8." },
	{ kind = "p1_frame", offset = 0x10, entries = 3,
	  label = "P1 Bar Surround",
	  note = "three stacked pieces, tiles 0490/04A0/04B0, X -96/-64/-48, "
	      .. "Y -16/0/+16. WHAT IT DEPICTS IS [OPEN] -- photograph it." },
	{ kind = "p2_frame", offset = 0x28, entries = 3,
	  label = "P2 Bar Surround",
	  note = "the mirror of P1 Bar Surround (attribute flip bit 0x20 clear), "
	      .. "X 0/0/0. WHAT IT DEPICTS IS [OPEN]." },
	{ kind = "p1_outer", offset = 0x40, entries = 2,
	  label = "P1 Outer Pair",
	  note = "tiles 0610/0698 at X -200, Y -11/-27. [OPEN] what it depicts." },
	{ kind = "p2_outer", offset = 0x50, entries = 2,
	  label = "P2 Outer Pair",
	  note = "the mirror, X +24/+72. [OPEN] what it depicts." },
	{ kind = "p1_gauge", offset = 0x60, entries = 9,
	  label = "P1 Life Bar",
	  note = "the gauge itself: nine 16-pixel pieces at Y -9, tiles chosen "
	      .. "per depletion by 0x0893FA. REBUILT EVERY FRAME." },
	{ kind = "p2_gauge", offset = 0xA8, entries = 9,
	  label = "P2 Life Bar",
	  note = "the mirror of P1 Life Bar. REBUILT EVERY FRAME." },
}

-- The entries the table above accounts for. The game's own counter at
-- LIST_COUNT holds this minus one once both gauges have been emitted; a
-- caller that finds a smaller count is looking at a half-built list and
-- should do nothing. `modelled_entries()` is what makes that comparison
-- possible without restating 30 anywhere.
function HudElements.modelled_entries()
	local n = 0
	for i = 1, #HudElements.ELEMENTS do
		local e = HudElements.ELEMENTS[i]
		local last = (e.offset / HudElements.ENTRY_BYTES) + e.entries
		if last > n then n = last end
	end
	return n
end

function HudElements.element(kind)
	for i = 1, #HudElements.ELEMENTS do
		if HudElements.ELEMENTS[i].kind == kind then return HudElements.ELEMENTS[i] end
	end
	return nil
end

-- Byte address of word `word_offset` of entry `n` (0-based) of `element`.
function HudElements.entry_word_address(element, n, word_offset)
	return HudElements.ENTRY_BASE + element.offset
		+ (n * HudElements.ENTRY_BYTES) + word_offset
end

-- Every Yoff address an element owns, in order. This is the whole write set
-- for hiding it, and the spec asserts the addresses do not overlap between
-- elements -- an off-by-one in ELEMENTS would otherwise hide a neighbour.
function HudElements.y_addresses(element)
	local out = {}
	for n = 0, element.entries - 1 do
		out[#out + 1] = HudElements.entry_word_address(element, n, HudElements.WORD_YOFF)
	end
	return out
end

--[[ Read back the Y words an element owns, so a caller can put back EXACTLY
  what was there rather than a value it recomputed.

  THIS IS NOT OPTIONAL BOOKKEEPING, and the asymmetry is the reason. The two
  gauges are rebuilt by 0x0893FA every frame, so un-hiding them is free --
  stop writing and the next frame is correct. The other twelve entries are
  written by 0x089370, which EARLY-OUTS unless a CHAR_ID changed `[ROM]`
  0x08937C..0x0893F4. Stop writing those and they stay parked off-screen
  until somebody picks a different character.

  So a "Game Default" that just went quiet would strand the name plates and
  the surround hidden, possibly for the rest of the session, with the menu
  saying they are visible. `CLAUDE.md`: you cannot be left in a hidden
  picture. Snapshot, then put back the snapshot.
--]]
function HudElements.snapshot_element(read16, element)
	local out = {}
	local addrs = HudElements.y_addresses(element)
	for i = 1, #addrs do out[i] = read16(addrs[i]) end
	return out
end

-- The writes that undo a hide. Refuses a snapshot whose length does not match
-- the element rather than restoring part of it: a partial restore leaves some
-- entries parked and reads, from the menu, exactly like a working restore.
function HudElements.restore_writes(element, saved)
	local addrs = HudElements.y_addresses(element)
	if type(saved) ~= "table" or #saved ~= #addrs then return nil end
	local out = {}
	for i = 1, #addrs do
		out[i] = { address = addrs[i], value = saved[i] }
	end
	return out
end

-- The Yoff that parks an entry, given the Yoff THE GAME WROTE. Computed from
-- the natural value rather than from the live one, which is what makes it
-- IDEMPOTENT: the twelve persistent entries are not rebuilt between frames
-- (0x089370 early-outs), so a rule that shifted whatever it found would move
-- them another 0x200 every frame and bring them straight back into view on
-- the second one. The caller keeps the natural value in a snapshot.
function HudElements.hidden_yoff(natural_yoff)
	return (natural_yoff + HudElements.HIDE_SHIFT) % 0x10000
end

-- Distance between two screen Y values the short way round the 0x400 space.
-- The spec asserts this is exactly HIDE_SHIFT for every hide, which is the
-- claim "it moved as far as it is possible to move" stated so it can fail.
function HudElements.circular_gap(a, b)
	local span = HudElements.POS_MASK + 1
	local d = (a - b) % span
	if d > span / 2 then d = span - d end
	return d
end

-- The forward direction, so the spec can check the two against each other
-- rather than checking hidden_yoff against a number somebody typed.
function HudElements.screen_y(yoff, obj_y)
	return (yoff + HudElements.Y_BIAS - obj_y) % (HudElements.POS_MASK + 1)
end

function HudElements.screen_x(xoff, obj_x)
	return (xoff + HudElements.X_BIAS + obj_x) % (HudElements.POS_MASK + 1)
end

-- How wide the HUD strip is allowed to be, in the 0x400 coordinate space.
-- Every entry this list draws belongs to one horizontal band across the top
-- of the screen, so their screen Y values must cluster; a spread wider than
-- this means an offset in ELEMENTS points at something that is not part of
-- this HUD. Used by the probe as a non-vacuity check on the map itself.
HudElements.STRIP_SPAN = 0x100

--[[ Find the top-HUD object among the six slots.

  BY SIGNATURE, NOT BY SLOT NUMBER. Which slot runs handler 1 is `[OPEN]`
  (the allocator pops a free list at 0xFF797E), and a slot index guessed from
  an annotation comment would be a number nobody checked. The signature is
  exact and cheap: the object whose +0x1C program pointer is LIST_BASE is by
  construction the one that draws this list, because 0x0891E4 is the only
  instruction in the image that writes that value.

  `read32` / `read16` are supplied by the caller. Returns the slot address,
  or nil plus a reason -- the reason matters, because "the HUD is not built
  yet" and "the HUD moved" want different responses from a probe and look
  identical from a bare nil.
--]]
function HudElements.locate(read32)
	for i = 0, HudElements.SLOT_COUNT - 1 do
		local slot = HudElements.SLOT_BASE + (i * HudElements.SLOT_STRIDE)
		if read32(slot + HudElements.OBJ_PROGRAM) == HudElements.LIST_BASE then
			return slot
		end
	end
	return nil, "no slot's +0x1C points at the HUD list"
end

--[[ THE DECISION. Pure: it reads through `read16`, writes nothing.

  `want` is { <kind> = true, ... } for the elements to hide. Returns

    { ok = bool, reason = string|nil, writes = { {address=, value=}, ... },
      entries_seen = number, obj = slot|nil }

  `writes` is empty when there is nothing to do OR when the list is not in a
  state worth writing into, and `ok` is what separates those. A caller that
  keys on #writes alone cannot tell "nothing hidden" from "the HUD is not
  there", and those need different handling: the first is normal, the second
  means a toggle is silently doing nothing.

  THE GUARDS ARE THE POINT. Three of them, in the order they can fail:

    * no slot points at the list         -- pre-match, or the HUD moved
    * the program opcode is not 4        -- the list header is not built yet
    * the count is short                 -- 0x089370 or a gauge has not run

  The third is the one that would otherwise corrupt something. The gauges sit
  at the END of the modelled region, so a list that only 0x089370 has written
  is 12 entries long and a write aimed at +0x60 lands past the entries the
  interpreter will read -- harmless this frame, and then NOT harmless the
  moment the game extends the list under it.
--]]
function HudElements.plan(read16, read32, want, saved)
	local out = { ok = false, writes = {}, entries_seen = 0, obj = nil }

	local slot, why = HudElements.locate(read32)
	if not slot then
		out.reason = why
		return out
	end
	out.obj = slot

	if read16(HudElements.LIST_OPCODE) ~= HudElements.PROGRAM_OPCODE then
		out.reason = "list header not built (opcode word is not "
			.. HudElements.PROGRAM_OPCODE .. ")"
		return out
	end

	-- The game stores count-1, because it is a dbra counter.
	local entries = read16(HudElements.LIST_COUNT) + 1
	out.entries_seen = entries
	local need = HudElements.modelled_entries()
	if entries < need then
		out.reason = ("list is %d entries, the model needs %d")
			:format(entries, need)
		return out
	end

	out.ok = true
	if type(want) ~= "table" then return out end

	-- MENU ORDER, not `pairs` order. Two runs of the same code disagreeing is
	-- the cheapest check there is (docs/measurement.md), and a probe that
	-- compares write lists between runs cannot use one built from a hash.
	--
	-- `saved[kind]` is the natural Y words from before this element was first
	-- parked. When it is absent -- the first frame of a hide -- the live
	-- values ARE the natural ones, because nothing has been written yet.
	for i = 1, #HudElements.ELEMENTS do
		local e = HudElements.ELEMENTS[i]
		if want[e.kind] then
			local addrs = HudElements.y_addresses(e)
			local nat = (type(saved) == "table") and saved[e.kind] or nil
			for j = 1, #addrs do
				local natural = (nat and nat[j]) or read16(addrs[j])
				out.writes[#out.writes + 1] = {
					address = addrs[j],
					value = HudElements.hidden_yoff(natural),
				}
			end
		end
	end
	return out
end

return HudElements
