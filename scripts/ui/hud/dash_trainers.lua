local MemoryMap = require './scripts/state/memory-map'
local util = require './scripts/utilities'
local S = require './scripts/i18n/strings'
local Layout = require './scripts/ui/hud/layout'

-- This function shows you the length of dashes in frames, and for sasquatch tells you if you got a short or long hop
local function draw_dash_length_trainer()
	if globals.config.options.display_dash_length_trainer == true then
		local p1_char = util.get_character(MemoryMap.P1_BASE)
		local copy_of_table = util.copytable(globals.stats.dash_length_frames)

		table.sort(copy_of_table, function (left, right) return left < right end)

		local base_x = Layout.base_x_calc(30, 0, globals.config.options.display_dash_interval_trainer, globals.config.options.display_dash_attack_cancel_trainer, globals.config.options.display_attack_dash_gap_trainer, 335)

		gui.text(base_x, 50 , S.hud.DASH_LENGTH_HEADER)
		for i = #globals.stats.dash_length_frames, 1, -1 do
			local color = "#FFFFFF"
			if globals.stats.dash_length_frames[i] == copy_of_table[1] then color = "#00FF00" end
			if globals.stats.dash_length_frames[i] == copy_of_table[#copy_of_table] then
				color = "#FF0000"
			end
			if p1_char == "Sasquatch" then
				if globals.stats.dash_length_frames[i] < 20 then
					gui.text(base_x, 80 + ((#globals.stats.dash_length_frames - i) * 10), S.hud.SHORT_HOP_SMILEY, 'green')
				else
					gui.text(base_x, 80 + ((#globals.stats.dash_length_frames - i) * 10), S.hud.SHORT_HOP_FROWNY, 'red')
				end
			else
				gui.text(base_x, 80 + ((#globals.stats.dash_length_frames - i) * 10), globals.stats.dash_length_frames[i], color)
			end
		end
	end
end

-- This function tells you how many frames between each hop, with fewer frames between hops being more optimal
local function draw_dash_trainer()
	if globals.config.options.display_dash_interval_trainer == true then
		local copy_of_table = util.copytable(globals.stats.time_between_dashes)
		table.sort(copy_of_table, function (left, right) return left < right end)

		local base_x = Layout.base_x_calc(0, 30, globals.config.options.display_dash_length_trainer, globals.config.options.display_dash_attack_cancel_trainer, globals.config.options.display_attack_dash_gap_trainer, 305)

		gui.text(base_x, 50, S.hud.DASH_INTERVAL_HEADER)

		for i = #globals.stats.time_between_dashes, 1, -1 do
			local color = "#FFFFFF"
			if globals.stats.time_between_dashes[i] == copy_of_table[1] then color = "#00FF00" end
			if globals.stats.time_between_dashes[i] == copy_of_table[#copy_of_table] then color = "#FF0000" end
			if globals.stats.time_between_dashes[i] < 2 then color = "#FFD700" end
			gui.text(base_x, 80 + ((#globals.stats.time_between_dashes - i) * 10), globals.stats.time_between_dashes[i], color)
		end
	end
end

-- This function tracks time between dash startup and cancleing dash with attack
local function draw_dash_cancel_trainer()
	if globals.config.options.display_dash_attack_cancel_trainer == true then
		local p1_char = util.get_character(MemoryMap.P1_BASE)

		local base_x = Layout.base_x_calc(0, 30, globals.config.options.display_attack_dash_gap_trainer, globals.config.options.display_dash_length_trainer, globals.config.options.display_dash_interval_trainer, 10)

        local da_len = globals.modules.player_state_service.
            p1_derived_events.dash_attack_lengths

		gui.text(base_x, 50 , S.hud.DASH_ATK_HEADER)
        for i, event in ipairs(da_len) do
			local color = "#FFFFFF"
            local printable = string.format(S.hud.DASH_ATK_EVENT_FORMAT, event["frame_diff"],
                event["tick_diff"])
            -- perfect dashes (fastest consistent dash)
            -- character-dependent timing from
            -- https://darkstalkers-web-fc2-com.translate.goog/savior/system-s/dash-s/dash-s.html?_x_tr_sch=http&_x_tr_sl=ja&_x_tr_tl=en&_x_tr_hl=en&_x_tr_pto=wapp
            -- tested to be accurate for forward dashes
            -- if your backdash has different data, it's not supported
            -- except leilei, where *only* backdash is supported
            if (p1_char == "Sasquatch")
                and event["frame_diff"] == 2 then color = "#00FF00"
            end
            if (p1_char == "Bulleta"
                or p1_char == "Anakaris"
                or p1_char == "Lilith"
                or p1_char == "Victor"
                or p1_char == "Lei-Lei")
                and event["frame_diff"] == 4 then color = "#00FF00"
            end
            if (p1_char == "Bishamon"
                or p1_char == "Q-Bee"
                or p1_char == "Aulbath")
                and event["frame_diff"] == 5 then color = "#00FF00"
            end
            if (p1_char == "Felicia" or
                p1_char == "Gallon")
                and event["frame_diff"] == 6 then color = "#00FF00"
            end
            if (p1_char == "Jedah"
                or p1_char == "Morrigan")
                and event["frame_diff"] == 9 then color = "#00FF00"
            end
            -- Zabel dashing sets the attack flag
            -- So attack delta is always 0, disable feature for him.
            if (p1_char ~= "Zabel"
                and p1_char ~="Demitri") then
                gui.text(base_x, 85 + ((#da_len - i) * 10),
                    printable, color)
            end
        end
	end
end

-- This function tracks the gap between attack ending and dash starting
local function draw_dash_link_trainer()
	if globals.config.options.display_attack_dash_gap_trainer == true then
		local copy_of_table = util.copytable(globals.stats.time_between_attack_end_dash_start)
		table.sort(copy_of_table, function (left, right) return left < right end)

		local base_x = Layout.base_x_calc(30, 0, globals.config.options.display_dash_attack_cancel_trainer, globals.config.options.display_dash_length_trainer, globals.config.options.display_dash_interval_trainer, 40)

		gui.text(base_x, 50 , S.hud.ATK_DASH_GAP_HEADER)
		for i = #globals.stats.time_between_attack_end_dash_start, 1, -1 do
			local color = "#FFFFFF"
			if globals.stats.time_between_attack_end_dash_start[i] == copy_of_table[1] then color = "#00FF00" end
			if globals.stats.time_between_attack_end_dash_start[i] == copy_of_table[#copy_of_table] then
				color = "#FF0000"
			end
			gui.text(base_x, 85 + ((#globals.stats.time_between_attack_end_dash_start - i) * 10), globals.stats.time_between_attack_end_dash_start[i], color)
		end
	end
end

return {
	draw_dash_length_trainer = draw_dash_length_trainer,
	draw_dash_trainer = draw_dash_trainer,
	draw_dash_cancel_trainer = draw_dash_cancel_trainer,
	draw_dash_link_trainer = draw_dash_link_trainer,
}
