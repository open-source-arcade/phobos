-- menu
-- text_default_color stays an intentional bare global (like training_settings
-- / globals elsewhere in this codebase) -- inputHistory.lua reads it
-- directly for its own history-log rendering. The other three colors below
-- are only used in this file, so they're local.
text_default_color = 0xF7FFF7FF
local text_default_border_color = 0x101008FF
local text_selected_color = 0xFF0000FF
local menu -- the built menu tree; assigned in guiRegister, read by the drawers
local text_disabled_color = 0x999999FF
local charMovesModule   = require "./scripts/charMoves"
local MemoryMap   = require "./scripts/memory-map"
local util        = require "./scripts/utilities"
local S = require "./scripts/strings"
local function check_input_down_autofire(_player_object, _input, _autofire_rate, _autofire_time)
  _autofire_rate = _autofire_rate or 4
  _autofire_time = _autofire_time or 23
  if _player_object.input.pressed[_input] or (_player_object.input.down[_input] and _player_object.input.state_time[_input] > _autofire_time and (_player_object.input.state_time[_input] % _autofire_rate) == 0) then
    return true
  end
  return false
end

local function gauge_menu_item(_name, _object, _property_name, _unit, _fill_color, _gauge_max, _subdivision_count)
  local _o = {}
  _o.name = _name
  _o.object = _object
  _o.property_name = _property_name
  _o.player_id = _player_id
  _o.autofire_rate = 1
  _o.unit = _unit or 2
  _o.gauge_max = _gauge_max or 0
  _o.subdivision_count = _subdivision_count or 1
  _o.fill_color = _fill_color or 0x0000FFFF

  function _o:draw(_x, _y, _selected)
    local _c = text_default_color
    local _prefix = ""
    local _suffix = ""
    if _selected then
      _c = text_selected_color
      _prefix = "< "
      _suffix = " >"
    end
    gui.text(_x, _y, _prefix..self.name.." : ", _c, text_default_border_color)

    local _box_width = self.gauge_max / self.unit
    local _box_top = _y + 1
    local _box_left = _x + util.get_text_width("< "..self.name.." : ") - 1
    local _box_right = _box_left + _box_width
    local _box_bottom = _box_top + 4
    gui.box(_box_left, _box_top, _box_right, _box_bottom, text_default_color, text_default_border_color)
    local _content_width = self.object[self.property_name] / self.unit
    gui.box(_box_left, _box_top, _box_left + _content_width, _box_bottom, self.fill_color, 0x00000000)
    for _i = 1, self.subdivision_count - 1 do
      local _line_x = _box_left + _i * self.gauge_max / (self.subdivision_count * self.unit)
      gui.line(_line_x, _box_top, _line_x, _box_bottom, text_default_border_color)
    end

    gui.text(_box_right + 2, _y, _suffix, _c, text_default_border_color)
  end

  function _o:left()
    self.object[self.property_name] = math.max(self.object[self.property_name] - self.unit, 0)
  end

  function _o:right()
    self.object[self.property_name] = math.min(self.object[self.property_name] + self.unit, self.gauge_max)
  end

  function _o:reset()
    self.object[self.property_name] = 0
  end

  function _o:legend()
    return S.menu.widget.RESET_DEFAULT_LEGEND
  end

  return _o
end

local available_characters = {
  " ",
  "A",
  "B",
  "C",
  "D",
  "E",
  "F",
  "G",
  "H",
  "I",
  "J",
  "K",
  "L",
  "M",
  "N",
  "O",
  "P",
  "Q",
  "R",
  "S",
  "T",
  "U",
  "V",
  "X",
  "Y",
  "Z",
  "0",
  "1",
  "2",
  "3",
  "4",
  "5",
  "6",
  "7",
  "8",
  "9",
  "-",
  "_",
}

