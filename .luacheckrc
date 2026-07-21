-- luacheck config for the VSAV training script (Lua 5.1 / LuaJIT under FBNeo).
-- Run: luacheck scripts
std = "luajit"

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
  -- Legacy cross-file function APIs: defined in one file, called bare in
  -- others. Real smell (TODO: convert to module methods), declared here so
  -- luacheck stays actionable rather than fixed by breaking their callers.
  "make_player_object", "read_player_vars", "setloop", "tablelength",
}
