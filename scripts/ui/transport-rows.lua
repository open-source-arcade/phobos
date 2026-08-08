--[[
  THE TAPE DECK'S ROW LIST -- what is actually ON the tape, not how many rows it
  has.

  The deck (scripts/ui/transport.lua) had a `TAKE 60` lamp and nothing else: a
  take was a COUNT. This is the take as a DOCUMENT -- a window of recorded rows,
  anchored on wherever the machine is in it.

      lua scripts/tests/run.lua

  PASS: the whole suite green including the 47 `deck-rows:` cases. Several are
  named "THE CHECK CAN FAIL" and assert a plausible wrong rule is caught.

  ---------------------------------------------------------------------------
  WHY THIS IS A SEPARATE FILE FROM THE DECK.
  ---------------------------------------------------------------------------

  Two reasons, and the second one is the load-bearing one.

  Design: the deck's own modules are pure and small (`read`, `lamps`, `keys`,
  `plate_px` take tables and return tables) and the row list is a second, larger
  pure surface with its own vocabulary. Bolting 300 lines onto a 1400-line file
  makes the deck's argument harder to read without making the rows' any easier.

  Contention: `[MEASURED 2026-08-08]` transport.lua went from 979 to 1447 lines
  DURING this change, under another session adding the PASS lamp and rewriting
  REVIEW's notice. CLAUDE.md's rule for the most contended file in the repo is
  "re-read immediately before writing, merge additively, never write it wholesale
  from a copy you have been holding" -- and the cheapest way to obey that is to
  put the bulk somewhere nobody else is typing. The deck's footprint for this
  feature is SIX LINES inside `Transport.draw`, which is re-appliable by hand if
  it ever does collide.

  This module therefore requires NOTHING from transport.lua. The colour table is
  passed IN, so the two share a palette without sharing a dependency.

  ---------------------------------------------------------------------------
  LUA TEXT, NOT A C++ DRAWING -- AND THE PRIOR ART WAS CHECKED FIRST.
  ---------------------------------------------------------------------------

  fbneo-rr draws real input rows in C++ with real icon art, in three places:
  `input_history_panel.cpp`, the margin input columns (`margin_panels.cpp`) and
  the Macro Editor. That is better-looking than anything below, and the question
  "should the deck's rows be that instead" is the right one to ask. It should
  not, for four reasons in descending order of force:

  1. THERE IS NO SEAM. The deck is a LUA window -- `Transport.draw` calls
     `imgui.Begin("TAPE DECK")` from inside the single `imgui.register` Lua
     callback. C++ panels draw in their own Begin/End pairs from
     vid_secondwindow's panel list. Nothing lets a C++ panel emit widgets
     *inside* a window a Lua callback opened. So "rows in C++" means a SECOND
     WINDOW next to the deck, which is the opposite of the word the request
     used: "should be integrated".

  2. THE ICONS CANNOT BE LAID OUT FROM LUA ANYWAY. `imgui.Image(gdStr)` does
     exist (lua_imgui.cpp:364) -- so this was not ruled out on "Lua cannot draw
     pictures", which would have been wrong. It is ruled out on cost and
     layout: the only positioning primitive on the Lua surface is `SameLine`,
     so 7 glyphs x 2 players x 9 rows = 126 `Image` calls per frame with no way
     to hold a column, and each call keys vid_luaoverlay's content-addressed
     texture cache on the whole GD string of a 64x64 image.

  3. IT IS NOT A SECOND VOCABULARY. This is the consistency question and it
     resolves in text's favour rather than against it. `MacroRow` stores a
     NUMPAD DIRECTION and six ordered booleans (macro_data.h:36-37: `int
     dir[]` 1-9, `bool btn[][6]` "LP MP HP LK MK HK"). The icon set is a
     RENDERING of exactly that -- `InputIconDirection(dir)` is indexed 1..9 and
     `InputIconButton(btn)` 0..5 "matching InputHistoryEntry::buttons"
     (input_icons.h). A numpad digit and a six-slot mask in that same order is
     the same vocabulary with the art left off, not a rival one. The slot order
     here is READ OUT of `MacroOracle.BUTTONS` rather than retyped, so it cannot
     drift from the order the engine injects in.

  4. THE DECK IS ALREADY ASCII ON PURPOSE. `Transport.FACE`'s comment: the
     shell bakes M+ 1p Regular into an ImGui font atlas and a glyph outside the
     baked ranges draws as a blank or a box, so the keys are ASCII because
     "ASCII cannot lose". Rows drawn as text inherit that guarantee.

  `[OPEN]` This does not close `Transport.draw`'s standing `[OPEN]` that a deck
  drawn as real chrome -- key shapes, an LED, a milled counter window, and rows
  with the real icon art -- has to be C++ against an ImDrawList the way
  margin_panels.cpp's DrawBand is. It makes the rows legible now, in the window
  they belong in. If the deck is ever ported to C++, this module's `lines()` is
  the specification of what it should say.

  ---------------------------------------------------------------------------
  THE CURSOR IS THREE-WAY, AND THE THIRD WAY IS "I CANNOT SAY".
  ---------------------------------------------------------------------------

  In priority order, and each one reports HOW it was reached so a reader is
  never guessing which rule fired:

    "playhead"  `macro.playhead()` is >= 0. That binding is the engine's own
                answer -- "Row index currently being recorded/played, or -1 when
                idle" (lua_macro.cpp:259-262) -- and there is exactly one owner
                of it, so nothing here recomputes it.

    "machine"   idle, but the MACHINE is standing inside the take's frames.
                This is the integration the deck earns: press `|<` or `<<`, the
                rewind ring moves, and the row list follows it into the take you
                recorded. Reached through the frame join, below.

    nil         no cursor -- and `why` says which of the four reasons it is
                (no take / the engine names a row past the end / the machine is
                before this take / the machine is past this take). A deck that
                just showed row 0 in all four cases would be claiming a position
                it does not have.

  ---------------------------------------------------------------------------
  ROWS ARE FRAMES, THE RING IS FRAMES, AND THEY ARE STILL NOT THE SAME NUMBER.
  ---------------------------------------------------------------------------

  The "machine" rule needs to turn a ring frame into a row, and the naive form
  -- `row = ring.current - macro.base_frame()` -- is wrong for the same reason
  macro-take.lua's header spends a page on: those are TWO CLOCKS. The macro is
  stamped nCurrentFrame; the rewind ring and every recorder sample are stamped
  SpecConfirmedFrame. They agree outside speculation and diverge under run-ahead
  and rollback re-advance.

  So the base comes from `MacroTake.base_cframe_of`, which is the rule that
  module already specifies, now called rather than re-derived:

      base_cframe = cframe - (macro.frame() - macro.base_frame())

  re-evaluated every frame from ONE instant's readings, so whatever shift is
  live at that instant is absorbed rather than latched. The predecessor rule
  ("row r is ring index base + r") tested clean for five days because every
  harness pins game_speed 0; this one is a frame join and does not care.

  ---------------------------------------------------------------------------
  ABSENCE MUST NOT READ AS A CLAIM.
  ---------------------------------------------------------------------------

  Four states that a careless list collapses into one blank panel, each with
  different words and a different colour:

    no binding    this build has no `macro.get_row`. RED. It cannot be fixed by
                  recording something.
    no take       the binding is there, `row_count()` is 0. DIM, and it names
                  the key that fixes it.
    unreadable    `row_count()` says N but `get_row(i)` returned nil for an
                  i inside 0..N-1. RED, PER LINE. This is a malformed document
                  and it must not draw as a neutral row -- neutral is a real
                  input.
    fine          the rows.

  A row whose frames are keyed to a different timing regime gets a warning line
  of its own (`macro.timing_mismatch()`), because rows indexed by frame do not
  mean the same amount of game time at a different `game_speed`, and a row list
  that ignored that would be lying at speed.
]]