local function textfield_menu_item(_name, _object, _property_name, _default_value, _max_length)
  _default_value = _default_value or ""
  _max_length = _max_length or 16
  local _o = {}
  _o.name = _name
  _o.object = _object
  _o.property_name = _property_name
  _o.default_value = _default_value
  _o.max_length = _max_length
  _o.edition_index = 0
  _o.is_in_edition = false
  _o.content = {}

  function _o:sync_to_var()
    local _str = ""
    for i = 1, #self.content do
      _str = _str..available_characters[self.content[i]]
    end
    self.object[self.property_name] = _str
  end

  function _o:sync_from_var()
    self.content = {}
    for i = 1, #self.object[self.property_name] do
      local _c = self.object[self.property_name]:sub(i,i)
      for j = 1, #available_characters do
        if available_characters[j] == _c then
          table.insert(self.content, j)
          break
        end
      end
    end
  end

  function _o:crop_char_table()
    local _last_empty_index = 0
    for i = 1, #self.content do
      if self.content[i] == 1 then
        _last_empty_index = i
      else
        _last_empty_index = 0
      end
    end

    if _last_empty_index > 0 then
      for i = _last_empty_index, #self.content do
        table.remove(self.content, _last_empty_index)
      end
    end
  end

  function _o:draw(_x, _y, _selected)
    local _c = text_default_color
    local _prefix = ""
    local _suffix = ""
    if self.is_in_edition then
      _c =  0xFFFF00FF
    elseif _selected then
      _c = text_selected_color
    end

    local _value = self.object[self.property_name]

    if self.is_in_edition then
      local _cycle = 100
      if ((frame_number % _cycle) / _cycle) < 0.5 then
        gui.text(_x + (#self.name + 3 + #self.content - 1) * 4, _y + 2, "_", _c, text_default_border_color)
      end
    end

    gui.text(_x, _y, _prefix..self.name.." : ".._value.._suffix, _c, text_default_border_color)
  end

  function _o:left()
    if self.is_in_edition then
      self:reset()
    end
  end

  function _o:right()
    if self.is_in_edition then
      self:validate()
    end
  end

  function _o:up()
    if self.is_in_edition then
      self.content[self.edition_index] = self.content[self.edition_index] + 1
      if self.content[self.edition_index] > #available_characters then
        self.content[self.edition_index] = 1
      end
      self:sync_to_var()
      return true
    else
      return false
    end
  end

  function _o:down()
    if self.is_in_edition then
      self.content[self.edition_index] = self.content[self.edition_index] - 1
      if self.content[self.edition_index] == 0 then
        self.content[self.edition_index] = #available_characters
      end
      self:sync_to_var()
      return true
    else
      return false
    end
  end

  function _o:validate()
    if not self.is_in_edition then
      self:sync_from_var()
      if #self.content < self.max_length then
        table.insert(self.content, 1)
      end
      self.edition_index = #self.content
      self.is_in_edition = true
    else
      if self.content[self.edition_index] ~= 1 then
        if #self.content < self.max_length then
          table.insert(self.content, 1)
          self.edition_index = #self.content
        end
      end
    end
    self:sync_to_var()
  end

  function _o:reset()
    if not self.is_in_edition then
      _o.content = {}
      self.edition_index = 0
    else
      if #self.content > 1 then
        table.remove(self.content, #self.content)
        self.edition_index = #self.content
      else
        self.content[1] = 1
      end
    end
    self:sync_to_var()
  end

  function _o:cancel()
    if self.is_in_edition then
      self:crop_char_table()
      self:sync_to_var()
      self.is_in_edition = false
    end
  end

  function _o:legend()
    if self.is_in_edition then
      return S.menu.widget.TEXTFIELD_EDIT_LEGEND
    else
      return S.menu.widget.TEXTFIELD_IDLE_LEGEND
    end
  end

  _o:sync_from_var()
  return _o
end

local function checkbox_menu_item(_name, _object, _property_name, _default_value, description)
  if _default_value == nil then _default_value = false end
  local _o = {}
  _o.name = _name
  _o.object = _object
  _o.property_name = _property_name
  _o.default_value = _default_value

  function _o:draw(_x, _y, _selected)
    local _c = text_default_color
    local _prefix = ""
    local _suffix = ""
    if _selected then
      _c = text_selected_color
      _prefix = "< "
      _suffix = " >"
    end

    local _value = ""
    if self.object[self.property_name] then
      _value = S.menu.widget.YES
    else
      _value = S.menu.widget.NO
    end
    gui.text(_x, _y, _prefix..self.name.." : ".._value.._suffix, _c, text_default_border_color)
  end

  function _o:left()
    self.object[self.property_name] = not self.object[self.property_name]
  end

  function _o:right()
    self.object[self.property_name] = not self.object[self.property_name]
  end

  function _o:reset()
    self.object[self.property_name] = self.default_value
  end

  function _o:legend()
    return S.menu.widget.RESET_DEFAULT_LEGEND
  end
  function _o:description()
    if description then
      return description
    else
      return ""
    end
  end
  return _o
end

local function list_menu_item(_name, _object, _property_name, _list, _default_value, _item_description, _default_description )
  if _default_value == nil then _default_value = 1 end
  local _o = {}
  _o.name = _name
  _o.object = _object
  _o.property_name = _property_name
  _o.list = _list
  _o.default_value = _default_value

  function _o:draw(_x, _y, _selected)
    local _c = text_default_color
    local _prefix = ""
    local _suffix = ""
    if _selected then
      _c = text_selected_color
      _prefix = "< "
      _suffix = " >"
    end
    gui.text(_x, _y, _prefix..self.name.." : "..tostring(self.list[self.object[self.property_name]]).._suffix, _c, text_default_border_color)
  end

  function _o:left()
    self.object[self.property_name] = self.object[self.property_name] - 1
    if self.object[self.property_name] == 0 then
      self.object[self.property_name] = #self.list
    end
  end

  function _o:right()
    self.object[self.property_name] = self.object[self.property_name] + 1
    if self.object[self.property_name] > #self.list then
      self.object[self.property_name] = 1
    end
  end

  function _o:reset()
    self.object[self.property_name] = self.default_value
  end

  function _o:legend()
    return S.menu.widget.RESET_DEFAULT_LEGEND
  end

  function _o:description()
    if type(_item_description) == "table" then
      if _item_description[self.object[self.property_name]] ~= nil then
        return _item_description[self.object[self.property_name]]
      elseif _default_description then
        return _default_description
      else 
        return "" 
      end
    elseif type(_item_description) == "string" then
      return _item_description
    elseif not _item_description and _default_description then
      return _default_description
    else
      return ""
    end
  end
  return _o
end

local function integer_menu_item(_name, _object, _property_name, _min, _max, _loop, _default_value, _autofire_rate, description)
  if _default_value == nil then _default_value = _min end
  local _o = {}
  _o.name = _name
  _o.object = _object
  _o.property_name = _property_name
  _o.min = _min
  _o.max = _max
  _o.loop = _loop
  _o.default_value = _default_value
  _o.autofire_rate = _autofire_rate

  function _o:draw(_x, _y, _selected)
    local _c = text_default_color
    local _prefix = ""
    local _suffix = ""
    if _selected then
      _c = text_selected_color
      _prefix = "< "
      _suffix = " >"
    end
    gui.text(_x, _y, _prefix..self.name.." : "..tostring(self.object[self.property_name]).._suffix, _c, text_default_border_color)
  end

  function _o:left()
    self.object[self.property_name] = self.object[self.property_name] - 1
    if self.object[self.property_name] < self.min then
      if self.loop then
        self.object[self.property_name] = self.max
      else
        self.object[self.property_name] = self.min
      end
    end
  end

  function _o:right()
    self.object[self.property_name] = self.object[self.property_name] + 1
    if self.object[self.property_name] > self.max then
      if self.loop then
        self.object[self.property_name] = self.min
      else
        self.object[self.property_name] = self.max
      end
    end
  end

  function _o:reset()
    self.object[self.property_name] = self.default_value
  end

  function _o:legend()
    return S.menu.widget.RESET_DEFAULT_LEGEND
  end
  function _o:description()
    if description then
      return description
    else
      return ""
    end
  end
  return _o
end

local function map_menu_item(_name, _object, _property_name, _map_object, _map_property)
  local _o = {}
  _o.name = _name
  _o.object = _object
  _o.property_name = _property_name
  _o.map_object = _map_object
  _o.map_property = _map_property

  function _o:draw(_x, _y, _selected)
    local _c = text_default_color
    local _prefix = ""
    local _suffix = ""
    if _selected then
      _c = text_selected_color
      _prefix = "< "
      _suffix = " >"
    end

    local _str = string.format("%s%s : %s%s", _prefix, self.name, self.object[self.property_name], _suffix)
    gui.text(_x, _y, _str, _c, text_default_border_color)
  end

  function _o:left()
    if self.map_property == nil or self.map_object == nil or self.map_object[self.map_property] == nil then
      return
    end

    if self.object[self.property_name] == "" then
      for _key, _value in pairs(self.map_object[self.map_property]) do
        self.object[self.property_name] = _key
      end
    else
      local _previous_key = ""
      for _key, _value in pairs(self.map_object[self.map_property]) do
        if _key == self.object[self.property_name] then
          self.object[self.property_name] = _previous_key
          return
        end
        _previous_key = _key
      end
      self.object[self.property_name] = ""
    end
  end

  function _o:right()
    if self.map_property == nil or self.map_object == nil or self.map_object[self.map_property] == nil then
      return
    end

    if self.object[self.property_name] == "" then
      for _key, _value in pairs(self.map_object[self.map_property]) do
        self.object[self.property_name] = _key
        return
      end
    else
      local _previous_key = ""
      for _key, _value in pairs(self.map_object[self.map_property]) do
        if _previous_key == self.object[self.property_name] then
          self.object[self.property_name] = _key
          return
        end
        _previous_key = _key
      end
      self.object[self.property_name] = ""
    end
  end

  function _o:reset()
    self.object[self.property_name] = ""
  end

  function _o:legend()
    return S.menu.widget.RESET_DEFAULT_LEGEND
  end

  return _o
end

local function button_menu_item(_name, _validate_function)
  local _o = {}
  _o.name = _name
  _o.validate_function = _validate_function
  _o.last_frame_validated = 0

  function _o:draw(_x, _y, _selected)
    local _c = text_default_color
    if _selected then
      _c = text_selected_color

      if (frame_number - self.last_frame_validated < 5 ) then
        _c = 0xFFFF00FF
      end
    end

    gui.text(_x, _y,self.name, _c, text_default_border_color)
  end

  function _o:validate()
    self.last_frame_validated = frame_number
    if self.validate_function then
      self.validate_function()
    end
  end

  function _o:legend()
    return S.menu.widget.BUTTON_VALIDATE_LEGEND
  end

  return _o
end

local function make_popup(_left, _top, _right, _bottom, _entries)
  local _p = {}
  _p.left = _left
  _p.top = _top
  _p.right = _right
  _p.bottom = _bottom
  _p.entries = _entries

  return _p
end

-- These option lists and pre-built menu items pull their text from the
-- string catalog S, so they must be REBUILT when the language changes at
-- runtime -- otherwise they stay frozen in the load-time language while
-- the rest of the menu (built fresh in get_menu each frame) switches,
-- producing a mixed-language menu. Forward-declared here so localize()
-- and guiRegister share the same upvalues; localize() (below) fills them
-- in and is re-run on a live language switch.
local dummy_neutral, gc_button, roll_direction, guard_action_type
local _push_block_type, counter_attack_button, counter_attack_stick
local counter_attack_random_upback, gc_freq, p2_block_chance, guard
local input_event_type, recording_slot, anak_projectile
local pb_button_menu_item, pb_rev_button_menu_item, gc_button_menu_item
local counter_attack_stick_menu_item, counter_attack_button_menu_item
local guard_action_delay_menu_item, guard_action_frequency_menu_item
local p1_reversal_names, p1_reversal_list_menu_item, p1_reversal_strength_menu_item
local p2_reversal_names, p2_reversal_list_menu_item, p2_reversal_strength_menu_item
local p2_block_chance_menu_item, reversal_calculation_menu_item
local anak_menu_item, lei_lei_stun_menu_item, lilith_gps_menu_item
local enable_slot_1_menu_item, enable_slot_2_menu_item, enable_slot_3_menu_item
local enable_slot_4_menu_item, enable_slot_5_menu_item

-- Helpers below have no string-catalog dependency; some are referenced by
-- guiRegister, so they stay module-level (outside localize).
local function check_for_counter_attack_disabled()
  return training_settings.guard_action ~= 6 and
          training_settings.guard_action ~= 8
end
local function check_for_gc_disabled()
  return training_settings.guard_action ~= 2 -- GC
end
local function check_for_pb_disabled_rev()
  return training_settings.guard_action ~= 0xA -- PB
end
local function check_for_pb_disabled()
  return training_settings.guard_action ~= 0x3 -- PB
end
local function set_p1_reversal_names()
  return charMovesModule.get_player_movelists().P1.reversal_names
end
local function set_p2_reversal_names()
  return charMovesModule.get_player_movelists().P2.reversal_names
end
local function char_specific_reversal_is_disabled()
  return  training_settings.guard_action ~= 4 and
          training_settings.guard_action ~= 7
end
local is_random_playback_on = function() return training_settings.random_playback == false end

-- (Re)build every catalog-derived choice list and menu item. Called once
-- at load and again on a live language change (from guiRegister).
local function localize()
  dummy_neutral = S.menu.choices.DUMMY_NEUTRAL
  gc_button = S.menu.choices.GC_BUTTON
  roll_direction = S.menu.choices.ROLL_DIRECTION
  guard_action_type = S.menu.choices.GUARD_ACTION_TYPE
  _push_block_type = S.menu.choices.PUSH_BLOCK_TYPE
  counter_attack_button = S.menu.choices.COUNTER_ATTACK_BUTTON
  counter_attack_stick = S.menu.choices.COUNTER_ATTACK_STICK
  counter_attack_random_upback = S.menu.choices.PERCENT_5
  gc_freq = S.menu.choices.PERCENT_5
  p2_block_chance = S.menu.choices.PERCENT_5
  guard = S.menu.choices.GUARD
  input_event_type = S.menu.choices.INPUT_EVENT_TYPE
  recording_slot = S.menu.choices.RECORDING_SLOT
  anak_projectile = S.menu.choices.ANAK_PROJECTILE

  pb_button_menu_item = list_menu_item(S.menu.labels.PB_TYPE, training_settings, "pb_type", _push_block_type, 1, S.menu.descriptions.PB_TYPE_DESC_LIST)
  pb_button_menu_item.is_disabled = check_for_pb_disabled

  pb_rev_button_menu_item = list_menu_item(S.menu.labels.PB_TYPE, training_settings, "pb_type_rec", _push_block_type, 1, S.menu.descriptions.PB_TYPE_DESC_LIST)
  pb_rev_button_menu_item.is_disabled = check_for_pb_disabled_rev

  gc_button_menu_item = list_menu_item(S.menu.labels.GC_BUTTON, training_settings, "gc_button", gc_button,1, S.menu.descriptions.GC_BUTTON_DESC_LIST)
  gc_button_menu_item.is_disabled = check_for_gc_disabled

  counter_attack_stick_menu_item = list_menu_item(S.menu.labels.COUNTER_ATTACK_STICK, training_settings, "counter_attack_stick", counter_attack_stick, 1, S.menu.descriptions.COUNTER_ATTACK_STICK_DESC)
  counter_attack_stick_menu_item.is_disabled = check_for_counter_attack_disabled

  counter_attack_button_menu_item = list_menu_item(S.menu.labels.COUNTER_ATTACK_BUTTON, training_settings, "counter_attack_button", counter_attack_button, 1, S.menu.descriptions.COUNTER_ATTACK_BUTTON_DESC)
  counter_attack_button_menu_item.is_disabled = check_for_counter_attack_disabled

  guard_action_delay_menu_item = integer_menu_item(
        S.menu.labels.GC_DELAY, training_settings, "gc_delay", 0, 50, false, 0, 0,
        S.menu.descriptions.GC_DELAY_DESC
      )
  guard_action_delay_menu_item.is_disabled = function()
    return  training_settings.guard_action == 1 or -- None
            training_settings.guard_action == 9 or -- CA Record
            training_settings.guard_action == 5 or -- REV record
            training_settings.guard_action == 7 or -- CA char Specific
            training_settings.guard_action == 4    -- REV char Specific
  end

  guard_action_frequency_menu_item = list_menu_item(S.menu.labels.GC_FREQ, training_settings, "gc_freq", gc_freq,5, S.menu.descriptions.GC_FREQ_DESC)
  guard_action_frequency_menu_item.is_disabled = function() return training_settings.guard_action == 1 end

  p1_reversal_names = set_p1_reversal_names()
  p1_reversal_list_menu_item = list_menu_item(S.menu.labels.P1_REVERSAL_LIST, training_settings, "p1_reversal_list", p1_reversal_names, 1)
  p1_reversal_strength_menu_item = list_menu_item(S.menu.labels.REVERSAL_STRENGTH, training_settings, "p1_reversal_strength", S.menu.choices.REVERSAL_STRENGTH, 1)

  p2_reversal_names = set_p2_reversal_names()
  p2_reversal_list_menu_item = list_menu_item(S.menu.labels.P2_REVERSAL_LIST_INITIAL, training_settings, "p2_reversal_list", p2_reversal_names, 1,  S.menu.descriptions.P2_REVERSAL_LIST_INITIAL_DESC_LIST)
  p2_reversal_list_menu_item.is_disabled = char_specific_reversal_is_disabled
  p2_reversal_strength_menu_item = list_menu_item(S.menu.labels.P2_REVERSAL_STRENGTH, training_settings, "p2_reversal_strength", S.menu.choices.REVERSAL_STRENGTH, 1, nil, S.menu.descriptions.P2_REVERSAL_STRENGTH_DESC)
  p2_reversal_strength_menu_item.is_disabled = char_specific_reversal_is_disabled
  p2_block_chance_menu_item = list_menu_item(S.menu.labels.P2_BLOCK_CHANCE, training_settings, "p2_block_chance", p2_block_chance, 5, nil, S.menu.descriptions.P2_BLOCK_CHANCE_DESC)
  p2_block_chance_menu_item.is_disabled = function() return training_settings.guard ~= 2 and training_settings.guard ~= 4 end

  reversal_calculation_menu_item = checkbox_menu_item(S.menu.labels.TRUE_REVERSAL, training_settings, "true_reversal", false, S.menu.descriptions.TRUE_REVERSAL_DESC)
  reversal_calculation_menu_item.is_disabled = function()
    return  training_settings.guard_action == 1 or -- None
            training_settings.guard_action == 2 or -- PB
            training_settings.guard_action == 3  -- GC
  end

  anak_menu_item = list_menu_item(S.menu.labels.ANAK_PROJECTILE, training_settings, "anak_projectile", anak_projectile ,1, S.menu.descriptions.ANAK_PROJECTILE_DESC)
  anak_menu_item.is_disabled = function()
    return globals and globals.modules.getCharacter(MemoryMap.P1_BASE) ~= "Anakaris"
  end
  lei_lei_stun_menu_item = checkbox_menu_item(S.menu.labels.LEI_LEI_STUN_ITEM, training_settings, "lei_lei_stun_item", false, S.menu.descriptions.LEI_LEI_STUN_ITEM_DESC)
  lei_lei_stun_menu_item.is_disabled = function()
    return globals and globals.modules.getCharacter(MemoryMap.P1_BASE) ~= "Lei-Lei"
  end
  lilith_gps_menu_item = integer_menu_item(S.menu.labels.LILITH_GPS, training_settings, "lilith_gps", 0, 6, false, 0, nil, S.menu.descriptions.LILITH_GPS_DESC)
  lilith_gps_menu_item.is_disabled = function()
    return globals and globals.modules.getCharacter(MemoryMap.P1_BASE) ~= "Lilith"
  end

  enable_slot_1_menu_item = checkbox_menu_item(S.menu.labels.ENABLE_SLOT_1, training_settings, "enable_slot_1", 0, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_1_menu_item.is_disabled = is_random_playback_on
  enable_slot_2_menu_item = checkbox_menu_item(S.menu.labels.ENABLE_SLOT_2, training_settings, "enable_slot_2", 0, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_2_menu_item.is_disabled = is_random_playback_on
  enable_slot_3_menu_item = checkbox_menu_item(S.menu.labels.ENABLE_SLOT_3, training_settings, "enable_slot_3", 0, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_3_menu_item.is_disabled = is_random_playback_on
  enable_slot_4_menu_item = checkbox_menu_item(S.menu.labels.ENABLE_SLOT_4, training_settings, "enable_slot_4", 0, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_4_menu_item.is_disabled = is_random_playback_on
  enable_slot_5_menu_item = checkbox_menu_item(S.menu.labels.ENABLE_SLOT_5, training_settings, "enable_slot_5", 0, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_5_menu_item.is_disabled = is_random_playback_on
end

localize()

local function get_menu() 
return {
    {
        name = S.menu.categories.RECORDING,
        entries = {
          checkbox_menu_item(S.menu.labels.USE_CHARACTER_SPECIFIC_SLOTS, training_settings, 1, "use_character_specific_slots", S.menu.descriptions.USE_CHARACTER_SPECIFIC_SLOTS_DESC),
          list_menu_item(S.menu.labels.RECORDING_SLOT, training_settings, "recording_slot", recording_slot,1,S.menu.descriptions.RECORDING_SLOT_DESC),
          checkbox_menu_item(S.menu.labels.LOOPED_PLAYBACK, training_settings, "looped_playback", 0, S.menu.descriptions.LOOPED_PLAYBACK_DESC),
          checkbox_menu_item(S.menu.labels.USE_RECORDING_SAVESTATE, training_settings, "use_recording_savestate", 0, S.menu.descriptions.USE_RECORDING_SAVESTATE_DESC),
          checkbox_menu_item(S.menu.labels.RANDOM_PLAYBACK, training_settings, "random_playback", 0, S.menu.descriptions.RANDOM_PLAYBACK_DESC),
          enable_slot_1_menu_item,
          enable_slot_2_menu_item,
          enable_slot_3_menu_item,
          enable_slot_4_menu_item,
          enable_slot_5_menu_item,
        }
      },
      {
        name = S.menu.categories.GAUGE,
        entries = {
          integer_menu_item(S.menu.labels.P1_MAX_LIFE, training_settings, "p1_max_life", 0, 288, false, 288, nil, S.menu.descriptions.MAX_LIFE_DESC),
          integer_menu_item(S.menu.labels.P1_REFILL_TIMER, training_settings, "p1_refill_timer", 0, 20, false, 0, nil,S.menu.descriptions.REFILL_TIMER_DESC),
          checkbox_menu_item(S.menu.labels.P1_INFINITE_DF, training_settings, "p1_infinite_df", 0, S.menu.descriptions.INFINITE_DF_DESC),
          integer_menu_item(S.menu.labels.P2_MAX_LIFE, training_settings, "p2_max_life", 0, 288, false, 288, nil, S.menu.descriptions.MAX_LIFE_DESC),
          integer_menu_item(S.menu.labels.P2_REFILL_TIMER, training_settings, "p2_refill_timer", 0, 20, false, 0, nil, S.menu.descriptions.REFILL_TIMER_DESC),
          checkbox_menu_item(S.menu.labels.P2_INFINITE_DF, training_settings, "p2_infinite_df", 0, S.menu.descriptions.INFINITE_DF_DESC),
        }
      },
    {
        name = S.menu.categories.PLAYER,
        entries = {
            list_menu_item(S.menu.labels.DUMMY_NEUTRAL, training_settings, "dummy_neutral", dummy_neutral,1,S.menu.descriptions.DUMMY_NEUTRAL_DESC),
            list_menu_item(S.menu.labels.ROLL_DIRECTION, training_settings, "roll_direction", roll_direction,1, S.menu.descriptions.ROLL_DIRECTION_DESC),
            anak_menu_item,
												lilith_gps_menu_item,
            lei_lei_stun_menu_item,
            checkbox_menu_item(S.menu.labels.TECH_THROWS, training_settings, "p2_throw_tech",0,S.menu.descriptions.TECH_THROWS_DESC),
            list_menu_item(S.menu.labels.MIN_PB_INPUTS, training_settings, "min_pb_inputs", S.menu.choices.MIN_PB_INPUTS, 1, S.menu.descriptions.MIN_PB_INPUTS_DESC);
            list_menu_item(S.menu.labels.GUARD, training_settings, "guard", guard,1, S.menu.descriptions.GUARD_DESC),
            -- integer_menu_item("# Guard Frames", training_settings, "p2_refill_timer", 0, 20, false, 0, nil, S.menu.descriptions.REFILL_TIMER_DESC),

            p2_block_chance_menu_item,
            list_menu_item(S.menu.labels.GUARD_ACTION_TYPE, training_settings, "guard_action", guard_action_type, 1, S.menu.descriptions.GUARD_ACTION_TYPE_DESC_LIST, S.menu.descriptions.GUARD_ACTION_TYPE_DEFAULT_DESC),
            guard_action_frequency_menu_item,
            reversal_calculation_menu_item, 
            counter_attack_stick_menu_item,
            counter_attack_button_menu_item,
            gc_button_menu_item,
            pb_button_menu_item,
            pb_rev_button_menu_item,
            guard_action_delay_menu_item,
            p2_reversal_list_menu_item,
            p2_reversal_strength_menu_item,
        }
    },
    {
      name = S.menu.categories.DISPLAY,
      entries = {
        -- checkbox_menu_item("Use Custom Palettes *at your own risk*", training_settings, "enable_custom_palette", S.menu.descriptions.HUD_DESC),
        -- integer_menu_item("P1 Char Palette", training_settings, "p1_char_palette", 0, 255, false, 0,0,"Scroll through these on char select to see if you like one\nMany do not look good"),
        -- integer_menu_item("P2 Char Palette", training_settings, "p2_char_palette", 0, 255, false, 0,0,"Scroll through these on char select to see if you like one\nMany do not look good"),

        integer_menu_item(S.menu.labels.SCROLL_INPUT_VIEWER, training_settings, "inp_history_scroll", 0, 80, false, 0,0,S.menu.descriptions.SCROLL_INPUT_VIEWER_DESC),
        checkbox_menu_item(S.menu.labels.HUD, training_settings, "display_hud", S.menu.descriptions.HUD_DESC),
        checkbox_menu_item(S.menu.labels.MOVELIST, training_settings, "display_movelist", 1,S.menu.descriptions.MOVELIST_DESC),
        checkbox_menu_item(S.menu.labels.FRAME_DATA, training_settings, "mo_enable_frame_data",0, S.menu.descriptions.FRAME_DATA_DESC),
        checkbox_menu_item(S.menu.labels.RECORDING_GUI, training_settings, "display_recording_gui",1, S.menu.descriptions.RECORDING_GUI_DESC),
        checkbox_menu_item(S.menu.labels.DISPLAY_HITBOXES, training_settings, "display_hitbox_default",1, S.menu.descriptions.DISPLAY_HITBOXES_DESC),
        checkbox_menu_item(S.menu.labels.PB_COUNTER, training_settings, "display_pb_counter",1, S.menu.descriptions.PB_COUNTER_DESC),
        checkbox_menu_item(S.menu.labels.DAMAGE_CALC, training_settings, "show_damage_calc",1, S.menu.descriptions.DAMAGE_CALC_DESC),
        checkbox_menu_item(S.menu.labels.SCROLLING_INPUT, training_settings, "show_scrolling_input",1, S.menu.descriptions.SCROLLING_INPUT_DESC),
        checkbox_menu_item(S.menu.labels.GC_TRAINER, training_settings, "show_gc_trainer", 1,S.menu.descriptions.GC_TRAINER_DESC),
        -- checkbox_menu_item(S.menu.labels.PUSHBOX_DISTANCE, training_settings, "show_x_distance", 1,S.menu.descriptions.PUSHBOX_DISTANCE_DESC),
        list_menu_item(S.menu.labels.PUSHBOX_DISTANCE, training_settings, "show_x_distance", S.menu.choices.SHOW_PUSHBOX_DISTANCE,1,S.menu.descriptions.PUSHBOX_DISTANCE_DESC),

        checkbox_menu_item(S.menu.labels.IAD_TRAINER, training_settings, "display_airdash_trainer", 0,S.menu.descriptions.IAD_TRAINER_DESC),
        checkbox_menu_item(S.menu.labels.DASH_INTERVAL_TRAINER, training_settings, "display_dash_interval_trainer", 0,S.menu.descriptions.DASH_INTERVAL_TRAINER_DESC),
        checkbox_menu_item(S.menu.labels.DASH_TIME_TRAINER, training_settings, "display_dash_length_trainer", 0,S.menu.descriptions.DASH_TIME_TRAINER_DESC),
        checkbox_menu_item(S.menu.labels.SHORT_HOP_COUNTER, training_settings, "display_short_hop_counter", false,S.menu.descriptions.SHORT_HOP_COUNTER_DESC),
        checkbox_menu_item(S.menu.labels.DASH_ATTACK_CANCEL_TRAINER, training_settings, "display_dash_attack_cancel_trainer", false,S.menu.descriptions.DASH_ATTACK_CANCEL_TRAINER_DESC),
        checkbox_menu_item(S.menu.labels.ATTACK_DASH_GAP_TRAINER, training_settings, "display_attack_dash_gap_trainer", false,S.menu.descriptions.ATTACK_DASH_GAP_TRAINER_DESC),
        checkbox_menu_item(S.menu.labels.FRAME_TRAP_TRAINER, training_settings, "display_frame_trap_trainer", false,S.menu.descriptions.FRAME_TRAP_TRAINER_DESC),
        checkbox_menu_item(S.menu.labels.BISHAMON_UBK_TRAINER, training_settings, "display_bishamon_ubk_trainer", false,S.menu.descriptions.BISHAMON_UBK_TRAINER_DESC),
        checkbox_menu_item(S.menu.labels.PB_STATS, training_settings, "display_pb_stats", false,S.menu.descriptions.PB_STATS_DESC),
        checkbox_menu_item(S.menu.labels.JUMP_IN_TRAINER, training_settings, "display_jump_in_trainer", false,S.menu.descriptions.JUMP_IN_TRAINER_DESC),
        checkbox_menu_item(S.menu.labels.SKIP_NEDGE_DISPLAYS, training_settings, "skip_nedge_displays", false, S.menu.descriptions.SKIP_NEDGE_DISPLAYS_DESC)
      }
    },
    {
      name = S.menu.categories.ETC,
      entries = {
        list_menu_item(S.menu.labels.LANGUAGE, training_settings, "language", S.menu.choices.LANGUAGE, 1, S.menu.descriptions.LANGUAGE_DESC),
        checkbox_menu_item(S.menu.labels.BGM_ON, training_settings, "bgm_on", true,S.menu.descriptions.BGM_ON_DESC),
        integer_menu_item(S.menu.labels.GAME_SPEED, training_settings, "game_speed", 0, 3, false, 3, 0, S.menu.descriptions.GAME_SPEED_DESC),
        checkbox_menu_item(S.menu.labels.PUSHBOX_AXIS, training_settings, "display_pushbox_axis",1, S.menu.descriptions.PUSHBOX_AXIS_DESC),
        checkbox_menu_item(S.menu.labels.INVULN_TIMER, training_settings, "show_invuln_timer", false,""),
        checkbox_menu_item(S.menu.labels.MASH_TIMER, training_settings, "show_mash_timer", false,""),
        checkbox_menu_item(S.menu.labels.THROW_INVULN_TIMER, training_settings, "show_throw_invuln_timer", false,""),
        checkbox_menu_item(S.menu.labels.CURSE_TIMER, training_settings, "show_curse_timer", false,""),
        checkbox_menu_item(S.menu.labels.PB_TIMER, training_settings, "show_pb_timer", false,""),
        checkbox_menu_item(S.menu.labels.PB_PUSHBACK_TIMER, training_settings, "show_pb_pushback_timer", false,""),
        checkbox_menu_item(S.menu.labels.PURSUIT_INDICATOR, training_settings, "show_pursuit_indicator", false, ""),
        checkbox_menu_item(S.menu.labels.MOVE_STRENGTH_TESTING, training_settings, "show_move_strength", false,""),
        checkbox_menu_item(S.menu.labels.PROJECTILE_COUNT_LIMITER_TESTING, training_settings, "show_projectile_count_limiter", false,""),
      }
    }
}
end


local main_menu_selected_index = 1
local sub_menu_selected_index = 1
local current_popup = nil

local function togglemenu()
	globals.ui.show_menu =  not globals.ui.show_menu
	if globals.ui.show_menu then
		globals.modules.controllerModule.disable_both_players()
	else 
		globals.modules.controllerModule.enable_both_players()
		globals.modules.inpHistoryModule.reset_inp_history_scroll()
	end
end
local is_main_menu_selected = true
local menuModule = {
    ["registerStart"] = function()
      return{
        togglemenu = togglemenu,
      }
    end,
    ["guiRegister"] = function()
      -- Apply a language change made in the Language menu item live, so
      -- the menu (and HUD) re-render in the new language this frame
      -- instead of waiting for a script reload. Cheap when unchanged.
      -- A change here also counts as an explicit language choice, so the
      -- first-run picker won't prompt afterward.
      if S.refresh() then
        training_settings.language_selected = true
        util.save_training_data()
        localize() -- rebuild catalog-derived items/choices in the new language
      end
      p1_reversal_names = set_p1_reversal_names()
      p2_reversal_names = set_p2_reversal_names()
      p1_reversal_list_menu_item = list_menu_item(S.menu.labels.P1_REVERSAL_LIST, training_settings, "p1_reversal_list", p1_reversal_names, 1, nil, S.menu.descriptions.P2_REVERSAL_LIST_DESC )
      p2_reversal_list_menu_item = list_menu_item(S.menu.labels.P2_REVERSAL_LIST, training_settings, "p2_reversal_list", p2_reversal_names, 1, nil, S.menu.descriptions.P2_REVERSAL_LIST_DESC)
      p2_reversal_list_menu_item.is_disabled = char_specific_reversal_is_disabled

      p2_reversal_strength_menu_item = list_menu_item(S.menu.labels.P2_REVERSAL_STRENGTH, training_settings, "p2_reversal_strength", S.menu.choices.REVERSAL_STRENGTH, 1, nil, S.menu.descriptions.P2_REVERSAL_STRENGTH_DESC)
      p2_reversal_strength_menu_item.is_disabled = char_specific_reversal_is_disabled
      
      menu = get_menu()
      
      if globals then
        globals.stats.p1_current_move_list = p1_reversal_names
        globals.stats.p2_current_move_list = p2_reversal_names
      end

        -- globals.ui.show_menu = true
        if globals.ui.show_menu then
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
      
          function _sub_menu_down()
            sub_menu_selected_index = sub_menu_selected_index + 1
            _current_entry = menu[main_menu_selected_index].entries[sub_menu_selected_index]
            if sub_menu_selected_index > #menu[main_menu_selected_index].entries then
              is_main_menu_selected = true
            elseif _current_entry.is_disabled ~= nil and _current_entry.is_disabled() then
              _sub_menu_down()
            end
          end
      
          function _sub_menu_up()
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
      
          -- screen size 383,223
          local _gui_box_bg_color = 0x293139FF
          local _gui_box_outline_color = 0x840000FF
          local _menu_box_left = 23
          local _menu_box_top = 15
          local _menu_box_right = 360
          local _menu_box_bottom = 195
          gui.box(_menu_box_left, _menu_box_top, _menu_box_right, _menu_box_bottom, _gui_box_bg_color, _gui_box_outline_color)
      
          local _bar_x = _menu_box_left + 10
          local _bar_y = _menu_box_top + 6
          local _base_offset = 0
          for i = 1, #menu do
            local _offset = 0
            local _c = text_disabled_color
            local _t = menu[i].name
            if is_main_menu_selected and i == main_menu_selected_index then
              _t = "< ".._t.." >"
              _c = text_selected_color
            elseif i == main_menu_selected_index then
              _c = text_default_color
              _offset = 8
            else
              _offset = 8
            end
            gui.text(_bar_x + _offset + _base_offset, _bar_y, _t, _c, text_default_border_color)
            _base_offset = _base_offset + (#menu[i].name + 5) * 4
          end
      
      
          local _menu_x = _menu_box_left + 10
          local _menu_y = _menu_box_top + 23
          local _menu_y_interval = 10
          local _menu_x_interval = 10
          local _menu_y_second_column = false
          local _draw_index = 0
          for i = 1, #menu[main_menu_selected_index].entries do            
            if menu[main_menu_selected_index].entries[i].is_disabled == nil or not menu[main_menu_selected_index].entries[i].is_disabled() then
              if _draw_index > 10 then _menu_x_interval = 150 else _menu_x_interval = 0 end
              if _draw_index > 10 then _menu_y_second_column = true else _menu_y_second_column = false end
              if not _menu_y_second_column then 
                menu[main_menu_selected_index].entries[i]:draw(_menu_x + _menu_x_interval, _menu_y + _menu_y_interval * _draw_index, not is_main_menu_selected and not current_popup and sub_menu_selected_index == i)
              else 
                menu[main_menu_selected_index].entries[i]:draw(_menu_x + _menu_x_interval, (_menu_y - 110) + _menu_y_interval * _draw_index, not is_main_menu_selected and not current_popup and sub_menu_selected_index == i)
              end 
              _draw_index = _draw_index + 1
            end
          end
      
          -- recording slots special display
          -- if main_menu_selected_index == 3 then
          --   local _t = string.format("%d frames", #recording_slots[training_settings.current_recording_slot].inputs)
          --   gui.text(_menu_box_left + 83, _menu_y + 2 * _menu_y_interval, _t, text_disabled_color, text_default_border_color)
          -- end
      
          if not is_main_menu_selected then
            if menu[main_menu_selected_index].entries[sub_menu_selected_index].legend then
              gui.text(_menu_x, _menu_box_bottom - 12, menu[main_menu_selected_index].entries[sub_menu_selected_index]:legend(), text_disabled_color, text_default_border_color)
            end
            if menu[main_menu_selected_index].entries[sub_menu_selected_index].description then
              local description = menu[main_menu_selected_index].entries[sub_menu_selected_index]:description()
              gui.text(_menu_x, _menu_box_bottom - 45, description, text_disabled_color, text_default_border_color)
            end
          end
      
          -- popup
          if current_popup then
            gui.box(current_popup.left, current_popup.top, current_popup.right, current_popup.bottom, _gui_box_bg_color, _gui_box_outline_color)
      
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
              gui.text(_menu_x, current_popup.bottom - 12, current_popup.entries[current_popup.selected_index]:legend(), text_disabled_color, text_default_border_color)
            end
          end
      
        else
          gui.box(0,0,0,0,0,0) -- if we don't draw something, what we drawed from last frame won't be cleared
        end
    end
}

return menuModule
