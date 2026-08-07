--[[
  VSAV's MOTION RECOGNISERS, decoded from ROM.
  DO NOT HAND-EDIT -- regenerate with:

      python3 tools/input_checks_from_rom.py --write
      python3 tools/input_checks_from_rom.py --check    # audits this file

  50 recognisers: 48 in the contiguous run 0x029DC2..0x029F49, plus
  two self-contained routines at 0x02A5F0 and 0x02A606. 50 carry a Ghidra
  label; the two unlabelled ones sit inside the run, in the same shape as the
  pair beside them.

  WHAT A RECOGNISER IS. Almost every one is a two-instruction stub: point A3
  at a motion PATTERN, branch to a shared ENGINE. Eight engines carry the set.
  The per-character SPECIAL-ATTEMPT BLOCK (tools/attempt_tables_from_rom.py,
  docs/per-character-tables.md) is what calls them, one `jsr` per move, and
  the branch after the `jsr` is the move.

  *** HOOKING ONE DOES NOT TELL YOU WHAT MATCHED. *** [ROM] The block is
  straight-line code that calls every entry in turn until one branches away,
  so on an actionable tick most recognisers run and the last one to fire is
  poll order, not a verdict. The MATCH is the branch being taken, and its
  target is the move's handler -- which the game already publishes as the move
  id it writes to player+0x106 (MemoryMap.Player.INCOMING_MOVE_VALUE).

  So the useful direction is MOVE_MOTION below: read +0x106, get the motion
  the ROM matched to produce that move. No hook, no poll order, no guessing.

  4 recognisers have NO caller anywhere in the 4MB image and are listed with
  `callers = 0`. Arming one and waiting looks exactly like arming a live one
  that never fired, which is why the count is carried rather than dropped.

  The recognisers are GLOBAL, not per-character. [ROM] Verified by absence:
  zero occurrences of the CHAR_ID displacement (0x0382) anywhere in
  0x029DC2..0x02A610, which spans every stub and all eight engines. Everything
  per-character lives in Special_Attempt_Handlers (0x0BD57A) instead -- which
  entries a character has, and which handler each reaches.
]]

local InputChecks = {}

-- The engine each stub branches to. A shared engine means a shared
-- pattern FORMAT, which is why these are worth carrying.
InputChecks.ENGINES = {
  [0x029F4A] = "CheckArcInput",
  [0x02A030] = "Check2SpecialInput",
  [0x02A0C8] = "CheckCommandEXInput",
  [0x02A128] = "Check41236StartInput",
  [0x02A1B4] = "Check360720Input",
  [0x02A2EA] = "Check4628Input",
  [0x02A42E] = "CheckMashInput",
  [0x02A4C8] = "Check6644Input",
}

