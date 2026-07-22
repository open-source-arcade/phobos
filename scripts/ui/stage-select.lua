local stageData = require "./scripts/ui/stage-data"
local MemoryMap = require './scripts/state/memory-map'
local HotkeyEvents = require './scripts/core/hotkey-events'

-- might be appropriate to move functionality related to char select to a
-- dedicated char select module someday

local STAGE_WRITE_FUNC_MEMCPY_ADDR = 0xAEC4
local P1_CHAR_SEL_CURS_ADDR        = MemoryMap.addr(1, MemoryMap.Player.CHAR_SEL_CURSOR)

local CHAR_IDS = {
	Bulleta   = 0x00,
	Demitri   = 0x01,
	Gallon    = 0x02,
	Victor    = 0x03,
	Zabel     = 0x04,
	Morrigan  = 0x05,
	Anakaris  = 0x06,
	Felicia   = 0x07,
	Bishamon  = 0x08,
	Aulbath   = 0x09,
	Sasquatch = 0x0A,
	QBee      = 0x0C,
	LeiLei    = 0x0D,
	Lilith    = 0x0E,
	Jedah     = 0x0F
}

local CHAR_ID_TO_STAGE = {
	[CHAR_IDS.Bulleta]   = stageData.STAGE_VALUES.WarAgony,
	[CHAR_IDS.Demitri]   = stageData.STAGE_VALUES.FeastOfTheDamned,
	[CHAR_IDS.Gallon]    = stageData.STAGE_VALUES.ConcreteCave,
	[CHAR_IDS.Victor]    = stageData.STAGE_VALUES.ForeverTorment,
	[CHAR_IDS.Zabel]     = stageData.STAGE_VALUES.IronHorseIronTerror,
	[CHAR_IDS.Morrigan]  = stageData.STAGE_VALUES.DesertedChateau,
	[CHAR_IDS.Anakaris]  = stageData.STAGE_VALUES.RedThirst,
	[CHAR_IDS.Felicia]   = stageData.STAGE_VALUES.TowerOfArrogance,
	[CHAR_IDS.Bishamon]  = stageData.STAGE_VALUES.Abaraya,
	[CHAR_IDS.Aulbath]   = stageData.STAGE_VALUES.GreenScream,
	[CHAR_IDS.Sasquatch] = stageData.STAGE_VALUES.ForeverTorment,
	[CHAR_IDS.QBee]      = stageData.STAGE_VALUES.VanityParadise,
	[CHAR_IDS.LeiLei]    = stageData.STAGE_VALUES.VanityParadise,
	[CHAR_IDS.Lilith]    = stageData.STAGE_VALUES.DesertedChateau,
	[CHAR_IDS.Jedah]     = stageData.STAGE_VALUES.FetusOfGod,
}

local function resolve_char_id_to_stage_value(char_id)
	return CHAR_ID_TO_STAGE[char_id]
end

local function registerStart()
	memory.registerexec(STAGE_WRITE_FUNC_MEMCPY_ADDR, function()
		if globals.state.desired_stage ~= nil then
			memory.setregister("m68000.d0", globals.state.desired_stage)
		end
	end)

	-- Only acts pre-match (char select) -- same gating the old
	-- registerAfter-based polling had, just moved into the callback
	-- since the subscription itself is set up once here instead.
	HotkeyEvents.watchJoypadKey("P1 Coin"):subscribe(function(delta)
		if
			globals.state.game_state and not globals.state.game_state.match_begun and
			delta.current == nil and
			delta.previous == false
		then
			globals.state.desired_stage = resolve_char_id_to_stage_value(memory.readbyte(P1_CHAR_SEL_CURS_ADDR))
		end
	end)
end

local stageSelectModule = {
	["registerStart"] = registerStart,
	["resolve_char_id_to_stage_value"] = resolve_char_id_to_stage_value,
}
return stageSelectModule