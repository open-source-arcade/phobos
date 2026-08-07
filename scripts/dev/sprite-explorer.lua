--[[
  ImGui panel for exploring sprites against the animation database.

  The chain it makes visible, per frame:

      0xFF841C (P1) / 0xFF8C1C (P2)   live animation cursor, +0x18 per frame
        -> anim-names.lua block         the MOVE, and which frame of it
        -> frame.list                   the sprite-list block that draws it
        -> frame.tiles / frame.sizes    the pieces, straight from ROM

  WHAT MAKES THIS A CHECK AND NOT JUST A VIEW. The database is derived from
  ROM, and cps_obj_tap reports what the hardware was actually handed. Those
  are two independent sources for the same frame, so agreeing is evidence and
  disagreeing is a bug worth chasing. The panel computes the overlap every
  tick and shows it, rather than displaying the database alone and inviting
  you to assume it is right.

  THE PAGE PROBLEM. Tiles in the database are page-less 16-bit numbers; what
  objtap reports is `page + tile`, where the page is two bits of the
  object-table entry ((w1 & 0x6000) << 3) and is PER-CHARACTER -- Demitri
  renders in 0x30000, Morrigan in 0x00000. It is not in the player struct, so
  it cannot be read; resolve_page() recovers it by scoring all four
  candidates against what is on screen. A wrong page scores ~0, so this is
  decisive rather than a tie-break.

  Draws only. Every value is passed in and the maths lives in pure functions,
  so the panel can be exercised against the fake emulator's imgui stub.
]]

local SpriteExplorer = {}

local WHITE = { 220, 220, 220, 255 }
local DIM   = { 150, 155, 160, 255 }
local HOT   = { 255, 200,  87, 255 }   -- changed this tick
local GREEN = { 143, 227, 136, 255 }   -- database tile confirmed on screen
local RED   = { 255, 107, 107, 255 }   -- database tile NOT on screen

SpriteExplorer.PAGES = { 0x00000, 0x10000, 0x20000, 0x30000 }

--[[ Everything cps_obj_tap reported this tick, as a list.

  Both viewers walked objtap.count()/objtap.get(i) themselves and the two
  copies had already drifted -- the live one enables the tap and degrades to
  an empty list when the binding is absent, the browser assumed both existed
  and would have thrown on an older build. One copy, one behaviour.

  Returns an empty list, never nil: "nothing on screen" and "no tap" are
  distinguishable through SpriteExplorer.tap_ok, and every caller here treats
  an empty list the same way anyway.
]]
SpriteExplorer.tap_ok = false

function SpriteExplorer.enable_tap()
  if objtap and objtap.enable then
    SpriteExplorer.tap_ok = pcall(objtap.enable, 1) and true or false
  else
    SpriteExplorer.tap_ok = false
  end
  return SpriteExplorer.tap_ok
end

