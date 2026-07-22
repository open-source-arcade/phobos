--[[
  Frame-cadence dummy-state delta bus, replacing the hand-rolled
  current/prev diffing that used to live in playerObject.lua's
  read_player_vars. Trackers under scripts/trackers/ subscribe to these
  instead of each re-deriving their own current/prev comparison.

  Deliberately NOT built on rawStateService.lua's existing
  exposed_deltas/exposed_deltas_p2 (dash/attack/crouch/air): those are
  fed from dummy_state_service_updater on the frameskip-tick cadence, a
  different cadence than last_dummy_dict's per-emu.registerbefore-frame
  cadence the trackers below replace. Reusing that system would silently
  change trainer precision. This bus is pushed once per frame from
  hooks/register-before.lua, at the same point last_dummy_dict is
  populated -- same trigger, same precision as before this refactor.

  last_dummy_dict itself is untouched and still populated exactly as
  before -- guardCancel.lua reads frame-2/frame-3 lookback from it
  directly (not just prev-frame deltas), so it stays the raw historical
  store. This bus is the trackers' source instead, not a replacement for
  the dict.
]]

local Reactive = require './scripts/core/reactive'

local frame_producer = Reactive.Stream.new(100)
local latest_snapshot = nil

-- The dummy-state fields read_player_vars used to hand-diff, plus later
-- additions for other trackers. (p2_reversal_frame was dropped from the
-- original 13: its only consumer, player_objects[2].p2_trigger_reversal,
-- was write-only dead code, confirmed via grep across every file before
-- that refactor. p2_is_attacking added later for autoguard.lua's
-- attacker-side reset detection. p1_block_stun_timer/p2_block_stun_timer
-- added later for guardCancel.lua's wasJustGuarding, once
-- dummyState.lua's p2 copy was corrected to the confirmed-right
-- stride-based address -- see memory-map.lua KNOWN_ISSUES #2. p2_is_dashing/
-- p2_in_air added for dash-tracker.lua/attack-timing-tracker.lua/
-- jump-in-tracker.lua's PlayerRoles bidirectionality -- both fields already
-- existed in dummyState.lua's snapshot, just weren't tracked here yet.
-- p2_tech_hit is a genuinely new dummyState.lua field (no existing
-- p2 copy to just wire in), added for pushblock-tracker.lua's
-- bidirectionality -- see that file for what "tech_hit" actually means.)
local TRACKED_FIELDS = {
	"p1_facing", "p2_facing",
	"p1_pursuit_ok", "p2_pursuit_ok",
	"p1_guarding", "p2_guarding",
	"p1_pushback_timer", "p2_pushback_timer",
	"p1_is_dashing", "p2_is_dashing",
	"p2_is_blocking_or_hit", "p1_in_air", "p2_in_air",
	"p1_is_blocking_or_hit", "p1_tech_hit", "p2_tech_hit",
	"p1_is_attacking", "p2_is_attacking",
	"p1_block_stun_timer", "p2_block_stun_timer",
}

local StateEvents = {
	deltas = {},
}

-- Called once per frame from hooks/register-before.lua, right where
-- last_dummy_dict[current_frame] is also set.
function StateEvents.push(dummy_state)
	latest_snapshot = dummy_state
	frame_producer(dummy_state)
end

-- Full current-frame dummy-state snapshot, for the few tracker cases that
-- need a second field's *current* value alongside a transition on a
-- different field (e.g. jump-in-tracker checking current.p1_in_air when
-- p2_is_blocking_or_hit just went true). Per-field delta subjects only
-- carry current/previous for their own key.
function StateEvents.latest()
	return latest_snapshot
end

-- Called once at emu.registerstart, after frame_producer exists but
-- before any frame has been pushed (matches the timing
-- rawStateService.lua's own exposed_deltas registration already uses).
function StateEvents.registerStart()
	for _, key in ipairs(TRACKED_FIELDS) do
		StateEvents.deltas[key] = Reactive.delta(frame_producer, key)
	end
end

return StateEvents
