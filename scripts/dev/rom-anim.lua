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
      +0x01  byte     -> flags; 0x40 loops, 0x80 stops. THE END OF THE BLOCK,
                         and anim-block.lua owns that rule -- see length().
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

-- THE TERMINATOR RULE IS NOT DEFINED HERE. anim-block.lua owns how an
-- animation block ends, and CLAUDE.md's inventory names it as the owner; this
-- module reads its flags and constants rather than keeping a second copy.
local AnimBlock = require 'scripts.state.anim-block'

local RomAnim = {}

RomAnim.FRAME = 0x18

-- Generous, and NOT fitted to what has been seen. Jedah has 42-piece frames
-- while the earlier documented range was 1..32, which was a sample from two
-- characters. A block declaring more than this is garbage, not a big sprite:
-- 255 pieces would be 4KB of descriptors.
RomAnim.MAX_PIECES = 64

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
--[[ VALIDATE THE HEADER, not the piece count.

  Every sprite-list block starts with the word 0x0002. That is a far stronger
  check than a count threshold, and the threshold was wrong twice over:

    * it rejected JEDAH, whose frames legitimately have 42 pieces. The
      "1..32" range in animation-pipeline.json was OBSERVED on Demitri and
      Morrigan over 3000 frames -- a sample, not a limit, and treating it as
      one silently lost a character.
    * it accepted HYPER ZABEL's index 28, which is not an animation at all:
      header 0x6FBA, type byte 0x01, and a "pointer" of 0x6C36 into the code
      region. A count of 188 there was garbage that happened to be a byte.

  So the header decides whether this is a sprite-list, and the count is then
  trusted within a generous sanity bound rather than a fitted one.

  ONE COPY OF THIS TEST, because `frame` and `length` both need it and a
  second copy is a second thing to get wrong. Returns the sprite-list address
  or nil.

  [MEASURED 2026-08-07] The generator behind anim-names.lua does NOT apply
  this test, and it costs exactly two frames: Demon_Billion_2 (0x12FF4A) and
  Dash_Disappear? (0x13333C) both carry +0x04 = 0x00134B08, which is two
  bytes inside another animation's frame record and reads header 0x000A. The
  database took the byte at +0x05 anyway and recorded 33 pieces of nothing.
  This returns nil for both. -> scripts/probes/anim/verify_anim_viewers_agree.lua
]]
local function sprite_list_at(rd, rec)
  local ok, list = pcall(rd.u32, rec + 0x04)
  if not ok or not list or list == 0 then return nil end
  -- The sprite-list block must be in the program ROM. A pointer outside it
  -- means the animation address was wrong, and reading on would invent a
  -- frame out of whatever happened to be there.
  if list < 0x1000 or list > 0x3FFFFF then return nil end
  local okh, header = pcall(rd.u16, list + 0x00)
  if not okh or header ~= 0x0002 then return nil end
  return list
end

function RomAnim.frame(rd, anim_addr, index)
  if not (rd and anim_addr and index and index >= 1) then return nil end
  local rec = anim_addr + (index - 1) * RomAnim.FRAME
  local list = sprite_list_at(rd, rec)
  if not list then return nil end

  local okc, count = pcall(rd.u8, list + 0x05)
  if not okc or not count then return nil end
  if count == 0 then
    -- Legitimate: two of Demitri's blocks genuinely declare zero pieces.
    return { list = list, tiles = {}, sizes = {}, at = {}, empty = true }
  end
  if count > RomAnim.MAX_PIECES then return nil end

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
  --[[ BOX IDS, straight out of the frame record.

    +0x0A is the ATTACK box id -- the same offset cps2-hitboxes reads from
    player+0x0A, and the record is evidently copied into the struct. It is
    00 on every frame of idle and walk, and non-zero only on attacking
    frames, which is what identifies it.

    +0x09 varies alongside it on attacks and is constant 01 on movement, so
    it is box-related too -- most likely a vulnerability id. Marked as
    UNCONFIRMED because "varies when attacks vary" is suggestive, not proof.

    +0x10 reads 0x7F on movement and 0x9F on attacks: a state flag, not a
    box.

    Demitri's 5HP reads 00 00 05 06 00 00 00 across its seven frames --
    two startup, two active, three recovery -- so the active window is
    readable from ROM without playing the move.
  ]]
  local okb, atk = pcall(rd.u8, rec + 0x0A)
  local okv, vuln = pcall(rd.u8, rec + 0x09)
  local okf, flag = pcall(rd.u8, rec + 0x10)

  return { list = list, tiles = tiles, sizes = sizes, at = at, count = count,
           attack_id = okb and atk or nil,
           vuln_id = okv and vuln or nil,
           state_flag = okf and flag or nil }
