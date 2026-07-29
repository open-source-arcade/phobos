--[[
  Guards scripts/state/move-conditions.lua -- the evaluator for the `conditions`
  field that every char-move entry declares but nothing read until now.

  The behaviour that matters most here is the empty-table case: 183 shipped
  moves carry `conditions = {}`, and if that ever stopped meaning "eligible"
  every character's reversal list would silently empty out. That is asserted
  first and against the real shipped data, not just a fixture.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local MoveConditions = require("scripts.state.move-conditions")
local MemoryMap = require("scripts.state.memory-map")

-- Stub memory so context() reads deterministic values. Fields are written at
-- real MemoryMap offsets so a future offset change breaks these tests loudly
-- rather than silently testing the wrong byte.
local function stub_memory(self_base, opp_base, spec)
	local bytes, words = {}, {}
	local P, PA = MemoryMap.Player, MemoryMap.PlayerAbsolute
	local function set(base, s)
		bytes[base + P.AIR_STATE]            = s.airborne and 1 or 0
		bytes[base + P.IS_CROUCHING]         = s.crouching and 1 or 0
		bytes[base + P.METER_STOCKS]         = s.stocks or 0
		bytes[base + P.BLOCKING_OR_HIT_FLAG] = s.blocking_or_hit and 0x02 or 0x00
		words[base + P.X_POS]                = s.x or 0
		bytes[base + P.IS_DASHING]           = s.dashing and 1 or 0
		bytes[base + P.IN_DARK_FORCE]        = s.dark_force and 1 or 0
		words[base + P.PROJECTILE_ACTIVE]    = s.projectile_active and 1 or 0
		bytes[base + P.OTG_RESTRICTION]      = s.otg_restricted and 1 or 0
		bytes[base + P.TAUNTS_REMAINING]     = s.taunts_remaining or 0
	end
	set(self_base, spec.me or {})
	set(opp_base, spec.opp or {})
	-- self_blocking reads an ABSOLUTE per-side constant, not a Player.*
	-- offset (see move-conditions.lua's context() comment) -- stub whichever
	-- constant corresponds to self_base's actual side.
	local self_stun_addr = (self_base == MemoryMap.P1_BASE)
		and PA.P1_BLOCK_STUN_TIMER or PA.P2_BLOCK_STUN_TIMER_ALT
	bytes[self_stun_addr] = (spec.me or {}).blocking and 1 or 0
	memory = {
		readbyte = function(a) return bytes[a] or 0 end,
		readword = function(a) return words[a] or 0 end,
	}
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local function ctx_for(spec)
	stub_memory(P1, P2, spec)
	return MoveConditions.context(P1, P2)
end

H.test("move-conditions: treats an empty conditions table as eligible (the 183-move default)", function()
	local ctx = ctx_for({})
	ok(MoveConditions.evaluate({}, ctx))
end)

H.test("move-conditions: treats a nil conditions field as eligible", function()
	local ctx = ctx_for({})
	ok(MoveConditions.evaluate(nil, ctx))
end)

H.test("move-conditions: every shipped char-move keeps its conditions evaluable", function()
	-- The real data, not a fixture: if a backfill ever lands a typo'd
	-- condition name, that move would silently stop being offered.
	--
	-- Was scoped to Sasquatch alone, and asserted evaluate(move.conditions,
	-- ctx) was TRUE under one fixed all-false/all-zero context. That held
	-- only by accident while Sasquatch's conditions were all {} -- the
	-- first real gate added there (Big Banana's min_meter_stocks = 1) is
	-- correctly FALSE under a zero-meter context, which is the evaluator
	-- working, not a bug. Fixed to check what the comment above actually
	-- promises: a typo'd key is caught (unknown_keys) and evaluate() runs
	-- to a real boolean rather than erroring -- across every character now
	-- that most of them carry real backfilled conditions, not just one.
	local CHARS = {"anakaris", "aulbath", "bishamon", "bulleta", "demitri",
	               "felicia", "gallon", "jedah", "leilei", "lilith",
	               "morrigan", "qbee", "sasquatch", "victor", "zabel"}
	local ctx = ctx_for({})
	local checked = 0
	for _, ch in ipairs(CHARS) do
		local CharMoves = require("scripts.state.char-moves." .. ch)
		for _, move in ipairs(CharMoves) do
			eq(#MoveConditions.unknown_keys(move.conditions), 0,
				ch .. "." .. tostring(move.name) .. ": unknown condition key")
			local result = MoveConditions.evaluate(move.conditions, ctx)
			eq(type(result), "boolean",
				ch .. "." .. tostring(move.name) .. ": evaluate() must return a boolean, not error or nil")
			checked = checked + 1
		end
	end
	ok(checked > 0)
end)

H.test("move-conditions: reads SELF block-stun via the per-side absolute constant", function()
	-- Not a Player.* offset test like the others -- P1's and P2's block-stun
	-- timers are separate named constants (memory-map.lua KNOWN_ISSUES #2),
	-- so this exercises both sides explicitly rather than assuming symmetry.
	local blocking = ctx_for({me = {blocking = true}})
	ok(MoveConditions.evaluate({self_blocking = true}, blocking))
	ok(not MoveConditions.evaluate({self_blocking = false}, blocking))

	local free = ctx_for({me = {blocking = false}})
	ok(not MoveConditions.evaluate({self_blocking = true}, free))
	ok(MoveConditions.evaluate({self_blocking = false}, free))
end)

H.test("move-conditions: reads self dashing/dark-force/projectile-active/OTG-restricted", function()
	-- Each confirmed general (not one character's private storage) by
	-- Ghidra annotations reading the identical address for two or more
	-- different characters -- see move-conditions.lua's PREDICATES comments
	-- for the specific citations.
	local on = ctx_for({me = {dashing = true, dark_force = true,
	                           projectile_active = true, otg_restricted = true}})
	ok(MoveConditions.evaluate({self_dashing = true}, on))
	ok(MoveConditions.evaluate({self_dark_force = true}, on))
	ok(MoveConditions.evaluate({self_projectile_active = true}, on))
	ok(MoveConditions.evaluate({self_otg_restricted = true}, on))

	local off = ctx_for({me = {}})
	ok(not MoveConditions.evaluate({self_dashing = true}, off))
	ok(not MoveConditions.evaluate({self_dark_force = true}, off))
	ok(not MoveConditions.evaluate({self_projectile_active = true}, off))
	ok(not MoveConditions.evaluate({self_otg_restricted = true}, off))
end)

H.test("move-conditions: compares taunts remaining inclusively", function()
	local ctx = ctx_for({me = {taunts_remaining = 2}})
	ok(MoveConditions.evaluate({min_taunts_remaining = 2}, ctx))
	ok(MoveConditions.evaluate({min_taunts_remaining = 1}, ctx))
	ok(not MoveConditions.evaluate({min_taunts_remaining = 3}, ctx))
end)

H.test("move-conditions: reads opponent airborne state", function()
	local up = ctx_for({opp = {airborne = true}})
	ok(MoveConditions.evaluate({opponent_airborne = true}, up))
	ok(not MoveConditions.evaluate({opponent_airborne = false}, up))

	local down = ctx_for({opp = {airborne = false}})
	ok(not MoveConditions.evaluate({opponent_airborne = true}, down))
	ok(MoveConditions.evaluate({opponent_airborne = false}, down))
end)

H.test("move-conditions: detects opponent blockstun/hitstun via BLOCKING_OR_HIT_FLAG == 0x02", function()
	local stunned = ctx_for({opp = {blocking_or_hit = true}})
	ok(MoveConditions.evaluate({opponent_blocking_or_hit = true}, stunned))
	local free = ctx_for({opp = {blocking_or_hit = false}})
	ok(not MoveConditions.evaluate({opponent_blocking_or_hit = true}, free))
end)

H.test("move-conditions: compares meter stocks inclusively", function()
	local ctx = ctx_for({me = {stocks = 2}})
	ok(MoveConditions.evaluate({min_meter_stocks = 2}, ctx))
	ok(MoveConditions.evaluate({min_meter_stocks = 1}, ctx))
	ok(not MoveConditions.evaluate({min_meter_stocks = 3}, ctx))
	ok(MoveConditions.evaluate({max_meter_stocks = 2}, ctx))
	ok(not MoveConditions.evaluate({max_meter_stocks = 1}, ctx))
end)

H.test("move-conditions: measures absolute distance regardless of side", function()
	local right = ctx_for({me = {x = 300}, opp = {x = 200}})
	eq(right.distance, 100)
	local left = ctx_for({me = {x = 200}, opp = {x = 300}})
	eq(left.distance, 100, "distance must not go negative when sides swap")

	ok(MoveConditions.evaluate({max_distance = 100}, left))
	ok(not MoveConditions.evaluate({max_distance = 99}, left))
	ok(MoveConditions.evaluate({min_distance = 100}, left))
	ok(not MoveConditions.evaluate({min_distance = 101}, left))
end)

H.test("move-conditions: requires ALL declared conditions to hold", function()
	local ctx = ctx_for({me = {stocks = 1}, opp = {airborne = true}})
	ok(MoveConditions.evaluate({opponent_airborne = true, min_meter_stocks = 1}, ctx))
	-- one satisfied, one not
	ok(not MoveConditions.evaluate({opponent_airborne = true, min_meter_stocks = 5}, ctx))
end)

H.test("move-conditions: makes a move ineligible on an unknown condition rather than ignoring it", function()
	local ctx = ctx_for({})
	ok(not MoveConditions.evaluate({no_such_condition = true}, ctx))
	eq(MoveConditions.unknown_keys({no_such_condition = true})[1], "no_such_condition")
end)

H.test("move-conditions: filters a move list, preserving order and keeping unconditioned moves", function()
	local ctx = ctx_for({opp = {airborne = true}})
	local moves = {
		{name = "always",   conditions = {}},
		{name = "anti-air", conditions = {opponent_airborne = true}},
		{name = "grounded", conditions = {opponent_airborne = false}},
	}
	local got = MoveConditions.filter(moves, ctx)
	eq(#got, 2)
	eq(got[1].name, "always")
	eq(got[2].name, "anti-air")
end)
