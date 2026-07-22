-- luacheck: ignore make_popup
-- Unused menu widget -- fully working, just not yet wired into any
-- current menu item. Kept intentionally for whenever a feature needs one.

local function make_popup(_left, _top, _right, _bottom, _entries)
  local _p = {}
  _p.left = _left
  _p.top = _top
  _p.right = _right
  _p.bottom = _bottom
  _p.entries = _entries

  return _p
end

return make_popup
