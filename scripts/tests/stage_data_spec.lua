--[[
  get_stage_name is a pure value->string table lookup (refactored from an
  elseif chain); no host deps needed, so it's fully testable here.
]]

local H = require("harness")
local eq = H.assert.eq

local sd = require("./scripts/ui/stage-data")

H.test("stage-data: every known stage byte maps to its name", function()
  local cases = {
    [0x00] = "Feast of the Damned", [0x02] = "Concrete Cave",
    [0x04] = "Tower of Arrogance",  [0x06] = "Red Thirst",
    [0x08] = "Deserted Chateau",    [0x0A] = "Abaraya",
    [0x0C] = "Vanity Paradise",     [0x0E] = "War Agony",
    [0x10] = "Forever Torment",     [0x12] = "Green Scream",
    [0x14] = "Iron Horse Iron Terror", [0x16] = "Fetus of God",
  }
  for value, expected in pairs(cases) do
    eq(sd.get_stage_name(value), expected, "stage byte " .. tostring(value))
  end
end)

H.test("stage-data: unknown byte falls back to the default stage", function()
  eq(sd.get_stage_name(0x99), "Feast of the Damned")
  eq(sd.get_stage_name(nil), "Feast of the Damned")
end)

-- stage-select.lua's resolve_char_id_to_stage_value builds its lookup
-- table at load time by referencing stageData.STAGE_VALUES.* directly --
-- this proves those field names actually resolve (a typo would silently
-- yield nil, not a load error) by cross-checking against get_stage_name.
local ss = require("./scripts/ui/stage-select")

H.test("stage-select: every char maps to a real, correctly-named stage", function()
  local CHAR_IDS = {
    Bulleta = 0x00, Demitri = 0x01, Gallon = 0x02, Victor = 0x03,
    Zabel = 0x04, Morrigan = 0x05, Anakaris = 0x06, Felicia = 0x07,
    Bishamon = 0x08, Aulbath = 0x09, Sasquatch = 0x0A, QBee = 0x0C,
    LeiLei = 0x0D, Lilith = 0x0E, Jedah = 0x0F,
  }
  local expected_stage_name = {
    Bulleta = "War Agony", Demitri = "Feast of the Damned",
    Gallon = "Concrete Cave", Victor = "Forever Torment",
    Zabel = "Iron Horse Iron Terror", Morrigan = "Deserted Chateau",
    Anakaris = "Red Thirst", Felicia = "Tower of Arrogance",
    Bishamon = "Abaraya", Aulbath = "Green Scream",
    Sasquatch = "Forever Torment", QBee = "Vanity Paradise",
    LeiLei = "Vanity Paradise", Lilith = "Deserted Chateau",
    Jedah = "Fetus of God",
  }
  for name, char_id in pairs(CHAR_IDS) do
    local stage_value = ss.resolve_char_id_to_stage_value(char_id)
    eq(sd.get_stage_name(stage_value), expected_stage_name[name], name)
  end
end)

H.test("stage-select: unrecognized char_id yields no stage", function()
  eq(ss.resolve_char_id_to_stage_value(0xFF), nil)
end)
