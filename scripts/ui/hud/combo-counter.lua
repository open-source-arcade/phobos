--[[
  HUD readout for scripts/trackers/combo-tracker.lua, styled after
  scripts/ui/hud/pushblock.lua's draw_pb_counter (gui.rect background +
  gui.text label, gated on a globals.config.options flag).

  Ported from peon2's fbneo-training-mode (code/hud.lua's drawComboHUD --
  see https://github.com/peon2/fbneo-training-mode). Deliberately not
  peon2's exact layout (their version shows Damage/Combo/Total across
  three lines with per-state colour swapping) -- condensed to hits+damage
  on one line, matching this codebase's own single-line HUD stat style
  (draw_pb_counter, timers.lua's draw_*_timer).

  NOT called from scripts/ui/hud.lua's guiRegister list yet -- see project
  instructions on not wiring new UI into the live menu/HUD during this
  prep pass. Exists and is callable, matching the same
  globals.config.options.display_combo_counter-gated shape draw_pb_counter
  already uses, so wiring it in later is a one-line addition to hud.lua
  plus a config.lua default, not a rewrite.
]]

local S = require './scripts/i18n/strings'

-- state: one combo-tracker slot (state[1] or state[2] from
-- combo-tracker.lua's ComboTracker.get_state()). x/y: top-left corner.
local function draw_combo_counter(state, x, y)
	if globals.config.options.display_combo_counter ~= true then return end
	if state == nil then return end

	local hits = state.active and state.hits or state.last_hits
	local damage = state.active and state.damage or state.last_damage
	if hits == 0 then return end

	local color = state.active and "#00FF00" or "#FFFFFF"
	gui.text(x, y, S.combo_tracker.HITS_PREFIX .. hits, color)
	gui.text(x, y + 9, S.combo_tracker.DAMAGE_PREFIX .. damage, color)
end

return {
	draw_combo_counter = draw_combo_counter,
}
