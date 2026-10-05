--[[
  i18n Phase 1: a central catalog of every real player-facing/debug
  string in scripts/, namespaced by originating file. This is DATA ONLY
  -- nothing in the codebase reads from this file yet. Phase 2 (a later,
  separate pass) rewrites call sites to reference these keys instead of
  their own literals. No language-selection/loader mechanism exists yet
  either -- this is English text only, laid out so a future locale file
  can mirror this same key structure.

  Excluded from extraction (not real translatable text): Lua table keys
  used as identifiers (["registerStart"]), require() paths, hotkey
  symbol codes (single letters like "U"/"D"/"L"/"R"), memory-map/config
  field names, UI decoration symbols ("< ", " >", "_"), and empty
  strings (nothing to translate).

  Progress: Phase 1 extraction complete for every non-vendored-excluded
  file -- menu, hud, timers, cps2-hitboxes, healthAndMeter,
  framedata, tech-hit-inputs, input-display, gui-register, guardCancel,
  utilities, rawStateService, macro, and vsavscriptv2. (vsavscriptv2's
  move-input notation is represented by translatable tokens only --
  Punch/Kick/PP/KK/Taunt/Any Attack -- not the full numpad strings; see
  that section's comment.)
]]

return {
	menu = {
		-- Reusable widget legend/status text (menu.lua's gauge_menu_item/
		-- checkbox_menu_item/list_menu_item/integer_menu_item/map_menu_item/
		-- button_menu_item/textfield_menu_item widget factories).
		widget = {
			RESET_DEFAULT_LEGEND = "MP: Reset to default",
			TEXTFIELD_EDIT_LEGEND = "LP/Right: Next   MP/Left: Previous   LK: Leave edition",
			TEXTFIELD_IDLE_LEGEND = "LP: Edit   MP: Reset to default",
			BUTTON_VALIDATE_LEGEND = "LP: Validate",
			YES = "yes",
			NO = "no",
		},

		-- Choice-list arrays (the option text a list_menu_item cycles
		-- through and displays as the current value).
		choices = {
			DUMMY_NEUTRAL = { "None", "Down Back", "Down", "Down Forward", "Back", "Forward", "Up Back", "Up", "Up Forward" },
			GC_BUTTON = { "None", "Punch", "Kick", "Three Punch", "Three Kick" },
			ROLL_DIRECTION = { "None", "Towards", "Away", "Random (All)", "Random (Left/Right Only)" },
			GUARD_ACTION_TYPE = { "None", "Guard Cancel", "Push Block", "Reversal - Character Specific", "Reversal - Recording", "Reversal - Specified", "Counter Attack - Character Specific", "Counter Attack - Specified", "Counter Attack - Recording", "PB Recording" },
			PUSH_BLOCK_TYPE = { "None", "All Light (6 frames)", "All Medium (6 frames)", "All Heavy (6 frames)", "Ascending (LP,LK,MP,MK,HP,HK)", "Descending (HP,HK,MP,MK,LP,LK)" },
			COUNTER_ATTACK_BUTTON = { "None", "LP", "LK", "MP", "MK", "HP", "HK", "MP+HP", "MK+HK", "LP+LK", "MP+MK", "HP+HK" },
			COUNTER_ATTACK_STICK = { "none", "up", "up-back", "down-back", "up-forward", "down-forward", "QCF", "QCB", "HCF", "HCB", "DPF", "DPB", "360", "720", "back dash", "back dash cancel", "forward dash", "forward dash cancel", "Character Specific" },
			-- Shared verbatim by counter_attack_random_upback/gc_freq/block_chance
			-- in the original source (three separately-declared but byte-identical lists).
			PERCENT_5 = { "None", "25%", "50%", "75%", "100%" },
			GUARD = { "None", "Stand Block", "autoguard", "All Guard" },
			INPUT_EVENT_TYPE = { "None", "Guard Cancel", "Push Block" },
			RECORDING_SLOT = { "Last Recording", "Slot 1", "Slot 2", "Slot 3", "Slot 4", "Slot 5" },
			ANAK_PROJECTILE = { "None", "Bulleta St.Hk", "Bulleta Missile", "Demitri Chaos Flare", "Morrigan Soul Fist", "Morrigan Air Soul Fist", "Anakaris Curse", "Aulbath Sonic Wave", "Lei-Lei Anki Oh", "Lillith Soul Flash", "Jedah Dio Sega" },
			-- Shared verbatim by p1_reversal_strength/p2_reversal_strength (both call sites).
			REVERSAL_STRENGTH = { "Light", "Medium", "Heavy", "ES" },
			MIN_PB_INPUTS = { "Normal", "4", "5", "6" },
			SHOW_PUSHBOX_DISTANCE = { "Off", "X Only", "X,Y,Triangle" },
			-- Interface-language selector options. Index matches the roster
			-- in scripts/i18n/languages.lua, which is the ONE place the set
			-- of shipped locales is named -- this list must stay the same
			-- length and order, and i18n_locale_spec.lua fails if it drifts.
			-- Displayed as language names, not translated per-locale, so a
			-- user who cannot read the current language can still find
			-- their own. APPEND only: the index is the persisted setting.
			LANGUAGE = { "English", "Japanese", "Spanish", "Portuguese", "French" },

			-- Operator test-menu settings. Index 1 is always "Game Default"
			-- and writes nothing. The numbered entries are the cabinet test
			-- menu's OWN options in its own order -- entry N writes byte
			-- N-1 -- so they are labelled by position rather than by an
			-- effect nobody has measured. Which damage level is hardest,
			-- and whether "1 bat" means one round or one life bar, are not
			-- claimed here because they have not been checked.
			TEST_DIFFICULTY = { "Game Default", "1", "2", "3", "4", "5", "6", "7", "8" },
			TEST_DAMAGE_LEVEL = { "Game Default", "1", "2", "3", "4" },
			TEST_BATS_PER_GAME = { "Game Default", "1", "2", "3", "4" },
			-- Off is byte 0 for both settings that use this list, and that
			-- direction is from the ROM rather than assumed: each one is
			-- reached by a TST.B / BEQ that skips the feature on zero
			-- (auto-guard 0x020AF8, Y-flip 0x01EAE0).
			TEST_ON_OFF = { "Game Default", "Off", "On" },

			-- Video layer hiding. Same contract as the test-menu lists:
			-- index 1 is "Game Default" and asserts nothing at all, so the
			-- picture is untouched until asked. There is deliberately no
			-- "Shown" -- Game Default already means "put back exactly what
			-- was there", and a third state that force-enables a layer
			-- would fight whoever else set it.
			VIDEO_HIDE = { "Game Default", "Hidden" },

			-- The margins around the game. Index order is fixed by
			-- MarginLayout.PLACE_CHOICES / THICK_PX / SHRINK_* -- these are
			-- LABELS for those indices, so reordering one without the other
			-- silently arms a different layout than the one that is shown.
			MARGIN_PLACE = { "Default", "Left", "Right", "Top", "Bottom", "Off" },
			-- Index 1 is Default: for an input column that is the FIXED design
			-- width (a constant, so the game never resizes under you); for a
			-- band it is the published content's own height. 2..8 are fixed
			-- pixel steps -- a menu list cannot offer a slider. Auto is LAST,
			-- appended rather than inserted, so a settings file written before
			-- it existed still selects the width it selected then.
			MARGIN_THICK = { "Default", "60 px", "90 px", "120 px", "160 px",
			                 "200 px", "240 px", "300 px", "Auto (fit content)" },
			MARGIN_SHRINK = { "Default", "May Shrink Game", "Never Shrink Game" },
		},

		-- Menu-tab/section names (get_menu()'s top-level `name` fields).
		categories = {
			RECORDING = "Recording",
			GAUGE = "Gauge",
			PLAYER = "Player",
			DISPLAY = "Display",
			MATCHUP = "Matchup",
			ETC = "Etc",
			TEST_MENU = "Test Menu",
			VIDEO = "Video",
			MARGINS = "Margins",
		},

		-- Menu item labels + descriptions. *_DESC holds a single string;
		-- *_DESC_LIST holds a per-choice-index array (for list_menu_item's
		-- _item_description table form).
		labels = {
			PB_TYPE = "Push Block Type",
			GC_BUTTON = "Guard Cancel Button",
			COUNTER_ATTACK_STICK = "Reversal/Counter Input Motion",
			COUNTER_ATTACK_BUTTON = "Reversal/Counter Button",
			GC_DELAY = "GC/PB/uf/ub/f/b dash cancel delay",
			GC_FREQ = "Guard Action Frequency",
			P1_REVERSAL_LIST = "P1 Reversal List",
			REVERSAL_STRENGTH = "Reversal Strength",
			P2_REVERSAL_LIST_INITIAL = "P2 Character Available Reversals",
			P2_REVERSAL_LIST = "P2 Reversal List",
			P2_REVERSAL_STRENGTH = "Strength",
			P2_BLOCK_CHANCE = "P2 Random Guard %",
			TRUE_REVERSAL = "True Reversal",
			ANAK_PROJECTILE = "Anak Projectile",
			LEI_LEI_STUN_ITEM = "Lei-Lei Always Stun Item",
			LILITH_GPS = "Gloomy Puppet Show",
			ENABLE_SLOT_1 = "Enable Slot 1",
			ENABLE_SLOT_2 = "Enable Slot 2",
			ENABLE_SLOT_3 = "Enable Slot 3",
			ENABLE_SLOT_4 = "Enable Slot 4",
			ENABLE_SLOT_5 = "Enable Slot 5",
			USE_CHARACTER_SPECIFIC_SLOTS = "Use Character Specific Slots",
			RECORDING_SLOT = "Recording Slot",
			LOOPED_PLAYBACK = "Looped Playback",
			USE_RECORDING_SAVESTATE = "Use Savestate Upon Recording",
			RANDOM_PLAYBACK = "Use Random Recording Slot",
			P1_MAX_LIFE = "P1 Max Life",
			P1_REFILL_TIMER = "P1 Refill Timer (seconds)",
			P1_INFINITE_DF = "P1 Infinite Dark Force",
			P2_MAX_LIFE = "P2 Max Life",
			P2_REFILL_TIMER = "P2 Refill Timer (seconds)",
			P2_INFINITE_DF = "P2 Infinite Dark Force",
				INFINITE_TIME = "Infinite Round Timer",
				P1_INSTANT_METER_REFILL = "P1 Instant Meter Refill",
				P2_INSTANT_METER_REFILL = "P2 Instant Meter Refill",
			DUMMY_NEUTRAL = "Pose",
			ROLL_DIRECTION = "Wakeup",
			TECH_THROWS = "Tech Throws",
			MIN_PB_INPUTS = "Minimum PB Inputs",
			GUARD = "Guard",
			GUARD_ACTION_TYPE = "Guard Action Type",
			HUD = "HUD",
			MOVELIST = "Movelist",
			FRAME_DATA = "Frame Data",
			RECORDING_GUI = "Recording GUI",
			DISPLAY_HITBOXES = "Display Hitboxes",
			PB_COUNTER = "Show Pushblock Counter",
				COMBO_COUNTER = "Show Combo Counter",
			DAMAGE_CALC = "Show Damage Calc",
			GC_TRAINER = "Show GC Trainer",
			PUSHBOX_DISTANCE = "Show Pushbox Distance",
			IAD_TRAINER = "Show IAD Trainer",
			DASH_INTERVAL_TRAINER = "Show Dashes Interval",
			DASH_TIME_TRAINER = "Show Dash Time",
			SHORT_HOP_COUNTER = "Show Short Hop Counter",
			DASH_ATTACK_CANCEL_TRAINER = "Show Dash Attack Cancel Trainer",
			ATTACK_DASH_GAP_TRAINER = "Show Attack Dash Gap Trainer",
			FRAME_TRAP_TRAINER = "Show Frame Trap Trainer",
			BISHAMON_UBK_TRAINER = "Show Bishamon UBK Trainer",
			PB_STATS = "Show PB Stats",
			JUMP_IN_TRAINER = "Show Jump In Trainer",
			BGM_ON = "BGM On",
			GAME_SPEED = "Game Speed",
			TEST_DIFFICULTY = "Difficulty",
			TEST_DAMAGE_LEVEL = "Damage Level",
			TEST_BATS_PER_GAME = "Bats Per Game",
			TEST_AUTO_GUARD_SELECT = "Auto-Guard Free Select",
			TEST_Y_FLIP = "Flip Screen Vertically",
			VIDEO_HIDE_BACKGROUND = "Hide Background",
			-- Named for what it does, not for what was asked for. The HUD
			-- cannot be hidden on its own -- see VIDEO_HIDE_SPRITES_DESC.
			VIDEO_HIDE_SPRITES = "Hide Fighters + HUD",
			VIDEO_HIDE_SCROLL1 = "Scroll 1",
			VIDEO_HIDE_SCROLL2 = "Scroll 2",
			VIDEO_HIDE_SCROLL3 = "Scroll 3",
			VIDEO_HIDE_BAND0 = "Band 0 (empty)",
			VIDEO_HIDE_BAND1 = "Band 1 (empty)",
			VIDEO_HIDE_BAND2 = "Band 2 (empty)",
			VIDEO_HIDE_BAND3 = "Band 3 (empty)",
			VIDEO_HIDE_BAND4 = "Band 4 (empty)",
			VIDEO_HIDE_BAND5 = "Band 5 (empty)",
			VIDEO_HIDE_BAND6 = "Band 6 (empty)",
			VIDEO_HIDE_BAND7 = "Band 7 (all objects)",
			HUD_HIDE_P1_NAME = "P1 Name Plate",
			HUD_HIDE_P2_NAME = "P2 Name Plate",
			HUD_HIDE_P1_FRAME = "P1 Bar Surround",
			HUD_HIDE_P2_FRAME = "P2 Bar Surround",
			HUD_HIDE_P1_OUTER = "P1 Outer Pair",
			HUD_HIDE_P2_OUTER = "P2 Outer Pair",
			HUD_HIDE_P1_GAUGE = "P1 Life Bar",
			HUD_HIDE_P2_GAUGE = "P2 Life Bar",
			VIDEO_SHOW_EVERYTHING = "Show Everything",
			MARGIN_INPUTS_P1 = "P1 Input Viewer",
			MARGIN_INPUTS_P2 = "P2 Input Viewer",
			MARGIN_LEGEND = "Phase Legend",
			MARGIN_THICK_LEFT = "Left Margin Size",
			MARGIN_THICK_RIGHT = "Right Margin Size",
			MARGIN_THICK_TOP = "Top Margin Size",
			MARGIN_THICK_BOTTOM = "Bottom Margin Size",
			MARGIN_SHRINK = "Game May Shrink",
			PUSHBOX_AXIS = "Display Pushbox X Center",
			INVULN_TIMER = "Show Invuln Timer",
			MASH_TIMER = "Show Mash Timer",
			THROW_INVULN_TIMER = "Show Throw Invulnerability Timer",
			CURSE_TIMER = "Show Curse Timer",
			PB_TIMER = "Show Push Block Timer",
			PB_PUSHBACK_TIMER = "Show Push Block Push Back Timer",
			PURSUIT_INDICATOR = "Show Pursuit Indicator",
			MOVE_STRENGTH_TESTING = "Testing: PB Delayed Pushback Bug ",
			PROJECTILE_COUNT_LIMITER_TESTING = "Testing: Projectile Count Limiter ",
			LANGUAGE = "Language",
			MATCHUP_P1 = "P1 Character",
			MATCHUP_P2 = "P2 Character",
			MATCHUP_GO = "Load This Matchup",
		},

		descriptions = {
			PB_TYPE_DESC_LIST = {
				"No push block will be performed",
				"A light Push block will be input.\n his takes 12 frames e.g.: (lp, no input) x 6 ",
				"A medium Push block will be input.\nThis takes 12 frames e.g.: (mp, no input) x 6 ",
				"A heavy Push block will be input.\nThis takes 12 frames e.g.: (hp, no input) x 6 ",
				"An ascending push block will be input.\nThis takes 6 frames",
				"A descending push block will be input.\nThis takes 6 frames",
			},
			GC_BUTTON_DESC_LIST = { "Choose a GC button" },
			COUNTER_ATTACK_STICK_DESC = "The motion to be input on reversal or counters.Note that these are manually\nperformed after the reversal window E.G. the direction is x many frames \nafter frame perfect where x is the number of inputs needed to perform \nthe move in general prefer character specific 1f specials",
			COUNTER_ATTACK_BUTTON_DESC = "In general the strength of move used\nIf stick is set to none this can be used as a counterpoke",
			GC_DELAY_DESC = "Generally this option delays the guard action.\nUse for a later GC or PB\nor to create jump + button, or dash + button scenarios",
			GC_FREQ_DESC = "Use to randomize whether the guard action is performed",
			P2_REVERSAL_LIST_INITIAL_DESC_LIST = { "Use a reversal teehee" },
			P2_REVERSAL_LIST_DESC = "These are 1f reversals triggered with code hacks. The inputs are not performed.\nPlease use caution! For instance throws cannot be done with lights\nEX should be done with the ES value",
			P2_REVERSAL_STRENGTH_DESC = "The strength of the reversal,\nPlease use normal game values (e.g. EX for EX moves)",
			P2_BLOCK_CHANCE_DESC = "Randomize Blocking",
			TRUE_REVERSAL_DESC = "Setting this to true means a true reversal will be used\nOn turbo speed a true frame one reversal is only possible 75% of the time,\nDue to the lack of granularity of FBNeo's LUA implementation other reversal\nactions are about 1-2 frames past earliest reversal time",
			ANAK_PROJECTILE_DESC = "Choose Which Projectile Anakaris has eaten",
			LEI_LEI_STUN_ITEM_DESC = "Lei-Lei will always toss a stun item",
			LILITH_GPS_DESC = "Select which Gloomy Puppet Show Lilith will perform.\n0 = random",
			-- Shared verbatim across all 5 "Enable Slot N" items.
			ENABLE_SLOT_DESC = "Enable this slot for random recording",
			USE_CHARACTER_SPECIFIC_SLOTS_DESC = "Setting this to true uses recording/playback slots for p2's character\nOtherwise non character specific slots are used",
			RECORDING_SLOT_DESC = "Choose a playback/recording slot\nWill be overriden by random playback",
			LOOPED_PLAYBACK_DESC = "The playback slot will be played back when the current recording ends\nThis works with random playback slots enabled below\nas well as with guard actions",
			USE_RECORDING_SAVESTATE_DESC = "BETA! EXPERIMENTAL! (But works!)\nCreates a savestate when you hit record, and loads it before playback.\nUse this for timing sensitive training. VERY USEFUL!!!!",
			RANDOM_PLAYBACK_DESC = "This can be used in two ways:\n 1) Random playback file on reversal\n 2) Using looped playback mode a random playback file will be \n    played back when the current recording ends",
			-- Shared verbatim between P1/P2 Max Life.
			MAX_LIFE_DESC = "The max life, 288 is two bats",
			-- Shared verbatim between P1/P2 Refill Timer.
			REFILL_TIMER_DESC = "This timer controls when the life meter will be refilled.\nOccurs this many seconds after being hit",
			-- Shared verbatim between P1/P2 Infinite Dark Force.
			INFINITE_DF_DESC = "The darkforce timer will be held at a value.\nDeactivate to end!",
			INFINITE_TIME_DESC = "Freezes the round timer so the match never times out.",
			INSTANT_METER_REFILL_DESC = "Keeps this player's super meter pinned at max every frame.",
			DUMMY_NEUTRAL_DESC = "The dummy will hold this direction.",
			ROLL_DIRECTION_DESC = "Determines which direction the dummy will roll on knockdown",
			TECH_THROWS_DESC = "The dummy will tech throws at this %.",
			MIN_PB_INPUTS_DESC = "Set the minimum number of inputs required to get a tech hit (pushblock).\nNormal = 3 inputs, as is normal",
			GUARD_DESC = "Autoguard will block everything, including unblockable setups.\nBlock will make the dummy tap back for one frame to put them in proxy block.\nCurrently does not work with all moves.",
			GUARD_ACTION_TYPE_DESC_LIST = {
				"No Guard Action will be performed",
				"The dummy will input a guard cancel manually.\nYou can delay this with the delay option in order to get later GC's\nYou can also set the frequency option to have it be performed randomly",
				"The dummy will input a push block manually.\nYou may choose the type, keep in mind guaranteed L/M/H are 12 frames total.\nYou can delay this with the delay option in order to get later PB's\nYou can also set the frequency option to have it be performed randomly",
				"Specify a character specific special move.\nto be performed after the dummy hurt, block, or wakeup",
				"A recording will be played after the opponent guards,is hurt, or wakes up.\nThe recording played can be set in the 'Recording' tab.\nThis can be specified or random\nFor notes on timing please read the notes for 'True Reversal'",
				"Specify an input to be performed after the dummy hurt, block, or wakeup.\nFor notes on timing please read the notes for 'True Reversal'",
				"Specify an action to be performed after the dummy blocks.\nFor notes on timing please read the notes for 'True Reversal'",
				"A recording will be played after the opponent finishes guarding.\nThe recording played can be set in the 'Recording' tab.\nThis can be specified or random\nFor notes on timing please read the notes for 'True Reversal'",
				"USE AT YOUR OWN RISK (OFTEN CRASHES)\nSpecify a character specific special move.\nto be performed after the dummy is finished blocking",
				"Play recording after pushblock",
			},
			GUARD_ACTION_TYPE_DEFAULT_DESC = "Use this to set up various counter attacks.",
			HUD_DESC = "Shows Health and Meter values",
			MOVELIST_DESC = "Shows a character specific move list",
			FRAME_DATA_DESC = "Shows a breakdown of frame data. \nKeep in mind that this is subject to turbo 3 frameskip\nIn addition FBNEO is usually about a frame or two off :(\nIf you are interested, the MAME-RR version is accurate.",
			RECORDING_GUI_DESC = "Shows the current recording staet",
			DISPLAY_HITBOXES_DESC = "Display hitboxes for P1 and P2",
			PB_COUNTER_DESC = "This option tracks how many PB buttons were registered during the pushblock window",
			COMBO_COUNTER_DESC = "Shows a running hit count + damage total while a combo is in progress.\nKnown limitation: can't yet tell a real hit from a blocked chip-damage string, so a blocked string may count as hits.",
			DAMAGE_CALC_DESC = "This shows a damage calculation.\nDamage calculations are recalculated on hit",
			GC_TRAINER_DESC = "This option shows the GC window in the input viewer.\nThe Green GC shows when the window begins,\nand Red when it is performed or ends.",
			PUSHBOX_DISTANCE_DESC = "Gives a numerical / visual representation of the distances between characters",
			IAD_TRAINER_DESC = "This option shows the HEIGHT of your last few aidashes.\nGreen is best! Red is Worst!",
			DASH_INTERVAL_TRAINER_DESC = "Shows how long many frames between dashes\nGreen is best! Red is Worst!",
			DASH_TIME_TRAINER_DESC = "Shows how many frames you dashed for.\nIf Sas then Smileys describe short hop success.\nGreen is best! Red is Worst!",
			SHORT_HOP_COUNTER_DESC = "Shows how many short hops you.\nhave done in a row on Sasquatch",
			DASH_ATTACK_CANCEL_TRAINER_DESC = "Shows the frames between starting a dash.\nand the start of an attack\nThis is printed under GAP BTW ATK Dash in the gui.",
			ATTACK_DASH_GAP_TRAINER_DESC = "Shows the frames between an attack recovering.\nand the start of a dash.\nThis is printed under Dash ATK CNCL in the gui.",
			FRAME_TRAP_TRAINER_DESC = "Shows the frames gap between.\nhits or blocks on p2",
			BISHAMON_UBK_TRAINER_DESC = "Overlays onto P2 whether you are in a crouch or standing\n unblockable distance for Karame Dama or Bricks",
			PB_STATS_DESC = "Displays your succeeded, failed and total attempts at pushblocking.\n Turning this feature off and on will reset the data to 0",
			JUMP_IN_TRAINER_DESC = "Displays the frame differnce between p2 getting hit and your character landing",
			BGM_ON_DESC = "Return to CSS if toggling or bgm will be kinda low(lua hotkey 4)",
			GAME_SPEED_DESC = "Change the game speed\n0 = normal, 1-3 = turbo 1-3",
			TEST_DAMAGE_LEVEL_DESC = "Cabinet test-menu damage level.\nTakes effect on the next hit -- the game reads this byte where damage is computed.",
			TEST_DIFFICULTY_DESC = "Cabinet test-menu difficulty.\nTakes effect NEXT MATCH: the game copies it to its working byte when a match starts.",
			TEST_BATS_PER_GAME_DESC = "Cabinet test-menu bats per game.\nTakes effect NEXT MATCH, for the same reason as Difficulty.",
			TEST_AUTO_GUARD_SELECT_DESC = "Let players pick auto-guard at character select.\nTakes effect at the NEXT character select, which is where the game reads it.",
			TEST_Y_FLIP_DESC = "Flip the screen vertically (the cabinet's monitor Y-axis setting).\nTakes effect immediately.",
			VIDEO_HIDE_BACKGROUND_DESC = "Hide the stage art (all three scroll layers).\nThe fighters and the life bars stay -- those are sprites.\nThis is a display setting only: it changes no game memory, so it is not saved into a savestate and does not affect replays.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_SPRITES_DESC = "Hide the whole sprite plane -- this takes the FIGHTERS as well as the HUD.\nThere is no HUD-only option: measured 2026-08-06, every VSAV object sits in one hardware priority band, so nothing can separate the life bars from the characters.\nUseful for looking at a stage on its own.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_SCROLL1_DESC = "Hide this scroll layer on its own -- nBurnLayer bit 1.\nHide Background covers all three at once; the two compose, and a layer comes back when the last row asking for it does.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_SCROLL2_DESC = "Hide this scroll layer on its own -- nBurnLayer bit 2.\nHide Background covers all three at once; the two compose, and a layer comes back when the last row asking for it does.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_SCROLL3_DESC = "Hide this scroll layer on its own -- nBurnLayer bit 3.\nHide Background covers all three at once; the two compose, and a layer comes back when the last row asking for it does.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_BAND0_DESC = "Sprite priority band 0 of nSpriteEnable.\nMeasured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\nBand 7 is the one that carries every object.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_BAND1_DESC = "Sprite priority band 1 of nSpriteEnable.\nMeasured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\nBand 7 is the one that carries every object.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_BAND2_DESC = "Sprite priority band 2 of nSpriteEnable.\nMeasured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\nBand 7 is the one that carries every object.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_BAND3_DESC = "Sprite priority band 3 of nSpriteEnable.\nMeasured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\nBand 7 is the one that carries every object.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_BAND4_DESC = "Sprite priority band 4 of nSpriteEnable.\nMeasured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\nBand 7 is the one that carries every object.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_BAND5_DESC = "Sprite priority band 5 of nSpriteEnable.\nMeasured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\nBand 7 is the one that carries every object.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_BAND6_DESC = "Sprite priority band 6 of nSpriteEnable.\nMeasured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\nBand 7 is the one that carries every object.\nGame Default puts back exactly what was there.",
			VIDEO_HIDE_BAND7_DESC = "Sprite priority band 7 of nSpriteEnable.\nMeasured 2026-08-07: every VSAV object draws in this band, so hiding it gives the same picture as Hide Fighters + HUD.\nUnlike the layer bits, nSpriteEnable is NOT reset by a game load -- Game Default or Show Everything is the way back.\nGame Default puts back exactly what was there.",
			HUD_HIDE_P1_NAME_DESC = "Hide P1 Name Plate on its own -- 1 sprite entries at +0x00 of the HUD list.\ntile from the per-character table at ROM 0x089884, attr 0x112A, X -56, Y -8. Rebuilt only when a character changes.\nThis writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\nGame Default puts the entry back on the next frame.",
			HUD_HIDE_P2_NAME_DESC = "Hide P2 Name Plate on its own -- 1 sprite entries at +0x08 of the HUD list.\nsame, mirrored: attr 0x1110, X +24, Y -8.\nThis writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\nGame Default puts the entry back on the next frame.",
			HUD_HIDE_P1_FRAME_DESC = "Hide P1 Bar Surround on its own -- 3 sprite entries at +0x10 of the HUD list.\nthree stacked pieces, tiles 0490/04A0/04B0, X -96/-64/-48, Y -16/0/+16. WHAT IT DEPICTS IS [OPEN] -- photograph it.\nThis writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\nGame Default puts the entry back on the next frame.",
			HUD_HIDE_P2_FRAME_DESC = "Hide P2 Bar Surround on its own -- 3 sprite entries at +0x28 of the HUD list.\nthe mirror of P1 Bar Surround (attribute flip bit 0x20 clear), X 0/0/0. WHAT IT DEPICTS IS [OPEN].\nThis writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\nGame Default puts the entry back on the next frame.",
			HUD_HIDE_P1_OUTER_DESC = "Hide P1 Outer Pair on its own -- 2 sprite entries at +0x40 of the HUD list.\ntiles 0610/0698 at X -200, Y -11/-27. [OPEN] what it depicts.\nThis writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\nGame Default puts the entry back on the next frame.",
			HUD_HIDE_P2_OUTER_DESC = "Hide P2 Outer Pair on its own -- 2 sprite entries at +0x50 of the HUD list.\nthe mirror, X +24/+72. [OPEN] what it depicts.\nThis writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\nGame Default puts the entry back on the next frame.",
			HUD_HIDE_P1_GAUGE_DESC = "Hide P1 Life Bar on its own -- 9 sprite entries at +0x60 of the HUD list.\nthe gauge itself: nine 16-pixel pieces at Y -9, tiles chosen per depletion by 0x0893FA. REBUILT EVERY FRAME.\nThis writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\nGame Default puts the entry back on the next frame.",
			HUD_HIDE_P2_GAUGE_DESC = "Hide P2 Life Bar on its own -- 9 sprite entries at +0xA8 of the HUD list.\nthe mirror of P1 Life Bar. REBUILT EVERY FRAME.\nThis writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\nGame Default puts the entry back on the next frame.",
			VIDEO_SHOW_EVERYTHING_DESC = "Put every row in this category back to Game Default, in one press.\nThe way out of a black screen: the menu is drawn by the script, not by the emulated hardware, so it is still here however much is hidden.\nRestores through the same path Game Default uses -- exactly the bits this menu cleared, and nothing else.",
			MARGIN_INPUTS_P1_DESC = "Which margin around the game shows P1's inputs.\nDefault puts P1 on the left and P2 on the right.\nOff hides the column and gives the space back to the game.\nPointing both players at the same side is refused, loudly, in that margin -- it never picks a winner.",
			MARGIN_INPUTS_P2_DESC = "Which margin around the game shows P2's inputs.\nDefault puts P1 on the left and P2 on the right.\nOff hides the column and gives the space back to the game.\nPointing both players at the same side is refused, loudly, in that margin -- it never picks a winner.",
			MARGIN_LEGEND_DESC = "Which margin shows the phase legend -- the key to the colours on the frame strip.\nDefault is the band along the bottom.\nIt used to be drawn over the play area, where it had to be small; in a band it does not cover anything.",
			MARGIN_THICK_DESC = "How thick this margin asks to be.\nDefault is a FIXED width for an input column -- the same number whatever you are pressing and whichever viewer mode is set, so the game image never resizes under you. For a band, Default sizes to what was published into it.\nAuto sizes an input column to its content instead, which is narrower but moves.\nA margin spends the letterbox bars first -- those are free -- and only then takes space from the game.\nA side too thin to say anything true is dropped entirely rather than half-drawn, and a thickness that could not be honoured says \"narrowed\".",
			MARGIN_SHRINK_DESC = "Whether a margin may make the game image smaller to make room.\nDefault (and May Shrink) lets it: the free letterbox bars are spent first, and past those the game shrinks.\nNever Shrink Game holds the picture at its size, so margins get only the bars the aspect fit was already wasting -- on a window close to the game's own shape that can mean no margins at all, and they will say so.",
			PUSHBOX_AXIS_DESC = "Display the x center of the pushbox",
			LANGUAGE_DESC = "Select the interface language.\nTakes effect after reloading the Lua script.",
			MATCHUP_P1_DESC = "Character P1 will play in the next matchup",
			MATCHUP_P2_DESC = "Character P2 will play in the next matchup",
			MATCHUP_GO_DESC = "Return to character select and load the matchup above.\nThe cursors are driven automatically.",
		},
	},

	hud = {
		-- Recording-status overlay (draw_rec).
		SLOT_PREFIX = "Slot ",
		RECORDING_WHILE_PLAYING = ": Recording While Playing",
		RECORDING = ": Recording",
		PLAYING = ": Playing",
		PAUSED = ": Paused",

		PB_COUNT_PREFIX = "PB Count: ",

		DASH_LENGTH_HEADER = "Dash\nLength",
		SHORT_HOP_SMILEY = ":)",
		SHORT_HOP_FROWNY = ":(",
		DASH_INTERVAL_HEADER = "Time\nBTW\nDash",
		JUMP_IN_FRAMES_PREFIX = "Jump In Frames: ",

		SHORT_HOPS_ZERO = "Short hops: 0",
		SHORT_HOPS_PREFIX = "Short hops: ",

		PB_TOTAL_PREFIX = "Total: ",
		PB_PASS_PREFIX = "Pass: ",
		PB_FAIL_PREFIX = "Fail: ",

		IAD_HEIGHT_AVG_PREFIX = "IAD Height. Avg:",
		DASH_ATK_HEADER = "Dash\nATK",
		-- string.format template: frame-diff/tick-diff readout (F/T suffixes).
		DASH_ATK_EVENT_FORMAT = "%dF %dT",
		ATK_DASH_GAP_HEADER = "Gap\nBTW\nATK\nDash",
		FRAME_GAP_HEADER = "Frame Gap",

		X_DIST_PREFIX = "X Dist: ",
		Y_DIST_PREFIX = "Y Dist: ",
		TRI_DIST_PREFIX = "Tri Dist: ",

		-- Bishamon unblockable-distance trainer (draw_bishamon_ubk_trainer).
		UBK_BOTH = "Both",
		UBK_STANDING = "Standing",
		UBK_CROUCHING = "Crouching",
		UBK_NONE = "NO UBK",

		CONTROLLING_P1 = "Controlling: P1",
		CONTROLLING_P2 = "Controlling: P2",
	},

	-- The "Game size" read-out. GameScale.label is the ONE formatter behind
	-- both the menu row and the on-screen clamp notice, so these two phrases
	-- are the whole vocabulary. "%dx" is NOT here: it is a format, not a
	-- word, and game_scale_spec.lua asserts on it.
	game_scale = {
		FIT_TO_WINDOW = "fit to window",
		FIT_TO_WINDOW_CLAMPED = "fit to window (no whole multiple fits)",
	},

	timers = {
		PROJECTILE_ALLOCATION_PREFIX = "Projectile Allocation Value: ",
		INVULN_LABEL = "Inv.",
		THROW_INVULN_LABEL = "Throw Inv",
		OPPONENT_OK = "Opponent OK",
		-- Note the internal padding spaces are original -- preserved
		-- verbatim, this is column-aligned HUD text.
		PLAYER_OK = "Player   OK",
		PURSUIT_OK = "Pursuit  OK",
		-- Frame-count suffix appended directly to a number (`length.."F"`).
		FRAMES_SUFFIX = "F",
		CURSE_LABEL = "Curse",
		MASH_LABEL = "Mash",
		PB_LABEL = "PB",
		PB_PUSHBACK_LABEL = "PB PushBack",

		MOVE_STRENGTH_NONE_LIGHT = "None / Light",
		MOVE_STRENGTH_MEDIUM = "Medium",
		MOVE_STRENGTH_HEAVY = "Heavy",
		MOVE_STRENGTH_ES = "ES",

		P1_LAST_HIT_BY_PREFIX = "P1 Last Got Hit By       : ",
		P2_LAST_HIT_BY_PREFIX = "P2 Last Got Hit By       : ",
		P1_PUSHBACK_TIMER_PREFIX = "P1 Push Back Timer Value : ",
		P2_PUSHBACK_TIMER_PREFIX = "P2 Push Back Timer Value : ",
	},


	cps2_hitboxes = {
		DISTANCE_PREFIX = "Distance: ",
		-- Debug console output.
		DEBUG_GOT_BOXES = "Got boxes...",
		DEBUG_HITBOX_RIGHT = "Hitbox right",
		DEBUG_P2_HURTBOX = "P2 hurtbox",
		DEBUG_HURTBOX_LEFT = "hurtbox left",
		DEBUG_UNSUPPORTED_GAME = "unsupported game: ",
	},

	health_and_meter = {
		-- Damage-calc readout (internal padding spaces preserved -- column-aligned).
		RED_DMG_PREFIX = "Red Dmg  : ",
		WHITE_DMG_PREFIX = "White Dmg: ",
		TOTAL_DMG_PREFIX = "Total Dmg: ",
	},

	-- scripts/trackers/combo-tracker.lua's HUD readout
	-- (scripts/ui/hud/combo-counter.lua, not yet wired into hud.lua).
	combo_tracker = {
		HITS_PREFIX = "Hits: ",
		DAMAGE_PREFIX = "Damage: ",
	},

	framedata = {
		-- Tab-separated console frame-data table header.
		HEADER = "startup\tatkrecov.\thitstun\tfr.adv.\thitfreeze",
		DEBUG_DISABLING_FRAMESKIP = "* disabling frameskip",
		DEBUG_DISABLING_PROJ_SLOWDOWN = "* disabling projectile slowdown",
		-- print(NOT_PREPARED_PREFIX .. emu.romname() .. NOT_PREPARED_SUFFIX)
		NOT_PREPARED_PREFIX = "not prepared for ",
		NOT_PREPARED_SUFFIX = " frame data",
	},

	tech_hit_inputs = {
		TECH_HIT = "TECH HIT",
	},

	input_display = {
		-- Debug console output (this file is an optional dofile'd module).
		DEBUG_UNABLE_TO_OPEN_PREFIX = "Warning: unable to open '",
		DEBUG_UNABLE_TO_OPEN_SUFFIX = "'",
		DEBUG_GENERIC = "Generic inp disp",
		-- print(GENERIC_PREFIX..nplayers.."-player, "..nbuttons..BUTTON_SUFFIX..(stick>0 and "" or NO_JOYSTICK))
		DEBUG_GENERIC_PREFIX = "Generic input display: ",
		DEBUG_PLAYER_SUFFIX = "-player, ",
		DEBUG_BUTTON_SUFFIX = "-button",
		DEBUG_NO_JOYSTICK = ", no joystick",
	},

	gui_register = {
		SELECTED_STAGE_PREFIX = "Selected stage: ",
		-- Pre-match controls help overlay.
		CONTROLS_HELP = "Open Input --> Map Game Inputs --> Lua Hotkey 1 and set it for the menu button\nSet Volume Up to record dummy    Volume Down for playback \nLua Hotkey 4 to return to CSS at any time",
	},

	guard_cancel = {
		NO_FREQUENCY_SET = "Not running Guard Action. There is no frequency set",
		-- Debug console output.
		DEBUG_ONE_FRAME_SPECIAL_REV = "running one frame special rev",
		DEBUG_ONE_FRAME_SPECIAL_COUNTER = "running one frame special counter",
		-- print(frame_number..DEBUG_QUEUE_CA_SUFFIX)
		DEBUG_QUEUE_CA_SUFFIX = " - queue ca",
	},

	utilities = {
		-- Debug/error console output. string.format templates (verbatim
		-- literal, %s left in place -- Phase 2 handles placeholders).
		DEBUG_JSON_NOT_FOUND = "Failed to find json file \"%s\" : %s",
		DEBUG_SAVE_FAILED = "Error: Failed to save training settings to \"%s\"",
	},

	raw_state_service = {
		-- Debug console output for the tick/frame/cycle delta logger.
		STATE_BEGIN = "begin",
		STATE_END = "end",
		-- string.format templates (verbatim; %d/%s left in place for Phase 2).
		TIMESTAMP_FORMAT = "cycle %d; frame %d (tick %d):",
		INPUT_LOG_FORMAT = "cycle %d; frame %d (tick %d): %d %s",
		-- Debug button-press labels (trailing spaces preserved -- fixed-width).
		BUTTON_NAMES = { "LP ", "MP ", "HP ", "LK ", "MK ", "HK " },
	},

	-- macro.lua is the vendored MacroLua library ("User: Do not edit this
	-- file"). Nearly all of its text is developer-facing console
	-- output/status for the macro recorder, seen in the emulator's Lua
	-- console -- not the training HUD. Extracted here (data only, doesn't
	-- edit macro.lua) per the "everything including debug" scope. Many
	-- entries are concatenation *fragments* (the code builds messages by
	-- ".."-joining literals around dynamic values) -- keys ending _PREFIX/
	-- _MID/_SUFFIX mark those; Phase 2 will decide whether to keep the
	-- fragmentation or convert to string.format templates.
	macro = {
		-- Hotkey-purpose labels (fallback-hotkey help list).
		FOR_PLAYBACK = "for playback.",
		FOR_RECORDING = "for recording.",
		TO_TOGGLE_PAUSE = "to toggle pause after playback.",
		TO_TOGGLE_LOOP = "to toggle loop mode or adjust wait incrementation.",

		-- Startup / module-check warnings.
		DESYNC_WARNING = "With this emulator, loading a save during a macro will cause desync.",
		PRESS_PREFIX = "* Press '",
		PRESS_MID = "' ",
		NO_HOTKEY_DEFINED = "* No hotkey defined ",
		WARN_SYMBOL_PREFIX = "Warning: symbol for '",
		WARN_SYMBOL_MID = "' ('",
		WARN_SYMBOL_SUFFIX = "') should be a single character.",
		WARN_RESERVED_MAPPED_PREFIX = "Warning: the reserved character '",
		WARN_RESERVED_MAPPED_MID = "' is mapped to '",
		WARN_RESERVED_MAPPED_SUFFIX = "'.",
		WARN_RESERVED_PART_MID = "' is part of the '",
		WARN_RESERVED_PART_SUFFIX = "' symbol.",

		-- Gamekey-module description.
		GENERIC_NO_STICK_OR_BUTTONS = "generic module: found neither stick nor buttons",
		GENERIC_MODULE_PREFIX = "generic module: ",
		GENERIC_PLAYER_SUFFIX = "-player, ",
		GENERIC_WAY = "-way",
		GENERIC_NO = "no",
		GENERIC_JOYSTICK_MID = " joystick, ",
		GENERIC_BUTTON_SUFFIX = "-button",
		SYMBOL_COMMAND_HEADER = "Symbol:\tCommand:",

		-- File / parse warnings.
		WARN_UNABLE_TO_OPEN_PREFIX = "Warning: unable to open '",
		QUOTE_SUFFIX = "'",
		WARN_LINE_PREFIX = "Warning (line ",
		WARN_FRAME_MID = ", frame ",
		WARN_LINE_SUFFIX = "):",
		WARN_PREFIX = "Warning:",
		ERROR_UNABLE_TO_OPEN_PREFIX = "Error: unable to open '",

		-- Playback / recording status + errors.
		NO_SLOTS_SELECTED = "No slots selected for random playback",
		DEFAULT_LONGWAIT = "Using default longwait: 4",
		DEFAULT_LONGPRESS = "Using default longpress: 10",
		DEFAULT_LONGLINE = "Using default longline: 60",
		STOPPED_ZERO_FRAMES = "Stopped recording after zero frames.",
		STOPPED_NO_INPUT_PREFIX = "Stopped recording: No input was entered in",
		FRAMES_WORD = "frames.",
		RECORDED_PREFIX = "Recorded",
		FRAMES_TO = "frames to",
		PERIOD = ".",
		ERR_NO_MACRO_DATA = "Error: loaded state has no macro data",
		ERR_MACRO_MISMATCH_PREFIX = "Error: loaded macro does not match current macro on frame ",
		RESUMED_FROM_FRAME_PREFIX = "Resumed from frame ",
		CONVERTED_PREFIX = "Converted ",
		TO_MID = " to ",
		OPEN_PAREN = " (",
		FRAMES_PAREN_SUFFIX = " frames)",
		NOW_PLAYING_PREFIX = "Now playing ",
		IN_LOOP_MODE = " in loop mode",
		IN_INCREMENTAL_WAIT_MODE = " in incremental wait mode",
		STOPPED_AT_WAIT_PREFIX = "Stopped at wait duration = ",
		STOPPED_LOOPING_PREFIX = "Stopped looping playback on frame ",
		CANCELED_PLAYBACK_PREFIX = "Canceled playback on frame ",
		STARTED_RECORDING = "Started recording.",
		PAUSE_MODE_PREFIX = "Pause after playback mode: ",
		ON = "on",
		OFF = "off",
		LOOP_MODE_PREFIX = "Loop mode: ",
		MACRO_FINISHED = "Macro finished playing.",
		SAVED_PROGRESS = "Saved progress to slot",
		WHILE_PLAYING_FRAME = "while playing frame",
		WHILE_RECORDING_FRAME = "while recording frame",
		SAVESTATE_NO_FRAMECOUNT_PREFIX = "Savestate ",
		SAVESTATE_NO_FRAMECOUNT_SUFFIX = " has no framecount data. This macro may not play correctly!",
		RESAVE_HINT = "Resave this savestate with the script running and idle to avoid problems.",
		LOADED_FROM_SLOT = "Loaded from slot",

		-- Wait-increment status (built onto pmesg / printed by toggleloop).
		WAIT_INCREASING = " (increasing)",
		WAIT_DECREASING = " (decreasing)",
		WAIT_CONSTANT = " (constant)",
		INCREMENTAL_WAIT_MID = "; incremental wait: ",

		-- On-screen (emu.message) playing/recording status.
		MACRO_PLAYING_PREFIX = "macro playing: ",
		MACRO_RECORDING_PREFIX = "macro recording: ",
	},

	-- vsavscriptv2.lua is the legacy frame-data/hitbox display engine
	-- (out of scope for the refactor, extracted here per the i18n
	-- "everything" scope). Its ~1,198 gui.text calls are dominated by
	-- move-input notation ("6,2,3 + Punch") -- universal numpad notation
	-- where only the trailing word-token is translatable, so the numeric
	-- notation itself is NOT dict-ed (Phase 2 reconstructs display strings
	-- from the numpad part + a translated token). Button abbreviations
	-- (LP/MP/HP/LK/MK/HK/PP/KK) are likewise universal, not translated.
	vsavscriptv2 = {
		-- The only translatable tokens in the move-input notation.
		notation = {
			PUNCH = "Punch",
			KICK = "Kick",
			PP = "PP",
			KK = "KK",
			TAUNT = "Taunt",
			ANY_ATTACK = "Any Attack",
		},

		-- HUD readout labels (hud() / status displays).
		ui = {
			RED_LIFE_PREFIX = "Red Life: ",
			WHITE_LIFE_PREFIX = "White Life: ",
			METER_PREFIX = "Meter: ",
			PLACE_PREFIX = "Place: ",
			TIMER_PREFIX = "Timer: ",
			MASH_PREFIX = "Mash: ",
			TAUNTS_PREFIX = "Taunts: ",
			CURSED_PREFIX = "CURSED ",
			DARKFORCE_TIMER_PREFIX = "Darkforce timer: ",
			BUBBLE_PREFIX = "Bubble ",
			PROJECTILE = "Projectile",
			ATE_PROJECTILE_PREFIX = "Ate Projectile: ",
		},

		-- Character special-move names (command-list / move-list display).
		-- Localized in JP VSAV; kept as translatable entries per user call.
		move_names = {
			B = "+B",
			ANKIHOU = "Ankihou",
			APPLE_FOR_YOU = "Apple For You",
			AQUA_SPREAD_K = "Aqua Spread(K)",
			AQUA_SPREAD_P = "Aqua Spread(P)",
			BANANA = "Banana",
			BAT_SPIN = "Bat Spin",
			BEAST_CANNON = "Beast Cannon",
			BEAST_CANNON_D = "Beast Cannon (D)",
			BEAUTIFUL_MEMORY = "Beautiful Memory",
			BIG_BLOW = "Big Blow",
			BIG_BREATH = "Big Breath",
			BIG_BRUNCH = "Big Brunch",
			BIG_EISBAHN = "Big Eisbahn",
			BIG_FREEZER = "Big Freezer",
			BIG_SLEDGE = "Big Sledge",
			BIG_SWING = "Big Swing",
			BIG_TOWERS = "Big Towers",
			BIG_TYPHOON = "Big Typhoon",
			C_R = "C>R",
			CAT_SPIKE = "Cat Spike",
			CHAOS_FLARE = "Chaos Flare",
			CHEER_FIRE = "Cheer & Fire",
			CHIREITOU = "Chireitou",
			CHUUKADAN = "Chuukadan",
			CLIMB_RAZOR = "Climb Razor",
			COBRA_BLOW = "Cobra Blow",
			COOL_HUNTING = "Cool Hunting",
			CRYPTIC_NEEDLE = "Cryptic Needle",
			CYRSTAL_LANCER = "Cyrstal Lancer",
			DANCING_FLASH = "Dancing Flash",
			DARKNESS_ILLUSION = "Darkness Illusion",
			DEATH_HURRICANE = "Death Hurricane",
			DEATH_PHRASE = "Death Phrase",
			DEATH_VOLTAGE = "Death Voltage",
			DELTA_A = "Delta A",
			DELTA_KICK = "Delta Kick",
			DEMON_CRADLE = "Demon Cradle",
			DEMON_PILLION = "Demon Pillion",
			DIO_SEHGA = "Dio Sehga",
			DIRECT_SCISSORS = "Direct Scissors",
			DRAGON_CANNON = "Dragon Cannon",
			ENMA_SEKI = "Enma Seki",
			EVIL_SCREAM = "Evil Scream",
			FINALE_ROSSO = "Finale Rosso",
			FINISHING_SHOWER = "Finishing Shower",
			GEMS_ANGER = "Gems Anger",
			GERDENHEIM_3 = "Gerdenheim 3",
			GIGA_BURN = "Giga Burn",
			GIGA_FOREHEAD = "Giga Forehead",
			GIGA_STAKE = "Giga Stake",
			GLOOMY_PUPPET_SHOW = "Gloomy Puppet Show",
			GYRO_CRUSH = "Gyro Crush",
			HELL_CAT = "Hell Cat",
			HELL_DUNK = "Hell Dunk",
			HELL_GATE = "Hell Gate",
			HENKYOUKI = "Henkyouki",
			HOP_MISSILE = "Hop & Missile",
			HOUTENGEKI = "Houtengeki",
			IAI_GIRI_H = "Iai Giri (H)",
			IAI_GIRI_L = "Iai Giri (L)",
			IRA_SPINTA_A = "Ira Spinta (A)",
			JEALOUSY_FAKE = "Jealousy & Fake",
			KARAME_DAMA = "Karame Dama",
			KIENZAN = "Kienzan",
			KIRISUTE_GOMEN = "Kirisute Gomen",
			LUMINOUS_ILLIUSON = "Luminous Illiuson",
			MASH_KICKS = "Mash Kicks",
			MEGA_SHOCK = "Mega Shock",
			MEGA_SPIKE = "Mega Spike",
			MERRY_TURN = "Merry Turn",
			MIDNIGHT_BLISS = "Midnight Bliss",
			MIDNIGHT_PLEASURE = "Midnight Pleasure",
			MILLION_FLICKER = "Million Flicker",
			MOMENT_SLICE = "Moment Slice",
			MUMMY_DROP = "Mummy Drop",
			MYSTIC_ARROW = "Mystic Arrow",
			NEGATIVE_STOLEN = "Negative Stolen",
			NERO_FATICA = "Nero Fatica",
			O_M = "O.M.",
			ONI_KUBI_HINERI = "Oni Kubi Hineri",
			PHARAOH_DECORATION = "Pharaoh Decoration",
			PHARAOH_MAGIC = "Pharaoh Magic",
			PHARAOH_SALVATION = "Pharaoh Salvation",
			PLEASE_HELP_ME = "Please Help Me",
			POISON_CLOUD = "Poison Cloud",
			PROVA_DI_SERVO = "Prova di Servo",
			QJ = "QJ",
			R_M = "R.M.",
			ROLLING_BUNKLER = "Rolling Bunkler",
			ROYAL_JUDGEMENT = "Royal Judgement",
			SAN_BASSALE = "San Bassale",
			SEA_RAGE = "Sea Rage",
			SENPUUBU = "Senpuubu",
			SENTIMENTAL_TYPHOON = "Sentimental Typhoon",
			SHADOW_BLADE = "Shadow Blade",
			SHINING_FLASH = "Shining Flash",
			SHYNESS_STRIKE = "Shyness & Strike",
			SKULL_STING = "Skull Sting",
			SMILE_MISSILE_H = "Smile & Missile (H)",
			SMILE_MISSILE_L = "Smile & Missile (L)",
			SONIC_WAVE = "Sonic Wave",
			SOUL_FIST = "Soul Fist",
			SOUL_FLASH = "Soul Flash",
			SPELL_OF_TURNING_EAT = "Spell of Turning(Eat)",
			SPELL_OF_TURNING_SPIT = "Spell of Turning(Spit)",
			SPLECIO = "Splecio",
			SPLENDOR_LOVE = "Splendor Love",
			SXP = "SxP",
			TENRAIHA = "Tenraiha",
			THE_DANCE_OF_COFFINS = "The Dance of Coffins",
			THE_PIT_OF_BLAME = "The Pit of Blame",
			THE_PIT_TO_THE_UNDERWORLD = "The Pit to the Underworld",
			THE_WORD_OF_TRUTH = "The Word of Truth",
			THUNDER_BREAK = "Thunder Break",
			TOGAKUBI_SARASHI = "Togakubi Sarashi",
			TRICK_FISH = "Trick Fish",
			TSUJI_HAYATE = "Tsuji Hayate",
			VALKYRIE_TURN = "Valkyrie Turn",
			VECTOR_DRAIN = "Vector Drain",
			WATER_JAIL = "Water Jail",
			WILD_CIRCULAR = "Wild Circular",
		},
	},
}
