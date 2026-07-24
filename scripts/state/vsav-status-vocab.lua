--[[
  VSAV animation-state/character vocabulary, extracted from dummyState.lua
  verbatim (see scripts/ARCHITECTURE.md's dummyState.lua spec, extraction
  step 2 -- pure relocation only, no logic change).

  get_character()'s CHARACTER_NAMES table is the SECOND of three
  independently-duplicated char_id->name mappings in this codebase
  (scripts/utilities/game_memory.lua, scripts/state/charMoves.lua are the
  other two). This copy agrees with game_memory.lua's (0x0B = "Random
  Select"), NOT charMoves.lua's ("Zabel") -- a genuine VSAV quirk (Zabel
  occupies two char_id slots depending on context), not a bug. Preserved
  exactly as-is; do not reconcile with the other two copies.

  Deliberately NOT done in this pass: get_dummy_state() has several inline
  magic-number ACTION_SUB_STATE comparisons (p1_proxy_block == 0x0C, etc.)
  that could be reconciled to use parse_status_2() by name instead --
  ARCHITECTURE.md flags this as a real cleanup opportunity, but it changes
  derivation logic feeding 9+ consumer files' behavior and hasn't been
  live-verified, so it's left for a pass where that's possible.
]]

local MemoryMap = require './scripts/state/memory-map'

local STATUS_1_NAMES = {
    [0x00] = "Normal",
    [0x02] = "Hurt or Block",
    [0x04] = "Throw",
    [0x06] = "Be Thrown",
    [0x08] = "Win Pose",
    [0x0A] = "Time Up Lose",
    [0x0C] = "Trigger Opponent Win-pose",
    [0x0E] = "Intro",
    [0x10] = "Cursed",
    [0x12] = "Time Up Win",
}
local function parse_status_1(base_addr)
    return STATUS_1_NAMES[memory.readbyte(base_addr + MemoryMap.Player.BLOCKING_OR_HIT_FLAG)]
end

local STATUS_2_NAMES = {
    [0x00] = "Normal",
    [0x02] = "Stand/Crouch Transition",
    [0x04] = "Walk",
    [0x06] = "Jump",
    [0x08] = "Intro Animation",
    [0x0A] = "Ground Normal Attack",
    [0x0C] = "Proximity Block",
    [0x0E] = "Special Attack",
    [0x10] = "ES Attack",
    [0x12] = "EX Attack",
    [0x14] = "Dashing",
    [0x16] = "DarkForce Activate",
    [0x18] = "Dark Force w/ Flight Activate",
    [0x1A] = "Dark Force Deactivate",
    [0x1C] = "Dark Force w/ Sting Ray",
    [0x1E] = "Vic Dark Force Grab - Whiff",
    [0x20] = "Vic Dark Force Grab - Animation 1",
    [0x22] = "Vic Dark Force Grab - Animation 2",
    [0x24] = "Vic Dark Force Grab - Animation 3",
    [0x26] = "Vic Dark Force Grab - Animation 4",
    [0x28] = "Grapple Mash Startup - No Throw-Tech",
    [0x2A] = "Grapple Mash",
    [0x2C] = "Grapple Mash Recovery",
}
local function parse_status_2(base_addr)
    return STATUS_2_NAMES[memory.readbyte(base_addr + MemoryMap.Player.ACTION_SUB_STATE)]
end

local CHARACTER_NAMES = {
    [0x00] = "Bulleta",
    [0x01] = "Demitri",
    [0x02] = "Gallon",
    [0x03] = "Victor",
    [0x04] = "Zabel",
    [0x05] = "Morrigan",
    [0x06] = "Anakaris",
    [0x07] = "Felicia",
    [0x08] = "Bishamon",
    [0x09] = "Aulbath",
    [0x0A] = "Sasquatch",
    [0x0B] = "Random Select",
    [0x0C] = "Q-Bee",
    [0x0D] = "Lei-Lei",
    [0x0E] = "Lilith",
    [0x0F] = "Jedah",
    [0x12] = "Dark Gallon",
    [0x18] = "Oboro",
}
local function get_character(base_addr)
    return CHARACTER_NAMES[memory.readbyte(base_addr + MemoryMap.Player.CHAR_ID)]
end

return {
	STATUS_1_NAMES = STATUS_1_NAMES,
	STATUS_2_NAMES = STATUS_2_NAMES,
	CHARACTER_NAMES = CHARACTER_NAMES,
	parse_status_1 = parse_status_1,
	parse_status_2 = parse_status_2,
	get_character = get_character,
}
