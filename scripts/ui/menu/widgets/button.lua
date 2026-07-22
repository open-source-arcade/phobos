-- luacheck: ignore button_menu_item
-- Unused menu widget -- fully working, just not yet wired into any
-- current menu item. Kept intentionally for whenever a feature needs one.
-- The `frame_number` reads are a pre-existing bare-global read -- dead in
-- practice since this constructor is never invoked; preserved as-is, not
-- this pass's job.

local S = require './scripts/i18n/strings'
local Render = require './scripts/ui/menu/render'

local function button_menu_item(_name, _validate_function)
  local _o = {}
  _o.name = _name
  _o.validate_function = _validate_function
  _o.last_frame_validated = 0

  function _o:draw(_x, _y, _selected)
    local _c = text_default_color
    if _selected then
      _c = Render.text_selected_color

      if (frame_number - self.last_frame_validated < 5 ) then
        _c = 0xFFFF00FF
      end
    end

    Render.draw_text(_x, _y,self.name, _c, Render.text_default_border_color)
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

return button_menu_item
