--[[
  Guards scripts/state/vsav-character-quirks.lua (extracted verbatim from
  dummyState.lua -- see scripts/ARCHITECTURE.md, extraction step 1).
  Each function is character-gated; these tests confirm the gate holds
  (no writes for the wrong character) and the write happens for the right
  one, not the exact injected values (those are documented VSAV move data,
  not this module's own logic to re-derive).
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local Quirks = require("./scripts/state/vsav-character-quirks")
local MemoryMap = require("./scripts/state/memory-map")

local mem_bytes, mem_words, mem_dwords, exec_hooks
local function install_stubs(character)
	mem_bytes, mem_words, mem_dwords, exec_hooks = {}, {}, {}, {}
	memory = {
		readbyte = function(addr) return mem_bytes[addr] or 0 end,
		writebyte = function(addr, v) mem_bytes[addr] = v end,
		writeword = function(addr, v) mem_words[addr] = v end,
		writedword = function(addr, v) mem_dwords[addr] = v end,
		registerexec = function(addr, fn) exec_hooks[addr] = fn end,
		setregister = function() end,
	}
	globals = {
		config = { options = {} },
		modules = { getCharacter = function() return character end },
	}
end

H.test("set_lei_lei_stun_item: does nothing for a non-Lei-Lei character", function()
	install_stubs("Morrigan")
	globals.config.options.lei_lei_stun_item = true
	Quirks.set_lei_lei_stun_item()
	eq(next(mem_bytes), nil)
end)

H.test("set_lei_lei_stun_item: writes the flag for Lei-Lei when enabled", function()
	install_stubs("Lei-Lei")
	globals.config.options.lei_lei_stun_item = true
	Quirks.set_lei_lei_stun_item()
	eq(mem_bytes[MemoryMap.addr(1, MemoryMap.Player.GROUND_SPECIAL_FLAG)], 0x08)
end)

H.test("set_lei_lei_stun_item: writes nothing for Lei-Lei when disabled", function()
	install_stubs("Lei-Lei")
	globals.config.options.lei_lei_stun_item = false
	Quirks.set_lei_lei_stun_item()
	eq(next(mem_bytes), nil)
end)

H.test("get_anak_projectile: disables (writes the FFFFFFFF0000 sentinel) for a non-Anakaris character", function()
	install_stubs("Felicia")
	globals.config.options.anak_projectile = 5
	Quirks.get_anak_projectile()
	eq(mem_dwords[MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1)], 0xFFFFFFFF0000)
end)

H.test("get_anak_projectile: disables when Anakaris but option is 'None' (1)", function()
	install_stubs("Anakaris")
	globals.config.options.anak_projectile = 1
	Quirks.get_anak_projectile()
	eq(mem_dwords[MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1)], 0xFFFFFFFF0000)
end)

H.test("get_anak_projectile: injects the selected move's data for Anakaris", function()
	install_stubs("Anakaris")
	globals.config.options.anak_projectile = 5 -- "Morrigan Soul Fist", no trigger_flag
	Quirks.get_anak_projectile()
	local move = Quirks.ANAK_PROJECTILE_MOVES[5]
	eq(mem_words[MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1)], move[2])
	eq(mem_words[MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2)], move[3])
	eq(mem_words[MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3)], move[4])
end)

H.test("set_lilith_gloomy_puppet_show: clears the exec hook for a non-Lilith character", function()
	install_stubs("Jedah")
	globals.config.options.lilith_gps = 3
	Quirks.set_lilith_gloomy_puppet_show()
	eq(exec_hooks[0x4F4F2], nil)
end)

H.test("set_lilith_gloomy_puppet_show: clears the exec hook for Lilith when the option is 0", function()
	install_stubs("Lilith")
	globals.config.options.lilith_gps = 0
	Quirks.set_lilith_gloomy_puppet_show()
	eq(exec_hooks[0x4F4F2], nil)
end)

H.test("set_lilith_gloomy_puppet_show: installs a hook for Lilith with a real option", function()
	install_stubs("Lilith")
	globals.config.options.lilith_gps = 3
	Quirks.set_lilith_gloomy_puppet_show()
	ok(exec_hooks[0x4F4F2] ~= nil, "expected an exec hook to be installed")
end)

H.test("resolve_puppet_show_from_config: maps a known config value, defaults unknowns to 0x00", function()
	eq(Quirks.resolve_puppet_show_from_config(3), Quirks.PUPPET_SHOW_VALUES[3])
	eq(Quirks.resolve_puppet_show_from_config(99), 0x00)
end)
