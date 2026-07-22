local util = require './scripts/utilities'
local S = require './scripts/i18n/strings'
local PlayerRoles = require './scripts/state/player-roles'

local function draw_airdash_trainer()
	if globals.config.options.display_airdash_trainer == true then
		-- airdash_heights tracks the PLAYER's own airdashes, so this gates
		-- on whoever's currently playing, not the dummy.
		local player_char = util.get_character(PlayerRoles.player().base)

		if player_char ~= "Q-Bee" and player_char ~= "Zabel" and player_char ~= "Lei-Lei" and player_char ~= "Jedah" then
			return
		end

		local copy_of_table = util.copytable(globals.stats.airdash_heights)
		table.sort(copy_of_table, function (left, right) return left < right end)

		local base_airdash = 50
		local average = 0

		for _,item in pairs(globals.stats.airdash_heights) do average = average + item end
		average = average / #globals.stats.airdash_heights
		if tostring(average) == "-nan(ind)"  then average = 0 end
		gui.text(10, base_airdash , S.hud.IAD_HEIGHT_AVG_PREFIX.. math.floor(average))
		for i = #globals.stats.airdash_heights, 1, -1 do
			local color = "#FFFFFF"
			if globals.stats.airdash_heights[i] == copy_of_table[1] then color = "#00FF00" end
			if globals.stats.airdash_heights[i] == copy_of_table[#copy_of_table] then
				color = "#FF0000"
			end
			gui.text(10, base_airdash + 10 + ((#globals.stats.airdash_heights - i) * 10), globals.stats.airdash_heights[i], color)
		end
	end
end

return draw_airdash_trainer
