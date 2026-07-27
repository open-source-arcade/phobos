-- emu.registerafter body, moved out of vsav_training_master_script.lua.
-- recording is done after the frame, not before, to catch input from
-- playing macros.

local systemsModule = require 'scripts.core.systems'
local hotkeyEvents   = require 'scripts.core.hotkey-events'
local Safe           = require 'scripts.core.safe'
local charSelect     = require 'scripts.state.char-select'
local allocProfiler  = require 'scripts.dev.alloc-profiler'
local P = allocProfiler.measure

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
	P("after.hotkeyEvents", hotkeyEvents.push)

	-- Same placement reasoning as hotkeyEvents.push(): the char-select
	-- driver does its work exactly when no match is live (forcing the
	-- return to CSS, walking the cursors, confirming), so it must tick
	-- before the match_begun gate. No-op while idle.
	P("after.charSelect", charSelect.tick)

	if globals.state.game_state.match_begun == false then
		return
	end

	P("after.systems", systemsModule.registerAfter)
end

return function()
	Safe.call("register-after", frame)
end
