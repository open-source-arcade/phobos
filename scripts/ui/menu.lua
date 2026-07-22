--[[
  Barrel module: menu.lua's contents were split by concern into
  scripts/ui/menu/ (widgets.lua, tree.lua, navigation.lua, render.lua).
  This file re-assembles the same registerStart/guiRegister contract so
  every existing `require './scripts/ui/menu'` caller keeps working
  unchanged, and owns the per-frame orchestration: refresh the tree, hand
  off to navigation, then render.
]]

local Tree = require './scripts/ui/menu/tree'
local Navigation = require './scripts/ui/menu/navigation'
local Render = require './scripts/ui/menu/render'

local function togglemenu()
	globals.ui.show_menu =  not globals.ui.show_menu
	if globals.ui.show_menu then
		globals.modules.controllerModule.disable_both_players()
	else
		globals.modules.controllerModule.enable_both_players()
		globals.modules.inpHistoryModule.reset_inp_history_scroll()
	end
end

local menuModule = {
    ["registerStart"] = function()
      return{
        togglemenu = togglemenu,
      }
    end,
    ["guiRegister"] = function()
      Tree.refresh_language()
      local menu = Tree.build()

      if globals then
        local p1_moves, p2_moves = Tree.current_move_lists()
        globals.stats.p1_current_move_list = p1_moves
        globals.stats.p2_current_move_list = p2_moves
      end

      if globals.ui.show_menu then
        Navigation.handle_input(menu)
        local main_i, sub_i, is_main, popup = Navigation.get_state()
        Render.draw_menu(menu, main_i, sub_i, is_main, popup)
      else
        Render.clear()
      end
    end
}

return menuModule
