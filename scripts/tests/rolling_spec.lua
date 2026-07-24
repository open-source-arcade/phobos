--[[
  Guards scripts/trainers/rolling.lua's roll-address resolution.

  Regression test for a real bug found during the shared-services
  generalization pass: the roll address used to be cached once at module
  load (hardcoded to P2), so toggling which physical side is "the dummy"
  (the "P1 Coin" hotkey, PlayerRoles) left it silently writing to the
  wrong side. It must now resolve PlayerRoles.dummy_num() fresh every call.
]]

local H = require("harness")
local eq = H.assert.eq

local Rolling = require("./scripts/trainers/rolling")
local MemoryMap = require("./scripts/state/memory-map")

local mem_bytes
local function install_stubs(controlling_p1)
	mem_bytes = {}
	memory = {
		writebyte = function(addr, v) mem_bytes[addr] = v end,
	}
	globals = {
		ui = { controlling_p1 = controlling_p1 },
		state = { dummy = { enable_roll = true } },
		config = { options = { roll_direction = 0x2 } }, -- roll_toward_option
	}
end

H.test("rolling: controlling_p1=true (P2 is the dummy) writes P2's roll address", function()
	install_stubs(true)
	Rolling.roll()
	local p2_addr = MemoryMap.addr(2, MemoryMap.Player.ROLL_DIRECTION)
	local p1_addr = MemoryMap.addr(1, MemoryMap.Player.ROLL_DIRECTION)
	eq(mem_bytes[p2_addr], 0x01) -- roll_toward_value
	eq(mem_bytes[p1_addr], nil)
end)

H.test("rolling: controlling_p1=false (P1 is the dummy) writes P1's roll address", function()
	install_stubs(false)
	Rolling.roll()
	local p1_addr = MemoryMap.addr(1, MemoryMap.Player.ROLL_DIRECTION)
	local p2_addr = MemoryMap.addr(2, MemoryMap.Player.ROLL_DIRECTION)
	eq(mem_bytes[p1_addr], 0x01)
	eq(mem_bytes[p2_addr], nil)
end)

H.test("rolling: does nothing when enable_roll is false", function()
	install_stubs(true)
	globals.state.dummy.enable_roll = false
	Rolling.roll()
	eq(next(mem_bytes), nil)
end)
