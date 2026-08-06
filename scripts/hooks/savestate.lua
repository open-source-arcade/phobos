--[[
  savestate.registersave / savestate.registerload bodies, moved out of
  vsav_training_master_script.lua verbatim. The master script still owns
  the `if savestate.registersave and savestate.registerload then ... end`
  guard (registersave/registerload are unavailable in some emus) -- that's
  entry-level wiring, not hook logic, so it stays there.
]]

local macroLuaModule    = require 'scripts.vendor.macro'
local configModule      = require 'scripts.config'
local gameStateModule   = require 'scripts.state.gameState'
local dummyStateModule  = require 'scripts.state.dummyState'
local frameDataModule   = require 'scripts.trainers.framedata'
local vsavScriptModule  = require 'scripts.legacy.vsavscriptv2'
local cps2HitboxModule  = require 'scripts.state.cps2-hitboxes'
local snapshotHistory   = require 'scripts.state.snapshot-history'
local inputStreamModule = require 'scripts.state.input-stream'

local SavestateHooks = {}

function SavestateHooks.registerSave(slot)
	macroLuaModule.registerSave(slot)
end

function SavestateHooks.registerLoad(slot)
	globals.ui.show_menu = false
	globals.modules.controllerModule.enable_both_players()
	globals.config.options = configModule.registerBefore()
	gameStateModule.registerBefore()
	-- A load jumps the frame counter, so the retained window describes a
	-- timeline that no longer exists -- drop it rather than let a
	-- consumer diff across the seam, then seed the new first frame.
	snapshotHistory.reset()
	globals.state.dummy   = dummyStateModule.registerBefore()
		.get_dummy_state(snapshotHistory.slot(emu.framecount()))

	configModule.registerBefore()
	frameDataModule.registerLoad()
	vsavScriptModule.registerLoad(slot)
	cps2HitboxModule.registerLoad()
	macroLuaModule.registerLoad(slot)
	globals.state.dmg_calc.red_life = 0
	globals.state.dmg_calc.white_life = 0
	-- A load jumps the frame counter and restores an input state unrelated to
	-- the one before it, so the dedup anchor has to be dropped or the first
	-- genuine input after a load is suppressed as "unchanged".
	inputStreamModule.reset()
	globals.stats.last_dash_ended = nil
	globals.stats.last_dash_started = nil
	globals.stats.last_attack_started = nil
	globals.stats.last_attack_ended = nil
	globals.stats.p2_hit_or_block_begin = nil
	globals.stats.p2_hit_or_block_end = nil
end

return SavestateHooks