function SpriteExplorer.objects()
  if not (objtap and objtap.count and objtap.get) then return {} end
  local ok, n = pcall(objtap.count)
  if not ok or not n then return {} end
  local out = {}
  for i = 0, n - 1 do
    local oko, o = pcall(objtap.get, i)
    if oko and o then out[#out + 1] = o end
  end
  return out
end

-- Set of tiles objtap reported this tick, as a lookup.
function SpriteExplorer.screen_tiles(objects)
  local set = {}
  for _, o in ipairs(objects or {}) do
    if o.tile then set[o.tile] = (set[o.tile] or 0) + 1 end
  end
  return set
end

--[[ Which 64K page this character's tiles are being drawn from.

  Scores each candidate by how many of the frame's page-less tiles appear on
  screen once that page is added. Returns page, hits, total. A tie or a total
  miss returns nil rather than the first candidate -- guessing a page silently
  attributes another character's sprites to this one.
]]
function SpriteExplorer.resolve_page(tiles, screen)
  if not tiles or #tiles == 0 then return nil, 0, 0 end
  local best, best_hits, tied = nil, 0, false
  for _, page in ipairs(SpriteExplorer.PAGES) do
    local hits = 0
    for _, t in ipairs(tiles) do
      if screen[page + t] then hits = hits + 1 end
    end
    if hits > best_hits then
      best, best_hits, tied = page, hits, false
    elseif hits == best_hits and hits > 0 then
      tied = true
    end
  end
  if best_hits == 0 or tied then return nil, best_hits, #tiles end
  return best, best_hits, #tiles
end

-- Per-tile agreement between the database and the screen, for the chosen page.
function SpriteExplorer.compare(tiles, sizes, page, screen)
  local rows = {}
  for i, t in ipairs(tiles or {}) do
    local on = page ~= nil and screen[page + t] ~= nil
    rows[#rows + 1] = {
      tile = t,
      size = (sizes or {})[i],
      drawn = on,
      resolved = page and (page + t) or nil,
    }
  end
  return rows
end

-- ((h-1) << 4) | (w-1), in 16x16 tiles -- the object-table size encoding.
-- Arithmetic rather than bit.band: this is Lua 5.1 and `bit` only exists
-- inside the emulator, so the module would stop being testable in the plain
-- runner. Same reason frameskip.lua uses `%` for its masks.
function SpriteExplorer.dims(size)
  if not size then return nil end
  return (size % 16) + 1, (math.floor(size / 16) % 16) + 1
end

--[[ A FIXED LINE BUDGET.

  Piece counts run from 1 to 32 across frames, and the diagnostic lines come
  and go with the state, so a panel that draws only what it has changes height
  every tick. The result jitters under the "page" line and is unreadable while
  the game is moving -- which is precisely when you are watching it.

  The binding has no BeginChild, Dummy or SetCursorPos, so a scrolling region
  is not available. Instead every path through draw() emits exactly
  HEADER_LINES + ROWS lines, padding with blanks. Constant height, no jitter.
]]
SpriteExplorer.ROWS = 16          -- piece rows; the rest fold into "+N more"
SpriteExplorer.HEADER_LINES = 7

--[[ SPRITES, ANNOTATED -- rather than numbers with the sprite somewhere else.

  tilegfx.tile(n, pal) returns a decoded gfx-ROM tile as a GD string and
  imgui.Image draws it, so each piece is shown as the pixels it actually is,
  with its tile number and match status as the annotation.

  WHY THIS IS A LIST OF PIECES AND NOT ONE COMPOSITED SPRITE. A piece
  descriptor carries the tile number and the size in 16x16 tiles, but NOT
  where the piece sits relative to the others. That arrangement lives behind
  the sprite-list block's +0x06 pointer (~0x2Fxxxx), the last undecoded field
  in the chain. So each piece is drawn correctly on its own and listed in
  order, rather than assembled into a plausible-looking composite from a
  layout nobody has decoded. A wrong composite would be harder to spot than
  an honest list.

  A piece of w x h tiles does occupy consecutive tile numbers, so its own
  grid is drawable; only the between-piece offsets are missing.
]]
SpriteExplorer.SCALE = 2                 -- 16x16 is unreadably small at 1:1

--[[ Why the tile cap is low, and why the LABEL comes first.

  The first version drew images then the label. Every row began with a
  different number of images, so the text column landed at a different x on
  every row -- and, because piece counts and sizes change as the animation
  advances, at a different x every FRAME. The table looked like it was
  vibrating.

  Two fixes, both about giving the eye something that stays put: the label is
  drawn first at a fixed width so the left column is a stable ruler, and the
  tile cap is low so row widths stay within a narrow band instead of ranging
  from one tile to twelve. A piece wider than the cap says so in its label
  rather than growing the row.
]]
SpriteExplorer.MAX_TILES_PER_PIECE = 4

-- Biggest piece count seen this session; the table is sized to it. Grows
-- only, so the panel settles rather than oscillating. ROWS is the ceiling.
SpriteExplorer.high_water = 0

-- Fraction of a frame's pieces that must be on screen before its observed
-- positions are trusted. Below this the screen is almost certainly showing a
-- different frame, and the matches are coincidences of shared tile numbers.
SpriteExplorer.CORROBORATION = 0.75

--[[ Largest the composite may be DRAWN, in panel pixels.

  Rendering at a fixed 2x turned a 128x224 canvas into 256x448 of panel, which
  pushed the piece table entirely below the window -- the table looked broken
  when it was simply off-screen. The composite is the headline, but it must
  not consume the panel: it now scales to fit this box, down to 1:1 and below
  if the sprite is large.
]]
SpriteExplorer.MAX_DRAW_H = 176
SpriteExplorer.MAX_DRAW_W = 240

-- Canvas sizes are rounded up to this, so small frame-to-frame differences
-- in extent do not resize the box while real changes of scale still do.
SpriteExplorer.QUANTUM = 32

-- Display size for a composite of w x h, never exceeding the box above.
function SpriteExplorer.draw_size(w, h)
  if not (w and h) or w <= 0 or h <= 0 then return 0, 0 end
  local scale = math.min(SpriteExplorer.MAX_DRAW_W / w,
                         SpriteExplorer.MAX_DRAW_H / h, 2)
  if scale < 0.25 then scale = 0.25 end
  return math.floor(w * scale), math.floor(h * scale)
end

-- True when the emulator is new enough to draw tiles at all. Older builds
-- have neither binding, and the panel must degrade to the numeric list
-- rather than render nothing.
function SpriteExplorer.can_draw_tiles()
  return tilegfx ~= nil and tilegfx.tile ~= nil and imgui.Image ~= nil
end

--[[ A placeholder tile, so every row occupies the same slots.

  Rows with fewer tiles than the cap used to be short, which let the grid
  reflow horizontally as pieces changed. Filling the gap with a visible-but-
  quiet slot keeps every row the same width and height, so only the CONTENT
  changes between frames, not the layout.

  Built here as a GD string rather than asking the emulator for one: it is a
  fixed 16x16 image, and the format is eleven bytes of header plus four bytes
  a pixel. gd alpha is 0-127 and INVERTED (0 opaque, 127 transparent), so 100
  is faint. Cached because it never changes and a panel redraws at 60fps.
]]
local TRANSPARENT_PX = string.char(127, 0, 0, 0)
local DOT_PX         = string.char(100, 90, 90, 105)

--[[ The backdrop pattern, shared by the empty slots and the composite.

  One function so the two cannot drift apart: an empty slot in the piece
  table and the empty space inside an assembled sprite are the same idea, and
  should read the same. It also gives the composite a 16x16 grid, which is
  genuinely useful rather than decorative -- you can see which tile cell each
  part of the sprite came from, and where a piece's bounding box ends.

  Faint dotted CELL EDGES, transparent interior. Coordinates are absolute, so
  the grid lines up across a whole composite instead of restarting per piece.
]]
--[[ A distinct colour per piece index, so the composite can be READ.

  Without labels the assembled sprite is just pixels, and "the arm is in the
  wrong place" cannot be turned into "piece 5 is in the wrong place" -- which
  is the only form that leads anywhere. Each piece gets a border in its own
  colour in the composite, and the same colour on its row in the table, so
  the two views can be matched by eye.

  Twelve hues, walked in a wide step so adjacent indices are far apart in
  colour: neighbouring pieces are exactly the ones that need telling apart.
]]
local composite_cache = {}

local PIECE_HUES = {
  { 255, 96, 96 }, { 96, 200, 255 }, { 255, 210, 96 }, { 150, 255, 130 },
  { 220, 130, 255 }, { 255, 160, 80 }, { 120, 255, 220 }, { 255, 120, 190 },
  { 190, 190, 255 }, { 200, 255, 90 }, { 255, 255, 150 }, { 140, 220, 160 },
}

-- Drop every cached composite and the canvas size. Needed by the panel's
-- "clear data" button: stale images keyed by block would otherwise survive a
-- wipe and be drawn from offsets that no longer exist.
function SpriteExplorer.forget()
  composite_cache = {}
  SpriteExplorer.canvas_w, SpriteExplorer.canvas_h = 0, 0
  SpriteExplorer.high_water = 0
end

--[[ A piece's size in tiles -- from the OBJECT if we have it, else the ROM.

  The ROM size byte says how big the descriptor claims to be; objtap's bx/by
  say how big the object the hardware actually drew was. They should agree,
  and when they do it does not matter which is used. When they do NOT, the
  object is the authority: it is what produced the pixels on screen and the
  offsets we measured against.

  Using the ROM byte unconditionally meant a disagreement laid the tiles out
  in the wrong SHAPE -- a 2x2 rendered as a 4x1 strip puts every tile in the
  wrong place while all of them are present, which reads as "the pieces are
  all there, just in the wrong order".
]]
function SpriteExplorer.piece_dims(size_byte, obj)
  if obj and obj.bx and obj.by and obj.bx > 0 and obj.by > 0 then
    return obj.bx, obj.by
  end
  local w, h = SpriteExplorer.dims(size_byte)
  return w or 1, h or 1
end

-- True when the ROM descriptor and the drawn object disagree about size.
-- Worth surfacing rather than silently preferring one: a persistent
-- disagreement means the descriptor is being read wrongly.
function SpriteExplorer.size_disagrees(size_byte, obj)
  if not (obj and obj.bx and obj.by) then return false end
  local w, h = SpriteExplorer.dims(size_byte)
  return (w or 1) ~= obj.bx or (h or 1) ~= obj.by
end

function SpriteExplorer.piece_colour(i)
  local h = PIECE_HUES[((i - 1) % #PIECE_HUES) + 1]
  return { h[1], h[2], h[3], 255 }
end

local function grid_pixel(x, y)
  local ex, ey = x % 16, y % 16
  local edge = (ex == 0 or ey == 0 or ex == 15 or ey == 15)
  if edge and (x + y) % 4 == 0 then return DOT_PX end
  return TRANSPARENT_PX
end

local placeholder_gd = nil
function SpriteExplorer.placeholder()
  if placeholder_gd then return placeholder_gd end
  local b = { string.char(0xFF, 0xFE, 0, 16, 0, 16, 1, 0, 0, 0, 0) }
  for y = 0, 15 do
    for x = 0, 15 do b[#b + 1] = grid_pixel(x, y) end
  end
  placeholder_gd = table.concat(b)
  return placeholder_gd
end

--[[ Draws one piece, always occupying MAX_TILES_PER_PIECE slots.

  Returns true if any real tile was drawn. Padding with placeholders rather
  than stopping early is what keeps the table still: a 1x1 piece and a 3x4
  piece take the same room, so the rows below do not shift when the animation
  advances to a frame with differently-shaped pieces.
]]
function SpriteExplorer.draw_piece(tile, size, pal)
  if not SpriteExplorer.can_draw_tiles() then return false end
  local w, h = SpriteExplorer.dims(size)
  w, h = w or 1, h or 1
  local px = 16 * SpriteExplorer.SCALE
  local cap = SpriteExplorer.MAX_TILES_PER_PIECE
  local drawn_any, slots = false, 0

  for i = 0, w * h - 1 do
    if slots >= cap then break end
    -- Rows step by 16 and the column wraps in the low nibble -- see
    -- tile_at(). The obvious `tile + i` is wrong for any multi-tile piece.
    local col, row = i % w, math.floor(i / w)
    local ok, s = pcall(tilegfx.tile, SpriteExplorer.tile_at(tile, col, row), pal or 0)
    if ok and s then
      if slots > 0 then imgui.SameLine() end
      pcall(imgui.Image, s, px, px)
      drawn_any, slots = true, slots + 1
    end
  end

  -- Fill the rest of the row so its width is constant.
  local ph = SpriteExplorer.placeholder()
  while slots < cap do
    if slots > 0 then imgui.SameLine() end
    pcall(imgui.Image, ph, px, px)
    slots = slots + 1
  end
  return drawn_any
end

--[[ An empty row of the SAME HEIGHT as a real one.

  Padding used to be blank text lines. A text line is about 13px and an image
  row about 32, so a frame with three pieces and a frame with eleven produced
  panels of very different heights -- and everything below the panel moved
  every time the animation advanced. Fixed row COUNT is not enough; the rows
  have to be the same size.
]]
function SpriteExplorer.draw_empty_row()
  if not SpriteExplorer.can_draw_tiles() then
    imgui.Text(" ")
    return
  end
  local px = 16 * SpriteExplorer.SCALE
  local ph = SpriteExplorer.placeholder()
  imgui.Text("                            ")   -- matches the label column width
  for i = 1, SpriteExplorer.MAX_TILES_PER_PIECE do
    imgui.SameLine()
    pcall(imgui.Image, ph, px, px)
  end
end

--[[ The tile page, READ rather than inferred.

  resolve_page() scores all four candidates against what is on screen, which
  is what you must do with no access to the object table. But objtap exposes
  the raw object words, and the page is two bits of w1 -- cps_obj.cpp:476
  does `n |= (ps[1] & 0x6000) << 3`.

  So when a matching object is present the page can simply be read. Scoring
  stays as the fallback: it is needed when nothing on screen matches, which
  is exactly when a read would be impossible anyway.
]]
--[[ THE TILE PAGE, READ FROM RAM. No inference at all.

  SetPlayerGraphicsBank (0x0282B8) is four instructions:

      MOVEQ  #0,D0
      MOVE.B (A6+$0382),D0            D0 = CHAR_ID
      ADD.W  D0,D0                    x2, word table
      MOVE.W (PC,D0.W,$12),(A6+$0018) table 0x0282D4 -> player+0x18

  So player+0x18 holds a per-character graphics-bank word, and the page is
  (word & 0x6000) << 3. The table reads 6000 6000 0000 2000 6000 0000 4000...
  -- Demitri is CHAR_ID 1 -> 0x6000 -> page 0x30000; Morrigan is 5 -> 0x0000
  -> page 0x00000. Both confirmed against live captures.

  CORRECTS A RECORDED DEAD END. vsav-knowledge's animation-pipeline.json
  lists +0x18 as "NOT gfxbank -- meaning unknown", because Phase 3e read
  0x6000E000 there and judged it nonsense. That was a LONGWORD read of a WORD
  field: the top half is 0x6000, the bank itself. The original community
  label was right and the disproof was the bug.

  This replaces voting and scoring entirely. Those inferred the page from
  what happened to be on screen, and a single coincidental tile collision
  with another character could -- and did -- pick the wrong page, drawing
  her pixels at his coordinates.
]]
function SpriteExplorer.page_from_struct(gfx_bank_word)
  if type(gfx_bank_word) ~= "number" then return nil end
  -- (w & 0x6000) << 3, in Lua 5.1 arithmetic.
  return (gfx_bank_word % 0x8000 - gfx_bank_word % 0x2000) * 8
end

function SpriteExplorer.page_from_objects(tiles, objects)
  if not (tiles and objects) then return nil end
  local want = {}
  for _, t in ipairs(tiles) do want[t] = true end

  --[[ VOTE, do not take the first match.

    Taking the first object whose tile lined up picked a page off a single
    coincidence. Observed live: Demitri's DE_walk_backward resolved to page
    0x00000 -- Morrigan's -- because one of its sixteen tile numbers happened
    to collide with something she was drawing. The arrangement was then
    correct and the PIXELS were another character's, which no amount of right
    geometry can unscramble.

    So every object that could belong to this frame casts a vote for the page
    its own w1 declares, and the page with the most votes wins. A coincidence
    is one vote; a real match is most of the sprite. A tie, or a winner with
    a single vote and rivals, returns nil so the caller falls back to scoring
    rather than trusting a coin flip.
  ]]
  local votes = {}
  for _, o in ipairs(objects) do
    if o.tile and o.w1 then
      local page = (o.w1 % 0x8000 - o.w1 % 0x2000) * 8
      if want[o.tile - page] then votes[page] = (votes[page] or 0) + 1 end
    end
  end

  local best, best_n, second = nil, 0, 0
  for page, n in pairs(votes) do
    if n > best_n then best, second, best_n = page, best_n, n
    elseif n > second then second = n end
  end
  if not best then return nil end
  -- A single vote is a coincidence unless nothing contests it, and a tie is
  -- never decisive.
  if best_n == second then return nil end
  if best_n < 2 and second > 0 then return nil end
  return best, best_n
end

--[[ Where each piece actually SITS, taken from what was drawn.

  THE POINT. The sprite-list block gives each piece a tile and a size but not
  a position -- that arrangement is behind the undecoded +0x06 pointer. The
  hardware was handed positions though, and objtap reports them, so the
  layout can be OBSERVED even while it cannot be read from ROM.

  Two uses. It lets the panel show a real composite instead of a list. And it
  is the ground truth for decoding +0x06 at all: collect (frame, piece, dx,
  dy) across many frames and the arrangement format becomes fill-in-the-blank
  against known answers rather than a blind parse.

  Offsets are relative to the frame's own top-left, not the screen, so they
  are comparable across frames and screen positions. Pieces that were not
  drawn are absent rather than zero -- a missing piece is a fact, not an
  offset of (0,0).
]]
function SpriteExplorer.positions(tiles, page, objects, anchor)
  if not (tiles and page and objects) then return nil end
  anchor = anchor or 1
  local by_tile = {}
  for _, o in ipairs(objects) do
    if o.tile and not by_tile[o.tile] then by_tile[o.tile] = o end
  end

  -- ANCHOR ON A FIXED PIECE, not on the minimum of whatever was visible.
  --
  -- Offsets used to be relative to the min x/y across the pieces observed on
  -- that tick. Within one tick that is fine -- they all share a camera -- but
  -- different ticks see different subsets, so each tick produced offsets
  -- against a DIFFERENT origin. Merging those across visits scattered pieces
  -- that had each been measured correctly.
  --
  -- Anchoring on the same piece every time makes offsets comparable across
  -- ticks. If the anchor is not on screen, nothing is recorded: a partial
  -- observation against an unknown origin is worse than none, because it
  -- still looks like data.
  --[[ ANCHOR ON THE FIRST PIECE PRESENT, and say which it was.

    Anchoring rigidly on piece 1 loses a whole frame whenever piece 1 is not
    drawn. Measured: in a 56-tick capture of 8jLP, frame 4 (18 pieces)
    recorded NOTHING across all four of its ticks for exactly this reason,
    while frames whose piece 1 was present gave byte-identical offsets on
    every tick.

    So the anchor is the lowest-indexed piece actually on screen, and the
    index used is returned. Offsets are only comparable BETWEEN observations
    that share an anchor, so the caller must key its records by it -- rebasing
    two differently-anchored sets is possible but needs both anchors visible
    in one tick, which is a later problem than simply not losing the frame.
  ]]
  local a, anchor_used = nil, nil
  for i = anchor, #tiles do
    local o = by_tile[page + tiles[i]]
    if o and o.x and o.y then a, anchor_used = o, i break end
  end
  if not a then return nil end

  --[[ MATCHES MUST PROVE THEY BELONG TO THIS SPRITE.

    Matching on tile number alone binds to whatever object happens to carry
    that number -- another animation frame, the other player, scenery. It
    passed the corroboration check spuriously: the panel reported "5/5 pieces
    on screen" for a jumping punch while the character was plainly STANDING,
    and the recorded offsets then differed between two runs of the same
    frame. Frame-relative offsets must be identical every time, so differing
    ones are proof the matches were not measurements of the same thing.

    Two cheap tests, both from data objtap already gives:

      * same palette bank as the anchor. pal is clean per character within a
        match (confirmed 100% in the objtap work), so a piece wearing a
        different bank is not part of this character's sprite.
      * within a plausible sprite box of the anchor. A limb 200px away is
        not a limb.

    Rejected matches are dropped rather than recorded, and counted so the
    caller can say how many failed rather than silently reporting fewer.
  ]]
  local MAX_DX, MAX_DY = 160, 200

  --[[ REQUIRE CORROBORATION BEFORE BELIEVING ANY POSITION.

    A tile number is matched against whatever objtap reported, but the screen
    lags the logic state -- so on a transition the objects on screen belong to
    the PREVIOUS animation frame. A tile shared between the two frames then
    matches, and its position gets recorded as if it belonged to this frame.
    That is how a handful of pieces ended up scattered while the body
    assembled correctly: they were measured accurately, on the wrong frame.

    Observed live as "1/6 pieces on screen" while the composite still claimed
    6/6 placed. So a position is only trusted when MOST of the frame's pieces
    are present: if the screen really is showing this frame, nearly all of
    them should be.
  ]]
  local seen = 0
  for _, tl in ipairs(tiles) do
    if by_tile[page + tl] then seen = seen + 1 end
  end
  if #tiles > 1 and seen < math.ceil(#tiles * SpriteExplorer.CORROBORATION) then
    return nil, nil, nil, seen
  end

  local out, rejected = {}, 0
  for i, tl in ipairs(tiles) do
    local o = by_tile[page + tl]
    if o and o.x and o.y then
      local dx, dy = o.x - a.x, o.y - a.y
      local same_bank = (o.pal == nil or a.pal == nil or o.pal == a.pal)
      local near = math.abs(dx) <= MAX_DX and math.abs(dy) <= MAX_DY
      if same_bank and near then
        out[i] = { x = o.x, y = o.y, flip = o.flip, bx = o.bx, by = o.by,
                   dx = dx, dy = dy }
      else
        rejected = rejected + 1
      end
    end
  end
  return out, a.x, a.y, seen, rejected, anchor_used
end

--[[ Which tile sits at (dx, dy) within a bx x by block.

  NOT `n + dy * bx + dx`, which is the obvious guess and is wrong. The
  hardware walks rows in steps of SIXTEEN and wraps the column inside the low
  nibble (src/burn/drv/capcom/cps_obj.cpp:519, the "pgear fix"):

      nCpstTile = (n & ~0x0F) + (dy << 4) + ((n + dx) & 0x0F);

  So a 2x4 block does not use eight consecutive tiles at all -- it takes four
  rows sixteen apart, and the column wraps within each row's nibble rather
  than carrying. Assuming consecutive tiles is what made multi-tile pieces
  come out scrambled while single tiles looked fine.
]]
function SpriteExplorer.tile_at(n, dx, dy)
  local base = n - (n % 16)
  return base + dy * 16 + ((n + dx) % 16)
end

--[[ Where a sub-tile lands, given the block's flip.

  Flip mirrors the PLACEMENT as well as the pixels: cps_obj.cpp:507-517 maps
  dx -> bx-dx-1 for flipX and dy -> by-dy-1 for flipY, then draws each tile
  flipped too. Mirroring only the pixels, or only the placement, produces a
  sprite whose parts are individually right and collectively wrong.

  flip bit 0 = X, bit 1 = Y (nFlip = (a >> 5) & 3).
]]
function SpriteExplorer.flip_cell(dx, dy, bx, by, flip)
  flip = flip or 0
  local ex = (flip % 2 == 1) and (bx - dx - 1) or dx
  local ey = (math.floor(flip / 2) % 2 == 1) and (by - dy - 1) or dy
  return ex, ey
end

--[[ ONE COMPOSITED SPRITE, assembled in Lua.

  The panel could only ever list pieces because imgui.Image draws at the
  cursor and the binding has no SetCursorPos -- there is no way to place a
  tile at an arbitrary offset. So the compositing happens BEFORE the draw
  call: tiles are decoded, blitted into one pixel buffer at their observed
  offsets, and handed over as a single image.

  The offsets come from positions() -- what the hardware was actually told,
  not a guess. That is what makes this honest: it is a picture of what was
  drawn, assembled from measurements, and it will stop working the moment the
  measurements stop arriving rather than quietly showing a wrong layout.

  CACHED per (sprite-list block, palette). A composite is a few tens of
  thousands of pixels of Lua string work, far too slow at 60fps, but it only
  changes when the animation frame does -- so it is built once per frame and
  reused. The cache is bounded because a character has a few hundred blocks.
]]
local COMPOSITE_MAX = 240        -- entries; a character has a few hundred blocks

-- Pull the 16x16 pixel payload out of a tile's GD string (header is 11 bytes).
local function tile_pixels(tile, pal)
  local ok, s = pcall(tilegfx.tile, tile, pal or 0)
  if not ok or not s or #s < 11 + 16 * 16 * 4 then return nil end
  return s
end

--[[ Canvas high-water, so the image itself stops resizing.

  Every frame has different bounds, so an image sized to its own content
  changes size as the animation plays and shoves the panel around -- the same
  problem the table had. The canvas is instead the biggest extent seen so
  far, and the sprite is anchored BOTTOM-CENTRE within it, which is where a
  fighting-game character actually lives: feet on the floor, body centred.
  Growing only, so it settles and then holds.
]]
SpriteExplorer.canvas_w = 0
SpriteExplorer.canvas_h = 0

--[[ Piece positions straight from ROM -- no observation required.

  frame.at carries the decoded +0x06 arrangement: signed (x, y) per piece, in
  piece order. Every frame of every character has it, so a sprite can be
  assembled without ever having seen it drawn: no accumulation, no partial
  composites, no waiting for a piece to be on screen when sampled.

  Flip mirrors about the sprite, not about each piece: a mirrored block puts
  its RIGHT edge where its left edge was, so the piece's own width comes off
  as well. Verified 48/48 on both axes against live capture; plain negation
  scored 3/13.

  Returned in the same shape as positions(), so the composite does not care
  which source it got.
]]
function SpriteExplorer.rom_positions(frame, flip)
  local at = frame and frame.at
  if not (at and #at > 0) then return nil end
  local sizes = frame.sizes or {}
  local flipX = (flip or 0) % 2 == 1
  local out = {}
  for i, a in ipairs(at) do
    local w = ((sizes[i] or 0) % 16 + 1) * 16
    out[i] = {
      dx = flipX and -(a[1] + w) or a[1],
      dy = a[2],
      flip = flip or 0,
    }
  end
  -- Re-base so the first piece is the origin, matching positions()'s contract.
  local ox, oy = out[1].dx, out[1].dy
  for _, q in pairs(out) do q.dx, q.dy = q.dx - ox, q.dy - oy end
  return out
end

--[[ Force the canvas, so every frame of one animation renders at one scale.

  The canvas normally follows each frame's own content. Across an animation
  that means frames with different extents get different canvases, and
  draw_size then scales them differently -- so the character appears to change
  SIZE between frames of the same move. Reported from the browser, and it is
  a rendering artefact, not the sprite.

  A browser knows the whole animation up front, so it can measure the extent
  once and pin the canvas for every frame. Set to nil to go back to
  per-frame sizing, which is right for the live monitor where the next frame
  is not known.
]]
function SpriteExplorer.pin_canvas(w, h)
  SpriteExplorer.pinned_w, SpriteExplorer.pinned_h = w, h
end

function SpriteExplorer.composite(frame, page, pal, pos)
  if not (SpriteExplorer.can_draw_tiles() and frame and page and pos) then return nil end
  local tiles, sizes = frame.tiles or {}, frame.sizes or {}

  -- Content bounds first, so the canvas can grow to fit before anything is
  -- drawn into it. Cache key includes the canvas, since a later, larger frame
  -- invalidates every earlier composite's placement.
  -- Anchor-relative offsets can be NEGATIVE -- a piece may sit left of or
  -- above the anchor. Measure the extent both ways and shift, rather than
  -- clipping everything that lands at a negative index (which silently drops
  -- exactly the limbs that reach up and back).
  local minx, miny, maxx, maxy, placed, total = nil, nil, nil, nil, 0, 0
  for i = 1, #tiles do
    total = total + 1
    local q = pos[i]
    if q and q.dx then
      placed = placed + 1
      local w, h = SpriteExplorer.piece_dims(sizes[i], q)
      if not minx or q.dx < minx then minx = q.dx end
      if not miny or q.dy < miny then miny = q.dy end
      if not maxx or q.dx + w * 16 > maxx then maxx = q.dx + w * 16 end
      if not maxy or q.dy + h * 16 > maxy then maxy = q.dy + h * 16 end
    end
  end
  local shiftx, shifty = -(minx or 0), -(miny or 0)
  maxx, maxy = (maxx or 0) + shiftx, (maxy or 0) + shifty
  if placed == 0 or maxx <= 0 or maxy <= 0 or maxx > 512 or maxy > 512 then
    return nil, nil, nil, placed, total
  end
  --[[ The canvas FOLLOWS THE CONTENT, quantised.

    An all-time high-water was the wrong idea. One large animation -- or one
    frame recorded before the offsets were trustworthy -- permanently
    enlarged the box, and every later sprite was then drawn correct but tiny
    inside it, with draw_size shrinking the whole mostly-empty canvas to fit.
    A jumping LP with a real extent of 96x128 was sitting in 160x224.

    So the canvas is the content plus a small margin, rounded UP to a
    multiple of QUANTUM. Quantising is what keeps it steady: a few pixels of
    change between frames does not resize the box, only a real change of
    scale does. That gives stability without letting one outlier set the
    size forever.
  ]]
  local Q = SpriteExplorer.QUANTUM
  local W = math.ceil((maxx + 8) / Q) * Q
  local H = math.ceil((maxy + 8) / Q) * Q
  -- A pinned canvas wins, but never clips: the content still sets the floor.
  if SpriteExplorer.pinned_w then
    W = math.max(SpriteExplorer.pinned_w, maxx)
    H = math.max(SpriteExplorer.pinned_h or 0, maxy)
  end
  SpriteExplorer.canvas_w, SpriteExplorer.canvas_h = W, H

  local ox = math.floor((W - maxx) / 2) + shiftx   -- centred, plus the shift
  local oy = H - maxy + shifty             -- feet on the floor, plus the shift

  local key = ("%d:%d:%d:%d:%d"):format(frame.list or 0, pal or 0, W, H, placed)
  local hit = composite_cache[key]
  if hit then return hit.img, hit.w, hit.h, placed, total end
  -- Start from the same faint grid the empty slots use, so transparent areas
  -- read as structure and the sprite's extent is visible even where nothing
  -- is drawn. Sprite pixels are blitted over it.
  local px = {}
  local i = 1
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      px[i] = grid_pixel(x, y)
      i = i + 1
    end
  end

  -- Piece borders, drawn first so sprite pixels sit on top of them and only
  -- the outline shows. Without this the composite cannot be cross-referenced
  -- with the table at all.
  for i = 1, #tiles do
    local q = pos[i]
    if q and q.dx then
      local bw, bh = SpriteExplorer.piece_dims(sizes[i], q)
      bw, bh = bw * 16, bh * 16
      local c = SpriteExplorer.piece_colour(i)
      local pxs = string.char(60, c[1], c[2], c[3])   -- gd alpha 60: visible, not loud
      for yy = 0, bh - 1 do
        for xx = 0, bw - 1 do
          if xx == 0 or yy == 0 or xx == bw - 1 or yy == bh - 1 then
            local ty, tx = oy + q.dy + yy, ox + q.dx + xx
            if ty >= 0 and ty < H and tx >= 0 and tx < W then
              px[ty * W + tx + 1] = pxs
            end
          end
        end
      end
    end
  end

  for i = 1, #tiles do
    local q = pos[i]
    if q and q.dx then
      local w, h = SpriteExplorer.piece_dims(sizes[i], q)
      local flip = q.flip or 0
      for row = 0, h - 1 do
        for col = 0, w - 1 do
          local n = page + tiles[i]
          local s = tile_pixels(SpriteExplorer.tile_at(n, col, row), pal)
          local ex, ey = SpriteExplorer.flip_cell(col, row, w, h, flip)
          if s then
            local base = 11
            local flipX = (flip % 2 == 1)
            local flipY = (math.floor(flip / 2) % 2 == 1)
            for y = 0, 15 do
              local ty = oy + q.dy + ey * 16 + (flipY and (15 - y) or y)
              if ty >= 0 and ty < H then
                local dst = ty * W + ox + q.dx + ex * 16
                local src = base + y * 16 * 4
                for x = 0, 15 do
                  local tx = ox + q.dx + ex * 16 + (flipX and (15 - x) or x)
                  if tx >= 0 and tx < W then
                    local o = src + x * 4
                    local a = s:byte(o + 1)
                    -- Skip transparent source pixels so pieces layer instead
                    -- of punching holes in whatever is already there.
                    if a and a < 127 then
                      px[dst + x + 1] = s:sub(o + 1, o + 4)
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  local img = table.concat({
    string.char(0xFF, 0xFE,
                math.floor(W / 256), W % 256,
                math.floor(H / 256), H % 256,
                1, 0, 0, 0, 0),
    table.concat(px),
  })

  local n = 0
  for _ in pairs(composite_cache) do n = n + 1 end
  if n > COMPOSITE_MAX then composite_cache = {} end
  composite_cache[key] = { img = img, w = W, h = H }
  return img, W, H, placed, total
end

--[[ Which palette bank this frame's pieces are drawn with.

  pal is the 5-bit object palette bank (w3 & 0x1F, confirmed 100% in the
  objtap work). It is clean per character WITHIN a match but is not a stable
  global character id, so it has to be read from what is on screen rather
  than stored in the database -- the same tiles rendered in a different match
  can legitimately carry a different bank.

  Takes the bank of the objects whose tiles this frame actually claims, so a
  background object sharing the screen cannot contribute. Returns nil when
  nothing matched, and the caller then draws with bank 0 rather than
  pretending to know -- a wrong palette is obvious on screen, which is the
  right failure mode here.
]]
function SpriteExplorer.pal_for(tiles, page, objects)
  if not (tiles and page and objects) then return nil end
  local want = {}
  for _, t in ipairs(tiles) do want[page + t] = true end
  local votes, best, best_n = {}, nil, 0
  for _, o in ipairs(objects) do
    if o.tile and want[o.tile] and o.pal then
      votes[o.pal] = (votes[o.pal] or 0) + 1
      if votes[o.pal] > best_n then best, best_n = o.pal, votes[o.pal] end
    end
  end
  return best
end

local function text(colour, s) imgui.TextColored(colour[1], colour[2], colour[3], colour[4], s) end

local function blanks(n)
  for _ = 1, math.max(0, n) do imgui.Text(" ") end
end

--[[ state = {
       player, char, ptr, prev_ptr,
       block, index,        -- from AnimNames.lookup
       frame,               -- block.seq[index]
       screen,              -- SpriteExplorer.screen_tiles(objtap)
       frozen,
     } ]]
function SpriteExplorer.draw(state)
  local changed = state.ptr ~= state.prev_ptr
  local used = 0                       -- header lines emitted, for the pad
  local function line(colour, s) text(colour, s); used = used + 1 end

  line(WHITE, ("%s   ptr 0x%06X%s"):format(
    state.player or "P1", state.ptr or 0, changed and "  *" or ""))

  if not state.block then
    line(RED, "UNNAMED - this pointer is in no annotated block")
    line(DIM, "an unnamed gap, or a character the annotations do not cover")
    line(DIM, "Demitri is the one with 111 named moves")
    blanks(SpriteExplorer.HEADER_LINES - used)
    return
  end

  line(GREEN, ("%s   frame %d/%d"):format(
    state.block.label, state.index or 0, state.block.frames))
  line(state.block.confirmed and GREEN or DIM,
       state.block.confirmed and "confirmed by input"
                             or "label UNCONFIRMED (Ghidra annotation, untested)")

  local frame = state.frame
  if not frame then
    line(RED, "no sprite-list recorded for this frame")
    blanks(SpriteExplorer.HEADER_LINES - used)
    return
  end

  local tiles, sizes = frame.tiles or {}, frame.sizes or {}
  local page, hits, total = SpriteExplorer.resolve_page(tiles, state.screen or {})

  line(WHITE, ("sprite-list 0x%06X   pieces %d"):format(frame.list or 0, #tiles))

  -- A skipped tick has nothing freshly drawn to compare against. Saying so is
  -- the difference between "the database is wrong" and "no evidence this
  -- tick" -- the distinction that makes a wall of red misleading.
  line(state.stale and HOT or DIM,
       state.stale and "tick SKIPPED - comparison held from last drawn frame" or " ")

  if page then
    line(GREEN, ("page 0x%05X [%s]   %d/%d pieces on screen")
                  :format(page, state.page_source or "inferred", hits, total))
    line(DIM, " ")
  else
    line(RED, ("page UNRESOLVED   best %d/%d"):format(hits, total))
    -- Before blaming the database, check the obvious alternative: the screen
    -- may be showing the PREVIOUS animation frame. The drawn image lags the
    -- logic state (the delay cps2-hitboxes compensates for with its delay
    -- buffer), so at a transition the pointer has moved on and the pixels
    -- have not. A timing fact, not a mismatch.
    local lag = state.prev_frame and state.prev_frame.tiles
    local lp, lh = nil, 0
    if lag then lp, lh = SpriteExplorer.resolve_page(lag, state.screen or {}) end
    if lp and lh > hits then
      line(HOT, ("screen shows the PREVIOUS frame (%d/%d) - display lag")
                  :format(lh, #lag))
    else
      line(DIM, "0 hits can also mean this player is simply not drawing")
    end
  end

  blanks(SpriteExplorer.HEADER_LINES - used)
end



--[[ The piece table -- drawn LAST, on purpose.

  Its height depends on how many pieces the current frame has, and that
  changes as the animation advances. Anything drawn AFTER it therefore gets
  shoved up and down 60 times a second, which made the rest of the panel
  unreadable. Putting it at the bottom means its size can only move the
  panel's own bottom edge, so the controls and counters above it stay still.

  SORTED BY TILE NUMBER, not by piece index. Draw order is what the game
  uses, but it is not stable between frames -- the same tile can be piece 2
  in one frame and piece 7 in the next, so the row it lives on jumps. Sorting
  by tile keeps a given tile on roughly the same line from frame to frame,
  which is what makes a moving sprite legible. The original index is kept in
  the label so draw order is not lost.
]]
function SpriteExplorer.draw_pieces(state)
  if not (state.block and state.frame) then return end
  local frame = state.frame
  local tiles, sizes = frame.tiles or {}, frame.sizes or {}
  -- Prefer the page the sampler already established. Re-resolving here
  -- against a screen showing a different frame yields nil, and every row
  -- then loses its thumbnail for no reason -- the table went blank exactly
  -- when the header said "display lag", which is when it is most wanted.
  local page = state.page or SpriteExplorer.resolve_page(tiles, state.screen or {})
  local rows = SpriteExplorer.compare(tiles, sizes, page, state.screen or {})

  for i, r in ipairs(rows) do r.index = i end
  table.sort(rows, function(a, b)
    if a.tile ~= b.tile then return a.tile < b.tile end
    return a.index < b.index
  end)

  imgui.Separator()

  --[[ The table is as tall as the BIGGEST frame seen so far, and no taller.

    A fixed 16 rows wasted space on a character whose frames never exceed 11,
    and sizing to the current frame made the table grow and shrink every time
    the animation advanced. A high-water mark does neither: it settles within
    a second of play at the real maximum and then stops moving. It only ever
    grows, so the layout below can never be pulled upward.
  ]]
  if #rows > SpriteExplorer.high_water then
    SpriteExplorer.high_water = math.min(#rows, SpriteExplorer.ROWS)
  end
  local shown = math.min(#rows, SpriteExplorer.high_water)

  for i = 1, shown do
    local row = rows[i]
    local w, h = SpriteExplorer.dims(row.size)
    local over = (w and h) and (w * h > SpriteExplorer.MAX_TILES_PER_PIECE)
    -- Index in the piece's own colour, matching its border in the composite;
    -- the rest in match-status colour. That is what lets "the arm is wrong"
    -- become "piece 5 is wrong".
    text(SpriteExplorer.piece_colour(row.index), ("  %2d"):format(row.index))
    imgui.SameLine()
    -- The OFFSETS, on screen. The composite can look wrong in a dozen ways
    -- and they are indistinguishable by eye; the numbers say which. An
    -- offset far larger than the sprite, or one of the wrong sign, is
    -- obvious here and invisible in the picture.
    -- Prefer the offsets the composite actually used; fall back to whatever
    -- was observed so the column is never blank.
    local from = state.shown_positions or state.positions
    local q = from and from[row.index]
    text(row.drawn and GREEN or RED,
         ("0x%04X %-4s %-9s%s %s"):format(
            row.tile,
            w and ("%dx%d"):format(w, h) or "?x?",
            row.resolved and ("0x%05X"):format(row.resolved) or "-",
            over and "+" or " ",
            (q and q.dx) and ("@%+d,%+d"):format(q.dx, q.dy) or "@?"))
    if row.resolved and SpriteExplorer.can_draw_tiles() then
      imgui.SameLine()
      SpriteExplorer.draw_piece(row.resolved, row.size, state.pal)
    end
  end
  if #rows > shown then
    text(DIM, ("  ... and %d more piece(s)"):format(#rows - shown))
  end
  -- Pad to the high-water mark with rows of the SAME height, so a frame with
  -- fewer pieces does not shorten the panel. Blank text lines were the old
  -- pad and they are ~13px against a ~32px image row, which is why the panel
  -- still changed size after the first fix.
  for _ = shown + 1, SpriteExplorer.high_water do
    SpriteExplorer.draw_empty_row()
  end
end

return SpriteExplorer
