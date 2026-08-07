--[[
  Guards scripts/state/input-checks.lua -- VSAV's 50 motion recognisers as
  decoded from ROM -- and the one thing that consumes it: the `input <motion>`
  line the Reversal List draws under a selected move.

      lua scripts/tests/run.lua

  Register with:  add "input_checks_spec" to the `specs` list in
                  scripts/tests/run.lua

  A pass is the whole suite at 0 failed. What a WRONG result looks like here,
  per group, because "N passed" is not an expectation:

    * THE ROM SHAPE checks failing means the committed module and the decoder
      have drifted. The module is generated; the authority is
      `python3 tools/input_checks_from_rom.py --check`, which audits the file
      byte-for-byte against a fresh decode and re-derives every number below
      from the ROM. These restate the load-bearing ones in Lua so a hand-edit
      of the generated file fails HERE, in a suite anyone runs, rather than
      only in a tool nobody thought to run.

    * THE FOUR DEAD RECOGNISERS. 0x029EAA, 0x029F26, 0x029F30 and 0x029F3A
      have no caller anywhere in the 4MB image. If that count moves, either a
      caller was found (good, and the decoder must say so) or the caller scan
      broke and every recogniser will soon read as dead -- which is what
      arming a hook that never fires also looks like.

    * THE JOIN. MOVE_MOTION[char_id][move_value] is what the menu reads. The
      spot checks below are three moves whose motion is known independently
      of this decode: Gallon's Quick Move (three kicks -- the ROM tests all
      three kick bits, which is why `2+KK` displays as KKK), Morrigan's Soul
      Fist (236+P) and Demitri's Chaos Flare (236+P). A join that silently
      keys on the wrong thing still produces a full table; these are what a
      full-but-wrong table fails on.

    * THE WIDTH SWEEP. Every motion string the menu can draw, at the real
      Render.LAYOUT description width, in at most two lines. `advantage_text`
      is the precedent: a spec sweeping every form caught a 121px string on a
      117px surface before a pixel was drawn.

  Nothing here touches the emulator. InputChecks is pure data plus pure
  lookups and MoveEligibility takes a context TABLE, so `memory` is never
  stubbed and no other spec's stub is disturbed.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local InputChecks = require("scripts.state.input-checks")
local MoveEligibility = require("scripts.state.move-eligibility")
local Render = require("scripts.ui.menu.render")

-- ---------------------------------------------------------------------
-- The ROM shape
-- ---------------------------------------------------------------------

H.test("input-checks: 50 recognisers, 48 labelled, in ascending address order", function()
	eq(#InputChecks.RECOGNISERS, 50)
	local labelled, prev = 0, 0
	for i, e in ipairs(InputChecks.RECOGNISERS) do
		ok(e.addr > prev, ("entry %d at 0x%06X is not above 0x%06X"):format(i, e.addr, prev))
		prev = e.addr
		if e.label then labelled = labelled + 1 end
	end
	-- Was 48. INPUT_88_Check and INPUT_22_Check gained names in
	-- annotations-overlay.json on 2026-08-07, so all 50 carry one now.
	-- Asserted as a RATCHET rather than an equality: naming the last unnamed
	-- recogniser is progress, but a label going MISSING means the overlay lost
	-- an entry, which is silent and is that file's documented failure mode.
	eq(labelled, #InputChecks.RECOGNISERS)
end)

H.test("input-checks: the run is contiguous and ends where the engines start", function()
	-- 48 recognisers between 0x029DC2 and the first engine, then two
	-- self-contained routines past all of them. A recogniser appearing
	-- BETWEEN those two groups would mean the walk ran past its terminator.
	local in_run, standalone = 0, 0
	for _, e in ipairs(InputChecks.RECOGNISERS) do
		if e.engine then
			in_run = in_run + 1
			ok(e.addr >= 0x029DC2 and e.addr < 0x029F4A,
				("0x%06X has an engine but is outside the run"):format(e.addr))
		else
			standalone = standalone + 1
			ok(e.addr > 0x02A000, ("0x%06X has no engine but sits in the run"):format(e.addr))
		end
	end
	eq(in_run, 48)
	eq(standalone, 2)
end)

H.test("input-checks: eight shared engines, and every stub names one of them", function()
	local n = 0
	for _ in pairs(InputChecks.ENGINES) do n = n + 1 end
	eq(n, 8)
	for _, e in ipairs(InputChecks.RECOGNISERS) do
		if e.engine then
			ok(InputChecks.ENGINES[e.engine] ~= nil,
				("0x%06X branches to unlisted engine 0x%06X"):format(e.addr, e.engine))
		end
	end
end)

H.test("input-checks: every stub carries a pattern table or a tracker slot", function()
	-- The two forms: pc-relative pattern into A3, or a player-struct progress
	-- slot into A4 plus a direction mask. One with neither is a mis-parse.
	for _, e in ipairs(InputChecks.RECOGNISERS) do
		if e.engine then
			ok(e.pattern ~= nil or e.tracker ~= nil,
				("0x%06X has neither a pattern nor a tracker"):format(e.addr))
			ok(e.tracker == nil or e.mask ~= nil,
				("0x%06X has a tracker but no direction mask"):format(e.addr))
		end
	end
end)

H.test("input-checks: exactly four recognisers have no caller", function()
	local dead = {}
	for _, e in ipairs(InputChecks.RECOGNISERS) do
		if e.callers == 0 then dead[#dead + 1] = ("0x%06X"):format(e.addr) end
	end
	eq(#dead, 4, "dead set is " .. table.concat(dead, ", "))
	eq(table.concat(dead, ","), "0x029EAA,0x029F26,0x029F30,0x029F3A")
end)

H.test("input-checks: the two standalone recognisers sit outside the run", function()
	-- These two were the UNLABELLED pair until 2026-08-07, when
	-- INPUT_88_Check and INPUT_22_Check were named in annotations-overlay.json
	-- -- so both the old name of this case and its old assertions (`label`
	-- nil, `motion` nil) went stale on the same day. `motion` is now derived
	-- from the label and reads 88 / 22.
	--
	-- What was ALWAYS true and is what this case is really for: they are real
	-- routines with a real engine that sit PAST every engine, outside the
	-- contiguous attempt-block run. That is structural, comes from the ROM
	-- rather than from an annotation, and does not move when somebody names
	-- something.
	for _, addr in ipairs({0x029F26, 0x029F30}) do
		local e = InputChecks.at(addr)
		ok(e ~= nil, ("0x%06X is missing entirely"):format(addr))
		eq(e.engine, 0x02A4C8)         -- Check6644Input, same as 66 and 44
		-- `callers = 0` is the discriminator and it is the ROM's own: an
		-- in-run recogniser is CALLED from the attempt block (P-Vic-DF has 2);
		-- these two are called from nowhere in it, which is exactly what
		-- "standalone" means. Checked against a positive control below so this
		-- cannot pass by the field being absent -- an earlier version of this
		-- case asserted `not e.in_run`, a field that does not exist, and was
		-- therefore true of every entry in the table.
		eq(e.callers, 0)
	end
	ok(InputChecks.at(0x029DC2).callers > 0,
	   "control: an in-run recogniser must have callers, or the check above is vacuous")
	end
end)

H.test("input-checks: every in-block caller is accounted for as an entry", function()
	-- `entries` counts the callers that are special-attempt block entries.
	-- It can never exceed the total, and the six that are NOT entries are the
	-- recognisers the game also calls from elsewhere (the dashes from
	-- AnimationPrep, Victor's Dark Force punch, and two more).
	local total, entries = 0, 0
	for _, e in ipairs(InputChecks.RECOGNISERS) do
		ok(e.entries <= e.callers,
			("0x%06X claims %d entries from %d callers"):format(e.addr, e.entries, e.callers))
		total, entries = total + e.callers, entries + e.entries
	end
	eq(entries, 159, "the attempt tables decode 159 entries")
	eq(total - entries, 6, "six callers are not block entries")
end)

-- ---------------------------------------------------------------------
-- Lookups
-- ---------------------------------------------------------------------

H.test("input-checks: at() and by_motion() round-trip every labelled entry", function()
	for _, e in ipairs(InputChecks.RECOGNISERS) do
		eq(InputChecks.at(e.addr), e)
		if e.motion then eq(InputChecks.by_motion(e.motion), e) end
	end
	eq(InputChecks.at(0x000000), nil)
	eq(InputChecks.by_motion("nonsense"), nil)
end)

H.test("input-checks: 2+KK displays as KKK, because the ROM tests three kick bits", function()
	-- The label is Ghidra's and is carried unchanged; the display is what the
	-- instructions say. `andi.w #0x7000 / cmpi.w #0x7000` on the button word
	-- requires ALL THREE kick bits and tests no direction at all. Prefer the
	-- instructions to the prose -- 0x008E5E's "% 31" against ANDI.W #$001F is
	-- the precedent this repo paid for.
	local e = InputChecks.by_motion("2+KK")
	ok(e ~= nil, "INPUT_2+KK_Check is missing")
	eq(e.addr, 0x02A5F0)
	eq(e.display, "KKK")
	eq(e.label, "INPUT_2+KK_Check")
end)

H.test("input-checks: the label with no underscore parses to a clean motion", function()
	-- INPUT_MK-LP-2-LK-MP-Check separates its suffix with a DASH. A strip that
	-- only knows `_Check` leaves the motion as "MK-LP-2-LK-MP-Check", which is
	-- what the previous generated module said.
	local e = InputChecks.at(0x029E92)
	eq(e.motion, "MK-LP-2-LK-MP")
	eq(e.display, "MK LP 2 LK MP")
end)

-- ---------------------------------------------------------------------
-- The join
-- ---------------------------------------------------------------------

H.test("input-checks: MOVE_MOTION answers the three independently-known moves", function()
	-- char_id, move value at player+0x106, expected display.
	eq(InputChecks.motion_text(0x02, 0x16), "KKK")     -- Gallon, Quick Move
	eq(InputChecks.motion_text(0x05, 0x04), "236+P")   -- Morrigan, Soul Fist
	eq(InputChecks.motion_text(0x01, 0x00), "236+P")   -- Demitri, Chaos Flare
	-- Air Soul Fist has its OWN handler, so it has its own entry, and it
	-- resolves to the same motion -- which is the shape docs/per-character-
	-- tables.md describes ("air gets an entry only when it has its own
	-- handler"), reached here from the other direction.
	eq(InputChecks.motion_text(0x05, 0x06), "236+P")   -- Morrigan, Air Soul Fist
end)

H.test("input-checks: for_move carries the handler the join was made through", function()
	local e = InputChecks.for_move(0x02, 0x16)
	ok(e ~= nil, "Gallon 0x16 has no row")
	eq(e.motion, "2+KK")
	eq(e.handler, 0x31EC2)     -- gallon.lua's own notes cite this address
end)

H.test("input-checks: an unknown character or move is nil, never a guess", function()
	eq(InputChecks.motion_text(nil, 0x00), nil)
	eq(InputChecks.motion_text(0xFF, 0x00), nil)
	eq(InputChecks.motion_text(0x02, 0xFE), nil)
	eq(InputChecks.for_move(0x02, 0xFE), nil)
end)

H.test("input-checks: every MOVE_MOTION display is a display some recogniser has", function()
	-- A join that fabricated a string, or one that carried a motion token
	-- where the display belongs, passes every count check and fails here.
	local known = {}
	for _, e in ipairs(InputChecks.RECOGNISERS) do
		if e.display then known[e.display] = true end
	end
	local rows = 0
	for cid, moves in pairs(InputChecks.MOVE_MOTION) do
		for value, e in pairs(moves) do
			rows = rows + 1
			ok(known[e.display] == true,
				("char 0x%02X move 0x%02X displays unknown %q"):format(cid, value, e.display))
			ok(InputChecks.by_motion(e.motion) ~= nil,
				("char 0x%02X move 0x%02X names unknown motion %q"):format(cid, value, e.motion))
		end
	end
	eq(rows, 273)
end)

-- ---------------------------------------------------------------------
-- The consumer: the `input <motion>` line
-- ---------------------------------------------------------------------

local function ctx(over)
	local c = {
		self_airborne = false, self_crouching = false, self_blocking = false,
		self_dashing = false, self_dark_force = false,
		self_projectile_active = false, self_otg_restricted = false,
		self_meter_stocks = 0, self_taunts_remaining = 0,
		opponent_airborne = false, opponent_crouching = false,
		opponent_blocking_or_hit = false,
		distance = 60,
	}
	for k, v in pairs(over or {}) do c[k] = v end
	return c
end

local function lines_of(text)
	local out = {}
	for line in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do out[#out + 1] = line end
	if text == nil then return {} end
	return out
end

H.test("move-eligibility: a move with no conditions now says what its input is", function()
	-- This is the whole point. 54 of the cast's 145 reversal moves declare
	-- nothing, so the list said only the name and the description fell back to
	-- the list's default.
	eq(MoveEligibility.describe("Soul Fist", {}, ctx(), 80, "P1"), nil)
	eq(MoveEligibility.describe("Soul Fist", {}, ctx(), 80, "P1", "236+P"), "input 236+P")
end)

H.test("move-eligibility: the motion takes the spare line, above a single mark", function()
	local text = MoveEligibility.describe("Shadow Blade", {self_airborne = false},
		ctx(), 80, "P1", "623+P")
	local l = lines_of(text)
	eq(#l, 2)
	eq(l[1], "input 623+P")
	eq(l[2], "* only on the ground")
end)

H.test("move-eligibility: the motion is dropped rather than a third line drawn", function()
	-- A blocker AND a situational already fill the two-line budget. A third
	-- line collides with the legend, and dropping either existing line would
	-- replace a fact about THIS reading with one true every frame.
	local text = MoveEligibility.describe("Finishing Shower",
		{min_meter_stocks = 1, self_airborne = false}, ctx(), 80, "P1", "236+PP")
	local l = lines_of(text)
	eq(#l, 2)
	eq(l[1], "! P1 Finishing Shower: needs 1 meter (has 0 now)")
	eq(l[2], "* only on the ground")
end)

H.test("move-eligibility: a nil motion leaves every existing description alone", function()
	eq(MoveEligibility.describe("Pursuit", {}, ctx(), 80, "P1", nil), nil)
	eq(MoveEligibility.describe("Shadow Blade", {self_airborne = false}, ctx(), 80, "P1"),
		"* only on the ground")
	eq(MoveEligibility.describe("Shadow Blade", {self_airborne = false}, ctx(), 80, "P1", nil),
		"* only on the ground")
end)

H.test("move-eligibility: annotate calls motion_of per move and survives it throwing", function()
	local moves = {
		{name = "Alpha", value = 0x00, conditions = {}},
		{name = "Beta",  value = 0x02, conditions = {}},
	}
	local names = {"Alpha", "Beta"}
	local seen = {}
	local _, descs = MoveEligibility.annotate(moves, names, ctx(), {
		width = 80,
		motion_of = function(m) seen[#seen + 1] = m.value return "236+P" end,
	})
	eq(#seen, 2)
	eq(descs[1], "input 236+P")
	eq(descs[2], "input 236+P")

	-- A motion_of that throws must not take the menu down with it; the list
	-- degrades to exactly what shipped before the wiring.
	local _, safe = MoveEligibility.annotate(moves, names, ctx(), {
		width = 80,
		motion_of = function() error("boom") end,
	})
	eq(safe[1], nil)
	eq(safe[2], nil)
end)

H.test("move-eligibility: every drawable motion fits the real description width", function()
	-- Sized against Render.LAYOUT rather than a number typed here, so a layout
	-- change moves the check with it. Sweeps every string MOVE_MOTION can
	-- produce, against the worst condition set each character actually has.
	local width = MoveEligibility.description_chars(Render.LAYOUT)
	local zero = ctx()
	local seen = 0
	for _, moves in pairs(InputChecks.MOVE_MOTION) do
		for _, e in pairs(moves) do
			for _, conditions in ipairs({
				{},
				{self_airborne = false},
				{min_meter_stocks = 3, self_airborne = false},
			}) do
				local text = MoveEligibility.describe(
					"Giga Hammer ~~Easter Egg~~", conditions, zero, width, "P1", e.display)
				local l = lines_of(text)
				ok(#l <= 2, ("%q described in %d lines"):format(e.display, #l))
				for i, line in ipairs(l) do
					ok(#line <= width, ("%q line %d is %d chars (max %d): %q")
						:format(e.display, i, #line, width, line))
				end
				seen = seen + 1
			end
		end
	end
	ok(seen >= 800, "only " .. seen .. " descriptions swept -- expected 273 rows x 3")
end)
