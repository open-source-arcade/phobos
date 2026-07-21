--[[
  emu.registerstart body, moved out of vsav_training_master_script.lua
  verbatim -- a real sequential pipeline (each step's return value gets
  stashed under a bespoke globals.* field name that later steps or other
  hooks depend on), not a bag of independent calls, so it stays one
  function rather than being forced into scripts/systems.lua's registry.
]]

local MemoryMap              = require './scripts/memory-map'
local rawStateServiceModule  = require './scripts/rawStateService'
local playerStateServiceModule = require './scripts/playerStateService'
local stateEvents            = require './scripts/state-events'
local dashTracker            = require './scripts/trackers/dash-tracker'
local jumpInTracker          = require './scripts/trackers/jump-in-tracker'
local pursuitTracker         = require './scripts/trackers/pursuit-tracker'
local pushblockTracker       = require './scripts/trackers/pushblock-tracker'
local attackTimingTracker    = require './scripts/trackers/attack-timing-tracker'
local guardInputTracker      = require './scripts/trackers/guard-input-tracker'
local autoguardModule        = require './scripts/autoguard'
local guardCancelModule      = require './scripts/guardCancel'
local util                   = require './scripts/utilities'
local configModule           = require './scripts/config'
local controllerModule       = require './scripts/controller'
local inpHistoryModule       = require './scripts/inputHistory'
local menuModule              = require './scripts/menu'
local charMovesModule        = require './scripts/charMoves'
local playerObject            = require './scripts/playerObject'
local stageSelectModule      = require './scripts/stage-select'
local frameDataModule        = require './scripts/framedata'
local cps2HitboxModule       = require './scripts/cps2-hitboxes'
local macroLuaModule          = require './scripts/macro'

return function()
	globals.modules.frameskipService.registerStart()
	rawStateServiceModule.registerStart()
	playerStateServiceModule.registerStart()

	-- state-events.lua's delta subjects must exist before any tracker
	-- subscribes to them.
	stateEvents.registerStart()
	dashTracker.registerStart()
	jumpInTracker.registerStart()
	pursuitTracker.registerStart()
	pushblockTracker.registerStart()
	attackTimingTracker.registerStart()
	guardInputTracker.registerStart()
	autoguardModule.registerStart()
	guardCancelModule.registerStart()

	util.load_training_data()
	globals.config.options = configModule.registerBefore()
	globals.ui.show_menu = false
	globals.modules.controllerModule = controllerModule.registerStart()
	globals.modules.util = util.registerStart()
	globals.modules.inpHistoryModule = inpHistoryModule.registerStart()
	globals.modules.inpHistoryModule.reset_inp_history_scroll()
	globals.modules.menuModule = menuModule.registerStart()
	globals.modules.getCharacter = util.get_character
	globals.modules.get_bishamon_ubk_ranges_by_char = charMovesModule.get_bishamon_ubk_ranges_by_char()

	player_objects = {
		playerObject.make_player_object(1, MemoryMap.P1_BASE, "P1"),
		playerObject.make_player_object(2, MemoryMap.P2_BASE, "P2")
	}
	P1 = player_objects[1]
	P2 = player_objects[2]
	stageSelectModule.registerStart()
	frameDataModule.registerStart(globals.config.options.mo_enable_frame_data)
	cps2HitboxModule.registerStart(globals)
	macroLuaModule.registerStart()
end
