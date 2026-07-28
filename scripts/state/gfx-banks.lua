--[[
  Per-character tile page, decoded from ROM. DO NOT HAND-EDIT.
  Regenerate with: tools/anim_names_from_rom.py --write-banks

  SetPlayerGraphicsBank (0x0282B8) is four instructions:

      MOVEQ  #0,D0
      MOVE.B (A6+$0382),D0             D0 = CHAR_ID
      ADD.W  D0,D0                     x2, word table
      MOVE.W (PC,D0.W,$12),(A6+$0018)  table 0x0282D4 -> player+0x18

  The page is (bank & 0x6000) << 3 -- one of 0x00000/0x10000/0x20000/0x30000.
  An on-screen tile is page + the 16-bit tile number stored in a piece
  descriptor, which is why those numbers are meaningless on their own.

  Confirmed at both ends against live capture: Demitri (CHAR_ID 1) renders in
  0x30000 and Morrigan (5) in 0x00000.

  Note memory-map.lua's GFX_BANK: player+0x18 holds this same word at
  runtime, so it can be read live instead of looked up here. This table is
  what lets a character's page be known WITHOUT them being on screen.
]]

local GfxBanks = {}

GfxBanks.BY_CHAR_ID = {
  [0x00] = { bank = 0x6000, page = 0x30000, name = "Bulleta" },
  [0x01] = { bank = 0x6000, page = 0x30000, name = "Demitri" },
  [0x02] = { bank = 0x0000, page = 0x00000, name = "Gallon" },
  [0x03] = { bank = 0x2000, page = 0x10000, name = "Victor" },
  [0x04] = { bank = 0x6000, page = 0x30000, name = "Zabel" },
  [0x05] = { bank = 0x0000, page = 0x00000, name = "Morrigan" },
  [0x06] = { bank = 0x4000, page = 0x20000, name = "Anakaris" },
  [0x07] = { bank = 0x4000, page = 0x20000, name = "Felicia" },
  [0x08] = { bank = 0x0000, page = 0x00000, name = "Bishamon" },
  [0x09] = { bank = 0x6000, page = 0x30000, name = "Aulbath" },
  [0x0A] = { bank = 0x4000, page = 0x20000, name = "Sasquatch" },
  [0x0B] = { bank = 0x6000, page = 0x30000, name = "Random Select" },
  [0x0C] = { bank = 0x6000, page = 0x30000, name = "Q-Bee" },
  [0x0D] = { bank = 0x0000, page = 0x00000, name = "Lei-Lei" },
  [0x0E] = { bank = 0x0000, page = 0x00000, name = "Lilith" },
  [0x0F] = { bank = 0x4000, page = 0x20000, name = "Jedah" },
  [0x10] = { bank = 0x6000, page = 0x30000, name = "?" },
  [0x11] = { bank = 0x6000, page = 0x30000, name = "?" },
  [0x12] = { bank = 0x0000, page = 0x00000, name = "Dark Gallon" },
  [0x13] = { bank = 0x2000, page = 0x10000, name = "?" },
  [0x14] = { bank = 0x6000, page = 0x30000, name = "?" },
  [0x15] = { bank = 0x0000, page = 0x00000, name = "?" },
  [0x16] = { bank = 0x4000, page = 0x20000, name = "?" },
  [0x17] = { bank = 0x4000, page = 0x20000, name = "?" },
  [0x18] = { bank = 0x0000, page = 0x00000, name = "Oboro" },
}

function GfxBanks.page_for(char_id)
  local e = GfxBanks.BY_CHAR_ID[char_id]
  return e and e.page or nil
end

return GfxBanks
