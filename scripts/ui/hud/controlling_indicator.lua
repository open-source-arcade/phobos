local S = require './scripts/i18n/strings'

local function draw_controlling()
	if globals.ui.controlling_p1 == true then
		gui.text( 1, 1, S.hud.CONTROLLING_P1)
	else
		gui.text( 1, 1, S.hud.CONTROLLING_P2)
	end
end

return draw_controlling
