--[[
  get_stage_name is a pure value->string table lookup (refactored from an
  elseif chain); no host deps needed, so it's fully testable here.
]]

local H = require("harness")
local eq = H.assert.eq

local sd = require("./scripts/stage-data")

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
