-- VSAV-specific memory pokes/lookups -- unlike the rest of utilities/,
-- these know about MemoryMap and game state; not generic utilities, but
-- kept in this folder rather than moved to trainers/ (a separate,
-- bigger decision than splitting this file by type).

local MemoryMap = require 'scripts.state.memory-map'

local function disable_taunts()
		-- Set remaining taunts to 0 for better start button behavior
		memory.writebyte(MemoryMap.addr(1, MemoryMap.Player.TAUNTS_REMAINING), 0)
		memory.writebyte(MemoryMap.addr(2, MemoryMap.Player.TAUNTS_REMAINING), 0)
end

-- Third independently-duplicated copy of this char_id->name mapping
-- (dummyState.lua, charMoves.lua also have their own). char_id 0x0B here
-- agrees with dummyState.lua's ("Random Select"), NOT charMoves.lua's
-- ("Zabel") -- see project memory: a genuine VSAV quirk (Zabel occupies
-- two char_id slots), not a bug. Each duplicate's mapping preserved as-is.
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
    disable_taunts = disable_taunts,
    get_character = get_character,
    -- The id->name table itself, exported so callers can resolve names to
    -- ids without hand-writing a second copy (a hand-written duplicate once
    -- shipped with Demitri and Morrigan inverted).
    character_names = CHARACTER_NAMES,
}
