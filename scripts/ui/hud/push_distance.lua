local util = require './scripts/utilities'
local S = require './scripts/i18n/strings'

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

return draw_push_dist
