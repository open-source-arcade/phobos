-- Grouped by category for readability only -- keys, defaults, and the
-- persisted training_settings.json shape are unchanged. Table-literal key
-- order has no effect on the resulting Lua table, so this reorder is
-- behavior-neutral.
local default_training_settings = {
	----------------------------------------------------------------
	-- Guard cancel / guard behavior
	----------------------------------------------------------------
	gc_button = 1,
	gc_freq = 1,
	gc_delay = 1,
	guard_action = 1,
	guard = 1,
	true_reversal = false,
	p1_reversal_list = 1,
	p1_reversal_strength = 1,
	p2_reversal_list = 1,
	p2_reversal_strength = 1,

	----------------------------------------------------------------
	-- Pushblock
	----------------------------------------------------------------
	pb_type = 1,
	push_block_type = 1,
	pb_type_rec = 0,
	min_pb_inputs = 1,

	----------------------------------------------------------------
	-- Counter attack
	----------------------------------------------------------------
	counter_attack = 1,
	counter_attack_random_upback = 1,
	counter_attack_button = 1,
	counter_attack_stick = 1,

	----------------------------------------------------------------
	-- Dummy behavior / character-specific setups
	----------------------------------------------------------------
	dummy_neutral = 1,
	roll_direction = 1,
	throw_tech = true,
	block_chance = 1,
	anak_projectile = 1,
	lei_lei_stun_item = 0,
	lilith_gps = 0,

	----------------------------------------------------------------
	-- Recording / macro playback / slots
	----------------------------------------------------------------
	recording_slot = 4,
	random_playback = false,
	enable_slot_1 = false,
	enable_slot_2 = true,
	enable_slot_3 = false,
	enable_slot_4 = false,
	enable_slot_5 = false,
	use_character_specific_slots = true,
	looped_playback = true,
	display_recording_gui = false,
	use_recording_savestate = false,
	delay_after = false,
	-- WHO FILLS THE OPEN WAKEUP REGION in the scenario feature (hotkey 6).
	-- A 1-based index into WakeupScenario.POLICY_NAMES -- the list is owned
	-- there, not restated here, because a second copy of it is how the choice
	-- and the behaviour drift apart. 3 = "roll toward", the behaviour a wakeup
	-- scenario most wants on the other side.
	wakeup_scenario_policy = 3,
	-- Migrated from macro-options.lua (the standalone MacroLua library's
	-- config file) -- these four are read once at script-load time, before
	-- training_settings.json is merged in, so a training_settings.json
	-- override won't take effect until the next full script reload, same
	-- as when they lived in macro-options.lua. See macro.lua.
	path = ".\\macro\\",
	playkey = "semicolon",
	recordkey = "numpad/",
	togglepausekey = "quote",
	toggleloopkey = "numpad+",
	longwait = 4,
	longpress = 10,
	longline = 60,
	framemame = true,

	----------------------------------------------------------------
	-- Health / timers / match setup
	----------------------------------------------------------------
	infinite_time = true,
	p1_refill_timer = 1,
	p2_refill_timer = 1,
	p1_max_life = 288,
	p2_max_life = 288,
	p1_infinite_df = true,
	p2_infinite_df = true,
	p1_instant_meter_refill = false,
	p2_instant_meter_refill = false,
	display_combo_counter = false,
	game_speed = 3,
	bgm_on = true,
	-- Operator test-menu settings, driven by scripts/trainers/vsav-test-menu.lua.
	-- 1-based indices into that module's SETTINGS lists, and 1 is always
	-- "Game Default" -- it writes nothing, so these defaults leave an existing
	-- cabinet config exactly as it was.
	test_difficulty = 1,
	test_damage_level = 1,
	test_bats_per_game = 1,
	test_auto_guard_select = 1,
	test_y_flip = 1,
	-- Video layer hiding, driven by scripts/trainers/vsav-video-layers.lua.
	-- 1 = "Game Default", which asserts nothing at all, so the shipped
	-- default renders exactly as an untouched build does. 2 = "Hidden".
	-- These reach the EMULATOR's nBurnLayer / nSpriteEnable, never emulated
	-- memory, so they do not travel inside a savestate and cannot affect a
	-- rollout.
	--
	-- The keys and their bits are OWNED by that module's MENU_ITEMS; this is
	-- only the default for each. A key missing from training_settings.json
	-- keeps the value here (utilities/training_data.lua merges, it does not
	-- replace), so an existing settings file picks the new rows up at Game
	-- Default without being touched.
	video_hide_background = 1,   -- nBurnLayer scroll1|scroll2|scroll3
	video_hide_sprites = 1,      -- nBurnLayer bit 0 -- the whole object plane
	video_hide_scroll1 = 1,      -- nBurnLayer bit 1
	video_hide_scroll2 = 1,      -- nBurnLayer bit 2
	video_hide_scroll3 = 1,      -- nBurnLayer bit 3
	-- nSpriteEnable's 8 per-priority-band bits. [MEASURED 2026-08-07] only
	-- band 7 has anything in it in VSAV; bands 0-6 are exposed and labelled
	-- "(empty)" rather than hidden, because a switch that silently does
	-- nothing is worse than one that says so.
	video_hide_band0 = 1,
	video_hide_band1 = 1,
	video_hide_band2 = 1,
	video_hide_band3 = 1,
	video_hide_band4 = 1,
	video_hide_band5 = 1,
	video_hide_band6 = 1,
	video_hide_band7 = 1,
	-- Matchup menu: 1-based indices into char-select's selectable roster
	-- (the 15 fighters in id order; Random Select excluded). Defaults are
	-- the game's own CSS starting cursors: Demitri and Morrigan.
	matchup_p1_char = 2,
	matchup_p2_char = 6,
	-- i18n: 1-based index into strings.lua's LANGUAGES list (1 = English,
	-- 2 = Japanese, 3 = Spanish). Read by scripts/strings.lua to pick the
	-- locale. Changing it in the menu applies live (see strings.refresh).
	language = 1,
	-- Set true once the user has chosen a language (via the first-run
	-- picker or the menu). While false, scripts/language-picker.lua shows
	-- the one-time in-game language prompt at startup.
	language_selected = false,

	----------------------------------------------------------------
	-- Character palette
	----------------------------------------------------------------
	enable_custom_palette = true,
	p1_char_palette = 0,
	p2_char_palette = 0,

	----------------------------------------------------------------
	-- HUD / display toggles / trainer overlays
	----------------------------------------------------------------
	-- Restored (2026-07-20): vsavscriptv2.lua's hud() still gates its
	-- life/meter/position readout on these, unconditionally reading them
	-- as globals.show_life/show_meter/show_position (that file is legacy,
	-- untouched by this refactor otherwise). They were dropped as dead
	-- during the globals.config namespacing pass -- that check was
	-- correctly scoped to exclude vsavscriptv2.lua, but that also meant
	-- these three genuinely-live reads were missed. Defaults match what
	-- macro-options.lua used to ship before it was folded into this file.
	show_life = true,
	show_meter = true,
	show_position = false,
	display_pushbox_axis = false,
	display_movelist = false,
	show_hitboxes = false,
	mo_enable_frame_data = true,
	display_hitbox_default = true,
	display_hud = true,
	input_event_type = 0,
	show_move_strength = 0,
	show_pb_pushback_timer = 0,
	show_pb_timer = 0,
	show_throw_invuln_timer = 0,
	show_mash_timer = 0,
	show_pursuit_indicator = false,
	show_invuln_timer = 0,
	display_airdash_trainer = 0,
	show_x_distance = 1,
	display_dash_interval_trainer = false,
	display_dash_length_trainer = false,
	display_short_hop_counter = false,
	display_dash_attack_cancel_trainer = false,
	display_attack_dash_gap_trainer = false,
	display_frame_trap_trainer = false,
	show_projectile_count_limiter = 0,
	display_bishamon_ubk_trainer = false,
	display_pb_stats = false,
	display_jump_in_trainer = false,
	----------------------------------------------------------------
	-- The margins around the game (the "Margins" menu category)
	----------------------------------------------------------------
	-- Every one of these is 1 = Default, and Default asserts nothing: an
	-- entirely absent options table resolves to the same arrangement these
	-- values do -- P1's inputs left, P2's right, the phase legend along the
	-- bottom, Auto thickness, the game free to shrink.
	-- scripts/ui/margin-layout.lua owns what each index MEANS; these are only
	-- the starting choices, and an illegal one falls back rather than arming a
	-- layout the menu could not produce.
	--
	-- The input viewer's own settings (mode, how many entries, how long they
	-- are kept) are deliberately NOT here. They belong to the Input Viewer
	-- panel in the second window, which is their only writer -- one fact with
	-- two writers is the failure this project keeps paying for.
	margin_inputs_p1 = 1,
	margin_inputs_p2 = 1,
	margin_legend = 1,
	margin_thick_left = 1,
	margin_thick_right = 1,
	margin_thick_top = 1,
	margin_thick_bottom = 1,
	margin_shrink_game = 1,

	-- Migrated from macro-options.lua. use_hb_config/hb_config_* are read
	-- once in cps2-hitboxes.lua's registerStart, not per-frame, so a
	-- training_settings.json edit needs a script reload (registerStart
	-- re-runs on ROM (re)start) to take effect, same as before.
	quiet_framedata = false,
	use_hb_config = true,
	hb_config_blank_screen = false,
	-- KNOWN ISSUE: hb_config_draw_axis is read but never actually
	-- consulted -- cps2-hitboxes.lua unconditionally forces draw_axis to
	-- true whenever use_hb_config is on. Preserved as-is (not fixed here);
	-- carried forward from macro-options.lua where the same dead read
	-- existed.
	hb_config_draw_axis = false,
	hb_config_draw_pushboxes = false,
	hb_config_draw_throwable_boxes = true,
	hb_config_no_alpha = true,
}

local configModule = {
  ["default_training_settings"] = default_training_settings,
  ["registerBefore"] = function()
    local config_matrix = training_settings
    return config_matrix
  end
}

return configModule
