local tech_hit_inputs = require './tech-hit-inputs'
local MemoryMap = require './scripts/memory-map'
-- Previously relied on the bare global `util` that guardCancel.lua used
-- to set (require order made it work by accident); now self-contained.
local util = require './scripts/utilities'
-- i18n Phase 2: display strings come from the central catalog. S.hud.*
-- values are byte-identical to the literals they replaced.
local S = require './scripts/strings'

local function draw_fd()
	local mid_width = 23
	local mid_height = 47
	if globals.ui.last_fd ~= "" and globals.ui.last_fd ~= nil then
		gui.text( mid_width, mid_height, globals.ui.last_fd)
	end
end

local function draw_rec()
    if globals == nil 
        or globals.ui.macroLua == nil
        or globals.config.options == nil
    then
		return;
	end
	local recording = globals.ui.macroLua.recording
	local playing = globals.ui.macroLua.playing
	local slot = globals.config.options.recording_slot - 1

	local mid_width =  23
	local mid_height = 38
	if recording and playing then
		gui.rect(mid_width - 2, mid_height - 1, mid_width + 125, mid_height + 7, "#ff0000")
		gui.text( mid_width, mid_height, S.hud.SLOT_PREFIX..slot..S.hud.RECORDING_WHILE_PLAYING)
	elseif recording == true and playing ~= true then
		gui.rect(mid_width - 2, mid_height - 1, mid_width + 68, mid_height + 7, "#ff0000")
		gui.text( mid_width, mid_height, S.hud.SLOT_PREFIX..slot..S.hud.RECORDING)
	elseif recording ~= true and playing == true then
		gui.rect(mid_width - 2, mid_height - 1, mid_width + 65, mid_height + 7, "#00ff00")
		gui.text( mid_width, mid_height, S.hud.SLOT_PREFIX..slot..S.hud.PLAYING)
	elseif recording ~= true and playing ~= true then
		gui.rect(mid_width - 2, mid_height - 1, mid_width + 65, mid_height + 7, "#000000")
		gui.text( mid_width, mid_height, S.hud.SLOT_PREFIX..slot..S.hud.PAUSED)
	end 
end

local last_tech_success = false

local function draw_pb_counter()
	if globals.config.options.display_pb_counter == true then
		if globals == nil then return;	end
		local color = "#0000ff"
		if globals.state.timers.p1_pushblock_counter == 0 then
			color = "#FF0000"
		end

		local x = 21
		local y = 27
		gui.rect(x, y, x+50, y+8, color)
		if globals and globals.state.timers and globals.state.timers.p1_pushblock_counter then
			gui.text( x + 2, y + 1, S.hud.PB_COUNT_PREFIX..globals.state.timers.p1_pushblock_counter)
		end
	else 
		globals.state.timers.p1_pushblock_counter = 0
	end
end

local screen_midpoint = 41983616

local function base_x_calc(x_offset_left, x_offset_right, trainer_1, trainer_2, trainer_3, other_trainer_offset)
	local base_x = 0
	local offset_x = 0
	local x_location = memory.readdword(MemoryMap.addr(1, MemoryMap.Player.X_POS))

	if trainer_1 == true then
		offset_x = default_x_offset
	end

	if x_location < screen_midpoint then
		base_x = 335 - x_offset_right
	else
		base_x = 10 + x_offset_left
	end

	if  trainer_2 == true or trainer_3 == true then
		base_x = other_trainer_offset
	end

	return base_x
end

-- This function shows you the length of dashes in frames, and for sasquatch tells you if you got a short or long hop
local function draw_dash_length_trainer()
	if globals.config.options.display_dash_length_trainer == true then
		local p1_char = util.get_character(MemoryMap.P1_BASE)
		local copy_of_table = util.copytable(globals.stats.dash_length_frames)

		table.sort(copy_of_table, function (left, right) return left < right end)

		local base_x = base_x_calc(30, 0, globals.config.options.display_dash_interval_trainer, globals.config.options.display_dash_attack_cancel_trainer, globals.config.options.display_attack_dash_gap_trainer, 335)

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
		local p1_char = util.get_character(MemoryMap.P1_BASE)

		local copy_of_table = util.copytable(globals.stats.time_between_dashes)
		table.sort(copy_of_table, function (left, right) return left < right end)

		local base_x = base_x_calc(0, 30, globals.config.options.display_dash_length_trainer, globals.config.options.display_dash_attack_cancel_trainer, globals.config.options.display_attack_dash_gap_trainer, 305)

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
		local p1_char = util.get_character(MemoryMap.P1_BASE)

		if  p1_char ~= "Sasquatch"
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

