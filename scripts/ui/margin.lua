--[[
  The live half of the margin panels: read the settings, resolve them, hand the
  result to the shell. Every decision it makes lives in
  scripts/ui/margin-layout.lua, which is pure and specced; this file is the
  part that talks to `margin.*` and to globals, and is therefore the part a
  spec cannot check.

  WHAT THE SHELL DRAWS, AND WHO DECIDES IT
    - the input columns are drawn by C++ from the emulator's OWN per-frame
      input ring (input_history_data.cpp). Nothing here sends rows. That is
      deliberate: the data already exists natively, and 80 entries x 7 icons x
      2 players per frame is the exact load that once overflowed the Lua
      overlay's one-shot texture list into a use-after-free.
    - the top/bottom bands are drawn from what Lua publishes, because Lua is
      what computes them. The phase legend is the first tenant.

  WHY THIS IS NOT THE hires OVERLAY. Two reasons, and the second is the one
  that settled it: the overlay is clipped to the game view and offset to the
  game IMAGE, so it fundamentally paints on the play area; and its text is
  GDI-rasterised from a bundled PIXEL font (PixelMplus12 by default -- the
  other three bundled faces are pixel fonts too). The shell's ImGui context
  draws with M+ 1p Regular, a real proportional TTF. A margin panel gets that
  for free; an overlay one cannot get it at all.
]]

local MarginLayout = require('scripts.ui.margin-layout')

local Margin = {}

-- The legend's current rows, as PhaseStrip.legend_entries() returns them:
-- an ordered array of { key = string, col = colour }. Held here rather than
-- read out of phase-strip, so the strip pushes and this module never has to
-- know when the strip recomputes.
local legend_rows = {}

-- Colour name -> chip kind. The shell owns the palette (one place to change
-- it), so what crosses the seam is what a chip MEANS, not what colour it is.
-- Unrecognised keys are "info", which is the honest default for "a phase we
-- have not classified" -- unlike a kind STRING typo, which the binding raises
-- on, because that is a script bug rather than a new phase.
local KIND_FOR_KEY = {
  startup   = "warn",
  active    = "bad",
  recovery  = "info",
  free      = "good",
  committed = "warn",
  skipped   = "accent",
}

--[[
  set_legend(rows)

  Called by whoever owns the legend (today scripts/ui/phase-strip.lua) with the
  rows it would otherwise have drawn on the game. Pure bookkeeping: the actual
  publication happens in Margin.tick(), so the legend does not have to know
  which region it ended up in or how often the shell reads.

  Passing nil or {} is meaningful and different from never calling: it says
  "the legend is empty right now", which the band draws as an empty band rather
  than as "no publisher".
]]
function Margin.set_legend(rows)
  legend_rows = rows or {}
end

--[[
  THE SCRUB RIBBON'S KEY, and it is the only thing on this band that the lane
  vocabulary cannot name.

  The ribbon is 3px of ink above both player blocks answering "can the machine
  be put back on this tick?" (fbneo-rr `c7fb4efa2`, inside MarginLayout.TAPE's
  4px `pad_y`, costing the game no height). It carries FOUR marks and nothing
  on screen said what they meant.

  IT IS WORDS, AND NOT BECAUSE WORDS WERE EASIER. A chip is a translucent
  rounded rect with TEXT tinted by one of five `kind` colours -- that is the
  whole of it (margin_panels.cpp's DrawBand: AddRectFilled + AddText with
  ChipColour(kind)). There is no swatch, no shape, no per-chip colour. So a
  colour-swatch chip is not merely the wrong instrument for a distinction that
  is THICKNESS -- it does not exist on this band at all, and inventing one
  means C++. The marks are shapes, shapes have names, and the names below are
  the implementer's own from `c7fb4efa2`: an unbroken RAIL, the same rail
  THINNED, a COMB with gaps, and no ink.

  FIVE CHIPS, NOT ONE SENTENCE. `MARGIN_CHIP_TEXT_MAX` is 40 and CopyField cuts
  at len >= 40, so 39 bytes is the most a chip can carry uncut; a one-sentence
  key ("scrub: rail=landable thin=near comb=gone blank=unknown", 54 bytes)
  comes out cut to 36 chars plus "..." with a red "0 dropped, 1 cut" under it.
  Every text here is well inside 39 and `margin_layout_spec` sweeps them.

  `unknown` GETS A CHIP, and it is the one worth arguing about because it
  paints NOTHING. It is in for the reason the blank is load-bearing: blank is
  also exactly what an ABSENT publication looks like, and that identity is the
  feature rather than a gap ("unknown and outside the row are the same fact").
  A key that lists three marks teaches the reader that blank is the fourth
  answer -- "not reachable" -- which is the inverse of the claim this whole
  design refuses to make. Naming it is what keeps the blank a refusal.

  It is also what makes a PERMANENT key honest. The legend has been permanent
  since `e41c945`, and a chip that came and went would change the chip line
  count at most band widths, which moves the game rect while you are playing --
  the defect margin-layout.lua's THICK_PX note exists to prevent. When nothing
  publishes a scrub row the ribbon is entirely blank, and `blank=unknown` is
  true of that picture, so the key never describes a mark that is not there.

  `accent` ON THE HEADING because margin_publish.h says that is what it is for
  -- "a legend needs [accent] for 'this is the key/heading chip'". (`skipped`
  also maps to accent above; that collision is pre-existing and `[OPEN]`.)

  NOT ROUTED THROUGH PhaseStrip.legend_entries(). That table is also the tape's
  HIDE VOCABULARY (`kinds`, in tape_from_layouts below) and the palette index
  `colour_index` builds, so a row added there becomes a bogus Input Viewer
  checkbox and a bogus palette key. The ribbon is drawn by the band from the
  row THIS module packs, so its caption belongs here.

  WHAT IT COSTS. `[MEASURED 2026-08-07, offline]` swept over band widths
  600..2000 against the 20-entry legend: exactly one chip line (+25px =
  chip_h 22 + gap_y 3) at 600-643, 702-969 and 1410-1899, and nothing
  elsewhere. Bounded at +25px, never more. At the rig's measured 1041px shell
  it is FREE -- the second chip line goes 390px -> 880px of 1041. For scale,
  ANY added chip at all costs a line at 702-727 and 1410-1435, so a slice of
  that is irreducible rather than this key's doing.
]]
Margin.SCRUB_KEY_CHIPS = {
  { text = "scrub:",        kind = "accent" },
  { text = "rail=landable", kind = "info"   },
  { text = "thin=near",     kind = "info"   },
  { text = "comb=gone",     kind = "info"   },
  { text = "blank=unknown", kind = "info"   },
}

