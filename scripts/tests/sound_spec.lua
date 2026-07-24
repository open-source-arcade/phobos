--[[
  Guards scripts/trainers/sound.lua's channel-table mute toggle.

  `memory` and `globals` are installed fresh inside each test body -- same
  reasoning as meter_lock_spec.lua's install_memory_stub comment: a
  load-time stub here would race every other spec file that also stubs
  these globals, since all specs run their top-level code before H.run()
  executes any test body.
]]

local H = require("harness")
local eq = H.assert.eq

local Sound = require("./scripts/trainers/sound")

local mem_audio
local function install_stubs(bgm_on)
	mem_audio = {}
	memory = {
		writebyte_audio = function(addr, v) mem_audio[addr] = v end,
	}
	globals = { config = { options = { bgm_on = bgm_on } } }
end

H.test("sound: registerBefore writes 0xFF to every address of an enabled channel", function()
	install_stubs(true)
	Sound.registerBefore()
	for _, channel in ipairs(Sound.channels) do
		for _, address in ipairs(channel.addresses) do
			eq(mem_audio[address], 0xFF)
		end
	end
end)

H.test("sound: registerBefore writes 0x0 to every address of a disabled channel", function()
	install_stubs(false)
	Sound.registerBefore()
	for _, channel in ipairs(Sound.channels) do
		for _, address in ipairs(channel.addresses) do
			eq(mem_audio[address], 0x0)
		end
	end
end)

H.test("sound: bgm channel covers the two known audio addresses", function()
	install_stubs(true)
	local bgm
	for _, channel in ipairs(Sound.channels) do
		if channel.setting == "bgm_on" then bgm = channel end
	end
	eq(bgm ~= nil, true)
	eq(#bgm.addresses, 2)
	eq(bgm.addresses[1], 0xF026)
	eq(bgm.addresses[2], 0xF027)
end)
