#!/usr/bin/env lua
--[[
  Off-emulator test runner. No external deps (no busted); plain Lua 5.1.

    Run from the repo root:   lua scripts/tests/run.lua

  Adds a loader that resolves FBNeo-style `require 'scripts.x'` paths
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

-- A custom loader used to sit here resolving the old cwd-relative
-- `require './scripts/foo/bar'` form. Every require is a plain dotted module
-- name now, which package.path resolves by itself, so the loader had nothing
-- left to match and is gone.

local H = require("harness")

-- Register new spec files here as they're added.
local specs = {
  "ringbuffer_spec",
  "reactive_spec",
  "raw_state_service_spec",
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
  "char_moves_ex_spec",
  "move_eligibility_spec",
  "input_checks_spec",
  "chain_renda_spec",
  "breakpoints_spec",
  "harness_spec",
  "timeline_spec",
  "tape_spec",
  "observers_spec",
  "anim_block_spec",
  "phase_model_spec",
  "wakeup_model_spec",
  "recorder_spec",
  "situation_spec",
  "css_grid_spec",
  "streams_spec",
  "savestate_library_spec",
  "input_history_spec",
  "snapshot_history_spec",
  "alloc_profiler_spec",
  "app_spec",
  "sync_probe_spec",
  "sync_panel_spec",
  "pipeline_probe_spec",
  "frameskip_spec",
  "vsav_test_menu_spec",
  "macro_timing_spec",
  "verdict_spec",
  "phase_strip_spec",
  "fill_policy_spec",
  "macro_oracle_spec",
  "macro_oracle_sweep_spec",
  "macro_take_spec",
  "puppet_spec",
  "key_owner_spec",
  "wakeup_scenario_spec",
  "wakeup_coach_spec",
  "pointer_panel_spec",
  "moves_panel_spec",
  "moves_state_spec",
  "sprite_map_spec",
  "sprite_explorer_spec",
  "video_registers_spec",
  "video_readout_spec",
  "anim_observations_spec",
  "anim_tagger_spec",
  "evidence_spec",
  "figure_spec",
  "rom_anim_spec",
  "prejump_spec",
  "qbee_float_spec",
  "stance_spec",
  "guard_spec",
  "airborne_spec",
  "video_layers_spec",
  "hud_elements_spec",
  "margin_layout_spec",
  "provenance_row_spec",
  "game_scale_spec",
  "phase_reason_spec",
  "move_index_spec",
  "scrub_spec",
  "scrub_click_spec",
  "scrub_readout_spec",
  "tape_marks_spec",
  "body_lane_spec",
  "binding_contract_spec",
  "margin_tape_spec",
  "hotkey_bindings_spec",
  "machine_jump_spec",
  "savestate_take_spec",
  "transport_spec",
  "transport_rows_spec",
  "scrub_rebuild_spec",
  "settings_keys_spec",
  "i18n_locale_spec",
  "vocabulary_spec",
  -- LAST ON PURPOSE. It installs the fork's own bindings (`vsav`, `rewind`,
  -- `margin`) and drives PhaseStrip.draw for real, so it is the spec with the
  -- most globals in flight -- and running it last means a leak here cannot be
  -- mistaken for a defect in anything else. It restores through
  -- Fake.install()'s name list either way; the ordering is belt and braces.
  "draw_path_spec",
  -- ABSOLUTELY LAST. It asserts on what every spec above left in `_G`, so
  -- anything registered after it is outside what it can see.
  "leak_spec",
}

for _, s in ipairs(specs) do
  print("== " .. s .. " ==")
  require(s)
end

os.exit(H.run() and 0 or 1)
