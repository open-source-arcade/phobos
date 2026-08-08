--[[
  Spec for scripts/state/hud-elements.lua -- the per-element HUD map and the
  arithmetic that parks one entry off-screen.

  WHAT THIS IS DEFENDING. The module's whole job is to say "these eight byte
  ranges are these eight parts of the life-bar strip". Every way that can be
  wrong is silent on a running rig: an off-by-one in ELEMENTS hides a
  neighbour, a wrong bias leaves the "hidden" entry visible at a different
  height, and a missing guard writes into a list the game has not built yet.
  None of those errors, and this is the point, LOOKS like an error -- they
  look like a toggle that does slightly the wrong thing.

  RUN IT
    lua scripts/tests/run.lua          # 100% must pass

  THE PERTURBATIONS THAT WERE CONFIRMED TO FAIL, 2026-08-08. Each was made in
  the module, `lua scripts/tests/run.lua` was run, the named tests went red
  with the text quoted, and the change was undone. Baseline 1415 passed / 0
  failed:

    1. ELEMENTS p1_gauge offset 0x60 -> 0x58 (one entry early) -> 4 FAIL
         "no two elements claim the same entry"
             p2_outer and p1_gauge both claim 0xFF5DF6
         "the bar and the drawings around it are different bytes"
             the two gauges are adjacent and equal-sized: expected 72, got 80
         "hiding writes only the Y word, never the tile"
         "hiding the P1 bar leaves the P1 surround alone"
             write 1 lands in p2_outer: expected nil, got p2_outer
       -- which is the request itself failing, and is why that test exists.
    2. HIDE_SHIFT 0x200 -> 0x1FF -> 1 FAIL
         "a hidden entry lands as far away as the space allows"
             the antipode, exactly: expected 1024, got 1022
       -- that assertion is what says no other shift can do better, and it
       fires before the sweep does.
    3. plan(): ignore `saved` and always read the LIVE Y -> 1 FAIL
         "hiding is idempotent, so a persistent entry stays hidden"
             frame 2 asks for the same place, not another 0x200 along:
             expected 504, got 1016
       -- this is the one that only bites on frame TWO, and only on the
       twelve entries the game does not rebuild. It would read as the name
       plate flickering back on.
    4. plan(): drop the `entries < need` guard -> 2 FAIL
         "a half-built list is refused"   12 < 30: expected false, got true
    5. plan(): read LIST_COUNT without the `+ 1` -> 5 FAIL
         "the count is read as a dbra counter, not as a count"
             30 entries is enough: expected true, got false
       -- a correct list rejected as short, i.e. every toggle silently dead.
]]

local H = require("harness")
local A = H.assert

local MODULE = "scripts.state.hud-elements"

local function pure()
	package.loaded[MODULE] = nil
	local mod = require(MODULE)
	package.loaded[MODULE] = nil
	return mod
end

-- A fake machine: a sparse word/long store plus the six HUD slots. Built to
-- be WRONG by default -- no slot points at the list -- so a test that wants a
-- healthy HUD has to say so, and a guard that stopped working shows up as a
-- pass in the wrong place rather than being masked by a convenient fixture.
local function machine(opts)
	opts = opts or {}
	local M = require(MODULE)
	local words, longs = {}, {}
	local m = { words = words, longs = longs }

	if opts.hud_slot then
		longs[opts.hud_slot + M.OBJ_PROGRAM] = M.LIST_BASE
		words[opts.hud_slot + M.OBJ_Y] = opts.obj_y or 0
		words[opts.hud_slot + M.OBJ_X] = opts.obj_x or 0
	end
	words[M.LIST_OPCODE] = opts.opcode or M.PROGRAM_OPCODE
	if opts.entries then words[M.LIST_COUNT] = opts.entries - 1 end

	m.read16 = function(a) return words[a] or 0 end
	m.read32 = function(a) return longs[a] or 0 end
	return m
end

-- ---------------------------------------------------------------------
-- The layout, against the game's own counter
-- ---------------------------------------------------------------------

