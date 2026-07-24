--[[
  Barrel module: hud.lua's 16 draw functions covered unrelated trainer
  overlays glued only by "drawn in HUD" -- split by feature into
  scripts/ui/hud/ (layout helpers shared by the dash/frame-trap trainers,
  then one file/pair per trainer). This file re-assembles the same
  registerStart/guiRegister contract, calling each in the exact original
  order.
]]

local draw_fd = require './scripts/ui/hud/framedata'
local draw_rec = require './scripts/ui/hud/recording_indicator'
local Pushblock = require './scripts/ui/hud/pushblock'
local DashTrainers = require './scripts/ui/hud/dash_trainers'
local JumpTrainers = require './scripts/ui/hud/jump_trainers'
local draw_airdash_trainer = require './scripts/ui/hud/airdash_trainer'
local frame_trap_trainer = require './scripts/ui/hud/frame_trap_trainer'
local draw_push_dist = require './scripts/ui/hud/push_distance'
local draw_bishamon_ubk_trainer = require './scripts/ui/hud/bishamon_ubk_trainer'
local draw_controlling = require './scripts/ui/hud/controlling_indicator'
local ComboCounterHud = require './scripts/ui/hud/combo-counter'
local ComboTracker = require './scripts/trackers/combo-tracker'

local hudModule = {
    ["registerStart"] = function()
    end,
    ["guiRegister"] = function()
		draw_fd()
		Pushblock.draw_pb_counter()
		draw_controlling()
		draw_airdash_trainer()
		DashTrainers.draw_dash_trainer()
		DashTrainers.draw_dash_length_trainer()
		draw_bishamon_ubk_trainer()
		JumpTrainers.draw_short_hop_counter()
		DashTrainers.draw_dash_cancel_trainer()
		DashTrainers.draw_dash_link_trainer()
		frame_trap_trainer()
		draw_push_dist()
		Pushblock.draw_pb_stats()
		JumpTrainers.draw_jump_in_trainer()
		if globals.config.options.display_recording_gui == true then
			draw_rec()
		end
		local combo_state = ComboTracker.get_state()
		ComboCounterHud.draw_combo_counter(combo_state[1], 21, 180)
		ComboCounterHud.draw_combo_counter(combo_state[2], 280, 180)
    end
}

return hudModule