local MacroOracle = require 'scripts.state.macro-oracle'
local MacroTake   = require 'scripts.state.macro-take'

local TransportRows = {}

-- ---------------------------------------------------------------------
-- Vocabulary
-- ---------------------------------------------------------------------

-- HOW MANY ROWS ARE VISIBLE. Odd, so the cursor sits in the middle and there is
-- the same amount of before and after -- an even count would have to favour one
-- side and the choice would be arbitrary. Nine is about a seventh of a second of
-- emulated time, which is the scale a take is read at: a reversal window is
-- 2-4 rows and a startup is 3-8, so nine rows shows a whole event with its edges.
TransportRows.ROWS_SHOWN = 9

-- THE SLOT LETTERS, DERIVED. `MacroOracle.BUTTONS` is the order pushRow writes
-- (lua_macro.cpp:307) and is already the one authority for it in this repo, so
-- the strength letter and the punch/kick divider are read out of it rather than
-- retyped. Retyping is how a row list ends up drawing MK where the engine
-- injects HP.
TransportRows.STRENGTH = {}
TransportRows.SPLIT    = nil
for i, name in ipairs(MacroOracle.BUTTONS) do
  TransportRows.STRENGTH[i] = name:sub(1, 1)
  if not TransportRows.SPLIT and name:sub(2, 2) == "K" then
    TransportRows.SPLIT = i - 1
  end
