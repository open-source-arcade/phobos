local stageData = require "./scripts/stage-data"
local MemoryMap = require './scripts/memory-map'
local HotkeyEvents = require './scripts/hotkey-events'

-- might be appropriate to move functionality related to char select to a
-- dedicated char select module someday

-- local STAGE_WRITE_FUNC_ADDR        = 0xAEFA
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

local function resolve_char_id_to_stage_value(char_id)
	if     char_id == CHAR_IDS["Bulleta"]   then return stageData["STAGE_VALUES"].WarAgony
	elseif char_id == CHAR_IDS["Demitri"]   then return stageData["STAGE_VALUES"].FeastOfTheDamned
	elseif char_id == CHAR_IDS["Gallon"]    then return stageData["STAGE_VALUES"].ConcreteCave
	elseif char_id == CHAR_IDS["Victor"]    then return stageData["STAGE_VALUES"].ForeverTorment
	elseif char_id == CHAR_IDS["Zabel"]     then return stageData["STAGE_VALUES"].IronHorseIronTerror
	elseif char_id == CHAR_IDS["Morrigan"] 	then return stageData["STAGE_VALUES"].DesertedChateau
	elseif char_id == CHAR_IDS["Anakaris"] 	then return stageData["STAGE_VALUES"].RedThirst
	elseif char_id == CHAR_IDS["Felicia"]   then return stageData["STAGE_VALUES"].TowerOfArrogance
	elseif char_id == CHAR_IDS["Bishamon"]  then return stageData["STAGE_VALUES"].Abaraya
	elseif char_id == CHAR_IDS["Aulbath"]   then return stageData["STAGE_VALUES"].GreenScream
	elseif char_id == CHAR_IDS["Sasquatch"]	then return stageData["STAGE_VALUES"].ForeverTorment
	elseif char_id == CHAR_IDS["QBee"]      then return stageData["STAGE_VALUES"].VanityParadise
	elseif char_id == CHAR_IDS["LeiLei"]    then return stageData["STAGE_VALUES"].VanityParadise
	elseif char_id == CHAR_IDS["Lilith"]    then return stageData["STAGE_VALUES"].DesertedChateau
	elseif char_id == CHAR_IDS["Jedah"]     then return stageData["STAGE_VALUES"].FetusOfGod
	else                                         return nil
	end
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
}
return stageSelectModule