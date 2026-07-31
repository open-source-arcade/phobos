-- luacheck config for the VSAV training script (Lua 5.1 / LuaJIT under FBNeo).
-- Run: luacheck scripts
std = "luajit"

-- This codebase uses long lines by convention (memory maps, HUD layout,
-- i18n strings); the length check just adds noise. Keep luacheck focused on
-- correctness (undefined/unused globals, shadowing, dead code).
max_line_length = false

-- Folder-level excludes only -- the reorg grouped every one of the old
-- individual-file excludes (dkjson/macro/input-display/input-modules into
-- vendor/, vsavscriptv2 into legacy/, framecount/frameskipHandler into
-- archive/) inside one of these, so the old per-file entries are gone.
exclude_files = {
  "scripts/vendor/",   -- vendored third-party libs (incl. macro/input-display/dkjson/ser)
  "scripts/legacy/",   -- frozen legacy (vsavscriptv2.lua); do not lint/edit
  "scripts/tests/",    -- test scaffolding intentionally stubs globals
  "scripts/examples/", -- standalone demos
  "scripts/archive/",  -- archived/dead reference scripts
}

-- Globals the FBNeo Lua host injects (read-only from our side).
read_globals = {
  "emu", "memory", "gui", "joypad", "savestate", "input", "bit",
  "mame", "fba", "gens", "FCEU", "pcsx", "snes9x", "vba",
  -- fbneo-rr's own additions: the CPU/breakpoint surface the RE probes drive
  -- (cpu.setbreak/getregister/clearbreak). Every investigate_* script using it
  -- was reporting "accessing undefined variable cpu" as permanent noise.
  "cpu",
  -- The ImGui binding, likewise a host global. Every panel in scripts/dev/
  -- has been reporting it undefined since the first one was written, which
  -- is 21 warnings on pointer-panel.lua alone -- enough noise to hide a real
  -- one. Note the two binding quirks that luacheck cannot catch for you:
  -- TextColored takes 0-255 components, not floats, and Checkbox returns
  -- (changed, new_value).
  "imgui",
}

-- Intentional project-wide bare globals (documented in globals.lua's header).
-- Anything flagged 111 ("setting undefined global") that ISN'T here is a leak.
globals = {
  "globals", "training_settings", "training_settings_file",
  "player_objects", "last_dummy_dict", "P1", "P2",
  "text_default_color", "serialize",
}