-- Mirrored from MARGIN_CHIP_TEXT_MAX (40) in fbneo-rr's margin_publish.h:
-- CopyField cuts when len >= cap, so 39 bytes is the longest uncut text. Here
-- so a spec can assert it rather than a screenshot discovering it.
Margin.CHIP_TEXT_MAX = 39

-- The legend rows as chips, in order. Pure, so the mapping is checkable.
function Margin.legend_chips(rows)
  local chips = {}
  for _, r in ipairs(rows or {}) do
    local key = r.key or tostring(r)
    chips[#chips + 1] = { text = key, kind = KIND_FOR_KEY[key] or "info" }
  end
  -- LAST, after every lane chip, and only onto a legend that has something in
  -- it. Two separate rules:
  --
  --   last     the reading order is the lanes and then the thing drawn above
  --            them -- and DrawBand's overflow ("+N") drops from the END, so a
  --            band too short to show everything sacrifices the scrub key
  --            before it sacrifices a lane name, which is the right priority.
  --   non-empty  `set_legend({})` means "the legend is empty right now", which
  --            is a different fact from "no publisher" and the band draws it as
  --            an empty band. Appending here unconditionally would make that
  --            state unreachable and turn an empty legend into a one-line one.
  if #chips > 0 then
    for _, c in ipairs(Margin.SCRUB_KEY_CHIPS) do
      -- Copied, not shared: the constant must survive a caller mutating a chip.
      chips[#chips + 1] = { text = c.text, kind = c.kind }
    end
  end
  return chips
end

-- ------------------------------------------------------------- the tape ----
--
-- The scrolling timeline that shares the legend's band. Held here for the same
-- reason `legend_rows` is: the strip PUSHES, and this module never has to know
-- when the strip recomputes.
--
-- nil and an empty cell list are DIFFERENT. nil is "no tape at all", and the
-- band is exactly what it was before this existed. An empty list is "I am
-- running and there is nothing on the tape right now", which reserves the room
-- so the tape does not appear and disappear as a round starts and ends -- the
-- band's height comes out of the game's, and a height that flickers moves the
-- game image while you are playing.
local tape_payload = nil

--[[
  set_tape(payload)

  Called by whoever owns the phase model (today scripts/ui/phase-strip.lua) with
  the cells it would otherwise have drawn on the game. `payload` is what
  `tape_from_layouts` returns, or nil to stop publishing a tape.
]]
function Margin.set_tape(payload)
  tape_payload = payload
end

--[[
  hidden_kinds() -> { [key] = true }

  WHICH LANES THE USER SWITCHED OFF, read back from the shell. The Input Viewer
  panel's checkboxes are the only writer; this is the read side, and it is
  read-only by design -- the same contract `viewer_mode` and `input_lane` keep.

  Returns an EMPTY SET, never nil, on a build with no margin seam or before the
  shell has laid out once. That default is the safe one: nothing hidden. A nil
  here would have every caller writing `or {}` and one of them would forget.
]]
function Margin.hidden_kinds()
  local out = {}
  if type(margin) ~= "table" or type(margin.layout) ~= "function" then return out end
  local ok, geom = pcall(margin.layout)
  if not ok or type(geom) ~= "table" then return out end
  for _, k in ipairs(geom.hidden_kinds or {}) do out[k] = true end
  return out
end

--[[
  hide_filter(hidden, key_of) -> a table for PhaseStrip.filters.hide

  DRIVES THE FILTER THAT ALREADY EXISTS RATHER THAN ADDING ONE. phase-strip's
  `visible()` asks `f.hide[l.label]`, and the checkbox names a legend KEY --
  "slide" -- while a label is a phrase -- "roll slide", "active 3/7". Those do
  not compare, and the obvious fix, a second key-based branch in the strip,
  would be a second filter: the strip drawn over the game and the tape in the
  band would each have their own, and they would come to disagree.

  So this returns a table whose __index resolves a LABEL through `key_of` and
  answers from the hidden set. Assign it to `PhaseStrip.filters.hide` and every
  existing caller -- the strip, the tape, `verify_ingame_strip`'s label-based
  hide -- goes on working unchanged, against one filter.

  Explicit label entries still win: they are stored in the table itself, and
  __index is only consulted on a miss. So `filters.hide["reversal"] = true`
  keeps meaning what it meant.
]]
function Margin.hide_filter(hidden, key_of)
  hidden = hidden or {}
  return setmetatable({}, { __index = function(_, label)
    if type(label) ~= "string" or type(key_of) ~= "function" then return nil end
    local ok, k = pcall(key_of, label)
    if not ok or k == nil then return nil end
    return hidden[k] or nil
  end })
end

--[[
  hidden_count(labels, hidden, key_of) -> n

  HOW MANY OF THE THINGS THE MODEL PUBLISHED ARE BEING HIDDEN, counted from the
  publication rather than from the drawing -- because the drawing no longer has
  them, and a count taken after the fact is always zero.

  This is the number the tape puts on its own face. It is also the property
  `verify_ingame_strip` already asserts one level down ("the filtered label was
  actually present to be hidden"): a filter matching nothing gives 0 here, and 0
  is exactly what a checkbox that hides something it was never showing looks
  like. Pure, so a spec can perturb it.
]]
function Margin.hidden_count(labels, hidden, key_of)
  if not hidden or type(key_of) ~= "function" then return 0 end
  local n = 0
  for _, label in ipairs(labels or {}) do
    local ok, k = pcall(key_of, label)
    if ok and k ~= nil and hidden[k] then n = n + 1 end
  end
  return n
end

--[[
  key_resolver(entries, colour_of) -> f(label) -> key, info

  A BRIDGE, AND IT SHOULD NOT SURVIVE. `key_for` in phase-strip.lua is the one
  mapping from a model label to a legend key ("roll slide" -> "slide", "active
  3/7" -> "active"); it is local to that module, and this module cannot require
  phase-strip anyway -- phase-strip requires THIS one, so the dependency would
  be a cycle.

  Rather than write a second copy of that prefix table -- which is the mistake
  this repo pays for most often -- this INVERTS the palette. `colours_for` and
  `legend_entries` are both exported, one palette is read by both, so
  colour(label) -> key is the same mapping read backwards.

  IT CAN GO AMBIGUOUS AND IT SAYS SO. Two legend keys sharing a hue would make
  the inversion pick one arbitrarily, so those keys are dropped and named in
  `info.ambiguous`; a caller that finds a non-empty list must not trust the
  resolver. [MEASURED 2026-08-07] all 17 entries are distinct hues today, so it
  is empty -- but "today" is the whole reason it is checked rather than assumed.

  THE FIX IS ONE LINE IN phase-strip.lua: `PhaseStrip.key_for = key_for`, then
  callers pass that directly and this function deletes.
]]
function Margin.key_resolver(entries, colour_of)
  local by_col, dup = {}, {}
  for _, e in ipairs(entries or {}) do
    if e.col ~= nil then
      if by_col[e.col] ~= nil and by_col[e.col] ~= e.key then
        dup[#dup + 1] = e.key
        by_col[e.col] = false
      elseif by_col[e.col] == nil then
        by_col[e.col] = e.key
      end
    end
  end
  local info = { ambiguous = dup }
  local f = function(label)
    if type(colour_of) ~= "function" then return nil end
    local ok, c = pcall(colour_of, label)
    if not ok then return nil end
    local k = by_col[c]
    if k == false then return nil end
    return k
  end
  return f, info
end

-- The colour a legend key is drawn in, from the strip's own palette. One
-- lookup, so the tape's cells and the legend's chips cannot end up different
-- colours for the same phase.
function Margin.colour_index(entries)
  local out = {}
  for _, e in ipairs(entries or {}) do out[e.key] = e.col end
  return out
end

-- HOW FAR BACK A LANE'S HISTORY IS CARRIED. The publication is capped at 128
-- cells across BOTH players (MARGIN_MAX_TAPE_CELLS), and past segments are the
-- only unbounded producer -- so without a per-lane bound a player with a busy
-- history would spend the whole budget and the other player's tape would be
-- empty, which reads as "P2 did nothing" rather than as "we ran out of room".
-- past_segments() walks NEWEST FIRST, so a cap here keeps the recent end.
Margin.TAPE_PAST_PER_LANE = 40

--[[
  tape_from_layouts(opts) -> payload for set_tape()

  PURE, and that is the whole reason it is in this file rather than in the
  strip: it is the transform a spec can sweep. `PhaseStrip.layout()` already
  returns everything in TICK OFFSETS FROM NOW -- bars, past, events and skips --
  so this changes no coordinate. It flattens four lists into one cell list and
  attaches the colour and the legend key.

  NOTHING HERE DIVIDES BY A SPAN, and nothing may be added that does. The
  publication is in ticks and the renderer multiplies by a constant; a
  normalisation at this seam would re-introduce the sliding-cell defect that
  three rounds of work removed from phase-strip.lua.

  opts:
    layouts   { [0] = g, [1] = g } -- PhaseStrip.layout() results; nil is fine
    labels    { [0] = "P1 23", [1] = "P2" }
    entries   PhaseStrip.legend_entries() -- the palette AND the hide vocabulary
    key_of    label -> legend key (PhaseStrip.key_for, or key_resolver's f)
    hidden    how many published lanes the STRIP's filter already removed
    hidden_set { [key] = true } -- see below

  `hidden_set` IS COMPENSATING FOR A GAP, AND IT SHOULD NOT HAVE TO.

  `[MEASURED 2026-08-07]` `PhaseStrip.layout()` applies `visible()` -- and so
  `filters.hide` -- to `pub.lanes` ONLY. `out.past` is copied straight out of
  `past_segments()` (phase-strip.lua:387) and `out.events` straight out of the
  feed (:405); neither is filtered. So unticking a lane hides it from the CLAIM
  and leaves it in the HISTORY.

  On the strip drawn over the game that was easy to miss. On a tape, where the
  past is half the picture, it is the whole complaint: verify_margin_tape saw
  'slide' hidden on 14 of the 42 ticks it was present, and the other 28 were
  past segments. So this applies the SAME set to the cells the strip's filter
  never reached, and counts what it removed into `hidden`.

  IT IS NOT A SECOND FILTER -- it is the same policy applied to the rows the
  first one does not cover, which is why it takes the set rather than deciding
  anything. THE FIX BELONGS IN phase-strip.lua: run `visible()` over `past` and
  `events` too, and this argument deletes along with the extra pass.
]]
function Margin.tape_from_layouts(opts)
  opts = opts or {}
  local entries = opts.entries or {}
  local colour  = Margin.colour_index(entries)
  local key_of  = opts.key_of
  local hidden_set = opts.hidden_set or {}
  local cells, lanes = {}, {}
  local dropped = 0

  -- Every cell goes through here, so a kind cannot reach the tape by being
  -- appended in a branch that forgot to check.
  local function emit(c)
    if hidden_set[c.kind] then dropped = dropped + 1; return end
    cells[#cells + 1] = c
  end

  local function key_for_label(label)
    if type(key_of) ~= "function" then return "fallback" end
    local ok, k = pcall(key_of, label)
    if ok and k then return k end
    return "fallback"
  end

  for lane = 0, 1 do
    local g = opts.layouts and opts.layouts[lane] or nil
    lanes[lane + 1] = {
      label = (opts.labels and opts.labels[lane]) or ("P" .. (lane + 1)),
      actionable = g and g.actionable or nil,
      -- THE BODY RIBBON, per player, packed here so it travels with the lane it
      -- describes rather than as a parallel array the two sides could index
      -- differently. nil when the caller published nothing for this player,
      -- which the renderer must draw as no ribbon at all -- NOT as a run of
      -- "standing".
      body = Margin.body_row(opts.body and opts.body[lane] or nil),
    }
    if g then
      -- THE PAST first, so everything else is drawn over it -- the same order
      -- draw_one uses, and the reason a span and its history read as one strip.
      local n = 0
      for _, p in ipairs(g.past or {}) do
        n = n + 1
        if n > Margin.TAPE_PAST_PER_LANE then break end
        local k = key_for_label(p.label)
        -- `or colour.fallback`, as the events branch below already does. A key
        -- with no legend row -- `key_for` answers with any `COL` name, and
        -- `pending`/`track`/`now` are in COL and are not legend keys -- would
        -- otherwise arrive as `col = nil`, which is a cell whose colour the far
        -- side has to invent. Grey is a wrong answer you can SEE; nil is one
        -- that looks like whatever the renderer defaults to.
        emit{ from = p.from, to = p.to, lane = lane, row = 0,
              shape = "full", kind = k, col = colour[k] or colour.fallback,
              disagreed = p.disagreed or false }
      end
      for _, sk in ipairs(g.skips or {}) do
        emit{ from = sk.from, to = sk.to, lane = lane, row = 0,
              shape = "full", kind = "skipped", col = colour.skipped }
      end
      -- The claim: one row per concurrent segment, as the model packed them.
      for _, b in ipairs(g.bars or {}) do
        local k = key_for_label(b.label)
        emit{ from = b.from, to = b.to, lane = lane, row = b.row or 0,
              shape = "span", kind = k, col = colour[k] or colour.fallback,
              pending = not b.known }
      end
      -- Events LAST, so a one-tick mark is on top of the spans it happened
      -- during. A span and an event are different things and the tape has to
      -- keep them so.
      for _, e in ipairs(g.events or {}) do
        local k = e.kind or "event"
        emit{ from = e.at or 0, to = (e.at or 0) + 1, lane = lane, row = 0,
              shape = "event", kind = k, col = colour[k] or colour.fallback }
      end
    end
  end

  local kinds = {}
  for _, e in ipairs(entries) do kinds[#kinds + 1] = e.key end

  -- THE BODY RIBBON'S TWO HUES, taken from the SAME palette index the cells
  -- use, so the ribbon and its legend row cannot end up different colours for
  -- the same state. The shell has a visible grey fallback if these are absent
  -- (an unpublished colour would otherwise be alpha 0, i.e. a ribbon that
  -- silently does not draw, which reads as the feature being broken).
  -- KEYED BY BodyLane.STATE's own words, so the ribbon, the legend row and the
  -- wire name are one string with no translation table between them. A state
  -- missing from here draws in the shell's grey fallback rather than at alpha
  -- 0, which is why an omission is visible instead of silent.
  local body_cols = { crouch   = colour.crouch,
                      guard    = colour.guard,
                      jumped   = colour.jumped,
                      launched = colour.launched }

  -- `hidden` is the WHOLE loss, from both halves: what the strip's own filter
  -- removed before this saw it, plus what the pass above removed. One number,
  -- because the tape draws one number and a partial count is worse than none.
  return { cells = cells, lanes = lanes, kinds = kinds,
           scrub = Margin.scrub_row(opts.scrub), body_cols = body_cols,
           hidden = (opts.hidden or 0) + dropped, dropped_here = dropped }
end

-- ---------------------------------------------------------------------
-- The scrub row: can the machine be put back on this tick?
--
-- NOT A PROPERTY OF A CELL, and that is the whole design decision. Reachability
-- is a fact about the MACHINE at a tick -- whether the rewind ring holds a
-- state for it -- so it is the same answer for P1 and P2 at that tick. Hanging
-- it on `MarginTapeCell` would store it once per lane per overlapping row, i.e.
-- up to six copies of one fact that CANNOT legitimately disagree, and the first
-- time they did the tape would be lying somewhere and right somewhere else.
-- One row over the shared time axis, published beside the cells.
--
-- FOUR STATES, NOT THREE. `scripts/state/scrub.lua` returns `unknown` when a
-- cell carries no frame stamp, and that is deliberately different from `gone`:
-- gone means the ring aged it out, unknown means we cannot say. Collapsing them
-- would turn "I don't know" into a claim, which is the exact failure that
-- module exists to prevent -- so the wire carries all four and 0 is `unknown`,
-- the value an unset byte already has.
Margin.SCRUB_CODE = { unknown = 0, landable = 1, near = 2, gone = 3 }
Margin.SCRUB_NAME = { [0] = "unknown", [1] = "landable", [2] = "near", [3] = "gone" }
-- Bounded for the same reason MARGIN_MAX_TAPE_CELLS is: a fixed-size array on
-- the far side. 256 covers the 200-tick horizon PhaseStrip.visible_ticks clamps
-- to, with room, and a longer past is truncated rather than silently wrapped.
Margin.SCRUB_MAX = 256

--[[
  ONE PACKER, TWO ROWS. `dense_row` is what `scrub_row` was; the body ribbons
  need byte-for-byte the same transform (a sparse map of tick offset -> name
  into a dense array the far side can index without searching, truncated from
  the OLDEST end) and writing it twice is how the two would come to disagree
  about which end gets dropped -- which is the one decision in here that matters
  and the one a reader would never think to check.

  `code_of` is passed in rather than a table, so a caller can bring a vocabulary
  whose unknown-name rule is its own. Both callers map an unrecognised name to
  their 0 -- "nothing to say" -- never to a state the far side would paint.
]]
local function dense_row(map, code_of, max)
  if type(map) ~= "table" then return nil end
  local lo, hi
  for off in pairs(map) do
    if type(off) == "number" then
      if not lo or off < lo then lo = off end
      if not hi or off > hi then hi = off end
    end
  end
  if not lo then return nil end
  -- Truncate from the OLDEST end: the ticks nearest the playhead are the ones a
  -- user is most likely to reach for, so a bounded row keeps those.
  if (hi - lo + 1) > max then lo = hi - max + 1 end
  local states = {}
  for off = lo, hi do states[#states + 1] = code_of(map[off]) end
  return { from = lo, states = states }
end

-- ------------------------------------------------------- the body ribbon ----
--
-- WHAT THE PLAYER'S OWN BODY WAS DOING, per tick, per player: crouching, or
-- guarding, or nothing to say. scripts/state/body-lane.lua owns the rule and
-- the vocabulary; this is only the packing.
--
-- PER PLAYER, unlike the scrub row, and that is the whole difference between
-- them. Reachability is a property of the MACHINE at a tick, so it is one row
-- over the shared axis and P1 and P2 cannot legitimately disagree. A body state
-- is a property of a PLAYER, so there are two rows and they disagree constantly
-- -- that is what the tape is for.
--
-- SAME BOUND AS THE SCRUB ROW, for the same reason: a fixed-size array on the
-- far side, covering the 200-tick horizon with room.
Margin.BODY_MAX = 256

-- `scrub` is PhaseStrip.layout()'s `out.scrub`: a SPARSE map of tick offset ->
-- state name, covering the past only (offsets <= 0). Returns a DENSE row the
-- far side can index without a search: { from = <lowest offset>, states = {…} },
-- states[1] being the state at `from`. nil when there is nothing to say, which
-- a reader must treat as "no scrub information" and NOT as "all landable".
function Margin.scrub_row(scrub)
  return dense_row(scrub, function(name)
    return Margin.SCRUB_CODE[name] or Margin.SCRUB_CODE.unknown
  end, Margin.SCRUB_MAX)
end

--[[
  body_row(map) -> { from = <lowest offset>, states = { code, ... } } or nil

  `map` is a SPARSE map of tick offset -> BodyLane state name ("guard",
  "crouch") for ONE player. Offsets are signed tick offsets from the playhead,
  the same axis every cell on this tape uses.

  nil when there is nothing to say, which a reader must treat as "no body
  information" and NOT as "this player was standing the whole time" -- the same
  refusal `scrub_row` makes, and it matters more here because "standing, not
  guarding" is genuinely the commonest state and its code is also 0. An absent
  row and an all-zero row draw identically ON PURPOSE (see body-lane.lua), but
  they are different publications and only the ROW is a measurement.
]]
function Margin.body_row(map)
  local BodyLane = require 'scripts.state.body-lane'
  return dense_row(map, BodyLane.code_of, Margin.BODY_MAX)
end

-- What the row says about one tick offset, by name -- the inverse of the
-- packing, so a probe reads the tape back in the vocabulary the model used
-- rather than comparing integers. An offset outside the row answers "none",
-- which is the same word an unset byte gets: outside the row we have nothing to
-- say, and that is exactly what `none` means.
function Margin.body_at(row, off)
  local BodyLane = require 'scripts.state.body-lane'
  if type(row) ~= "table" or type(row.states) ~= "table" then return "none" end
  local i = off - (row.from or 0) + 1
  return BodyLane.NAME[row.states[i]] or "none"
end

-- What the row says about one tick offset, by name. The inverse of the packing
-- above, so a probe reads the tape back in the same vocabulary the model used
-- rather than comparing integers -- and an offset outside the row answers
-- "unknown" rather than nil, because a caller that treats nil as false would
-- read "no information" as "not landable".
function Margin.scrub_at(row, off)
  if type(row) ~= "table" or type(row.states) ~= "table" then return "unknown" end
  local i = off - (row.from or 0) + 1
  return Margin.SCRUB_NAME[row.states[i]] or "unknown"
end

--[[
  band_fit() -> nil, or MarginLayout.band_overflow's table plus `region`

  WHAT THE BAND ACTUALLY GOT, against what it asked for. The live half of
  MarginLayout.band_overflow: it reads the granted geometry back from the shell
  (`margin.layout().regions.<r>`) and the current chip list from here, and
  returns the numbers the renderer draws as `narrowed` and `+N` but publishes
  nowhere.

  nil before the shell has laid out once, or on a build with no margin seam, or
  when the legend is in no region -- never a zero-filled table, because "the
  band fits perfectly" and "there is no band" must not be the same answer. That
  distinction is the entire value of the function: a check that reports 0
  dropped when it cannot see the band is the failure it exists to catch.

  READ-ONLY, and it changes nothing about what is published. It is here so a
  probe or a spec can assert on the overflow instead of a human finding it in a
  photograph, and so `Margin.tick` stays a publisher rather than becoming a
  thing that reacts to its own output -- a band that shrank its own content to
  fit would change height as the content changed, which moves the game rect
  mid-play and is the defect the permanent legend was introduced to end.
]]
function Margin.band_fit()
  if type(margin) ~= "table" or type(margin.layout) ~= "function" then return nil end
  local ok, geom = pcall(margin.layout)
  if not ok or type(geom) ~= "table" or type(geom.regions) ~= "table" then return nil end

  local cfg_ok, cfg = pcall(margin.publishedconfig)
  if not cfg_ok or type(cfg) ~= "table" then return nil end

  for _, key in ipairs({ "top", "bottom", "left", "right" }) do
    local c = cfg[key]
    if type(c) == "table" and c.content == "band" then
      local r = geom.regions[key]
      if type(r) ~= "table" or not r.shown then return nil end
      local out = MarginLayout.band_overflow(r.w, r.h,
                                             Margin.legend_chips(legend_rows),
                                             tape_payload ~= nil)
      out.region = key
      return out
    end
  end
  return nil
end

-- Which region, if any, the legend was placed in by the current config.
local function legend_region(cfg)
  for _, key in ipairs({ "top", "bottom", "left", "right" }) do
    if cfg.content[key] == "legend" then return key end
  end
  return nil
end

-- Panel name -> what the shell calls that content.
local CONTENT_FOR_PANEL = {
  inputs_p1 = "inputs_p1",
  inputs_p2 = "inputs_p2",
  legend    = "band",
}

--[[
  tick(options, [avail_w])

  Resolve and publish. Call once per logic tick from wherever the training
  stack drives its per-tick work.

  `avail_w` is only used to work out how tall an Auto legend band needs to be
  (chips wrap, so the height depends on the width). It comes from margin.layout()
  when the shell has drawn at least once; before that a sensible width is
  assumed, and being wrong for one frame costs a band one row too tall.

  Returns the resolved config, so a caller can log or assert on it.
]]
function Margin.tick(options)
  if type(margin) ~= "table" or type(margin.publishconfig) ~= "function" then
    return nil   -- not running under a build with the margin seam
  end

  -- How wide the legend band will actually be, measured from the shell rather
  -- than assumed -- the same discipline the readout panel uses
  -- (GetContentRegionAvail, not a width someone saw once).
  local band_w = 900
  local geom = margin.layout and margin.layout() or nil
  if geom and geom.avail and geom.avail.w and geom.avail.w > 0 then
    band_w = geom.avail.w
  end

  -- THE VIEWER MODE IS READ, NEVER WRITTEN. The Input Viewer panel in the
  -- second window owns it; this reads it back purely so an Auto-thickness
  -- input column can be sized for the mode that is actually being drawn (the
  -- `motion` mode has no hold counts, so it needs ~28px less). Writing it from
  -- here as well would make one fact have two writers, which is the failure
  -- this project keeps paying for.
  --
  -- Before the shell has laid out once there is no mode to read and
  -- `viewer_mode()` resolves nil to `full` -- the widest of the three, so the
  -- first frame is a column slightly too WIDE rather than one too narrow.
  local viewer_mode = geom and geom.viewer_mode or nil

  -- NO TITLE LINE, and that is what pays for the permanent legend.
  --
  -- The band used to draw "phase" above the chips, costing a full line box
  -- plus padding (18 + 8 = 26px of band height). With a DERIVED legend of
  -- three or four chips that was affordable; with the permanent 16-chip key it
  -- is not, because on a window narrower than 1138px the chips wrap to two
  -- rows and 26px is exactly what the second row needs.
  --
  -- Dropping it is not a trade, it is a redundancy removed: a key that lists
  -- every phase by name does not need a heading telling you it is about
  -- phases. `[MEASURED 2026-08-06]` at the pinned 18px metrics the 16 chips
  -- need 1138px for one row; one row is 22px and two are 47px, and the band's
  -- own floor (MarginLayout.DEFAULT_BAND_PX) is 52 -- so BOTH cases sit inside
  -- the height the band already had. The band does not grow, which matters
  -- because the band's height comes out of the game's.
  --
  -- THE TAPE DOES GROW THE BAND, and here is the arithmetic and what it costs.
  --
  -- `MarginLayout.tape_px()` is 82px: 4px of pad, two 34px player blocks (three
  -- 10px rows and two 2px gaps each) and a 6px gap between them, and 4px of pad.
  -- It is CONSTANT -- it does not depend on how many lanes are live -- because a
  -- band that grew when a third lane appeared would move the game image
  -- mid-round. That constant is also the answer to "why is it so huge": drawn
  -- over the game the strip sized itself against the whole play area, and in a
  -- band it gets 82px whatever else is happening.
  --
  -- WHAT IT COSTS THE GAME RECT: at the training window's proportions, NOTHING.
  -- With input columns at MarginLayout.FIXED_INPUT_COLUMN_PX a side, the game is
  -- WIDTH-limited -- ComputeLayout's FitW picks `w = innerW` and derives the
  -- height -- so there is vertical letterbox slack the bands are spending rather
  -- than the game's pixels. That holds until the band grows past that slack, at
  -- which point the game starts shrinking like any other margin; it is not a
  -- promise, it is a property of the current window, so
  -- scripts/probes/engine/verify_margin_tape.lua MEASURES it live rather than
  -- restating this paragraph.
  local chips = Margin.legend_chips(legend_rows)
  local band_wants = {}
  local need = MarginLayout.band_height_for(band_w, chips, tape_payload ~= nil)
  band_wants.top, band_wants.bottom = need, need

  local cfg = MarginLayout.resolve(options, band_wants, viewer_mode)

  -- Hand the shell the RESOLVED layout, including any conflict as a message
  -- to draw rather than a difference to notice.
  local payload = { allow_shrink = cfg.allow_shrink }
  for _, key in ipairs({ "top", "bottom", "left", "right" }) do
    local err = nil
    for _, e in ipairs(cfg.errors) do
      if e.region == key then err = e.message end
    end
    payload[key] = {
      content = err and "error" or (CONTENT_FOR_PANEL[cfg.content[key]] or "none"),
      want_px = cfg.want[key] or 0,
      -- MAY THIS SIDE ABSORB WHAT THE GAME DID NOT TAKE? resolve() decides it
      -- from the thickness choice -- Auto and a band's Default were always
      -- derived from content, a fixed step is an instruction -- so it travels
      -- with want_px rather than being a second decision made here.
      fill    = cfg.fill[key] or false,
      error   = err,
    }
  end
  margin.publishconfig(payload)

  local lr = legend_region(cfg)
  if lr and not cfg.conflicts[lr] then
    -- No title: see the band_wants note above. The C++ side draws a heading
    -- only when title[0] is non-empty, so "" is "no heading" rather than an
    -- empty line reserved for one.
    margin.publish{ region = lr, title = "", chips = chips }
    -- THE SAME REGION, deliberately. The tape is not a second band: the bottom
    -- band already exists and already carries the legend, a timeline beside its
    -- own key is the arrangement worth having, and a second band would take a
    -- second bite out of the game's height to say related things twice.
    if tape_payload and type(margin.publishtape) == "function" then
      margin.publishtape{
        region = lr,
        cells  = tape_payload.cells,
        lanes  = tape_payload.lanes,
        kinds  = tape_payload.kinds,
        hidden = tape_payload.hidden,
        -- nil until the shell carries it; an older binary ignores the key
        -- rather than failing, which is why this is a key and not a new arg.
        scrub  = tape_payload.scrub,
        -- The body ribbons' palette. The ROWS themselves travel on
        -- `lanes[i].body`, hung on the lane they describe; only the two hues
        -- are tape-wide. An older binary ignores both keys.
        body_cols = tape_payload.body_cols,
      }
    end
  end

  return cfg
end

--[[
  attach()

  Drive tick() once per LOGIC TICK, which is not the same as once per drawn
  frame: at turbo one frame computes one to two ticks, and the legend rows the
  strip pushes are a per-tick fact. Rides the frameskip service for the same
  reason scripts/state/phase-feed.lua does -- the Lua hook table holds ONE
  function per address, so a second registerexec on MAIN_LOOP_POST_DISPATCH
  would replace the service everything else here depends on.

  `options_fn` is called each tick rather than an options table being captured,
  because globals.config.options is REPLACED (not mutated) when the settings
  are reloaded -- capturing it once would pin the margins to whatever was
  configured at startup and look exactly like the menu not working.

  Returns the unsubscribe function, or nil when there is nothing to attach to
  (a stock FBNeo build with no margin seam, which is the normal case). It is
  also kept here so `detach()` can be called without the caller having to hold
  it -- a bare global for one subscription is how this codebase acquired the
  bare globals it keeps unpicking.

  Attaching twice would publish twice per tick, so a second call replaces the
  first rather than stacking.
]]
local unsubscribe = nil
-- RETAINED FOR `republish`, which needs the same options the tick uses. Held as
-- the FUNCTION rather than the resolved table, for the reason attach() takes a
-- function in the first place: globals.config.options is REPLACED when the
-- settings reload, so a captured table pins the margins to whatever was
-- configured at startup.
local attached_options_fn = nil

function Margin.attach(options_fn)
  if type(margin) ~= "table" or type(margin.publishconfig) ~= "function" then
    return nil
  end
  local frameskip = require 'scripts.core.frameskip-service'
  if not (frameskip and frameskip.get_current_frame_frameskip_data) then return nil end
  Margin.detach()
  attached_options_fn = options_fn
  unsubscribe = frameskip.get_current_frame_frameskip_data():subscribe(function()
    Margin.tick(options_fn and options_fn() or nil)
  end)
  return unsubscribe
end

--[[ ---------------------------------------------------------------------
  republish() -- RE-STAMP THE BAND AT THE TICK THE MACHINE LANDED ON.

  Returns the resolved config, or nil when this module is not currently the
  publisher (no margin seam, or never attached).

  THE DEFECT IT CLOSES, and it is the user's report twice over: "the timeline
  still disappears on scrub. it comes back when advancing frames."

  `[MEASURED 2026-08-08]` scripts/probes/engine/verify_scrub_keeps_the_band.lua,
  30-tick backwards seek, morrigan savestate, before this function existed:

      # before:   tick=218 cfg=yes band=yes tape=yes cells=43 lanes=yes
      # B/wired:  tick=207 cfg=NO  band=NO  tape=NO  cells=0  lanes=yes
      # B/poll 1..5: tick=207 (UNCHANGED) cfg=NO band=NO tape=NO
      # C/resume: tick=217 cfg=yes band=yes tape=yes cells=6  lanes=yes

  Read the `lanes=yes` beside the three NOs: PhaseFeed.republish -- the fix that
  landed in b9e3c83 -- works, on the ONE publication it covers. The band is made
  of three more, all written only by `Margin.tick` above, which rides the
  frameskip service and therefore runs once per LOGIC TICK:

      margin.publishconfig -> MarginConfigIsPublished  (margin_publish.cpp:450)
      margin.publish       -> MarginBandStatus         (margin_publish.cpp:175)
      margin.publishtape   -> MarginTapeStatus         (margin_publish.cpp:334)

  Each is stamped with the game's own tick byte 0xFF8081 and refused at
  `((now - stamp) + 256) % 256 > 8`, exactly as the lanes are; a rewind seek
  moves that byte BACKWARDS with the machine (218 -> 187 above, read as 225
  ticks old). scripts/state/scrub-live.lua then pauses on the landing frame, so
  no tick runs, so `Margin.tick` never fires, so nothing is re-stamped -- and
  `# C/resume` is the user's "it comes back when advancing frames", reproduced.

  WHY THE CONFIG ONE IS THE DISAPPEARANCE RATHER THAN A GREYING-OUT.
  `MarginEffectiveConfig` (margin_publish.cpp:458) falls back to
  `DefaultConfig()` when the config is stale, and DefaultConfig has NO BAND --
  "with nothing published a band would be an empty stripe taking space off the
  game for no reason" (margin_publish.cpp:106). So the timeline is not drawn
  empty. The REGION it is drawn in stops existing, and the game image grows to
  fill the space. That is what "disappears" looks like.

  IT PUBLISHES THE PAYLOAD IT ALREADY HAS, and that is correct rather than a
  shortcut: the tape's cells are SIGNED TICK OFFSETS from the playhead, built
  from scripts/state/phase-feed.lua's ring, and the run above measures that ring
  as untouched across a seek (`seq 150/150`). A rewind moves the playhead into
  ticks we already hold; it does not change them.

  `[OPEN]` The one part that IS re-derived per drawn frame rather than here is
  the scrub reachability ribbon, which scripts/ui/phase-strip.lua's `draw` sets
  through `Margin.set_tape`. If the shell stops issuing draws while paused, that
  row is one seek stale until the user resumes. Not measured either way.

  NOT WIRED HERE. scripts/hooks/machine-jump-policy.lua owns the order in which
  a jump's consequences run, and this must go LAST for the same reason the
  timeline republish does -- it publishes what it finds, so every invalidation
  has to have run first.
]]
function Margin.republish()
  if type(margin) ~= "table" or type(margin.publishconfig) ~= "function" then
    return nil   -- not running under a build with the margin seam
  end
  -- NOT ATTACHED IS NOT "PUBLISH THE DEFAULTS". This module going quiet is how
  -- detach() hands the margins back to the shell's own layout, deliberately
  -- (see the note there); re-stamping a config from here when nobody asked this
  -- module to publish would assert a layout at exactly the moment it is not
  -- responsible for one.
  if not unsubscribe then return nil end
  return Margin.tick(attached_options_fn and attached_options_fn() or nil)
end

--[[
  detach()

  Stop publishing. NOT the same as publishing a default: the shell treats a
  publication older than 8 ticks as stale and falls back to its OWN built-in
  layout, which is deliberately the same arrangement (P1 left, P2 right).

  So "put it back" is achieved by going quiet, and that is the honest version
  -- writing a default on the way out would be this module asserting a layout
  at the moment it stops being responsible for one. It is also why quitting the
  trainer cannot strand anyone in a margin they cannot reach a menu to change:
  the margins revert on their own a few ticks later.

  Safe to call when never attached.
]]
function Margin.detach()
  if unsubscribe then
    pcall(unsubscribe)
    unsubscribe = nil
    -- Dropped with the subscription, so `republish` cannot resurrect a layout
    -- from a detached module's remembered settings.
    attached_options_fn = nil
    return true
  end
  return false
end

return Margin
