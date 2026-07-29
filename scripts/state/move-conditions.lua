--[[
  Evaluates the `conditions` field on char-move entries.

  Every move in scripts/state/char-moves/*.lua already declares
  `conditions = {}` -- 183 of them, across all 15 characters -- and until now
  nothing anywhere read that field. It was a schema slot with no implementation.
  This is the implementation.

  The sibling field `isReversalMove` is consumed by charMoves.lua's
  get_reversal_moves(), which filters the move list on a plain boolean. This
  module is the same idea one step up: filter on predicates evaluated against
  live state instead of a constant.

  Condition format -- a map of predicate name to expected value:

      {value = 0x02, name = "Big Banana", conditions = {
         opponent_airborne = true,     -- only offer this as an anti-air
         min_meter_stocks  = 1,        -- needs a stock banked
      }, isReversalMove = true},

  An EMPTY table means "no constraint", so every existing move keeps behaving
  exactly as it does today. That is deliberate: the 183 entries get backfilled
  incrementally, and an un-backfilled move must never silently stop being
  offered.

  Scope note: this decides which moves are ELIGIBLE. It does not touch input
  timing or bypass the normal firing path, so it cannot by itself produce a
  gamestate a human couldn't reach -- eligibility narrows the set, it never
  makes a move come out faster or on a frame it otherwise couldn't.
]]

local MemoryMap = require 'scripts.state.memory-map'

local MoveConditions = {}

-- ---------------------------------------------------------------------
-- Live readings, taken once per evaluation rather than per predicate so a
-- move list filtered in one pass sees one consistent frame.
-- ---------------------------------------------------------------------

-- `self_base`/`opp_base` are struct bases (MemoryMap.P1_BASE / P2_BASE, or
-- whatever PlayerRoles resolved for this feature) -- never player numbers, so
-- callers stay explicit about which side is acting.
function MoveConditions.context(self_base, opp_base)
	local function byte(base, off) return memory.readbyte(base + off) end
	local function word(base, off) return memory.readword(base + off) end

	local P = MemoryMap.Player
	local self_x, opp_x = word(self_base, P.X_POS), word(opp_base, P.X_POS)
	local dx = self_x - opp_x
	if dx < 0 then dx = -dx end

	-- SELF block-stun. Not a Player.* offset -- P1's and P2's block-stun
	-- timers are two separate absolute addresses that do NOT sit
	-- PLAYER_STRIDE apart the way every other field does (see
	-- MemoryMap.KNOWN_ISSUES #2: P2's really is P1's address + STRIDE,
	-- confirmed live 2026-07-21, but it's recorded as its own named constant
	-- rather than derived, so pick the constant matching which side is
	-- self). Nonzero means currently in block-stun -- the same "timer ~= 0"
	-- reading dummyState.lua's own p1/p2_block_stun_timer fields already use.
	local PA = MemoryMap.PlayerAbsolute
	local self_stun_addr = (self_base == MemoryMap.P1_BASE)
		and PA.P1_BLOCK_STUN_TIMER or PA.P2_BLOCK_STUN_TIMER_ALT
	local self_blocking = memory.readbyte(self_stun_addr) ~= 0

	return {
		self_airborne     = byte(self_base, P.AIR_STATE) ~= 0,
		self_crouching    = byte(self_base, P.IS_CROUCHING) ~= 0,
		self_blocking     = self_blocking,
		self_dashing      = byte(self_base, P.IS_DASHING) ~= 0,
		-- P1/P2 symmetry NOT confirmed for this one -- see IN_DARK_FORCE's
		-- own comment in memory-map.lua. Reads correctly for P1; correctness
		-- for self_base == P2_BASE is unverified.
		self_dark_force   = byte(self_base, P.IN_DARK_FORCE) ~= 0,
		self_projectile_active = word(self_base, P.PROJECTILE_ACTIVE) ~= 0,
		self_otg_restricted    = byte(self_base, P.OTG_RESTRICTION) ~= 0,
		self_taunts_remaining  = byte(self_base, P.TAUNTS_REMAINING),
		self_meter_stocks = byte(self_base, P.METER_STOCKS),
		-- BLOCKING_OR_HIT_FLAG == 0x02 is what framedata.lua's `hurt` predicate
		-- uses. Per that field's own comment it is true for BOTH hitstun and
		-- blockstun and cannot tell them apart, so the predicate below is named
		-- for what it actually detects rather than claiming "is hurt".
		opponent_blocking_or_hit = byte(opp_base, P.BLOCKING_OR_HIT_FLAG) == 0x02,
		opponent_airborne = byte(opp_base, P.AIR_STATE) ~= 0,
		opponent_crouching = byte(opp_base, P.IS_CROUCHING) ~= 0,
		distance          = dx,
	}
end

-- ---------------------------------------------------------------------
-- The vocabulary. Each entry takes the context and the value declared on the
-- move, and answers whether the move is eligible.
-- ---------------------------------------------------------------------

MoveConditions.PREDICATES = {
	-- Booleans: declare `true` to require the state, `false` to require its
	-- absence, so a move can be gated either way without a second name.
	self_airborne     = function(ctx, want) return ctx.self_airborne == want end,
	self_crouching    = function(ctx, want) return ctx.self_crouching == want end,
	self_blocking     = function(ctx, want) return ctx.self_blocking == want end,
	self_dashing      = function(ctx, want) return ctx.self_dashing == want end,
	self_dark_force   = function(ctx, want) return ctx.self_dark_force == want end,
	self_projectile_active = function(ctx, want) return ctx.self_projectile_active == want end,
	self_otg_restricted    = function(ctx, want) return ctx.self_otg_restricted == want end,
	opponent_airborne = function(ctx, want) return ctx.opponent_airborne == want end,
	opponent_crouching = function(ctx, want) return ctx.opponent_crouching == want end,
	opponent_blocking_or_hit =
		function(ctx, want) return ctx.opponent_blocking_or_hit == want end,

	-- Numeric thresholds, inclusive.
	min_meter_stocks = function(ctx, n) return ctx.self_meter_stocks >= n end,
	min_taunts_remaining = function(ctx, n) return ctx.self_taunts_remaining >= n end,
	max_meter_stocks = function(ctx, n) return ctx.self_meter_stocks <= n end,
	min_distance     = function(ctx, n) return ctx.distance >= n end,
	max_distance     = function(ctx, n) return ctx.distance <= n end,
}

-- ---------------------------------------------------------------------
-- Evaluation
-- ---------------------------------------------------------------------

-- Names present on a move that this module doesn't know how to evaluate.
-- Exposed so a spec can assert the shipped char-move data stays clean -- a
-- typo'd condition is otherwise invisible, and the move it sits on would just
-- quietly stop being offered.
function MoveConditions.unknown_keys(conditions)
	local unknown = {}
	if type(conditions) ~= "table" then return unknown end
	for name in pairs(conditions) do
		if not MoveConditions.PREDICATES[name] then
			unknown[#unknown + 1] = name
		end
	end
	table.sort(unknown)
	return unknown
end

-- All declared conditions must hold. Empty or nil means eligible, which is what
-- keeps every not-yet-backfilled move working.
--
-- An unrecognised condition name makes the move INELIGIBLE rather than being
-- skipped: a training tool silently ignoring a misspelled gate would offer a
-- move the author meant to restrict, which is the worse failure.
function MoveConditions.evaluate(conditions, ctx)
	if type(conditions) ~= "table" then return true end
	for name, want in pairs(conditions) do
		local predicate = MoveConditions.PREDICATES[name]
		if not predicate then return false end
		if not predicate(ctx, want) then return false end
	end
	return true
end

-- Filter a move list to the currently-eligible entries, preserving order.
-- Mirrors the shape of charMoves.lua's get_reversal_moves().
function MoveConditions.filter(moves, ctx)
	local eligible = {}
	if type(moves) ~= "table" then return eligible end
	for _, move in ipairs(moves) do
		if MoveConditions.evaluate(move.conditions, ctx) then
			eligible[#eligible + 1] = move
		end
	end
	return eligible
end

return MoveConditions
