local MemoryMap = require './scripts/memory-map'
local S = require './scripts/strings'
local StateEvents = require './scripts/state-events'

local function maybe(x)
	if 100 * math.random() < x then
		return true
	else
		return false
	end
end
local function shouldGC()
	local GC_freq_value = globals.config.options.gc_freq
    local function maybe(x) 
        if 100 * math.random() < x then 
            return true
        else 
            return false
        end  
    end    

	local should_GC = false

	if GC_freq_value == 0x2 then
        should_GC = maybe(35)
    elseif GC_freq_value == 0x3 then
        should_GC = maybe(50)
	elseif GC_freq_value == 0x4 then
		should_GC = maybe(65)
	elseif GC_freq_value == 0x5 then
        should_GC = true
    elseif GC_freq_value == 0x1 then
		should_GC = false
    end

    return should_GC
end
local function run_one_frame_special(defender_num, defender_prefix)
	-- 1f specials/supers
	-- Allocate the strength at 0xFF8502, where
	-- 0x00 = Light, 0x02 = Medium, 0x04 = Heavy & 0x06 = ES
	-- Allocate the specific move at 0xFF8506 - see tweets per character
	-- Write WORD at FF8406 to value 0x0E00
	-- Add dark force reversals using this ram address 0x110
	local move_value = globals.state.dummy[defender_prefix.."_char_specific_reversal"].value
	local move_strength = globals.state.dummy[defender_prefix.."_reversal_strength"]
	memory.writebyte(MemoryMap.addr(defender_num, MemoryMap.Player.INCOMING_MOVE_STRENGTH), move_strength)
	memory.writebyte(MemoryMap.addr(defender_num, MemoryMap.Player.INCOMING_MOVE_VALUE), move_value)
	-- whenever strength is es or ex then specify pallete effect
	-- 0x14E 	Palette Effects & Curse , ES/EX, etc
	-- ES Value is 1E
	-- EX Value is 1C
	-- if move_strength == 0x06 then
	-- 	memory.writebyte(0xFF8800 + 0x14E , 0x1E)
	-- end
	-- if isEX then
	-- 	memory.writebyte(0xFF8800 + 0x14E , 0x1C)
	-- elseif move_strength == 0x06 then
	-- 	memory.writebyte(0xFF8800 + 0x14E , 0x1E)
	-- end
	-- -- Write WORD at FF8406 to value 0x0E00
	memory.writeword(MemoryMap.addr(defender_num, MemoryMap.Player.ACTION_SUB_STATE), 0x0E00)
	memory.writebyte(MemoryMap.Unconfirmed.GUARD_CANCEL_MYSTERY_FLAG, 0x0C)
end
local util = require "./scripts/utilities"
local frameStartedGuarding = 0
local frameEndedGuarding = 0
local wasJustGuarding = false

