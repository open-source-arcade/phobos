--[[ Where a menu widget's "Reset to default" gets its value.

  ONE FACT, ONE WRITER. Until 2026-08-08 every widget carried its own
  `default_value` argument and `:reset()` assigned it verbatim, independent of
  scripts/config.lua. The two disagreed on 23 keys, and 26 of the 47 checkbox
  rows passed `0`, `1` or `true` -- so pressing Reset on a checkbox turned it
  ON, because `0` is TRUTHY in Lua:

      lua -e 'local v=0; if v then print("0 is TRUTHY") end'   -- prints

  navigation.lua saves immediately after a reset, so that was destructive
  rather than cosmetic: it wrote the wrong value to training_settings.json on
  the spot.

  THE RESOLUTION ORDER, and why it is this way round:

    1. scripts/config.lua's declared default for the key, when the widget is
       bound to the live training_settings table and that key is declared.
       config.lua is the shipped default by definition -- app.lua:52 binds
       `training_settings` to that very table -- so "reset to default" can only
       mean "put back what config.lua declares".
    2. otherwise the widget's own `_default_value` argument. That path is for a
       widget bound to something that is NOT the settings table (none exist
       today) and for a key config.lua does not declare.

  Path 2 is a FALLBACK, not a second opinion. scripts/tests/settings_keys_spec.lua
  asserts that every key a tree.lua widget names is declared in config.lua, and
  that every literal a widget passes AGREES with config.lua -- so for the menu
  as it ships the two are the same value and path 2 is unreachable. The spec is
  the thing that keeps it that way; this module alone would only make a
  disagreement silent instead of destructive.

  The table identity check matters. `training_settings` is a bare global that
  app.lua binds once; a widget bound to some other table must not inherit a
  settings default that happens to share a key name.

  IT READS `declared_defaults`, NOT `default_training_settings`. Those are two
  tables and only one of them still holds defaults at runtime -- app.lua:52
  aliases the live global to `default_training_settings` and the JSON is merged
  into it, so reading that one would hand `:reset()` back the value it is
  trying to replace and reset would silently do nothing. config.lua takes the
  copy at file-load time and explains why there.
]]

local config = require 'scripts.config'

local Defaults = {}

Defaults.declared = config.declared_defaults

-- The value `:reset()` should assign. `fallback` is the widget's own
-- `_default_value` argument.
function Defaults.of(object, property_name, fallback)
  if object ~= nil and object == training_settings
     and type(property_name) == "string" then
    local declared = Defaults.declared[property_name]
    if declared ~= nil then return declared end
  end
  return fallback
end

return Defaults
