--[[
  emu.registerstart body, moved out of vsav_training_master_script.lua
  verbatim -- a real sequential pipeline (each step's return value gets
  stashed under a bespoke globals.* field name that later steps or other
  hooks depend on), not a bag of independent calls, so it stays one
  function rather than being forced into scripts/systems.lua's registry.
]]

local MemoryMap              = require 'scripts.state.memory-map'
local rawStateServiceModule  = require 'scripts.state.rawStateService'
local playerStateServiceModule = require 'scripts.state.playerStateService'
local stateEvents            = require 'scripts.core.state-events'
local dashTracker            = require 'scripts.trackers.dash-tracker'
local jumpInTracker          = require 'scripts.trackers.jump-in-tracker'
local pursuitTracker         = require 'scripts.trackers.pursuit-tracker'
local pushblockTracker       = require 'scripts.trackers.pushblock-tracker'
local attackTimingTracker    = require 'scripts.trackers.attack-timing-tracker'
local guardInputTracker      = require 'scripts.trackers.guard-input-tracker'
local gcEventTracker         = require 'scripts.trackers.gc-event-tracker'
local autoguardModule        = require 'scripts.trainers.autoguard'
local guardCancelModule      = require 'scripts.trainers.guardCancel'
local util                   = require 'scripts.utilities'
local configModule           = require 'scripts.config'
local controllerModule       = require 'scripts.core.controller'
local inpHistoryModule       = require 'scripts.ui.inputHistory'
local menuModule              = require 'scripts.ui.menu'
local charMovesModule        = require 'scripts.state.charMoves'
local playerObject            = require 'scripts.state.playerObject'
local stageSelectModule      = require 'scripts.ui.stage-select'
local frameDataModule        = require 'scripts.trainers.framedata'
local cps2HitboxModule       = require 'scripts.state.cps2-hitboxes'
local macroLuaModule          = require 'scripts.vendor.macro'
local phaseFeed              = require 'scripts.state.phase-feed'
local wakeupStrip             = require 'scripts.ui.wakeup-strip'
local wakeupCoach             = require 'scripts.state.wakeup-coach'

return function()
	globals.modules.frameskipService.registerStart()
	rawStateServiceModule.registerStart()
	playerStateServiceModule.registerStart()

	-- The PHASE model -- attacker, defender and downed -- published to
	-- fbneo-rr's timeline panel (Alt+L). It subscribes to the frameskip service
	-- above rather than hooking the tick address itself: the Lua hook table
	-- holds ONE function per address, so a second registerexec on
	-- MAIN_LOOP_POST_DISPATCH would replace the service that everything else
	-- here depends on.
	--
	-- Returns nil on a build without the vsav.* bridge, which is the normal
	-- case for stock FBNeo; the panel then keeps drawing its own block model and
	-- nothing else notices.
	phaseFeed.attach()
	-- The in-game surface for the same segment stream the panel gets. It reads
	-- what the feed published rather than the model directly, so the two cannot
	-- drift apart -- a strip disagreeing with the panel would be a bug nobody
	-- could see was a bug.
	wakeupStrip.attach()
	-- Judges the wakeup input against the model's actionable tick and hands the
	-- answer to the strip. Per TICK, not per frame: the verdict is in ticks, and
	-- at turbo a frame is one or two of them.
	wakeupCoach.attach()

	-- state-events.lua's delta subjects must exist before any tracker
	-- subscribes to them.
	stateEvents.registerStart()
	dashTracker.registerStart()
	jumpInTracker.registerStart()
	pursuitTracker.registerStart()
	pushblockTracker.registerStart()
	attackTimingTracker.registerStart()
	guardInputTracker.registerStart()
	gcEventTracker.registerStart()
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
