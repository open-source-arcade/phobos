--[[
  util.get_character -- refactored from an 18-branch elseif chain to a
  table lookup. Only needs memory.readbyte stubbed (base_addr is unused by
  the stub, so a domain sweep covers every known char_id in one pass).
]]

local H = require("harness")
local eq = H.assert.eq

local mock_byte
memory = { readbyte = function() return mock_byte end }

local util = require("./scripts/utilities")

H.test("utilities: get_character maps every known char_id to its name", function()
  local cases = {
    [0x00] = "Bulleta", [0x01] = "Demitri", [0x02] = "Gallon",
    [0x03] = "Victor", [0x04] = "Zabel", [0x05] = "Morrigan",
    [0x06] = "Anakaris", [0x07] = "Felicia", [0x08] = "Bishamon",
    [0x09] = "Aulbath", [0x0A] = "Sasquatch", [0x0B] = "Random Select",
    [0x0C] = "Q-Bee", [0x0D] = "Lei-Lei", [0x0E] = "Lilith",
    [0x0F] = "Jedah", [0x12] = "Dark Gallon", [0x18] = "Oboro",
  }
  for char_id, expected in pairs(cases) do
    mock_byte = char_id
    eq(util.get_character(0), expected, "char_id " .. tostring(char_id))
  end
end)

H.test("utilities: get_character returns nil for an unassigned char_id", function()
  mock_byte = 0xFF
  eq(util.get_character(0), nil)
end)
