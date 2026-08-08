local S = require 'scripts.i18n.strings'
local Render = require 'scripts.ui.menu.render'
local Defaults = require 'scripts.ui.menu.defaults'

-- `_default_value` is a FALLBACK now, not the answer: `:reset()` asks
-- scripts/ui/menu/defaults.lua, which prefers scripts/config.lua's declared
-- default for the key. This row is where the bug was: `0` is truthy in Lua, 14
-- rows passed `0` meaning "off", and reset turned them ON and saved. See
-- defaults.lua for the whole argument and settings_keys_spec.lua for the check.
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
    -- COERCED, because this widget's value is drawn by truthiness and toggled
    -- with `not`, and a number in it is the defect this replaced. `0` means
    -- OFF -- 14 rows passed `0` plainly meaning that -- and `not not 0` would
    -- be TRUE, so a plain truthiness coercion reintroduces the whole bug.
    -- Only the fallback path can be a number now (config.lua declares real
    -- booleans, and settings_keys_spec.lua asserts it), but the widget must
    -- not depend on that to be correct.
    local v = Defaults.of(self.object, self.property_name, self.default_value)
    if v == 0 then v = false end
    self.object[self.property_name] = not not v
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
