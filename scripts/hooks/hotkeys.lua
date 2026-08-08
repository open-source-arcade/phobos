-- input.registerhotkey registrations, moved out of
-- vsav_training_master_script.lua (since extended with the state-capture
-- toggle on hotkey 2).

local MemoryMap = require 'scripts.state.memory-map'
local stateCapture = require 'scripts.core.state-capture'
local wakeupScenario = require 'scripts.state.wakeup-scenario'

local Hotkeys = {}

-- SLOT 5 IS FREE, and it is free on purpose rather than by omission.
-- Until 2026-08-08 it was registered to a handler whose entire body was
-- `print("=======RESETTING======")` -- it reset nothing. A registered hotkey
-- that prints is worse than an unregistered one: `input.gethotkey(5)` reports
-- it as `registered`, so scripts/core/hotkey-bindings.lua would have offered
-- it on a help screen as a thing you can press, and Alt+5 would have appeared
-- to work while doing nothing at all.
--
-- Slot 5 is the next free slot for a new action (1-4, 6 and 7 are taken
-- below; input.registerhotkey accepts 1..9 --
-- fbneo-rr/src/burner/lua/lua_input.cpp:27).
function Hotkeys.registerAll()
	input.registerhotkey(4, function()
		-- Return to char select
		globals.ui.show_menu = false
		memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
		globals.stats.airdash_heights = {}
		globals.stats.time_between_dashes = {}
		globals.stats.dash_length_frames = {}
		globals.stats.short_hop_counter = {}
		globals.stats.time_between_dash_start_attack_start = {}
		globals.stats.time_between_attack_end_dash_start = {}
		globals.stats.frames_between_attacks = {}
		globals.stats.jump_in_frames = {}
		globals.stats.total_pb_attempt_counter = {}
		globals.stats.successful_pb_counter = {}
		globals.ui.last_fd = ""
	end)

	input.registerhotkey(3, function()
		globals.ui.macroLua.toggleloop()
	end)

	input.registerhotkey(1, function()
		globals.modules.menuModule.togglemenu()
	end)

	input.registerhotkey(2, function()
		stateCapture.toggle() -- record globals.state.dummy to a test fixture
	end)

	-- THE SCENARIO FEATURE. Slots 6 and 7 were the first free ones (1-5 are
	-- taken above; input.registerhotkey accepts 1..9 --
	-- fbneo-rr/src/burner/lua/lua_input.cpp:27).
	--
	-- A HOTKEY RATHER THAN A MENU ITEM, for now and on purpose: this is reachable
	-- today without a menu entry, and a menu entry can be added beside it later
	-- without moving anything. Both would call the same two functions.
	--
	-- Everything either one does is published to the "VSAV Readout" tab under
	-- the group "Scenario" -- including every refusal -- so a press that does
	-- nothing says why rather than looking like a dead key.
	input.registerhotkey(6, function()
		wakeupScenario.arm()
	end)

	-- ASK THE ORACLE: which input would have changed the outcome, answered
	-- bit-exactly by re-simulating the take. NOT a per-frame surface -- a rollout
	-- is capped at ~200 steps, has no closed-loop control, and is only well-posed
	-- from the take's own anchor, which macro.seek(0) restores at a frame
	-- boundary. So it is requested here and performed by the frame hook at the
	-- next rest point, which visibly moves the machine back to the situation.
	input.registerhotkey(7, function()
		wakeupScenario.ask_oracle()
	end)
end

return Hotkeys
