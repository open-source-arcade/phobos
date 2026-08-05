-- remember 100 most recent states
local Reactive = require 'scripts.core.reactive'
local dummy_state_producer = Reactive.Stream.new(100)

local MemoryMap = require 'scripts.state.memory-map'

-- "knocked down" is not a distinct flag -- it re-reads BLOCKING_OR_HIT_FLAG
-- under a different name (see memory-map.lua's KNOWN_ISSUES). p1's copy is
-- read via -0x400 below rather than P1_BASE directly, matching the source's
-- original form.
local dummy_knocked_down_addr = MemoryMap.addr(2, MemoryMap.Player.BLOCKING_OR_HIT_FLAG)
local p2_facing_addr          = MemoryMap.addr(2, MemoryMap.Player.FACING)
local p1_facing_addr          = MemoryMap.addr(1, MemoryMap.Player.FACING)
local p1_can_pursuit = false
local p2_can_pursuit = false
local p1_ground_special = false
local p2_ground_special = false

local OptionVocab = require 'scripts.state.vsav-option-vocab'
local get_gc_button = OptionVocab.get_gc_button
local get_guard_action = OptionVocab.get_guard_action
local get_pb_type = OptionVocab.get_pb_type
local get_pb_type_rec = OptionVocab.get_pb_type_rec
local get_counter_attack_button = OptionVocab.get_counter_attack_button
local get_counter_attack_stick = OptionVocab.get_counter_attack_stick
local get_recording_slot = OptionVocab.get_recording_slot
local get_p1_reversal_strength = OptionVocab.get_p1_reversal_strength
local get_p2_reversal_strength = OptionVocab.get_p2_reversal_strength

local function get_p2_facing()
	local p2_facing_val  = memory.readbyte(p2_facing_addr)

	if p2_facing_val == 1 then
		return "right"
	end
	if p2_facing_val == 0 then
		return "left"
	end
end

local function get_p1_facing()
	local p1_facing_val  = memory.readbyte(p1_facing_addr)

	if p1_facing_val == 1 then
		return "right"
	end
	if p1_facing_val == 0 then
		return "left"
	end
end

local function get_p1_towards()
	local facing = get_p1_facing()
	local p1_towards = nil

	if facing == "right" then
		p1_towards = "P1 Right"
	else
		p1_towards = "P1 Left"
	end
	return p1_towards
end

local function get_p1_away()
	local facing = get_p1_facing()
	local p1_away = nil
	if facing == "right" then
		p1_away = "P1 Left"
	else
		p1_away = "P1 Right"
	end
	return p1_away
end

local function get_p2_towards()
	local facing = get_p2_facing()
	local p2_towards = nil

	if facing == "right" then
		p2_towards = "P2 Right"
	else
		p2_towards = "P2 Left"
	end
	return p2_towards
end

local function get_p2_away()
	local facing = get_p2_facing()
	local p2_away = nil
	if facing == "right" then
		p2_away = "P2 Left"
	else
		p2_away = "P2 Right"
	end
	return p2_away
end

local function setShouldRoll()
    if globals.state.game_state.match_begun and memory.readbyte(dummy_knocked_down_addr) == 2 then
        return true
    else
        return false
    end
end

local p1_base_addr = MemoryMap.P1_BASE
local p2_base_addr = MemoryMap.P2_BASE

local StatusVocab = require 'scripts.state.vsav-status-vocab'
local get_character = StatusVocab.get_character
local parse_status_1 = StatusVocab.parse_status_1
local parse_status_2 = StatusVocab.parse_status_2

local function get_pursuit_ok(player)
    local pursuit_ok = false
    if player == 1 then
        if p1_can_pursuit == true and p1_ground_special == true then
            pursuit_ok = true
        else 
            pursuit_ok = false
        end
    end
    if player == 2 then
        if p2_can_pursuit == true and p2_ground_special == true then
            pursuit_ok = true
        else 
            pursuit_ok = false
        end
    end
    return pursuit_ok
end
-- ONE SOURCE FOR THE NAME AND THE TABLE IT IS LOOKED UP IN.
--
-- This used to take `move_name` from globals.stats.p*_current_move_list --
-- written by menu.lua's guiRegister -- and then search
-- globals.state.char_moves.P*.reversals, written by register-before.lua. Two
-- producers, at DIFFERENT POINTS IN THE FRAME: guiRegister runs after
-- registerBefore, so a snapshot taken between them matched the PREVIOUS
-- frame's name list against THIS frame's reversal table. On a character switch
-- the old name is absent from the new table, `move_object` falls out nil, and
-- the reversal silently does not happen.
--
-- char_moves already carries `reversal_names` alongside `reversals` -- same
-- table, same producer, same frame -- so the skew cannot exist. globals.stats
-- was only ever a courier between the two, and dummyState was its only reader.
local function get_p1_char_specific_reversal()
    local current = globals.config.options.p1_reversal_list
    local moves = globals.state.char_moves and globals.state.char_moves.P1
    if moves and moves.reversal_names then
        local move_name = moves.reversal_names[current]
        local move_object
        for k, v in pairs(moves.reversals) do
            if v["name"] == move_name then
                move_object = v
            end
        end
        return move_object
    end
end

-- Same fix as P1 above; see that comment for why.
local function get_p2_char_specific_reversal()
    local current = globals.config.options.p2_reversal_list
    local moves = globals.state.char_moves and globals.state.char_moves.P2
    if moves and moves.reversal_names then
        local move_name = moves.reversal_names[current]
        local move_object
        for k, v in pairs(moves.reversals) do
            if v["name"] == move_name then
                move_object = v
            end
        end
        return move_object
    end
end

local function set_min_pb_inputs()
  local fn = nil
  local min_inputs = globals.config.options.min_pb_inputs + 2
  if min_inputs > 3 then
    fn = function()
      if memory.getregister("m68000.d0") < min_inputs then
        memory.setregister("m68000.d0", 0x00000000)
      end
    end
  end
  memory.registerexec(MemoryMap.ExecHooks.PUSHBLOCK_INPUT_COUNT_CHECK, fn)
end

local CharacterQuirks = require 'scripts.state.vsav-character-quirks'

local function a6_contains_p1()
  return memory.getregister("m68000.a6") == p1_base_addr
end


local function set_pursuit_hooks()
  memory.registerexec(MemoryMap.ExecHooks.PURSUIT_RESTRICTION_SET, function()
    if a6_contains_p1() and p1_can_pursuit then
      p1_can_pursuit = false
    elseif not a6_contains_p1() and p2_can_pursuit then
      p2_can_pursuit = false
    end
  end)
  memory.registerexec(MemoryMap.ExecHooks.PURSUIT_RESTRICTION_CLEAR, function()
    if a6_contains_p1() then
      p1_can_pursuit = true
    else
      p2_can_pursuit = true
    end
  end)
end

local function set_ground_special()
    if memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.AIR_STATE)) ~= 0x00 -- P1 Air State
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.CHAIN_FLAG)) ~= 0x00 -- P1 Chain p1_attack_flag
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.DASH_ATTACK)) ~= 0x00 -- P1 Dash Attack
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_TECH_HIT)) ~= 0x00 -- P1 is Tech HIt
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.OTG_RESTRICTION)) ~= 0x00 -- P1 OTG Restriction
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.DARK_FORCE_ON_CRAB)) ~= 0x00 -- P1 Dark Force / On Crab
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT) ~= 0x00 -- Total Disarmament
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_LOSE) ~= 0x00 -- P1 Time Over Lose
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_WIN) ~= 0x00 -- P1 Time Over Win
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT_INTRO) ~= 0x00 -- P1 Intro Disarmament
    or memory.readword(MemoryMap.addr(1, MemoryMap.Player.ACTION_STATE)) == 0x0202 -- P1 is hit
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0xE -- P1 is Special
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x10 -- P1 is ES
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x12 -- P1 is EX
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x16 -- P1 Dark Force Startup
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x1A -- P1 Dark Force Recovery
    or memory.readword(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0606 -- P1 Air attack
    or memory.readword(MemoryMap.addr(1, MemoryMap.Player.THROW_STATE)) == 0x4 -- P1 is throw
    or memory.readword(MemoryMap.addr(1, MemoryMap.Player.THROW_STATE)) == 0x6 -- P1 get throw
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0A and memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.CANCEL_TIMER)) == 0x00 -- P1 Normals & Special Cancels
    then p1_ground_special = false
    else p1_ground_special = true
    end   

    if memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.AIR_STATE)) ~= 0x00 -- P2 Air State
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.CHAIN_FLAG)) ~= 0x00 -- P2 Chain p1_attack_flag
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.DASH_ATTACK)) ~= 0x00 -- P2 Dash Attack
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_TECH_HIT)) ~= 0x00  -- P2 is Tech HIt
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.OTG_RESTRICTION)) ~= 0x00 -- P2 OTG Restriction
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.DARK_FORCE_ON_CRAB)) ~= 0x00 -- P2 Dark Force / On Crab
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT) ~= 0x00 -- Total Disarmament
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_LOSE) ~= 0x00 -- P2 Time Over Lose
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_WIN) ~= 0x00 -- P2 Time Over Win
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT_INTRO) ~= 0x00 -- P2 Intro Disarmament
    or memory.readword(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x0202 -- P2 is hit
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0xE -- P2 is Special
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x10 -- P2 is ES
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x12 -- P2 is EX
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x16 -- P2 Dark Force Startup
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x1A -- P2 Dark Force Recovery
    or memory.readword(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0606 -- P2 Air attack
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0A and memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.CANCEL_TIMER)) == 0x00 -- P2 Normals & Special Cancels
    then p2_ground_special = false
    else p2_ground_special = true
    end
