local S = require './scripts/i18n/strings'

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

return draw_rec
