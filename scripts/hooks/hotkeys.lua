-- input.registerhotkey registrations, moved out of
-- vsav_training_master_script.lua (since extended with the state-capture
-- toggle on hotkey 2).

local MemoryMap = require './scripts/state/memory-map'
local stateCapture = require './scripts/core/state-capture'

local Hotkeys = {}

function Hotkeys.registerAll()
	input.registerhotkey(5, function()
		print("=======RESETTING======")
	end)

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
end

return Hotkeys
