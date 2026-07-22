local MemoryMap = require './scripts/state/memory-map'
local util = require './scripts/utilities'
local S = require './scripts/i18n/strings'
local Layout = require './scripts/ui/hud/layout'

-- This function checks the frame gaps between a character recovering from hit or block and the next hit or block
local function frame_trap_trainer()
	if globals.config.options.display_frame_trap_trainer == true then

		local copy_of_table = util.copytable(globals.stats.frames_between_attacks)
		table.sort(copy_of_table, function (left, right) return left < right end)

		local x_location = memory.readdword(MemoryMap.addr(1, MemoryMap.Player.X_POS))

		if x_location < Layout.screen_midpoint then
			gui.text(310, 50 , S.hud.FRAME_GAP_HEADER)
		else
			gui.text(10, 50 , S.hud.FRAME_GAP_HEADER)
		end
		for i = #globals.stats.frames_between_attacks, 1, -1 do
			local color = "#FFFFFF"
			if globals.stats.frames_between_attacks[i] == copy_of_table[1] then color = "#00FF00" end
			if globals.stats.frames_between_attacks[i] == copy_of_table[#copy_of_table] then
				color = "#FF0000"
			end
			if x_location < Layout.screen_midpoint then
				gui.text(310, 60 + ((#globals.stats.frames_between_attacks - i) * 10), globals.stats.frames_between_attacks[i], color)
			else
				gui.text(10, 60 + ((#globals.stats.frames_between_attacks - i) * 10), globals.stats.frames_between_attacks[i], color)
			end
		end
	end
end

return frame_trap_trainer
