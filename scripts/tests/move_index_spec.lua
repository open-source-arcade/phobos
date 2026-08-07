--[[
  Guards scripts/state/move-index.lua -- the join that makes
  character -> move -> {breakpoint, animation, input motion} one query instead
  of four datasets and a human.

      lua scripts/tests/run.lua

  Register with:  add "move_index_spec" to the `specs` list in
                  scripts/tests/run.lua

  A pass is the whole suite at 0 failed. What a WRONG result looks like here,
  group by group, because "N passed" is not an expectation:

    * THE THREE WORKFLOW QUERIES are the reason the join exists and each has
      its own group below:
        "what moves does Anakaris have, and what fires when he does one"
        "the user clicked animation index N on character C -- what move is that"
        "if Anakaris does move M, then ..."
      A failure in one of those is the join no longer answering the question
      it was built for.

    * STRENGTH IS NEVER A KEY. [ROM] L/M/H and ES share one handler --
      CHAR_SPCL_StrengthAllocation (0x02904A / 0x029062) resolves strength
      INSIDE it -- so "Chaos Flare, heavy" is not a thing the game has. The
      checks below assert that no move row carries a strength, and that the
      four LP/MP/HP/ES Chaos Flare blocks all hang off ONE move under ONE
      handler. If a `strength` field ever appears on a move, the schema has
      drifted back to the shape the ROM contradicts.

    * CONFIDENCE CANNOT BE SKIPPED. 5 of 141 joined moves rest on a
      breakpoint that has been watched firing (breakpoint-verified.json);
      the other 136 are inferred from a Ghidra label. `trigger()` must refuse
      an unverified address unless the caller writes down that it accepts one.
      A test here failing means it stopped refusing -- which is silent in
      production, because a wrong trigger address fires on the wrong thing
      and reports nothing.

    * THE JOIN IS A REFERENCE, NOT A COPY. Every field except the bridges is
      resolved at load time from the module that owns it. The checks that
      compare MoveIndex against InputChecks / Breakpoints / char-moves
      directly are what catches a future edit that starts caching values --
      a hand-written char_id table shipped here once with Demitri and
      Morrigan inverted.

    * DENOMINATORS. meta carries them and they are asserted against a live
      recount, so a join that silently covers a subset cannot read as
      complete. If one of these numbers moves, a SOURCE moved: rerun
      `python3 tools/move_index.py --check`, which re-derives all of them.

  Nothing here touches the emulator. MoveIndex, InputChecks, Breakpoints and
  the anim tables are pure data plus pure lookups, so `memory` is never
  stubbed and no other spec's stub is disturbed.
]]

local H = require("harness")
local eq, ok, same = H.assert.eq, H.assert.ok, H.assert.same

local MoveIndex = require("scripts.state.move-index")
local InputChecks = require("scripts.state.input-checks")
local Breakpoints = require("scripts.core.breakpoints")
local AttacksIndex = require("scripts.state.anim-attacks")

-- Anakaris is the user's own worked example ("if Anakaris does this move then
-- do this"), and he is also the character CLAUDE.md names as the one whose
-- mechanics differ from the shared rule -- so a join that only works on
-- Demitri fails visibly here rather than quietly.
local AN, DE, MO = 0x06, 0x01, 0x05

-- ---------------------------------------------------------------------
-- Query 1: what moves does <character> have, and what fires when he does one
-- ---------------------------------------------------------------------

