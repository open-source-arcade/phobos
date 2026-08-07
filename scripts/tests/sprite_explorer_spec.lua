--[[
  Spec for scripts/dev/sprite-explorer.lua.

  The failure that matters: silently picking a tile page. Tiles in the
  database are page-less, and the page is per-character and unreadable from
  the struct -- so it has to be recovered by scoring candidates against what
  is on screen. If a tie or a total miss quietly returned the first candidate,
  the panel would attribute another character's sprites to this one and look
  entirely convincing doing it. resolve_page() must refuse instead.
]]

local H  = require("harness")
local SE = require("scripts.dev.sprite-explorer")

local function screen(tiles)
  local s = {}
  for _, t in ipairs(tiles) do s[t] = (s[t] or 0) + 1 end
  return s
end

H.test("sprite explorer: resolves the page a character is drawn from", function()
  local tiles = { 0x36D2, 0x371F, 0x36C7 }
  -- Demitri renders in page 0x30000.
  local page, hits, total = SE.resolve_page(tiles, screen{ 0x336D2, 0x3371F, 0x336C7 })
  H.assert.eq(page, 0x30000, "picked the page every piece appears in")
  H.assert.eq(hits, 3, "all three pieces accounted for")
  H.assert.eq(total, 3)
end)

H.test("sprite explorer: a wrong page is decisively rejected, not tie-broken", function()
  local tiles = { 0x36D2, 0x371F, 0x36C7 }
  -- Only page 0x00000 matches; 0x30000 scores zero.
  local page = SE.resolve_page(tiles, screen{ 0x036D2, 0x0371F, 0x036C7 })
  H.assert.eq(page, 0x00000, "the page that actually accounts for the pieces wins")
end)

H.test("sprite explorer: nothing on screen yields no page, not a guess", function()
  local page, hits = SE.resolve_page({ 0x36D2, 0x371F }, screen{})
  H.assert.eq(page, nil, "refuses to name a page when the character is not drawn")
  H.assert.eq(hits, 0)
end)

H.test("sprite explorer: an ambiguous page is refused", function()
  -- One piece in each of two pages: both score 1, neither is trustworthy.
  local page, hits = SE.resolve_page({ 0x36D2, 0x371F },
                                     screen{ 0x036D2, 0x3371F })
  H.assert.eq(page, nil, "a tie is refused rather than resolved arbitrarily")
  H.assert.eq(hits, 1, "the best score is still reported, for display")
end)

H.test("sprite explorer: an empty frame yields no page and does not error", function()
  local page, hits, total = SE.resolve_page({}, screen{ 0x336D2 })
  H.assert.eq(page, nil)
  H.assert.eq(total, 0, "no pieces means nothing to account for")
end)