end

-- One player's cell, in characters: open flag + direction digit + space + the
-- six slots + the divider. FIXED, and every other width below is computed from
-- it, for the deck's own stated reason: a lamp row that changed width would
-- move everything to its right while it was being read.
TransportRows.CELL_CHARS = 3 + #TransportRows.STRENGTH + (TransportRows.SPLIT and 1 or 0)

-- marker + 4-digit index + gap + cell + gap + cell + drawn flag.
TransportRows.INDEX_CHARS = 4
TransportRows.LINE_CHARS  = 1 + TransportRows.INDEX_CHARS + 2
                            + TransportRows.CELL_CHARS + 2
                            + TransportRows.CELL_CHARS + 1

-- The widest line this module may emit. `Transport.DISCLOSURE` is 78 characters
-- and is the deck's widest PERMANENT line; a row list wider than it would grow
-- the plate for a caption rather than for content. Checked in the spec against
-- every line every state can produce, which is the PhaseStrip.advantage_text
-- discipline -- that one caught `ADV P2 ~-99` at 121px on a 117px surface.
-- Restated rather than required so this file keeps its zero dependency on the
-- contended one; the number is asserted, not assumed.
TransportRows.MAX_CHARS = 78

-- Built from the widths above rather than typed out, so the column heads cannot
-- drift off the columns. The spec asserts the "P1"/"P2" heads land on the first
-- character of their cells.
TransportRows.HEADER = (" %" .. TransportRows.INDEX_CHARS .. "s  %-"
                        .. TransportRows.CELL_CHARS .. "s  %s")
                       :format("row", "P1", "P2")

-- PERMANENT, for the reason the deck's DISCLOSURE and the band's legend are:
-- a caption that comes and goes is absent exactly when someone is deciding what
-- they are looking at.
TransportRows.LEGEND =
  "cell: dir 1-9 (5 neutral) LMH|LMH = LP MP HP|LK MK HK, . up; * open; ~ undrawn"

TransportRows.MISMATCH =
  "TIMING -- recorded under a different regime; rows will not land where they did"

-- A fallback palette so this module draws standalone. The deck passes its own
-- `Transport.COLOUR` in, which is where the vocabulary actually lives.
TransportRows.COLOUR = {
  good   = { 115, 217, 115 },
  warn   = { 255, 196,  64 },
  bad    = { 242, 115, 102 },
  accent = {  98, 184, 213 },
  dim    = { 130, 130, 138 },
}

local function num(v, d)
  if type(v) == "number" then return v end
  return d
end

-- ---------------------------------------------------------------------
-- Reading the machine
-- ---------------------------------------------------------------------

