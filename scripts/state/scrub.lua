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

-- ---------------------------------------------------------------------
-- The DRAG, as a state machine over pointer samples
-- ---------------------------------------------------------------------

--[[
  A SCRUB IS A GESTURE, NOT A STREAM OF CLICKS, and this is the whole rule.

  The click path asks "which cell was pressed"; a drag asks "which cell am I on
  NOW, and is that a different one from the cell I last acted on". Everything
  that makes the second question cheap is in here, pure, so it is checked
  without a rig -- scripts/tests/scrub_spec.lua sweeps it.

      Scrub.drag(prev, { pressed, down, off }) -> d

    pressed  the PRESS EDGE       (imgui.IsMouseClicked(0))
    down     the BUTTON LEVEL     (imgui.IsMouseDown(0))
    off      the cell under the pointer, or nil when it is not on the tape

  Both mouse readings are needed and they are not interchangeable. The edge
  opens a gesture; the level continues it. Using the level to open would mean a
  press that began ANYWHERE in the window and wandered onto the tape starts
  scrubbing, which is a press the user never aimed at a cell. Using the edge to
  continue is not possible at all -- it is true for exactly one frame.

  `d` is returned every frame and carries:

    active  is a gesture in progress
    action  "begin" | "step" | "hold" | "end" | nil
    seek    the offset to seek to THIS frame, or nil -- THE ONLY OUTPUT THAT
            MOVES ANYTHING. `hold` and `end` never carry one.
    origin  the cell the gesture opened on
    at      the cell last ACTED on (not the cell under the pointer)
    steps   how many seeks this gesture has asked for
    frames  how many frames it has lasted, for a probe

  ---------------------------------------------------------------------------
  ONE SEEK PER CHANGED CELL, NOT ONE PER FRAME.
  ---------------------------------------------------------------------------

  A seek is a `SpecLoadFrom` plus an announcement to scripts/core/machine-jump.lua's
  subscribers plus a `PhaseFeed.republish`. At 5px per tick a hand moving slowly
  sits on one cell for many frames, and re-seeking to the cell the machine is
  ALREADY on is that whole cost for a state that does not change. So `step` is
  emitted only when the cell differs from `at`, and `at` is the cell last acted
  on rather than the cell last hovered -- otherwise a pointer wobbling across a
  boundary would re-seek to a cell it never left.

  The other half of the bound is that this is driven from a DRAWN FRAME, so a
  hand crossing thirty cells in one frame produces ONE step, to the cell it
  ended on. The twenty-nine it passed through are not visited: nothing would
  see them, and seeking through them is twenty-nine loads for no picture.

  ---------------------------------------------------------------------------
  OFF THE TAPE MID-DRAG IS `hold`, NOT `end`, AND NOT A CLAMP.
  ---------------------------------------------------------------------------

  The band is about twenty pixels tall and a horizontal drag leaves it
  constantly; ending the gesture there would make the tape feel like it drops
  the pointer. Ending on the track's own ends would be worse -- that is where
  you are heading when you drag to the edge.

  So the gesture survives and simply stops acting: the machine stays on the
  last cell it landed on and picks the drag up again when the pointer comes
  back. Note what that gives for free at the track's end -- you passed through
  the edge cell to get there, so holding IS stopping at the edge, which is what
  `rewind.seeknearest`'s own luadoc says a scrubber wants. No clamp rule is
  invented to produce it, so there is no second rule to disagree with the first.

  ---------------------------------------------------------------------------
  RELEASE COMMITS. It does not return you to `origin`.
  ---------------------------------------------------------------------------

  `origin` is carried anyway, because a caller may want to say how far the
  gesture travelled -- but nothing here seeks back to it. Two reasons, and the
  second is the one that decides it:

    * the machine has been ON the cells you dragged over the whole time, and
      the picture has been showing them (scripts/state/scrub-live.lua's pause
      is what makes that true). A release that jumped back would undo the
      choice at the exact instant the user stopped to look at it.
    * there is nothing on screen offering a cancel, so a revert would be an
      unsignposted behaviour. A gesture that can only be abandoned by a rule
      nobody was told about is a gesture that will be reported as a bug.

  `end` therefore emits no seek: by construction `at` already IS where the
  pointer left off, so committing is doing nothing.
]]

Scrub.DRAG = {
  open  = "begin",
  move  = "step",
  hold  = "hold",
  close = "end",
}

-- A fresh idle state. A FUNCTION rather than a shared constant, for
-- `PhaseFeed.reset`'s reason: a shared table is a table a caller can write
-- into, and the next gesture would open on somebody else's leftovers.
function Scrub.drag_idle()
  return { active = false, action = nil, seek = nil,
           origin = nil, at = nil, steps = 0, frames = 0 }
end

function Scrub.drag(prev, s)
  s = s or {}
  local down    = s.down and true or false
  local pressed = s.pressed and true or false
  local off     = tonumber(s.off)

  local was = (type(prev) == "table" and prev.active) and prev or nil

  -- CLOSE. Driven by the LEVEL going false rather than by the release edge, so
  -- a frame on which no callback ran cannot strand a gesture open: the level is
  -- a state and the edge is one frame's event, and only one of them can be
  -- missed.
  if was and not down then
    return { active = false, action = Scrub.DRAG.close, seek = nil,
             origin = was.origin, at = was.at,
             steps = was.steps or 0, frames = (was.frames or 0) + 1 }
  end

  -- OPEN. The press edge, and only over a cell -- see the header for why a
  -- press that began off the tape must never become a scrub.
  if not was then
    if pressed and down and off then
      return { active = true, action = Scrub.DRAG.open, seek = off,
               origin = off, at = off, steps = 1, frames = 1 }
    end
    return Scrub.drag_idle()
  end

  -- CONTINUE.
  local frames = (was.frames or 0) + 1
  if off and off ~= was.at then
    return { active = true, action = Scrub.DRAG.move, seek = off,
             origin = was.origin, at = off,
             steps = (was.steps or 0) + 1, frames = frames }
  end
  return { active = true, action = Scrub.DRAG.hold, seek = nil,
           origin = was.origin, at = was.at,
           steps = was.steps or 0, frames = frames }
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
