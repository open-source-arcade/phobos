-- luacheck: ignore gauge_menu_item
-- Unused menu widget -- fully working, just not yet wired into any
-- current menu item. Kept intentionally for whenever a feature needs one.
-- `_o.player_id = _player_id` is a pre-existing bare-global read (no
-- `_player_id` parameter exists) -- dead in practice since this
-- constructor is never invoked; preserved as-is, not this pass's job.

local S = require './scripts/i18n/strings'
local util = require './scripts/utilities'
local Render = require './scripts/ui/menu/render'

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
      _c = Render.text_selected_color
      _prefix = "< "
      _suffix = " >"
    end
    Render.draw_text(_x, _y, _prefix..self.name.." : ", _c, Render.text_default_border_color)

    local _box_width = self.gauge_max / self.unit
    local _box_top = _y + 1
    local _box_left = _x + util.get_text_width("< "..self.name.." : ") - 1
    local _box_right = _box_left + _box_width
    local _box_bottom = _box_top + 4
    Render.draw_box(_box_left, _box_top, _box_right, _box_bottom, text_default_color, Render.text_default_border_color)
    local _content_width = self.object[self.property_name] / self.unit
    Render.draw_box(_box_left, _box_top, _box_left + _content_width, _box_bottom, self.fill_color, 0x00000000)
    for _i = 1, self.subdivision_count - 1 do
      local _line_x = _box_left + _i * self.gauge_max / (self.subdivision_count * self.unit)
      Render.draw_line(_line_x, _box_top, _line_x, _box_bottom, Render.text_default_border_color)
    end

    Render.draw_text(_box_right + 2, _y, _suffix, _c, Render.text_default_border_color)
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

return gauge_menu_item
