--[[
  Example: a debug-dump helper built on the vendored `inspect` + `serpent`.

    inspect -> human-readable; ideal for the new ImGui Lua console and for
               print-debugging live tables (globals.state.dummy, game_state).
    serpent -> machine-readable AND re-loadable Lua; snapshot state to disk
               and read it back (see replay_fixture.lua).

  Standalone demo -- not wired into anything. Promote dump() into
  scripts/utilities.lua if it earns its keep.
]]

local inspect = require './scripts/vendor/inspect'
local serpent = require './scripts/vendor/serpent'

local M = {}

-- Pretty, depth-bounded print of any value (the depth guard keeps a huge
-- `globals` from flooding the console).
function M.dump(value, label)
  local text = inspect(value, { depth = 4 })
  if label then print("== " .. label .. " ==") end
  print(text)
  return text
end

-- Compact one-line form, for HUD/console overlays where space is tight.
function M.line(value)
  return serpent.line(value, { comment = false })
end

-- Usage (inside the running script):
--   local dbg = require './scripts/examples/dump'
--   dbg.dump(globals.state.dummy, "dummy state")
--   gui.text(4, 4, dbg.line({ hp = 90, guarding = true }))

return M
