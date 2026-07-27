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

local function text(colour, s) imgui.TextColored(colour[1], colour[2], colour[3], colour[4], s) end

--[[ state = {
       player, char, ptr, prev_ptr,
       block, index,        -- from AnimNames.lookup
       frame,               -- block.seq[index]
       screen,              -- SpriteExplorer.screen_tiles(objtap)
       frozen,
     } ]]
function SpriteExplorer.draw(state)
  local changed = state.ptr ~= state.prev_ptr

  text(WHITE, ("%s   ptr "):format(state.player or "P1"))
  imgui.SameLine()
  text(changed and HOT or DIM, ("0x%06X"):format(state.ptr or 0))

  if not state.block then
    text(RED, "UNNAMED — this pointer is in no annotated block")
    text(DIM, "Either an unnamed gap, or a character the annotations")
    text(DIM, "do not cover. Demitri is the one with 111 named moves.")
    return
  end

  text(GREEN, state.block.label)
  imgui.SameLine()
  text(WHITE, ("  frame %d/%d"):format(state.index or 0, state.block.frames))

  text(state.block.confirmed and GREEN or DIM,
       state.block.confirmed and "confirmed by input"
                             or "label UNCONFIRMED (Ghidra annotation, untested)")

  local frame = state.frame
  if not frame then
    text(RED, "no sprite-list recorded for this frame")
    return
  end

  local tiles, sizes = frame.tiles or {}, frame.sizes or {}
  local page, hits, total = SpriteExplorer.resolve_page(tiles, state.screen or {})

  text(WHITE, ("sprite-list 0x%06X   pieces %d"):format(frame.list or 0, #tiles))

  -- A skipped tick has nothing freshly drawn to compare against. Saying so is
  -- the difference between "the database is wrong" and "there is no evidence
  -- this tick" -- which is exactly the distinction that makes a wall of red
  -- misleading rather than informative.
  if state.stale then
    text(HOT, "tick SKIPPED - comparison held from the last drawn frame")
  end

  if page then
    text(GREEN, ("page 0x%05X   %d/%d pieces on screen"):format(page, hits, total))
  else
    text(RED, ("page UNRESOLVED   best %d/%d"):format(hits, total))
    -- Before blaming the database, check the obvious alternative: the screen
    -- may be showing the PREVIOUS animation frame. The drawn image lags the
    -- logic state (the same delay cps2-hitboxes compensates for with its
    -- delay buffer), so at a transition the live pointer has already moved on
    -- while the pixels have not. That is a timing fact, not a mismatch, and
    -- calling it out is the difference between a diagnosis and a wall of red.
    local lag = state.prev_frame and state.prev_frame.tiles
    if lag then
      local lp, lh = SpriteExplorer.resolve_page(lag, state.screen or {})
      if lp and lh > hits then
        text(HOT, ("screen matches the PREVIOUS frame (%d/%d on page 0x%05X)")
                    :format(lh, #lag, lp))
        text(DIM, "display lag, not a database error — the pointer moved first.")
      end
    end
    text(DIM, "0 hits can also mean this player simply is not drawing;")
    text(DIM, "a tie means two pages score alike — neither is trusted.")
  end

  imgui.Separator()
  for _, row in ipairs(SpriteExplorer.compare(tiles, sizes, page, state.screen or {})) do
    local w, h = SpriteExplorer.dims(row.size)
    text(row.drawn and GREEN or RED,
         ("  0x%04X  %s  %s"):format(
            row.tile,
            w and ("%dx%d"):format(w, h) or "?x?",
            row.resolved and ("-> 0x%05X"):format(row.resolved) or "-"))
  end
end

return SpriteExplorer
