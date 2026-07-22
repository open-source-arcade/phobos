-- luacheck config for the VSAV training script (Lua 5.1 / LuaJIT under FBNeo).
-- Run: luacheck scripts
std = "luajit"

-- This codebase uses long lines by convention (memory maps, HUD layout,
-- i18n strings); the length check just adds noise. Keep luacheck focused on
-- correctness (undefined/unused globals, shadowing, dead code).
max_line_length = false

exclude_files = {
  "scripts/vendor/",          -- vendored third-party libs
  "scripts/vsavscriptv2.lua", -- frozen legacy; do not lint/edit
  "scripts/dkjson.lua",       -- vendored JSON
  "scripts/tests/",           -- test scaffolding intentionally stubs globals
  "scripts/examples/",        -- standalone demos
  "scripts/archive/",         -- archived/dead reference scripts
  "scripts/input-display.lua", -- vendored; shares col/inp/module globals by design
  "scripts/input-modules.lua", -- its dofile-loaded config (same shared-global system)
  "scripts/macro.lua",         -- vendored MacroLua; global-style API (setloop, macrolua, ...)
  "scripts/frameskipHandler.lua", -- dead: required nowhere (superseded by frameskip-service)
}

-- Globals the FBNeo Lua host injects (read-only from our side).
read_globals = {
  "emu", "memory", "gui", "joypad", "savestate", "input", "bit",
  "mame", "fba", "gens", "FCEU", "pcsx", "snes9x", "vba",
}

-- Intentional project-wide bare globals (documented in globals.lua's header).
-- Anything flagged 111 ("setting undefined global") that ISN'T here is a leak.
globals = {
  "globals", "training_settings", "training_settings_file",
  "player_objects", "last_dummy_dict", "P1", "P2",
  "text_default_color", "serialize",
}
