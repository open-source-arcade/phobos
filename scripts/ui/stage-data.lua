local MemoryMap = require './scripts/state/memory-map'

local CURRENT_STAGE_ADDR = MemoryMap.SYSTEM_BASE + MemoryMap.Match.CURRENT_STAGE

local STAGE_VALUES = {
	FeastOfTheDamned    = 0x00,
	ConcreteCave        = 0x02,
	TowerOfArrogance    = 0x04,
	RedThirst           = 0x06,
	DesertedChateau     = 0x08,
	Abaraya             = 0x0A,
	VanityParadise      = 0x0C,
	WarAgony            = 0x0E,
	ForeverTorment      = 0x10,
	GreenScream         = 0x12,
	IronHorseIronTerror = 0x14,
	FetusOfGod          = 0x16
}

local STAGE_NAMES = {
	[STAGE_VALUES.FeastOfTheDamned]    = "Feast of the Damned",
	[STAGE_VALUES.ConcreteCave]        = "Concrete Cave",
	[STAGE_VALUES.TowerOfArrogance]    = "Tower of Arrogance",
	[STAGE_VALUES.RedThirst]           = "Red Thirst",
	[STAGE_VALUES.DesertedChateau]     = "Deserted Chateau",
	[STAGE_VALUES.Abaraya]             = "Abaraya",
	[STAGE_VALUES.VanityParadise]      = "Vanity Paradise",
	[STAGE_VALUES.WarAgony]            = "War Agony",
	[STAGE_VALUES.ForeverTorment]      = "Forever Torment",
	[STAGE_VALUES.GreenScream]         = "Green Scream",
	[STAGE_VALUES.IronHorseIronTerror] = "Iron Horse Iron Terror",
	[STAGE_VALUES.FetusOfGod]          = "Fetus of God",
}

local function get_stage_name(stage_value)
	return STAGE_NAMES[stage_value] or "Feast of the Damned"
end

local function get_current_stage()
	return get_stage_name(memory.readbyte(CURRENT_STAGE_ADDR))
end

local stagesModule = {
	["get_stage_name"] = get_stage_name,
	["get_current_stage"] = get_current_stage,
	["CURRENT_STAGE_ADDR"] = CURRENT_STAGE_ADDR,
	["STAGE_VALUES"] = STAGE_VALUES,
}
return stagesModule