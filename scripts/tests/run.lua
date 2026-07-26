#!/usr/bin/env lua
--[[
  Off-emulator test runner. No external deps (no busted); plain Lua 5.1.

    Run from the repo root:   lua scripts/tests/run.lua

  Adds a loader that resolves FBNeo-style `require './scripts/x'` paths
  from the repo root, so specs can pull in project modules the same way
  the emulator does. Only PURE modules run off-emulator; anything that
  touches host globals (emu / memory / gui / globals / Rx) needs a fixture
  that stubs them first -- that's the groundwork this harness exists for.
]]

package.path = table.concat({
  "./scripts/tests/?.lua",
  "./scripts/?.lua",
  "./scripts/vendor/?.lua",
  "./scripts/vendor/?/init.lua",
  package.path,
}, ";")

-- FBNeo-style './scripts/foo/bar' require resolver (5.1 package.loaders,
-- 5.2+ package.searchers).
table.insert(package.loaders or package.searchers, 1, function(name)
  if name:sub(1, 2) ~= "./" then return nil end
  local file = name:gsub("^%./", "") .. ".lua"
  local f = io.open(file, "r")
  if not f then return "\n\tno file '" .. file .. "' (test resolver)" end
  f:close()
  return assert(loadfile(file))
end)

local H = require("harness")

-- Register new spec files here as they're added.
local specs = {
  "ringbuffer_spec",
  "reactive_spec",
  "safe_spec",
  "hotkey_events_spec",
  "state_events_spec",
  "replay_fixture_spec",
  "stage_data_spec",
  "utilities_spec",
  "utilities_character_spec",
  "sound_spec",
  "rolling_spec",
  "vsav_character_quirks_spec",
  "vsav_status_vocab_spec",
  "vsav_option_vocab_spec",
  "combo_tracker_spec",
  "meter_lock_spec",
  "round_timer_spec",
  "move_conditions_spec",
}

for _, s in ipairs(specs) do
  print("== " .. s .. " ==")
  require(s)
end

os.exit(H.run() and 0 or 1)
