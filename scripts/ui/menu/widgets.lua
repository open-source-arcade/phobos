--[[
  Barrel module: the 8 widget constructors were split by widget type into
  scripts/ui/menu/widgets/ (each fully self-contained, no cross-widget
  dependencies). This file re-assembles the same export table so
  tree.lua's `Widgets.list_menu_item(...)` etc. calls keep working
  unchanged.
]]

return {
  gauge_menu_item = require './scripts/ui/menu/widgets/gauge',
  textfield_menu_item = require './scripts/ui/menu/widgets/textfield',
  checkbox_menu_item = require './scripts/ui/menu/widgets/checkbox',
  list_menu_item = require './scripts/ui/menu/widgets/list',
  integer_menu_item = require './scripts/ui/menu/widgets/integer',
  map_menu_item = require './scripts/ui/menu/widgets/map',
  button_menu_item = require './scripts/ui/menu/widgets/button',
  make_popup = require './scripts/ui/menu/widgets/popup',
}
