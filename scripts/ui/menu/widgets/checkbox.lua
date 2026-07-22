local S = require './scripts/i18n/strings'
local Render = require './scripts/ui/menu/render'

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
      _c = Render.text_selected_color
      _prefix = "< "
      _suffix = " >"
    end

    local _value = ""
    if self.object[self.property_name] then
      _value = S.menu.widget.YES
    else
      _value = S.menu.widget.NO
    end
    Render.draw_text(_x, _y, _prefix..self.name.." : ".._value.._suffix, _c, Render.text_default_border_color)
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

return checkbox_menu_item
