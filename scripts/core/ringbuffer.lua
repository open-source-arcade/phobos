--[[
  Bounded-history push for plain arrays.

  playerObject.lua had ~10 copy-pasted variants of "append to this table,
  evicting the oldest entry once it hits some fixed size" -- one per stat
  (dash length, jump-in frames, pushblock attempts, etc.), each with its
  own cap and its own subtly-different copy of the eviction logic.

  Deliberately NOT an object/metatable wrapper: these buffers are plain
  arrays consumed elsewhere (hud.lua, timers.lua) via #buffer, buffer[i],
  table.sort, and copytable() (a naive recursive deepcopy with no cycle
  detection -- a metatable with a self-referential __index, e.g.
  `RingBuffer.__index = RingBuffer`, would send it into infinite
  recursion the moment something did copytable(globals.stats.dash_length_frames)).
  Keeping buffers as plain tables with capacity passed explicitly avoids
  that trap entirely and keeps every existing consumer working unchanged.
]]

local RingBuffer = {}

-- Appends `value` to array `buffer`, evicting the oldest entry first once
-- `capacity` is reached.
function RingBuffer.push(buffer, capacity, value)
  if #buffer >= capacity then
    table.remove(buffer, 1)
  end
  table.insert(buffer, value)
end

return RingBuffer