-- wasJustGuarding is a latch, not a plain edge-detector: it goes true
-- the moment the defender's block-stun timer is nonzero *and* it wasn't
-- already latched, and stays true until something else resets it
-- (should_counter firing, elsewhere in this file). That's not quite
-- "reset on falling edge" (a later frame could re-latch true while the
-- timer's still nonzero, if wasJustGuarding got reset in between) so
-- this reads delta.current directly rather than diffing against
-- .previous, preserving the exact original per-frame condition, just
-- moved into a subscription instead of guardCancelCheck's own body.
-- Two subscriptions because the defender can be either player depending
-- on globals.ui.controlling_p1, same pattern as this file's/autoguard
-- .lua's other controlling_p1-aware subscriptions.
local function registerStart()
	-- delta.current is nil (not 0) on the immediate synchronous fire
	-- BehaviorSubject:subscribe() does at registration time, before any
	-- frame has run -- in Lua, nil ~= 0 is true, so checking just
	-- `delta.current ~= 0` would incorrectly latch wasJustGuarding true
	-- at boot (and then crash on globals.state.game_state.cur_frame,
	-- which is also still nil at that point). Explicit nil guard avoids
	-- both. Same class of bug as rx checkpoint 1's fix.
	StateEvents.deltas["p1_block_stun_timer"]:subscribe(function(delta)
		if
			not globals.ui.controlling_p1 and
			wasJustGuarding == false and
			delta.current ~= nil and
			delta.current ~= 0 and
			globals.state.game_state
		then
			wasJustGuarding = true
			frameStartedGuarding = globals.state.game_state.cur_frame
		end
	end)

	StateEvents.deltas["p2_block_stun_timer"]:subscribe(function(delta)
		if
			globals.ui.controlling_p1 and
			wasJustGuarding == false and
			delta.current ~= nil and
			delta.current ~= 0 and
			globals.state.game_state
		then
			wasJustGuarding = true
			frameStartedGuarding = globals.state.game_state.cur_frame
		end
	end)
end

local function guardCancelCheck(run_dummy_input, macroLua_funcs)
	-- This is the randomness check i.e. "should happen 0%-100% of the time"
	local should_perform = shouldGC()
	if not should_perform then return {} end

	if 
		not last_dummy_dict or
		not last_dummy_dict[globals.state.current_frame] or
		not last_dummy_dict[globals.state.current_frame - 1]
	then
		return {} 
	end

	-- Guard-cancel training targets whichever player is currently the
	-- dummy -- the human plays the other one, toggled at runtime via
	-- globals.ui.controlling_p1 (same convention autoguard.lua/
	-- dummyNeutral.lua use). Previously hardcoded to P2 always; fixed
	-- so switching control actually retargets this whole function.
	local defender_num = globals.ui.controlling_p1 and 2 or 1
	local defender_prefix = "p"..defender_num
	local _defender = player_objects[defender_num]

	local current = last_dummy_dict[globals.state.current_frame]
	local prev    = last_dummy_dict[globals.state.current_frame - 1]
	local state_minus_2  = last_dummy_dict[globals.state.current_frame - 2]
	local state_minus_3  = last_dummy_dict[globals.state.current_frame - 3]
	local delay = globals.config.options.gc_delay
	local delay_type = "delay_before"
	local _stick
	local _button
	-- wasJustGuarding's rising-edge/latch logic moved to registerStart's
	-- reactive subscriptions above (KNOWN_ISSUES #2 resolved: the
	-- stride-based address is confirmed correct, tracked via
	-- state-events.lua instead of a bespoke local read here).
	local use_true_reversal = globals.config.options.true_reversal
	local true_reversal = prev[defender_prefix.."_reversal_frame"] and not current[defender_prefix.."_reversal_frame"]
	local bulletproof_reversal = current[defender_prefix.."_reversal"] > 0 and prev[defender_prefix.."_reversal"] == 0 and
									(prev[defender_prefix.."_status_1"] == "Hurt or Block" or state_minus_2[defender_prefix.."_status_1"] == "Hurt or Block")

	local should_reversal = false
	if use_true_reversal and true_reversal then should_reversal = true end
	if not use_true_reversal and bulletproof_reversal then should_reversal = true end

	local should_counter = false
	local counter_condition = _defender.guard_ended and wasJustGuarding == true
	-- BUG FIX: frameEndedGuarding was declared and read (used below to
	-- time the 'counter' guard-action's input) but never assigned
	-- anywhere, permanently 0. Set here, mirroring exactly how
	-- frameStartedGuarding gets set the moment its own trigger condition
	-- becomes true.
	if counter_condition then
		frameEndedGuarding = globals.state.game_state.cur_frame
	end
	if use_true_reversal and counter_condition and should_reversal then should_counter = true end
	if not use_true_reversal and counter_condition then should_counter = true end


	if globals.state.dummy.guard_action == 'none' then
		return {}
	elseif 	globals.config.options.gc_freq == 0 then
		emu.message(S.guard_cancel.NO_FREQUENCY_SET)
		return {}
	elseif globals.state.dummy.guard_action == 'gc' then
		if _defender.started_guarding then 
			_defender.counter.attack_frame = globals.state.current_frame
			_stick = "DPF"
			_button = globals.state.dummy.gc_button
			_defender.counter.sequence = globals.modules.controllerModule.make_input_sequence(_stick, _button, delay_type, delay)
		else
			_defender.counter.sequence = nil
		end

	elseif globals.state.dummy.guard_action == 'pb' then
		if _defender.started_guarding then 
			_defender.counter.attack_frame = globals.state.current_frame
			_stick = "PB-"..globals.state.dummy.pb_type
			_button = ""
			_defender.counter.sequence = globals.modules.controllerModule.make_input_sequence(_stick, _button, delay_type, delay)
		else
			_defender.counter.sequence = nil
		end
	elseif globals.state.dummy.guard_action ==  'recording on pushblock' then
		if _defender.started_guarding then 
			_defender.counter.attack_frame = globals.state.current_frame
			_stick = "PB-"..globals.state.dummy.pb_type_rec
			_button = ""
			_defender.counter.sequence = globals.modules.controllerModule.make_input_sequence(_stick, _button, delay_type, delay)
		else
			_defender.counter.sequence = nil
		end
		if should_reversal then 
			if not globals.ui.macroLua.playing then  
				globals.ui.macroLua.playcontrol()
			end
		else
			-- _defender.counter.sequence = nil
			-- _defender.pending_input_sequence = nil
		end

	elseif globals.state.dummy.guard_action == 'counter' then
		if should_counter then
			_defender.counter.attack_frame = frameEndedGuarding
			_stick = globals.state.dummy.counter_attack_stick
			_button = globals.state.dummy.counter_attack_button
			_defender.counter.sequence = globals.modules.controllerModule.make_input_sequence(_stick, _button, delay_type, delay)
			wasJustGuarding = false
		else
			_defender.counter.sequence = nil
		end
	elseif globals.state.dummy.guard_action == "recording on counter" then
		-- Used to have its own second copy of the wasJustGuarding
		-- latch-check here (with a bug: it referenced an undeclared
		-- block_stun_timer global, always nil, decoupling it from real
		-- block-stun state). Redundant now regardless of that bug --
		-- registerStart's subscriptions run this same check every frame,
		-- for every guard_action mode, not just this one.
		if should_counter then
			if not globals.ui.macroLua.playing then  
				globals.ui.macroLua.playcontrol()
			end
			wasJustGuarding = false
		else
			_defender.counter.sequence = nil
			_defender.pending_input_sequence = nil
		end

	elseif globals.state.dummy.guard_action == 'reversal' then
		if should_reversal then
			_defender.counter.attack_frame = globals.state.current_frame
			_stick = globals.state.dummy.counter_attack_stick
			_button = globals.state.dummy.counter_attack_button
			_defender.counter.sequence = globals.modules.controllerModule.make_input_sequence(_stick, _button, delay_type, delay)
		else
			_defender.counter.sequence = nil
		end

	elseif globals.state.dummy.guard_action == 'recording on reversal' then
		if should_reversal then 
			if not globals.ui.macroLua.playing then  
				globals.ui.macroLua.playcontrol()
			end
		else
			_defender.counter.sequence = nil
			_defender.pending_input_sequence = nil
		end
	elseif globals.state.dummy.guard_action == 'Character Specific Reversal' then
		if should_reversal then 
			print(S.guard_cancel.DEBUG_ONE_FRAME_SPECIAL_REV)
			run_one_frame_special(defender_num, defender_prefix)
		else
			_defender.counter.sequence = nil
		end
	elseif globals.state.dummy.guard_action == 'Character Specific Counter' then
		if should_counter then 
			print(S.guard_cancel.DEBUG_ONE_FRAME_SPECIAL_COUNTER)
			run_one_frame_special(defender_num, defender_prefix)
		else
			_defender.counter.sequence = nil
		end
	else 
		return {}
	end


	if _defender.counter.sequence then
		local _frames_remaining = _defender.counter.attack_frame - globals.state.current_frame
		if _debug then
		  print(_frames_remaining)
		end
		if _frames_remaining <= (#_defender.counter.sequence + 1) then
		  if _debug then
			print(frame_number..S.guard_cancel.DEBUG_QUEUE_CA_SUFFIX)
		  end
		  globals.modules.controllerModule.queue_input_sequence(_defender, _defender.counter.sequence)
		  _defender.counter.sequence = nil
		  _defender.counter.attack_frame = -1
		end
	end
end

local guardCancelModule = {
	["registerStart"] = registerStart,
	["registerBefore"] = function(run_dummy_input, macroLua_funcs)
        return guardCancelCheck(run_dummy_input, macroLua_funcs)
    end
}
return guardCancelModule