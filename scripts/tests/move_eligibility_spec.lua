--[[
  Guards scripts/state/move-eligibility.lua -- the layer that decides what the
  Reversal List menu may honestly SAY about a move, and formats it.

      lua scripts/tests/run.lua

  A pass is the whole suite at 0 failed. What a WRONG result looks like here,
  per check, because "N passed" is not an expectation:

    * "a ! mark implies MoveConditions.evaluate is false" failing means the
      menu can mark a move usable that the evaluator considers ineligible, or
      the reverse -- the two views of the same data disagreeing is the exact
      class of bug dummyState.lua's reversal-skew comment is about.
    * the CAST-WIDE WIDTH SWEEP failing means a real move name plus its mark
      draws past the right edge of the 383px screen. Victor's "Giga Hammer
      ~~Easter Egg~~" (26 chars) is the case that forces it -- it comes to 28
      against a 27-char budget. The budget comes from Render.LAYOUT, not from
      a number typed here, so a layout change moves the check with it, and it
      is sized against the SECOND column because which column these entries
      land in varies with the menu's own settings (see tree.lua).
    * "every predicate has a phrase" failing means someone added a condition
      to MoveConditions.PREDICATES and the menu would print its raw key at a
      user. That check is the reason to add the phrase in the same change.

  Nothing here touches the emulator: MoveEligibility takes a context TABLE, so
  every context below is a literal and `memory` is never stubbed.
]]

local H = require("harness")
local eq, ok, same = H.assert.eq, H.assert.ok, H.assert.same

local MoveEligibility = require("scripts.state.move-eligibility")
local MoveConditions = require("scripts.state.move-conditions")
local Render = require("scripts.ui.menu.render")

local CHARS = {"anakaris", "aulbath", "bishamon", "bulleta", "demitri",
               "felicia", "gallon", "jedah", "leilei", "lilith",
               "morrigan", "qbee", "sasquatch", "victor", "zabel"}

-- A plain context table, defaulted to the reading a player standing in
-- neutral with nothing banked would produce.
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

local UNMET, SITU = MoveEligibility.MARK_UNMET, MoveEligibility.MARK_SITUATIONAL

-- ---------------------------------------------------------------------
-- Marks
-- ---------------------------------------------------------------------

H.test("move-eligibility: an unconditioned move gets no mark (the 83-move default)", function()
	eq(MoveEligibility.mark({}, ctx()), "")
	eq(MoveEligibility.mark(nil, ctx()), "")
end)

H.test("move-eligibility: an unmet standing requirement marks !", function()
	eq(MoveEligibility.mark({min_meter_stocks = 3}, ctx{self_meter_stocks = 0}), UNMET)
	eq(MoveEligibility.mark({min_taunts_remaining = 1}, ctx{self_taunts_remaining = 0}), UNMET)
	eq(MoveEligibility.mark({max_meter_stocks = 0}, ctx{self_meter_stocks = 2}), UNMET)
end)

H.test("move-eligibility: a MET standing requirement leaves the move unmarked", function()
	eq(MoveEligibility.mark({min_meter_stocks = 3}, ctx{self_meter_stocks = 3}), "")
	eq(MoveEligibility.mark({min_taunts_remaining = 1}, ctx{self_taunts_remaining = 2}), "")
end)

H.test("move-eligibility: a situational requirement marks * whether or not it currently holds", function()
	-- THE POINT OF THE WHOLE SPLIT. The reversal fires at wakeup, not now, so
	-- the current value of a situational condition is not evidence about the
	-- choice being made -- the mark reports that a requirement EXISTS.
	eq(MoveEligibility.mark({self_airborne = false}, ctx{self_airborne = false}), SITU)
	eq(MoveEligibility.mark({self_airborne = false}, ctx{self_airborne = true}), SITU)
	eq(MoveEligibility.mark({self_blocking = true}, ctx{self_blocking = true}), SITU)
	eq(MoveEligibility.mark({max_distance = 30}, ctx{distance = 400}), SITU)
end)

