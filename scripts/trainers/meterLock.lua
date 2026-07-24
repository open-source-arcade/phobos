--[[
  Meter (super gauge) read/write + instant-refill lock, ported from
  peon2's fbneo-training-mode (games/vsav/vsav.lua's
  readPlayerOneMeter/writePlayerOneMeter/instantMeter -- see
  https://github.com/peon2/fbneo-training-mode). Genuinely missing before
  this file: healthAndMeter.lua (this codebase's equivalent-purpose
  trainer) only handles health refill and Dark Force; there was no meter
  lock/instant-refill anywhere, and config.lua has no meter-related
  option at all (compare p1_infinite_df, which exists for Dark Force).

  Needed memory-map.lua's METER_STOCKS (P1_BASE/P2_BASE + 0x109), added
  alongside this file -- METER alone (+0x10A) is only the current stock's
  fill and under-reports total banked meter above 1 stock. See
  memory-map.lua's peon2 cross-check note (KNOWN_ISSUES #5).

  Follows healthAndMeter.lua's module shape (registerBefore reads/writes
  memory directly) but keeps its own toggle state on the module table
  instead of reading globals.config.options -- this is prep work, not
  wired into the live scripts/hooks/register-before.lua pipeline or
  scripts/config.lua's defaults yet (see project instructions). Once
  integrated, MeterLock.set_instant_refill(player, bool) is the seam a
  config option would drive, the same way p1_infinite_df already drives
  healthAndMeter.lua's Dark Force write today.
]]

local MemoryMap = require './scripts/state/memory-map'

local MeterLock = {}

MeterLock.METER_BAR_MAX = 0x90 -- peon2's meterbarmax constant; matches METER's observed single-stock ceiling
MeterLock.METER_STOCK_MAX = 10 -- peon2's meterstockmax constant
MeterLock.METER_MAX = MeterLock.METER_BAR_MAX * MeterLock.METER_STOCK_MAX -- 1440, == 288 * 5 (5x max health, sanity-consistent with 10 stocks at super-gauge-per-stock granularity)

-- Pure: full continuous meter value from a (stocks, bar) pair.
function MeterLock.combine(stocks, bar)
	return stocks * MeterLock.METER_BAR_MAX + bar
end

-- Pure: (stocks, bar) pair for a full continuous meter value, clamped to
-- METER_MAX like peon2's writePlayerOneMeter/writePlayerTwoMeter.
function MeterLock.split(value)
	if value > MeterLock.METER_MAX then value = MeterLock.METER_MAX end
	if value < 0 then value = 0 end
	local bar = value % MeterLock.METER_BAR_MAX
	local stocks = (value - bar) / MeterLock.METER_BAR_MAX
	return stocks, bar
end

function MeterLock.read(player)
	local stocks = memory.readbyte(MemoryMap.addr(player, MemoryMap.Player.METER_STOCKS))
	local bar = memory.readword(MemoryMap.addr(player, MemoryMap.Player.METER))
	return MeterLock.combine(stocks, bar)
end

function MeterLock.write(player, value)
	local stocks, bar = MeterLock.split(value)
	memory.writeword(MemoryMap.addr(player, MemoryMap.Player.METER), bar)
	memory.writebyte(MemoryMap.addr(player, MemoryMap.Player.METER_STOCKS), stocks)
end

-- Per-player instant-refill toggle state, module-local (not
-- globals.config.options -- see file header).
local instant_refill = { [1] = false, [2] = false }

function MeterLock.set_instant_refill(player, enabled)
	instant_refill[player] = enabled and true or false
end

function MeterLock.get_instant_refill(player)
	return instant_refill[player]
end

-- Per-frame apply: if a player's instant-refill toggle is on, keep their
-- meter pinned at max. Mirrors instantMeter()'s unconditional-write shape
-- (no edge detection -- safe to call every frame).
function MeterLock.registerBefore()
	for _, player in ipairs({ 1, 2 }) do
		if instant_refill[player] then
			MeterLock.write(player, MeterLock.METER_MAX)
		end
	end
end

return MeterLock