--[[
  sample() -> env

  ONE INSTANT'S READINGS, the shape `read` consumes. Every field is a plain read
  of something with exactly one owner; nothing here decides anything.

  Every binding is type-tested before it is called, because this must degrade to
  "no binding" on an older build rather than raising inside an ImGui callback --
  a raise there leaves Begin/End unbalanced and corrupts the whole UI.
]]
function TransportRows.sample()
  local env = {}

  if type(macro) == "table" then
    env.binding   = type(macro.get_row) == "function"
    env.rows      = macro.row_count and macro.row_count() or 0
    env.playing   = macro.is_playing and macro.is_playing() or false
    env.recording = macro.is_recording and macro.is_recording() or false
    env.playhead  = macro.playhead and macro.playhead() or -1
    env.mismatch  = macro.timing_mismatch and macro.timing_mismatch() or false
    env.mframe    = macro.frame and macro.frame() or nil
    env.mbase     = macro.base_frame and macro.base_frame() or nil
  end

  -- `emu.frame_confirmed` and NOT `emu.framecount`. fba.frame_confirmed's own
  -- doc (lua_fba.cpp:146): it "advances once per CONFIRMED frame and stands
  -- still through speculation and rollback re-advances, unlike
  -- emu.framecount() (which reads nCurrentFrame and drifts upward under
  -- rollback)". The ring is keyed in the confirmed clock, so the join has to be.
  if type(emu) == "table" and type(emu.frame_confirmed) == "function" then
    env.cframe = emu.frame_confirmed()
  end

  if type(rewind) == "table" and type(rewind.current) == "function" then
    env.current = rewind.current()
  end

  return env
end

--[[
  read(env) -> state    PURE.

  `playhead` is normalised from the binding's -1-when-idle to nil-when-idle, so
  nothing downstream has to remember that -1 is a sentinel and not a row.

  `base_cframe` is present only when all three of its terms are, and
  `mbase >= 0` -- `macro.base_frame()` returns -1 "before anything has run"
  (lua_macro.cpp:270) and subtracting that would manufacture a base 1 frame
  after the take, which is a plausible-looking number and therefore the worst
  kind of wrong.
]]
function TransportRows.read(env)
  env = env or {}
  local st = {}

  st.binding   = env.binding and true or false
  st.rows      = num(env.rows, 0)
  st.playing   = env.playing and true or false
  st.recording = env.recording and true or false
  st.mismatch  = env.mismatch and true or false

  local ph = tonumber(env.playhead)
  st.playhead = (ph and ph >= 0) and math.floor(ph) or nil

  local cf, mf, mb = tonumber(env.cframe), tonumber(env.mframe), tonumber(env.mbase)
  if cf and mf and mb and mb >= 0 then
    st.base_cframe = MacroTake.base_cframe_of{ cframe = cf, mframe = mf, mbase = mb }
  end

  st.current = tonumber(env.current)
  return st
end

-- ---------------------------------------------------------------------
-- Where the cursor is, and which rows are on screen
-- ---------------------------------------------------------------------

--[[
  cursor(state) -> { row = number|nil, how = "playhead"|"machine"|nil, why = string }

  See the header. `row` is nil for every "I cannot say" case and `why` is always
  populated, including on success -- the success wording is what a reader uses
  to tell "this is where the tape is playing" from "this is where the machine
  happens to be standing", which are different claims about the same number.
]]
function TransportRows.cursor(st)
  st = st or {}
  local rows = num(st.rows, 0)

  if rows <= 0 then
    return { how = nil, why = "there is no take loaded" }
  end

  if st.playhead then
    -- The engine can name a row the document does not have if a take is
    -- trimmed under a running playhead. Say so rather than clamping: a clamped
    -- cursor would point at a real row and be wrong about it.
    if st.playhead >= rows then
      return { how = nil,
               why = ("the engine names row %d, past this take's %d")
                     :format(st.playhead, rows) }
    end
    local why = st.recording and "recording here"
             or (st.playing and "playing here" or "the engine holds a playhead here")
    return { row = st.playhead, how = "playhead", why = why }
  end

  if st.base_cframe and st.current and st.current >= 0 then
    local r = st.current - st.base_cframe
    if r >= 0 and r < rows then
      return { row = r, how = "machine", why = "the machine is standing in this take" }
    end
    return { how = nil,
             why = (r < 0) and "the machine is before this take"
                            or "the machine is past this take" }
  end

  return { how = nil, why = "nothing is playing, and the machine cannot be placed" }
