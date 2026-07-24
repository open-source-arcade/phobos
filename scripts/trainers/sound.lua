--[[
  Per-channel audio mute toggles, driven by globals.config.options.<setting>
  and written into the Z80 sound CPU's own address space (memory.*_audio,
  distinct from the 68K-side memory.* the rest of this project reads/writes).

  Channels is a list so a future channel (SFX, voice) is a one-line addition
  once its address is found, not a rewrite -- currently just BGM, the only
  channel with a known address in this project. Reacting to sound EVENTS
  (Lua detecting when a hit/guard/voice cue actually plays, not just muting
  a channel) is a distinct, deliberately deferred feature -- this module
  only covers writing mute state.
]]

local channels = {
	{
		setting = "bgm_on",
		addresses = {0xF026, 0xF027},
	},
}

local function registerBefore()
	for _, channel in ipairs(channels) do
		local value = globals.config.options[channel.setting] and 0xFF or 0x0
		for _, address in ipairs(channel.addresses) do
			memory.writebyte_audio(address, value)
		end
	end
end

return {
	["channels"] = channels,
	["registerBefore"] = registerBefore,
}