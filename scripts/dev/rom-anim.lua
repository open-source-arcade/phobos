--[[
  Walk an animation straight out of ROM, at runtime.

  WHY THIS EXISTS. anim-names.lua is generated offline and covers Demitri
  only, because generating it costs a Ghidra run per character. But the whole
  chain is decoded now, and the 68k program ROM is mapped into the address
  space the Lua memory.* functions already read -- so any character's
  animation can be walked live, with no database and no regeneration.

  That is what turns the explorer from a MONITOR into a BROWSER: you can look
  at Q-Bee's index 7 without Q-Bee being on screen, or in the game at all.

  THE CHAIN, all of it verified elsewhere and restated here because this
  module is the one place it is walked in Lua:

    animation address -> run of 24-byte frame records
      +0x04  longword -> sprite-list block
    sprite-list block
      +0x05  byte     -> piece count
      +0x06  longword -> arrangement table
      +0x0A  run of 4-byte piece descriptors: [tile#(word)][size][unused]
    arrangement table
      4 bytes per piece: [int16 x][int16 y]

  The reader is INJECTED rather than calling memory.* directly, so every
  decode rule here is testable in the plain runner against a fake ROM. The
  emulator is not needed to prove the arithmetic, only to supply the bytes.
]]

local RomAnim = {}

RomAnim.FRAME = 0x18

-- A reader bound to the emulator. Kept out of the decode functions so they
-- stay pure; pass your own to test.
function RomAnim.live_reader()
  return {
    u8  = function(a) return memory.readbyte(a) end,
    u16 = function(a) return memory.readword(a) end,
    u32 = function(a) return memory.readdword(a) end,
  }
end

local function s16(v) return v >= 0x8000 and v - 0x10000 or v end

--[[ One frame of an animation.

  Returns nil rather than a partial frame when anything reads implausibly.
  A frame assembled from a bad pointer looks like data and draws like
  garbage, and "no frame" is far easier to notice than "a wrong frame".
]]
function RomAnim.frame(rd, anim_addr, index)
  if not (rd and anim_addr and index and index >= 1) then return nil end
  local rec = anim_addr + (index - 1) * RomAnim.FRAME
  local ok, list = pcall(rd.u32, rec + 0x04)
  if not ok or not list or list == 0 then return nil end

  -- The sprite-list block must be in the program ROM. A pointer outside it
  -- means the animation address was wrong, and reading on would invent a
  -- frame out of whatever happened to be there.
  if list < 0x1000 or list > 0x3FFFFF then return nil end

  local okc, count = pcall(rd.u8, list + 0x05)
  if not okc or not count or count == 0 or count > 32 then
    -- count 0 is legitimate -- some frames draw nothing -- but there is no
    -- frame to return, and >32 is past the documented maximum.
    return { list = list, tiles = {}, sizes = {}, at = {}, empty = true }
  end

  local oka, arr = pcall(rd.u32, list + 0x06)
  arr = (oka and arr and arr > 0x1000 and arr <= 0x3FFFFF) and arr or nil

  local tiles, sizes, at = {}, {}, {}
  for i = 0, count - 1 do
    local okt, tile = pcall(rd.u16, list + 0x0A + i * 4)
    local oks, size = pcall(rd.u8,  list + 0x0A + i * 4 + 2)
    if not (okt and oks) then return nil end
    tiles[i + 1], sizes[i + 1] = tile, size
    if arr then
      local okx, x = pcall(rd.u16, arr + i * 4)
      local oky, y = pcall(rd.u16, arr + i * 4 + 2)
      if okx and oky then at[i + 1] = { s16(x), s16(y) } end
    end
  end
  return { list = list, tiles = tiles, sizes = sizes, at = at, count = count }
end

--[[ How many frames an animation has.

  There is no length field, so this walks until a record stops looking like
  one. A frame record's +0x04 is a sprite-list pointer into the program ROM;
  the first record whose pointer is not is the end.

  Capped, because a bad start address would otherwise walk forever. The cap
  is generous -- the longest annotated Demitri animation is 41 frames -- and
  hitting it is reported rather than silently truncating.
]]
RomAnim.MAX_FRAMES = 64

function RomAnim.length(rd, anim_addr)
  if not (rd and anim_addr) then return 0, false end
  for i = 1, RomAnim.MAX_FRAMES do
    local rec = anim_addr + (i - 1) * RomAnim.FRAME
    local ok, list = pcall(rd.u32, rec + 0x04)
    if not ok or not list or list < 0x1000 or list > 0x3FFFFF then
      return i - 1, false
    end
  end
  return RomAnim.MAX_FRAMES, true   -- capped: length is at least this
end

return RomAnim
