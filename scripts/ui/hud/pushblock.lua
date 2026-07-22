local tech_hit_inputs = require './scripts/trainers/tech-hit-inputs'
local util = require './scripts/utilities'
local S = require './scripts/i18n/strings'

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

return {
	draw_pb_counter = draw_pb_counter,
	draw_pb_stats = draw_pb_stats,
}
