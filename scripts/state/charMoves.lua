local MemoryMap = require 'scripts.state.memory-map'

-- NOTE: char_id 0x0B here returns "Zabel", while dummyState.lua's/
-- utilities.lua's own get_character map 0x0B to "Random Select" -- per
-- the user, this is a genuine VSAV coding quirk (Zabel occupies two
-- char_id slots), not a bug. Each duplicated function's existing mapping
-- is preserved exactly as-is regardless.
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
    [0x0B] = "Zabel",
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

-- Each character's movelist was a `local function get_moves_X() return
-- {...} end` immediately invoked once below -- since none took
-- parameters or had real logic, they're plain data, so the split just
-- moved each literal to scripts/state/char-moves/<name>.lua (comments
-- and all) and requires it directly here.
local moves_lookup = {
    ["Morrigan"]  = require 'scripts.state.char-moves.morrigan',   -- https://twitter.com/VMP_KyleW/status/1062578209777082368
    ["Bulleta"]   = require 'scripts.state.char-moves.bulleta',	-- https://twitter.com/VMP_KyleW/status/1062246488745500672
    ["Demitri"]   = require 'scripts.state.char-moves.demitri',	-- https://twitter.com/VMP_KyleW/status/1062247999198261248
    ["Gallon"]    = require 'scripts.state.char-moves.gallon',	    -- https://twitter.com/VMP_KyleW/status/1062251253487398912
    ["Victor"]    = require 'scripts.state.char-moves.victor',	    -- https://twitter.com/VMP_KyleW/status/1062255444066881536
    ["Zabel"]     = require 'scripts.state.char-moves.zabel',      -- https://twitter.com/VMP_KyleW/status/1062575688199229440
    ["Anakaris"]  = require 'scripts.state.char-moves.anakaris',	-- https://twitter.com/VMP_KyleW/status/1062584507331559424
    ["Felicia"]   = require 'scripts.state.char-moves.felicia',	-- https://twitter.com/VMP_KyleW/status/1062587739080613889
    ["Bishamon"]  = require 'scripts.state.char-moves.bishamon', 	-- https://twitter.com/VMP_KyleW/status/1062592100498198529
    ["Aulbath"]   = require 'scripts.state.char-moves.aulbath',	-- https://twitter.com/VMP_KyleW/status/1062595023688986625
    ["Sasquatch"] = require 'scripts.state.char-moves.sasquatch', 	-- https://twitter.com/VMP_KyleW/status/1062975241603866624
    ["Q-Bee"]     = require 'scripts.state.char-moves.qbee',	    -- https://twitter.com/VMP_KyleW/status/1062980478993485825
    ["Lei-Lei"]   = require 'scripts.state.char-moves.leilei',     -- https://twitter.com/VMP_KyleW/status/1062983116220813312
    ["Lilith"]    = require 'scripts.state.char-moves.lilith',     -- https://twitter.com/VMP_KyleW/status/1062986908777689088
    ["Jedah"]     = require 'scripts.state.char-moves.jedah',      -- https://twitter.com/VMP_KyleW/status/1063252518686253056
-- ["Oboro"]     = require 'scripts.state.char-moves.morrigan'	    -- https://twitter.com/VMP_KyleW/status/1063641654622441474
-- ["Hyper Zabel"] = require 'scripts.state.char-moves.morrigan'   -- https://twitter.com/VMP_KyleW/status/1062978029595455489
    ["Dark Gallon"] 	= require 'scripts.state.char-moves.gallon'  -- https://twitter.com/VMP_KyleW/status/1062251253487398912
}
local function get_player_moves(base_addr)
    local char_name = get_character(base_addr)
    return moves_lookup[char_name]
end

local function get_reversal_moves(all_moves)
    local reversals = {}

    for k, v in pairs(all_moves) do
        if v["isReversalMove"] == true then
            table.insert(reversals, v)
        end
    end

    return reversals
end
local function get_reversal_moves_names( reversal_moves )
    local names = {}

    for k, v in pairs(reversal_moves) do
        table.insert(names, v["name"])
    end
    return names
end

	
						
-- Character    Standing    Crouching    Overlap    Total Overlap length
local bishamon_unblockable_distance_data = {

    ["Anakaris"] = {  
        charName = "AN",
        standingDist  = { startDist = 74, endDist = 87 },
        crouchingDist = { startDist = 74, endDist = 86 },
        overlapRange  = { startDist = 74, endDist = 86 }, 
        length = 12
    },
    ["Aulbath"] = {
        charName = "AU",
        standingDist  = { startDist = 74, endDist = 88 },
        crouchingDist = { startDist = 74, endDist = 90 },
        overlapRange  = { startDist = 74, endDist = 88 }, 
        length = 14
    },
    ["Bishamon"] = {
        charName = "BI",
        standingDist = { startDist = 73, endDist = 92},
        crouchingDist  = { startDist = 73 , endDist = 92 },
        overlapRange = {startDist = 73, endDist = 92 }, 
        length =  9
    }, 
    ["Bulleta"] = { 
        charName = "BU",
        standingDist = { startDist = 85, endDist = 91},
        crouchingDist  = { startDist = 85 , endDist = 92 },
        overlapRange = {startDist = 85, endDist = 91 }, 
        length =  6
    }, 
    ["Demitri"] = { 
        charName = "DE",
        standingDist = { startDist = 85, endDist = 93},
        crouchingDist  = { startDist = 85 , endDist = 94 },
        overlapRange = {startDist = 85, endDist = 93 }, 
        length =  8
    }, 
    ["Felicia"] = { 
        charName = "FE",
        standingDist = { startDist = 77, endDist = 92},
        crouchingDist  = { startDist = 77 , endDist = 86 },
        overlapRange = {startDist = 77, endDist = 86 }, 
        length =  9
    }, 
    ["Jedah"] = { 
        charName = "JE",
        standingDist  = { startDist = 75, endDist = 88 },
        crouchingDist = { startDist = 75, endDist = 85 },
        overlapRange  = { startDist = 75, endDist = 85 }, 
        length = 10
    },
    ["Lei-Lei"] = {  
        charName = "LE",
        standingDist  = { startDist = 79, endDist = 91 },
        crouchingDist = { startDist = 79, endDist = 91},
        overlapRange  = { startDist = 79, endDist = 91 }, 
        length = 12
    },
    ["Sasquatch"] = {
        charName = "SA",
        standingDist  = { startDist = 69, endDist = 90 },
        crouchingDist = { startDist = 69, endDist = 82 },
        overlapRange  = { startDist = 69, endDist = 82 }, 
        length = 13
    },
    ["Victor"] = {  
        charName = "VI",
        standingDist  = { startDist = 74, endDist = 85 },
        crouchingDist = { startDist = 74, endDist = 95 },
        overlapRange  = { startDist = 74, endDist = 85 },
        length =  9
    }, 
    ["Zabel"] = { 
        charName = "ZA",
        standingDist  = { startDist = 77, endDist = 94 },
        crouchingDist = { startDist = 77, endDist = 100},
        overlapRange  = { startDist = 77, endDist = 94 },
        length = 17
    },
    ["Gallon"] = {  
        charName = "GA",
        standingDist  = { startDist = nil, endDist = nil },
        crouchingDist = { startDist = 77,  endDist = 98  },
        overlapRange  = { startDist = nil, endDist = nil },
        notes = "Crouch under: Frames are for BRICKS",
        length = 17
    },
    ["Morrigan"] = {  
        charName = "MO",
        standingDist  = { startDist = nil,  endDist = nil },
        crouchingDist = { startDist = nil,  endDist = nil  },
        overlapRange  = { startDist = nil,  endDist = nil   },
        notes = "MO crouches under Karame Dama UBK.",
        length = 17
    },
    ["Lilith"] =  {
        charName = "LI",
        standingDist  = { startDist = nil, endDist = nil },
        crouchingDist = { startDist = nil, endDist = nil},
        overlapRange  = { startDist = nil, endDist = nil },
        notes = "LI crouches under Karame Dama UBK.",
        length = 17
    },
    ["Q-Bee"] = {  
        charName = "QB",
        standingDist  = { startDist = 85,  endDist = 109 },
        crouchingDist = { startDist = 85,  endDist = 91  },
        overlapRange  = { startDist = nil, endDist = nil }, 
        notes = "Crouch pixels are for BRICKS, Standing pixels for Karame: when she recovers she has around ~3 frames going from standing > crouching that she is vulnerable to Karame UB",
        length = 17
    },
}

local function get_bishamon_ubk_ranges_by_char(base_addr)
    local char_name = get_character(base_addr)
    return bishamon_unblockable_distance_data[char_name]
end

local function get_moves_obj()
    local p1_all_moves = get_player_moves(MemoryMap.P1_BASE)
    local p2_all_moves = get_player_moves(MemoryMap.P2_BASE)

    local p1_reversal_moves = get_reversal_moves(p1_all_moves)
    local p2_reversal_moves = get_reversal_moves(p2_all_moves)

    local p1_reversal_moves_names = get_reversal_moves_names(p1_reversal_moves)
    local p2_reversal_moves_names = get_reversal_moves_names(p2_reversal_moves)

    return {
        P1 = {
            all             = p1_all_moves,
            reversals       = p1_reversal_moves,
            reversal_names  = p1_reversal_moves_names,
        },
        P2 = {
            all             = p2_all_moves,
            reversals       = p2_reversal_moves,
            reversal_names  = p2_reversal_moves_names,

        },
    }
end
local charMovesModule = {
    ["get_player_movelists"] = function()
        return get_moves_obj()
    end,
    ["get_bishamon_ubk_ranges_by_char"] = function()
        return get_bishamon_ubk_ranges_by_char
    end,
    ["registerBefore"] = function(run_dummy_input, macroLua_funcs)
        return get_moves_obj()
    end,
    -- Exposes get_player_moves() so a caller who already has a base address
    -- (P1_BASE or P2_BASE) can pick the RIGHT character's move table live,
    -- instead of hardcoding one character's require(). nil for a CHAR_ID
    -- with no move table (Oboro -- see moves_lookup's commented-out rows);
    -- callers already treat "or {}" as the correct empty case.
    ["moves_for"] = function(base_addr)
        return get_player_moves(base_addr)
    end,
}
return charMovesModule
