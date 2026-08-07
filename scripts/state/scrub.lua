--[[
  Scrubbing the tape: which cell can the machine actually be put back on, and
  what happens if you ask for one that it cannot.

  THE STORE ALREADY EXISTS AND THIS DOES NOT BUILD ONE. `rewind.*` is armed in
  every build (`run.cpp:266`/`:325`), RAM-resident, FIFO, ~900 states over ~15
  seconds, 307 MiB already allocated, with 22 Lua bindings. phobos called it
  zero times. A second ring alongside it would be the worst available outcome:
  two stores of the same frames, drifting.

  *** THE ONE THING THAT MUST NOT BE FUDGED. ***

  The ring is FRAME-granular and the tape is TICK-granular, and they are not the
  same clock. `RewindCapture` runs at the top of `RunFrame`, BEFORE `SpecStep`,
  so a retained state is the machine as it was before the FIRST logic tick of
  that frame. VSAV computes one to two ticks per frame, so:

      game_speed 0    1 tick/frame     every cell is landable
      game_speed 8    ~1.33 ticks      about one cell in four is not
      game_speed 14/15  ~2 ticks       about one cell in two is not

  A scrubber that silently lands three ticks from where the user pointed is
  worse than one that refuses, and it is the same class of lie as an airborne
  `actionable` reporting 45 when the truth was 117. So this module's whole job
  is to answer, per cell, BEFORE the click: can the machine go here, and if not,
  what would happen instead.

  THREE STATES, NOT TWO, because "cannot" has two different causes and they call
  for different things:

    landable   the ring holds this cell's frame AND this cell is the first tick
               of it. A seek puts the machine exactly here.
    near       the ring holds the frame, but this is a LATER tick within it, so
               the state predates the cell by one or more ticks. Seeking works
               and lands early, by a known amount.
    gone       the frame has aged out of the ring. Nothing to seek to.

  `near` is the interesting one and it is why `rewind.seeknearest` is a trap
  used bare: it always succeeds, so a caller that just calls it can never tell
  the user they were moved. This module returns the distance, and the caller
  is expected to say it out loud.

  PURE. `ring` is injected -- a table of `has(frame)`, `oldest()`, `newest()` --
  so every rule here is testable with literals, including a ring state you
  cannot produce by playing. `scripts/state/scrub-live.lua` has the two lines
  that bind it to the real `rewind.*`.
]]

local Scrub = {}

Scrub.STATE = {
  landable = "landable",
  near     = "near",
  gone     = "gone",
  unknown  = "unknown",   -- the cell carries no frame stamp at all
}

-- ---------------------------------------------------------------------
-- Pixels to cells
-- ---------------------------------------------------------------------

-- WHICH CELL A PIXEL IS, and it is the exact inverse of the tape's own rule.
--
--     draw:   x = centre + off * px
--     here:   off = round((x - centre) / px)
--
-- ROUNDED, NOT TRUNCATED. Truncation biases every click one cell toward the
-- left on the past half and toward now on the future half -- a systematic
-- half-cell error that is invisible at 5px per tick and lands the user on the
-- wrong tick about half the time.
function Scrub.cell_at(x, centre, px)
  if type(x) ~= "number" or type(centre) ~= "number" then return nil end
  px = px or 5
  if px < 1 then px = 1 end
  local off = (x - centre) / px
  return math.floor(off + 0.5)
end

-- Where a cell's left edge sits, so a caller can highlight what it is about to
-- act on. The inverse of the above, and they are asserted to round-trip.
function Scrub.x_of(off, centre, px)
  px = px or 5
  return centre + off * px
end

-- ---------------------------------------------------------------------
-- What the machine can actually give you
-- ---------------------------------------------------------------------

-- `cells` is `PhaseFeed.recent(player)` -- oldest first, each carrying `cframe`
-- and `first`. `off` is a tick offset from now: 0 is the newest recorded tick,
-- negative is the past. Positive offsets are the PROJECTION, which has not
-- happened and can never be seeked to -- that is `gone`, not a near miss.
function Scrub.cell_for(cells, off)
  if type(off) ~= "number" or off > 0 then return nil end
  local n = #cells
  local i = n + off          -- off 0 -> the newest entry
  if i < 1 or i > n then return nil end
  return cells[i]
