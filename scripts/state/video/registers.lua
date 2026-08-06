--[[
  Pure decoders for the CPS-A / CPS-B video control words.

  NO memory access, NO globals, NO emulator. Everything here is
  `word in -> table/string out`, so a decode or a formatting bug is catchable
  offline by scripts/tests/video_registers_spec.lua. That split is deliberate
  and is the same one PhaseStrip.advantage_text uses: the only thing that has
  to be true on a real machine is the ADDRESSES, and those belong to
  scripts/state/memory-map.lua, not here.

  WHERE THE DECODE COMES FROM
  ---------------------------
  fbneo-rr `src/burn/drv/capcom/cps_draw.cpp` `Cps2Layers()`, plus the
  CPS_B_21_DEF register configuration at `cps_config.cpp:1437` which FBNeo
  applies to EVERY CPS2 game (`cps.cpp:2128`). That is the emulator's own
  decode of the same bits the hardware reads, so it is the authority for what
  a value MEANS -- see docs/cps2-hardware-registers.md for why CPS-1 register
  documentation applies to this game byte-for-byte.

    nCpsLcReg      = 0x66   -- CPS-B layer control      (shadow 0xFF8032)
    nCpsPalCtrlReg = 0x70   -- CPS-B palette control    (shadow 0xFF8034)
    CpsLayEn[1..3] = 0x02 / 0x04 / 0x08   -- scroll1 / scroll2 / scroll3

  LAYER CONTROL word (CPS-B 0x66):
    bit  1        SCROLL1 enable          (mask 0x02)
    bit  2        SCROLL2 enable          (mask 0x04)
    bit  3        SCROLL3 enable          (mask 0x08)
    bits 7..6     layer id drawn BOTTOM   (most covered up)
    bits 9..8     next up
    bits 11..10   next up
    bits 13..12   layer id drawn TOP
  layer id: 0 = OBJ (sprites), 1 = SCROLL1, 2 = SCROLL2, 3 = SCROLL3.

  Two consequences that are easy to get wrong and both are decoded here:

  * A REPEATED layer id is discarded, and it is the LOWER slot that loses.
    `CRP(a,b)` in Cps2Layers sets `Draw[b] = -1` when `Draw[a] == Draw[b]`,
    and it is always called with a > b. So `order` (what the bits say) and
    `drawn` (what actually reaches the screen) are different lists, and only
    `drawn` describes the picture.
  * SPRITES CANNOT BE DISABLED BY THIS WORD. `nDrawMask` starts at 1
    unconditionally; only the three scroll bits come from LayerCont. The OBJ
    id appearing in the order slots decides WHERE sprites sit in the priority
    stack, not whether they draw. See scripts/state/video/layers.lua.

  LAYER-vs-SPRITE PRIORITY word (CPS2-only register 0x400004, shadow 0xFF803A):
    nibble 3 (bits 15..12) -> SCROLL3 threshold
    nibble 2 (bits 11..8)  -> SCROLL2 threshold
    nibble 1 (bits 7..4)   -> SCROLL1 threshold
    OBJ's own entry is hardcoded 0 by FBNeo; the low nibble is unused here.
  Each is masked to 3 bits (`& 7`). A layer draws OVER every sprite whose own
  3-bit priority level is below the layer's threshold. This is why VSAV's 20
  software priority buckets collapse to 8 hardware levels.

  PALETTE CONTROL word (CPS-B 0x70): bits 0..5 enable palette pages
  obj / scroll1 / scroll2 / scroll3 / stars1 / stars2. CPS2 has no stars
  layers, so pages 4 and 5 are enabled-but-unused on this game.

  VIDEOCONTROL (CPS-A 0x22): bit 0 = rowscroll enable. VSAV uses rowscroll --
  FBNeo's comment on the mask it applies to the table address names this game.
]]

local Registers = {}

-- ---------------------------------------------------------------------
-- Vocabulary
-- ---------------------------------------------------------------------

Registers.OBJ      = 0
Registers.SCROLL1  = 1
Registers.SCROLL2  = 2
Registers.SCROLL3  = 3

-- Enable masks, from CPS_B_21_DEF. Keyed by layer id, so `nil` for OBJ is the
-- honest answer rather than 0: OBJ has no enable bit in this word at all.
Registers.ENABLE_BIT = { [1] = 0x02, [2] = 0x04, [3] = 0x08 }

Registers.LAYER_NAME = {
  [0] = "OBJ", [1] = "SCROLL1", [2] = "SCROLL2", [3] = "SCROLL3",
}

-- Tile size is fixed by the hardware, not by the game. Confirmed in
-- cps_scr.cpp: Cps2Scr1Draw steps by 8 and tags CTT_8X8 (palette page 0x20),
-- Cps2Scr3Draw steps by 32 (palette page 0x60); scroll2 is the 16x16 path.
Registers.LAYER_TILE = {
  [0] = "sprites", [1] = "8x8", [2] = "16x16", [3] = "32x32",
}

Registers.PALETTE_PAGE_NAME = {
  [0] = "obj", [1] = "scroll1", [2] = "scroll2", [3] = "scroll3",
  [4] = "stars1", [5] = "stars2",
}

