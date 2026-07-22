--[[
  Builds and returns the shared `globals` table -- moved out of
  vsav_training_master_script.lua so the entrypoint doesn't also carry a
  ~75-line table literal. The master script still does `globals =
  require './scripts/globals'`, so `globals` itself stays a real global
  (every other file reads/writes it as a bare global already) -- this
  file just builds the value, it doesn't reach into _G itself.

  Depends on training_settings already being set by the time this runs --
  true as long as this is required from roughly the same place in the
  master script the table literal used to sit. (show_position/show_meter/
  show_life were dropped as dead during the globals.config namespacing
  pass -- that check was scoped to exclude vsavscriptv2.lua (explicitly
  out of scope for this refactor otherwise), which turned out to still
  read all three as globals.show_life/show_meter/show_position in its
  own hud() function. Restored 2026-07-20 as real
  config.lua/training_settings.json fields instead, once the resulting
  runtime crash (globals.options.display_hud indexing nil -- .options
  also moved, to globals.config.options, during this same pass) made the
  gap obvious. Similarly, show_p2 and
  p1_can_pursuit/p2_can_pursuit/p1_ground_special/p2_ground_special were
  dropped during the globals.stats pass: show_p2 had zero readers
  anywhere including vsavscriptv2.lua (checked, this time), and the
  can_pursuit/ground_special fields were only ever written from
  commented-out lines in dummyState.lua -- the live values stay
  module-local there. quiet_framedata moved out of this file entirely
  during the macro-options migration -- it's now training_settings.
  quiet_framedata / globals.config.options.quiet_framedata like every
  other training setting, not a globals.config field of its own.)
]]

local inpHistoryModule         = require './scripts/ui/inputHistory'
local dummyStateModule         = require './scripts/state/dummyState'
local rawStateServiceModule    = require './scripts/state/rawStateService'
local playerStateServiceModule = require './scripts/state/playerStateService'

local globals

globals = {
	-- Handles to other modules/services -- set once at startup (mostly in
	-- hooks/register-start.lua), read everywhere. Namespaced separately
	-- from game/UI state below since these never change shape at runtime.
	modules = {
		controllerModule = nil,
		util = nil,
		menuModule = nil,
		inpHistoryModule = nil,
		getCharacter = nil,
		get_bishamon_ubk_ranges_by_char = nil,
		set_last_data = function (fd)
			globals.ui.last_fd = fd
		end,
		frameskipService = require "./scripts/core/frameskip-service",
		history_service_p1 = inpHistoryModule.get_history_p1(),
		history_service_p2 = inpHistoryModule.get_history_p2(),
		-- dummy_state_service can be read/subbed by anyone
		dummy_state_service = dummyStateModule.dummy_state_service(),
		-- this should only get called in 1 script for consistent timing
		dummy_state_service_updater = dummyStateModule.dummy_state_service_updater,
		truth = rawStateServiceModule,
		player_state_service = playerStateServiceModule,
	},

	-- Settings. options is the live training_settings snapshot, refreshed
	-- every frame (set in hooks/register-start.lua and
	-- hooks/register-before.lua) -- nil here is a placeholder, not the
	-- steady-state value.
	config = {
		options = nil,
	},

	-- Per-frame derived game state, refreshed every frame in
	-- hooks/register-before.lua (game_state itself is also refreshed
	-- directly by gameState.lua's own registerBefore). nil/{} here are
	-- placeholders, not steady-state values.
	state = {
		game_state = nil,
		dummy = nil,
		char_moves = nil,
		pushboxes = {},
		timers = {},
		current_frame = nil,
		_input = {},
		desired_stage = nil,
		dmg_calc = {
			p2_red_life = training_settings.p2_max_life,
			p2_white_life = training_settings.p2_max_life,
			p1_red_life = training_settings.p1_max_life,
			p1_white_life = training_settings.p1_max_life,
		},
	},

	-- Menu/HUD/recording UI state.
	ui = {
		show_menu = false,
		controlling_p1 = true,
		save_state = nil,
		macroLua = nil,
		last_fd = "",
		gc_event = "p1_gc_none",
		-- Live per-player input log (numeric [1]/[2], not P1/P2 keys),
		-- read/written every frame by inputHistory.lua and reset by
		-- hooks/savestate.lua on load. Used to hold a second, dead
		-- P1/P2-keyed table under this same name/slot -- gated behind a
		-- gather_graph_data flag that was never set anywhere (orphaned
		-- from the same debug-graph feature removed earlier), it got
		-- overwritten with {} every frame and never actually read. That
		-- dead structure and its only producer, inputHistory.lua's
		-- make_input_history_entry_for_graph, were deleted outright, and
		-- this field repurposed for the real data that used to live in a
		-- same-named bare global in inputHistory.lua instead.
		input_history = {{}, {}},
	},

	-- Trend/history tracking for HUD trainer stats (dash timing, jump-in
	-- windows, pushblock attempts, pursuit windows) -- reset on hotkey
	-- ("clear stats") and refreshed per-frame in playerObject.lua /
	-- timers.lua / hooks/register-before.lua. nil/{} here are placeholders,
	-- not steady-state values.
	stats = {
		airdash_heights = {},
		time_between_dashes = {},
		dash_length_frames = {},
		short_hop_counter = {},
		total_pb_attempt_counter = {},
		successful_pb_counter = {},
		time_between_dash_start_attack_start = {},
		time_between_attack_end_dash_start = {},
		frames_between_attacks = {},
		jump_in_frames = {},
		last_dash_ended = nil,
		last_dash_started = nil,
		last_attack_started = nil,
		last_attack_ended = nil,
		p2_hit_or_block_begin = nil,
		p2_hit_or_block_end = nil,
		jump_in_attack_start = nil,
		jump_in_attack_end = nil,
		-- how many frames of last_dummy_dict (the prev/current snapshot history
		-- playerObject.lua and guardCancel.lua diff against) to retain. Was two
		-- separately-named fields before (graph_data_max, set twice in the same
		-- table literal -- a real duplicate-key bug where the second value, 100,
		-- silently always won), tangled up with the now-removed dead debug-graph
		-- feature. This is the value that was actually in effect.
		dummy_snapshot_history_max = 100,
		p1_last_pursuit_length = nil,
		p2_last_pursuit_length = nil,
		-- Per-frame reversal-move lookup lists, refreshed in menu.lua, read
		-- by dummyState.lua's char-specific-reversal lookups.
		p1_current_move_list = nil,
		p2_current_move_list = nil,
	},
}

return globals
