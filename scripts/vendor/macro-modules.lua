--[[
This file is intended to be run by macro.lua.

Originally a general multi-emulator keymap table (FCEU/snes9x/vba/gens/
pcejin/pcsx for `single`, dozens of FBA/MAME arcade ROM sets for
`arcade`) -- trimmed to VSAV-on-FBNeo only, since that's the only
target this project ever runs against. `single` stays an empty table
(not removed) so macro.lua's findmodule() -- which iterates it looking
for a matching emulator, and is only ever a fallback path FBNeo never
takes anyway -- still has something valid to iterate over zero times,
without needing a matching change to macro.lua itself.

VSAV's keymap below was originally one shared entry covering `games =
{"sf2", "sfa", ..., "vsav", "vhunt2", "vsav2", ...}` (the whole family of
Capcom fighters using this same 6-button Weak/Medium/Strong Punch/Kick
layout) -- trimmed to just `{"vsav"}`, since vhunt2/vsav2 aren't
actually supported by this trainer's VSAV-specific memory addresses
even though they'd nominally match the same keymap.
]]

local single = {}

local arcade = {
	{
		games = {"vsav"},
		players = 2,
		keymap = {
			{"U", "P# Up"},
			{"D", "P# Down"},
			{"L", "P# Left"},
			{"R", "P# Right"},
			{"1", "P# Weak Punch",   "P# Button 1"},
			{"2", "P# Medium Punch", "P# Button 2"},
			{"3", "P# Strong Punch", "P# Button 3"},
			{"4", "P# Weak Kick",    "P# Button 4"},
			{"5", "P# Medium Kick",  "P# Button 5"},
			{"6", "P# Strong Kick",  "P# Button 6"},
			{"S", "P# Start",        "# Player Start"},
			{"C", "P# Coin",         "Coin #"},
			{"@", "Diagnostic",      "Service Mode"},
			{"~", "Reset"},
		},
	},
}

return { single = single, arcade = arcade }