H.test("hud-elements: the model's entry count matches the game's own counter", function()
	local M = pure()
	-- [ROM] 0x089370 sets 0xFF5D96 := 0x0B and each of the two 0x0893FA
	-- calls adds 9, so the counter reads 0x1D and the list is 30 entries.
	-- This is the check that the decomposition is real rather than a sum
	-- that happened to match: it is derived from the offsets, not typed.
	A.eq(M.modelled_entries(), 30, "12 name/frame entries + 9 + 9")
	A.eq(M.modelled_entries() - 1, 0x1D, "what 0xFF5D96 holds in a built list")
end)

H.test("hud-elements: no two elements claim the same entry", function()
	local M = pure()
	local owner = {}
	for i = 1, #M.ELEMENTS do
		local e = M.ELEMENTS[i]
		for n = 0, e.entries - 1 do
			local a = M.entry_word_address(e, n, M.WORD_YOFF)
			A.ok(owner[a] == nil,
				("%s and %s both claim 0x%X"):format(tostring(owner[a]), e.kind, a))
			owner[a] = e.kind
		end
	end
	-- ...and they leave no hole either, which is the other half: a gap would
	-- mean an element the ROM emits and this table does not know about.
	local seen = 0
	for _ in pairs(owner) do seen = seen + 1 end
	A.eq(seen, 30, "every modelled entry is claimed exactly once")
end)

H.test("hud-elements: the bar and the drawings around it are different bytes", function()
	local M = pure()
	-- The whole request, as an assertion. If these ever overlap, "hide the
	-- life bar" silently takes the surround with it.
	local gauge = M.element("p1_gauge")
	local frame = M.element("p1_frame")
	local name  = M.element("p1_name")
	A.ok(gauge.offset > frame.offset + frame.entries * M.ENTRY_BYTES,
		"the P1 gauge starts after the P1 surround ends")
	A.eq(name.entries, 1, "a name plate is one sprite entry")
	A.eq(gauge.entries, 9, "a life gauge is nine, from 0x0893FA's nine words")
	A.eq(M.element("p2_gauge").offset - gauge.offset, 9 * M.ENTRY_BYTES,
		"the two gauges are adjacent and equal-sized")
end)

-- ---------------------------------------------------------------------
-- The hide arithmetic
-- ---------------------------------------------------------------------

H.test("hud-elements: screen_y is the ROM's expression, not a paraphrase", function()
	local M = pure()
	-- [ROM] 0x01BB1E..: (Yoff + 0x100 - objY) & 0x3FF.
	A.eq(M.screen_y(0xFFF7, 0), (0xFFF7 + 0x100) % 0x400, "the -9 the gauge uses")
	A.eq(M.screen_y(0, 0), 0x100, "the bias alone")
	A.eq(M.screen_y(0, 0x100), 0, "objY cancels the bias")
	A.eq(M.screen_x(0, 0), 0x40, "and X biases by 0x40, not 0x100")
end)

H.test("hud-elements: a hidden entry lands as far away as the space allows", function()
	local M = pure()
	-- The sweep is the test, over BOTH the natural Y and the object Y. A
	-- single sample passes several wrong rules, and the ones that matter --
	-- a shift that wraps back, or one that depends on obj_y -- only show at
	-- particular values.
	local checked = 0
	for natural = 0, 0xFFFF, 7 do
		for obj_y = 0, 0x3FF, 137 do
			local sy  = M.screen_y(natural, obj_y)
			local shy = M.screen_y(M.hidden_yoff(natural), obj_y)
			A.eq(M.circular_gap(sy, shy), M.HIDE_SHIFT,
				("natural 0x%04X obj_y 0x%03X moved the wrong distance")
				:format(natural, obj_y))
			checked = checked + 1
		end
	end
	A.ok(checked > 20000, "the sweep actually ran (" .. checked .. " points)")
	-- 0x200 is the MAXIMUM separation two points can have in a 0x400 space,
	-- so no other shift does better -- and the strip the HUD occupies is
	-- narrower than that, which is what makes leaving it guaranteed.
	A.eq(M.HIDE_SHIFT * 2, M.POS_MASK + 1, "the antipode, exactly")
	A.ok(M.STRIP_SPAN < M.HIDE_SHIFT, "the HUD strip is narrower than the shift")
end)

