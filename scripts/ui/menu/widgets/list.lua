local S = require 'scripts.i18n.strings'
local Render = require 'scripts.ui.menu.render'
local Defaults = require 'scripts.ui.menu.defaults'

-- `_default_value` is a fallback; `:reset()` prefers scripts/config.lua's
-- declared default. See scripts/ui/menu/defaults.lua.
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
      _c = Render.text_selected_color
      _prefix = "< "
      _suffix = " >"
    end
    Render.draw_text(_x, _y, _prefix..self.name.." : "..tostring(self.list[self.object[self.property_name]]).._suffix, _c, Render.text_default_border_color)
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
    -- A list index outside 1..#list draws the literal text "nil" (this row
    -- concatenates tostring(list[i])), so an out-of-range declared default is
    -- refused here rather than rendered. `pb_type_rec = 0` did exactly that.
    local v = Defaults.of(self.object, self.property_name, self.default_value)
    if type(v) ~= "number" or v < 1 or v > #self.list then
      v = self.default_value
    end
    self.object[self.property_name] = v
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

return list_menu_item