H.test("move-eligibility: ! outranks * when a move has both", function()
	-- Aulbath's Direct Scissors, exactly: min_meter_stocks = 3 + self_dashing.
	eq(MoveEligibility.mark({min_meter_stocks = 3, self_dashing = false},
		ctx{self_meter_stocks = 0}), UNMET)
	eq(MoveEligibility.mark({min_meter_stocks = 3, self_dashing = false},
		ctx{self_meter_stocks = 3}), SITU)
end)

H.test("move-eligibility: a ! mark implies MoveConditions.evaluate is false", function()
	-- The mark and the evaluator are two views of the same data; a menu that
	-- says "fine" over an evaluator that says "ineligible" is the failure this
	-- check exists for. Only ONE direction is asserted: a `*` move may be
	-- ineligible right now and that is deliberate, not a disagreement.
	local cases = {
		{ {min_meter_stocks = 3}, ctx{self_meter_stocks = 0} },
		{ {min_taunts_remaining = 1}, ctx{self_taunts_remaining = 0} },
		{ {max_meter_stocks = 0}, ctx{self_meter_stocks = 1} },
		{ {no_such_condition = true}, ctx() },
		{ {min_meter_stocks = 3, self_dashing = false}, ctx{self_meter_stocks = 0} },
	}
	for i, case in ipairs(cases) do
		eq(MoveEligibility.mark(case[1], case[2]), UNMET, "case " .. i .. " should mark !")
		eq(MoveConditions.evaluate(case[1], case[2]), false,
			"case " .. i .. ": marked ! but the evaluator called it eligible")
	end
end)

H.test("move-eligibility: an unknown condition marks ! rather than passing silently", function()
	eq(MoveEligibility.mark({no_such_condition = true}, ctx()), UNMET)
	same(MoveEligibility.classify({no_such_condition = true}, ctx()).unknown,
		{"no_such_condition"})
end)

H.test("move-eligibility: classify returns names in sorted order", function()
	-- pairs() order is unspecified, and every string below is built from these
	-- arrays -- without a sort the description text would vary between runs.
	local c = MoveEligibility.classify(
		{self_dashing = false, self_airborne = false, opponent_airborne = true}, ctx())
	same(c.situational, {"opponent_airborne", "self_airborne", "self_dashing"})
end)

-- ---------------------------------------------------------------------
-- The reason vocabulary
-- ---------------------------------------------------------------------