-- This function show stats for pushblocking
local function draw_pb_stats()
	if globals.config.options.display_pb_stats == true then
		gui.text( 172, 54, S.hud.PB_TOTAL_PREFIX.. util.tablelength(globals.stats.total_pb_attempt_counter))
		gui.text( 172, 63, S.hud.PB_PASS_PREFIX .. util.tablelength(globals.stats.successful_pb_counter), "#00FF00")
		gui.text( 210, 63, "% ", "#00FF00")
		if util.tablelength(globals.stats.successful_pb_counter) > 0 then
			gui.text( 210, 63, "%" .. string.format("%02d", util.tablelength(globals.stats.successful_pb_counter) / util.tablelength(globals.stats.total_pb_attempt_counter) * 100), "#00FF00")
		end
		gui.text( 172, 73, S.hud.PB_FAIL_PREFIX .. util.tablelength(globals.stats.total_pb_attempt_counter) - util.tablelength(globals.stats.successful_pb_counter), "#FF0000")
		tech_hit_inputs()
	end
end

local function draw_airdash_trainer()
	if globals.config.options.display_airdash_trainer == true then
		local p1_char = util.get_character(MemoryMap.P1_BASE)

		if p1_char ~= "Q-Bee" and p1_char ~= "Zabel" and p1_char ~= "Lei-Lei" and p1_char ~= "Jedah" then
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

-- This function tracks time between dash startup and cancleing dash with attack
local function draw_dash_cancel_trainer()
	if globals.config.options.display_dash_attack_cancel_trainer == true then
		local p1_char = util.get_character(MemoryMap.P1_BASE)

		local base_x = base_x_calc(0, 30, globals.config.options.display_attack_dash_gap_trainer, globals.config.options.display_dash_length_trainer, globals.config.options.display_dash_interval_trainer, 10)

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
		local p1_char = util.get_character(MemoryMap.P1_BASE)

		local copy_of_table = util.copytable(globals.stats.time_between_attack_end_dash_start)
		table.sort(copy_of_table, function (left, right) return left < right end)

		local base_x = base_x_calc(30, 0, globals.config.options.display_dash_attack_cancel_trainer, globals.config.options.display_dash_length_trainer, globals.config.options.display_dash_interval_trainer, 40)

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