end

--[[
  window(state) -> { first, last, count, rows, cursor }

  WHICH ROWS ARE ON SCREEN. The cursor is centred and the window is CLAMPED to
  the take's ends, so the head and the tail stop rather than scrolling blank
  rows past the edge -- a blank row and a neutral row look the same and neutral
  is a real input.

  THERE IS DELIBERATELY NO SCROLL CONTROL, and that is the design decision most
  worth defending. The window follows the MACHINE: to look at another part of
  the take you move the machine there with `|<` or `<<`, which is what a deck
  is. A separate "scroll the list" key would be a SECOND PLAYHEAD with nothing
  behind it -- a position the deck displays that no owner publishes -- and
  transport.lua's "ONE FACT, ONE WRITER" section exists to keep exactly that out
  of this window.

  `[OPEN]` The cost of that choice, stated rather than hidden: a take whose
  frames have aged out of the rewind ring cannot be browsed at all, because
  there is no longer a machine position that lands inside it. The list falls
  back to the head and says "the machine is past this take". If browsing a cold
  take turns out to matter, the honest fix is a real seek -- `macro.seek(row)`
  moves the machine to a row and every rule above then follows it for free --
  and NOT a display-only scroll offset.
]]
function TransportRows.window(st)
  st = st or {}
  local rows = num(st.rows, 0)
  local cur  = TransportRows.cursor(st)
  local n    = TransportRows.ROWS_SHOWN

  if rows <= 0 then
    return { first = 0, last = -1, count = 0, rows = 0, cursor = cur }
  end

  local first = cur.row and (cur.row - math.floor(n / 2)) or 0
  if first + n > rows then first = rows - n end
  if first < 0 then first = 0 end
  local last = first + n - 1
  if last > rows - 1 then last = rows - 1 end

  return { first = first, last = last, count = last - first + 1,
           rows = rows, cursor = cur }
end

-- ---------------------------------------------------------------------
-- The text -- pure, so a width bug is catchable with no emulator
-- ---------------------------------------------------------------------

