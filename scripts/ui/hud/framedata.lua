local function draw_fd()
	local mid_width = 23
	local mid_height = 47
	if globals.ui.last_fd ~= "" and globals.ui.last_fd ~= nil then
		gui.text( mid_width, mid_height, globals.ui.last_fd)
	end
end

return draw_fd
