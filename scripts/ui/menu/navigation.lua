-- Menu cursor/popup state machine + autofire-gated directional input.
-- Operates generically on whatever `menu` tree it's given each frame --
-- doesn't require widgets.lua or tree.lua directly, just calls the
-- draw/left/right/up/down/validate/reset/cancel/is_disabled methods that
-- widgets.lua's constructors attach to each entry.

local util = require './scripts/utilities'

local Navigation = {}

local main_menu_selected_index = 1
local sub_menu_selected_index = 1
local current_popup = nil
local is_main_menu_selected = true

local function check_input_down_autofire(_player_object, _input, _autofire_rate, _autofire_time)
  _autofire_rate = _autofire_rate or 4
  _autofire_time = _autofire_time or 23
  if _player_object.input.pressed[_input] or (_player_object.input.down[_input] and _player_object.input.state_time[_input] > _autofire_time and (_player_object.input.state_time[_input] % _autofire_rate) == 0) then
    return true
  end
  return false
end

function Navigation.handle_input(menu)
  local _current_entry = menu[main_menu_selected_index].entries[sub_menu_selected_index]

  if current_popup then
    _current_entry = current_popup.entries[current_popup.selected_index]
  end
  local _horizontal_autofire_rate = 4
  local _vertical_autofire_rate = 4
  if not is_main_menu_selected then
    if _current_entry.autofire_rate then
      _horizontal_autofire_rate = _current_entry.autofire_rate
    end
  end

  local function _sub_menu_down()
    sub_menu_selected_index = sub_menu_selected_index + 1
    _current_entry = menu[main_menu_selected_index].entries[sub_menu_selected_index]
    if sub_menu_selected_index > #menu[main_menu_selected_index].entries then
      is_main_menu_selected = true
    elseif _current_entry.is_disabled ~= nil and _current_entry.is_disabled() then
      _sub_menu_down()
    end
  end

  local function _sub_menu_up()
    sub_menu_selected_index = sub_menu_selected_index - 1
    _current_entry = menu[main_menu_selected_index].entries[sub_menu_selected_index]
    if sub_menu_selected_index == 0 then
      is_main_menu_selected = true
    elseif _current_entry.is_disabled ~= nil and _current_entry.is_disabled() then
      _sub_menu_up()
    end
  end

  if check_input_down_autofire(player_objects[1], "down", _vertical_autofire_rate) or check_input_down_autofire(player_objects[2], "down", _vertical_autofire_rate) then
    if is_main_menu_selected then
      is_main_menu_selected = false
      sub_menu_selected_index = 0
      _sub_menu_down()
    elseif _current_entry.down and _current_entry:down() then
      util.save_training_data()
    elseif current_popup then
      current_popup.selected_index = current_popup.selected_index + 1
      if current_popup.selected_index > #current_popup.entries then
        current_popup.selected_index = 1
      end
    else
      _sub_menu_down()
    end
  end

  if check_input_down_autofire(player_objects[1], "up", _vertical_autofire_rate) or check_input_down_autofire(player_objects[2], "up", _vertical_autofire_rate) then
    if is_main_menu_selected then
      is_main_menu_selected = false
      sub_menu_selected_index = #menu[main_menu_selected_index].entries + 1
      _sub_menu_up()
    elseif _current_entry.up and _current_entry:up() then
        util.save_training_data()
    elseif current_popup then
      current_popup.selected_index = current_popup.selected_index - 1
      if current_popup.selected_index == 0 then
        current_popup.selected_index = #current_popup.entries
      end
    else
      _sub_menu_up()
    end
  end

  if check_input_down_autofire(player_objects[1], "left", _horizontal_autofire_rate) or check_input_down_autofire(player_objects[2], "left", _horizontal_autofire_rate) then
    if is_main_menu_selected then
      main_menu_selected_index = main_menu_selected_index - 1
      if main_menu_selected_index == 0 then
        main_menu_selected_index = #menu
      end
    elseif _current_entry.left then
      _current_entry:left()
      util.save_training_data()
    end
  end

  if check_input_down_autofire(player_objects[1], "right", _horizontal_autofire_rate) or check_input_down_autofire(player_objects[2], "right", _horizontal_autofire_rate) then
    if is_main_menu_selected then
      main_menu_selected_index = main_menu_selected_index + 1
      if main_menu_selected_index > #menu then
        main_menu_selected_index = 1
      end
    elseif _current_entry.right then
      _current_entry:right()
      util.save_training_data()
    end
  end

  if P1.input.pressed.LP or P2.input.pressed.LP then
    if is_main_menu_selected then
    elseif _current_entry.validate then
      _current_entry:validate()
      util.save_training_data()
    end
  end

  if P1.input.pressed.MP or P2.input.pressed.MP then
    if is_main_menu_selected then
    elseif _current_entry.reset then
      _current_entry:reset()
      util.save_training_data()
    end
  end

  if P1.input.pressed.LK or P2.input.pressed.LK then
    if is_main_menu_selected then
    elseif _current_entry.cancel then
      _current_entry:cancel()
      util.save_training_data()
    end
  end
end

function Navigation.get_state()
  return main_menu_selected_index, sub_menu_selected_index, is_main_menu_selected, current_popup
end

return Navigation
