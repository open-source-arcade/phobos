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
SpriteExplorer.MAX_TILES_PER_PIECE = 8   -- keeps one piece to one row

-- True when the emulator is new enough to draw tiles at all. Older builds
-- have neither binding, and the panel must degrade to the numeric list
-- rather than render nothing.
function SpriteExplorer.can_draw_tiles()
  return tilegfx ~= nil and tilegfx.tile ~= nil and imgui.Image ~= nil
end

-- Draws one piece as its own w x h grid. Returns true if anything was drawn.
function SpriteExplorer.draw_piece(tile, size, pal)
  if not SpriteExplorer.can_draw_tiles() then return false end
  local w, h = SpriteExplorer.dims(size)
  w, h = w or 1, h or 1
  local px = 16 * SpriteExplorer.SCALE
  local drew, budget = false, SpriteExplorer.MAX_TILES_PER_PIECE
  for row = 0, h - 1 do
    for col = 0, w - 1 do
      if budget <= 0 then break end
      -- CPS2 lays a block's tiles out consecutively, across then down.
      local ok, s = pcall(tilegfx.tile, tile + row * w + col, pal or 0)
      if ok and s then
        if drew then imgui.SameLine() end
        pcall(imgui.Image, s, px, px)
        drew, budget = true, budget - 1
      end
    end
  end
  return drew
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
    blanks(SpriteExplorer.HEADER_LINES - used + SpriteExplorer.ROWS)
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
    blanks(SpriteExplorer.HEADER_LINES - used + SpriteExplorer.ROWS)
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
    line(GREEN, ("page 0x%05X   %d/%d pieces on screen"):format(page, hits, total))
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

  imgui.Separator()

  local rows = SpriteExplorer.compare(tiles, sizes, page, state.screen or {})
  local shown = math.min(#rows, SpriteExplorer.ROWS)
  for i = 1, shown do
    local row = rows[i]
    local w, h = SpriteExplorer.dims(row.size)
    -- The last visible row doubles as the overflow notice, so a 32-piece
    -- frame still occupies exactly ROWS lines.
    if i == shown and #rows > SpriteExplorer.ROWS then
      text(DIM, ("  ... and %d more piece(s)"):format(#rows - shown + 1))
    else
      -- The sprite first, the data as its label. Drawing needs the RESOLVED
      -- (page + tile) number, since that is what indexes the decoded gfx ROM
      -- -- the stored 16-bit number alone lands in the wrong 64K page.
      local drew = false
      if row.resolved then
        drew = SpriteExplorer.draw_piece(row.resolved, row.size, state.pal)
        if drew then imgui.SameLine() end
      end
      text(row.drawn and GREEN or RED,
           ("%s0x%04X  %s  %s"):format(
              drew and " " or "  ",
              row.tile,
              w and ("%dx%d"):format(w, h) or "?x?",
              row.resolved and ("-> 0x%05X"):format(row.resolved) or "-"))
    end
  end
  blanks(SpriteExplorer.HEADER_LINES - used + SpriteExplorer.ROWS - shown)
end

return SpriteExplorer
