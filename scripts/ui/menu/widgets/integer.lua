local S = require './scripts/i18n/strings'
local Render = require './scripts/ui/menu/render'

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
      _c = Render.text_selected_color
      _prefix = "< "
      _suffix = " >"
    end
    Render.draw_text(_x, _y, _prefix..self.name.." : "..tostring(self.object[self.property_name]).._suffix, _c, Render.text_default_border_color)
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

return integer_menu_item
