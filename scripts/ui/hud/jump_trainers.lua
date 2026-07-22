local util = require './scripts/utilities'
local S = require './scripts/i18n/strings'
local PlayerRoles = require './scripts/state/player-roles'

local function draw_jump_in_trainer()
	if globals.config.options.display_jump_in_trainer == true then
		gui.text(42, 195, S.hud.JUMP_IN_FRAMES_PREFIX)
		local copy_of_table = util.copytable(globals.stats.jump_in_frames)
		table.sort(copy_of_table, function (left, right) return left < right end)
		for i = #globals.stats.jump_in_frames, 1, -1 do
			local color = "#FFFFFF"
			if globals.stats.jump_in_frames[i] == copy_of_table[1] then color = "#00FF00" end
			if globals.stats.jump_in_frames[i] == copy_of_table[#copy_of_table] then
				color = "#FF0000"
			end
			gui.text(105 + ((#globals.stats.jump_in_frames - i) * 14), 195, globals.stats.jump_in_frames[i], color)
		end
	end
end

-- this function creates a counter that tracks how many short hops you can successfully do in a row
local function draw_short_hop_counter()
	if globals.config.options.display_short_hop_counter == true then
		-- short_hop_counter tracks the PLAYER's own short hops, so this
		-- gates on whoever's currently playing, not the dummy.
		local player_char = util.get_character(PlayerRoles.player().base)

		if  player_char ~= "Sasquatch"
		then
			return
		end

		local color = "#000000"
		local x = 161
		local y = 53
		local count = 0
		gui.rect(x, y, x+61, y+8, color)
		gui.text( x + 2, y + 1, S.hud.SHORT_HOPS_ZERO, "#FF0000")
		local copy_of_table = util.copytable(globals.stats.short_hop_counter)
		table.sort(copy_of_table, function (left, right) return left < right end)

		for i = #globals.stats.short_hop_counter, 1, -1 do
			if globals.stats.short_hop_counter[i] < 20 then
				gui.text( x + 2, y + 1, S.hud.SHORT_HOPS_PREFIX.. count + 1, "#00FF00")
				count = count + 1
			else
				return
			end
		end
	end
end

return {
	draw_jump_in_trainer = draw_jump_in_trainer,
	draw_short_hop_counter = draw_short_hop_counter,
}
