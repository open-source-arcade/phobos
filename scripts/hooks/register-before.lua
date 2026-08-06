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
local macroTimingModule  = require 'scripts.state.macro-timing'
local rollingModule      = require 'scripts.trainers.rolling'
local controllerModule   = require 'scripts.core.controller'
local macroLuaModule     = require 'scripts.vendor.macro'
local playerObject       = require 'scripts.state.playerObject'
local neutralModule      = require 'scripts.trainers.dummyNeutral'
local autoguardModule    = require 'scripts.trainers.autoguard'
local guardCancelModule  = require 'scripts.trainers.guardCancel'
local throwTechModule    = require 'scripts.trainers.throwTech'
local inputStreamModule  = require 'scripts.state.input-stream'
local wakeupScenarioModule = require 'scripts.state.wakeup-scenario'
local stateEvents        = require 'scripts.core.state-events'
local stateCaptureModule = require 'scripts.core.state-capture'
local snapshotHistory    = require 'scripts.state.snapshot-history'
local allocProfiler      = require 'scripts.dev.alloc-profiler'

-- Named helpers so the profiled call sites above pass an existing
-- function rather than building a closure every frame (which would
-- allocate, and show up as the very churn being measured).
local function get_dummy_snapshot()
	return dummyStateModule.registerBefore()
		.get_dummy_state(snapshotHistory.slot(emu.framecount()))
end
local function read_player_vars_call()
	return playerObject.read_player_vars(player_objects[1], player_objects[2])
end
local Safe               = require 'scripts.core.safe'

-- The per-frame pipeline. Threads globals.state._input/dummy/macroLua etc.
-- between steps, so it can't be granularly isolated (a failed step's nil
-- output would cascade) -- instead the whole thing runs under Safe.call
-- (see the return below): a throw is caught + logged once and the frame is
-- skipped, but the script survives instead of the hook dying.
-- Per-call allocation attribution. `P` is a straight pass-through
-- (one boolean test) unless an alloc_profile() window is running, so
-- these wrappers can live in the hot path permanently -- which is the
-- point: the next time the heap sawtooths, the answer is one console
-- command away instead of a bespoke stub harness per module.
local P = allocProfiler.measure

local function frame()
	-- Advances (and auto-closes) any profiling window. Must run before the
	-- match_begun early-return below, or a window opened outside a match
	-- would never finish and would leave the GC stopped.
	allocProfiler.frame()
	P("gameState", gameStateModule.registerBefore)
	if globals.state.game_state.match_begun == false then
		return
	end
	P("sound", soundModule.registerBefore)
	-- `P("charMoves", charMovesModule.registerBefore)` used to sit here with its
	-- return value DISCARDED, and the identical call is made four lines down.
	-- charMoves.registerBefore is `return get_moves_obj()` -- pure, no side
	-- effect -- so the whole call was thrown away, and it is not cheap: it walks
	-- both players' full movelists twice and allocates ~7 tables, keyed on
	-- nothing but two character-id bytes.
	--
	-- It also DOUBLE-COUNTED itself in the profiler: P is allocProfiler.measure,
	-- so two calls under the same label reported twice the allocation charMoves
	-- actually costs. Anyone who profiled this frame was reading an inflated
	-- number for it.

	globals.config.options 		 = P("config", configModule.registerBefore)
	globals.state.pushboxes     = P("hitboxes.getPushboxes", cps2HitboxModule.getPushboxes)
	globals.state.char_moves    = P("charMoves", charMovesModule.registerBefore)
	-- Fill the frame's recycled history slot in place rather than building
	-- a fresh 99-key table (5.06 KB) every frame -- see snapshot-history.lua.
	-- current_frame is assigned a few lines down, so take the frame here.
	globals.state.dummy   		 = P("dummyState.snapshot", get_dummy_snapshot)
	globals.state.timers 		 = P("timers", timersModule.registerBefore)
	globals.state.current_frame = emu.framecount()

	globals.modules.util.disable_taunts()
	P("healthAndMeter", healthAndMeter.registerBefore)
	P("comboTracker", comboTrackerModule.registerBefore, globals.state.dummy)
	meterLockModule.set_instant_refill(1, globals.config.options.p1_instant_meter_refill)
	meterLockModule.set_instant_refill(2, globals.config.options.p2_instant_meter_refill)
	P("meterLock", meterLockModule.registerBefore)
	P("roundTimer", roundTimerModule.registerBefore, globals.config.options.infinite_time)
	P("hitboxes.registerBefore", cps2HitboxModule.registerBefore)
	P("vsavTestMenu", vsavTestMenuModule.registerBefore, globals.config.options.game_speed)
	-- IMMEDIATELY AFTER the speed is settled, so the key describes the regime
	-- the coming frame will actually run under rather than the previous one's.
	-- Macro rows are indexed by emulated frame, and a frame is one or two logic
	-- ticks depending on this byte -- so a take replayed at another speed lands
	-- on different game time, silently. This is what lets that be noticed.
	P("macroTiming", macroTimingModule.publish)
	P("rolling", rollingModule.roll)

	globals.state._input = P("controller", controllerModule.registerBefore)

	globals.ui.macroLua  = P("macroLua", macroLuaModule.registerBefore)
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
		P("stateEvents.push", stateEvents.push, globals.state.dummy)
		P("stateCapture.record", stateCaptureModule.record, globals.state.dummy)
	end

	P("playerObject.read_vars", read_player_vars_call)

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

	-- THE SCENARIO FILL, LAST, and the position is load-bearing rather than
	-- convenient. A fill policy writes EVERY bit of its player's input, releases
	-- included (scripts/state/fill-policy.lua:142-156), so wherever it sits it
	-- either clobbers or is clobbered -- and "which" would be decided by the
	-- order of two lines, which is the C++ input-ordering defect one layer up.
	--
	-- So it is placed where its decision can actually hold, and the decision
	-- itself is made by scripts/state/key-owner.lua rather than by this
	-- ordering: the policy WRITES over the dummy trainers above (a macro row
	-- explicitly opened at record time beats a standing menu default, and the
	-- displaced trainer is named and counted in the "VSAV Readout" tab), and it
	-- REFUSES on a player that MacroLua playback or a queued reversal sequence
	-- is already driving deliberately. Nothing loses silently either way.
	--
	-- Two comparisons and a return whenever no scenario is armed.
	P("wakeupScenario", wakeupScenarioModule.step_frame, globals.state._input)

	joypad.set(globals.state._input)

	-- Playback ending, and the deferred oracle rollout. Separate from
	-- step_frame because step_frame returns early once playback stops, and the
	-- transition it would then miss is exactly the one that produces a verdict.
	P("wakeupScenario.frame", wakeupScenarioModule.frame)

	inputStreamModule.registerBefore(globals.state._input)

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
