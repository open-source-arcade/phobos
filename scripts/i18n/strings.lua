--[[
  i18n loader with live language switching.

  Consumers do `local S = require 'scripts.i18n.strings'` and stay
  language-agnostic. This returns a STABLE catalog table whose contents
  can be re-pointed to a different language at runtime (S.refresh()), so
  a language change applies without reloading the whole Lua script.

  Each scripts/strings_<code>.lua is a complete, standalone PRECOMPILED
  table (see tools/build_locales.lua). They are pulled in with `require`,
  so each locale file is parsed at most ONCE and cached; switching
  languages just re-points this catalog's top-level sections at the
  already-loaded locale table -- bounded memory (at most the 3 locale
  tables resident), no per-switch allocation, GC-clean.

  Language = training_settings.language, a 1-based index into LANGUAGES,
  persisted in training_settings.json. At module load (during the require
  phase, before load_training_data() runs) the global still holds
  config.lua defaults, so the INITIAL value is read from the settings
  file. At runtime refresh() reads the live global (current, reflects
  menu changes immediately -- no per-frame file I/O).

  Reserved keys on the returned table: S.refresh() and S.current() (see
  bottom). They are prefixed plainly and are the only non-section keys;
  section re-pointing preserves them.

  Caveat: a value a module captures ONCE at load (e.g.
  rawStateService's button_names = S.raw_state_service.BUTTON_NAMES)
  won't update on a live switch -- only until the next full reload. All
  per-frame reads (menu, HUD) switch live.
]]

-- index -> strings_<code>.lua. The roster is owned by languages.lua so the
-- set of shipped locales is stated once; see the header there.
local ROSTER = require 'scripts.i18n.languages'
local LANGUAGES = {}
for i, entry in ipairs(ROSTER) do LANGUAGES[i] = entry.code end

local function idx_from_file()
	local ok, content = pcall(function()
		local fh = io.open("training_settings.json", "r")
		if not fh then return nil end
		local c = fh:read("*a"); fh:close(); return c
	end)
	if ok and content then
		local m = content:match('"language"%s*:%s*(%d+)')
		if m then return tonumber(m) end
	end
	return nil
end

local function idx_from_global()
	if type(training_settings) == "table" and type(training_settings.language) == "number" then
		return training_settings.language
	end
	return nil
end

-- require the precompiled catalog for an index, English on any failure.
local function load_locale(idx)
	local code = LANGUAGES[idx] or "en"
	if code == "en" then
		return require 'scripts.i18n.strings_en'
	end
	local ok, catalog = pcall(require, './scripts/i18n/strings_' .. code)
	if ok and type(catalog) == "table" then
		return catalog
	end
	return require 'scripts.i18n.strings_en'
end

local S = {}
local loaded_idx

-- Re-point S's section tables at the selected locale, in place, so every
-- consumer that already holds `S` sees the new language. Reserved
-- control keys (below) are preserved.
local function apply(idx)
	local src = load_locale(idx)
	for k in pairs(S) do
		if not (type(k) == "string" and (k == "refresh" or k == "current")) then
			S[k] = nil
		end
	end
	for k, v in pairs(src) do
		S[k] = v
	end
	loaded_idx = idx
end

-- Re-read the selected language and switch if it changed. Returns true
-- if a switch happened. Cheap to call every frame (reads the global,
-- no file I/O; does nothing when unchanged).
function S.refresh()
	local idx = idx_from_global() or loaded_idx or 1
	if idx ~= loaded_idx then
		apply(idx)
		return true
	end
	return false
end

-- Current language index (1-based into LANGUAGES).
function S.current()
	return loaded_idx
end

apply(idx_from_file() or 1)

return S