end

local function get_distance_between_players()
    local pushes = globals.state.pushboxes
    if not pushes then
        return
    end
    if not pushes.p1 or not pushes.p2 then
        return
    end
    local distance = 0
    local on_left = 'p1'
    if pushes.p1.right > pushes.p2.right then
        on_left = 'p2'
    end

    if on_left == 'p1' then
        distance = pushes.p2.left - pushes.p1.right
    else
        distance = pushes.p1.left - pushes.p2.right
    end

    return distance
end

-- Fills `out` IN PLACE when given, so a caller that owns a recycled
-- table (scripts/state/snapshot-history.lua) pays no allocation per
-- frame. Measured: building this table fresh costs 5.06 KB a call, and
-- it is called about twice per displayed frame -- ~600 KB/s of garbage,
-- which is the sawtooth the profiler shows. Without `out` it still
-- allocates, for callers that genuinely want their own copy.
-- Buffers for the dummy_state_service stream (see the updater below for
-- why these are separate from the snapshot-history ring).
local SERVICE_BUFFERS = 4
local service_buffers = {}
for i = 1, SERVICE_BUFFERS do service_buffers[i] = {} end
local service_slot = 0

local function get_dummy_state(out)
    local c = out or {}
    c.distance_between_players = get_distance_between_players()

    c.p1_char = get_character(p1_base_addr)
    c.p1_status_1 = parse_status_1(p1_base_addr)
    c.p1_status_2 = parse_status_2(p1_base_addr)
    c.p1_block_stun_timer = memory.readbyte(MemoryMap.PlayerAbsolute.P1_BLOCK_STUN_TIMER)
    c.p1_proxy_block = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0C
    c.p1_block_state = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x00
    c.p1_es_attack_flag = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x12
    c.p1_ex_attack_flag = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x10
    c.p1_dashing = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x14
    c.p1_attack_flag = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_ATTACKING)) ~= 0x00
    c.p1_reversal = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.REVERSAL))
    c.p1_facing = get_p1_facing()
    c.p1_away_btn = get_p1_away()
    c.p1_toward_btn = get_p1_towards()
    c.p1_is_dashing = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_DASHING)) ~= 0
    c.p1_is_attacking = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_ATTACKING)) ~= 0
    c.p1_in_air = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.AIR_STATE)) ~= 0
    c.p1_y = memory.readword(MemoryMap.addr(1, MemoryMap.Player.Y_POS))
    c.p1_guarding = memory.readbyte(MemoryMap.PlayerAbsolute.P1_GUARDING) ~= 0
    c.p1_is_blocking_or_hit = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.BLOCKING_OR_HIT_FLAG)) == 2
    c.p1_pushback_timer = memory.readword(MemoryMap.addr(1, MemoryMap.Player.PUSHBACK_TIMER))
    c.p1_is_crouching = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_CROUCHING)) ~= 0
        -- "tech_hit" is VSAV's pushblock mechanic (a defensive maneuver in
        -- response to being hit/blocking, same category as GC), not throw
        -- teching -- p1_tech_hit's "did P1 successfully pushblock" is
        -- detected via the OTHER player's pushback timer reacting (the
        -- attacker gets shoved back), so p2_tech_hit mirrors that with the
        -- addresses swapped.
    c.p1_tech_hit = memory.readword(MemoryMap.addr(2, MemoryMap.Player.PUSH_BLOCK_PUSHBACK_TIMER)) ~= 0
    c.p2_tech_hit = memory.readword(MemoryMap.addr(1, MemoryMap.Player.PUSH_BLOCK_PUSHBACK_TIMER)) ~= 0
    c.p1_can_pursuit = p1_can_pursuit
    c.p1_pursuit_ok = get_pursuit_ok(1)

    c.p1_chain = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.CHAIN_FLAG)) ~= 0x00
    c.p1_dash_Attack = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.DASH_ATTACK)) ~= 0x00
    c.p1_is_tech_hit = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_TECH_HIT)) ~= 0
    c.p1_otg_restriction = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.OTG_RESTRICTION)) ~= 0
    c.p1_DF_on_the_crab = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.DARK_FORCE_ON_CRAB)) ~= 0
    c.p1_disarmament = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT) ~= 0
    c.p1_time_over_lose = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_LOSE) ~= 0
    c.p1_time_over_win = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_WIN) ~= 0
    c.p1_disarmament_intro = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT_INTRO) ~= 0
    c.p1_is_hit = memory.readdword(MemoryMap.addr(1, MemoryMap.Player.ACTION_STATE)) == 0x02020400
    c.p1_not_actively_hurt = memory.readword(MemoryMap.addr(1, MemoryMap.Player.ACTION_STATE)) == 0x0200
    c.p1_is_special = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0E
    c.p1_is_es = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x10
    c.p1_is_ex = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x12
    c.p1_is_df_startup = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x16
    c.p1_is_df_recovery = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x1A
    c.p1_jump_attack = memory.readword(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0606
    c.p1_cancel_timer = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.CANCEL_TIMER)) ~= 0
    c.p1_ground_special = p1_ground_special

    c.p2_char = get_character(p2_base_addr)
    c.p2_status_1 = parse_status_1(p2_base_addr)
    c.p2_status_2 = parse_status_2(p2_base_addr)
    c.p2_knocked_down = memory.readbyte(dummy_knocked_down_addr) -- our knocked down is actually guard stun
    c.p2_facing = get_p2_facing()
    c.p2_away_btn = get_p2_away()
    c.p2_toward_btn = get_p2_towards()
        -- ~= 0 added to match p1_is_dashing/p1_in_air's boolean coercion --
        -- these returned the raw byte before, which would have silently
        -- broken `delta.current == true`-style checks (1 ~= true in Lua)
        -- once trackers started subscribing to these for PlayerRoles
        -- bidirectionality.
    c.p2_is_dashing = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_DASHING)) ~= 0
    c.p2_in_air = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.AIR_STATE)) ~= 0
    c.p2_guarding = memory.readbyte(MemoryMap.PlayerAbsolute.P2_GUARDING) ~= 0
    c.p2_is_blocking_or_hit = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.BLOCKING_OR_HIT_FLAG)) == 2
    c.p2_is_attacking = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_ATTACKING)) ~= 0
    c.p2_y = memory.readword(MemoryMap.addr(2, MemoryMap.Player.Y_POS))
    c.p2_pushback_timer = memory.readword(MemoryMap.addr(2, MemoryMap.Player.PUSHBACK_TIMER))
        -- KNOWN_ISSUES #2 resolved: the stride-based address
        -- (P2_BLOCK_STUN_TIMER_ALT, == P1_BLOCK_STUN_TIMER + PLAYER_STRIDE)
        -- confirmed correct, not the bare literal P2_BLOCK_STUN_TIMER.
        -- This field was previously dead (zero consumers) using the wrong
        -- address; now live via state-events.lua for guardCancel.lua.
    c.p2_block_stun_timer = memory.readbyte(MemoryMap.PlayerAbsolute.P2_BLOCK_STUN_TIMER_ALT)
    c.p2_proxy_block = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0C
    c.p2_block_state = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x00
    c.p2_attack_flag = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_ATTACKING)) ~= 0x00
    c.p2_reversal = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.REVERSAL))
    c.p2_reversal_frame = memory.readdword(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x02020400
    c.p2_is_crouching = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_CROUCHING))
    c.p2_can_pursuit = p2_can_pursuit
    c.p2_chain = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.CHAIN_FLAG)) ~= 0
    c.p2_dash_Attack = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.DASH_ATTACK)) ~= 0
    c.p2_is_tech_hit = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_TECH_HIT)) ~= 0
    c.p2_otg_restriction = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.OTG_RESTRICTION)) ~= 0
    c.p2_DF_on_the_crab = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.DARK_FORCE_ON_CRAB)) ~= 0
    c.p2_disarmament = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT) ~= 0
    c.p2_time_over_lose = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_LOSE) ~= 0
    c.p2_time_over_win = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_WIN) ~= 0
    c.p2_disarmament_intro = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT_INTRO) ~= 0
    c.p2_is_hit = memory.readdword(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x02020400
    c.p2_not_actively_hurt = memory.readword(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x0200
    c.p2_is_special = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x0E
    c.p2_is_es = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 10
    c.p2_is_ex = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 12
    c.p2_is_df_startup = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 16
    c.p2_is_df_recovery = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x1A
    c.p2_jump_attack = memory.readword(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0606
    c.p2_cancel_timer = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.CANCEL_TIMER)) ~= 0
    c.p2_ground_special = p2_ground_special
    c.p2_pursuit_ok = get_pursuit_ok(2)

    c.enable_roll = setShouldRoll()
    c.guard_action = get_guard_action()
    c.gc_button = get_gc_button()

    c.counter_attack_button = get_counter_attack_button()
    c.counter_attack_stick = get_counter_attack_stick()

    c.recording_slot = get_recording_slot()

    c.pb_type = get_pb_type()
    c.pb_type_rec = get_pb_type_rec()
    c.p1_char_specific_reversal = get_p1_char_specific_reversal()
    c.p1_reversal_strength = get_p1_reversal_strength()
    c.p2_char_specific_reversal = get_p2_char_specific_reversal()
    c.p2_reversal_strength = get_p2_reversal_strength()

    c.refresh_dummy = get_dummy_state

    return c
end

local register_before_api = { get_dummy_state = get_dummy_state }

local dummyStateModule = {
    ["registerBefore"] = function()
        CharacterQuirks.get_anak_projectile()
        CharacterQuirks.set_lei_lei_stun_item()
        CharacterQuirks.set_lilith_gloomy_puppet_show()
        set_min_pb_inputs()
        set_pursuit_hooks()
        set_ground_special()
        -- Constant table, not a fresh one per call: this runs every frame
        -- and the contents never vary.
        return register_before_api
    end,
    ["dummy_state_service_updater"] = function(cycle, frame, tick)
        -- Own rotation, deliberately NOT the snapshot-history ring: that
        -- ring advances once per displayed frame, this fires on the
        -- frameskip-tick cadence, and sharing it would let two writers
        -- claim the same slot in one frame -- which is exactly how
        -- Reactive.delta's at(0) and at(1) would end up aliasing and
        -- every state-delta trainer would silently stop firing
        -- (current would always equal previous).
        --
        -- delta only ever reads at(0)/at(1), so 2 buffers is the real
        -- requirement; 4 is cheap (~20 KB once) and leaves margin if
        -- something ever reads one deeper.
        service_slot = (service_slot % SERVICE_BUFFERS) + 1
        local state = get_dummy_state(service_buffers[service_slot])
        state["cycle"] = cycle
        state["frame"] = frame
        state["tick"] = tick
        dummy_state_producer(state)
    end,
    ["dummy_state_service"] = function()
      return dummy_state_producer
    end,
}

return dummyStateModule