H.test("move-eligibility: every MoveConditions predicate has a phrase", function()
	-- A predicate added without a phrase would print its raw key at the user.
	local missing = {}
	for name in pairs(MoveConditions.PREDICATES) do
		if not MoveEligibility.REASONS[name] then missing[#missing + 1] = name end
	end
	table.sort(missing)
	eq(#missing, 0, "predicates with no REASONS phrase: " .. table.concat(missing, ", "))
end)

H.test("move-eligibility: every STANDING name is a real predicate", function()
	for name in pairs(MoveEligibility.STANDING) do
		ok(MoveConditions.PREDICATES[name],
			name .. " is listed STANDING but is not a MoveConditions predicate")
	end
end)

H.test("move-eligibility: a resource phrase carries the live reading, not just the requirement", function()
	eq(MoveEligibility.reason("min_meter_stocks", 3, ctx{self_meter_stocks = 1}),
		"needs 3 meter (has 1 now)")
	eq(MoveEligibility.reason("min_taunts_remaining", 1, ctx{self_taunts_remaining = 0}),
		"needs 1 taunt left (has 0 now)")
end)

H.test("move-eligibility: a phrase-less name degrades to the raw declaration", function()
	eq(MoveEligibility.reason("no_such_condition", true, ctx()), "no_such_condition=true")
end)

-- ---------------------------------------------------------------------
-- Widths -- the advantage_text precedent
-- ---------------------------------------------------------------------

H.test("move-eligibility: clamp marks truncation visibly", function()
	eq(MoveEligibility.clamp("Big Banana", 20), "Big Banana")
	eq(MoveEligibility.clamp("Big Banana", 10), "Big Banana")
	eq(MoveEligibility.clamp("Big Banana", 8), "Big Ba..")
	eq(MoveEligibility.clamp("Big Banana", nil), "Big Banana")
end)

H.test("move-eligibility: the MARK survives truncation, the name does not", function()
	local c = ctx{self_meter_stocks = 0}
	local label = MoveEligibility.label("Giga Hammer ~~Easter Egg~~",
		{min_meter_stocks = 1}, c, 12)
	eq(#label, 12)
	eq(label:sub(-2), " " .. UNMET,
		"the mark is the new information -- dropping it to save two characters " ..
		"hides the thing this wiring exists to show")
end)

H.test("move-eligibility: no budget means no truncation", function()
	eq(MoveEligibility.label("Giga Hammer ~~Easter Egg~~", {}, ctx(), nil),
		"Giga Hammer ~~Easter Egg~~")
end)

H.test("move-eligibility: every reversal move in the cast fits the menu row", function()
	-- The real names, at the real budget the renderer will draw them into.
	-- Failing means a line runs off the right edge of a 383px screen.
	local budget = MoveEligibility.list_budget(Render.LAYOUT, "P1 Reversal List", 2)
	ok(budget > 8, "the derived budget is implausible: " .. tostring(budget))

	local zero = ctx()             -- nothing banked: resource moves mark !
	local flush = ctx{self_meter_stocks = 3, self_taunts_remaining = 3}
	local checked, marked, truncated = 0, 0, 0

	for _, ch in ipairs(CHARS) do
		for _, move in ipairs(require("scripts.state.char-moves." .. ch)) do
			if move.isReversalMove then
				for _, c in ipairs({zero, flush}) do
					local label = MoveEligibility.label(move.name, move.conditions, c, budget)
					ok(#label <= budget, string.format(
						"%s.%s draws %d chars into a %d-char budget: %q",
						ch, tostring(move.name), #label, budget, label))
					local mark = MoveEligibility.mark(move.conditions, c)
					if mark ~= "" then
						marked = marked + 1
						eq(label:sub(-2), " " .. mark, ch .. "." .. tostring(move.name)
							.. ": lost its mark to the budget")
					end
					if #move.name > budget - 2 then truncated = truncated + 1 end
					checked = checked + 1
				end
			end
		end
	end

	-- Non-vacuity: a sweep that checked nothing passes every assertion above
	-- by saying nothing at all, which is what a broken require would look like.
	ok(checked > 200, "swept only " .. checked .. " labels")
	ok(marked > 100, "only " .. marked .. " labels were marked -- expected most " ..
		"of the 91 conditioned reversal moves, twice over")
	ok(truncated > 0, "no name in the cast was long enough to exercise truncation; " ..
		"Victor's 'Giga Hammer ~~Easter Egg~~' should be")
end)

-- ---------------------------------------------------------------------
-- Descriptions
-- ---------------------------------------------------------------------

H.test("move-eligibility: an unconditioned move describes as nil, so the list's default shows", function()
	eq(MoveEligibility.describe("Pursuit", {}, ctx(), 80, "P1"), nil)
	eq(MoveEligibility.describe("Pursuit", nil, ctx(), 80, "P1"), nil)
end)

H.test("move-eligibility: a description names the side, the move and the live reading", function()
	local text = MoveEligibility.describe("Big Banana",
		{min_meter_stocks = 1, self_airborne = false}, ctx{self_meter_stocks = 0}, 80, "P2")
	eq(text, "! P2 Big Banana: needs 1 meter (has 0 now)\n* only on the ground")
end)

H.test("move-eligibility: a met resource leaves only the situational note", function()
	local text = MoveEligibility.describe("Big Banana",
		{min_meter_stocks = 1, self_airborne = false}, ctx{self_meter_stocks = 2}, 80, "P1")
	eq(text, "* only on the ground")
end)

H.test("move-eligibility: no description exceeds two lines or the width", function()
	-- Three lines would collide with the legend drawn below it, and an
	-- over-wide line runs off the screen -- neither is visible from the source.
	local width = MoveEligibility.description_chars(Render.LAYOUT)
	local zero = ctx()
	local seen = 0
	for _, ch in ipairs(CHARS) do
		for _, move in ipairs(require("scripts.state.char-moves." .. ch)) do
			local text = MoveEligibility.describe(move.name, move.conditions, zero, width, "P1")
			if text then
				local lines = 0
				for line in (text .. "\n"):gmatch("([^\n]*)\n") do
					lines = lines + 1
					ok(#line <= width, string.format("%s.%s line %d is %d chars (max %d): %q",
						ch, tostring(move.name), lines, #line, width, line))
				end
				ok(lines <= 2, ch .. "." .. tostring(move.name) .. " describes in "
					.. lines .. " lines")
				seen = seen + 1
			end
		end
	end
	ok(seen >= 100, "only " .. seen .. " moves produced a description -- expected the "
		.. "100 with populated conditions")
end)

-- ---------------------------------------------------------------------
-- The list entry point
-- ---------------------------------------------------------------------

H.test("move-eligibility: annotate preserves length and order", function()
	local moves = {
		{name = "Alpha", conditions = {}},
		{name = "Beta",  conditions = {min_meter_stocks = 1}},
		{name = "Gamma", conditions = {self_airborne = false}},
	}
	local names = {"Alpha", "Beta", "Gamma"}
	local labels, descs = MoveEligibility.annotate(moves, names, ctx(), {width = 80, side = "P1"})
	same(labels, {"Alpha", "Beta " .. UNMET, "Gamma " .. SITU})
	eq(descs[1], nil, "an unconditioned entry must leave the default description in place")
	ok(descs[2] and descs[2]:find("needs 1 meter", 1, true))
	ok(descs[3] and descs[3]:find("only on the ground", 1, true))
end)

H.test("move-eligibility: annotate refuses to decorate a skewed list", function()
	-- The failure dummyState.lua's own comment records: two views of the same
	-- move data disagreeing, and a reversal silently not happening. An
	-- undecorated entry is recoverable; a wrongly decorated one is not.
	local moves = {
		{name = "Alpha", conditions = {min_meter_stocks = 1}},
		{name = "Beta",  conditions = {min_meter_stocks = 1}},
	}
	local labels, descs = MoveEligibility.annotate(moves, {"Beta", "Alpha"}, ctx(), {width = 80})
	same(labels, {"Beta", "Alpha"})
	eq(descs[1], nil)
	eq(descs[2], nil)
end)

H.test("move-eligibility: annotate survives a missing move table", function()
	local labels, descs = MoveEligibility.annotate(nil, {"Alpha"}, ctx(), {})
	same(labels, {"Alpha"})
	eq(descs[1], nil)
	same(MoveEligibility.annotate({}, nil, ctx(), {}), {})
end)

H.test("move-eligibility: annotate marks a real character's reversal list", function()
	-- Sasquatch: Big Banana declares min_meter_stocks = 1, the rest are
	-- situational or bare. Read out of the shipped data, not a fixture.
	local moves = require("scripts.state.char-moves.sasquatch")
	local reversals, names = {}, {}
	for _, m in ipairs(moves) do
		if m.isReversalMove then
			reversals[#reversals + 1] = m
			names[#names + 1] = m.name
		end
	end
	local labels = MoveEligibility.annotate(reversals, names, ctx{self_meter_stocks = 0},
		{budget = 30, width = 80, side = "P1"})
	local banana
	for i, n in ipairs(names) do if n == "Big Banana" then banana = labels[i] end end
	eq(banana, "Big Banana " .. UNMET,
		"Big Banana declares min_meter_stocks = 1 and the context banks none")

	local rich = MoveEligibility.annotate(reversals, names, ctx{self_meter_stocks = 3},
		{budget = 30, width = 80, side = "P1"})
	for i, n in ipairs(names) do
		if n == "Big Banana" then
			eq(rich[i], "Big Banana " .. SITU,
				"with the meter banked only the situational requirement is left")
		end
	end
end)