--[[ Every recogniser, in address order.

    addr        where the routine starts -- the `jsr` target in a block
    motion      the Ghidra label's motion token, verbatim, or nil
    display     the same motion as a player reads it (see the tool's DISPLAY)
    label       the Ghidra label, or nil for the two unlabelled ones
    engine      the shared routine it branches to, or nil if self-contained
    pattern     the motion pattern table it points A3 at, or nil
    tracker     player-struct offset of its progress slot, for the inline form
    mask        the direction bit that form tests (bit 0 back, 1 forward,
                2 down, 3 up -- memory-map.lua's INPUT_HELD layout)
    callers     how many `jsr` sites in the whole image reach it
    entries     how many of those are special-attempt block entries
]]
InputChecks.RECOGNISERS = {
  { addr = 0x029DC2, motion = "P-Vic-DF", display = "P-Vic-DF", label = "INPUT_P-Vic-DF_Check", engine = 0x029F4A, pattern = 0x02A610, tracker = nil, mask = nil, callers = 2, entries = 0 },
  { addr = 0x029DCA, motion = "236+P", display = "236+P", label = "INPUT_236+P_Check", engine = 0x029F4A, pattern = 0x02A616, tracker = nil, mask = nil, callers = 14, entries = 14 },
  { addr = 0x029DD2, motion = "236+K", display = "236+K", label = "INPUT_236+K_Check", engine = 0x029F4A, pattern = 0x02A61E, tracker = nil, mask = nil, callers = 2, entries = 2 },
  { addr = 0x029DDA, motion = "214+P", display = "214+P", label = "INPUT_214+P_Check", engine = 0x029F4A, pattern = 0x02A626, tracker = nil, mask = nil, callers = 5, entries = 5 },
  { addr = 0x029DE2, motion = "214+K", display = "214+K", label = "INPUT_214+K_Check", engine = 0x029F4A, pattern = 0x02A62E, tracker = nil, mask = nil, callers = 5, entries = 5 },
  { addr = 0x029DEA, motion = "623+P", display = "623+P", label = "INPUT_623+P_Check", engine = 0x029F4A, pattern = 0x02A636, tracker = nil, mask = nil, callers = 15, entries = 15 },
  { addr = 0x029DF2, motion = "623+K", display = "623+K", label = "INPUT_623+K_Check", engine = 0x029F4A, pattern = 0x02A63E, tracker = nil, mask = nil, callers = 11, entries = 11 },
  { addr = 0x029DFA, motion = "263+PP", display = "263+PP", label = "INPUT_263+PP_Check", engine = 0x029F4A, pattern = 0x02A646, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E02, motion = "263+KK", display = "263+KK", label = "INPUT_263+KK_Check", engine = 0x029F4A, pattern = 0x02A64E, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E0A, motion = "632+P", display = "632+P", label = "INPUT_632+P_Check", engine = 0x029F4A, pattern = 0x02A656, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E12, motion = "632+K", display = "632+K", label = "INPUT_632+K_Check", engine = 0x029F4A, pattern = 0x02A65E, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E1A, motion = "2369+P", display = "2369+P", label = "INPUT_2369+P_Check", engine = 0x029F4A, pattern = 0x02A666, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E22, motion = "4123+P", display = "4123+P", label = "INPUT_4123+P_Check", engine = 0x029F4A, pattern = 0x02A670, tracker = nil, mask = nil, callers = 8, entries = 8 },
  { addr = 0x029E2A, motion = "4123+K", display = "4123+K", label = "INPUT_4123+K_Check", engine = 0x029F4A, pattern = 0x02A67A, tracker = nil, mask = nil, callers = 12, entries = 12 },
  { addr = 0x029E32, motion = "6324+P", display = "6324+P", label = "INPUT_6324+P_Check", engine = 0x029F4A, pattern = 0x02A684, tracker = nil, mask = nil, callers = 10, entries = 10 },
  { addr = 0x029E3A, motion = "6324+K", display = "6324+K", label = "INPUT_6324+K_Check", engine = 0x029F4A, pattern = 0x02A68E, tracker = nil, mask = nil, callers = 7, entries = 7 },
  { addr = 0x029E42, motion = "63214+K", display = "63214+K", label = "INPUT_63214+K_Check", engine = 0x029F4A, pattern = 0x02A698, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E4A, motion = "28", display = "28", label = "INPUT_28_Check", engine = 0x02A030, pattern = 0x02A6A4, tracker = nil, mask = nil, callers = 2, entries = 2 },
  { addr = 0x029E52, motion = "22+P", display = "22+P", label = "INPUT_22+P_Check", engine = 0x02A030, pattern = 0x02A6A8, tracker = nil, mask = nil, callers = 6, entries = 6 },
  { addr = 0x029E5A, motion = "22+KK", display = "22+KK", label = "INPUT_22+KK_Check", engine = 0x02A030, pattern = 0x02A6AE, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E62, motion = "22+P/K", display = "22+P/K", label = "INPUT_22+P/K_Check", engine = 0x02A030, pattern = 0x02A6B4, tracker = nil, mask = nil, callers = 2, entries = 1 },
  { addr = 0x029E6A, motion = "LP-MP-Towards-MK-MK", display = "LP MP 6 MK MK", label = "INPUT_LP-MP-Towards-MK-MK_Check", engine = 0x02A0C8, pattern = 0x02A6BA, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E72, motion = "LP-MP-Towards-LK-MK", display = "LP MP 6 LK MK", label = "INPUT_LP-MP-Towards-LK-MK_Check", engine = 0x02A0C8, pattern = 0x02A6C4, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E7A, motion = "LP-LP-Towards-LK-HP", display = "LP LP 6 LK HP", label = "INPUT_LP-LP-Towards-LK-HP_Check", engine = 0x02A0C8, pattern = 0x02A6CE, tracker = nil, mask = nil, callers = 3, entries = 2 },
  { addr = 0x029E82, motion = "MP-LP-Away-LK-MK", display = "MP LP 4 LK MK", label = "INPUT_MP-LP-Away-LK-MK_Check", engine = 0x02A0C8, pattern = 0x02A6D8, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E8A, motion = "Towards-HP-MP-LP-Towards", display = "6 HP MP LP 6", label = "INPUT_Towards-HP-MP-LP-Towards_Check", engine = 0x02A0C8, pattern = 0x02A6E2, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E92, motion = "MK-LP-2-LK-MP", display = "MK LP 2 LK MP", label = "INPUT_MK-LP-2-LK-MP-Check", engine = 0x02A0C8, pattern = 0x02A6EC, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029E9A, motion = "HK-MP-2-MK-HP", display = "HK MP 2 MK HP", label = "INPUT_HK-MP-2-MK-HP_Check", engine = 0x02A0C8, pattern = 0x02A6F6, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029EA2, motion = "HK-MP-LK-2-LP-MK-HP", display = "HK MP LK 2 LP MK HP", label = "INPUT_HK-MP-LK-2-LP-MK-HP_Check", engine = 0x02A0C8, pattern = 0x02A70A, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029EAA, motion = "HK-LP-2-LK-HP", display = "HK LP 2 LK HP", label = "INPUT_HK-LP-2-LK-HP_Check", engine = 0x02A0C8, pattern = 0x02A700, tracker = nil, mask = nil, callers = 0, entries = 0 },
  { addr = 0x029EB2, motion = "LK-HK-MP-MP-Up", display = "LK HK MP MP 8", label = "INPUT_LK-HK-MP-MP-Up_Check", engine = 0x02A0C8, pattern = 0x02A718, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029EBA, motion = "41236+Start", display = "41236+Start", label = "INPUT_41236+Start_Check", engine = 0x02A128, pattern = 0x02A722, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029EC2, motion = "360+P", display = "360+P", label = "INPUT_360+P_Check", engine = 0x02A1B4, pattern = 0x02A72C, tracker = nil, mask = nil, callers = 4, entries = 4 },
  { addr = 0x029ECA, motion = "360+K", display = "360+K", label = "INPUT_360+K_Check", engine = 0x02A1B4, pattern = 0x02A730, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029ED2, motion = "720+K", display = "720+K", label = "INPUT_720+K_Check", engine = 0x02A1B4, pattern = 0x02A734, tracker = nil, mask = nil, callers = 2, entries = 2 },
  { addr = 0x029EDA, motion = "Charge28+P", display = "[2]8+P", label = "INPUT_Charge28+P_Check", engine = 0x02A2EA, pattern = 0x02A738, tracker = nil, mask = nil, callers = 2, entries = 2 },
  { addr = 0x029EE2, motion = "Charge28+KK", display = "[2]8+KK", label = "INPUT_Charge28+KK_Check", engine = 0x02A2EA, pattern = 0x02A740, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029EEA, motion = "Charge46+P", display = "[4]6+P", label = "INPUT_Charge46+P_Check", engine = 0x02A2EA, pattern = 0x02A748, tracker = nil, mask = nil, callers = 5, entries = 5 },
  { addr = 0x029EF2, motion = "Charge46+K", display = "[4]6+K", label = "INPUT_Charge46+K_Check", engine = 0x02A2EA, pattern = 0x02A750, tracker = nil, mask = nil, callers = 4, entries = 4 },
  { addr = 0x029EFA, motion = "28+K", display = "28+K", label = "INPUT_28+K_Check", engine = 0x02A2EA, pattern = 0x02A758, tracker = nil, mask = nil, callers = 2, entries = 2 },
  { addr = 0x029F02, motion = "64+PP", display = "64+PP", label = "INPUT_64+PP_Check", engine = 0x02A2EA, pattern = 0x02A760, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029F0A, motion = "46+P", display = "46+P", label = "INPUT_46+P_Check", engine = 0x02A2EA, pattern = 0x02A768, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x029F12, motion = "66", display = "66", label = "INPUT_66_Check", engine = 0x02A4C8, pattern = nil, tracker = 0x1F0, mask = 0x2, callers = 1, entries = 0 },
  { addr = 0x029F1C, motion = "44", display = "44", label = "INPUT_44_Check", engine = 0x02A4C8, pattern = nil, tracker = 0x1F8, mask = 0x1, callers = 1, entries = 0 },
  { addr = 0x029F26, motion = "88", display = "88", label = "INPUT_88_Check", engine = 0x02A4C8, pattern = nil, tracker = 0x1F0, mask = 0x8, callers = 0, entries = 0 },
  { addr = 0x029F30, motion = "22", display = "22", label = "INPUT_22_Check", engine = 0x02A4C8, pattern = nil, tracker = 0x1F8, mask = 0x4, callers = 0, entries = 0 },
  { addr = 0x029F3A, motion = "P-x5", display = "P x5", label = "INPUT_P-x5_Check", engine = 0x02A42E, pattern = 0x02A770, tracker = nil, mask = nil, callers = 0, entries = 0 },
  { addr = 0x029F42, motion = "K-x5", display = "K x5", label = "INPUT_K-x5_Check", engine = 0x02A42E, pattern = 0x02A778, tracker = nil, mask = nil, callers = 1, entries = 1 },
  { addr = 0x02A5F0, motion = "2+KK", display = "KKK", label = "INPUT_2+KK_Check", engine = nil, pattern = nil, tracker = nil, mask = nil, callers = 3, entries = 3 },
  { addr = 0x02A606, motion = "Taunts", display = "Taunt", label = "INPUT_Taunts_Check", engine = nil, pattern = nil, tracker = nil, mask = nil, callers = 16, entries = 16 },
}

--[[ char_id -> move value (player+0x106) -> the motion that produces it.

  Joined at GENERATION time: the special-attempt block says motion -> handler,
  and scripts/state/char-moves/*.lua cites that handler address in each move's
  own `notes`. So this is the ROM's answer to "what did the game match to give
  me this move", keyed on the one thing a live consumer can read cheaply.

  char_id is the index into Special_Attempt_Handlers, i.e. the byte at
  player + MemoryMap.Player.CHAR_ID. Ids 0x10..0x1F duplicate 0x00..0x0F
  except 0x18, exactly as the dispatch table does -- carried, not collapsed,
  so a caller never has to know that rule.

  A move with no entry here is not an error: taunts, throws, normals and the
  moves whose char-moves notes cite no handler simply have no row.
]]
InputChecks.MOVE_MOTION = {
  [0x00] = {
    [0x00] = { motion = "Charge46+P", display = "[4]6+P", handler = 0x2E02A },  -- High Missile
    [0x02] = { motion = "Charge46+K", display = "[4]6+K", handler = 0x2E044 },  -- Low Missile
    [0x04] = { motion = "623+P", display = "623+P", handler = 0x2E07C },  -- Molotov Cocktail
    [0x06] = { motion = "214+P", display = "214+P", handler = 0x2E0A4 },  -- Basket
    [0x08] = { motion = "6324+K", display = "6324+K", handler = 0x2E0E8 },  -- Apple 4 You
    [0x0C] = { motion = "Charge28+P", display = "[2]8+P", handler = 0x2E05E },  -- Vert Missile
    [0x0E] = { motion = "4123+K", display = "4123+K", handler = 0x2E104 },  -- Beautiful Memory
    [0x10] = { motion = "6324+P", display = "6324+P", handler = 0x2E144 },  -- Sentimental Typhoon
    [0x12] = { motion = "623+K", display = "623+K", handler = 0x2E17C },  -- Guard Cancel
    [0x14] = { motion = "4123+P", display = "4123+P", handler = 0x2E128 },  -- Cool Hunting
    [0x16] = { motion = "2+KK", display = "KKK", handler = 0x2E0C0 },  -- Tell Me Why
    [0x18] = { motion = "Taunts", display = "Taunt", handler = 0x2E1A6 },  -- Taunt
  },
  [0x01] = {
    [0x00] = { motion = "236+P", display = "236+P", handler = 0x30026 },  -- Ground Chaos Flare
    [0x02] = { motion = "236+P", display = "236+P", handler = 0x30026 },  -- Air Chaos Flare
    [0x04] = { motion = "623+P", display = "623+P", handler = 0x2FFE2 },  -- Demon Cradle
    [0x08] = { motion = "360+P", display = "360+P", handler = 0x2FFB2 },  -- Negative Stolen
    [0x0C] = { motion = "214+K", display = "214+K", handler = 0x3008C },  -- Bat Spin
    [0x0E] = { motion = "263+KK", display = "263+KK", handler = 0x300A8 },  -- Demon Billion
    [0x10] = { motion = "263+PP", display = "263+PP", handler = 0x300C4 },  -- Midnight Bliss
    [0x12] = { motion = "Taunts", display = "Taunt", handler = 0x300E0 },  -- Taunt
    [0x14] = { motion = "LP-MP-Towards-MK-MK", display = "LP MP 6 MK MK", handler = 0x30106 },  -- Midnight Pleasure
  },
  [0x02] = {
    [0x00] = { motion = "28+K", display = "28+K", handler = 0x31DBC },  -- Climb Razor
    [0x02] = { motion = "214+P", display = "214+P", handler = 0x31DD6 },  -- Million Flicker
    [0x04] = { motion = "4123+K", display = "4123+K", handler = 0x31DF2 },  -- Dragon Cannon
    [0x08] = { motion = "236+P", display = "236+P", handler = 0x31E16 },  -- Horiz. Beast Cannon (qcf)
    [0x14] = { motion = "6324+K", display = "6324+K", handler = 0x31D84 },  -- Wild Circular
    [0x16] = { motion = "2+KK", display = "KKK", handler = 0x31EC2 },  -- Quick Move
    [0x18] = { motion = "Taunts", display = "Taunt", handler = 0x31EE6 },  -- Taunt
  },
  [0x03] = {
    [0x00] = { motion = "214+P", display = "214+P", handler = 0x344E8 },  -- Gyro Crush
    [0x02] = { motion = "623+K", display = "623+K", handler = 0x34502 },  -- Giga Burn 
    [0x0A] = { motion = "236+K", display = "236+K", handler = 0x34538 },  -- Mega Shock
    [0x0C] = { motion = "2+KK", display = "KKK", handler = 0x345C8 },  -- Minimum Step
    [0x0E] = { motion = "360+P", display = "360+P", handler = 0x34552 },  -- Mega Spike
    [0x10] = { motion = "Charge28+KK", display = "[2]8+KK", handler = 0x3456C },  -- Thunder Break
    [0x12] = { motion = "Charge46+P", display = "[4]6+P", handler = 0x34590 },  -- Mega Forehead
    [0x14] = { motion = "Charge28+P", display = "[2]8+P", handler = 0x345AC },  -- Mega Stake
    [0x16] = { motion = "Taunts", display = "Taunt", handler = 0x345EC },  -- Taunt
    [0x18] = { motion = "720+K", display = "720+K", handler = 0x34612 },  -- Gerdenheim 3
  },
  [0x04] = {
    [0x00] = { motion = "28+K", display = "28+K", handler = 0x36926 },  -- Skull Sting
    [0x02] = { motion = "214+K", display = "214+K", handler = 0x36960 },  -- Air Death Hurricane
    [0x04] = { motion = "6324+K", display = "6324+K", handler = 0x3699E },  -- Death Voltage
    [0x06] = { motion = "6324+P", display = "6324+P", handler = 0x369E0 },  -- Skull Punish
    [0x08] = { motion = "64+PP", display = "64+PP", handler = 0x36A18 },  -- Evil Scream
    [0x0A] = { motion = "623+P", display = "623+P", handler = 0x36A34 },  -- Hell Dunk
    [0x0C] = { motion = "4123+K", display = "4123+K", handler = 0x36A50 },  -- Hell Gate
    [0x10] = { motion = "623+K", display = "623+K", handler = 0x36A6E },  -- Guard Cancel
    [0x12] = { motion = "Taunts", display = "Taunt", handler = 0x36A94 },  -- Taunt
  },
  [0x05] = {
    [0x00] = { motion = "MP-LP-Away-LK-MK", display = "MP LP 4 LK MK", handler = 0x398B8 },  -- Finishing Shower
    [0x02] = { motion = "623+P", display = "623+P", handler = 0x398EE },  -- Shadow Blade
    [0x04] = { motion = "236+P", display = "236+P", handler = 0x39920 },  -- Soul Fist
    [0x06] = { motion = "236+P", display = "236+P", handler = 0x39944 },  -- Air Soul Fist
    [0x08] = { motion = "LP-LP-Towards-LK-HP", display = "LP LP 6 LK HP", handler = 0x3997E },  -- Darkness Illusion
    [0x0A] = { motion = "Towards-HP-MP-LP-Towards", display = "6 HP MP LP 6", handler = 0x399A4 },  -- Cryptic Needle
    [0x0C] = { motion = "63214+K", display = "63214+K", handler = 0x399D2 },  -- Valkyrie Turn
    [0x0E] = { motion = "6324+P", display = "6324+P", handler = 0x39A12 },  -- Vector Drain
    [0x12] = { motion = "Taunts", display = "Taunt", handler = 0x3984E },  -- Taunt
  },
  [0x06] = {
    [0x00] = { motion = "22+P/K", display = "22+P/K", handler = 0x3B910 },  -- Coffin
    [0x02] = { motion = "214+K", display = "214+K", handler = 0x3B95A },  -- Spell of Turn - IN
    [0x04] = { motion = "236+K", display = "236+K", handler = 0x3B978 },  -- Spell of Turn - OUT
    [0x06] = { motion = "236+P", display = "236+P", handler = 0x3B9A4 },  -- Curse
    [0x08] = { motion = "46+P", display = "46+P", handler = 0x3B9DC },  -- Cobra Blow
    [0x0A] = { motion = "236+P", display = "236+P", handler = 0x3BA00 },  -- Hands
    [0x0E] = { motion = "4123+K", display = "4123+K", handler = 0x3BA30 },  -- Pit to Underworld
    [0x10] = { motion = "MK-LP-2-LK-MP", display = "MK LP 2 LK MP", handler = 0x3BA60 },  -- Pharoah Magic
    [0x14] = { motion = "HK-MP-LK-2-LP-MK-HP", display = "HK MP LK 2 LP MK HP", handler = 0x3BAD6 },  -- Pharoah Decoration
    [0x16] = { motion = "623+K", display = "623+K", handler = 0x3BB4E },  -- Pit of Blame
    [0x18] = { motion = "623+P", display = "623+P", handler = 0x3BBA2 },  -- Guard Cancel
    [0x1A] = { motion = "Taunts", display = "Taunt", handler = 0x3BB74 },  -- Taunt
  },
  [0x07] = {
    [0x02] = { motion = "22+KK", display = "22+KK", handler = 0x3F28E },  -- 22+KK
    [0x04] = { motion = "236+P", display = "236+P", handler = 0x3F2BE },  -- Rolling Buckler
    [0x06] = { motion = "623+K", display = "623+K", handler = 0x3F2DA },  -- Delta Kick
    [0x08] = { motion = "623+P", display = "623+P", handler = 0x3F310 },  -- Cat Spike
    [0x0A] = { motion = "6324+K", display = "6324+K", handler = 0x3F32C },  -- Hell Cat
    [0x0C] = { motion = "4123+P", display = "4123+P", handler = 0x3F364 },  -- Dancing Flash
    [0x0E] = { motion = "4123+K", display = "4123+K", handler = 0x3F380 },  -- Please Help me
    [0x12] = { motion = "22+P", display = "22+P", handler = 0x3F43E },  -- Toy Touch
    [0x16] = { motion = "Taunts", display = "Taunt", handler = 0x3F246 },  -- Command Taunt
  },
  [0x08] = {
    [0x00] = { motion = "623+P", display = "623+P", handler = 0x417E4 },  -- Kienzan
    [0x02] = { motion = "Charge46+K", display = "[4]6+K", handler = 0x41840 },  -- Iai Giri High
    [0x04] = { motion = "Charge46+K", display = "[4]6+K", handler = 0x41840 },  -- Iai Giri Low
    [0x06] = { motion = "4123+P", display = "4123+P", handler = 0x41878 },  -- Air K.D.
    [0x0A] = { motion = "360+P", display = "360+P", handler = 0x418D6 },  -- Command Throw
    [0x0C] = { motion = "6324+P", display = "6324+P", handler = 0x4190E },  -- Oni Kubi
    [0x0E] = { motion = "4123+K", display = "4123+K", handler = 0x4192A },  -- Bricks
    [0x12] = { motion = "22+P", display = "22+P", handler = 0x41952 },  -- OTG Slap Chop
    [0x1A] = { motion = "Taunts", display = "Taunt", handler = 0x41A86 },  -- Taunt
  },
  [0x09] = {
    [0x00] = { motion = "Charge46+P", display = "[4]6+P", handler = 0x44C44 },  -- Sonic Wave
    [0x02] = { motion = "Charge46+K", display = "[4]6+K", handler = 0x44C70 },  -- Gas
    [0x04] = { motion = "632+P", display = "632+P", handler = 0x44CD8 },  -- Aqua Spread
    [0x08] = { motion = "4123+P", display = "4123+P", handler = 0x44D0C },  -- Sea Rage
    [0x0A] = { motion = "623+P", display = "623+P", handler = 0x44D52 },  -- Water Jail
    [0x0C] = { motion = "22+P", display = "22+P", handler = 0x44DBE },  -- Direct Scissors
    [0x0E] = { motion = "6324+K", display = "6324+K", handler = 0x44D7E },  -- Gem's Anger
    [0x10] = { motion = "6324+P", display = "6324+P", handler = 0x44C04 },  -- Crystal Lancer
    [0x12] = { motion = "623+K", display = "623+K", handler = 0x44BC4 },  -- Trick Fish
    [0x18] = { motion = "Taunts", display = "Taunt", handler = 0x44B70 },  -- Taunt
  },
  [0x0A] = {
    [0x00] = { motion = "236+P", display = "236+P", handler = 0x46D4A },  -- Big Breath
    [0x02] = { motion = "41236+Start", display = "41236+Start", handler = 0x46D64 },  -- Big Banana
    [0x04] = { motion = "623+P", display = "623+P", handler = 0x46D86 },  -- Big Blow
    [0x06] = { motion = "22+P", display = "22+P", handler = 0x46DA2 },  -- Big Towers
    [0x08] = { motion = "623+K", display = "623+K", handler = 0x46DC4 },  -- Big Typhoon
    [0x0A] = { motion = "4123+P", display = "4123+P", handler = 0x46DFA },  -- Big Freezer
    [0x0C] = { motion = "360+K", display = "360+K", handler = 0x46E16 },  -- Big Swing
    [0x0E] = { motion = "720+K", display = "720+K", handler = 0x46E32 },  -- Big Sledge
    [0x10] = { motion = "6324+P", display = "6324+P", handler = 0x46E4E },  -- Big Brunch
    [0x12] = { motion = "4123+K", display = "4123+K", handler = 0x46E6A },  -- Big Eisban
    [0x16] = { motion = "Taunts", display = "Taunt", handler = 0x46E86 },  -- Taunt
  },
  [0x0C] = {
    [0x00] = { motion = "214+K", display = "214+K", handler = 0x49266 },  -- Delta-A
    [0x02] = { motion = "K-x5", display = "K x5", handler = 0x49280 },  -- SxP
    [0x04] = { motion = "6324+P", display = "6324+P", handler = 0x492AC },  -- OM
    [0x06] = { motion = "4123+P", display = "4123+P", handler = 0x492EC },  -- C>R
    [0x0A] = { motion = "623+P", display = "623+P", handler = 0x49308 },  -- QJ
    [0x0C] = { motion = "4123+K", display = "4123+K", handler = 0x49330 },  -- +B
    [0x10] = { motion = "Taunts", display = "Taunt", handler = 0x49360 },  -- Taunt
    [0x12] = { motion = "623+K", display = "623+K", handler = 0x49382 },  -- R.M.
  },
  [0x0D] = {
    [0x02] = { motion = "236+P", display = "236+P", handler = 0x4B39E },  -- Ankihou
    [0x04] = { motion = "214+P", display = "214+P", handler = 0x4B3C6 },  -- Henkyouki
    [0x06] = { motion = "623+P", display = "623+P", handler = 0x4B3FA },  -- Senpuubu
    [0x08] = { motion = "6324+P", display = "6324+P", handler = 0x4B448 },  -- Houtengeki
    [0x0A] = { motion = "4123+K", display = "4123+K", handler = 0x4B47E },  -- Chireitou
    [0x0C] = { motion = "LK-HK-MP-MP-Up", display = "LK HK MP MP 8", handler = 0x4B4AC },  -- Tenraiha
    [0x0E] = { motion = "4123+P", display = "4123+P", handler = 0x4B4EC },  -- Chuukadan
    [0x10] = { motion = "Taunts", display = "Taunt", handler = 0x4B518 },  -- Taunt
  },
  [0x0E] = {
    [0x00] = { motion = "623+P", display = "623+P", handler = 0x4DEFA },  -- Shining Blade
    [0x02] = { motion = "236+P", display = "236+P", handler = 0x4DF2C },  -- Soul Flash
    [0x04] = { motion = "236+P", display = "236+P", handler = 0x4DF2C },  -- Air Soul Flash
    [0x06] = { motion = "214+K", display = "214+K", handler = 0x4DEDE },  -- Merry Twirl
    [0x08] = { motion = "623+K", display = "623+K", handler = 0x4DEC2 },  -- Splendor Love
    [0x0A] = { motion = "28", display = "28", handler = 0x4DE62 },  -- Super Jump
    [0x0C] = { motion = "6324+P", display = "6324+P", handler = 0x4DE46 },  -- Mystic Arrow
    [0x14] = { motion = "Taunts", display = "Taunt", handler = 0x4DDE6 },  -- Taunt
    [0x16] = { motion = "4123+K", display = "4123+K", handler = 0x4DDA6 },  -- Puppet Show
    [0x18] = { motion = "LP-LP-Towards-LK-HP", display = "LP LP 6 LK HP", handler = 0x4DD80 },  -- LI
  },
  [0x0F] = {
    [0x00] = { motion = "236+P", display = "236+P", handler = 0x50C4A },  -- Dio Sega
    [0x04] = { motion = "623+P", display = "623+P", handler = 0x50CA0 },  -- Guard Cancel
    [0x06] = { motion = "22+P", display = "22+P", handler = 0x50CC6 },  -- Finale Rosso
    [0x08] = { motion = "4123+K", display = "4123+K", handler = 0x50CE8 },  -- Prova di servo
    [0x0A] = { motion = "6324+K", display = "6324+K", handler = 0x50D0A },  -- Ira Spinta
    [0x0C] = { motion = "214+P", display = "214+P", handler = 0x50D2A },  -- Nero Fatica
    [0x10] = { motion = "6324+K", display = "6324+K", handler = 0x50D46 },  -- San Bassale
    [0x12] = { motion = "Taunts", display = "Taunt", handler = 0x50D80 },  -- Taunt
  },
  [0x10] = {
    [0x00] = { motion = "Charge46+P", display = "[4]6+P", handler = 0x2E02A },  -- High Missile
    [0x02] = { motion = "Charge46+K", display = "[4]6+K", handler = 0x2E044 },  -- Low Missile
    [0x04] = { motion = "623+P", display = "623+P", handler = 0x2E07C },  -- Molotov Cocktail
    [0x06] = { motion = "214+P", display = "214+P", handler = 0x2E0A4 },  -- Basket
    [0x08] = { motion = "6324+K", display = "6324+K", handler = 0x2E0E8 },  -- Apple 4 You
    [0x0C] = { motion = "Charge28+P", display = "[2]8+P", handler = 0x2E05E },  -- Vert Missile
    [0x0E] = { motion = "4123+K", display = "4123+K", handler = 0x2E104 },  -- Beautiful Memory
    [0x10] = { motion = "6324+P", display = "6324+P", handler = 0x2E144 },  -- Sentimental Typhoon
    [0x12] = { motion = "623+K", display = "623+K", handler = 0x2E17C },  -- Guard Cancel
    [0x14] = { motion = "4123+P", display = "4123+P", handler = 0x2E128 },  -- Cool Hunting
    [0x16] = { motion = "2+KK", display = "KKK", handler = 0x2E0C0 },  -- Tell Me Why
    [0x18] = { motion = "Taunts", display = "Taunt", handler = 0x2E1A6 },  -- Taunt
  },
  [0x11] = {
    [0x00] = { motion = "236+P", display = "236+P", handler = 0x30026 },  -- Ground Chaos Flare
    [0x02] = { motion = "236+P", display = "236+P", handler = 0x30026 },  -- Air Chaos Flare
    [0x04] = { motion = "623+P", display = "623+P", handler = 0x2FFE2 },  -- Demon Cradle
    [0x08] = { motion = "360+P", display = "360+P", handler = 0x2FFB2 },  -- Negative Stolen
    [0x0C] = { motion = "214+K", display = "214+K", handler = 0x3008C },  -- Bat Spin
    [0x0E] = { motion = "263+KK", display = "263+KK", handler = 0x300A8 },  -- Demon Billion
    [0x10] = { motion = "263+PP", display = "263+PP", handler = 0x300C4 },  -- Midnight Bliss
    [0x12] = { motion = "Taunts", display = "Taunt", handler = 0x300E0 },  -- Taunt
    [0x14] = { motion = "LP-MP-Towards-MK-MK", display = "LP MP 6 MK MK", handler = 0x30106 },  -- Midnight Pleasure
  },
  [0x12] = {
    [0x00] = { motion = "28+K", display = "28+K", handler = 0x31DBC },  -- Climb Razor
    [0x02] = { motion = "214+P", display = "214+P", handler = 0x31DD6 },  -- Million Flicker
    [0x04] = { motion = "4123+K", display = "4123+K", handler = 0x31DF2 },  -- Dragon Cannon
    [0x08] = { motion = "236+P", display = "236+P", handler = 0x31E16 },  -- Horiz. Beast Cannon (qcf)
    [0x14] = { motion = "6324+K", display = "6324+K", handler = 0x31D84 },  -- Wild Circular
    [0x16] = { motion = "2+KK", display = "KKK", handler = 0x31EC2 },  -- Quick Move
    [0x18] = { motion = "Taunts", display = "Taunt", handler = 0x31EE6 },  -- Taunt
  },
  [0x13] = {
    [0x00] = { motion = "214+P", display = "214+P", handler = 0x344E8 },  -- Gyro Crush
    [0x02] = { motion = "623+K", display = "623+K", handler = 0x34502 },  -- Giga Burn 
    [0x0A] = { motion = "236+K", display = "236+K", handler = 0x34538 },  -- Mega Shock
    [0x0C] = { motion = "2+KK", display = "KKK", handler = 0x345C8 },  -- Minimum Step
    [0x0E] = { motion = "360+P", display = "360+P", handler = 0x34552 },  -- Mega Spike
    [0x10] = { motion = "Charge28+KK", display = "[2]8+KK", handler = 0x3456C },  -- Thunder Break
    [0x12] = { motion = "Charge46+P", display = "[4]6+P", handler = 0x34590 },  -- Mega Forehead
    [0x14] = { motion = "Charge28+P", display = "[2]8+P", handler = 0x345AC },  -- Mega Stake
    [0x16] = { motion = "Taunts", display = "Taunt", handler = 0x345EC },  -- Taunt
    [0x18] = { motion = "720+K", display = "720+K", handler = 0x34612 },  -- Gerdenheim 3
  },
  [0x14] = {
    [0x00] = { motion = "28+K", display = "28+K", handler = 0x36926 },  -- Skull Sting
    [0x02] = { motion = "214+K", display = "214+K", handler = 0x36960 },  -- Air Death Hurricane
    [0x04] = { motion = "6324+K", display = "6324+K", handler = 0x3699E },  -- Death Voltage
    [0x06] = { motion = "6324+P", display = "6324+P", handler = 0x369E0 },  -- Skull Punish
    [0x08] = { motion = "64+PP", display = "64+PP", handler = 0x36A18 },  -- Evil Scream
    [0x0A] = { motion = "623+P", display = "623+P", handler = 0x36A34 },  -- Hell Dunk
    [0x0C] = { motion = "4123+K", display = "4123+K", handler = 0x36A50 },  -- Hell Gate
    [0x10] = { motion = "623+K", display = "623+K", handler = 0x36A6E },  -- Guard Cancel
    [0x12] = { motion = "Taunts", display = "Taunt", handler = 0x36A94 },  -- Taunt
  },
  [0x15] = {
    [0x00] = { motion = "MP-LP-Away-LK-MK", display = "MP LP 4 LK MK", handler = 0x398B8 },  -- Finishing Shower
    [0x02] = { motion = "623+P", display = "623+P", handler = 0x398EE },  -- Shadow Blade
    [0x04] = { motion = "236+P", display = "236+P", handler = 0x39920 },  -- Soul Fist
    [0x06] = { motion = "236+P", display = "236+P", handler = 0x39944 },  -- Air Soul Fist
    [0x08] = { motion = "LP-LP-Towards-LK-HP", display = "LP LP 6 LK HP", handler = 0x3997E },  -- Darkness Illusion
    [0x0A] = { motion = "Towards-HP-MP-LP-Towards", display = "6 HP MP LP 6", handler = 0x399A4 },  -- Cryptic Needle
    [0x0C] = { motion = "63214+K", display = "63214+K", handler = 0x399D2 },  -- Valkyrie Turn
    [0x0E] = { motion = "6324+P", display = "6324+P", handler = 0x39A12 },  -- Vector Drain
    [0x12] = { motion = "Taunts", display = "Taunt", handler = 0x3984E },  -- Taunt
  },
  [0x16] = {
    [0x00] = { motion = "22+P/K", display = "22+P/K", handler = 0x3B910 },  -- Coffin
    [0x02] = { motion = "214+K", display = "214+K", handler = 0x3B95A },  -- Spell of Turn - IN
    [0x04] = { motion = "236+K", display = "236+K", handler = 0x3B978 },  -- Spell of Turn - OUT
    [0x06] = { motion = "236+P", display = "236+P", handler = 0x3B9A4 },  -- Curse
    [0x08] = { motion = "46+P", display = "46+P", handler = 0x3B9DC },  -- Cobra Blow
    [0x0A] = { motion = "236+P", display = "236+P", handler = 0x3BA00 },  -- Hands
    [0x0E] = { motion = "4123+K", display = "4123+K", handler = 0x3BA30 },  -- Pit to Underworld
    [0x10] = { motion = "MK-LP-2-LK-MP", display = "MK LP 2 LK MP", handler = 0x3BA60 },  -- Pharoah Magic
    [0x14] = { motion = "HK-MP-LK-2-LP-MK-HP", display = "HK MP LK 2 LP MK HP", handler = 0x3BAD6 },  -- Pharoah Decoration
    [0x16] = { motion = "623+K", display = "623+K", handler = 0x3BB4E },  -- Pit of Blame
    [0x18] = { motion = "623+P", display = "623+P", handler = 0x3BBA2 },  -- Guard Cancel
    [0x1A] = { motion = "Taunts", display = "Taunt", handler = 0x3BB74 },  -- Taunt
  },
  [0x17] = {
    [0x02] = { motion = "22+KK", display = "22+KK", handler = 0x3F28E },  -- 22+KK
    [0x04] = { motion = "236+P", display = "236+P", handler = 0x3F2BE },  -- Rolling Buckler
    [0x06] = { motion = "623+K", display = "623+K", handler = 0x3F2DA },  -- Delta Kick
    [0x08] = { motion = "623+P", display = "623+P", handler = 0x3F310 },  -- Cat Spike
    [0x0A] = { motion = "6324+K", display = "6324+K", handler = 0x3F32C },  -- Hell Cat
    [0x0C] = { motion = "4123+P", display = "4123+P", handler = 0x3F364 },  -- Dancing Flash
    [0x0E] = { motion = "4123+K", display = "4123+K", handler = 0x3F380 },  -- Please Help me
    [0x12] = { motion = "22+P", display = "22+P", handler = 0x3F43E },  -- Toy Touch
    [0x16] = { motion = "Taunts", display = "Taunt", handler = 0x3F246 },  -- Command Taunt
  },
  [0x19] = {
    [0x00] = { motion = "Charge46+P", display = "[4]6+P", handler = 0x44C44 },  -- Sonic Wave
    [0x02] = { motion = "Charge46+K", display = "[4]6+K", handler = 0x44C70 },  -- Gas
    [0x04] = { motion = "632+P", display = "632+P", handler = 0x44CD8 },  -- Aqua Spread
    [0x08] = { motion = "4123+P", display = "4123+P", handler = 0x44D0C },  -- Sea Rage
    [0x0A] = { motion = "623+P", display = "623+P", handler = 0x44D52 },  -- Water Jail
    [0x0C] = { motion = "22+P", display = "22+P", handler = 0x44DBE },  -- Direct Scissors
    [0x0E] = { motion = "6324+K", display = "6324+K", handler = 0x44D7E },  -- Gem's Anger
    [0x10] = { motion = "6324+P", display = "6324+P", handler = 0x44C04 },  -- Crystal Lancer
    [0x12] = { motion = "623+K", display = "623+K", handler = 0x44BC4 },  -- Trick Fish
    [0x18] = { motion = "Taunts", display = "Taunt", handler = 0x44B70 },  -- Taunt
  },
  [0x1A] = {
    [0x00] = { motion = "236+P", display = "236+P", handler = 0x46D4A },  -- Big Breath
    [0x02] = { motion = "41236+Start", display = "41236+Start", handler = 0x46D64 },  -- Big Banana
    [0x04] = { motion = "623+P", display = "623+P", handler = 0x46D86 },  -- Big Blow
    [0x06] = { motion = "22+P", display = "22+P", handler = 0x46DA2 },  -- Big Towers
    [0x08] = { motion = "623+K", display = "623+K", handler = 0x46DC4 },  -- Big Typhoon
    [0x0A] = { motion = "4123+P", display = "4123+P", handler = 0x46DFA },  -- Big Freezer
    [0x0C] = { motion = "360+K", display = "360+K", handler = 0x46E16 },  -- Big Swing
    [0x0E] = { motion = "720+K", display = "720+K", handler = 0x46E32 },  -- Big Sledge
    [0x10] = { motion = "6324+P", display = "6324+P", handler = 0x46E4E },  -- Big Brunch
    [0x12] = { motion = "4123+K", display = "4123+K", handler = 0x46E6A },  -- Big Eisban
    [0x16] = { motion = "Taunts", display = "Taunt", handler = 0x46E86 },  -- Taunt
  },
  [0x1C] = {
    [0x00] = { motion = "214+K", display = "214+K", handler = 0x49266 },  -- Delta-A
    [0x02] = { motion = "K-x5", display = "K x5", handler = 0x49280 },  -- SxP
    [0x04] = { motion = "6324+P", display = "6324+P", handler = 0x492AC },  -- OM
    [0x06] = { motion = "4123+P", display = "4123+P", handler = 0x492EC },  -- C>R
    [0x0A] = { motion = "623+P", display = "623+P", handler = 0x49308 },  -- QJ
    [0x0C] = { motion = "4123+K", display = "4123+K", handler = 0x49330 },  -- +B
    [0x10] = { motion = "Taunts", display = "Taunt", handler = 0x49360 },  -- Taunt
    [0x12] = { motion = "623+K", display = "623+K", handler = 0x49382 },  -- R.M.
  },
  [0x1D] = {
    [0x02] = { motion = "236+P", display = "236+P", handler = 0x4B39E },  -- Ankihou
    [0x04] = { motion = "214+P", display = "214+P", handler = 0x4B3C6 },  -- Henkyouki
    [0x06] = { motion = "623+P", display = "623+P", handler = 0x4B3FA },  -- Senpuubu
    [0x08] = { motion = "6324+P", display = "6324+P", handler = 0x4B448 },  -- Houtengeki
    [0x0A] = { motion = "4123+K", display = "4123+K", handler = 0x4B47E },  -- Chireitou
    [0x0C] = { motion = "LK-HK-MP-MP-Up", display = "LK HK MP MP 8", handler = 0x4B4AC },  -- Tenraiha
    [0x0E] = { motion = "4123+P", display = "4123+P", handler = 0x4B4EC },  -- Chuukadan
    [0x10] = { motion = "Taunts", display = "Taunt", handler = 0x4B518 },  -- Taunt
  },
  [0x1E] = {
    [0x00] = { motion = "623+P", display = "623+P", handler = 0x4DEFA },  -- Shining Blade
    [0x02] = { motion = "236+P", display = "236+P", handler = 0x4DF2C },  -- Soul Flash
    [0x04] = { motion = "236+P", display = "236+P", handler = 0x4DF2C },  -- Air Soul Flash
    [0x06] = { motion = "214+K", display = "214+K", handler = 0x4DEDE },  -- Merry Twirl
    [0x08] = { motion = "623+K", display = "623+K", handler = 0x4DEC2 },  -- Splendor Love
    [0x0A] = { motion = "28", display = "28", handler = 0x4DE62 },  -- Super Jump
    [0x0C] = { motion = "6324+P", display = "6324+P", handler = 0x4DE46 },  -- Mystic Arrow
    [0x14] = { motion = "Taunts", display = "Taunt", handler = 0x4DDE6 },  -- Taunt
    [0x16] = { motion = "4123+K", display = "4123+K", handler = 0x4DDA6 },  -- Puppet Show
    [0x18] = { motion = "LP-LP-Towards-LK-HP", display = "LP LP 6 LK HP", handler = 0x4DD80 },  -- LI
  },
  [0x1F] = {
    [0x00] = { motion = "236+P", display = "236+P", handler = 0x50C4A },  -- Dio Sega
    [0x04] = { motion = "623+P", display = "623+P", handler = 0x50CA0 },  -- Guard Cancel
    [0x06] = { motion = "22+P", display = "22+P", handler = 0x50CC6 },  -- Finale Rosso
    [0x08] = { motion = "4123+K", display = "4123+K", handler = 0x50CE8 },  -- Prova di servo
    [0x0A] = { motion = "6324+K", display = "6324+K", handler = 0x50D0A },  -- Ira Spinta
    [0x0C] = { motion = "214+P", display = "214+P", handler = 0x50D2A },  -- Nero Fatica
    [0x10] = { motion = "6324+K", display = "6324+K", handler = 0x50D46 },  -- San Bassale
    [0x12] = { motion = "Taunts", display = "Taunt", handler = 0x50D80 },  -- Taunt
  },
}

-- ---------------------------------------------------------------------
-- Pure lookups. No `memory`, no globals -- every string this can produce is
-- reachable from a spec, following MoveEligibility and PhaseStrip.
-- ---------------------------------------------------------------------

local by_addr, by_motion = {}, {}
for _, e in ipairs(InputChecks.RECOGNISERS) do
  by_addr[e.addr] = e
  if e.motion then by_motion[e.motion] = e end
end

function InputChecks.at(addr) return by_addr[addr] end

function InputChecks.by_motion(motion) return by_motion[motion] end

-- The recogniser row for a move, or nil. `char_id` is the raw byte; a nil or
-- out-of-range id returns nil rather than raising, because this is called
-- from a menu that draws on screens where the player struct is not populated.
function InputChecks.for_move(char_id, move_value)
  local rows = char_id and InputChecks.MOVE_MOTION[char_id]
  return rows and rows[move_value] or nil
end

-- What a menu prints: the motion as a player reads it, or nil for a move this
-- decode has no row for. Nil rather than "?" so the caller can leave the line
-- out entirely instead of drawing a shrug.
function InputChecks.motion_text(char_id, move_value)
  local e = InputChecks.for_move(char_id, move_value)
  return e and e.display or nil
end

return InputChecks
