--[[
  One-time, first-run in-game language prompt.

  Shows a small overlay at startup asking the user to choose a language,
  until they confirm one (training_settings.language_selected becomes
  true, persisted). Its own text is English and the option names are
  language names ("English"/"Japanese"/"Spanish"), so the picker itself
  renders on the stock font even before any CJK/extended-glyph font work
  -- the user can always read and dismiss it.

  Driven from hooks/gui-register.lua: while is_pending() is true that
  hook calls update() (which draws + reads input) and skips the normal
  training display. On confirm it saves the choice and applies it live
  via strings.refresh(), so no reload is needed.
]]

local util = require './scripts/utilities'
local S = require './scripts/i18n/strings'

local selected = nil          -- 1-based; initialised to current setting on first frame
local last_inputs = nil       -- previous-frame joypad.get() for rising-edge detection
local done_this_session = false

local LanguagePicker = {}

-- Language display names, kept in sync with strings.lua's LANGUAGES /
-- the menu's language choice list (English names, not translated).
local function names()
	return S.menu.choices.LANGUAGE or { "English" }
end

function LanguagePicker.is_pending()
	if done_this_session then return false end
	if type(training_settings) ~= "table" then return false end
	return training_settings.language_selected ~= true
end

local function confirm()
	training_settings.language = selected
	training_settings.language_selected = true
	util.save_training_data()
	S.refresh() -- apply the chosen language immediately
	done_this_session = true
end

function LanguagePicker.update()
	local list = names()
	local n = #list
	if selected == nil then
		selected = (type(training_settings.language) == "number") and training_settings.language or 1
		if selected < 1 or selected > n then selected = 1 end
	end

	-- Rising-edge input on P1 stick/LP (a value that is falsy when not
	-- pressed, truthy when pressed).
	local cur = joypad.get()
	local function edge(name)
		return cur[name] and not (last_inputs and last_inputs[name])
	end
	if edge("P1 Down") then selected = (selected % n) + 1 end
	if edge("P1 Up") then selected = ((selected - 2) % n) + 1 end
	local confirmed = edge("P1 Weak Punch") or edge("P1 Start")
	last_inputs = cur
	if confirmed then
		confirm()
		return
	end

	-- Draw the overlay.
	local x1, y1, x2, y2 = 91, 66, 291, 158
	gui.box(x1, y1, x2, y2, 0x000000DD, 0xFFFFFFFF)
	gui.text(x1 + 12, y1 + 8, "Select Language", 0xFFFFFFFF)
	for i = 1, n do
		local sel = (i == selected)
		local color = sel and 0xFFFF00FF or 0xBBBBBBFF
		local prefix = sel and "> " or "  "
		gui.text(x1 + 20, y1 + 26 + (i - 1) * 11, prefix .. tostring(list[i]), color)
	end
	gui.text(x1 + 12, y2 - 14, "Up/Down: choose   LP/Start: confirm", 0x888888FF)
end

return LanguagePicker
