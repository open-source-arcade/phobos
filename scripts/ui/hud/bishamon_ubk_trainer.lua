local S = require './scripts/i18n/strings'
local PlayerRoles = require './scripts/state/player-roles'

local function draw_bishamon_ubk_trainer()
	-- player_char: is the PLAYER playing Bishamon (who wants UBK setup
	-- help)? dummy_pushbox: the OPPONENT's pushbox, whoever that is --
	-- genuinely two different roles in the same feature.
	local player_char = globals.modules.getCharacter(PlayerRoles.player().base)
	if globals.config.options.display_bishamon_ubk_trainer == true and player_char == "Bishamon" then

		local bish_ubk_distance_object = globals.modules.get_bishamon_ubk_ranges_by_char(PlayerRoles.dummy().base)
		local distance = globals.state.dummy.distance_between_players
		local pushes = globals.state.pushboxes
		local dummy_pushbox = pushes["p"..PlayerRoles.dummy_num()]
		if not bish_ubk_distance_object or not distance then
			return
		end
		if bish_ubk_distance_object.notes then
			gui.text(50,50, bish_ubk_distance_object.notes, "#FFC0CB")
		end


		local midpt_x = dummy_pushbox.left + ((dummy_pushbox.right - dummy_pushbox.left) / 2) - 18
		local midpt_y = dummy_pushbox.top + ((dummy_pushbox.bottom - dummy_pushbox.top) / 2) - 10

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

return draw_bishamon_ubk_trainer