--[[
  cell_text(side) -> string of exactly CELL_CHARS

  One player's half of a row. `*` when the row is OPEN for that player, which is
  the one flag that changes what the row MEANS rather than what it presses: an
  open row declines to answer and lets live input through (macro_data.h), so the
  recorded dir/buttons beside it are a reference rather than a plan.

  AN ABSENT DIRECTION AND AN INVALID ONE ARE DIFFERENT, and collapsing them was
  a real defect here until the spec caught it. readRow() defaults a missing
  field to 5 (lua_macro.cpp:335 `out->dir[0] = out->dir[1] = 5`), so an absent
  dir IS neutral and must draw as 5 -- drawing `?` there would report a
  malformed document every time a script authored a row with just buttons.

  A direction that is PRESENT and out of range draws `?`. It is not clamped to
  5 and it is not blanked: 5 is a real direction and a blank reads as a
  rendering fault, so a document carrying a dir of 0 or 12 has to look like the
  malformed thing it is.
]]
function TransportRows.cell_text(side)
  side = side or {}
  local d
  if side.dir == nil then
    d = "5"                                   -- readRow's default. Absent = neutral.
  else
    local dir = tonumber(side.dir)
    d = (dir and dir == math.floor(dir) and dir >= 1 and dir <= 9)
        and tostring(math.floor(dir)) or "?"
  end

  local slots = {}
  for i = 1, #TransportRows.STRENGTH do
    if TransportRows.SPLIT and i == TransportRows.SPLIT + 1 then
      slots[#slots + 1] = "|"
    end
    slots[#slots + 1] = (side.buttons and side.buttons[i])
                        and TransportRows.STRENGTH[i] or "."
  end

  return (side.open and "*" or " ") .. d .. " " .. table.concat(slots)
end

--[[
  row_text(row, index, cursor_row) -> string of exactly LINE_CHARS

  `row` is a table in `macro.get_row`'s shape, or nil for a row the document
  claims to have and could not produce. Both come back at the same width, so an
  unreadable row does not shift the ones under it.

  The row is put through `MacroOracle.normalize` first, which reproduces
  readRow()'s defaults exactly (dir 5, nothing pressed, closed, drawn) -- so a
  partial row draws as the row the engine would actually inject, not as one this
  file invented defaults for.
]]
function TransportRows.row_text(row, index, cursor_row)
  local mark = (cursor_row ~= nil and index == cursor_row) and ">" or " "
  local fmt  = "%s%" .. TransportRows.INDEX_CHARS .. "d  "

  if type(row) ~= "table" then
    local rest = TransportRows.LINE_CHARS - 1 - TransportRows.INDEX_CHARS - 2
    return (fmt .. "%-" .. rest .. "s"):format(mark, index, "-- UNREADABLE --")
  end

  local n = MacroOracle.normalize(row)
  return (fmt .. "%s  %s%s"):format(mark, index,
    TransportRows.cell_text(n.p1), TransportRows.cell_text(n.p2),
    n.drawn and " " or "~")
end

--[[
  summary_text(window) -> string    THE COUNTS
  cursor_text(window)  -> string    THE POSITION CLAIM

  TWO LINES, AND THEY WERE ONE UNTIL THE WIDTH SWEEP FAILED. A single line
  carrying both ran to 82 characters on a one-row take and would have run to 86
  on a 9999-row one, past the deck's 78-character plate -- and the reason is not
  really the width, it is that the line was doing two jobs. The counts answer
  "is this list reading a real document"; the cursor answers "where is the
  machine in it". Splitting them also stops the counts from moving sideways
  every time the cursor's reason changes, which is the same defect the deck's
  fixed-width counter exists to prevent.

  `summary_text` IS THE NON-VACUITY LINE. It names the numbers a wrong result
  would show differently -- which rows, out of how many. A row list quietly
  showing nine rows of neutral is indistinguishable from one reading an empty
  document; this line is what tells them apart in a screenshot.
]]
-- THE EMPTY CASE IS NOT ONE FACT, AND THE DEFAULT SENTENCE COLLAPSES SIX.
--
-- "no take is loaded" is true of a session that has loaded no savestate, of a
-- savestate that carries no take, of one carrying a take with no rows, of one
-- whose take did not decode, and of a build with no macro bindings at all. Those
-- want different responses -- record one, load a different state, rebuild --
-- and one sentence sends the reader to the wrong one four times out of five.
--
-- `scripts/state/savestate-take.lua`'s `headline(take)` already words all six
-- distinctly and `scripts/state/savestate-take-live.lua`'s `current()` always
-- carries one. So `headline` is an OPTIONAL argument rather than a second
-- opinion computed here: this module does not know what a savestate contains
-- and must not start guessing. Absent, the old sentence stands, which is the
-- honest default for the live-macro case where there is genuinely nothing but
-- "you have not recorded one".
--
-- Still prefixed `ROWS ` so the line keeps its place in the plate and a reader
-- scanning for the row block finds it in the same column either way.
function TransportRows.summary_text(win, headline)
  win = win or {}
  if num(win.rows, 0) <= 0 then
    if type(headline) == "string" and headline ~= "" then
      return "ROWS -- " .. headline
    end
    return "ROWS -- no take is loaded; record one with (o)"
  end
  return ("ROWS %d-%d of %d"):format(win.first, win.last, win.rows)
end

function TransportRows.cursor_text(win)
  local c = (win or {}).cursor or {}
  if c.row then
    return ("> row %d -- %s"):format(c.row, c.why or "no reason given")
  end
  return ("no playhead -- %s"):format(c.why or "no reason given")
end

--[[
  lines(state, get) -> array of { text = string, kind = string }

  THE WHOLE DISPLAY, as data. Pure given a pure `get`, which is what lets the
  spec sweep every state through it with no emulator.

  `get` is `macro.get_row` or a stand-in: 0-BASED, nil past the end. Its absence
  is the "no binding" verdict -- the getter IS the binding, so there is one
  authority for that fact rather than a flag that could disagree with it.
]]
function TransportRows.lines(st, get)
  st = st or {}
  local out = {}
  local function add(text, kind) out[#out + 1] = { text = text, kind = kind } end

  if type(get) ~= "function" then
    add("ROWS -- this build has no macro.get_row; no take can be shown", "bad")
    return out
  end

  local win = TransportRows.window(st)

  if win.count <= 0 then
    -- `st.headline` is whatever the caller knows about WHY there are no rows --
    -- savestate-take-live.lua's `current().headline` is the intended source.
    -- Absent, summary_text falls back to its own sentence.
    add(TransportRows.summary_text(win, st.headline), "dim")
    return out
  end

  local cursor_line = TransportRows.cursor_text(win)

  if st.mismatch then add(TransportRows.MISMATCH, "warn") end
  add(TransportRows.HEADER, "dim")

  local cur = win.cursor.row
  for i = win.first, win.last do
    local row = get(i)
    local kind
    if type(row) ~= "table" then
      kind = "bad"
    elseif cur ~= nil and i == cur then
      kind = "accent"
    else
      local n = MacroOracle.normalize(row)
      -- An open row is a claim about who OWNS the input here, which is a
      -- bigger fact than which buttons it holds -- so it is coloured like a
      -- warning rather than like data.
      kind = (n.p1.open or n.p2.open) and "warn" or "dim"
    end
    add(TransportRows.row_text(row, i, cur), kind)
  end

  add(TransportRows.summary_text(win), "dim")
  add(cursor_line, cur and "accent" or "dim")
  add(TransportRows.LEGEND, "dim")
  return out
end

-- ---------------------------------------------------------------------
-- The live half
-- ---------------------------------------------------------------------

-- The binding, wrapped so `lines` takes a plain function and the spec can pass
-- a table-backed one. nil when this build cannot answer, which is the verdict
-- `lines` reads.
function TransportRows.getter()
  if type(macro) ~= "table" or type(macro.get_row) ~= "function" then return nil end
  return function(i) return macro.get_row(i) end
end

-- Observability, the ScrubClick discipline: `draws` rising is "the callback is
-- running", which is a DIFFERENT fact from `shown` being non-zero, which is
-- "rows reached the screen". A probe that cannot tell those apart reads an
-- empty take as a broken row list.
TransportRows.draws = 0
TransportRows.shown = 0
TransportRows.state = nil

--[[
  draw(state, get, colour) -> number of lines drawn

  Emits into whatever window is currently open -- it opens none of its own. The
  deck calls this between its own Begin and End, which is what "integrated"
  means here.
]]
function TransportRows.draw(st, get, colour)
  colour = colour or TransportRows.COLOUR
  if type(imgui) ~= "table" then return 0 end

  local ls = TransportRows.lines(st, get)
  for _, l in ipairs(ls) do
    local c = colour[l.kind] or colour.dim or TransportRows.COLOUR.dim
    if type(imgui.TextColored) == "function" then
      imgui.TextColored(c[1], c[2], c[3], 255, l.text)
    elseif type(imgui.Text) == "function" then
      imgui.Text(l.text)
    end
  end

  TransportRows.draws = (TransportRows.draws or 0) + 1
  TransportRows.shown = #ls
  return #ls
end

-- Back to nothing, for a spec or a probe that ran the counters up. Takes no
-- arguments, for the reason PhaseFeed.reset takes no size: a reset that can be
-- parameterised is a reset that can leave a fixture behind.
function TransportRows.reset()
  TransportRows.draws, TransportRows.shown, TransportRows.state = 0, 0, nil
end

return TransportRows
