--[[
  Spec for scripts/dev/rom-anim.lua.

  The failure that matters: assembling a frame from a bad pointer. A frame
  built out of whatever happened to be at a wrong address looks like data and
  draws like garbage, and "a wrong frame" is far harder to notice than "no
  frame". Every guard here exists to make the bad case visibly absent rather
  than quietly present.

  Built from real bytes: the values are Demitri's 8jLP frame 1, verified
  48/48 against live capture.
]]

local H = require("harness")
local R = require("scripts.dev.rom-anim")

-- A fake ROM: address -> byte. Anything unmapped reads as an error, which is
-- what an out-of-range pointer should look like.
local function reader(mem)
  local function u8(a)
    local v = mem[a]
    if v == nil then error("unmapped " .. a) end
    return v
  end
  return {
    u8 = u8,
    u16 = function(a) return u8(a) * 256 + u8(a + 1) end,
    u32 = function(a) return u8(a) * 0x1000000 + u8(a+1) * 0x10000
                           + u8(a+2) * 256 + u8(a+3) end,
  }
end

local function put(mem, addr, bytes)
  for i, v in ipairs(bytes) do mem[addr + i - 1] = v end
end

-- One animation at 0x12DB8A whose frame 1 points at a sprite-list at
-- 0x1380E4, five pieces, arrangement at 0x301626.
local function demitri_8jlp()
  local mem = {}
  put(mem, 0x12DB8A, {0x07,0x00,0x00,0x00, 0x00,0x13,0x80,0xE4})  -- +0x04 -> list
  put(mem, 0x1380E4, {0x00,0x02,0x00,0x0C,0x00,0x05, 0x00,0x30,0x16,0x26})
  -- five 4-byte descriptors at +0x0A
  put(mem, 0x1380E4 + 0x0A, {
    0x4F,0x82,0x00,0x00,  0x4F,0x77,0x33,0x00,  0x4F,0x7E,0x01,0x00,
    0x4F,0x80,0x01,0x00,  0x4F,0x7B,0x30,0x00,
  })
  -- arrangement: signed (x, y) per piece
  put(mem, 0x301626, {
    0xFF,0xDF,0xFF,0x95,  0xFF,0xDF,0xFF,0xA5,  0xFF,0xFF,0xFF,0x95,
    0xFF,0xFF,0xFF,0xE5,  0x00,0x1F,0xFF,0x95,
  })
  return mem
end

H.test("rom anim: walks a real frame out of ROM bytes", function()
  local f = R.frame(reader(demitri_8jlp()), 0x12DB8A, 1)
  H.assert.eq(f ~= nil, true)
  H.assert.eq(f.list, 0x1380E4, "followed +0x04 to the sprite-list block")
  H.assert.eq(f.count, 5, "piece count from +0x05")
  H.assert.eq(f.tiles[1], 0x4F82)
  H.assert.eq(f.sizes[2], 0x33, "4x4 piece")
  H.assert.eq(f.at[1][1], -33, "arrangement X, signed")
  H.assert.eq(f.at[1][2], -107, "arrangement Y, signed")
  H.assert.eq(f.at[5][1], 31, "positive X survives the sign decode")
end)

H.test("rom anim: a sprite-list pointer outside the ROM yields no frame", function()
  local mem = demitri_8jlp()
  put(mem, 0x12DB8A + 0x04, {0x00,0xFF,0x00,0x00})   -- 0xFF0000, past the ROM
  H.assert.eq(R.frame(reader(mem), 0x12DB8A, 1), nil,
    "a frame built from a bad pointer is worse than no frame")
end)

H.test("rom anim: a null sprite-list yields no frame", function()
  local mem = demitri_8jlp()
  put(mem, 0x12DB8A + 0x04, {0,0,0,0})
  H.assert.eq(R.frame(reader(mem), 0x12DB8A, 1), nil)
end)

