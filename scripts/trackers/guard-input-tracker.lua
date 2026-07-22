--[[
  player_objects[N].flip_input/started_guarding/guard_ended, split out of
  playerObject.lua's read_player_vars. Real cross-file contract --
  controller.lua reads flip_input every frame, guardCancel.lua reads
  started_guarding/guard_ended off whichever player is currently the
  defender (globals.ui.controlling_p1-aware, fixed alongside this).
  reactive.lua Signal/Stream calls fire subscriber callbacks
  synchronously, and state-events.lua is pushed from the same point in
  hooks/register-before.lua's pipeline last_dummy_dict used to be
  populated at, so these still land on player_objects[N] before
  guardCancel.lua/autoguard.lua/controller.lua run later in the same
  frame -- same timing as before this refactor.

  Tracked symmetrically for both players (not just P2) so guardCancel.lua
  can read the correct one regardless of who's currently the dummy.

  player_objects[2].p2_trigger_reversal (fed by p2_reversal_frame) is not
  reproduced here -- confirmed write-only dead code, dropped rather than
  carried forward.
]]

local StateEvents = require './scripts/core/state-events'

local GuardInputTracker = {}

function GuardInputTracker.registerStart()
	StateEvents.deltas["p1_facing"]:subscribe(function(delta)
		player_objects[1].flip_input = delta.current == "right"
	end)

	StateEvents.deltas["p2_facing"]:subscribe(function(delta)
		player_objects[2].flip_input = delta.current == "right"
	end)

	StateEvents.deltas["p1_guarding"]:subscribe(function(delta)
		player_objects[1].started_guarding = (delta.current == true and delta.previous == false)
	end)

	StateEvents.deltas["p2_guarding"]:subscribe(function(delta)
		player_objects[2].started_guarding = (delta.current == true and delta.previous == false)
	end)

	StateEvents.deltas["p1_pushback_timer"]:subscribe(function(delta)
		player_objects[1].guard_ended = (delta.previous and delta.previous > 0 and delta.current == 0)
	end)

	StateEvents.deltas["p2_pushback_timer"]:subscribe(function(delta)
		player_objects[2].guard_ended = (delta.previous and delta.previous > 0 and delta.current == 0)
	end)
end

return GuardInputTracker
