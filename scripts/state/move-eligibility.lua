--[[
  Turns `scripts/state/move-conditions.lua`'s verdicts into something a menu
  can SAY.

  move-conditions.lua has been complete and specced for a while and had zero
  callers: it answers "is this move eligible right now" and nothing anywhere
  asked. This module is the missing half -- it decides WHAT MAY HONESTLY BE
  CLAIMED about a move on a settings screen, and formats it. Kept pure (no
  `memory`, no `gui`, no globals) so every string it can produce is testable
  offline, following `PhaseStrip.advantage_text`: a width bug there was caught
  by a spec sweeping every two-digit form, before a pixel was drawn.

  ---------------------------------------------------------------------
  THE ONE DESIGN DECISION, AND WHY IT IS NOT COSMETIC

  The consumer is the P1/P2 Reversal List, which chooses a move to be
  performed LATER -- on the dummy's next wakeup. `MoveConditions.evaluate`
  answers about NOW. Reporting "this move cannot come out" from a reading
  taken while you are standing in a menu would be a confident wrong answer
  about a moment that has not happened yet, which is the exact failure this
  repo keeps paying for.

  So the declared conditions are split by WHETHER THE READING SURVIVES THE
  WAIT:

    STANDING     a banked resource -- meter stocks, taunts remaining. It does
                 not change because the situation changed, so its current
                 value is real information about the choice you are making.
                 Reported, with the live number, as `!`.

    SITUATIONAL  everything else -- airborne, blocking, dashing, Dark Force,
                 distance, what the opponent is doing. True or false only for
                 this instant; at wakeup it will be something else. Reported
                 as a REQUIREMENT (`*`, "only from blockstun"), never as a
                 verdict, whatever its current value.

  Two consequences worth stating because they look like bugs otherwise:

    * a `*` move may be perfectly performable right now, and a move with no
      mark at all may fail at wakeup. `*` means "has a situational
      requirement", not "blocked".
    * `!` is still only a READING, not a prophecy: meter builds during a
      round. The description says "has 0 now" rather than "will not come
      out", so the sentence stays true either way.

  `!` is also emitted for an UNRECOGNISED condition name, because
  `MoveConditions.evaluate` returns false for one -- the mark and the
  evaluator must never disagree, or the menu would show a move as fine while
  the evaluator considers it ineligible. (Spec: "a ! mark implies
  MoveConditions.evaluate is false".)

  Nothing here reads or writes the setting itself: the marks decorate the
  DISPLAY list only. `scripts/state/dummyState.lua` looks the chosen reversal
  up in charMoves' own undecorated `reversal_names`, so decorating a copy
  cannot change which move fires.
]]

local MoveConditions = require 'scripts.state.move-conditions'

local MoveEligibility = {}

-- ---------------------------------------------------------------------
-- Vocabulary
-- ---------------------------------------------------------------------

-- Conditions whose reading survives the wait between choosing a move and the
-- move being attempted. Everything in MoveConditions.PREDICATES that is NOT
-- listed here is situational by definition, so a predicate added there
-- without a decision here is treated as situational -- the cautious default,
-- since situational never produces a verdict.
MoveEligibility.STANDING = {
	min_meter_stocks     = true,
	max_meter_stocks     = true,
	min_taunts_remaining = true,
}

MoveEligibility.MARK_UNMET       = "!"   -- a standing requirement is unmet at this reading
MoveEligibility.MARK_SITUATIONAL = "*"   -- comes out only in a particular situation
MoveEligibility.ELLIPSIS         = ".."

-- The motion line's prefix. A WORD rather than a third one-character mark,
-- because `!` and `*` are verdicts about this reading and a motion is not one
-- -- it is the same every frame of every round. Giving it a mark would put it
-- in a vocabulary where the reader expects it to mean something changed.
MoveEligibility.MOTION_PREFIX = "input "

-- Short phrases, one per predicate name. A predicate with no phrase here is
-- a gap that a spec fails on rather than something that silently prints a raw
-- key name at the user.
--
-- Each takes (want, ctx) -- `want` is the value declared on the move.
MoveEligibility.REASONS = {
	min_meter_stocks = function(n, ctx)
		return ("needs %d meter (has %d now)"):format(n, ctx.self_meter_stocks or 0)
	end,
	max_meter_stocks = function(n, ctx)
		return ("needs %d meter or less (has %d now)"):format(n, ctx.self_meter_stocks or 0)
	end,
	min_taunts_remaining = function(n, ctx)
		return ("needs %d taunt left (has %d now)"):format(n, ctx.self_taunts_remaining or 0)
	end,

	self_airborne = function(w) return w and "only in the air" or "only on the ground" end,
	self_crouching = function(w) return w and "only while crouching" or "only while not crouching" end,
	self_blocking = function(w) return w and "only out of blockstun" or "not out of blockstun" end,
	self_dashing = function(w) return w and "only while dashing" or "not while dashing" end,
	self_dark_force = function(w) return w and "only in Dark Force" or "not in Dark Force" end,
	self_projectile_active = function(w)
		return w and "only with a projectile out" or "not while a projectile is out"
	end,
	self_otg_restricted = function(w)
		return w and "only while OTG-restricted" or "not while OTG-restricted"
	end,
	opponent_airborne = function(w)
		return w and "only vs an airborne opponent" or "only vs a grounded opponent"
	end,
	opponent_crouching = function(w)
		return w and "only vs a crouching opponent" or "only vs a standing opponent"
	end,
	opponent_blocking_or_hit = function(w)
		return w and "only vs block/hitstun" or "not vs block/hitstun"
	end,
	min_distance = function(n) return ("only at %d px or further"):format(n) end,
	max_distance = function(n) return ("only within %d px"):format(n) end,
}

-- ---------------------------------------------------------------------
-- Classification
-- ---------------------------------------------------------------------

local function sorted_keys(t)
	local out = {}
	for k in pairs(t) do out[#out + 1] = k end
	table.sort(out)
	return out
end

--[[ Split a move's declared conditions three ways against a live context.

  Returns, each a sorted array of condition names so output is deterministic
  (pairs() order is not, and a spec comparing strings needs it to be):

    unknown         names MoveConditions has no predicate for
    unmet_standing  banked-resource requirements not satisfied at this reading
    situational     every situational requirement the move declares, MET OR
                    NOT -- it is a requirement to show, not a test that failed
]]
function MoveEligibility.classify(conditions, ctx)
	local unknown, unmet_standing, situational = {}, {}, {}
	if type(conditions) == "table" then
		for _, name in ipairs(sorted_keys(conditions)) do
			local want = conditions[name]
			local predicate = MoveConditions.PREDICATES[name]
			if not predicate then
				unknown[#unknown + 1] = name
			elseif MoveEligibility.STANDING[name] then
				if not predicate(ctx, want) then
					unmet_standing[#unmet_standing + 1] = name
				end
			else
				situational[#situational + 1] = name
			end
		end
	end
	return {
		unknown = unknown,
		unmet_standing = unmet_standing,
		situational = situational,
	}
end

-- The one-character mark, or "" for a move with nothing to say.
--
-- `!` outranks `*`: an unmet resource is the actionable one (you can go and
-- fix your meter from the Gauge menu), a situational requirement is not.
function MoveEligibility.mark(conditions, ctx)
	local c = MoveEligibility.classify(conditions, ctx)
	if #c.unknown > 0 or #c.unmet_standing > 0 then return MoveEligibility.MARK_UNMET end
	if #c.situational > 0 then return MoveEligibility.MARK_SITUATIONAL end
	return ""
end

-- One condition as a phrase. Falls back to the raw declaration rather than
-- returning nil, so a predicate added without a REASONS entry degrades to
-- something readable instead of vanishing.
function MoveEligibility.reason(name, want, ctx)
	local fn = MoveEligibility.REASONS[name]
	if not fn then return ("%s=%s"):format(name, tostring(want)) end
	return fn(want, ctx)
end

-- ---------------------------------------------------------------------
-- Formatting
-- ---------------------------------------------------------------------

-- Never wider than `n`. Truncation is visible (".."), because a name that
-- merely stops looks like the move is called that.
function MoveEligibility.clamp(s, n)
	s = tostring(s or "")
	if n == nil or #s <= n then return s end
	local keep = n - #MoveEligibility.ELLIPSIS
	if keep < 1 then return s:sub(1, math.max(0, n)) end
	return s:sub(1, keep) .. MoveEligibility.ELLIPSIS
end

--[[ The list VALUE as drawn: the move name plus its mark, within `budget`
  characters.

  THE MARK SURVIVES TRUNCATION and the name does not. That order is
  deliberate: the mark is the new information and the full name is repeated
  on the description line directly below, so dropping the mark to save two
  characters would hide exactly the thing this wiring exists to show. Victor's
  "Giga Hammer ~~Easter Egg~~" is 26 characters and is the case that forces
  the question -- see the spec, which sweeps every reversal name in the cast.

  `budget` nil means unlimited, which is what a non-menu caller wants.
]]
function MoveEligibility.label(move_name, conditions, ctx, budget)
	local name = tostring(move_name or "")
	local mark = MoveEligibility.mark(conditions, ctx)
	if mark == "" then return MoveEligibility.clamp(name, budget) end
	local suffix = " " .. mark
	if budget == nil then return name .. suffix end
	return MoveEligibility.clamp(name, budget - #suffix) .. suffix
end

--[[ The description shown under the selected entry, or nil for a move that
  declares nothing and has no known motion (so the widget falls through to the
  list's existing default description instead of blanking it).

  At most two lines, each clamped to `width`, because the description sits a
  fixed distance above the legend and a third line collides with it.

    ! Big Banana: needs 1 meter (has 0 now)
    * only on the ground

  `motion` is optional and comes from scripts/state/input-checks.lua -- the
  motion the ROM matches to produce this move, decoded from the character's
  special-attempt block. It is the answer to "why did nothing come out" that
  no surface in this repo has ever shown: the reversal list has always named
  the move and never said what it is.

    input 236+P
    * only on the ground

  IT TAKES THE SPARE LINE, AND ONLY THE SPARE LINE. A move with both a
  blocker and a situational requirement already fills the two-line budget, and
  dropping either of those for a motion would replace a fact about THIS
  reading with one that is true every frame. 54 of the cast's 145 reversal
  moves declare no conditions at all and so described as nil until now; those
  are the ones this is for. Where the motion cannot be shown the `*`/`!` mark
  on the label still says a requirement exists, and the motion is unchanged by
  waiting, so nothing is lost that the next selection does not show.
]]
function MoveEligibility.describe(move_name, conditions, ctx, width, side, motion)
	local c = MoveEligibility.classify(conditions, ctx)
	if #c.unknown == 0 and #c.unmet_standing == 0 and #c.situational == 0
		and not motion then
		return nil
	end

	local lines = {}

	local blockers = {}
	for _, name in ipairs(c.unmet_standing) do
		blockers[#blockers + 1] = MoveEligibility.reason(name, conditions[name], ctx)
	end
	for _, name in ipairs(c.unknown) do
		blockers[#blockers + 1] = ("unknown requirement '%s'"):format(name)
	end
	if #blockers > 0 then
		lines[#lines + 1] = MoveEligibility.clamp(("%s %s%s: %s"):format(
			MoveEligibility.MARK_UNMET,
			side and (side .. " ") or "",
			tostring(move_name or ""),
			table.concat(blockers, "; ")), width)
	end

	if #c.situational > 0 then
		local notes = {}
		for _, name in ipairs(c.situational) do
			notes[#notes + 1] = MoveEligibility.reason(name, conditions[name], ctx)
		end
		lines[#lines + 1] = MoveEligibility.clamp(("%s %s"):format(
			MoveEligibility.MARK_SITUATIONAL, table.concat(notes, "; ")), width)
	end

	if motion and #lines < 2 then
		table.insert(lines, 1, MoveEligibility.clamp(
			MoveEligibility.MOTION_PREFIX .. tostring(motion), width))
	end

	if #lines == 0 then return nil end
	return table.concat(lines, "\n")
end

-- ---------------------------------------------------------------------
-- Menu geometry, in characters
--
-- The LAYOUT table is passed in (it belongs to scripts/ui/menu/render.lua)
-- rather than required, so this module stays pure and a spec can size its
-- sweep against the real numbers the renderer draws with instead of a
-- restated copy of them.
-- ---------------------------------------------------------------------

-- A list entry draws as `< NAME : VALUE >`. Everything but VALUE is fixed.
MoveEligibility.LIST_CHROME = #"<  :  >"

-- How many characters fit on one entry row before the SCREEN EDGE, which is
-- the hard limit -- text past it is not drawn. `column` is 1 or 2; the second
-- starts COLUMN_2_DX further right and is therefore the tighter of the two, so
-- a caller that cannot predict which column an entry lands in should size
-- against 2. (This measures to the screen edge, not to the next column: a
-- column-1 row wider than COLUMN_2_DX overlaps column 2 rather than being
-- clipped, and that overlap predates any of this.)
function MoveEligibility.column_chars(layout, column)
	local x = layout.BOX_LEFT + layout.ENTRY_X_INSET
	if column == 2 then x = x + layout.COLUMN_2_DX end
	return math.floor((layout.SCREEN_W - x) / layout.CHAR_W)
end

-- Characters left for the VALUE once the entry's own name and chrome are on.
function MoveEligibility.list_budget(layout, label, column)
	return MoveEligibility.column_chars(layout, column)
		- (#tostring(label or "") + MoveEligibility.LIST_CHROME)
end

-- The description line runs the full width from the entry inset.
function MoveEligibility.description_chars(layout)
	return MoveEligibility.column_chars(layout, 1)
end

-- ---------------------------------------------------------------------
-- The list-level entry point
-- ---------------------------------------------------------------------

--[[ Decorate a whole reversal list.

  `moves` and `names` are charMoves' own `reversals` / `reversal_names`,
  which are built in the same pass from the same table and are therefore
  index-aligned. THAT ALIGNMENT IS CHECKED RATHER THAN ASSUMED: dummyState
  carries a comment about the last time two views of this data skewed by a
  frame, and the symptom was a reversal silently not happening. Where the two
  disagree, the plain name is emitted with no mark and no description -- an
  undecorated entry, never a wrongly decorated one.

  `opts.motion_of` is optional: a function taking the move entry and returning
  a motion string or nil. A FUNCTION rather than a table so this module keeps
  its "no memory, no globals" property -- resolving a motion needs the live
  CHAR_ID, and the caller is the one already holding it. A `motion_of` that
  throws would take the whole menu down, so it is called through pcall and a
  failure degrades to no motion line, which is exactly what shipped before.

  Returns two tables:
    labels        a dense array, same length and order as `names`
    descriptions  sparse, index-keyed -- exactly the shape
                  `Widgets.list_menu_item`'s `_item_description` expects, so a
                  nil entry falls through to the list's default description
]]
function MoveEligibility.annotate(moves, names, ctx, opts)
	opts = opts or {}
	local labels, descriptions = {}, {}
	if type(names) ~= "table" then return labels, descriptions end
	moves = type(moves) == "table" and moves or {}

	for i = 1, #names do
		local name = names[i]
		local move = moves[i]
		if move and move.name == name then
			local motion
			if type(opts.motion_of) == "function" then
				local ok, got = pcall(opts.motion_of, move)
				motion = ok and got or nil
			end
			labels[i] = MoveEligibility.label(name, move.conditions, ctx, opts.budget)
			descriptions[i] = MoveEligibility.describe(
				name, move.conditions, ctx, opts.width, opts.side, motion)
		else
			labels[i] = MoveEligibility.clamp(name, opts.budget)
		end
	end
	return labels, descriptions
end

return MoveEligibility