-- This function checks the frame gaps between a character recovering from hit or block and the next hit or block
local function frame_trap_trainer()
	if globals.config.options.display_frame_trap_trainer == true then

		local copy_of_table = util.copytable(globals.stats.frames_between_attacks)
		table.sort(copy_of_table, function (left, right) return left < right end)

		local average = 0
		local x_location = memory.readdword(MemoryMap.addr(1, MemoryMap.Player.X_POS))

		if x_location < screen_midpoint then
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
			if x_location < screen_midpoint then
				gui.text(310, 60 + ((#globals.stats.frames_between_attacks - i) * 10), globals.stats.frames_between_attacks[i], color)
			else
				gui.text(10, 60 + ((#globals.stats.frames_between_attacks - i) * 10), globals.stats.frames_between_attacks[i], color)
			end
		end
	end
end

local function draw_push_dist()
	if (globals and globals.config.options and globals.config.options.show_x_distance == 1) or not globals.state.pushboxes then
		return
	end
	local distance = globals.state.dummy.distance_between_players
	local pushes = globals.state.pushboxes

	if not pushes.p1 or not pushes.p2 then
		return
	end

	local on_left = 'p1'

	if pushes.p1.right > pushes.p2.right then
		on_left = 'p2'		
	end 
	
	if on_left == 'p1' then


		if globals.config.options.show_x_distance == 3 and pushes and pushes.p1 and pushes.p2 then
			local p1_x = pushes.p1.left + (pushes.p1.right  - pushes.p1.left) / 2
			local p1_y = pushes.p1.top  + (pushes.p1.bottom - pushes.p1.top)  / 2
			local p2_x = pushes.p2.left + (pushes.p2.right  - pushes.p2.left) / 2
			local p2_y = pushes.p2.top  + (pushes.p2.bottom - pushes.p2.top)  / 2
			local x_dist = p2_x - p1_x
			local y_dist = p2_y - p1_y
			local tri_dist = math.sqrt((x_dist^2) + (y_dist^2))
			gui.text(p1_x, 66,  S.hud.X_DIST_PREFIX..(x_dist))
			gui.text(p1_x, 73,  S.hud.Y_DIST_PREFIX..(y_dist))
			gui.text(p1_x, 81,  S.hud.TRI_DIST_PREFIX..(util.round(tri_dist,2)))
			gui.line(
				p1_x,
				p1_y,
				p2_x,
				p2_y,
				"green"
			)
		else
			gui.line(pushes.p1.right, 150, pushes.p2.left, 150 , "green")
			gui.text((pushes.p1.right), 58,  S.hud.X_DIST_PREFIX..distance)
		end
	else
		
		if globals.config.options.show_x_distance == 3 and pushes and pushes.p1 and pushes.p2 then
			local p1_x = pushes.p1.right + (pushes.p1.left   - pushes.p1.right) / 2
			local p1_y = pushes.p1.top   + (pushes.p1.bottom - pushes.p1.top)   / 2
			local p2_x = pushes.p2.right + (pushes.p2.left   - pushes.p2.right) / 2
			local p2_y = pushes.p2.top   + (pushes.p2.bottom - pushes.p2.top)   / 2
			local x_dist = p1_x - p2_x
			local y_dist = p2_y - p1_y
			local tri_dist = math.sqrt((x_dist^2) + (y_dist^2))
			gui.text(p1_x - 50, 66,  S.hud.X_DIST_PREFIX..(x_dist))
			gui.text(p1_x - 50, 73,  S.hud.Y_DIST_PREFIX..(y_dist))
			gui.text(p1_x - 50, 81,  S.hud.TRI_DIST_PREFIX..(util.round(tri_dist,2)))
			gui.line(
				p1_x,
				p1_y,
				p2_x,
				p2_y,
				"green"
			)
		else
			gui.line(pushes.p2.right, 150, pushes.p1.left, 150 , "green")
			gui.text((pushes.p2.right),  58,  S.hud.X_DIST_PREFIX..distance)
		end
	end
end

local function draw_bishamon_ubk_trainer()
	local p1_char = globals.modules.getCharacter(MemoryMap.P1_BASE)
	if globals.config.options.display_bishamon_ubk_trainer == true and p1_char == "Bishamon" then

		local bish_ubk_distance_object = globals.modules.get_bishamon_ubk_ranges_by_char(MemoryMap.P2_BASE)
		local distance = globals.state.dummy.distance_between_players
		local pushes = globals.state.pushboxes
		if not bish_ubk_distance_object or not distance then
			return
		end
		-- {
		--     charName = "AU",
		--     standingDist  = { startDist = 74, endDist = 88 },
		--     crouchingDist = { startDist = 74, enddist = 90 },
		--     overlapRange  = { startDist = 74, endDist = 88 }, 
		--     length = 14
		-- },
		if bish_ubk_distance_object.notes then
			gui.text(50,50, bish_ubk_distance_object.notes, "#FFC0CB")
		end


		local midpt_x = pushes.p2.left + ((pushes.p2.right - pushes.p2.left) / 2) - 18
		local midpt_y = pushes.p2.top + ((pushes.p2.bottom - pushes.p2.top) / 2) - 10

		if
			bish_ubk_distance_object.overlapRange and
			bish_ubk_distance_object.overlapRange.startDist and  
			bish_ubk_distance_object.overlapRange.endDist and  
			distance >= bish_ubk_distance_object.overlapRange.startDist and
			distance <= bish_ubk_distance_object.overlapRange.endDist   
		then
			gui.text(midpt_x, midpt_y,  S.hud.UBK_BOTH, "green")
			return
		end

		if 
			bish_ubk_distance_object.standingDist and
			bish_ubk_distance_object.standingDist.startDist and  
			bish_ubk_distance_object.standingDist.endDist and  
			distance >= bish_ubk_distance_object.standingDist.startDist and
			distance <= bish_ubk_distance_object.standingDist.endDist  
		then
			gui.text(midpt_x, midpt_y, S.hud.UBK_STANDING, "green")
			return
		end
		if
			bish_ubk_distance_object.crouchingDist and  
			bish_ubk_distance_object.crouchingDist.startDist and  
			bish_ubk_distance_object.crouchingDist.endDist and  
			distance >= bish_ubk_distance_object.crouchingDist.startDist and
			distance <= bish_ubk_distance_object.crouchingDist.endDist   
		then
				gui.text(midpt_x, midpt_y,  S.hud.UBK_CROUCHING, "green")
			return
		end
		gui.text(midpt_x, midpt_y,  S.hud.UBK_NONE, "red")
	end
end

local function draw_controlling()
	if globals.ui.controlling_p1 == true then 
		gui.text( 1, 1, S.hud.CONTROLLING_P1)
	else 
		gui.text( 1, 1, S.hud.CONTROLLING_P2)
	end
end

local hudModule = {
    ["registerStart"] = function()
    end,
    ["guiRegister"] = function()
		draw_fd()
		draw_pb_counter()
		draw_controlling()
		draw_airdash_trainer()
		draw_dash_trainer()
		draw_dash_length_trainer()
		draw_bishamon_ubk_trainer()
		draw_short_hop_counter()
		draw_dash_cancel_trainer()
		draw_dash_link_trainer()
		frame_trap_trainer()
		draw_push_dist()
		draw_pb_stats()
		draw_jump_in_trainer()
		if globals.config.options.display_recording_gui == true then
			draw_rec()
		end
    end
}

return hudModule