H.test("rom anim: a zero piece count is a real frame that draws nothing", function()
  local mem = demitri_8jlp()
  mem[0x1380E4 + 0x05] = 0
  local f = R.frame(reader(mem), 0x12DB8A, 1)
  H.assert.eq(f ~= nil, true, "not an error -- two Demitri blocks genuinely do this")
  H.assert.eq(f.empty, true)
  H.assert.eq(#f.tiles, 0)
end)

H.test("rom anim: an absurd piece count is refused, not trusted", function()
  local mem = demitri_8jlp()
  mem[0x1380E4 + 0x05] = 200        -- past any real block
  H.assert.eq(R.frame(reader(mem), 0x12DB8A, 1), nil,
    "reading 200 descriptors would invent a sprite out of 4KB of whatever")
end)

H.test("rom anim: a missing arrangement still yields tiles", function()
  local mem = demitri_8jlp()
  put(mem, 0x1380E4 + 0x06, {0,0,0,0})   -- no arrangement pointer
  local f = R.frame(reader(mem), 0x12DB8A, 1)
  H.assert.eq(#f.tiles, 5, "the pieces are still known")
  H.assert.eq(f.at[1], nil, "their positions are simply absent")
end)

H.test("rom anim: length walks until the records stop looking like records", function()
  local mem = demitri_8jlp()
  -- a second frame, then garbage
  put(mem, 0x12DB8A + 0x18 + 0x04, {0x00,0x13,0x80,0xE4})
  put(mem, 0x12DB8A + 0x30 + 0x04, {0x00,0x00,0x00,0x00})
  local n, capped = R.length(reader(mem), 0x12DB8A)
  H.assert.eq(n, 2, "two frames before the terminator")
  H.assert.eq(capped, false)
end)

H.test("rom anim: an endless walk is capped and SAYS it was capped", function()
  local mem = demitri_8jlp()   -- gives a real block at 0x1380E4 to point at
  -- every record points at a valid-looking list, forever
  for i = 0, R.MAX_FRAMES do
    put(mem, 0x100000 + i * 0x18 + 0x04, {0x00,0x13,0x80,0xE4})
  end
  local n, capped = R.length(reader(mem), 0x100000)
  H.assert.eq(n, R.MAX_FRAMES)
  H.assert.eq(capped, true,
    "a bad start address must not silently report a plausible length")
end)

--[[ The header, not the piece count, decides what is a sprite-list.

  The count threshold was wrong in both directions: it rejected Jedah, whose
  frames legitimately carry 42 pieces, and accepted Hyper Zabel's index 28,
  which is not an animation at all. "1..32" was observed on two characters
  and treated as a limit.
]]
H.test("rom anim: a 42-piece frame is accepted (Jedah is real)", function()
  local mem = demitri_8jlp()
  mem[0x1380E4 + 0x05] = 42
  for i = 5, 41 do
    put(mem, 0x1380E4 + 0x0A + i * 4, {0x40, 0x00, 0x00, 0x00})
    put(mem, 0x301626 + i * 4, {0x00, 0x00, 0x00, 0x00})
  end
  local f = R.frame(reader(mem), 0x12DB8A, 1)
  H.assert.eq(f ~= nil, true, "past the old 32 threshold, and legitimate")
  H.assert.eq(#f.tiles, 42)
end)

H.test("rom anim: a block without the 0x0002 header is refused", function()
  -- Hyper Zabel index 28: header 0x6FBA, and a piece count of 188 that is
  -- just whatever byte happened to be there.
  local mem = demitri_8jlp()
  put(mem, 0x1380E4, {0x6F, 0xBA})
  mem[0x1380E4 + 0x05] = 188
  H.assert.eq(R.frame(reader(mem), 0x12DB8A, 1), nil,
    "an in-range pointer is not enough -- the header decides")
end)

--[[ THE TERMINATOR ENDS THE BLOCK, NOT THE VALIDITY TEST.

  The failure that matters, and it was live for months: animations sit
  back-to-back in ROM, so the record after the last one is the FIRST record of
  the next animation -- a perfectly valid record. A walk that stops only when
  a record stops looking like a record therefore never stops at the end of the
  move; it runs into the neighbour.

  [MEASURED 2026-08-07, verify_anim_viewers_agree.lua] 77 of Demitri's 111
  annotated blocks overran. DE_crouch is 3 frames and reported 60 -- four
  other moves shown as the tail of this one, with a frame counter agreeing.
]]
local function two_back_to_back()
  local mem = demitri_8jlp()
  -- Animation A: two frames, the second carrying 0x80 (stop).
  put(mem, 0x12DB8A + 0x18, {0x04, 0x80, 0x00, 0x00, 0x00, 0x13, 0x80, 0xE4})
  -- Animation B starts IMMEDIATELY after, with no gap and nothing invalid.
  for i = 0, 3 do
    put(mem, 0x12DB8A + 0x30 + i * 0x18,
        {0x05, 0x00, 0x00, 0x00, 0x00, 0x13, 0x80, 0xE4})
  end
  return mem
end

H.test("rom anim: the 0x80 terminator ends the walk, not the next bad record", function()
  local n, capped, term = R.length(reader(two_back_to_back()), 0x12DB8A)
  H.assert.eq(n, 2, "two frames -- the record after them is the NEXT animation")
  H.assert.eq(capped, false)
  H.assert.eq(term, 0x80, "and it says which terminator stopped it")
end)

H.test("rom anim: the 0x40 loop terminator ends the walk too, and counts", function()
  local mem = two_back_to_back()
  mem[0x12DB8A + 0x18 + 0x01] = 0x40
  local n, _, term = R.length(reader(mem), 0x12DB8A)
  H.assert.eq(n, 2, "a loop-back frame is the last frame of the block")
  H.assert.eq(term, 0x40)
end)

H.test("rom anim: a frame carrying BOTH bits stops rather than looping", function()
  -- anim-block.lua: the handler tests the byte's SIGN, and 0xC0 is negative.
  local mem = two_back_to_back()
  mem[0x12DB8A + 0x18 + 0x01] = 0xC0
  local _, _, term = R.length(reader(mem), 0x12DB8A)
  H.assert.eq(term, 0x80, "0x40 tested first would keep walking past the end")
end)

H.test("rom anim: the validity test still wins over a garbage terminator", function()
  -- A wrong start address has garbage flags too, so a terminator bit turns up
  -- within a frame or two and would report a short, plausible, invented
  -- animation. The record has to BE a record first.
  local mem = demitri_8jlp()
  put(mem, 0x12DB8A, {0x07, 0x80, 0x00, 0x00, 0x00, 0x6F, 0xBA, 0x00})
  local n, _, term = R.length(reader(mem), 0x12DB8A)
  H.assert.eq(n, 0, "not a frame record, so there is no frame 1 to terminate")
  H.assert.eq(term, nil, "and no terminator is claimed")
end)

H.test("rom anim: a walk that ends on the cap or the guard reports NO terminator", function()
  -- nil is not the same as 0x40/0x80: it means the length is a FLOOR. A
  -- caller that treats it as a length has a truncated animation and no sign.
  local mem = demitri_8jlp()
  put(mem, 0x12DB8A + 0x18 + 0x04, {0x00, 0x13, 0x80, 0xE4})
  put(mem, 0x12DB8A + 0x30 + 0x04, {0x00, 0x00, 0x00, 0x00})
  local n, capped, term = R.length(reader(mem), 0x12DB8A)
  H.assert.eq(n, 2)
  H.assert.eq(capped, false)
  H.assert.eq(term, nil, "ended on the guard, so the length is a floor")
end)

H.test("rom anim: length stops where the blocks stop being blocks", function()
  local mem = demitri_8jlp()
  put(mem, 0x12DB8A + 0x18 + 0x04, {0x00,0x13,0x80,0xE4})   -- valid
  put(mem, 0x12DB8A + 0x30 + 0x04, {0x00,0x20,0x00,0x00})   -- in range...
  put(mem, 0x200000, {0xFF, 0xFF})                          -- ...but not a block
  local n = R.length(reader(mem), 0x12DB8A)
  H.assert.eq(n, 2, "an in-range pointer to a non-block ends the walk")
end)

--[[ Box ids in the frame record.

  +0x0A is the attack box id -- the same offset cps2-hitboxes reads from
  player+0x0A. It is 00 on every frame of idle and walk and non-zero only on
  attacking frames, which is what identifies it. +0x09 varies alongside it and
  is constant on movement, so it is box-related; called a vulnerability id
  here, unconfirmed.

  Demitri's 5HP reads 00 00 05 06 00 00 00 across seven frames -- two startup,
  two active, three recovery, without performing the move.
]]
H.test("rom anim: the attack box id comes out of the frame record", function()
  local mem = demitri_8jlp()
  mem[0x12DB8A + 0x0A] = 5      -- attack box 5
  mem[0x12DB8A + 0x09] = 8
  mem[0x12DB8A + 0x10] = 0x9F
  local f = R.frame(reader(mem), 0x12DB8A, 1)
  H.assert.eq(f.attack_id, 5, "+0x0A is the attack box")
  H.assert.eq(f.vuln_id, 8, "+0x09 alongside it")
  H.assert.eq(f.state_flag, 0x9F, "+0x10 is 0x9F on attacks, 0x7F on movement")
end)

H.test("rom anim: an idle frame reports no attack box", function()
  local mem = demitri_8jlp()
  mem[0x12DB8A + 0x0A] = 0
  mem[0x12DB8A + 0x09] = 1
  mem[0x12DB8A + 0x10] = 0x7F
  local f = R.frame(reader(mem), 0x12DB8A, 1)
  H.assert.eq(f.attack_id, 0, "zero means no box, and must not read as absent")
  H.assert.eq(f.state_flag, 0x7F)
end)
