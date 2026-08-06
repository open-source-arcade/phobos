--[[
  Drawing primitives + the menu/popup layout. This is the ONE file a future
  native-rendering swap (imgui.* instead of gui.*, see
  ~/dev/fightcade-fbneo/docs/windowing-gui-layers-notes.md) needs to touch --
  widgets.lua and navigation.lua never call gui.* directly, only through
  draw_text/draw_box/draw_line here.
]]

-- text_default_color stays an intentional bare global (like training_settings
-- / globals elsewhere in this codebase) -- the deleted ui/inputHistory.lua
-- read it
-- directly for its own history-log rendering. The other three colors are
-- only used within the menu, so they're module-local (Render.*).
text_default_color = 0xF7FFF7FF

local Render = {}

Render.text_selected_color = 0xFF0000FF
Render.text_default_border_color = 0x101008FF
Render.text_disabled_color = 0x999999FF

--[[ The menu's layout numbers, exported rather than left as locals inside
  draw_menu.

  A caller that BUILDS a menu string needs the same budget the renderer will
  draw it into, and the alternative is restating these numbers somewhere else
  -- which is how a line ends up correct in the source and off the right edge
  on screen. `tree.lua` reads them to size the reversal-list entries.

  CHAR_W is the menu's own arithmetic, not a new claim: the category bar below
  advances by `(#name + 5) * 4` per entry, and the legacy movelist steps 4px
  per character between its gui.text calls.
]]
Render.LAYOUT = {
  SCREEN_W      = 383,   -- "screen size 383,223", per draw_menu's own note
  BOX_LEFT      = 23,
  BOX_TOP       = 15,
  BOX_RIGHT     = 360,
  BOX_BOTTOM    = 195,
  ENTRY_X_INSET = 10,    -- entries draw at BOX_LEFT + this
  COLUMN_2_DX   = 150,   -- entries past the 11th move to a second column
  CHAR_W        = 4,
}

function Render.draw_text(x, y, str, color, border_color)
  gui.text(x, y, str, color, border_color)
end

function Render.draw_box(left, top, right, bottom, fill_color, outline_color)
  gui.box(left, top, right, bottom, fill_color, outline_color)
end

function Render.draw_line(x1, y1, x2, y2, color)
  gui.line(x1, y1, x2, y2, color)
end

-- If we don't draw something, whatever we drew last frame won't be cleared.
function Render.clear()
  Render.draw_box(0, 0, 0, 0, 0, 0)
end

-- screen size 383,223
function Render.draw_menu(menu, main_menu_selected_index, sub_menu_selected_index, is_main_menu_selected, current_popup)
  local _gui_box_bg_color = 0x293139FF
  local _gui_box_outline_color = 0x840000FF
  local L = Render.LAYOUT
  local _menu_box_left = L.BOX_LEFT
  local _menu_box_top = L.BOX_TOP
  local _menu_box_right = L.BOX_RIGHT
  local _menu_box_bottom = L.BOX_BOTTOM
  Render.draw_box(_menu_box_left, _menu_box_top, _menu_box_right, _menu_box_bottom, _gui_box_bg_color, _gui_box_outline_color)

  local _bar_x = _menu_box_left + 10
  local _bar_y = _menu_box_top + 6
  local _base_offset = 0
  for i = 1, #menu do
    local _offset = 0
    local _c = Render.text_disabled_color
    local _t = menu[i].name
    if is_main_menu_selected and i == main_menu_selected_index then
      _t = "< ".._t.." >"
      _c = Render.text_selected_color
    elseif i == main_menu_selected_index then
      _c = text_default_color
      _offset = 8
    else
      _offset = 8
    end
    Render.draw_text(_bar_x + _offset + _base_offset, _bar_y, _t, _c, Render.text_default_border_color)
    _base_offset = _base_offset + (#menu[i].name + 5) * 4
  end

  local _menu_x = _menu_box_left + L.ENTRY_X_INSET
  local _menu_y = _menu_box_top + 23
  local _menu_y_interval = 10
  local _menu_x_interval = 10
  local _menu_y_second_column = false
  local _draw_index = 0
  for i = 1, #menu[main_menu_selected_index].entries do
    if menu[main_menu_selected_index].entries[i].is_disabled == nil or not menu[main_menu_selected_index].entries[i].is_disabled() then
      if _draw_index > 10 then _menu_x_interval = L.COLUMN_2_DX else _menu_x_interval = 0 end
      if _draw_index > 10 then _menu_y_second_column = true else _menu_y_second_column = false end
      if not _menu_y_second_column then
        menu[main_menu_selected_index].entries[i]:draw(_menu_x + _menu_x_interval, _menu_y + _menu_y_interval * _draw_index, not is_main_menu_selected and not current_popup and sub_menu_selected_index == i)
      else
        menu[main_menu_selected_index].entries[i]:draw(_menu_x + _menu_x_interval, (_menu_y - 110) + _menu_y_interval * _draw_index, not is_main_menu_selected and not current_popup and sub_menu_selected_index == i)
      end
      _draw_index = _draw_index + 1
    end
  end

  if not is_main_menu_selected then
    if menu[main_menu_selected_index].entries[sub_menu_selected_index].legend then
      Render.draw_text(_menu_x, _menu_box_bottom - 12, menu[main_menu_selected_index].entries[sub_menu_selected_index]:legend(), Render.text_disabled_color, Render.text_default_border_color)
    end
    if menu[main_menu_selected_index].entries[sub_menu_selected_index].description then
      local description = menu[main_menu_selected_index].entries[sub_menu_selected_index]:description()
      Render.draw_text(_menu_x, _menu_box_bottom - 45, description, Render.text_disabled_color, Render.text_default_border_color)
    end
  end

  if current_popup then
    Render.draw_box(current_popup.left, current_popup.top, current_popup.right, current_popup.bottom, _gui_box_bg_color, _gui_box_outline_color)

    _menu_x = current_popup.left + 10
    _menu_y = current_popup.top + 9
    _draw_index = 0

    for i = 1, #current_popup.entries do
      if current_popup.entries[i].is_disabled == nil or not current_popup.entries[i].is_disabled() then
        current_popup.entries[i]:draw(_menu_x, _menu_y + _menu_y_interval * _draw_index, current_popup.selected_index == i)
        _draw_index = _draw_index + 1
      end
    end

    if current_popup.entries[current_popup.selected_index].legend then
      Render.draw_text(_menu_x, current_popup.bottom - 12, current_popup.entries[current_popup.selected_index]:legend(), Render.text_disabled_color, Render.text_default_border_color)
    end
  end
end

return Render
