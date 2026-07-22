-- emu.registerafter body, moved out of vsav_training_master_script.lua.
-- recording is done after the frame, not before, to catch input from
-- playing macros.

local systemsModule = require './scripts/core/systems'
local hotkeyEvents   = require './scripts/core/hotkey-events'
local Safe           = require './scripts/core/safe'

local function frame()
	-- Pushed here, not from hooks/register-before.lua, deliberately:
	-- register-before.lua's own body returns early before a match
	-- begins, but stage-select.lua's Coin-watch (subscribed via
	-- hotkey-events.lua) specifically needs to fire *before* a match
	-- begins (char select). This hook runs every frame regardless of
	-- match state, so it's the shared point both the in-match
	-- (controller.lua) and pre-match (stage-select.lua) subscribers can
	-- rely on -- each one re-checks match_begun itself, same as their
	-- original gating did.
	hotkeyEvents.push()

	if globals.state.game_state.match_begun == false then
		return
	end

	systemsModule.registerAfter()
end

return function()
	Safe.call("register-after", frame)
end