-- ---------------------------------------------------------------------
-- Bit helpers (Lua 5.1: no bit library on the emulator side either)
-- ---------------------------------------------------------------------

local function band(a, b)
  local r, bit = 0, 1
  while bit <= a and bit <= b do
    if (a % (bit + bit)) >= bit and (b % (bit + bit)) >= bit then r = r + bit end
    bit = bit + bit
  end
  return r
end

local function rshift(v, n)
  return math.floor(v / (2 ^ n))
end

Registers.band = band

-- ---------------------------------------------------------------------
-- Layer control
-- ---------------------------------------------------------------------

-- Returns:
--   enabled  { [1]=bool, [2]=bool, [3]=bool }     scroll layers only
--   order    { bottom, .., top }                  four layer ids, as written
--   drawn    { bottom, .., top }                  after repeated ids are dropped
--   raw      the word back, unchanged
--
-- `drawn` is the one to believe. `order` is kept because a duplicated id is a
-- real thing to see in the panel -- it is how a game parks a layer.
function Registers.decode_layer_control(word)
  word = word or 0
  local order = {}
  for slot = 1, 4 do
    -- slot 1 = bottom = bits 7..6, then 9..8, 11..10, 13..12
    order[slot] = band(rshift(word, 4 + slot * 2), 3)
  end

  -- Repeated id: the HIGHER slot wins, the lower one is discarded.
  local drawn, seen = {}, {}
  for slot = 4, 1, -1 do
    local id = order[slot]
    if not seen[id] then
      seen[id] = true
      drawn[slot] = id
    end
  end

  return {
    raw     = word,
    enabled = {
      [1] = band(word, Registers.ENABLE_BIT[1]) ~= 0,
      [2] = band(word, Registers.ENABLE_BIT[2]) ~= 0,
      [3] = band(word, Registers.ENABLE_BIT[3]) ~= 0,
    },
    order = order,
    drawn = drawn,
  }
end

-- Pure edit: return `word` with the named scroll layers forced on or off.
-- Anything absent from `want` is left exactly as it was, so this composes.
-- `want.obj` is REFUSED rather than ignored, because silently accepting it
-- would read as "sprites got switched off" when nothing happened.
function Registers.with_layers(word, want)
  if want and want.obj ~= nil then
    return nil, "sprites (OBJ) have no enable bit in the layer-control word"
  end
  local out = word or 0
  local names = { scroll1 = 1, scroll2 = 2, scroll3 = 3 }
  for name, id in pairs(names) do
    local wanted = want and want[name]
    if wanted ~= nil then
      local mask = Registers.ENABLE_BIT[id]
      local on = band(out, mask) ~= 0
      if wanted and not on then out = out + mask end
      if (not wanted) and on then out = out - mask end
    end
  end
  return out
end

-- Fixed-width, panel-safe. "S1 S2 S3" with a disabled layer shown as "--".
function Registers.enable_text(word)
  local d = Registers.decode_layer_control(word)
  local parts = {}
  for id = 1, 3 do
    parts[#parts + 1] = d.enabled[id] and ("S" .. id) or "--"
  end
  return table.concat(parts, " ")
end

-- Bottom -> top, drawn layers only: "OBJ > SCROLL3 > SCROLL2 > SCROLL1".
function Registers.order_text(word)
  local d = Registers.decode_layer_control(word)
  local parts = {}
  for slot = 1, 4 do
    local id = d.drawn[slot]
    if id then parts[#parts + 1] = Registers.LAYER_NAME[id] end
  end
  return table.concat(parts, " > ")
end

-- ---------------------------------------------------------------------
-- Layer-vs-sprite priority (0x400004)
-- ---------------------------------------------------------------------

-- Keyed by LAYER ID, matching FBNeo's `Prio[Draw[i]]` indexing.
function Registers.decode_layer_priority(word)
  word = word or 0
  return {
    raw = word,
    [0] = 0,                              -- OBJ, hardcoded by FBNeo
    [1] = band(rshift(word, 4), 7),
    [2] = band(rshift(word, 8), 7),
    [3] = band(rshift(word, 12), 7),
  }
end

function Registers.priority_text(word)
  local p = Registers.decode_layer_priority(word)
  return ("S1=%d S2=%d S3=%d"):format(p[1], p[2], p[3])
end

-- ---------------------------------------------------------------------
-- Palette control (CPS-B 0x70) and videocontrol (CPS-A 0x22)
-- ---------------------------------------------------------------------

function Registers.decode_palette_control(word)
  word = word or 0
  local pages = {}
  for page = 0, 5 do
    pages[page] = band(rshift(word, page), 1) == 1
  end
  return { raw = word, pages = pages }
end

function Registers.palette_text(word)
  local d = Registers.decode_palette_control(word)
  local on = {}
  for page = 0, 5 do
    if d.pages[page] then on[#on + 1] = Registers.PALETTE_PAGE_NAME[page] end
  end
  if #on == 0 then return "none" end
  return table.concat(on, ",")
end

function Registers.decode_videocontrol(word)
  word = word or 0
  return { raw = word, rowscroll = band(word, 1) == 1 }
end

-- A register base word holds address >> 8: 0x9000 means 0x900000.
function Registers.base_address(word)
  return (word or 0) * 0x100
end

return Registers
