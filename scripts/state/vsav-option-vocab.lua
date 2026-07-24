--[[
  Training-menu option-code -> display-name/value lookup tables, extracted
  from dummyState.lua verbatim (see scripts/ARCHITECTURE.md's dummyState.lua
  spec, extraction step 3 -- pure relocation only, no logic change).

  Unlike vsav-status-vocab.lua (VSAV game-state vocabulary, read from
  memory), these all read globals.config.options.* -- they're this training
  mode's own menu vocabulary, not something reverse-engineered from the
  game. GUARD_ACTION_NAMES is the one exception worth knowing about: it
  encodes VSAV's specific defensive-options taxonomy (gc/pb/reversal/
  counter) as a *shape*, not just values -- a different game's defense
  system wouldn't reuse these keys meaningfully, only the lookup-table
  *pattern*.
]]

local GC_BUTTON_TYPES = {
    [0x2] = "LP",
    [0x3] = "LK",
    [0x4] = "MP+HP",
    [0x5] = "MK+HK",
}
local function get_gc_button()
    return GC_BUTTON_TYPES[globals.config.options.gc_button] or "none"
end

local GUARD_ACTION_NAMES = {
    [0x1] = "none",
    [0x2] = "gc",
    [0x3] = "pb",
    [0x4] = "Character Specific Reversal",
    [0x5] = "recording on reversal",
    [0x6] = "reversal",
    [0x7] = "Character Specific Counter",
    [0x8] = "counter",
    [0x9] = "recording on counter",
    [0xA] = "recording on pushblock",
}
local function get_guard_action()
    return GUARD_ACTION_NAMES[globals.config.options.guard_action]
end

local PB_TYPE_NAMES = {
    [0x1] = "none",
    [0x2] = "light",
    [0x3] = "medium",
    [0x4] = "heavy",
    [0x5] = "ascending",
    [0x6] = "descending",
    [0x7] = "random",
}
local function get_pb_type()
    return PB_TYPE_NAMES[globals.config.options.pb_type] or "none"
end

local function get_pb_type_rec()
    return PB_TYPE_NAMES[globals.config.options.pb_type_rec] or "none"
end

local COUNTER_ATTACK_BUTTON_NAMES = {
    [0x1] = "none",
    [0x2] = "LP",
    [0x3] = "LK",
    [0x4] = "MP",
    [0x5] = "MK",
    [0x6] = "HP",
    [0x7] = "HK",
    [0x8] = "MP+HP",
    [0x9] = "MK+HK",
    [0xA] = "LP+LK",
    [0xB] = "MP+MK",
    [0xC] = "MP+MK",
}
local function get_counter_attack_button()
    return COUNTER_ATTACK_BUTTON_NAMES[globals.config.options.counter_attack_button] or "none"
end

local COUNTER_ATTACK_STICK_NAMES = {
    [0x1] = "none",
    [0x2] = "up",
    [0x3] = "up-back",
    [0x4] = "down-back",
    [0x5] = "up-forward",
    [0x6] = "down-forward",
    [0x7] = "QCF",
    [0x8] = "QCB",
    [0x9] = "HCF",
    [0xA] = "HCB",
    [0xB] = "DPF",
    [0xC] = "DPB",
    [0xD] = "360",
    [0xE] = "720",
    [0xF] = "back dash",
    [0x10] = "back dash cancel",
    [0x11] = "forward dash",
    [0x12] = "forward dash cancel",
}
local function get_counter_attack_stick()
    return COUNTER_ATTACK_STICK_NAMES[globals.config.options.counter_attack_stick] or "none"
end

local RECORDING_SLOT_NAMES = {
    [0x1] = "last_recording.mis",
    [0x2] = "slot_1.mis",
    [0x3] = "slot_2.mis",
    [0x4] = "slot_3.mis",
    [0x5] = "slot_4.mis",
    [0x6] = "slot_5.mis",
}
local function get_recording_slot()
    return RECORDING_SLOT_NAMES[globals.config.options.recording_slot] or "none"
end

local REVERSAL_STRENGTH_VALUES = {
    [1] = 0x00,
    [2] = 0x02,
    [3] = 0x04,
    [4] = 0x06,
}
local function get_p1_reversal_strength()
    return REVERSAL_STRENGTH_VALUES[globals.config.options.p1_reversal_strength]
end

local function get_p2_reversal_strength()
    return REVERSAL_STRENGTH_VALUES[globals.config.options.p2_reversal_strength]
end

return {
	GC_BUTTON_TYPES = GC_BUTTON_TYPES,
	get_gc_button = get_gc_button,
	GUARD_ACTION_NAMES = GUARD_ACTION_NAMES,
	get_guard_action = get_guard_action,
	PB_TYPE_NAMES = PB_TYPE_NAMES,
	get_pb_type = get_pb_type,
	get_pb_type_rec = get_pb_type_rec,
	COUNTER_ATTACK_BUTTON_NAMES = COUNTER_ATTACK_BUTTON_NAMES,
	get_counter_attack_button = get_counter_attack_button,
	COUNTER_ATTACK_STICK_NAMES = COUNTER_ATTACK_STICK_NAMES,
	get_counter_attack_stick = get_counter_attack_stick,
	RECORDING_SLOT_NAMES = RECORDING_SLOT_NAMES,
	get_recording_slot = get_recording_slot,
	REVERSAL_STRENGTH_VALUES = REVERSAL_STRENGTH_VALUES,
	get_p1_reversal_strength = get_p1_reversal_strength,
	get_p2_reversal_strength = get_p2_reversal_strength,
}
