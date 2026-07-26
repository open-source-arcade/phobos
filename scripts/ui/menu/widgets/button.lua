-- luacheck: ignore button_menu_item
-- First live consumer: the Matchup category's "Load This Matchup" item
-- (scripts/ui/menu/tree.lua). The old `frame_number` reads were a bare
-- global that nothing ever set -- fine while the constructor was dormant,
-- an arithmetic-on-nil error the moment it draws selected -- so the
-- press-flash clock is emu.framecount() now.

local S = require 'scripts.i18n.strings'
local Render = require 'scripts.ui.menu.render'

local function now_frame()
  return (emu and emu.framecount) and emu.framecount() or 0
end

local function button_menu_item(_name, _validate_function)
  local _o = {}
  _o.name = _name
  _o.validate_function = _validate_function
  _o.last_frame_validated = -1000

  function _o:draw(_x, _y, _selected)
    local _c = text_default_color
    if _selected then
      _c = Render.text_selected_color

      if (now_frame() - self.last_frame_validated < 5 ) then
        _c = 0xFFFF00FF
      end
    end

    Render.draw_text(_x, _y,self.name, _c, Render.text_default_border_color)
  end

  function _o:validate()
    self.last_frame_validated = now_frame()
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
