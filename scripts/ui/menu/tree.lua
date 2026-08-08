-- The menu data tree: category/entry structure built fresh from
-- training_settings each frame, plus localize() which rebuilds every
-- catalog-derived choice list/item on a language switch.

local charMovesModule = require 'scripts.state.charMoves'
local MemoryMap = require 'scripts.state.memory-map'
local util = require 'scripts.utilities'
local S = require 'scripts.i18n.strings'
local Widgets = require 'scripts.ui.menu.widgets'
local Render = require 'scripts.ui.menu.render'
local charSelect = require 'scripts.state.char-select'
local gameMemory = require 'scripts.utilities.game_memory'
local MoveConditions = require 'scripts.state.move-conditions'
local VideoLayers = require 'scripts.trainers.vsav-video-layers'
local HudTrainer  = require 'scripts.trainers.vsav-hud-elements'
local MoveEligibility = require 'scripts.state.move-eligibility'
local InputChecks = require 'scripts.state.input-checks'

-- The selectable roster for the Matchup menu: the 15 CSS fighters in id
-- order, from the authoritative table. Random Select (0x0B) is excluded
-- deliberately -- loading an arbitrary fighter behind a chosen name is
-- exactly what the char-select driver refuses. Names are character names,
-- not translated (same policy as move names).
local MATCHUP_ROSTER_NAMES, MATCHUP_ROSTER_IDS = {}, {}
for id = 0x00, 0x0F do
  local name = gameMemory.character_names[id]
  if name and id ~= MemoryMap.CharSelect.RANDOM_SLOT then
    MATCHUP_ROSTER_NAMES[#MATCHUP_ROSTER_NAMES + 1] = name
    MATCHUP_ROSTER_IDS[#MATCHUP_ROSTER_IDS + 1] = id
  end
end

local Tree = {}

-- These option lists and pre-built menu items pull their text from the
-- string catalog S, so they must be REBUILT when the language changes at
-- runtime -- otherwise they stay frozen in the load-time language while
-- the rest of the menu (built fresh in get_menu each frame) switches,
-- producing a mixed-language menu. Forward-declared here so localize()
-- and Tree.build() share the same upvalues; localize() (below) fills them
-- in and is re-run on a live language switch.
local dummy_neutral, gc_button, roll_direction, guard_action_type
local _push_block_type, counter_attack_button, counter_attack_stick
local gc_freq, block_chance, guard
local recording_slot, anak_projectile
local pb_button_menu_item, pb_rev_button_menu_item, gc_button_menu_item
local counter_attack_stick_menu_item, counter_attack_button_menu_item
local guard_action_delay_menu_item, guard_action_frequency_menu_item
local p1_reversal_names, p1_reversal_list_menu_item, p1_reversal_strength_menu_item
local p2_reversal_names, p2_reversal_list_menu_item, p2_reversal_strength_menu_item
local block_chance_menu_item, reversal_calculation_menu_item
local anak_menu_item, lei_lei_stun_menu_item, lilith_gps_menu_item
local enable_slot_1_menu_item, enable_slot_2_menu_item, enable_slot_3_menu_item
local enable_slot_4_menu_item, enable_slot_5_menu_item
local matchup_p1_menu_item, matchup_p2_menu_item, matchup_go_menu_item

-- Helpers below have no string-catalog dependency; some are referenced by
-- Tree.build(), so they stay module-level (outside localize).
local function check_for_counter_attack_disabled()
  return training_settings.guard_action ~= 6 and
          training_settings.guard_action ~= 8
end
local function check_for_gc_disabled()
  return training_settings.guard_action ~= 2 -- GC
end
local function check_for_pb_disabled_rev()
  return training_settings.guard_action ~= 0xA -- PB
end
local function check_for_pb_disabled()
  return training_settings.guard_action ~= 0x3 -- PB
end
--[[ The reversal lists, marked with what each move needs.

  `move-conditions.lua` has answered "can this move come out" since it was
  written and had no caller; this is the caller. 91 of the cast's 145 reversal
  moves declare conditions, and until now the list said only the name -- so
  choosing Aulbath's Direct Scissors (3 meter) at zero meter, or a Taunt
  reversal with no taunts left, produced a reversal that silently never
  happened and no way to see why.

  WIDTH IS COMPUTED, NOT CHOSEN, and the hard constraint is the RIGHT EDGE OF
  THE SCREEN -- text past 383px is simply not drawn. Victor's "Giga Hammer
  ~~Easter Egg~~" is 26 characters; with the `< ` / ` >` selection brackets
  and a mark it comes to 28 characters against a 27-character budget, so the
  mark cannot be appended and hoped for. MoveEligibility.label truncates the
  NAME to keep the MARK, and the spec sweeps the whole cast against this
  budget. `advantage_text`'s 121px-on-117px bug is the precedent.

  WHICH COLUMN THESE ENTRIES LAND IN VARIES, so the budget is sized against
  the tighter of the two origins (the second column) and is therefore safe in
  either. render.lua sends the 12th VISIBLE entry onward to a second column,
  and how many entries above these are hidden depends on `guard_action`, on
  `guard`, and on whether P1 is one of the three characters with a
  character-specific item. Working through tree.lua's own `is_disabled`
  predicates for the two `guard_action` values that make these entries visible
  at all (4 and 7): p1_reversal_list lands at draw index 8-12, i.e. column 1
  when no character-specific item is showing and column 2 when one is;
  p2_reversal_strength is always in column 2. DERIVED FROM THE SOURCE, NOT
  OBSERVED -- nobody has looked at the running menu to confirm it.

  Not addressed here, and pre-existing: a column-1 row wider than COLUMN_2_DX
  (150px / 37 chars) overlaps whatever sits in column 2, which the longest
  move names already do today without any mark. Sizing to the column instead
  of the screen edge would truncate almost every name to 14 characters, which
  is a worse regression than the overlap it would fix.
]]
local L = Render.LAYOUT
local DESCRIPTION_CHARS = MoveEligibility.description_chars(L)
local function value_budget(label)
  return MoveEligibility.list_budget(L, label, 2)
end

local p1_reversal_descs, p2_reversal_descs

-- Both sides in ONE pass over charMoves, so the names, the move objects the
-- marks are computed from, and the memory reading behind them are all the
-- same frame -- the skew dummyState.lua's comment describes cannot exist here
-- either. Previously this called get_player_movelists() twice.
--
-- The context read is pcall'd: MoveConditions.context reaches into both
-- player structs, and a menu that throws on a screen where those are not
-- populated is far worse than a menu without marks. No context means plain
-- names, which is exactly what shipped before.
local function refresh_reversal_lists()
  local lists = charMovesModule.get_player_movelists()
  local sides = {
    { key = "P1", self_base = MemoryMap.P1_BASE, opp_base = MemoryMap.P2_BASE,
      label = S.menu.labels.P1_REVERSAL_LIST },
    { key = "P2", self_base = MemoryMap.P2_BASE, opp_base = MemoryMap.P1_BASE,
      label = S.menu.labels.P2_REVERSAL_LIST },
  }
  local out = {}
  for _, side in ipairs(sides) do
    local moves = lists[side.key] or {}
    local ok, ctx = pcall(MoveConditions.context, side.self_base, side.opp_base)
    -- The motion each reversal needs, from input-checks.lua's ROM decode.
    -- Keyed on CHAR_ID and the move's own `value` -- the byte the game writes
    -- to +0x106 -- because that pair is what the decode joins on. Read here
    -- rather than inside MoveEligibility so that module stays pure, and in
    -- the same pass as the context so the id, the move list and the marks are
    -- all one frame. A read that fails leaves char_id nil and every lookup
    -- returns nil, which is the pre-existing display.
    local ok_id, char_id = pcall(memory.readbyte,
      side.self_base + MemoryMap.Player.CHAR_ID)
    local motion_of = ok_id and function(move)
      return InputChecks.motion_text(char_id, move.value)
    end or nil
    if ok and ctx then
      out[side.key] = { MoveEligibility.annotate(moves.reversals, moves.reversal_names, ctx, {
        budget = value_budget(side.label),
        width = DESCRIPTION_CHARS,
        side = side.key,
        motion_of = motion_of,
      }) }
    else
      out[side.key] = { moves.reversal_names or {}, {} }
    end
  end
  return out.P1[1], out.P1[2], out.P2[1], out.P2[2]
end
local function char_specific_reversal_is_disabled()
  return  training_settings.guard_action ~= 4 and
          training_settings.guard_action ~= 7
end
local is_random_playback_on = function() return training_settings.random_playback == false end

-- (Re)build every catalog-derived choice list and menu item. Called once
-- at load and again on a live language change (from Tree.refresh_language).
local function localize()
  dummy_neutral = S.menu.choices.DUMMY_NEUTRAL
  gc_button = S.menu.choices.GC_BUTTON
  roll_direction = S.menu.choices.ROLL_DIRECTION
  guard_action_type = S.menu.choices.GUARD_ACTION_TYPE
  _push_block_type = S.menu.choices.PUSH_BLOCK_TYPE
  counter_attack_button = S.menu.choices.COUNTER_ATTACK_BUTTON
  counter_attack_stick = S.menu.choices.COUNTER_ATTACK_STICK
  gc_freq = S.menu.choices.PERCENT_5
  block_chance = S.menu.choices.PERCENT_5
  guard = S.menu.choices.GUARD
  -- `counter_attack_random_upback` and `input_event_type` were built here and
  -- bound to no widget -- two fully-localized choice lists nothing could
  -- select from -- and their settings keys had no reader either. Removed
  -- 2026-08-08 with the keys; S.menu.choices.INPUT_EVENT_TYPE survives in the
  -- catalog unused (see docs/settings-inventory.md Step 1a).
  recording_slot = S.menu.choices.RECORDING_SLOT
  anak_projectile = S.menu.choices.ANAK_PROJECTILE

  pb_button_menu_item = Widgets.list_menu_item(S.menu.labels.PB_TYPE, training_settings, "pb_type", _push_block_type, 1, S.menu.descriptions.PB_TYPE_DESC_LIST)
  pb_button_menu_item.is_disabled = check_for_pb_disabled

  pb_rev_button_menu_item = Widgets.list_menu_item(S.menu.labels.PB_TYPE, training_settings, "pb_type_rec", _push_block_type, 1, S.menu.descriptions.PB_TYPE_DESC_LIST)
  pb_rev_button_menu_item.is_disabled = check_for_pb_disabled_rev

  gc_button_menu_item = Widgets.list_menu_item(S.menu.labels.GC_BUTTON, training_settings, "gc_button", gc_button,1, S.menu.descriptions.GC_BUTTON_DESC_LIST)
  gc_button_menu_item.is_disabled = check_for_gc_disabled

  counter_attack_stick_menu_item = Widgets.list_menu_item(S.menu.labels.COUNTER_ATTACK_STICK, training_settings, "counter_attack_stick", counter_attack_stick, 1, S.menu.descriptions.COUNTER_ATTACK_STICK_DESC)
  counter_attack_stick_menu_item.is_disabled = check_for_counter_attack_disabled

  counter_attack_button_menu_item = Widgets.list_menu_item(S.menu.labels.COUNTER_ATTACK_BUTTON, training_settings, "counter_attack_button", counter_attack_button, 1, S.menu.descriptions.COUNTER_ATTACK_BUTTON_DESC)
  counter_attack_button_menu_item.is_disabled = check_for_counter_attack_disabled

  guard_action_delay_menu_item = Widgets.integer_menu_item(
        S.menu.labels.GC_DELAY, training_settings, "gc_delay", 0, 50, false, 1, 0,
        S.menu.descriptions.GC_DELAY_DESC
      )
  guard_action_delay_menu_item.is_disabled = function()
    return  training_settings.guard_action == 1 or -- None
            training_settings.guard_action == 9 or -- CA Record
            training_settings.guard_action == 5 or -- REV record
            training_settings.guard_action == 7 or -- CA char Specific
            training_settings.guard_action == 4    -- REV char Specific
  end

  guard_action_frequency_menu_item = Widgets.list_menu_item(S.menu.labels.GC_FREQ, training_settings, "gc_freq", gc_freq,1, S.menu.descriptions.GC_FREQ_DESC)
  guard_action_frequency_menu_item.is_disabled = function() return training_settings.guard_action == 1 end

  p1_reversal_names, p1_reversal_descs,
  p2_reversal_names, p2_reversal_descs = refresh_reversal_lists()
  p1_reversal_list_menu_item = Widgets.list_menu_item(S.menu.labels.P1_REVERSAL_LIST, training_settings, "p1_reversal_list", p1_reversal_names, 1, p1_reversal_descs)
  p1_reversal_list_menu_item.is_disabled = char_specific_reversal_is_disabled
  p1_reversal_strength_menu_item = Widgets.list_menu_item(S.menu.labels.REVERSAL_STRENGTH, training_settings, "p1_reversal_strength", S.menu.choices.REVERSAL_STRENGTH, 1)
  p1_reversal_strength_menu_item.is_disabled = char_specific_reversal_is_disabled

  -- The per-entry table takes the `_item_description` slot; the list's own
  -- text moves to `_default_description`, which is what the widget already
  -- falls back to for an entry with nothing of its own to say. So an
  -- unconditioned move reads exactly as it did before this wiring.
  p2_reversal_list_menu_item = Widgets.list_menu_item(S.menu.labels.P2_REVERSAL_LIST_INITIAL, training_settings, "p2_reversal_list", p2_reversal_names, 1, p2_reversal_descs, S.menu.descriptions.P2_REVERSAL_LIST_INITIAL_DESC_LIST[1])
  p2_reversal_list_menu_item.is_disabled = char_specific_reversal_is_disabled
  p2_reversal_strength_menu_item = Widgets.list_menu_item(S.menu.labels.P2_REVERSAL_STRENGTH, training_settings, "p2_reversal_strength", S.menu.choices.REVERSAL_STRENGTH, 1, nil, S.menu.descriptions.P2_REVERSAL_STRENGTH_DESC)
  p2_reversal_strength_menu_item.is_disabled = char_specific_reversal_is_disabled
  block_chance_menu_item = Widgets.list_menu_item(S.menu.labels.P2_BLOCK_CHANCE, training_settings, "block_chance", block_chance, 1, nil, S.menu.descriptions.P2_BLOCK_CHANCE_DESC)
  block_chance_menu_item.is_disabled = function() return training_settings.guard ~= 2 and training_settings.guard ~= 4 end

  reversal_calculation_menu_item = Widgets.checkbox_menu_item(S.menu.labels.TRUE_REVERSAL, training_settings, "true_reversal", false, S.menu.descriptions.TRUE_REVERSAL_DESC)
  reversal_calculation_menu_item.is_disabled = function()
    return  training_settings.guard_action == 1 or -- None
            training_settings.guard_action == 2 or -- PB
            training_settings.guard_action == 3  -- GC
  end

  anak_menu_item = Widgets.list_menu_item(S.menu.labels.ANAK_PROJECTILE, training_settings, "anak_projectile", anak_projectile ,1, S.menu.descriptions.ANAK_PROJECTILE_DESC)
  anak_menu_item.is_disabled = function()
    return globals and globals.modules.getCharacter(MemoryMap.P1_BASE) ~= "Anakaris"
  end
  lei_lei_stun_menu_item = Widgets.checkbox_menu_item(S.menu.labels.LEI_LEI_STUN_ITEM, training_settings, "lei_lei_stun_item", false, S.menu.descriptions.LEI_LEI_STUN_ITEM_DESC)
  lei_lei_stun_menu_item.is_disabled = function()
    return globals and globals.modules.getCharacter(MemoryMap.P1_BASE) ~= "Lei-Lei"
  end
  lilith_gps_menu_item = Widgets.integer_menu_item(S.menu.labels.LILITH_GPS, training_settings, "lilith_gps", 0, 6, false, 0, nil, S.menu.descriptions.LILITH_GPS_DESC)
  lilith_gps_menu_item.is_disabled = function()
    return globals and globals.modules.getCharacter(MemoryMap.P1_BASE) ~= "Lilith"
  end

  enable_slot_1_menu_item = Widgets.checkbox_menu_item(S.menu.labels.ENABLE_SLOT_1, training_settings, "enable_slot_1", false, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_1_menu_item.is_disabled = is_random_playback_on
  enable_slot_2_menu_item = Widgets.checkbox_menu_item(S.menu.labels.ENABLE_SLOT_2, training_settings, "enable_slot_2", true, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_2_menu_item.is_disabled = is_random_playback_on
  enable_slot_3_menu_item = Widgets.checkbox_menu_item(S.menu.labels.ENABLE_SLOT_3, training_settings, "enable_slot_3", false, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_3_menu_item.is_disabled = is_random_playback_on
  enable_slot_4_menu_item = Widgets.checkbox_menu_item(S.menu.labels.ENABLE_SLOT_4, training_settings, "enable_slot_4", false, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_4_menu_item.is_disabled = is_random_playback_on
  enable_slot_5_menu_item = Widgets.checkbox_menu_item(S.menu.labels.ENABLE_SLOT_5, training_settings, "enable_slot_5", false, S.menu.descriptions.ENABLE_SLOT_DESC)
  enable_slot_5_menu_item.is_disabled = is_random_playback_on

  matchup_p1_menu_item = Widgets.list_menu_item(S.menu.labels.MATCHUP_P1, training_settings, "matchup_p1_char", MATCHUP_ROSTER_NAMES, 2, S.menu.descriptions.MATCHUP_P1_DESC)
  matchup_p2_menu_item = Widgets.list_menu_item(S.menu.labels.MATCHUP_P2, training_settings, "matchup_p2_char", MATCHUP_ROSTER_NAMES, 6, S.menu.descriptions.MATCHUP_P2_DESC)
  matchup_go_menu_item = Widgets.button_menu_item(S.menu.labels.MATCHUP_GO, function()
    charSelect.request(
      MATCHUP_ROSTER_IDS[training_settings.matchup_p1_char] or 0x01,
      MATCHUP_ROSTER_IDS[training_settings.matchup_p2_char] or 0x05)
  end)
  matchup_go_menu_item.is_disabled = function() return charSelect.active() end
end

localize()

local function get_menu()
return {
    {
        name = S.menu.categories.RECORDING,
        entries = {
          -- MISWIRED UNTIL 2026-08-08 and the artefact is committed: this
          -- passed `1, "use_character_specific_slots"`, so `1` landed in the
          -- `property_name` slot and the toggle wrote training_settings[1].
          -- `git show HEAD:scripts/training_settings.json` still contains
          -- `"1":"use_character_specific_slots"`. macro.lua reads the real
          -- key, so the feature worked and this row did nothing.
          Widgets.checkbox_menu_item(S.menu.labels.USE_CHARACTER_SPECIFIC_SLOTS, training_settings, "use_character_specific_slots", true, S.menu.descriptions.USE_CHARACTER_SPECIFIC_SLOTS_DESC),
          Widgets.list_menu_item(S.menu.labels.RECORDING_SLOT, training_settings, "recording_slot", recording_slot,4,S.menu.descriptions.RECORDING_SLOT_DESC),
          Widgets.checkbox_menu_item(S.menu.labels.LOOPED_PLAYBACK, training_settings, "looped_playback", true, S.menu.descriptions.LOOPED_PLAYBACK_DESC),
          Widgets.checkbox_menu_item(S.menu.labels.USE_RECORDING_SAVESTATE, training_settings, "use_recording_savestate", false, S.menu.descriptions.USE_RECORDING_SAVESTATE_DESC),
          Widgets.checkbox_menu_item(S.menu.labels.RANDOM_PLAYBACK, training_settings, "random_playback", false, S.menu.descriptions.RANDOM_PLAYBACK_DESC),
          enable_slot_1_menu_item,
          enable_slot_2_menu_item,
          enable_slot_3_menu_item,
          enable_slot_4_menu_item,
          enable_slot_5_menu_item,
        }
      },
      {
        name = S.menu.categories.GAUGE,
        entries = {
          Widgets.integer_menu_item(S.menu.labels.P1_MAX_LIFE, training_settings, "p1_max_life", 0, 288, false, 288, nil, S.menu.descriptions.MAX_LIFE_DESC),
          Widgets.integer_menu_item(S.menu.labels.P1_REFILL_TIMER, training_settings, "p1_refill_timer", 0, 20, false, 1, nil,S.menu.descriptions.REFILL_TIMER_DESC),
          Widgets.checkbox_menu_item(S.menu.labels.P1_INFINITE_DF, training_settings, "p1_infinite_df", true, S.menu.descriptions.INFINITE_DF_DESC),
          Widgets.integer_menu_item(S.menu.labels.P2_MAX_LIFE, training_settings, "p2_max_life", 0, 288, false, 288, nil, S.menu.descriptions.MAX_LIFE_DESC),
          Widgets.integer_menu_item(S.menu.labels.P2_REFILL_TIMER, training_settings, "p2_refill_timer", 0, 20, false, 1, nil, S.menu.descriptions.REFILL_TIMER_DESC),
          Widgets.checkbox_menu_item(S.menu.labels.P2_INFINITE_DF, training_settings, "p2_infinite_df", true, S.menu.descriptions.INFINITE_DF_DESC),
          Widgets.checkbox_menu_item(S.menu.labels.INFINITE_TIME, training_settings, "infinite_time", true, S.menu.descriptions.INFINITE_TIME_DESC),
          Widgets.checkbox_menu_item(S.menu.labels.P1_INSTANT_METER_REFILL, training_settings, "p1_instant_meter_refill", false, S.menu.descriptions.INSTANT_METER_REFILL_DESC),
          Widgets.checkbox_menu_item(S.menu.labels.P2_INSTANT_METER_REFILL, training_settings, "p2_instant_meter_refill", false, S.menu.descriptions.INSTANT_METER_REFILL_DESC),
        }
      },
    {
        name = S.menu.categories.PLAYER,
        entries = {
            Widgets.list_menu_item(S.menu.labels.DUMMY_NEUTRAL, training_settings, "dummy_neutral", dummy_neutral,1,S.menu.descriptions.DUMMY_NEUTRAL_DESC),
            Widgets.list_menu_item(S.menu.labels.ROLL_DIRECTION, training_settings, "roll_direction", roll_direction,1, S.menu.descriptions.ROLL_DIRECTION_DESC),
            anak_menu_item,
            lilith_gps_menu_item,
            lei_lei_stun_menu_item,
            Widgets.checkbox_menu_item(S.menu.labels.TECH_THROWS, training_settings, "throw_tech",true,S.menu.descriptions.TECH_THROWS_DESC),
            Widgets.list_menu_item(S.menu.labels.MIN_PB_INPUTS, training_settings, "min_pb_inputs", S.menu.choices.MIN_PB_INPUTS, 1, S.menu.descriptions.MIN_PB_INPUTS_DESC);
            Widgets.list_menu_item(S.menu.labels.GUARD, training_settings, "guard", guard,1, S.menu.descriptions.GUARD_DESC),

            block_chance_menu_item,
            Widgets.list_menu_item(S.menu.labels.GUARD_ACTION_TYPE, training_settings, "guard_action", guard_action_type, 1, S.menu.descriptions.GUARD_ACTION_TYPE_DESC_LIST, S.menu.descriptions.GUARD_ACTION_TYPE_DEFAULT_DESC),
            guard_action_frequency_menu_item,
            reversal_calculation_menu_item,
            counter_attack_stick_menu_item,
            counter_attack_button_menu_item,
            gc_button_menu_item,
            pb_button_menu_item,
            pb_rev_button_menu_item,
            guard_action_delay_menu_item,
            p1_reversal_list_menu_item,
            p1_reversal_strength_menu_item,
            p2_reversal_list_menu_item,
            p2_reversal_strength_menu_item,
        }
    },
    {
      name = S.menu.categories.DISPLAY,
      entries = {

        -- FOUR ARGUMENTS UNTIL 2026-08-08, so HUD_DESC landed in
        -- `_default_value` and `description` was nil: the row showed no
        -- description at all, and Reset assigned the description STRING to
        -- display_hud. That is committed too --
        -- `"display_hud":"Shows Health and Meter values"` in HEAD.
        Widgets.checkbox_menu_item(S.menu.labels.HUD, training_settings, "display_hud", true, S.menu.descriptions.HUD_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.MOVELIST, training_settings, "display_movelist", false,S.menu.descriptions.MOVELIST_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.FRAME_DATA, training_settings, "mo_enable_frame_data",true, S.menu.descriptions.FRAME_DATA_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.RECORDING_GUI, training_settings, "display_recording_gui",false, S.menu.descriptions.RECORDING_GUI_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.DISPLAY_HITBOXES, training_settings, "display_hitbox_default",true, S.menu.descriptions.DISPLAY_HITBOXES_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.PB_COUNTER, training_settings, "display_pb_counter",false, S.menu.descriptions.PB_COUNTER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.COMBO_COUNTER, training_settings, "display_combo_counter",false, S.menu.descriptions.COMBO_COUNTER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.DAMAGE_CALC, training_settings, "show_damage_calc",false, S.menu.descriptions.DAMAGE_CALC_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.GC_TRAINER, training_settings, "show_gc_trainer", false,S.menu.descriptions.GC_TRAINER_DESC),
        Widgets.list_menu_item(S.menu.labels.PUSHBOX_DISTANCE, training_settings, "show_x_distance", S.menu.choices.SHOW_PUSHBOX_DISTANCE,1,S.menu.descriptions.PUSHBOX_DISTANCE_DESC),

        Widgets.checkbox_menu_item(S.menu.labels.IAD_TRAINER, training_settings, "display_airdash_trainer", false,S.menu.descriptions.IAD_TRAINER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.DASH_INTERVAL_TRAINER, training_settings, "display_dash_interval_trainer", false,S.menu.descriptions.DASH_INTERVAL_TRAINER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.DASH_TIME_TRAINER, training_settings, "display_dash_length_trainer", false,S.menu.descriptions.DASH_TIME_TRAINER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.SHORT_HOP_COUNTER, training_settings, "display_short_hop_counter", false,S.menu.descriptions.SHORT_HOP_COUNTER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.DASH_ATTACK_CANCEL_TRAINER, training_settings, "display_dash_attack_cancel_trainer", false,S.menu.descriptions.DASH_ATTACK_CANCEL_TRAINER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.ATTACK_DASH_GAP_TRAINER, training_settings, "display_attack_dash_gap_trainer", false,S.menu.descriptions.ATTACK_DASH_GAP_TRAINER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.FRAME_TRAP_TRAINER, training_settings, "display_frame_trap_trainer", false,S.menu.descriptions.FRAME_TRAP_TRAINER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.BISHAMON_UBK_TRAINER, training_settings, "display_bishamon_ubk_trainer", false,S.menu.descriptions.BISHAMON_UBK_TRAINER_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.PB_STATS, training_settings, "display_pb_stats", false,S.menu.descriptions.PB_STATS_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.JUMP_IN_TRAINER, training_settings, "display_jump_in_trainer", false,S.menu.descriptions.JUMP_IN_TRAINER_DESC)
      }
    },
    {
      name = S.menu.categories.MATCHUP,
      entries = {
        matchup_p1_menu_item,
        matchup_p2_menu_item,
        matchup_go_menu_item,
      }
    },
    {
      name = S.menu.categories.ETC,
      entries = {
        Widgets.list_menu_item(S.menu.labels.LANGUAGE, training_settings, "language", S.menu.choices.LANGUAGE, 1, S.menu.descriptions.LANGUAGE_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.BGM_ON, training_settings, "bgm_on", true,S.menu.descriptions.BGM_ON_DESC),
        Widgets.integer_menu_item(S.menu.labels.GAME_SPEED, training_settings, "game_speed", 0, 3, false, 3, 0, S.menu.descriptions.GAME_SPEED_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.PUSHBOX_AXIS, training_settings, "display_pushbox_axis",false, S.menu.descriptions.PUSHBOX_AXIS_DESC),
        Widgets.checkbox_menu_item(S.menu.labels.INVULN_TIMER, training_settings, "show_invuln_timer", false,""),
        Widgets.checkbox_menu_item(S.menu.labels.MASH_TIMER, training_settings, "show_mash_timer", false,""),
        Widgets.checkbox_menu_item(S.menu.labels.THROW_INVULN_TIMER, training_settings, "show_throw_invuln_timer", false,""),
        Widgets.checkbox_menu_item(S.menu.labels.CURSE_TIMER, training_settings, "show_curse_timer", false,""),
        Widgets.checkbox_menu_item(S.menu.labels.PB_TIMER, training_settings, "show_pb_timer", false,""),
        Widgets.checkbox_menu_item(S.menu.labels.PB_PUSHBACK_TIMER, training_settings, "show_pb_pushback_timer", false,""),
        Widgets.checkbox_menu_item(S.menu.labels.PURSUIT_INDICATOR, training_settings, "show_pursuit_indicator", false, ""),
        Widgets.checkbox_menu_item(S.menu.labels.MOVE_STRENGTH_TESTING, training_settings, "show_move_strength", false,""),
        Widgets.checkbox_menu_item(S.menu.labels.PROJECTILE_COUNT_LIMITER_TESTING, training_settings, "show_projectile_count_limiter", false,""),
      }
    },
    -- The cabinet's own operator settings, asserted by
    -- scripts/trainers/vsav-test-menu.lua. Every list starts with "Game
    -- Default" at index 1, which writes nothing -- so these are inert until
    -- chosen, and the module refuses any byte the real test menu could not
    -- produce. The descriptions say WHEN each one lands, because that
    -- differs per setting and is the difference between "it works" and "it
    -- did nothing"; see MemoryMap.TestMenuDerived for the disassembly.
    {
      name = S.menu.categories.TEST_MENU,
      entries = {
        Widgets.list_menu_item(S.menu.labels.TEST_DAMAGE_LEVEL, training_settings, "test_damage_level", S.menu.choices.TEST_DAMAGE_LEVEL, 1, S.menu.descriptions.TEST_DAMAGE_LEVEL_DESC),
        Widgets.list_menu_item(S.menu.labels.TEST_DIFFICULTY, training_settings, "test_difficulty", S.menu.choices.TEST_DIFFICULTY, 1, S.menu.descriptions.TEST_DIFFICULTY_DESC),
        Widgets.list_menu_item(S.menu.labels.TEST_BATS_PER_GAME, training_settings, "test_bats_per_game", S.menu.choices.TEST_BATS_PER_GAME, 1, S.menu.descriptions.TEST_BATS_PER_GAME_DESC),
        Widgets.list_menu_item(S.menu.labels.TEST_AUTO_GUARD_SELECT, training_settings, "test_auto_guard_select", S.menu.choices.TEST_ON_OFF, 1, S.menu.descriptions.TEST_AUTO_GUARD_SELECT_DESC),
        Widgets.list_menu_item(S.menu.labels.TEST_Y_FLIP, training_settings, "test_y_flip", S.menu.choices.TEST_ON_OFF, 1, S.menu.descriptions.TEST_Y_FLIP_DESC),
      }
    },
    -- Layer hiding, asserted by scripts/trainers/vsav-video-layers.lua. Every
    -- list starts at "Game Default", which writes nothing, and Game Default
    -- also PUTS BACK exactly what was there rather than an assumed 0xFF.
    --
    -- These reach the EMULATOR's nBurnLayer and nSpriteEnable, not the game's
    -- layer-control shadow, so nothing here is emulated memory: it cannot
    -- travel inside a savestate or reach a rollout. That module's header has
    -- the whole argument for the choice, for why the second entry is named
    -- for the fighters as well as the HUD, and for why seven of the eight
    -- sprite-band rows say "(empty)".
    --
    -- BUILT FROM VideoLayers.MENU_ITEMS RATHER THAN LISTED HERE, which is the
    -- same reason the module owns the list at all: thirteen rows restated in
    -- two places is thirteen chances for a row to point at a bit it is not
    -- named for. The module already had to know the option key, the register
    -- and the bits; the label and the description now travel with them.
    --
    -- LABELS COME FROM THE CATALOG WHEN IT HAS THEM AND FROM THE MODULE WHEN
    -- IT DOES NOT. Only VIDEO_HIDE_BACKGROUND and VIDEO_HIDE_SPRITES are in
    -- scripts/i18n today; the eleven new rows carry English fallbacks in the
    -- module and pick the catalog up automatically once its keys land. A nil
    -- label is not cosmetic here -- the list widget concatenates it, so it
    -- would take the whole menu down on the frame this category is opened.
    Tree.video_category(),
    -- THE MARGINS AROUND THE GAME. Resolved by scripts/ui/margin-layout.lua
    -- and published to the shell once per logic tick by scripts/ui/margin.lua.
    --
    -- LAYOUT ONLY. What a row of inputs CONTAINS -- the viewer mode, how many
    -- entries, how long they are kept -- is not here: it belongs to the Input
    -- Viewer panel in the second window (Alt+L), where a slider and a live
    -- preview are native and a list-of-choices is a poor fit. The two own
    -- disjoint keys on purpose, so neither can overwrite the other's setting.
    --
    -- Every list starts at Default and Default ASSERTS NOTHING -- it resolves
    -- to the built-in arrangement (P1 left, P2 right, legend along the
    -- bottom), which is the same thing someone who never opens this menu gets.
    --
    -- An unsatisfiable choice is not silently fixed up. Two panels pointed at
    -- the same side is drawn as a red message IN that margin naming both,
    -- because a HUD that quietly shows P2's inputs where P1's were configured
    -- is the one failure an input display must not have.
    {
      name = S.menu.categories.MARGINS,
      entries = {
        Widgets.list_menu_item(S.menu.labels.MARGIN_INPUTS_P1, training_settings, "margin_inputs_p1", S.menu.choices.MARGIN_PLACE, 1, S.menu.descriptions.MARGIN_INPUTS_P1_DESC),
        Widgets.list_menu_item(S.menu.labels.MARGIN_INPUTS_P2, training_settings, "margin_inputs_p2", S.menu.choices.MARGIN_PLACE, 1, S.menu.descriptions.MARGIN_INPUTS_P2_DESC),
        Widgets.list_menu_item(S.menu.labels.MARGIN_LEGEND, training_settings, "margin_legend", S.menu.choices.MARGIN_PLACE, 1, S.menu.descriptions.MARGIN_LEGEND_DESC),
        Widgets.list_menu_item(S.menu.labels.MARGIN_THICK_LEFT, training_settings, "margin_thick_left", S.menu.choices.MARGIN_THICK, 1, S.menu.descriptions.MARGIN_THICK_DESC),
        Widgets.list_menu_item(S.menu.labels.MARGIN_THICK_RIGHT, training_settings, "margin_thick_right", S.menu.choices.MARGIN_THICK, 1, S.menu.descriptions.MARGIN_THICK_DESC),
        Widgets.list_menu_item(S.menu.labels.MARGIN_THICK_TOP, training_settings, "margin_thick_top", S.menu.choices.MARGIN_THICK, 1, S.menu.descriptions.MARGIN_THICK_DESC),
        Widgets.list_menu_item(S.menu.labels.MARGIN_THICK_BOTTOM, training_settings, "margin_thick_bottom", S.menu.choices.MARGIN_THICK, 1, S.menu.descriptions.MARGIN_THICK_DESC),
        Widgets.list_menu_item(S.menu.labels.MARGIN_SHRINK, training_settings, "margin_shrink_game", S.menu.choices.MARGIN_SHRINK, 1, S.menu.descriptions.MARGIN_SHRINK_DESC),
      }
    }
}
end

-- Applies a language change made in the Language menu item live, so the
-- menu (and HUD) re-render in the new language this frame instead of
-- waiting for a script reload. Cheap when unchanged. A change here also
-- counts as an explicit language choice, so the first-run picker won't
-- prompt afterward.
function Tree.refresh_language()
  if S.refresh() then
    training_settings.language_selected = true
    util.save_training_data()
    localize()
  end
end

-- Rebuilds the reversal-list items every frame (not just on language
-- switch) since they depend on the current character, then returns the
-- fresh category/entry tree.
-- The reversal-name lists alone, without the widget tree.
--
-- Split out when these WERE needed every frame: menu.lua copied them into
-- globals.stats.p*_current_move_list for dummyState. That is no longer true --
-- dummyState now reads charMoves' own `reversal_names`, which is built in the
-- same pass as the `reversals` table it looks names up in, so the two cannot
-- skew. This is called only from Tree.build() now, i.e. only while the menu is
-- on screen.
--
-- The split still earns its keep for the reason it was made: building the whole
-- tree unconditionally cost a measured 36.9 KB/frame / 2.2 MB/s with the menu
-- CLOSED, the single largest source of Lua garbage in the running trainer.
--
-- MARKING THE ENTRIES COSTS ONE PASS, NOT A SECOND BUILD. This used to call
-- get_player_movelists() twice (once per side); it now calls it once and reads
-- both sides out of the one result, so the added work is two
-- MoveConditions.context() readings (~20 memory reads) plus a short string per
-- reversal move -- roughly 30 strings a frame, and only while the menu is on
-- screen. [OPEN] not profiled against the 36.9 KB figure above; if the menu
-- ever feels heavy this is the first thing to memoise, keyed on the character
-- plus the handful of ctx fields any condition actually reads.
function Tree.refresh_move_lists()
  p1_reversal_names, p1_reversal_descs,
  p2_reversal_names, p2_reversal_descs = refresh_reversal_lists()
end

--[[ The "Video" category, built from VideoLayers.MENU_ITEMS.

  Thirteen list rows -- four nBurnLayer bits and eight nSpriteEnable bands,
  each independently switchable, plus the one grouped row ("Hide Background")
  that covers three of the layer bits at once -- and then the button that puts
  all thirteen back.

  ORDER IS THE MODULE'S, and it is load-bearing rather than cosmetic:
  render.lua sends the 12th VISIBLE entry onward into a second column, so the
  order decides which rows have to fit the narrower budget. The spec sizes
  every row this builds against Render.LAYOUT and fails on one that would
  overlap. None of these rows has an `is_disabled`, so "12th visible" is
  simply "12th", and the column each row lands in is decidable offline.

  "SHOW EVERYTHING" WRITES THE SETTINGS, NOT THE MACHINE. It resets the
  options; the next per-frame tick does the restore through exactly the path
  Game Default uses. A second restore route here would be a second thing that
  could disagree with the first, and this one is the way out of a black screen
  -- it has to be the boring one.

  It does not save the file itself: navigation.lua calls
  `util.save_training_data()` immediately after any `validate()`, so a save
  here would write training_settings.json twice in the same frame.
]]
function Tree.video_category()
  local entries = {}
  for i = 1, #VideoLayers.MENU_ITEMS do
    local item = VideoLayers.MENU_ITEMS[i]
    entries[#entries + 1] = Widgets.list_menu_item(
      VideoLayers.menu_label(S, item),
      training_settings, item.option,
      S.menu.choices.VIDEO_HIDE, VideoLayers.CHOICE_DEFAULT,
      VideoLayers.menu_description(S, item))
  end
  -- The per-element HUD rows, after the layer rows. They are a different
  -- MECHANISM (the game's own sprite list, not the emulator's layer mask --
  -- see scripts/trainers/vsav-hud-elements.lua) but the same CONTRACT, so
  -- they share the Game Default | Hidden choice list and the reset button.
  for i = 1, #HudTrainer.MENU_ITEMS do
    local item = HudTrainer.MENU_ITEMS[i]
    entries[#entries + 1] = Widgets.list_menu_item(
      HudTrainer.menu_label(S, item),
      training_settings, item.option,
      S.menu.choices.VIDEO_HIDE, HudTrainer.CHOICE_DEFAULT,
      HudTrainer.menu_description(S, item))
  end
  -- Show Everything resets BOTH modules' rows. It walks each module's own
  -- MENU_ITEMS rather than naming keys, so a row added later cannot be left
  -- behind by the one control whose whole job is to be the way back.
  local reset = Widgets.button_menu_item(VideoLayers.reset_label(S), function()
    VideoLayers.reset_options(training_settings)
    HudTrainer.reset_options(training_settings)
  end)
  reset.description = function() return VideoLayers.reset_description(S) end
  entries[#entries + 1] = reset
  return { name = S.menu.categories.VIDEO, entries = entries }
end

function Tree.build()
  Tree.refresh_move_lists()
  p1_reversal_list_menu_item = Widgets.list_menu_item(S.menu.labels.P1_REVERSAL_LIST, training_settings, "p1_reversal_list", p1_reversal_names, 1, p1_reversal_descs, S.menu.descriptions.P2_REVERSAL_LIST_DESC )
  p1_reversal_list_menu_item.is_disabled = char_specific_reversal_is_disabled
  p2_reversal_list_menu_item = Widgets.list_menu_item(S.menu.labels.P2_REVERSAL_LIST, training_settings, "p2_reversal_list", p2_reversal_names, 1, p2_reversal_descs, S.menu.descriptions.P2_REVERSAL_LIST_DESC)
  p2_reversal_list_menu_item.is_disabled = char_specific_reversal_is_disabled

  p1_reversal_strength_menu_item = Widgets.list_menu_item(S.menu.labels.REVERSAL_STRENGTH, training_settings, "p1_reversal_strength", S.menu.choices.REVERSAL_STRENGTH, 1)
  p1_reversal_strength_menu_item.is_disabled = char_specific_reversal_is_disabled
  p2_reversal_strength_menu_item = Widgets.list_menu_item(S.menu.labels.P2_REVERSAL_STRENGTH, training_settings, "p2_reversal_strength", S.menu.choices.REVERSAL_STRENGTH, 1, nil, S.menu.descriptions.P2_REVERSAL_STRENGTH_DESC)
  p2_reversal_strength_menu_item.is_disabled = char_specific_reversal_is_disabled

  return get_menu()
end

-- `Tree.current_move_lists()` was removed here: its only caller was menu.lua's
-- per-frame copy into globals.stats, which is gone. charMoves publishes the
-- same lists as globals.state.char_moves.P*.reversal_names.

return Tree