end

--[[ How many frames an animation has. TWO RULES, AND THEY ARE NOT THE SAME.

  THE TERMINATOR IS THE ANSWER, and it is anim-block.lua's: the flags byte at
  record +0x01 carries 0x40 (loop back) or 0x80 (stop), and that frame is the
  last one. Nothing else ends a block.

  THIS USED TO WALK UNTIL A RECORD "STOPPED LOOKING LIKE ONE" -- until +0x04
  was no longer a 0x0002-headed sprite-list pointer -- and that is not a
  terminator, it is a validity test. Animations sit back-to-back in ROM, so
  the record after the end of one is the first record of the NEXT, which
  passes the validity test perfectly and the walk sails straight through.

  [MEASURED 2026-08-07, scripts/probes/anim/verify_anim_viewers_agree.lua]
  Over Demitri's 111 annotated blocks the structural walk OVERRAN 77 of them.
  DE_crouch is 3 frames and it reported 60. That is the browser drawing four
  other moves as the tail of this one, with a frame counter to match, and
  nothing on screen would say so.

  THE VALIDITY TEST STAYS, as a guard rather than as the rule. A garbage
  start address has garbage flags too, so a terminator bit would turn up
  within a frame or two and report a short, plausible, entirely invented
  animation. So the walk stops at whichever comes first: the terminator, or a
  record that is not a record. Hyper Zabel's index 28 is the case that needs
  it -- header 0x6FBA, not an animation at all.

  Capped, because neither test fires on a sufficiently unlucky address. The
  cap is generous -- the longest annotated Demitri animation is 41 frames --
  and hitting it is reported rather than silently truncating.

  Returns  frames, capped, terminator   where terminator is AnimBlock's
  FLAG_END (0x40) / FLAG_GOTO (0x80), or nil when the walk ended on the
  validity test or the cap. A caller that needs "is this a whole animation"
  must look at it: nil means the length is a floor, not a length -- and so
  does FLAG_GOTO, which is a jump to another block and not an end at all.
]]
RomAnim.MAX_FRAMES = 64

-- Is `rec` a frame record -- i.e. does +0x04 point at a 0x0002-headed
-- sprite-list block inside the program ROM? An in-range pointer is not
-- enough; the header is what decides.
function RomAnim.is_frame_record(rd, rec)
  if not (rd and rec) then return false end
  return sprite_list_at(rd, rec) ~= nil
end

function RomAnim.length(rd, anim_addr)
  if not (rd and anim_addr) then return 0, false, nil end
  for i = 1, RomAnim.MAX_FRAMES do
    local rec = anim_addr + (i - 1) * RomAnim.FRAME
    if not RomAnim.is_frame_record(rd, rec) then return i - 1, false, nil end

    local okf, flags = pcall(rd.u8, rec + AnimBlock.OFF.FLAGS)
    if okf and type(flags) == "number" then
      -- GOTO BEFORE END, and the order is load-bearing rather than
      -- stylistic -- see anim-block.lua: the ROM tests the byte's SIGN
      -- (`bmi` at 0x01506A) before the `btst #6`, so a frame carrying both
      -- bits jumps.
      if AnimBlock.band(flags, AnimBlock.FLAG_GOTO) ~= 0 then
        return i, false, AnimBlock.FLAG_GOTO
      end
      if AnimBlock.band(flags, AnimBlock.FLAG_END) ~= 0 then
        return i, false, AnimBlock.FLAG_END
      end
    end
  end
  return RomAnim.MAX_FRAMES, true, nil   -- capped: length is at least this
end

return RomAnim