end

-- The verdict for one cell. Returns { state, frame, behind } where `behind` is
-- how many ticks EARLIER than the requested cell a seek would land -- 0 for
-- landable, >0 for near, nil for gone.
function Scrub.classify(cells, off, ring)
  local cell = Scrub.cell_for(cells, off)
  if not cell then
    -- Off the recorded tape entirely: either ahead of now (a projection) or
    -- older than the ring of ticks we kept.
    return { state = Scrub.STATE.gone, frame = nil, behind = nil }
  end
  if type(cell.cframe) ~= "number" then
    -- No stamp. Says so rather than guessing landable, because a wrong
    -- "landable" is the failure this module exists to prevent.
    return { state = Scrub.STATE.unknown, frame = nil, behind = nil }
  end
  if not (ring and ring.has and ring.has(cell.cframe)) then
    return { state = Scrub.STATE.gone, frame = cell.cframe, behind = nil }
  end
  if cell.first then
    return { state = Scrub.STATE.landable, frame = cell.cframe, behind = 0 }
  end
  -- A later tick of a retained frame. Count back to the frame's first tick:
  -- that is exactly how far early the seek will land.
  local behind, i = 0, (#cells + off)
  while i > 1 and cells[i] and not cells[i].first
        and cells[i].cframe == cell.cframe do
    behind = behind + 1
    i = i - 1
  end
  return { state = Scrub.STATE.near, frame = cell.cframe, behind = behind }
end

-- Every cell's verdict in one pass, keyed by tick offset, so the renderer asks
-- once per draw rather than once per cell. Only the PAST is classified: the
-- future is a projection and has no state by definition.
function Scrub.classify_all(cells, ring, limit)
  local out = {}
  local n = #cells
  limit = limit or n
  for off = 0, -(limit - 1), -1 do
    if n + off < 1 then break end
    out[off] = Scrub.classify(cells, off, ring)
  end
  return out
end

-- ---------------------------------------------------------------------
-- The plan, and the sentence that goes with it
-- ---------------------------------------------------------------------

-- WHAT A CLICK WOULD DO, decided BEFORE anything moves.
--
-- Returns { ok, frame, behind, action, message }. `action` is one of
-- "seek" / "seek_early" / "refuse". `message` is what to show the user and it
-- is never silent about a move: rule 3 of this whole feature is that a seek
-- which did not land where you pointed must say so and by how much.
function Scrub.plan(cells, off, ring)
  local c = Scrub.classify(cells, off, ring)
  if c.state == Scrub.STATE.landable then
    return { ok = true, frame = c.frame, behind = 0, action = "seek",
             message = nil }        -- nothing to say: it did what you asked
  end
  if c.state == Scrub.STATE.near then
    return { ok = true, frame = c.frame, behind = c.behind,
             action = "seek_early",
             message = ("moved %d tick%s early -- no state for that tick")
                       :format(c.behind, c.behind == 1 and "" or "s") }
  end
  if c.state == Scrub.STATE.unknown then
    return { ok = false, frame = nil, behind = nil, action = "refuse",
             message = "that tick was never stamped" }
  end
  return { ok = false, frame = c.frame, behind = nil, action = "refuse",
           message = (off or 0) > 0 and "that has not happened yet"
                     or "that far back is no longer held" }
end

-- HOW MUCH OF THE TAPE IS SCRUBBABLE AT ALL, as a sentence for the strip.
--
-- The honest headline number is not the ring's depth in frames -- it is how
-- many of the CELLS ON SCREEN can actually be reached, which at speed 8 is
-- about three quarters of them and at 14/15 about half. A user who is told
-- "15 seconds of rewind" and finds every other cell refusing has been misled
-- by a true number answering the wrong question.
function Scrub.coverage(cells, ring, limit)
  local all = Scrub.classify_all(cells, ring, limit)
  local n, landable, near, gone = 0, 0, 0, 0
  for _, c in pairs(all) do
    n = n + 1
    if c.state == Scrub.STATE.landable then landable = landable + 1
    elseif c.state == Scrub.STATE.near then near = near + 1
    else gone = gone + 1 end
  end
  return { cells = n, landable = landable, near = near, gone = gone }
end

return Scrub