H.test("sprite explorer: compare marks each piece drawn or missing", function()
  local rows = SE.compare({ 0x36D2, 0x371F }, { 0x00, 0x42 }, 0x30000,
                          screen{ 0x336D2 })
  H.assert.eq(#rows, 2)
  H.assert.eq(rows[1].drawn, true, "0x336D2 is on screen")
  H.assert.eq(rows[1].resolved, 0x336D2, "page applied to the stored tile")
  H.assert.eq(rows[2].drawn, false, "0x3371F is not, and is not glossed over")
end)

H.test("sprite explorer: size byte decodes as ((h-1)<<4)|(w-1) in 16x16 tiles", function()
  local w, h = SE.dims(0x00) H.assert.eq(w, 1) H.assert.eq(h, 1)
  w, h = SE.dims(0x01)       H.assert.eq(w, 2) H.assert.eq(h, 1)
  w, h = SE.dims(0x10)       H.assert.eq(w, 1) H.assert.eq(h, 2)
  w, h = SE.dims(0x42)       H.assert.eq(w, 3) H.assert.eq(h, 5)
  H.assert.eq(SE.dims(nil), nil, "a missing size is not invented")
end)

--[[ The objtap walk, which both viewers used to keep their own copy of.

  The failure that matters: an older emulator build has no objtap binding at
  all. The live panel's copy checked for it and degraded to an empty list; the
  browser's copy did not and would have thrown inside the imgui callback,
  which takes the whole panel down rather than one line of it. Two copies of
  four lines, already disagreeing about the case that matters.
]]
H.test("sprite explorer: the objtap walk collects every object the tap reports", function()
  local real = objtap
  objtap = {
    count = function() return 3 end,
    get = function(i) return { tile = 0x33000 + i } end,
  }
  local objs = SE.objects()
  objtap = real
  H.assert.eq(#objs, 3, "0..count-1, not 1..count")
  H.assert.eq(objs[1].tile, 0x33000, "the tap is 0-indexed and the list is not")
  H.assert.eq(objs[3].tile, 0x33002)
end)

H.test("sprite explorer: no objtap binding yields an empty list, not an error", function()
  local real = objtap
  objtap = nil
  local ok, objs = pcall(SE.objects)
  objtap = real
  H.assert.eq(ok, true, "an older build must not take the panel down")
  H.assert.eq(#objs, 0)
end)

H.test("sprite explorer: an object the tap refuses is skipped, not counted", function()
  local real = objtap
  objtap = {
    count = function() return 3 end,
    get = function(i)
      if i == 1 then error("gone") end
      return { tile = 0x33000 + i }
    end,
  }
  local objs = SE.objects()
  objtap = real
  H.assert.eq(#objs, 2, "the two readable ones, with no hole in the middle")
end)

H.test("sprite explorer: enabling the tap reports whether it worked", function()
  local real = objtap
  objtap = nil
  H.assert.eq(SE.enable_tap(), false, "no binding is not a silent success")
  H.assert.eq(SE.tap_ok, false)

  objtap = { enable = function() error("refused") end }
  H.assert.eq(SE.enable_tap(), false, "a binding that throws is not enabled")

  objtap = { enable = function() return true end }
  H.assert.eq(SE.enable_tap(), true)
  H.assert.eq(SE.tap_ok, true, "and the flag matches the return")
  objtap = real
  SE.tap_ok = false
end)

H.test("sprite explorer: screen_tiles ignores objects with no tile", function()
  local s = SE.screen_tiles({ { tile = 0x336D2 }, { pal = 10 }, { tile = 0x336D2 } })
  H.assert.eq(s[0x336D2], 2, "counted twice")
  H.assert.eq(s[nil], nil)
end)

--[[ The panel must not change height with its contents.

  Piece counts run 1..32 and the diagnostic lines come and go with the state,
  so a panel that draws only what it has jitters every tick -- unreadable
  exactly while the game is moving. The binding has no BeginChild or Dummy, so
  the guarantee has to come from a fixed line budget. These pin it.
]]
local function count_lines(state)
  local real, n = imgui, 0
  imgui = {
    Text = function() n = n + 1 end,
    TextColored = function() n = n + 1 end,
    Separator = function() end,
    SameLine = function() end,
  }
  local ok, err = pcall(SE.draw, state)
  imgui = real
  if not ok then error(err) end
  return n
end

local EXPECT = SE.HEADER_LINES

local function frame(n)
  local tiles, sizes = {}, {}
  for i = 1, n do tiles[i], sizes[i] = 0x3000 + i, 0x00 end
  return { list = 0x134B0A, tiles = tiles, sizes = sizes }
end

-- draw() is the HEADER now; the piece table is draw_pieces(), drawn last so
-- its variable height cannot move anything below it.
H.test("sprite explorer: header height is constant across piece counts", function()
  local block = { label = "DE_idle", frames = 12, confirmed = false }
  for _, n in ipairs{ 1, 5, 16, 32 } do
    H.assert.eq(count_lines{ player = "P1", ptr = 0x12C362, block = block,
                             index = 1, frame = frame(n), screen = {} },
                EXPECT, ("a %d-piece frame still draws %d lines"):format(n, EXPECT))
  end
end)

H.test("sprite explorer: every state path draws the same height", function()
  local block = { label = "DE_idle", frames = 12, confirmed = true }
  -- unnamed pointer
  H.assert.eq(count_lines{ player = "P1", ptr = 0x999999, screen = {} }, EXPECT,
    "the UNNAMED path pads to the same height")
  -- named, but no sprite-list for this frame
  H.assert.eq(count_lines{ player = "P1", ptr = 0x12C362, block = block,
                           index = 1, screen = {} }, EXPECT,
    "a frame with no sprite-list pads too")
  -- skipped tick, and a resolved page
  H.assert.eq(count_lines{ player = "P1", ptr = 0x12C362, block = block, index = 1,
                           frame = frame(4), screen = { [0x33001] = 1 },
                           stale = true }, EXPECT,
    "the skipped-tick notice does not add a line")
end)

--[[ Palette bank resolution.

  The failure that matters: taking the bank off whatever object happens to be
  on screen. Stage and background objects are always present, so a resolver
  that did not restrict itself to the tiles THIS frame claims would happily
  paint the character in the scenery's colours and look deliberate doing it.
]]
H.test("sprite explorer: palette bank comes from this frame's own tiles", function()
  local objs = {
    { tile = 0x336D2, pal = 0x0A },   -- ours
    { tile = 0x3371F, pal = 0x0A },   -- ours
    { tile = 0x01234, pal = 0x1F },   -- background, must not vote
  }
  H.assert.eq(SE.pal_for({ 0x36D2, 0x371F }, 0x30000, objs), 0x0A,
    "the bank of the pieces this frame claims, not the loudest on screen")
end)

H.test("sprite explorer: no matching object yields no palette, not a guess", function()
  H.assert.eq(SE.pal_for({ 0x36D2 }, 0x30000, { { tile = 0x01234, pal = 0x1F } }), nil,
    "refuses rather than borrowing the background's bank")
  H.assert.eq(SE.pal_for(nil, 0x30000, {}), nil)
  H.assert.eq(SE.pal_for({ 0x36D2 }, nil, {}), nil, "no page means no lookup")
end)

H.test("sprite explorer: the majority bank wins when objects disagree", function()
  local objs = {
    { tile = 0x336D2, pal = 0x0A }, { tile = 0x3371F, pal = 0x0A },
    { tile = 0x336D2, pal = 0x10 },
  }
  H.assert.eq(SE.pal_for({ 0x36D2, 0x371F }, 0x30000, objs), 0x0A)
end)

H.test("sprite explorer: degrades to the numeric list without the tilegfx binding", function()
  -- The plain test runner has no tilegfx/imgui.Image, which is also what an
  -- older emulator build looks like. It must not render nothing.
  H.assert.eq(SE.can_draw_tiles(), false, "absent bindings are detected, not assumed")
  H.assert.eq(SE.draw_piece(0x336D2, 0x00, 0x0A), false,
    "draw_piece reports it drew nothing so the caller can fall back")
end)

--[[ Placeholders keep the grid still.

  The failure that matters: rows that reflow. Piece shapes change every
  animation frame, so a row that draws only as many slots as it has tiles
  makes the whole table shift horizontally 60 times a second -- which is what
  it did, and why it was unreadable while the game moved.
]]
H.test("sprite explorer: the placeholder is a well-formed 16x16 GD string", function()
  local s = SE.placeholder()
  H.assert.eq(#s, 11 + 16 * 16 * 4, "eleven-byte header plus four bytes a pixel")
  H.assert.eq(s:byte(1), 0xFF, "GD magic")
  H.assert.eq(s:byte(2), 0xFE, "truecolour")
  H.assert.eq(s:byte(3) * 256 + s:byte(4), 16, "width, big-endian")
  H.assert.eq(s:byte(5) * 256 + s:byte(6), 16, "height, big-endian")
  H.assert.eq(s:byte(7) ~= 0, true, "non-zero marker required for truecolour")
  H.assert.eq(SE.placeholder(), s, "cached; a panel redraws at 60fps")
end)

H.test("sprite explorer: every piece occupies the same number of slots", function()
  -- Stub the bindings the real panel would have, counting images drawn.
  local real_imgui, real_tilegfx = imgui, tilegfx
  local drawn = 0
  imgui = { Image = function() drawn = drawn + 1 end, SameLine = function() end }
  tilegfx = { tile = function() return "x" end }

  local counts = {}
  for _, size in ipairs{ 0x00, 0x01, 0x42, 0x33 } do   -- 1x1, 2x1, 3x5, 4x4
    drawn = 0
    SE.draw_piece(0x33000, size, 0x0A)
    counts[#counts + 1] = drawn
  end
  imgui, tilegfx = real_imgui, real_tilegfx

  for _, n in ipairs(counts) do
    H.assert.eq(n, SE.MAX_TILES_PER_PIECE,
      "a 1x1 and a 3x5 piece must take the same room, or rows shift")
  end
end)

H.test("sprite explorer: a piece still reports whether any REAL tile was drawn", function()
  local real_imgui, real_tilegfx = imgui, tilegfx
  imgui = { Image = function() end, SameLine = function() end }
  tilegfx = { tile = function() return nil end }   -- no tile available
  local drew = SE.draw_piece(0x33000, 0x00, 0)
  imgui, tilegfx = real_imgui, real_tilegfx
  H.assert.eq(drew, false,
    "placeholders alone are not a drawn sprite, so the caller can still fall back")
end)

H.test("sprite explorer: pieces are sorted by tile, keeping their draw index", function()
  local real_imgui, real_tilegfx = imgui, tilegfx
  local labels = {}
  imgui = {
    Text = function() end,
    TextColored = function(_,_,_,_, s) labels[#labels+1] = s end,
    Separator = function() end, SameLine = function() end,
    Image = function() end,
  }
  tilegfx = nil   -- numeric fallback; we only care about ordering here

  SE.draw_pieces{
    block = { label = "DE_idle", frames = 12 },
    frame = { list = 0x134B0A,
              tiles = { 0x3799, 0x36D2, 0x3794 },      -- deliberately unsorted
              sizes = { 0x00, 0x00, 0x00 } },
    screen = {},
  }
  imgui, tilegfx = real_imgui, real_tilegfx

  -- A row is now TWO calls: the index in its own piece colour, then the
  -- rest. Pair them up in emission order.
  local order = {}
  for i = 1, #labels - 1 do
    local idx = labels[i]:match("^%s*(%d+)%s*$")
    local tile = idx and labels[i + 1]:match("^0x(%x+)")
    if idx and tile then
      order[#order+1] = { idx = tonumber(idx), tile = tonumber(tile, 16) }
    end
  end
  H.assert.eq(#order, 3, "one row per piece")
  H.assert.eq(order[1].tile < order[2].tile and order[2].tile < order[3].tile, true,
    "ascending by tile, so a given tile keeps its line as the sprite moves")
  H.assert.eq(order[1].idx, 2, "0x36D2 was piece 2 -- draw order is kept in the label")
end)

--[[ Page read from w1, and observed piece positions.

  positions() is the ground truth for decoding the +0x06 arrangement pointer:
  the ROM says which tiles and how big, the hardware was told WHERE, and
  objtap reports it. The failure that matters is treating an undrawn piece as
  sitting at the origin -- that would put a fabricated (0,0) into the very
  dataset meant to reveal the real format.
]]
H.test("sprite explorer: the page is read from w1 when an object matches", function()
  -- w1 = 0x608D -> (0x608D & 0x6000) << 3 = 0x30000
  local objs = { { tile = 0x3371F, w1 = 0x608D } }
  H.assert.eq(SE.page_from_objects({ 0x371F }, objs), 0x30000,
    "read from the object word, not scored against the screen")
  -- w1 = 0x008C -> page 0
  H.assert.eq(SE.page_from_objects({ 0x36C7 }, { { tile = 0x36C7, w1 = 0x008C } }), 0,
    "page 0 is a real answer, not a falsy miss")
end)

H.test("sprite explorer: no matching object means no page read", function()
  H.assert.eq(SE.page_from_objects({ 0x371F }, { { tile = 0x01234, w1 = 0x008C } }), nil,
    "falls back to scoring rather than inventing a page")
  H.assert.eq(SE.page_from_objects(nil, {}), nil)
end)

H.test("sprite explorer: offsets are relative to a FIXED anchor piece", function()
  local objs = {
    { tile = 0x336D2, x = 140, y = 90 },
    { tile = 0x3371F, x = 156, y = 122 },
  }
  local pos, ax, ay = SE.positions({ 0x36D2, 0x371F }, 0x30000, objs)
  H.assert.eq(ax, 140) H.assert.eq(ay, 90, "anchor is piece 1, not the minimum")
  H.assert.eq(pos[1].dx, 0)  H.assert.eq(pos[1].dy, 0)
  H.assert.eq(pos[2].dx, 16) H.assert.eq(pos[2].dy, 32)
end)

H.test("sprite explorer: a tick without the anchor records nothing", function()
  -- Piece 1 off screen. Offsets against an unknown origin look like data and
  -- would scatter the composite when merged with correctly-anchored ticks.
  local objs = { { tile = 0x3371F, x = 156, y = 122 } }
  H.assert.eq(SE.positions({ 0x36D2, 0x371F }, 0x30000, objs), nil,
    "no anchor means no observation, rather than a differently-based one")
end)

H.test("sprite explorer: offsets left of or above the anchor stay negative", function()
  local objs = {
    { tile = 0x336D2, x = 140, y = 90 },
    { tile = 0x3371F, x = 108, y = 58 },
  }
  local pos = SE.positions({ 0x36D2, 0x371F }, 0x30000, objs)
  H.assert.eq(pos[2].dx, -32, "a piece can sit left of the anchor")
  H.assert.eq(pos[2].dy, -32, "and above it -- clamping would lose the arm")
end)

H.test("sprite explorer: an undrawn piece has no position rather than (0,0)", function()
  -- Four pieces, three present: enough to corroborate that the screen really
  -- is showing this frame, with one piece genuinely absent.
  local objs = {
    { tile = 0x336D2, x = 140, y = 90 },   -- anchor
    { tile = 0x336D3, x = 156, y = 90 },
    { tile = 0x336D4, x = 172, y = 90 },
  }
  local pos = SE.positions({ 0x36D2, 0x36D3, 0x36D4, 0x371F }, 0x30000, objs)
  H.assert.eq(pos[1] ~= nil, true, "the drawn pieces are recorded")
  H.assert.eq(pos[4], nil,
    "a missing piece must not enter the arrangement dataset as an origin offset")
end)

H.test("sprite explorer: a barely-matching frame is refused entirely", function()
  -- One of six present. The screen is showing a DIFFERENT frame and this tile
  -- merely happens to be shared, so its position belongs to that other frame.
  -- Recording it is how strays got into the composite.
  local tiles = { 0x36D2, 0x36D3, 0x36D4, 0x36D5, 0x36D6, 0x36D7 }
  local objs = { { tile = 0x336D2, x = 140, y = 90 } }   -- anchor present!
  local pos, _, _, seen = SE.positions(tiles, 0x30000, objs)
  H.assert.eq(pos, nil, "an uncorroborated frame yields nothing, anchor or not")
  H.assert.eq(seen, 1, "and reports how little matched, so it can be shown")
end)

H.test("sprite explorer: the table is sized to the biggest frame, and never shrinks", function()
  local real_imgui, real_tilegfx = imgui, tilegfx
  local lines = 0
  imgui = {
    Text = function() lines = lines + 1 end,
    TextColored = function() lines = lines + 1 end,
    Separator = function() end, SameLine = function() end, Image = function() end,
  }
  tilegfx = nil

  local function frame_of(n)
    local tiles, sizes = {}, {}
    for i = 1, n do tiles[i], sizes[i] = 0x3000 + i, 0x00 end
    return { block = { label = "x", frames = 1 },
             frame = { list = 1, tiles = tiles, sizes = sizes }, screen = {} }
  end

  SE.high_water = 0
  SE.draw_pieces(frame_of(4))
  local four = SE.high_water
  SE.draw_pieces(frame_of(9))
  local nine = SE.high_water
  lines = 0
  SE.draw_pieces(frame_of(2))          -- a small frame must not shrink it
  local after_small = SE.high_water
  imgui, tilegfx = real_imgui, real_tilegfx

  H.assert.eq(four, 4, "sized to what has actually been seen, not a fixed 16")
  H.assert.eq(nine, 9, "grows to the biggest frame")
  H.assert.eq(after_small, 9, "never shrinks, or the panel would oscillate")
  -- Two draw calls per real row (coloured index + detail), one per padded
  -- row. Two real pieces inside a nine-row table: 2*2 + 7 = 11.
  H.assert.eq(lines, 2 * 2 + 7,
    "a 2-piece frame still fills the nine-row table, padded")
end)

--[[ Composite completeness and a still canvas.

  The failures that matter: rebuilding from one tick's observations throws
  away everything already learned about a frame, and sizing the image to its
  own content makes it resize as the animation plays -- the same jitter the
  table had, moved into the picture.
]]
H.test("sprite explorer: composite reports placed vs total, not just what it drew", function()
  local real_imgui, real_tilegfx = imgui, tilegfx
  imgui = { Image = function() end, SameLine = function() end,
            Text = function() end, TextColored = function() end }
  tilegfx = { tile = function() return string.rep("\0", 11 + 16 * 16 * 4) end }
  SE.canvas_w, SE.canvas_h = 0, 0

  local frame = { list = 7, tiles = { 0x100, 0x200, 0x300 },
                  sizes = { 0x00, 0x00, 0x00 } }
  -- Only two of the three pieces have been observed.
  local _, _, _, placed, total = SE.composite(frame, 0x30000, 0,
                                              { [1] = { dx = 0, dy = 0 },
                                                [3] = { dx = 32, dy = 0 } })
  imgui, tilegfx = real_imgui, real_tilegfx
  H.assert.eq(total, 3, "counts every piece the ROM says exists")
  H.assert.eq(placed, 2, "and says how many were actually placed")
end)

H.test("sprite explorer: the canvas follows the content, quantised", function()
  local real_imgui, real_tilegfx = imgui, tilegfx
  imgui = { Image = function() end, SameLine = function() end,
            Text = function() end, TextColored = function() end }
  tilegfx = { tile = function() return string.rep("\0", 11 + 16 * 16 * 4) end }

  local function comp(dx, dy, list)
    local f = { list = list, tiles = { 0x100, 0x200 }, sizes = { 0x00, 0x00 } }
    local _, w, h = SE.composite(f, 0x30000, 0,
                                 { [1] = { dx = 0, dy = 0 },
                                   [2] = { dx = dx, dy = dy } })
    return w, h
  end

  local w1, h1 = comp(0, 0, 1)      -- content 16x16
  local w2, h2 = comp(64, 96, 2)    -- content 80x112
  local w3, h3 = comp(0, 0, 3)      -- small again
  imgui, tilegfx = real_imgui, real_tilegfx

  H.assert.eq(w1 % SE.QUANTUM, 0, "quantised, so tiny differences do not resize it")
  H.assert.eq(h2 % SE.QUANTUM, 0)
  H.assert.eq(w2 > w1, true, "grows for a genuinely larger sprite")
  H.assert.eq(w3, w1,
    "and comes back down: one big animation must not shrink every later "
    .. "sprite inside a permanently oversized box")
  H.assert.eq(w2 >= 80 and h2 >= 112, true, "never smaller than the content")
end)

H.test("sprite explorer: sub-tiles step by 16 per row, wrapping the low nibble", function()
  -- n = 0x336D0, low nibble 0
  H.assert.eq(SE.tile_at(0x336D0, 0, 0), 0x336D0)
  H.assert.eq(SE.tile_at(0x336D0, 1, 0), 0x336D1, "column +1")
  H.assert.eq(SE.tile_at(0x336D0, 0, 1), 0x336E0, "row steps by 16, not by width")
  H.assert.eq(SE.tile_at(0x336D0, 0, 2), 0x336F0)
end)

H.test("sprite explorer: the column wraps in the low nibble rather than carrying", function()
  -- n = 0x336DE: dx=1 -> 0x...F, dx=2 must WRAP to 0x...0, not carry to 0x...E0
  H.assert.eq(SE.tile_at(0x336DE, 1, 0), 0x336DF)
  H.assert.eq(SE.tile_at(0x336DE, 2, 0), 0x336D0,
    "wraps within the row's nibble -- this is the pgear fix, not an overflow")
  H.assert.eq(SE.tile_at(0x336DE, 2, 1), 0x336E0, "and the row offset still applies")
end)

H.test("sprite explorer: flip mirrors placement, not just pixels", function()
  local bx, by = 3, 2
  local ex, ey = SE.flip_cell(0, 0, bx, by, 0)
  H.assert.eq(ex, 0) H.assert.eq(ey, 0, "unflipped is identity")

  ex, ey = SE.flip_cell(0, 0, bx, by, 1)          -- flipX
  H.assert.eq(ex, 2, "leftmost cell is drawn rightmost")
  H.assert.eq(ey, 0, "Y untouched by an X flip")

  ex, ey = SE.flip_cell(0, 0, bx, by, 2)          -- flipY
  H.assert.eq(ex, 0)
  H.assert.eq(ey, 1, "topmost cell is drawn bottommost")

  ex, ey = SE.flip_cell(0, 0, bx, by, 3)          -- both
  H.assert.eq(ex, 2) H.assert.eq(ey, 1)
end)

H.test("sprite explorer: a partial frame cannot poison the next frame's box", function()
  -- Previously the canvas was an all-time high-water, so one incomplete
  -- frame with a stray offset permanently enlarged it and every later sprite
  -- was drawn correct but tiny inside it. Sizing from content removes the
  -- mechanism entirely -- this pins that it stays removed.
  local real_imgui, real_tilegfx = imgui, tilegfx
  imgui = { Image = function() end, SameLine = function() end,
            Text = function() end, TextColored = function() end }
  tilegfx = { tile = function() return string.rep("\0", 11 + 16 * 16 * 4) end }

  local small = { list = 1, tiles = { 0x100, 0x200 }, sizes = { 0x00, 0x00 } }
  local _, w0 = SE.composite(small, 0x30000, 0,
                             { [1] = { dx = 0, dy = 0 }, [2] = { dx = 16, dy = 0 } })

  -- A partial frame with a wild extent.
  local partial = { list = 2, tiles = { 0x100, 0x200, 0x300 },
                    sizes = { 0x00, 0x00, 0x00 } }
  SE.composite(partial, 0x30000, 0,
               { [1] = { dx = 0, dy = 0 }, [3] = { dx = 200, dy = 200 } })

  -- The next well-formed frame is unaffected.
  local again = { list = 3, tiles = { 0x100, 0x200 }, sizes = { 0x00, 0x00 } }
  local _, w1 = SE.composite(again, 0x30000, 0,
                             { [1] = { dx = 0, dy = 0 }, [2] = { dx = 16, dy = 0 } })
  imgui, tilegfx = real_imgui, real_tilegfx
  H.assert.eq(w1, w0,
    "an outlier frame no longer sets the size for everything after it")
end)

H.test("sprite explorer: the composite is scaled to fit, never larger than its box", function()
  -- A tall canvas at a fixed 2x is what pushed the piece table off-screen.
  local w, h = SE.draw_size(128, 224)
  H.assert.eq(h <= SE.MAX_DRAW_H, true, "height is capped so the table stays visible")
  H.assert.eq(w <= SE.MAX_DRAW_W, true, "and width too")
  H.assert.eq(w / h > 0.5 and w / h < 0.6, true, "aspect ratio preserved")

  -- A small sprite is still magnified, but never beyond 2x.
  local sw, sh = SE.draw_size(32, 32)
  H.assert.eq(sw, 64) H.assert.eq(sh, 64, "small sprites still get 2x, not more")

  H.assert.eq(select(1, SE.draw_size(0, 0)), 0, "a zero canvas is not divided by")
  H.assert.eq(select(1, SE.draw_size(nil, nil)), 0)
end)

--[[ Matches must prove they belong to this sprite.

  The failure that matters: binding a piece to any object carrying its tile
  number. Observed live -- the panel reported "5/5 pieces on screen" for a
  jumping punch while the character was standing, and two runs of the SAME
  frame produced different offsets. Frame-relative offsets are identical
  every time by definition, so differing ones prove the matches were not
  measurements of the same thing.
]]
H.test("sprite explorer: a match in a different palette bank is rejected", function()
  local objs = {
    { tile = 0x34F82, x = 100, y = 100, pal = 0x0A },   -- anchor
    { tile = 0x34F77, x = 116, y = 116, pal = 0x0A },   -- ours
    { tile = 0x34F7E, x = 120, y = 120, pal = 0x1F },   -- someone else's
  }
  local pos, _, _, _, rejected = SE.positions(
    { 0x4F82, 0x4F77, 0x4F7E }, 0x30000, objs)
  H.assert.eq(pos[2] ~= nil, true, "same bank is kept")
  H.assert.eq(pos[3], nil, "a different bank is not this character's sprite")
  H.assert.eq(rejected, 1, "and the rejection is counted, not hidden")
end)

H.test("sprite explorer: a match far from the anchor is rejected", function()
  local objs = {
    { tile = 0x34F82, x = 100, y = 100, pal = 0x0A },
    { tile = 0x34F77, x = 116, y = 116, pal = 0x0A },
    { tile = 0x34F7E, x = 700, y = 100, pal = 0x0A },   -- across the screen
  }
  local pos, _, _, _, rejected = SE.positions(
    { 0x4F82, 0x4F77, 0x4F7E }, 0x30000, objs)
  H.assert.eq(pos[2] ~= nil, true)
  H.assert.eq(pos[3], nil, "a limb 600px away is not a limb")
  H.assert.eq(rejected, 1)
end)

H.test("sprite explorer: objects without a palette are not rejected for it", function()
  -- objtap always reports pal, but a fake or an older build might not, and
  -- absent data must not be read as disagreement.
  local objs = {
    { tile = 0x34F82, x = 100, y = 100 },
    { tile = 0x34F77, x = 116, y = 116 },
  }
  local pos = SE.positions({ 0x4F82, 0x4F77 }, 0x30000, objs)
  H.assert.eq(pos[2] ~= nil, true, "missing palette is unknown, not wrong")
end)

H.test("sprite explorer: anchors on the first piece present, not rigidly on piece 1", function()
  -- Measured: a frame whose piece 1 was never drawn recorded nothing at all
  -- across every tick it was live, losing the frame entirely.
  -- Four pieces, three present: enough to corroborate the frame, with the
  -- FIRST one absent so the anchor has to fall through.
  local objs = {
    { tile = 0x34F7B, x = 200, y = 100, pal = 0x0A },   -- piece 2
    { tile = 0x34F7E, x = 216, y = 116, pal = 0x0A },   -- piece 3
    { tile = 0x34F80, x = 232, y = 116, pal = 0x0A },   -- piece 4
  }
  local pos, ax, ay, _, _, anchor = SE.positions(
    { 0x4F77, 0x4F7B, 0x4F7E, 0x4F80 }, 0x30000, objs)
  H.assert.eq(anchor, 2, "fell through to the first piece actually on screen")
  H.assert.eq(ax, 200) H.assert.eq(ay, 100)
  H.assert.eq(pos[2].dx, 0, "the anchor is its own origin")
  H.assert.eq(pos[3].dx, 16)
  H.assert.eq(pos[1], nil, "the absent piece is still absent, not invented")
end)

H.test("sprite explorer: no piece present at all still yields nothing", function()
  H.assert.eq(SE.positions({ 0x4F77 }, 0x30000, { { tile = 0x99999, x = 1, y = 1 } }), nil)
end)

H.test("sprite explorer: ROM arrangement needs no observation at all", function()
  local frame = { list = 1, tiles = { 0x100, 0x200, 0x300 },
                  sizes = { 0x00, 0x33, 0x01 },           -- 1x1, 4x4, 2x1
                  at = { {-33,-107}, {-33,-91}, {-1,-107} } }
  local pos = SE.rom_positions(frame, 0)
  H.assert.eq(pos[1].dx, 0)  H.assert.eq(pos[1].dy, 0, "first piece is the origin")
  H.assert.eq(pos[2].dx, 0)  H.assert.eq(pos[2].dy, 16)
  H.assert.eq(pos[3].dx, 32) H.assert.eq(pos[3].dy, 0)
end)

H.test("sprite explorer: flipping takes the piece's width off, not just its sign", function()
  -- Measured: plain negation matched 3 of 13 pieces; width-aware matched all.
  local frame = { list = 1, tiles = { 0x100, 0x200 },
                  sizes = { 0x00, 0x33 },                 -- widths 16, 64
                  at = { {-33,-107}, {-33,-91} } }
  local pos = SE.rom_positions(frame, 1)
  -- piece1: -(-33+16) = 17 ; piece2: -(-33+64) = -31 ; rebased: 0, -48
  H.assert.eq(pos[1].dx, 0)
  H.assert.eq(pos[2].dx, -48,
    "a wider piece mirrors further -- its right edge lands where its left was")
  H.assert.eq(pos[2].dy, 16, "Y is unaffected by an X flip")
end)

H.test("sprite explorer: a frame with no arrangement falls back rather than erroring", function()
  H.assert.eq(SE.rom_positions({ tiles = { 1 }, sizes = { 0 }, at = {} }, 0), nil)
  H.assert.eq(SE.rom_positions(nil, 0), nil)
end)

--[[ The page must be voted on, not taken from the first match.

  Observed live: Demitri's DE_walk_backward resolved to page 0x00000 --
  Morrigan's -- because one of its sixteen tiles collided with something she
  was drawing. The arrangement was then right and the PIXELS were another
  character's, which is unrecoverable by any later fix.
]]
H.test("sprite explorer: the page with the most votes wins", function()
  local objs = {
    -- three genuine Demitri pieces at page 0x30000 (w1 & 0x6000 = 0x6000)
    { tile = 0x33973, w1 = 0x608D }, { tile = 0x339D0, w1 = 0x608D },
    { tile = 0x339E2, w1 = 0x608D },
    -- one coincidental collision at page 0
    { tile = 0x03973, w1 = 0x008C },
  }
  local page, n = SE.page_from_objects({ 0x3973, 0x39D0, 0x39E2 }, objs)
  H.assert.eq(page, 0x30000, "three votes beat one coincidence")
  H.assert.eq(n, 3)
end)

H.test("sprite explorer: a lone vote against a rival is not decisive", function()
  local objs = {
    { tile = 0x33973, w1 = 0x608D },   -- one vote for 0x30000
    { tile = 0x03973, w1 = 0x008C },   -- one vote for 0x00000
  }
  H.assert.eq(SE.page_from_objects({ 0x3973 }, objs), nil,
    "a tie falls back to scoring rather than guessing")
end)

H.test("sprite explorer: an uncontested single vote is still usable", function()
  local objs = { { tile = 0x33973, w1 = 0x608D } }
  H.assert.eq(SE.page_from_objects({ 0x3973 }, objs), 0x30000,
    "nothing contests it, so there is no coin to flip")
end)

--[[ The tile page, read from the player struct.

  SetPlayerGraphicsBank writes a per-character word to player+0x18; the page
  is (word & 0x6000) << 3. Reading it needs nothing on screen and cannot be
  fooled by another character's tiles -- which is how Demitri's frame came to
  be drawn with Morrigan's page.
]]
H.test("sprite explorer: the page comes straight out of the bank word", function()
  H.assert.eq(SE.page_from_struct(0x6000), 0x30000, "Demitri (CHAR_ID 1)")
  H.assert.eq(SE.page_from_struct(0x0000), 0x00000, "Morrigan (CHAR_ID 5)")
  H.assert.eq(SE.page_from_struct(0x2000), 0x10000)
  H.assert.eq(SE.page_from_struct(0x4000), 0x20000)
end)

H.test("sprite explorer: only the page bits of the bank word are used", function()
  -- Phase 3e read 0x6000E000 here as a LONGWORD and called it nonsense; the
  -- top half is the bank. Low bits, and anything above 0x6000, must not leak.
  H.assert.eq(SE.page_from_struct(0x6FFF), 0x30000, "low bits ignored")
  H.assert.eq(SE.page_from_struct(0xE000), 0x30000, "bit 15 is not a page bit")
  H.assert.eq(SE.page_from_struct(nil), nil, "a failed read is not page 0")
end)

H.test("sprite explorer: a pinned canvas holds one scale across an animation", function()
  -- Frames of one move have different extents, so per-frame sizing made the
  -- character appear to change SIZE between frames -- a rendering artefact,
  -- not the sprite. A browser knows the whole animation and can pin it.
  local real_imgui, real_tilegfx = imgui, tilegfx
  imgui = { Image = function() end, SameLine = function() end,
            Text = function() end, TextColored = function() end }
  tilegfx = { tile = function() return string.rep("\0", 11 + 16 * 16 * 4) end }

  local function comp(dx)
    local f = { list = dx, tiles = { 0x100, 0x200 }, sizes = { 0x00, 0x00 } }
    local _, w, h = SE.composite(f, 0x30000, 0,
                                 { [1] = { dx = 0, dy = 0 }, [2] = { dx = dx, dy = 0 } })
    return w, h
  end

  SE.pin_canvas(nil, nil)
  local a = comp(16)
  local b = comp(96)
  H.assert.eq(a ~= b, true, "unpinned, extent drives the canvas")

  SE.pin_canvas(128, 128)
  local c = comp(16)
  local d = comp(96)
  H.assert.eq(c, d, "pinned, every frame shares one canvas and one scale")
  H.assert.eq(c, 128)

  -- Pinning must never clip: content still sets the floor.
  local e = comp(300)
  H.assert.eq(e >= 316, true, "a frame wider than the pin is not cut off")
  SE.pin_canvas(nil, nil)
  imgui, tilegfx = real_imgui, real_tilegfx
end)
