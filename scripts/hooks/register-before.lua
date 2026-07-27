--[[
  emu.registerbefore body, moved out of vsav_training_master_script.lua.
  This is the per-frame pipeline: controller input, dummy-neutral
  output, and several globals.* fields flow from one step into the next in
  a specific order, so -- like register-start.lua -- it stays one function
  rather than a generic registry.
]]

local gameStateModule    = require 'scripts.state.gameState'
local soundModule        = require 'scripts.trainers.sound'
local charMovesModule    = require 'scripts.state.charMoves'
local configModule       = require 'scripts.config'
local cps2HitboxModule   = require 'scripts.state.cps2-hitboxes'
local dummyStateModule   = require 'scripts.state.dummyState'
local timersModule       = require 'scripts.trainers.timers'
local util               = require 'scripts.utilities'
local healthAndMeter     = require 'scripts.trainers.healthAndMeter'
local comboTrackerModule = require 'scripts.trackers.combo-tracker'
local meterLockModule    = require 'scripts.trainers.meterLock'
local roundTimerModule   = require 'scripts.trainers.roundTimer'
local vsavTestMenuModule = require 'scripts.trainers.vsav-test-menu'
local rollingModule      = require 'scripts.trainers.rolling'
local controllerModule   = require 'scripts.core.controller'
local macroLuaModule     = require 'scripts.vendor.macro'
local playerObject       = require 'scripts.state.playerObject'
local neutralModule      = require 'scripts.trainers.dummyNeutral'
local autoguardModule    = require 'scripts.trainers.autoguard'
local guardCancelModule  = require 'scripts.trainers.guardCancel'
local throwTechModule    = require 'scripts.trainers.throwTech'
local inpHistoryModule   = require 'scripts.ui.inputHistory'
local stateEvents        = require 'scripts.core.state-events'
local stateCaptureModule = require 'scripts.core.state-capture'
local snapshotHistory    = require 'scripts.state.snapshot-history'
local Safe               = require 'scripts.core.safe'

-- The per-frame pipeline. Threads globals.state._input/dummy/macroLua etc.
-- between steps, so it can't be granularly isolated (a failed step's nil
-- output would cascade) -- instead the whole thing runs under Safe.call
-- (see the return below): a throw is caught + logged once and the frame is
-- skipped, but the script survives instead of the hook dying.
local function frame()
	gameStateModule.registerBefore()
	if globals.state.game_state.match_begun == false then
		return
	end
	soundModule.registerBefore()
	charMovesModule.registerBefore()

	globals.config.options 		 = configModule.registerBefore()
	globals.state.pushboxes     = cps2HitboxModule.getPushboxes()
	globals.state.char_moves    = charMovesModule.registerBefore()
	-- Fill the frame's recycled history slot in place rather than building
	-- a fresh 99-key table (5.06 KB) every frame -- see snapshot-history.lua.
	-- current_frame is assigned a few lines down, so take the frame here.
	globals.state.dummy   		 = dummyStateModule.registerBefore()
		.get_dummy_state(snapshotHistory.slot(emu.framecount()))
	globals.state.timers 		 = timersModule.registerBefore()
	globals.state.current_frame = emu.framecount()

	globals.modules.util.disable_taunts()
	healthAndMeter.registerBefore()
	comboTrackerModule.registerBefore(globals.state.dummy)
	meterLockModule.set_instant_refill(1, globals.config.options.p1_instant_meter_refill)
	meterLockModule.set_instant_refill(2, globals.config.options.p2_instant_meter_refill)
	meterLockModule.registerBefore()
	roundTimerModule.registerBefore(globals.config.options.infinite_time)
	cps2HitboxModule.registerBefore()
	vsavTestMenuModule.registerBefore(globals.config.options.game_speed)
	rollingModule.roll()

	globals.state._input = controllerModule.registerBefore()

	globals.ui.macroLua  = macroLuaModule.registerBefore()
	globals.ui.macroLua.setloop()

	if globals.config.options.display_pb_stats == false then
		globals.stats.total_pb_attempt_counter = {}
		globals.stats.successful_pb_counter = {}
	end

	-- The frame's snapshot was already recorded by snapshotHistory.slot()
	-- above (that IS the table globals.state.dummy points at), so the
	-- window is maintained by the ring itself -- no per-frame insert, no
	-- manual eviction, and no util.tablelength() walking 100 entries.
	if globals and globals.state.current_frame then
		stateEvents.push(globals.state.dummy)
		stateCaptureModule.record(globals.state.dummy)
	end

	playerObject.read_player_vars(player_objects[1], player_objects[2])

	if globals.ui.macroLua.playing == true then
		local macroLua_keys = globals.ui.macroLua.get_keytable()
		for k,v in pairs(macroLua_keys) do globals.state._input[k] = v end
	else
		local dummy_neutral_keys = neutralModule.registerBefore(globals.state._input)
		autoguardModule.registerBefore(dummy_neutral_keys, player_objects)
		guardCancelModule.registerBefore()
		throwTechModule.registerBefore(globals.state._input)
	end

	globals.modules.controllerModule.process_pending_input_sequence(player_objects[1], globals.state._input)
	globals.modules.controllerModule.process_pending_input_sequence(player_objects[2], globals.state._input)

	joypad.set(globals.state._input)

	inpHistoryModule.registerBefore(globals.state._input)

	-- Charge-move detection research notes (unused today, kept for reference):
	-- VerticalCharge value lives at PL1/PL2 + 0x33E & 0x34E. A successful
	-- charge is a WORD >= 0x3C; there's also a word at +0x33C/+0x34C that
	-- starts at 0x3C and counts down to 0x00 as a second charge-progress
	-- check.
	-- Horizontal Charge State Address = 0xFF8740, where 0x02 = charging and
	-- 0x04 = charge complete. Vertical Charge State Address =
	-- 0xFF8738 & 0xFF8748, same 0x02/0x04 meaning.
end

return function()
	Safe.call("register-before", frame)
end