H.test("moves: Anakaris resolves by prefix, by char_id and by his mirror id", function()
	local by_prefix = MoveIndex.moves("AN")
	local by_id = MoveIndex.moves(AN)
	local by_mirror = MoveIndex.moves(0x16)      -- 0x16 mirrors 0x06
	eq(#by_prefix, #by_id)
	eq(#by_mirror, #by_id)
	ok(#by_id >= 10, "Anakaris should have a double-figure move list, got " .. #by_id)
	for i, m in ipairs(by_id) do
		eq(m.value, by_prefix[i].value)
		eq(m.handler, by_mirror[i].handler)
	end
end)

H.test("moves: every row carries a name, a motion and a handler", function()
	local n = 0
	for _, c in ipairs(MoveIndex.characters()) do
		for _, m in ipairs(MoveIndex.moves(c.char_id)) do
			n = n + 1
			ok(type(m.name) == "string" and #m.name > 0,
				("%s 0x%02X has no name"):format(c.prefix, m.value))
			ok(type(m.display) == "string" and #m.display > 0,
				("%s %s has no motion"):format(c.prefix, m.name))
			ok(type(m.handler) == "number" and m.handler > 0,
				("%s %s has no handler"):format(c.prefix, m.name))
		end
	end
	eq(n, MoveIndex.meta.rows, "recount disagrees with meta.rows")
end)

H.test("moves: Anakaris' Coffin is 22+P/K at the handler the catalogue names", function()
	local m = MoveIndex.move("AN", 0x00)
	eq(m.name, "Coffin")
	eq(m.display, "22+P/K")
	eq(m.handler, 0x03B910)
	eq(m.breakpoint, "AN_SPCL_Coffin")
	eq(m.character, "Anakaris")
	eq(m.confidence, "unverified")
end)

H.test("moves: rows reference their sources rather than copying them", function()
	-- Not a tautology: it re-reads InputChecks and Breakpoints directly and
	-- compares. A future edit that caches a handler address into the
	-- generated table would keep passing every other check here and fail
	-- this one the moment the source moved.
	for _, c in ipairs(MoveIndex.characters()) do
		for _, m in ipairs(MoveIndex.moves(c.char_id)) do
			local ic = InputChecks.for_move(c.char_id, m.value)
			eq(m.handler, ic.handler)
			eq(m.motion, ic.motion)
			local bp = Breakpoints.at(m.handler)
			eq(m.breakpoint, bp and bp.name or nil)
		end
	end
end)

H.test("moves: no row keys on an _Attempt entry", function()
	-- [ROM] The _Attempt addresses sit in a straight-line recogniser block
	-- walked on every actionable tick (~2.55 hits/frame while idle), so they
	-- are not initiation events and 155 of the 585 catalogue rows can never
	-- be verified. Anchoring on one would make every trigger fire constantly.
	for _, c in ipairs(MoveIndex.characters()) do
		for _, m in ipairs(MoveIndex.moves(c.char_id)) do
			ok(m.kind ~= "attempt",
				("%s %s keys on an _Attempt entry"):format(c.prefix, m.name))
		end
	end
end)

-- ---------------------------------------------------------------------
-- Query 2: the user clicked animation index N on character C
-- ---------------------------------------------------------------------

H.test("animation: Demitri's Attacks index 30 is LP Ground Chaos Flare", function()
	local hit, why = MoveIndex.at_animation("DE", "attacks", 30)
	eq(why, nil)
	eq(hit.label, "LP_Chaos_Flare")
	eq(hit.strength, "LP")
	eq(hit.move.name, "Ground Chaos Flare")
	eq(hit.move.value, 0x00)
	eq(hit.move.display, "236+P")
	-- What would go into a macro is the MOTION, not the strength: the game
	-- has one Chaos Flare handler and the button chooses the version.
	eq(hit.move.handler, 0x030026)
end)

H.test("animation: the index really is the table's index, not an ordinal here", function()
	-- Reads the address straight out of anim-attacks.lua and checks the join
	-- lands on the same block. An off-by-one in either direction survives
	-- every other check in this file.
	local hit = MoveIndex.at_animation("DE", "attacks", 30)
	eq(hit.addr, AttacksIndex.BY_CHAR["DE"].addrs[31])
end)

H.test("animation: a named block no move claims says so, and does not guess", function()
	-- Index 0 of Demitri's Attacks table is a NORMAL (5LP). char-moves lists
	-- specials only, so no move can claim it -- and the honest answer is the
	-- label plus a reason, never a nearest-move guess.
	local hit, why = MoveIndex.at_animation("DE", "attacks", 0)
	ok(hit ~= nil, "index 0 should still resolve to a block")
	eq(hit.move, nil)
	ok(type(why) == "string" and #why > 0, "an unclaimed block must give a reason")
end)

H.test("animation: an out-of-range index and an unannotated character differ", function()
	local a, why_a = MoveIndex.at_animation("DE", "attacks", 100000)
	eq(a, nil)
	eq(why_a, "index out of range")

	-- Anakaris HAS an attacks table; what he lacks is annotations. So this
	-- resolves to an address and reports "nothing names it" -- a different
	-- answer from "no such index", and the difference is the whole point.
	local b, why_b = MoveIndex.at_animation("AN", "attacks", 0)
	ok(b ~= nil and b.addr ~= nil, "Anakaris' attacks table should resolve an address")
	eq(b.move, nil)
	eq(why_b, "no annotation names this block")

	local c, why_c = MoveIndex.at_animation("AN", "not-a-table", 0)
	eq(c, nil)
	ok(type(why_c) == "string", "an unknown table must give a reason")
end)

-- ---------------------------------------------------------------------
-- Strength is a parameter, never a key
-- ---------------------------------------------------------------------

H.test("strength: no MOVE row carries one, ever", function()
	for _, c in ipairs(MoveIndex.characters()) do
		for _, m in ipairs(MoveIndex.moves(c.char_id)) do
			eq(m.strength, nil,
				("%s %s carries a strength -- the ROM resolves that inside the handler")
					:format(c.prefix, m.name))
		end
	end
end)

H.test("strength: Chaos Flare's four strengths are ONE move under ONE handler", function()
	local m = MoveIndex.move("DE", 0x00)
	eq(m.name, "Ground Chaos Flare")
	local seen, handlers = {}, {}
	for _, b in ipairs(m.anim.blocks) do
		if b.strength then seen[b.strength] = (seen[b.strength] or 0) + 1 end
	end
	-- LP/MP/HP/ES each appear twice: once as the character's own animation in
	-- the Attacks table, once as the PROJECTILE's in the Projectile table.
	-- anim-names.lua gives both the same label, so the table is the only thing
	-- that tells them apart -- which is why `tbl` is carried.
	same({seen.LP, seen.MP, seen.HP, seen.ES}, {2, 2, 2, 2})
	for _, b in ipairs(m.anim.blocks) do
		handlers[b.tbl or "unindexed"] = true
	end
	ok(handlers["attacks"] and handlers["projectile"],
		"expected both the attack and the projectile animation")
	-- And all of it is one move id, one motion, one address to hook.
	eq(m.handler, 0x030026)
	eq(m.display, "236+P")
end)

H.test("strength: the picker can go strength -> block and back to one move", function()
	local m = MoveIndex.move("DE", 0x00)
	for _, b in ipairs(m.anim.blocks) do
		if b.tbl then
			local hit = MoveIndex.at_animation("DE", b.tbl, b.index)
			eq(hit.move.value, m.value)
			eq(hit.move.handler, m.handler)
			eq(hit.strength, b.strength)
		end
	end
end)

-- ---------------------------------------------------------------------
-- Query 3: "if Anakaris does move M, then ..." -- and the confidence gate
-- ---------------------------------------------------------------------

H.test("trigger: refuses an unverified address by default, with the reason", function()
	local addr, why, row = MoveIndex.trigger("AN", 0x00)
	eq(addr, nil)
	ok(type(why) == "string" and why:find("unverified", 1, true),
		"the refusal must name the confidence, got: " .. tostring(why))
	ok(row ~= nil and row.handler == 0x03B910,
		"the row must still come back so a caller can decide")
end)

H.test("trigger: arms an unverified address only when the caller says so", function()
	local addr, row = MoveIndex.trigger("AN", 0x00, {unverified = true})
	eq(addr, 0x03B910)
	eq(row.confidence, "unverified")
end)

H.test("trigger: a verified move needs no opt-in", function()
	-- DE_SPCL_ChaosFlare, verified live 2026-08-06 (breakpoint-verified.json):
	-- fired 3x in the 236+P leg, 0x in idle, 623+P and normal.
	local addr, row = MoveIndex.trigger("DE", 0x00)
	eq(addr, 0x030026)
	eq(row.confidence, "verified")
end)

H.test("trigger: an ambiguous result is not silently treated as unverified", function()
	-- MO_SoulFist_Air (0x039944) fired as often as the ground handler in a run
	-- that never jumped -- a fall-through, not an air Soul Fist. It must not
	-- be armable by opting into `unverified`.
	local m = MoveIndex.move("MO", 0x06)
	eq(m.handler, 0x039944)
	eq(m.confidence, "ambiguous")
	local addr = MoveIndex.trigger("MO", 0x06, {unverified = true})
	eq(addr, nil, "opting into `unverified` must not also accept `ambiguous`")
	eq(MoveIndex.trigger("MO", 0x06, {ambiguous = true}), 0x039944)
end)

H.test("trigger: every confidence a row can carry is one this join documents", function()
	local allowed = {verified = true, unverified = true, ambiguous = true,
	                 disproved = true, uncatalogued = true}
	local seen = {}
	for _, c in ipairs(MoveIndex.characters()) do
		for _, m in ipairs(MoveIndex.moves(c.char_id)) do
			ok(allowed[m.confidence],
				("%s %s has confidence %q"):format(c.prefix, m.name, tostring(m.confidence)))
			seen[m.confidence] = (seen[m.confidence] or 0) + 1
		end
	end
	eq(seen.verified, MoveIndex.meta.verified, "verified recount disagrees with meta")
end)

H.test("trigger: nothing sneaks an address out without a confidence", function()
	-- The reason trigger() returns (address, row) rather than a bare address:
	-- there is no call shape that yields a number and nothing else.
	local addr, second = MoveIndex.trigger("DE", 0x00)
	eq(type(addr), "number")
	eq(type(second), "table")
	eq(second.confidence, "verified")
	eq(MoveIndex.trigger("DE", 0xFE), nil)
	local _, why = MoveIndex.trigger("DE", 0xFE)
	eq(why, "no such move")
end)

-- ---------------------------------------------------------------------
-- Characters, and the bridge between three key vocabularies
-- ---------------------------------------------------------------------

H.test("characters: 15 canonical, and every mirror points at one of them", function()
	local canon = MoveIndex.characters()
	eq(#canon, MoveIndex.meta.characters)
	local n = 0
	for cid, c in pairs(MoveIndex.CHARACTERS) do
		n = n + 1
		local target = MoveIndex.CHARACTERS[c.canonical]
		ok(target ~= nil, ("0x%02X points at a canonical id that is absent"):format(cid))
		eq(target.prefix, c.prefix)
		eq(target.canonical, c.canonical, "canonical must be a fixed point")
	end
	eq(n, MoveIndex.meta.char_ids)
end)

H.test("characters: the three key vocabularies agree on Demitri and Morrigan", function()
	-- Named because a hand-written char_id table shipped here with exactly
	-- these two inverted, and a whole run armed one character's breakpoints
	-- while driving the other's inputs.
	local d, m = MoveIndex.character(DE), MoveIndex.character(MO)
	eq(d.name, "Demitri")
	eq(d.prefix, "DE")
	eq(m.name, "Morrigan")
	eq(m.prefix, "MO")
	-- And the handlers really do belong to those characters, per the catalogue.
	eq(Breakpoints.at(MoveIndex.move(DE, 0x00).handler).char, "DE")
	eq(Breakpoints.at(MoveIndex.move(MO, 0x04).handler).char, "MO")
end)

H.test("characters: a mirrored id keeps its own name where the game gives it one", function()
	-- 0x12 mirrors Gallon's move set but game_memory.lua names it Dark Gallon,
	-- and that name is kept rather than overwritten by the canonical row's.
	local g = MoveIndex.character(0x12)
	eq(g.prefix, "GA")
	eq(g.name, "Dark Gallon")
	eq(g.canonical, 0x02)
	eq(MoveIndex.character(0x02).name, "Gallon")
end)

H.test("characters: an unknown key answers nil rather than raising", function()
	eq(MoveIndex.character(0xFF), nil)
	eq(MoveIndex.character("ZZ"), nil)
	eq(MoveIndex.move("ZZ", 0x00), nil)
	same(MoveIndex.moves("ZZ"), {})
end)

-- ---------------------------------------------------------------------
-- Denominators -- a partial join must never read as a complete one
-- ---------------------------------------------------------------------

H.test("coverage: animation coverage is one character, and meta says so", function()
	same(MoveIndex.meta.anim_characters, {"DE"})
	local with_anim, chars_with_anim = 0, {}
	for _, c in ipairs(MoveIndex.characters()) do
		for _, m in ipairs(MoveIndex.moves(c.char_id)) do
			if m.anim then
				with_anim = with_anim + 1
				chars_with_anim[c.prefix] = true
			end
		end
	end
	eq(with_anim, MoveIndex.meta.with_animation)
	local n = 0
	for _ in pairs(chars_with_anim) do n = n + 1 end
	eq(n, 1, "animation coverage has spread beyond the annotated character")
	ok(with_anim < MoveIndex.meta.rows / 2,
		"if this ever passes half the cast, anim-names.lua grew and the doc is stale")
end)

H.test("coverage: verified is a small minority and the model does not hide it", function()
	ok(MoveIndex.meta.verified < MoveIndex.meta.rows / 10,
		"verified coverage jumped -- update docs/move-index.md and this bound")
	ok(MoveIndex.meta.catalogued == MoveIndex.meta.rows,
		"a handler stopped resolving to a catalogue entry")
end)

H.test("coverage: not every annotated block belongs to a move, and that is counted", function()
	ok(MoveIndex.meta.anim_blocks_claimed < MoveIndex.meta.anim_blocks_total,
		"every block claimed would mean normals got attached to specials")
	ok(MoveIndex.meta.anim_blocks_claimed > 0, "no block claimed at all")
end)
