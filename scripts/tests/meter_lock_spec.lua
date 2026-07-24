--[[
  Guards scripts/trainers/meterLock.lua (peon2-port branch).

  MeterLock.combine()/split() are pure and tested directly. read()/write()/
  registerBefore() go through a stubbed `memory` global (byte/word
  read/write on a plain Lua table keyed by address), the same stubbing
  style combo_tracker_spec.lua uses.
]]

local H = require("harness")
local eq = H.assert.eq

local MeterLock = require("./scripts/trainers/meterLock")

H.test("meter-lock: METER_MAX is stocks*bar_max (10 * 0x90 = 1440)", function()
	eq(MeterLock.METER_MAX, 1440)
end)

H.test("meter-lock: combine(stocks, bar) is stocks*0x90 + bar", function()
	eq(MeterLock.combine(0, 0), 0)
	eq(MeterLock.combine(1, 0), 0x90)
	eq(MeterLock.combine(3, 0x20), 3 * 0x90 + 0x20)
end)

H.test("meter-lock: split(value) round-trips through combine", function()
	local stocks, bar = MeterLock.split(3 * 0x90 + 0x20)
	eq(stocks, 3)
	eq(bar, 0x20)
end)

H.test("meter-lock: split clamps above METER_MAX", function()
	local stocks, bar = MeterLock.split(MeterLock.METER_MAX + 500)
	eq(MeterLock.combine(stocks, bar), MeterLock.METER_MAX)
end)

H.test("meter-lock: split clamps below 0", function()
	local stocks, bar = MeterLock.split(-10)
	eq(MeterLock.combine(stocks, bar), 0)
end)

-- read()/write()/registerBefore() against a stubbed `memory` global.
--
-- `memory` is installed freshly INSIDE each test body -- see
-- combo_tracker_spec.lua's comment on why a load-time assignment here would
-- lose (or win, unpredictably) a last-write race against every other spec
-- file that also stubs `memory` (all specs are `require`d, running their
-- top-level code, before H.run() executes any test body).
local mem_bytes, mem_words
local function install_memory_stub()
	mem_bytes, mem_words = {}, {}
	memory = {
		readbyte = function(addr) return mem_bytes[addr] or 0 end,
		writebyte = function(addr, v) mem_bytes[addr] = v end,
		readword = function(addr) return mem_words[addr] or 0 end,
		writeword = function(addr, v) mem_words[addr] = v end,
	}
end

H.test("meter-lock: write(1, value) then read(1, ...) round-trips", function()
	install_memory_stub()
	MeterLock.write(1, 500)
	eq(MeterLock.read(1), 500)
end)

H.test("meter-lock: write(1, ...) does not affect player 2's meter", function()
	install_memory_stub()
	MeterLock.write(1, 500)
	MeterLock.write(2, 100)
	eq(MeterLock.read(1), 500)
	eq(MeterLock.read(2), 100)
end)

H.test("meter-lock: registerBefore does nothing when instant refill is off", function()
	install_memory_stub()
	MeterLock.set_instant_refill(1, false)
	MeterLock.set_instant_refill(2, false)
	MeterLock.write(1, 200)
	MeterLock.registerBefore()
	eq(MeterLock.read(1), 200)
end)

H.test("meter-lock: registerBefore pins meter at max when instant refill is on", function()
	install_memory_stub()
	MeterLock.set_instant_refill(1, true)
	MeterLock.write(1, 200)
	MeterLock.registerBefore()
	eq(MeterLock.read(1), MeterLock.METER_MAX)
	MeterLock.set_instant_refill(1, false) -- don't leak toggle state into later tests
end)

H.test("meter-lock: get_instant_refill reflects set_instant_refill per player", function()
	MeterLock.set_instant_refill(1, true)
	MeterLock.set_instant_refill(2, false)
	eq(MeterLock.get_instant_refill(1), true)
	eq(MeterLock.get_instant_refill(2), false)
	MeterLock.set_instant_refill(1, false)
end)
