-- emu.registerafter body, moved out of vsav_training_master_script.lua.
-- recording is done after the frame, not before, to catch input from
-- playing macros.

local systemsModule = require 'scripts.core.systems'
local hotkeyEvents   = require 'scripts.core.hotkey-events'
local Safe           = require 'scripts.core.safe'
local charSelect     = require 'scripts.state.char-select'
local vsavTestMenu   = require 'scripts.trainers.vsav-test-menu'
local allocProfiler  = require 'scripts.dev.alloc-profiler'
local videoPublish   = require 'scripts.state.video.publish'
local videoLayers    = require 'scripts.trainers.vsav-video-layers'
local hudElements    = require 'scripts.trainers.vsav-hud-elements'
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

	-- Same placement reasoning again, and it is load-bearing rather than
	-- tidy: the test-menu settings this asserts are consumed at match INIT
	-- (difficulty, bats) and during character select (auto-guard
	-- free-select), both of which happen on the far side of the gate below.
	-- Asserting them from register-before would always be one match late.
	-- It gates itself on GamePhase, so it is silent outside a match/CSS --
	-- including inside the cabinet's own test menu, which it must not fight.
	P("after.vsavTestMenu", vsavTestMenu.registerAfter, globals.config.options)

	-- Same placement reasoning as the three above: the readout covers the
	-- character-select screen as well as a match, so it must tick on both
	-- sides of the gate below. Without this call the "VSAV Readout" tab
	-- correctly reports that nothing has published to it, which is a true
	-- statement and a useless panel.
	P("after.videoReadout", videoPublish.tick)

	-- Above the match_begun gate for the same reason as the four above, and
	-- one of its own: a player who hides the stage art wants it hidden on
	-- character select and between rounds too, not only once a match is
	-- live. Unlike the test-menu settings there is no phase to respect --
	-- this writes the EMULATOR's nBurnLayer and no emulated memory at all,
	-- so there is no cabinet menu to fight and no match state to disturb.
	-- Silent (and returns 0) while both menu entries sit at Game Default.
	P("after.videoLayers", videoLayers.registerAfter, globals.config.options)

	-- The per-element HUD rows, and they are a DIFFERENT KIND of toggle from
	-- the layer rows above -- they write emulated memory, because
	-- `[MEASURED 2026-08-06]` no renderer-side mask cuts the HUD finer than
	-- "every object". docs/hud-elements-decoded.md.
	--
	-- This call writes NOTHING itself. It only decides what a mid-frame
	-- memory.hookexec will do and arms or disarms that hook, because the game
	-- builds its HUD sprite list AND consumes it inside one emulated frame --
	-- so a write from here would be overwritten before anything read it.
	-- Above the match_begun gate for the same reason as videoLayers: a player
	-- who hid the name plates wants them hidden between rounds too. The hook
	-- is not installed at all until a row leaves Game Default.
	P("after.hudElements", hudElements.registerAfter, globals.config.options)

	if globals.state.game_state.match_begun == false then
		return
	end

	P("after.systems", systemsModule.registerAfter)
end

return function()
	Safe.call("register-after", frame)
end
