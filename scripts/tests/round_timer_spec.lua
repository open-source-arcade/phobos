--[[
  Guards scripts/trainers/roundTimer.lua (peon2-port branch).

  Stubs the host `memory` global and asserts the exact address+value pair
  cross-confirmed from three independent sources (peon2's vsav.lua,
  scripts/archive/jeds_vsav_tool.lua, scripts/legacy/vsavscriptv2.lua --
  see memory-map.lua's MemoryMap.Match.ROUND_TIMER comment).
]]

local H = require("harness")
local eq = H.assert.eq

local RoundTimer = require("./scripts/trainers/roundTimer")
local MemoryMap = require("./scripts/state/memory-map")

-- `memory` is installed freshly INSIDE each test body, not at file-load
-- time -- see combo_tracker_spec.lua's comment on why (every spec's
-- top-level code runs, via require, before H.run() executes any test body,
-- so a load-time stub here would race every other spec's own `memory`
-- stub instead of only being visible for the duration of this file's own
-- tests).
local writes
local function install_memory_stub()
	writes = {}
	memory = {
		writebyte = function(addr, v) writes[#writes + 1] = { addr = addr, value = v } end,
	}
end

H.test("round-timer: writes the freeze value to the confirmed address when enabled", function()
	install_memory_stub()
	RoundTimer.registerBefore(true)
	eq(#writes, 1)
	eq(writes[1].addr, 0xFF8109)
	eq(writes[1].addr, MemoryMap.SYSTEM_BASE + MemoryMap.Match.ROUND_TIMER)
	eq(writes[1].value, 0x63)
	eq(writes[1].value, RoundTimer.FROZEN_VALUE)
end)

H.test("round-timer: writes nothing when disabled", function()
	install_memory_stub()
	RoundTimer.registerBefore(false)
	eq(#writes, 0)
end)

H.test("round-timer: writes nothing when enabled is nil", function()
	install_memory_stub()
	RoundTimer.registerBefore(nil)
	eq(#writes, 0)
end)

H.test("round-timer: writes every frame it's called while enabled (unconditional, like peon2's infiniteTime)", function()
	install_memory_stub()
	RoundTimer.registerBefore(true)
	RoundTimer.registerBefore(true)
	RoundTimer.registerBefore(true)
	eq(#writes, 3)
end)
