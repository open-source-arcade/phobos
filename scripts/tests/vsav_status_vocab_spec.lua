--[[
  Guards scripts/state/vsav-status-vocab.lua (extracted verbatim from
  dummyState.lua -- see scripts/ARCHITECTURE.md, extraction step 2).
]]

local H = require("harness")
local eq = H.assert.eq

local StatusVocab = require("./scripts/state/vsav-status-vocab")
local MemoryMap = require("./scripts/state/memory-map")

local mem_bytes
local function install_stub()
	mem_bytes = {}
	memory = {
		readbyte = function(addr) return mem_bytes[addr] or 0 end,
	}
end

H.test("parse_status_1: maps a known BLOCKING_OR_HIT_FLAG byte to its name", function()
	install_stub()
	mem_bytes[MemoryMap.P1_BASE + MemoryMap.Player.BLOCKING_OR_HIT_FLAG] = 0x02
	eq(StatusVocab.parse_status_1(MemoryMap.P1_BASE), "Hurt or Block")
end)

H.test("parse_status_2: maps a known ACTION_SUB_STATE byte to its name", function()
	install_stub()
	mem_bytes[MemoryMap.P2_BASE + MemoryMap.Player.ACTION_SUB_STATE] = 0x0C
	eq(StatusVocab.parse_status_2(MemoryMap.P2_BASE), "Proximity Block")
end)

H.test("get_character: char_id 0x0B resolves to 'Random Select', agreeing with game_memory.lua's copy (not charMoves.lua's 'Zabel')", function()
	install_stub()
	mem_bytes[MemoryMap.P1_BASE + MemoryMap.Player.CHAR_ID] = 0x0B
	eq(StatusVocab.get_character(MemoryMap.P1_BASE), "Random Select")
end)

H.test("get_character: maps every known char_id the same as the other two copies' shared entries", function()
	install_stub()
	for id, name in pairs(StatusVocab.CHARACTER_NAMES) do
		mem_bytes[MemoryMap.P1_BASE + MemoryMap.Player.CHAR_ID] = id
		eq(StatusVocab.get_character(MemoryMap.P1_BASE), name)
	end
end)

H.test("parse_status_1/parse_status_2: unknown bytes return nil, not a placeholder", function()
	install_stub()
	mem_bytes[MemoryMap.P1_BASE + MemoryMap.Player.BLOCKING_OR_HIT_FLAG] = 0xFF
	mem_bytes[MemoryMap.P1_BASE + MemoryMap.Player.ACTION_SUB_STATE] = 0xFF
	eq(StatusVocab.parse_status_1(MemoryMap.P1_BASE), nil)
	eq(StatusVocab.parse_status_2(MemoryMap.P1_BASE), nil)
end)
