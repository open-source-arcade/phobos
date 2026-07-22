-- Shared positioning helpers for the dash/frame-trap trainer overlays,
-- which all need to flip sides based on which half of the screen P1 is on.

local MemoryMap = require './scripts/state/memory-map'

local Layout = {}

Layout.screen_midpoint = 41983616

-- `offset_x`/`trainer_1`'s branch is pre-existing dead code: `default_x_offset`
-- is never defined anywhere in this codebase (confirmed via grep), so
-- `offset_x` is always set to nil and then never read again below --
-- preserved as-is, not this pass's job to fix.
function Layout.base_x_calc(x_offset_left, x_offset_right, trainer_1, trainer_2, trainer_3, other_trainer_offset)
	local base_x = 0
	local offset_x = 0
	local x_location = memory.readdword(MemoryMap.addr(1, MemoryMap.Player.X_POS))

	if trainer_1 == true then
		offset_x = default_x_offset
	end

	if x_location < Layout.screen_midpoint then
		base_x = 335 - x_offset_right
	else
		base_x = 10 + x_offset_left
	end

	if  trainer_2 == true or trainer_3 == true then
		base_x = other_trainer_offset
	end

	return base_x
end

return Layout
