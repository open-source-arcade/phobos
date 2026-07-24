--[[
  Infinite round timer, ported from peon2's fbneo-training-mode
  (fbneo-training-mode.lua's local infiniteTime(), called from vsav.lua's
  Run() every frame -- see
  https://github.com/peon2/fbneo-training-mode/blob/master/games/vsav/vsav.lua).

  Not new address knowledge -- peon2's write (0xFF8109, 0x63) is
  independently confirmed by TWO existing files already in this repo's
  history: scripts/archive/jeds_vsav_tool.lua and
  scripts/legacy/vsavscriptv2.lua both write the exact same address+value.
  Named here (MemoryMap.Match.ROUND_TIMER) since, unlike those two, it had
  never been consolidated into memory-map.lua.

  config.lua already carries `infinite_time = true` as a live default with
  no reader anywhere in the current scripts/hooks/register-before.lua
  pipeline -- this module is what that option was almost certainly meant
  to drive; it just never got built (or got dropped in a refactor). Not
  wired to that option yet -- see project instructions on not integrating
  into the live pipeline/menu during this prep pass. RoundTimer.registerBefore
  takes an explicit `enabled` flag rather than reading globals.config.options
  itself, matching framedata.lua's registerAfter(mo_enable_frame_data, ...)
  convention for the same reason.
]]

local MemoryMap = require './scripts/state/memory-map'

local RoundTimer = {}

RoundTimer.FROZEN_VALUE = 0x63

function RoundTimer.registerBefore(enabled)
	if enabled then
		memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.ROUND_TIMER, RoundTimer.FROZEN_VALUE)
	end
end

return RoundTimer