H.test("hud-elements: hiding is idempotent, so a persistent entry stays hidden", function()
	local M = pure()
	-- The twelve name-plate and surround entries are NOT rebuilt between
	-- frames (0x089370 early-outs), so a rule that shifted whatever it found
	-- would move them another 0x200 on frame 2 and bring them straight back
	-- into view. hidden_yoff takes the NATURAL value, and plan() takes the
	-- snapshot, so frame 2 computes the same answer as frame 1.
	local m = machine({ hud_slot = 0xFFF200, entries = 30 })
	m.words[M.ENTRY_BASE + 0x00 + M.WORD_YOFF] = 0xFFF8   -- the real name plate Y
	local first = M.plan(m.read16, m.read32, { p1_name = true })
	A.eq(#first.writes, 1, "one entry")

	-- Frame 1's write lands, and the snapshot remembers what was there.
	local saved = { p1_name = M.snapshot_element(m.read16, M.element("p1_name")) }
	m.words[first.writes[1].address] = first.writes[1].value

	local second = M.plan(m.read16, m.read32, { p1_name = true }, saved)
	A.eq(second.writes[1].value, first.writes[1].value,
		"frame 2 asks for the same place, not another 0x200 along")
	-- ...and without the snapshot it would NOT, which is why plan takes one.
	local naive = M.plan(m.read16, m.read32, { p1_name = true })
	A.ok(naive.writes[1].value ~= first.writes[1].value,
		"and this is the drift the snapshot exists to stop")
end)

H.test("hud-elements: hiding writes only the Y word, never the tile", function()
	local M = pure()
	local e = M.element("p1_gauge")
	local addrs = M.y_addresses(e)
	A.eq(#addrs, 9, "one address per entry")
	for i = 1, #addrs do
		-- Every address is congruent to WORD_YOFF within its entry: a write
		-- landing on WORD_TILE would blank a sprite irrecoverably, and the
		-- game only rewrites the gauge, not the plates.
		A.eq((addrs[i] - M.ENTRY_BASE - e.offset) % M.ENTRY_BYTES, M.WORD_YOFF,
			"address " .. i .. " is the Y word of its entry")
	end
	A.eq(addrs[1], M.ENTRY_BASE + 0x60 + M.WORD_YOFF, "the first P1 gauge Y word")
end)

-- ---------------------------------------------------------------------
-- The guards
-- ---------------------------------------------------------------------

H.test("hud-elements: the HUD object is found by signature, not by slot", function()
	local M = pure()
	-- Any of the six slots, and the answer must be that slot -- because
	-- which one it is is [OPEN] and a hardcoded index would be a guess.
	for i = 0, M.SLOT_COUNT - 1 do
		local slot = M.SLOT_BASE + i * M.SLOT_STRIDE
		local m = machine({ hud_slot = slot, entries = 30 })
		A.eq(M.locate(m.read32), slot, "slot " .. i)
	end
	local none = machine({ entries = 30 })
	A.eq(M.locate(none.read32), nil, "no slot pointing at the list is not a slot")
end)

H.test("hud-elements: no HUD object means no writes and a reason", function()
	local M = pure()
	local m = machine({ entries = 30 })
	local p = M.plan(m.read16, m.read32, { p1_gauge = true })
	A.eq(p.ok, false, "refused")
	A.eq(#p.writes, 0, "and wrote nothing")
	A.ok(p.reason ~= nil and p.reason ~= "", "with a reason a probe can print")
end)

H.test("hud-elements: an unbuilt list header is refused", function()
	local M = pure()
	local m = machine({ hud_slot = 0xFFF200, entries = 30, opcode = 0 })
	local p = M.plan(m.read16, m.read32, { p1_gauge = true })
	A.eq(p.ok, false, "opcode 0 is not the HUD program")
	A.eq(#p.writes, 0, "and nothing was written into it")
end)

H.test("hud-elements: a half-built list is refused", function()
	local M = pure()
	-- 12 entries: 0x089370 has run, neither 0x0893FA has. A write aimed at
	-- the gauge would land past the end of what the interpreter reads.
	local m = machine({ hud_slot = 0xFFF200, entries = 12 })
	local p = M.plan(m.read16, m.read32, { p1_gauge = true })
	A.eq(p.ok, false, "12 < 30")
	A.eq(p.entries_seen, 12, "and it says what it saw")
	A.eq(#p.writes, 0, "no write past the end of the list")
end)

H.test("hud-elements: the count is read as a dbra counter, not as a count", function()
	local M = pure()
	-- [ROM] 0xFF5D96 holds n-1 because 0x01BB44 is a dbra. Reading it as n
	-- rejects a perfectly good list -- and reading n-1 as n on a SHORT list
	-- accepts one it should not, so both directions are here.
	local good = machine({ hud_slot = 0xFFF200, entries = 30 })
	A.eq(M.plan(good.read16, good.read32, {}).ok, true, "30 entries is enough")
	A.eq(M.plan(good.read16, good.read32, {}).entries_seen, 30, "counter 29 is 30 entries")
	local short = machine({ hud_slot = 0xFFF200, entries = 29 })
	A.eq(M.plan(short.read16, short.read32, {}).ok, false, "29 is one short")
end)

-- ---------------------------------------------------------------------
-- The plan
-- ---------------------------------------------------------------------

H.test("hud-elements: hiding the P1 bar leaves the P1 surround alone", function()
	local M = pure()
	local m = machine({ hud_slot = 0xFFF200, entries = 30, obj_y = 0x20 })
	local p = M.plan(m.read16, m.read32, { p1_gauge = true })
	A.eq(p.ok, true, "planned")
	A.eq(#p.writes, 9, "nine entries, one word each")

	-- Not one of them is inside any other element. This is the assertion
	-- the user's request reduces to.
	local forbidden = {}
	for i = 1, #M.ELEMENTS do
		local e = M.ELEMENTS[i]
		if e.kind ~= "p1_gauge" then
			local a = M.y_addresses(e)
			for j = 1, #a do forbidden[a[j]] = e.kind end
		end
	end
	for i = 1, #p.writes do
		A.eq(forbidden[p.writes[i].address], nil,
			("write %d lands in %s"):format(i, tostring(forbidden[p.writes[i].address])))
		local nat = M.screen_y(0, 0x20)
		A.eq(M.circular_gap(M.screen_y(p.writes[i].value, 0x20), nat), M.HIDE_SHIFT,
			"parked at the antipode of where it was")
	end
end)

H.test("hud-elements: wanting nothing plans nothing but still reports healthy", function()
	local M = pure()
	local m = machine({ hud_slot = 0xFFF200, entries = 30 })
	local p = M.plan(m.read16, m.read32, {})
	A.eq(p.ok, true, "the HUD is there")
	A.eq(#p.writes, 0, "and we asked for nothing")
	-- ok and #writes carry DIFFERENT information, and a caller keying on
	-- #writes alone cannot tell "nothing hidden" from "the HUD is missing".
	local gone = machine({ entries = 30 })
	A.eq(M.plan(gone.read16, gone.read32, {}).ok, false, "the other zero-write case")
end)

H.test("hud-elements: the plan is in menu order, so two runs agree", function()
	local M = pure()
	local m = machine({ hud_slot = 0xFFF200, entries = 30 })
	local want = { p2_gauge = true, p1_name = true, p1_gauge = true }
	local a, b = M.plan(m.read16, m.read32, want), M.plan(m.read16, m.read32, want)
	A.eq(#a.writes, 1 + 9 + 9, "one name plate and both gauges")
	for i = 1, #a.writes do
		A.eq(a.writes[i].address, b.writes[i].address, "run 2 differs at " .. i)
	end
	-- ELEMENTS order: p1_name comes before either gauge.
	A.eq(a.writes[1].address, M.ENTRY_BASE + 0x00 + M.WORD_YOFF, "name plate first")
end)

H.test("hud-elements: every element carries a label and a note", function()
	local M = pure()
	for i = 1, #M.ELEMENTS do
		local e = M.ELEMENTS[i]
		A.ok(type(e.label) == "string" and e.label ~= "", e.kind .. " has a label")
		A.ok(type(e.note) == "string" and e.note ~= "", e.kind .. " has a note")
		A.eq(M.element(e.kind), e, "element() finds " .. e.kind)
	end
	A.eq(M.element("nope"), nil, "and refuses one that does not exist")
	-- The four unphotographed rows must SAY they are unphotographed. A menu
	-- label that names a picture nobody has seen is the failure this guards.
	for _, kind in ipairs({ "p1_frame", "p2_frame", "p1_outer", "p2_outer" }) do
		A.ok(M.element(kind).note:find("[OPEN]", 1, true) ~= nil,
			kind .. " must carry its [OPEN] until it is photographed")
	end
end)

H.test("hud-elements: a hide round-trips through the snapshot", function()
	local M = pure()
	local e = M.element("p1_name")
	-- The name plate is the case that matters: 0x089370 early-outs unless a
	-- CHAR_ID changed, so nothing rebuilds this entry and going quiet would
	-- strand it off-screen with the menu saying it is visible.
	local ram = { [M.y_addresses(e)[1]] = 0xFFF8 }
	local saved = M.snapshot_element(function(a) return ram[a] or 0 end, e)
	A.same(saved, { 0xFFF8 }, "the Y word the game wrote")

	local w = M.restore_writes(e, saved)
	A.eq(#w, 1, "one write back")
	A.eq(w[1].address, M.y_addresses(e)[1], "to the address it came from")
	A.eq(w[1].value, 0xFFF8, "with the value it had, not a recomputed one")
	A.eq(w[1].value, 0xFFF8, "so the round trip is the identity")
end)

H.test("hud-elements: a snapshot of the wrong length is refused whole", function()
	local M = pure()
	local e = M.element("p1_gauge")
	-- A partial restore leaves some entries parked and reads, from the menu,
	-- exactly like a working one -- so it must be no restore at all.
	A.eq(M.restore_writes(e, { 1, 2, 3 }), nil, "3 values for 9 entries")
	A.eq(M.restore_writes(e, nil), nil, "no snapshot at all")
	A.eq(#M.restore_writes(e, { 0,0,0,0,0,0,0,0,0 }), 9, "and a right one works")
end)

H.test("hud-elements: the hook sites are the two build paths, not one", function()
	local M = pure()
	-- [ROM] case_1 exits at 0x089310 and case_4 at 0x0892AE. Hooking only
	-- the first leaves the round-start build unhidden, which looks like a
	-- flicker rather than like a missing hook.
	A.eq(#M.HOOK_SITES, 2, "both build paths")
	A.eq(M.HOOK_SITES[1], 0x089310, "case_1, after the second gauge emitter")
	A.eq(M.HOOK_SITES[2], 0x0892AE, "case_4, the round-start path")
end)

-- ---------------------------------------------------------------------
-- The menu rows -- scripts/trainers/vsav-hud-elements.lua
-- ---------------------------------------------------------------------

local TRAINER = "scripts.trainers.vsav-hud-elements"
local function trainer()
	package.loaded[TRAINER] = nil
	local mod = require(TRAINER)
	package.loaded[TRAINER] = nil
	return mod
end

H.test("hud-elements: one menu row per element, in element order", function()
	local M, T = pure(), trainer()
	A.eq(#T.MENU_ITEMS, #M.ELEMENTS, "a row for every element and no more")
	for i = 1, #M.ELEMENTS do
		A.eq(T.MENU_ITEMS[i].kind, M.ELEMENTS[i].kind, "row " .. i)
		A.eq(T.MENU_ITEMS[i].option, "hud_hide_" .. M.ELEMENTS[i].kind, "key " .. i)
		-- The description has to carry the element's own note, because that
		-- is where the [OPEN] on the four unphotographed rows lives. A row
		-- that claims to hide a named picture nobody has seen is the failure.
		A.ok(T.menu_description(nil, T.MENU_ITEMS[i]):find(M.ELEMENTS[i].note, 1, true) ~= nil,
			M.ELEMENTS[i].kind .. "'s description carries its note")
	end
end)

H.test("hud-elements: a choice the menu cannot produce is refused", function()
	local T = trainer()
	A.eq(next(T.wanted(nil)), nil, "no options table at all")
	A.eq(next(T.wanted({})), nil, "an empty one")
	A.eq(T.wanted({ hud_hide_p1_gauge = 1 }).p1_gauge, nil, "Game Default hides nothing")
	A.eq(T.wanted({ hud_hide_p1_gauge = 2 }).p1_gauge, true, "Hidden hides it")
	-- A stale or hand-edited training_settings.json must not arm anything
	-- the two-choice list could never produce.
	A.eq(T.wanted({ hud_hide_p1_gauge = 3 }).p1_gauge, nil, "out of range")
	A.eq(T.wanted({ hud_hide_p1_gauge = 1.5 }).p1_gauge, nil, "not an integer")
	A.eq(T.wanted({ hud_hide_p1_gauge = "2" }).p1_gauge, nil, "not a number")
end)

H.test("hud-elements: Show Everything puts every HUD row back", function()
	local T = trainer()
	local opts = {}
	for i = 1, #T.MENU_ITEMS do opts[T.MENU_ITEMS[i].option] = T.CHOICE_HIDDEN end
	A.eq(T.reset_options(opts), #T.MENU_ITEMS, "it changed every row")
	A.eq(next(T.wanted(opts)), nil, "and nothing is hidden afterwards")
	-- ...and says so when there was nothing to do, so a caller can skip the
	-- settings write rather than rewriting training_settings.json every frame.
	A.eq(T.reset_options(opts), 0, "a second press changes nothing")
	A.eq(T.reset_options(nil), 0, "and no options table is not a crash")
end)

H.test("hud-elements: no HUD row overflows the second menu column", function()
	-- Every one of these lands in column 2: the Video category's first
	-- fourteen rows are VideoLayers', and render.lua sends the 12th VISIBLE
	-- entry onward across. Past the screen edge nothing is drawn at all,
	-- which is worse than an overlap -- so the budget is the hard clip.
	local T = trainer()
	local VideoLayers = require 'scripts.trainers.vsav-video-layers'
	local Render = require 'scripts.ui.menu.render'
	local L = Render.LAYOUT
	local CHROME, VALUE = #"<  :  >", #"Game Default"
	local CLIP_2 = (L.SCREEN_W - (L.BOX_LEFT + L.ENTRY_X_INSET + L.COLUMN_2_DX)) / L.CHAR_W

	A.ok(#VideoLayers.MENU_ITEMS >= 12,
		"these rows really do start in column 2 (" .. #VideoLayers.MENU_ITEMS
		.. " layer rows precede them)")
	for i = 1, #T.MENU_ITEMS do
		local w = #T.menu_label(nil, T.MENU_ITEMS[i]) + CHROME + VALUE
		A.eq(w <= CLIP_2, true,
			("%s is %d chars against a %d-char column-2 budget")
			:format(T.MENU_ITEMS[i].option, w, CLIP_2))
	end
	-- And the whole category still fits vertically: render.lua draws column-2
	-- rows at (BOX_TOP + 23 - 110) + 10 * draw_index, and BOX_BOTTOM is the
	-- floor. +1 for the Show Everything button.
	local rows = #VideoLayers.MENU_ITEMS + #T.MENU_ITEMS + 1
	local last_y = (L.BOX_TOP + 23 - 110) + 10 * (rows - 1)
	A.eq(last_y <= L.BOX_BOTTOM, true,
		("the %d-row Video category ends at y=%d, floor %d")
		:format(rows, last_y, L.BOX_BOTTOM))
end)
