--[[
  Where the margin panels go, and what fits in them. Pure arithmetic -- no
  drawing, no emulator, no globals.

  WHAT THIS IS FOR. The training HUD used to be painted ON the game: the input
  history over the corners, the phase legend across the bottom. Everything had
  to be small, because everything was covering the thing you were looking at.
  The shell composites the game as a texture inside a dock node, which means
  there is room AROUND it, and this module decides how that room is divided:

      +-----------------------------------------+
      |                  TOP                    |   legend, info
      +------+---------------------------+------+
      | LEFT |                           |RIGHT |   P1 inputs | P2 inputs
      |      |          GAME             |      |
      +------+---------------------------+------+
      |                 BOTTOM                  |
      +-----------------------------------------+

  THE GAME SHRINKS. Say it plainly, because it is the decision in here that a
  reader is entitled to disagree with: a margin is not free space that happened
  to be lying around, it is space TAKEN FROM the game image. There is a free
  allowance first -- the game is aspect-fit, so a window that is not the game's
  aspect ratio already has letterbox/pillarbox bars that cost nothing -- and the
  layout spends that before it spends anything real. Past it, reserving a margin
  makes the game smaller. That is the trade, and it is the right one for a
  training HUD (you are reading the numbers, and a 4% smaller game is not the
  thing that loses you the round), but it IS a trade.

  AND IT DEGRADES BY DISAPPEARING, NEVER BY OVERLAPPING. The game rect is
  computed from what is LEFT after the margins are reserved, so a margin cannot
  end up on top of the play area by arithmetic. When the window is too small to
  give a side its minimum without pushing the game under `min_game_w`/
  `min_game_h`, that side is dropped entirely and says why (`reason`). A
  half-width margin drawing a clipped half-row is the failure mode this avoids:
  it looks like a rendering bug, and it lies about the input.

  METRICS ARE MEASURED, NOT GUESSED -- see MarginLayout.METRICS below.

  Consumers:
    - fbneo-rr's margin_panels.cpp mirrors compute() to place the real regions.
      It publishes what it actually used, so the two can be compared live
      rather than assumed equal -- see the module header note at the bottom.
    - scripts/ui/margin.lua publishes content into the regions.
]]

local MarginLayout = {}

--[[
  WHY A SIDE IS NOT ON SCREEN -- the whole vocabulary, in one place.

  These were three inline string literals inside compute()'s settle(), which
  made them un-citable: the shell mirrors this module's layout rule in
  fbneo-rr/src/intf/video/win32/margin_panels.cpp and now mirrors the REASON
  too (MarginDropReason / MarginDropReasonText in src/burner/margin_publish.h),
  and a mirror of a literal nobody named is a mirror that drifts quietly. Named
  here, asserted in margin_layout_spec, cited there.

  THE THIRD ONE IS THE POINT. "no room" and "no room (game locked)" are
  different facts and only one of them is the user's own doing: someone who set
  `margin_shrink_game` to Never has capped the margins at whatever letterbox
  bars the aspect fit was already wasting, and on a window the game already
  fills that is zero. Telling them "the window is small" sends them to resize
  something that will not help. `[MEASURED 2026-08-07]` that exact
  configuration -- Never, plus a bottom band asking ~129px -- dropped all four
  sides at once and was reported as "there's a bug and the margins are totally
  gone". Nothing was broken; the shell simply threw this string away.

  NOT_REQUESTED is not a failure and must never be counted as one. It is what a
  panel switched Off looks like, and a surface that complains about it puts a
  permanent warning on a correct config.
]]
MarginLayout.REASON_NOT_REQUESTED = "not requested"
MarginLayout.REASON_NO_ROOM       = "no room"
MarginLayout.REASON_NO_ROOM_LOCKED = "no room (game locked)"

--[[
  PINNED METRICS. Every number here is measured from the artefact that decides
  it, and `tools/font_metrics.py --check` re-measures and audits them:

      python3 tools/font_metrics.py --check

  This exists because of a specific defect. The phase legend overlapped itself
  for months and no spec caught it, because `LINE_H` was secretly the character
  ADVANCE and every rectangle in the layout was derived from that one constant
  -- so the layout agreed with itself perfectly while being wrong. A spec cannot
  catch that. A second, independent source for the number can, and for a font
  the independent source is the font binary.

  - digit_advance_px / minus_advance_px / text_line_h_px
      M+ 1p Regular at 18px, read out of src/dep/fonts/MPLUS1p-Regular.ttf.
      The shell's main ImGui context loads exactly that font at exactly that
      size (FbneoImGuiLoadJapaneseFont(18.0f), vid_imguioverlay.cpp), and the
      margin panels are drawn in that context, so this is their font. M+ 1p's
      digits are tabular -- all ten advance 8.000px -- which is why one number
      covers them.
  - count_reserve_px
      The column the hold-frame count is right-aligned into. Must hold the
      widest string it ever prints, which the layout caps at three digits, so
      3 x 8.0 = 24.0 is the floor; 26 leaves a 2px hair. font_metrics.py
      --check recomputes that floor FROM THE FONT and fails if this is under
      it -- the two sides of that comparison never touch each other.
  - icon_src_px
      resources/macro-editor/icons/*.png are all 64x64 (their PNG IHDR says
      so). dir_px/btn_px are DRAW sizes; the audit's job is to catch either of
      them being raised past the source art, which would upscale a sprite and
      look like a blurry bug rather than a metrics bug.
]]
MarginLayout.METRICS = {
  digit_advance_px = 8.0,
  minus_advance_px = 5.897,
  text_line_h_px   = 18.0,
  count_reserve_px = 26.0,
  icon_src_px      = 64.0,
  dir_px           = 26.0,
  btn_px           = 22.0,
  icon_gap_px      = 2.0,
  row_gap_px       = 3.0,
  -- The `layout` viewer mode's 2x3 button cluster. 32 is an exact HALF of the
  -- 64px source art, which since the icons are resampled to their draw size at
  -- load (fbneo-rr texture_loader.h, LoadTextureFromPNGFitted) makes it the one
  -- draw size in this table that costs nothing at all to produce. It is also
  -- simply bigger than btn_px because in that mode the cluster IS the display
  -- rather than one field of a row.
  pad_btn_px       = 32.0,
  -- The stick and START, flanking the cluster. Smaller than a face button
  -- because they are smaller on a cabinet, and because 24 is what makes all
  -- three fit the widened column exactly -- see pad_block_px.
  pad_stick_px     = 24.0,
  pad_start_px     = 24.0,
  -- Its own gap, not icon_gap_px. Two pixels between 22px icons in a row reads
  -- as a run of buttons, which is what a row wants; two pixels between 32px
  -- cells reads as one block, and the cluster's whole job is to look like six
  -- separate buttons. 4 is also what makes the block fit the fixed column with
  -- slack left over -- see `pad_block_px`, which the spec checks against
  -- FIXED_INPUT_COLUMN_PX rather than against this number.
  pad_gap_px       = 4.0,
}

-- VSAV's native resolution. Only the ratio is used; passing the pair rather
-- than a pre-divided float so a caller reading this can recognise it.
MarginLayout.GAME_W, MarginLayout.GAME_H = 384, 224

-- Defaults a caller can override per side. `want` is what a side asks for;
-- `min` is the width below which drawing it is worse than not drawing it.
--
-- The left/right defaults are derived, not chosen -- see
-- `MarginLayout.default_input_margin_px()` and the note above it, which is
-- where the "how many buttons must fit on one line" decision is argued.
-- Writing a literal here would be the LINE_H mistake again, one indirection
-- further out.
MarginLayout.DEFAULT_MIN = { left = 40, right = 40, top = 20, bottom = 20 }
MarginLayout.DEFAULT_MIN_GAME_W = 320
MarginLayout.DEFAULT_MIN_GAME_H = 200

local M = MarginLayout.METRICS

local function num(v, dflt)
  if type(v) == "number" then return v end
  return dflt
end

local function max(a, b) if a > b then return a end return b end
local function min2(a, b) if a < b then return a end return b end

--[[
  ===========================================================================
  THE INPUT VIEWER'S MODES
  ===========================================================================

  WHAT A MODE IS. The margin input columns ARE the input viewer -- there is no
  second renderer any more. A mode is a named answer to "which question am I
  asking of my inputs", and each one is a set of pure facts about what a row
  contains. Four of them, because there are four questions, and because a
  named mode a user can pick is worth more than three independent toggles that
  interact in ways nobody has swept.

    full    everything, including the rows where you did nothing.
            "What exactly happened, and for how long."  DEFAULT.
    motion  direction and buttons, NO hold counts, and pure-neutral entries
            dropped. "Did my motion come out." The narrowest column.
    timing  direction, buttons AND hold counts, pure-neutral entries dropped.
            "How tight was that link" without spending rows on the gaps
            between attempts.
    layout  the classic arcade 2x3 button cluster -- LP MP HP over LK MK HK,
            with the stick beside it -- lit for what is held RIGHT NOW, drawn
            once at the top of the column, and `timing`'s rows underneath.
            "Which button IS that." See `pad_cluster`.

  Of the counts/idle pair, the fourth combination -- no counts but keep the
  idle rows -- is not a question anyone asks, so it is not offered. That is the
  argument for modes over switches: 2 booleans is 4 states, 3 of which are
  worth naming.

  WHY `layout` IS A MODE AND NOT A FOURTH TOGGLE. It changes what the column
  DRAWS rather than what a row contains, so it does not compose with the other
  two facts -- and it is the answer to a different question from all three of
  them. "Which physical button is MP" is not a question about your input
  history at all; it is a question about the panel, and the row list answers it
  badly by design (the icons are 22px and the answer is a colour). It also does
  not replace the history: the pad says what is held now, the rows say what you
  just did, and a column tall enough for twenty rows has room for both.

  WHAT IS *NOT* A MODE, and why:
    - WHICH PLAYERS are shown. Already expressible in the layout config
      (`margin_inputs_p1` = "off"). A second way to say it is a second writer
      for one fact, which is the defect this project keeps paying for.
    - NEWEST AT TOP VS BOTTOM. A margin column is fixed-height and does not
      scroll, so the entry you just made is the one that must not be able to
      fall off. Bottom-first is not a preference here, it is wrong, and
      offering it would be offering a setting that makes the panel lie.
    - HOW MANY ENTRIES. Owned by the viewer's `shown` slider (see `max_rows`
      below), not by the mode.
    - ICONS VS TEXT. A real axis -- text is much narrower -- but it needs a
      second row renderer in C++ and a second width rule here, and nobody
      asked for it. `[OPEN]`, deliberately unbuilt.

  ONE WRITER. The live value is owned by the shell's viewer panel and read
  back through `margin.layout()`. Nothing in Lua writes it; this table is the
  MODEL of what each value means, so the layout can size a column for the mode
  and the spec can sweep them.
]]
MarginLayout.VIEWER_FULL   = 1
MarginLayout.VIEWER_MOTION = 2
MarginLayout.VIEWER_TIMING = 3
MarginLayout.VIEWER_MODES = {
  { key = "full",   counts = true,  idle = true  },
  { key = "motion", counts = false, idle = false },
  { key = "timing", counts = true,  idle = false },
}
-- WHAT MODE 4 USED TO BE. The arcade pad shipped briefly as a fourth mode
-- (`layout`) and is now an independent toggle -- see PAD below. The value can
-- still arrive here, because a phobos checkout can run against an OLDER shell
-- binary that publishes it through margin.layout().viewer_mode, and clamping it
-- to `full` would silently change both axes at once. It maps to what it drew:
-- `timing` rows, pad on.
MarginLayout.VIEWER_LEGACY_LAYOUT = 4
MarginLayout.VIEWER_COUNT   = #MarginLayout.VIEWER_MODES
MarginLayout.VIEWER_DEFAULT = MarginLayout.VIEWER_FULL

-- Anything that is not a legal mode is `full`, for the same reason an illegal
-- placement choice is the default one: a stale settings file must not be able
-- to arm a viewer the panel could not produce.
--
-- `[MEASURED 2026-08-06]` THE TYPE GUARD BELOW IS CURRENTLY REDUNDANT, and
-- saying so is cheaper than a successor re-deriving it. VIEWER_MODES is a
-- 1..3 sequence, so a bare `VIEWER_MODES[v]` already returns nil for every
-- junk value the spec throws at it (0, -1, 99, 2.5, "motion", true, nil) --
-- replacing this whole test with the bare lookup leaves the suite at 990
-- passed. It is kept because it is what stops a NAMED key ever becoming
-- reachable: add `VIEWER_MODES.full = {...}` as an alias and the bare lookup
-- would accept the string, which is the kind of accident that only shows up
-- as a mode nobody can reproduce.
function MarginLayout.viewer_mode(v)
  if v == MarginLayout.VIEWER_LEGACY_LAYOUT then
    -- The migration, and it is deliberately here rather than at each caller:
    -- old mode 4 drew `timing`'s rows, so `timing` is the faithful reading of
    -- the row axis. The PAD half of it is recovered by pad_enabled() below,
    -- which reads the same legacy value.
    return MarginLayout.VIEWER_MODES[MarginLayout.VIEWER_TIMING]
  end
  if type(v) == "number" and v == math.floor(v)
     and v >= 1 and v <= MarginLayout.VIEWER_COUNT then
    return MarginLayout.VIEWER_MODES[v]
  end
  return MarginLayout.VIEWER_MODES[MarginLayout.VIEWER_DEFAULT]
end

--[[
  THE ARCADE PAD -- a toggle, not a mode.

  It shipped for a few hours as a fourth viewer mode and that was wrong: mode
  `layout` drew the 2x3 cluster and then carried on with `timing`'s rows, i.e.
  it WAS `timing` plus a pad. Folding the two into one radio meant "which rows
  do I want" and "do I want the pad" were a single choice, so the pad was
  unreachable above `full` rows at all. Three modes x on/off is nine
  combinations where the radio offered four.

  IT COSTS NO WIDTH AND IT DOES COST HEIGHT. The pad block and the rows STACK,
  so they never contend for the 140px of inner width -- the block is 136 and the
  row grid is 134, and both fit whether or not the other is drawn. What it
  spends is vertical: pad_block_h() + one gutter, which is rows the column no
  longer shows. That is the trade, and a short column drops ROWS for it rather
  than clipping the pad, because a clipped cabinet is the one thing worse than
  a shorter list.

  ONE WRITER, as with the mode: the shell's Input Viewer panel owns the live
  value and publishes it read-only as `margin.layout().input_pad`. Nothing in
  Lua writes it.
]]
MarginLayout.PAD_DEFAULT = false

--[[
  COLOUR CARRIES STRENGTH IN THE PAD, AND ONLY IN THE PAD.

  Yellow / blue / red for light / medium / heavy, applied by COLUMN so LP+LK are
  yellow, MP+MK blue, HP+HK red. All six buttons are round; nothing is a
  triangle.

  THIS IS THE SCHEME macro_editor_panel.cpp RECORDS AS HAVING FAILED, and it is
  right here for a reason that does not transfer. That comment says three
  strength colours reused across punch and kick "made e.g. LP and LK identical",
  so it gave each of the six its own colour and made punches circles and kicks
  triangles.

  In a 2x3 GRID THE ROW IS THE PUNCH/KICK CUE -- top row punches, bottom row
  kicks -- so position already carries what shape was carrying, and colour is
  free to mean strength alone. Three colours read faster than six, which is
  exactly why this is the canonical arcade layout.

  IN THE SCROLLING ROWS THERE IS NO POSITION. A row is a run of icons in
  whatever order they were pressed, so the same three-colour scheme there really
  would make LP and LK indistinguishable -- the failure that comment describes.
  The rows get NAMES instead.

  So the two surfaces use different schemes on purpose. DO NOT UNIFY THEM.
]]
MarginLayout.PAD_STRENGTHS = { "light", "medium", "heavy" }

-- Is the pad on, given what the shell published? `input_pad` is a boolean from
-- a current shell. An OLDER shell has no such field and says so only through
-- viewer_mode == 4, which is what that mode drew -- so the legacy value is read
-- here too rather than being lost when viewer_mode() maps it to `timing`.
function MarginLayout.pad_enabled(input_pad, viewer_mode_value)
  if type(input_pad) == "boolean" then return input_pad end
  if viewer_mode_value == MarginLayout.VIEWER_LEGACY_LAYOUT then return true end
  return MarginLayout.PAD_DEFAULT
end

--[[
  ===========================================================================
  THE LANES -- and why there is more than one
  ===========================================================================

  A LANE IS A NAMED POINT IN THE FRAME at which the emulator read the driver
  input bytes. Between the pad and the machine there are several writers --
  `joypad.set`, the macro layer, movie replay -- and when they disagree with
  the human the loser is silent. That silence is how a `.fr` movie recorded
  during macro playback ends up missing the macro.

    human   after GetInput, before any writer. What the hands did, and the one
            lane a script CANNOT put anything into.
    engine  after every writer. What the machine actually acted on.

  DIFFERENT DATA, NOT TWO SETTINGS OF ONE THING. During a scripted drive or
  macro playback the two genuinely differ, and THE DIVERGENCE IS THE SIGNAL --
  which is why the emulator captures both rather than moving one capture point.
  An earlier pass of this work moved the single capture from before the writers
  to after them; that traded one half of the data for the other, and the user
  was right to push back on it.

  A LIST, NOT A PAIR. The provenance view these feed is specced as
  `Frame : Player input : Engine Transform x N : Engine Output` -- the `x N` is
  the point. Nothing here may say "the other lane".

  WHAT THIS TABLE IS FOR. The live choice is owned by the shell's Input Viewer
  panel and read back through `margin.layout().input_lane`; nothing in Lua
  writes it, exactly as with the viewer mode. This is the MODEL of what each
  choice means, so a probe can name the lane it measured rather than assuming
  one, and so a spec can sweep them.

  `both` IS NOT A THIRD LANE -- it is the ENGINE lane with the rows that
  differed marked. A 152px column cannot hold two lanes side by side and
  widening it would move the game image, so the narrow surface gets a mark and
  the shell's developer view gets the full comparison. That split is
  deliberate and is the whole shape of this feature: the margins are the
  PLAYER's display and must pick one answer; the developer view shows every
  lane at once and has no lane control at all, because there the question IS
  the difference and a control would hide half of it.
]]
MarginLayout.LANE_HUMAN  = 1
MarginLayout.LANE_ENGINE = 2
MarginLayout.LANE_BOTH   = 3
MarginLayout.LANE_CHOICES = {
  { key = "human",  draws = "human",  marks = false },
  { key = "engine", draws = "engine", marks = false },
  { key = "both",   draws = "engine", marks = true  },
}
MarginLayout.LANE_COUNT = #MarginLayout.LANE_CHOICES
-- ENGINE, because it is what the margins showed before lanes existed -- so
-- gaining the setting changed nobody's display under them. Named here rather
-- than left as a bare 2 at the one place that reads it.
MarginLayout.LANE_DEFAULT = MarginLayout.LANE_ENGINE

-- Same fallback contract as `viewer_mode`: anything that is not a legal choice
-- is the default, so a stale settings file -- or an older shell publishing a
-- value this build does not know -- cannot arm a lane the panel could not
-- produce.
function MarginLayout.lane_choice(v)
  if type(v) == "number" and v == math.floor(v)
     and v >= 1 and v <= MarginLayout.LANE_COUNT then
    return MarginLayout.LANE_CHOICES[v]
  end
  return MarginLayout.LANE_CHOICES[MarginLayout.LANE_DEFAULT]
end

-- THE LANE DOES NOT CHANGE ANY WIDTH, and that is worth stating as code rather
-- than as a comment, because it is the property that keeps this setting from
-- moving the game image. `both` adds a 2px rule INSIDE the column's existing
-- gutter; it reserves nothing. A spec asserts the fixed width and the Auto
-- floor are identical across all three choices.
function MarginLayout.lane_extra_px(_choice)
  return 0
end

--[[
  HOW MANY BUTTONS MUST FIT ON ONE LINE -- the number the column's default
  width is built out of, and the one thing here that is a JUDGEMENT rather
  than a measurement. It is stated as a number with a reason rather than
  buried in an expression, so it can be argued with.

  THREE. Not six, which is what this used to budget for and what made the
  margins ~206px a side -- about a sixth of the window each, with the game
  visibly squeezed between them.

  Six is not an input. It is the widest row the layout must SURVIVE, and
  surviving it is what `input_rows`' wrapping is for: a 4-to-6 button row
  costs a second line inside the column and nothing else. Sizing every column,
  on every window, for a row nobody produces spends about seventy pixels a
  side permanently to avoid one extra line in a case that does not arise.

  Three is what a hand does: a punch or a kick is one, the two-button inputs
  (PP / KK dashes, guard cancel, Dark Force) are two, and three is the ceiling
  on what is reachable at once. Past that the row wraps and says so.

  The spec pins both halves of this: that the Auto width fits EXACTLY this
  many buttons inline (so the width rule and the packing rule are two
  independent sources that have to agree), and that all six pressed at the
  Auto width still overlap nothing.
]]
MarginLayout.INPUT_INLINE_BUTTONS = 4

-- ONE GUTTER VALUE for the whole panel: between the three fields, and at both
-- ends of the row. Having a single number is the difference between a panel
-- that looks designed and one that looks assembled, and it means there is one
-- thing to change rather than three that have to be kept equal by hand.
-- margin_panels.cpp insets the P1/P2 heading by the same value, so the heading
-- and the rows share one left edge rather than two that merely look similar.
MarginLayout.EDGE_PAD_PX = 6.0

--[[
  THE COLUMN IS THREE FIELDS, not a left-to-right pack.

  WHAT THIS FIXES, and it is what a photograph showed rather than what the
  arithmetic said. Every number in the old row layout was correct and the
  result still read badly: the direction icon was flush left, the hold count
  was flush right, and on a 206px column with no buttons pressed -- which is
  most rows, most of the time -- there were about 154px of nothing between
  them. Two specks at opposite edges of a wide empty strip is not a panel.

  So a row is laid out on a GRID of three fields at fixed x, rather than each
  row packing from the left independently:

      | pad |  dir  | gap |     buttons      | gap | count | pad |
      |  4  |  26   |  6  |  n x 22 (+2 ea)  |  6  |  26   |  4  |

  Every field's x is a function of the COLUMN WIDTH and the viewer mode only --
  never of what is in the row. So the direction icons form a column, the
  buttons form a column, and the counts form a column, and the eye can scan
  down any one of them. `columns()` returns those extents so a spec can assert
  exactly that: same x whatever the row contains.

  GROUP_GAP separates the three fields; ICON_GAP separates buttons WITHIN the
  button field. Two different gaps because they mean different things -- one is
  a field boundary, the other is spacing inside a run -- and using one number
  for both is how the fields stopped being legible as fields.

  WRAPPED LINES START AT THE BUTTON FIELD, not at x=0. A continuation line is
  more buttons, so it belongs under the buttons; starting it under the
  direction icon put it in a different column from the thing it continues.
]]
MarginLayout.GROUP_GAP_PX = 6.0
-- Same number, said once. (Kept as two names because they mean different
-- things -- an edge inset and a field boundary -- and a future change might
-- legitimately separate them.)

--[[
  THE COLUMN HAS A FIXED WIDTH, and that is a UI decision rather than a
  derivation. It is the default; Auto (size-to-content) is still a choice.

  WHY FIXED WINS HERE. An Auto width follows its content, and the content is
  the player's inputs -- so the column, and therefore the GAME RECT, changes
  size when the input pattern changes or when the viewer mode is switched. A
  training HUD that resizes the play area while you are playing is the wrong
  kind of motion, and it is the kind you notice most. Fixed costs a few pixels
  that a given frame might not need and buys a layout that never moves.

  152, and the number is a grid rather than a preference:

      gutter 6 + group 134 + gutter 6                               = 146
      rounded up to the 8px UI grid                                 = 152

  where the group is dir 26 + gap 6 + buttons 70 + gap 6 + count 26, and
  `buttons` is INPUT_INLINE_BUTTONS (3) slots of 22 with 2 between them. The
  6px of surplus falls on the game-facing side, so the count keeps more than
  its gutter of clearance from the play area -- which is the half of the
  complaint that was about the count "almost overlapping the edge".

  THE DERIVATION DID NOT GO TO WASTE -- IT BECAME THE FLOOR.
  `default_input_margin_px()` still computes the width of the row that must not
  wrap, and a spec asserts the fixed width is at least that in every viewer
  mode. A fixed width below the floor would silently clip the row it was
  supposed to hold, which is the one way "designed constant" could go wrong.

  ONE WIDTH FOR ALL THREE MODES, deliberately. `motion` needs less (no count
  column) and gets the slack as a fourth inline button slot instead of a
  narrower margin -- because a margin that changed width when you changed mode
  would be exactly the moving layout this is here to stop.
]]
MarginLayout.FIXED_INPUT_COLUMN_PX = 176.0

-- The width one input row occupies: the direction icon, `n` buttons each with
-- its leading gap, and -- when the mode shows one -- the count field behind a
-- group gap. Derived from METRICS so raising an icon size moves every width
-- below with it instead of silently overflowing.
function MarginLayout.row_px_for(n, with_count)
  local w = M.dir_px + MarginLayout.GROUP_GAP_PX
          + (n or 0) * M.btn_px + max(0, (n or 0) - 1) * M.icon_gap_px
  if with_count then w = w + MarginLayout.GROUP_GAP_PX + M.count_reserve_px end
  return w
end

-- The widest row that exists at all: every button and the count, on one line.
-- Not what a column is sized for (see INPUT_INLINE_BUTTONS) -- kept because
-- "the widest thing this can be asked to draw" is still a number the specs and
-- the wrapping rule reason about.
function MarginLayout.widest_row_px()
  return MarginLayout.row_px_for(6, true)
end

--[[
  THE PAD BLOCK -- the classic arcade layout, as a width.

      | pad |  stick  | gap |   LP   MP   HP   |    slack    |
      |     |         |     |   LK   MK   HK   |             |
      |  6  |   26    |  6  |  32+4+32+4+32    |             |
                             \--- cluster 104 ---/
      \------------- block 136 -------------/

  Six cells in two rows of three, in the order they sit on a cabinet: punches
  on top, kicks beneath, light-to-heavy left to right. That ordering is the
  whole point of the mode -- it is the layout the player's hand is on -- so it
  is not derived from anything and not configurable.

  THE STICK GOES BESIDE THE CLUSTER, NOT ABOVE IT, and that is what keeps the
  block inside the fixed column: beside costs 26 + 6 of WIDTH, of which the
  column has exactly enough, while above would cost a third of the block's
  height for one glyph and leave the cluster's row of slack unused. It is also
  what a cabinet looks like.

  136 + two 6px gutters = 148, against FIXED_INPUT_COLUMN_PX = 152. That 4px of
  slack is checked by a spec rather than asserted here, because the interesting
  failure is the one where somebody raises pad_btn_px and the block silently
  stops fitting the column it is drawn in.
]]
--[[
  THE STICK LEFT THE PAD, AND START TOOK ITS PLACE. `[MEASURED]` and it was not
  a preference -- there is no arrangement that holds a stick, three 32px columns
  and a START inside the fixed column:

      inner width (152 - 2x6)                              = 140
      stick 26 + gap 6 + cluster 104 + gap 6 + START 26     = 168   OVER by 28
      ... with START shrunk to 18                           = 160   OVER by 20
      largest cell that fits stick + cluster + START(20)    = 24    (from 32)

  Shrinking the cells to 24 to keep the stick spends 25% of the legibility the
  pad exists for on a glyph that is already drawn on every history row below it.
  So the stick is dropped from the PAD only, and START sits on the right:

      cluster (3 x 32, gap 4) 104 + gap 6 + START 26        = 136   FITS, slack 4

  which is the SAME 136px footprint the stick version had, so the committed
  fixed width and everything specced against it are untouched. The direction is
  not lost -- the rows underneath carry it, and the newest of them is the
  current input.
]]
function MarginLayout.pad_block_px(metrics)
  local m = metrics or M
  local cell  = num(m.pad_btn_px, M.pad_btn_px)
  local gap   = num(m.pad_gap_px, M.pad_gap_px)
  local stick = num(m.pad_stick_px, M.pad_stick_px)
  local start = num(m.pad_start_px, M.pad_start_px)
  return stick + MarginLayout.GROUP_GAP_PX
       + 3 * cell + 2 * gap
       + MarginLayout.GROUP_GAP_PX + start
end

-- What the pad costs VERTICALLY: two rows of cells, their gap, and one gutter
-- separating the block from the first input row. This is the whole price of the
-- toggle -- it takes nothing from the width -- so it is stated as a function
-- rather than left as an expression inside the renderer, and a spec turns it
-- into "how many rows do you lose".
function MarginLayout.pad_block_h_px(metrics)
  local m = metrics or M
  local cell = num(m.pad_btn_px, M.pad_btn_px)
  local gap  = num(m.pad_gap_px, M.pad_gap_px)
  return 2 * cell + gap + MarginLayout.GROUP_GAP_PX
end

-- How many input rows a column of this height shows, with and without the pad.
-- The renderer drops rows to pay for the pad; this says how many, so "the pad
-- costs about three rows" is a measured claim rather than an impression.
function MarginLayout.rows_for_height(region_h, mode, pad_on, metrics)
  local m = metrics or M
  local head = num(m.text_line_h_px, M.text_line_h_px) + 4
  local avail = num(region_h, 0) - head
  if pad_on then avail = avail - MarginLayout.pad_block_h_px(m) end
  local row_h = max(num(m.dir_px, M.dir_px), num(m.text_line_h_px, M.text_line_h_px))
  local step  = row_h + num(m.row_gap_px, M.row_gap_px)
  if avail < row_h then return 0 end
  return 1 + math.floor((avail - row_h) / step)
end

--[[
  pad_cluster(region_w, metrics, mirror) -> { ok, w, h, cluster_x, cell_w,
      start_x, start_y, start_w, cells = { {button, strength, kick, x, y, w, h}, ... } }

  The classic arcade panel: six ROUND buttons in two rows of three -- punches
  over kicks, light to heavy left to right -- and a START button to their right.

  PURE, and a function of the column width only -- never of what is pressed.
  `cells` always holds all six, in button order (1..6 = LP MP HP LK MK HK,
  matching InputHistoryEntry::buttons); WHICH of them is lit is the renderer's
  business, and keeping the six positions independent of the six states is what
  stops the cluster reflowing as you play.

  NOTHING IS A TRIANGLE and nothing here says how to draw a shape. Each cell
  carries its `strength` (the colour axis) and whether it is a `kick` (the row
  axis) as facts, so the renderer never re-derives them from an index -- see
  PAD_STRENGTHS for why colour may carry strength alone here and must not in
  the scrolling rows.

  TAKES NO MODE. The pad is a toggle orthogonal to the viewer mode, so its
  geometry cannot depend on one. Whether to draw it is the CALLER's question
  (pad_enabled); this answers only "where would it go".

  Returns ok = false when the column is too narrow to hold the block whole. The
  caller draws nothing rather than a clipped cabinet.

  `mirror` reflects the block for a right-hand column, item by item, using the
  same [w - (x + width)] reflection `input_rows` uses -- so the two columns read
  as a facing pair.
]]
function MarginLayout.pad_cluster(region_w, metrics, mirror)
  local m  = metrics or M
  local out = { ok = false, w = 0, h = 0, cells = {} }

  local pad   = MarginLayout.EDGE_PAD_PX
  local ggap  = MarginLayout.GROUP_GAP_PX
  local cell  = num(m.pad_btn_px, M.pad_btn_px)
  local gap   = num(m.pad_gap_px, M.pad_gap_px)
  local stick = num(m.pad_stick_px, M.pad_stick_px)
  local start = num(m.pad_start_px, M.pad_start_px)

  out.w = MarginLayout.pad_block_px(m)
  out.h = 2 * cell + gap
  out.cell_w = cell
  -- A column that cannot hold the block whole shows none of it. A half-drawn
  -- cabinet is worse than no cabinet: it would still look like a button
  -- layout, and it would be the wrong one.
  if num(region_w, 0) + 1e-9 < out.w + 2 * pad then return out end
  out.ok = true

  -- STICK LEFT, CLUSTER, START RIGHT -- a cabinet's own order, which the
  -- column is finally wide enough to hold.
  out.stick_x   = pad
  out.stick_w   = stick
  out.stick_y   = (out.h - stick) / 2
  out.cluster_x = out.stick_x + stick + ggap
  for i = 1, 6 do
    local col = (i - 1) % 3
    local row = math.floor((i - 1) / 3)
    out.cells[i] = {
      button = i,
      -- COLUMN CARRIES STRENGTH, row carries punch/kick. Emitted per cell so
      -- the renderer never re-derives it, and so a spec can assert LP and LK
      -- share a strength without reproducing the arithmetic.
      strength = MarginLayout.PAD_STRENGTHS[col + 1],
      kick = (row == 1),
      x = out.cluster_x + col * (cell + gap),
      y = row * (cell + gap),
      w = cell, h = cell,
    }
  end
  out.start_w = start
  out.start_x = out.cluster_x + 3 * cell + 2 * gap + ggap
  out.start_y = (out.h - start) / 2

  if mirror then
    local rw = num(region_w, 0)
    out.stick_x   = rw - (out.stick_x + stick)
    out.cluster_x = rw - (out.cluster_x + 3 * cell + 2 * gap)
    out.start_x   = rw - (out.start_x + start)
    for _, c in ipairs(out.cells) do c.x = rw - (c.x + c.w) end
  end
  return out
end

-- THE FLOOR, and at Auto thickness also the width itself: the compact group,
-- plus one gutter at each end.
--
--   full / timing   6 + (26 + 6 + 70 + 6 + 26) + 6 = 146px
--   motion          6 + (26 + 6 + 70)          + 6 = 114px
--   layout          6 + (26 + 6 + 104)         + 6 = 148px   <- the PAD BLOCK,
--                   which is wider than that mode's row, so it is what the
--                   floor has to clear. Taking the row's width here would be a
--                   floor that the thing actually drawn does not fit in.
--
-- The fixed default (152) must be >= this in every mode, or it clips the thing
-- it was chosen to hold. A spec asserts that in all four.
function MarginLayout.default_input_margin_px(mode, pad_on)
  local m = MarginLayout.viewer_mode(mode)
  local w = MarginLayout.row_px_for(MarginLayout.INPUT_INLINE_BUTTONS, m.counts)
  -- The column has to hold BOTH, because they stack -- so the floor is the
  -- WIDER of the two, not their sum. That is the whole reason the pad costs no
  -- width: at 136 the block is already narrower than a full/timing row grid.
  if pad_on then w = max(w, MarginLayout.pad_block_px()) end
  return w + 2 * MarginLayout.EDGE_PAD_PX
end

--[[
  columns(region_w, mode) -> { pad, group_x, group_w, dir_x, dir_w,
                               btn_x, btn_w, count_x, count_w, ok }

  The three fields' extents for a column of this width in this mode. PURE, and
  a function of the width and the mode ONLY -- never of a row's contents, which
  is the property that makes the fields read as columns.

  ONE COMPACT GROUP, NOT `space-between`. THIS IS THE BUG THIS FUNCTION WAS
  REWRITTEN TO FIX, and it is worth stating exactly, because the first version
  of this grid had it too and looked fine in the arithmetic.

  The direction icon was anchored to the column's OUTER edge and the hold count
  to its INNER one, with the button field stretched to fill whatever lay
  between. Every number was correct and the result was unreadable: measured off
  ~/Documents/screencaps4claude/2026-08-06_12-03.png (a 1041px window, game rect
  x=211..830), P1's glyph sat at x~10-20 hard against the window edge, its count
  ended at x~209 hard against the game edge, and there were ~185px of empty
  black between them on every row. The user's two complaints -- "all that black
  space between direction input and text" and "the frame held number is almost
  overlapping the edges of the screen" -- are one cause: the count was not NEAR
  the edge, it was ANCHORED to it, and the margin's whole width was being spent
  as a gap.

  So the three fields are now a GROUP of fixed width, placed as a unit:

      | pad |  dir  | gap |  buttons  | gap | count |   slack   |
      |  6  |  26   |  6  |    70     |  6  |  26   |           |
      \------------------ group: 134 -----------------/

  The button field is a FIXED three slots, not "whatever is left over" -- that
  substitution is what let the group stretch. It is a reserved column that is
  often empty, the way a table cell is, rather than dead space.

  The group is anchored to the OUTER edge (the window side) with one gutter of
  padding, and any slack falls on the INNER side, between the group and the
  game. So nothing touches either edge: the user's "hug the screen" is honoured
  against the window, and the count keeps real clearance from the play area.

  MIRRORING STAYS A REFLECTION OF EVERY ITEM, and that is correct now rather
  than in spite of the above. Reflecting a COMPACT group both moves it to the
  far edge and reverses the order within it -- so P2 reads count-nearest-the-
  game and glyph-nearest-the-window, the mirror image of P1. It was never the
  mirroring that was wrong; it was that the thing being mirrored spanned the
  whole column.

  `ok` is false when the width cannot hold even the direction icon and the
  count with their padding; the caller draws nothing rather than a clipped
  half-row.
]]
function MarginLayout.columns(region_w, mode, metrics)
  local m = metrics or M
  local vm = MarginLayout.viewer_mode(mode)
  local pad   = MarginLayout.EDGE_PAD_PX
  local ggap  = MarginLayout.GROUP_GAP_PX
  local dir_w = num(m.dir_px, M.dir_px)
  local btn_px = num(m.btn_px, M.btn_px)
  local igap  = num(m.icon_gap_px, M.icon_gap_px)
  local cnt_w = vm.counts and num(m.count_reserve_px, M.count_reserve_px) or 0

  -- The button field is a fixed number of slots. This is the number that makes
  -- the group compact instead of elastic.
  local n = MarginLayout.INPUT_INLINE_BUTTONS
  local btn_w = n * btn_px + max(0, n - 1) * igap

  -- A column narrower than the design width loses button slots from the field
  -- rather than letting the group overflow -- the count and the direction icon
  -- are what the column exists to say, so they are the last things to go.
  local room = region_w - 2 * pad - dir_w - ggap - (cnt_w > 0 and (ggap + cnt_w) or 0)
  if btn_w > room then
    btn_w = max(0, room)
  end

  local group_w = dir_w + ggap + btn_w + (cnt_w > 0 and (ggap + cnt_w) or 0)
  local out = {
    pad = pad, dir_w = dir_w, count_w = cnt_w,
    btn_w = btn_w, group_w = group_w,
  }
  out.group_x = pad
  out.dir_x   = out.group_x
  out.btn_x   = out.dir_x + dir_w + ggap
  out.count_x = out.btn_x + btn_w + (cnt_w > 0 and ggap or 0)
  -- Room for the direction icon, the count and both gutters at minimum.
  out.ok = region_w + 1e-9 >= 2 * pad + dir_w
                              + (cnt_w > 0 and (ggap + cnt_w) or 0)
  return out
end

-- Is this entry one where the player did nothing at all? The `motion` and
-- `timing` modes drop these. Pure, and the single definition -- the C++
-- renderer mirrors this test, and "neutral" meaning two different things on
-- the two sides is exactly the drift the mirror probe exists to catch.
function MarginLayout.is_idle(e)
  if type(e) ~= "table" then return true end
  if (e.direction or 5) ~= 5 then return false end
  local b = e.buttons or {}
  for i = 1, 6 do if b[i] then return false end end
  return true
end

-- The entries a mode actually shows, in the order given. Pure, so the filter
-- is checkable without a running column.
function MarginLayout.visible_entries(entries, mode)
  local m = MarginLayout.viewer_mode(mode)
  if m.idle then return entries or {} end
  local out = {}
  for _, e in ipairs(entries or {}) do
    if not MarginLayout.is_idle(e) then out[#out + 1] = e end
  end
  return out
end

-- Aspect-preserving fit of `aspect` into a box. Returns 0,0 for a degenerate box.
local function fit(box_w, box_h, aspect)
  if box_w <= 0 or box_h <= 0 or aspect <= 0 then return 0, 0 end
  local w = box_w
  local h = w / aspect
  if h > box_h then
    h = box_h
    w = h * aspect
  end
  return w, h
end

-- Shrink a pair of reserves proportionally so their sum fits `budget`.
-- Proportional rather than first-come so a lopsided request (a wide legend at
-- the bottom, nothing at the top) degrades in proportion to what was asked for
-- instead of starving whichever side happens to be resolved second.
local function squeeze(a, b, budget)
  local total = a + b
  if budget < 0 then budget = 0 end
  if total <= budget or total <= 0 then return a, b end
  local k = budget / total
  return a * k, b * k
end

--[[
  compute(opts) -> layout

  opts:
    avail_w, avail_h   REQUIRED. The content region the shell is laying out in
                       (for the shell that is ##game_view's GetContentRegionAvail,
                       i.e. padding and scrollbar already subtracted).
    aspect             game width/height. Defaults to VSAV's 384/224.
    want               {left=,right=,top=,bottom=} px asked for. Absent/0 = the
                       side is not wanted and is reported as such.
    min                {left=,right=,top=,bottom=} px floor per side.
    min_game_w/h       floors for the game image.
    game_w, game_h     OPTIONAL. The size the game is COMMITTED to being drawn
                       at -- the aspect fit into the whole region with the
                       Video > Game size zoom already applied (GameScale.fit).
                       Absent means "no commitment", which is exactly the old
                       behaviour. See THE COMMITTED SIZE below.
    fill               OPTIONAL {left=,right=,top=,bottom=} booleans: may this
                       side absorb the space the game did not take? Set by
                       resolve() from the thickness choice -- Auto fills, a
                       fixed number does not. Absent = nothing fills, which is
                       again exactly the old behaviour. See FILL below.

  returns:
    {
      game    = {x=,y=,w=,h=},
      regions = { left=R, right=R, top=R, bottom=R },
      order   = {"top","bottom","left","right"},
    }
    where R = {x=,y=,w=,h=, shown=bool, reason=string|nil, want=number}

  `w`/`h` on a region is the space that EXISTS on that side; `shown` says
  whether anything is drawn in it. They differ because the aspect-fit slack is
  handed to the side regions (a margin gets the free pillarbox for nothing),
  but a side that was never asked for still reports the space it could have had.
]]
function MarginLayout.compute(opts)
  opts = opts or {}
  local avail_w = num(opts.avail_w, 0)
  local avail_h = num(opts.avail_h, 0)
  local aspect  = num(opts.aspect, MarginLayout.GAME_W / MarginLayout.GAME_H)

  local want = opts.want or {}
  local mins = opts.min or {}
  local function want_of(k) return max(0, num(want[k], 0)) end
  local function min_of(k) return max(0, num(mins[k], MarginLayout.DEFAULT_MIN[k])) end

  local min_gw = num(opts.min_game_w, MarginLayout.DEFAULT_MIN_GAME_W)
  local min_gh = num(opts.min_game_h, MarginLayout.DEFAULT_MIN_GAME_H)

  local wt, wb = want_of("top"), want_of("bottom")
  local wl, wr = want_of("left"), want_of("right")

  -- MAY THE GAME SHRINK? A preference, not a fact, so it is configurable --
  -- and it changes the budget rather than the arithmetic after it.
  --
  -- When it may not, the margins get only the space the game is not using:
  -- the game's committed size is subtracted from the region and what is left
  -- is the entire budget. That the game then really does keep its size is not
  -- obvious -- reserving width also lowers the box the game is fit into -- so
  -- it is proved in the spec ("never shrinks the game by a single pixel")
  -- rather than asserted here.
  local allow_shrink = opts.allow_shrink
  if allow_shrink == nil then allow_shrink = true end

  --[[
    THE COMMITTED SIZE, and why this module now has to be told it.

    `[MEASURED 2026-08-08]` from ~/Documents/screencaps4claude/2026-08-08_01-38.png:
    a 1270x901 content region, `margin_shrink_game` = Never, the game drawn at
    384x224 (exactly 1x native, i.e. Video > Game size = 1x), the bottom band
    granted its 52px, and the left and right columns DROPPED with "no room
    (game locked)". Roughly 90% of the window was flat black.

    Every one of those numbers was this module's rule working as written, and
    the rule was wrong. The budget under Never was `avail - fit(avail)` -- the
    LETTERBOX -- and the letterbox is computed from the aspect fit, which is the
    game's size only when the zoom is `auto`. The user had picked 1x precisely
    to make room ("fit to window will make the margins not appear"), and the
    886x677 px the zoom handed back was invisible here: reserved against
    nothing, granted to nobody, painted black.

    So the input is no longer just an ASPECT. It is the size the game is
    committed to being drawn at, zoom included, and the two things that follow
    are the whole fix:

      * the Never budget is `avail - committed`, not `avail - fit(avail)`
      * the game rect is CAPPED at the committed size, so the leftover is a
        real number this module can hand to a margin instead of a rect the game
        was never going to fill

    Absent, it means "no commitment": the budget basis and the cap both fall
    back to the aspect fit, which is byte-for-byte the old behaviour. That is
    what keeps every caller that does not know about the zoom correct.
  ]]
  local commit_w = num(opts.game_w, 0)
  local commit_h = num(opts.game_h, 0)
  local committed = (commit_w > 0 and commit_h > 0)

  -- Reserve.
  --
  -- THE TWO FLOORS ARE COUPLED THROUGH THE ASPECT, which is the part that is
  -- easy to get wrong and was, first time through. The game is aspect-fit, so
  -- taking width away also takes height away: a horizontal reserve budgeted
  -- only against `min_game_w` happily squeezed a 384x224 game down to
  -- 320x186 and sailed past a 200px height floor. Each budget therefore has
  -- to respect BOTH floors, expressed in its own axis:
  --
  --   need_w = max(min_game_w, min_game_h * aspect)
  --   need_h = max(min_game_h, min_game_w / aspect)
  --
  -- (When the game is limited by the other axis instead, the extra term is
  -- the smaller of the two and changes nothing -- so this is a tightening,
  -- never a loosening.)
  local need_w = max(min_gw, min_gh * aspect)
  local need_h = max(min_gh, min_gw / aspect)
  local fit_w, fit_h = fit(avail_w, avail_h, aspect)
  -- The size below which the margins may not push the game. Under Allow that
  -- is the floor pair; under Never it is the whole aspect fit, which is what
  -- "never shrink" has always meant.
  local keep_w, keep_h
  if allow_shrink then
    keep_w, keep_h = need_w, need_h
  else
    keep_w, keep_h = fit_w, fit_h
  end
  -- THE COMMITMENT ONLY EVER ENLARGES THE BUDGET, and the `min` is the whole
  -- guarantee. A game the zoom has pinned at 384px wide is not using the other
  -- 886, so the margins may have them -- but a commitment BIGGER than the
  -- basis must not be allowed to reduce a budget that already existed, or
  -- Allow's min-game floors would quietly stop being floors. min() is the one
  -- character that says both.
  if committed then
    keep_w = min2(keep_w, commit_w)
    keep_h = min2(keep_h, commit_h)
  end
  local h_budget = avail_w - keep_w
  local v_budget = avail_h - keep_h
  local gt, gb = squeeze(wt, wb, v_budget)
  local gl, gr = squeeze(wl, wr, h_budget)
  -- What each side asked for versus what the budget allowed, kept so a fixed
  -- thickness that could not be honoured is REPORTED rather than silently
  -- becoming a different number. A margin quietly 40px thinner than the one
  -- you configured reads as the config not working.
  local clamped = {
    top = gt + 1e-9 < wt, bottom = gb + 1e-9 < wb,
    left = gl + 1e-9 < wl, right = gr + 1e-9 < wr,
  }

  -- Drop a side that ended up under its floor. Dropping only ever gives the
  -- game MORE room, so this cannot cascade into another side being squeezed.
  local reason = {}
  local function settle(granted, wanted, key)
    if wanted <= 0 then
      reason[key] = MarginLayout.REASON_NOT_REQUESTED
      return 0, false
    end
    if granted + 1e-9 < min_of(key) then
      -- Two different facts, and a user who set "never shrink the game" is
      -- entitled to be told that is why their margin vanished rather than
      -- being told the window is small.
      reason[key] = allow_shrink and MarginLayout.REASON_NO_ROOM
                    or MarginLayout.REASON_NO_ROOM_LOCKED
      return 0, false
    end
    return granted, true
  end
  local shown = {}
  gt, shown.top    = settle(gt, wt, "top")
  gb, shown.bottom = settle(gb, wb, "bottom")
  gl, shown.left   = settle(gl, wl, "left")
  gr, shown.right  = settle(gr, wr, "right")

  -- The game gets what is left, aspect-fit into it and then capped at the size
  -- it is committed to. The cap is what turns "the space the game is not
  -- using" from a thing you can see in a photograph into a number below.
  local inner_w = max(0, avail_w - gl - gr)
  local inner_h = max(0, avail_h - gt - gb)
  local gw, gh = fit(inner_w, inner_h, aspect)
  if committed and commit_w < gw then gw, gh = commit_w, commit_h end

  --[[
    FILL -- the leftover on an axis goes to the sides that asked to absorb it.

    WHAT A THICKNESS SETTING MEANS, because "be exactly 120px" and "fill the
    leftover" cannot both be true and picking silently would make the menu lie.
    The answer uses the setting that already exists rather than adding one:

      a FIXED thickness (60/90/120/160/200/240/300) is an EXACT ask, exactly as
      it is today. You said 120, you get 120, and the space the game is not
      using stays where it is. Nothing about those seven values changes.

      AUTO -- which already means "be the size your content needs" -- gains the
      second half of that sentence: "...and take whatever the game left over".
      It is the only choice whose number was never the user's in the first
      place, so it is the only one that can grow without contradicting an
      instruction. `margin_thick_bottom` = Auto is the fill switch, and setting
      the band to a fixed number is how you turn it back off.

    THE LEFTOVER IS SPLIT EVENLY between the sides of a pair that are both
    SHOWN and filling. Three cases, and only one is a change from today:

      neither fills  nothing is added; the leftover stays as centring slack and
                     the regions report the space they could have had. Today,
                     byte for byte -- which is what keeps all seven fixed
                     thicknesses and every existing spec correct.
      both fill      half each. inner then equals the game exactly, so `gx` and
                     `gy` land on `gl`/`gt` and the game stays centred.
      exactly one    it takes the whole leftover and the game sits flush
                     against the other edge. This is the user's request in
                     their own words -- "the margins should fill space" -- and
                     the alternative, half to the band and half left black, is
                     the same complaint with a smaller number.

    FILL CANNOT RESCUE A DROPPED SIDE, and that is load-bearing rather than
    incidental. It runs AFTER settle(), it only ever adds to a side that is
    already `shown`, and a side is shown or not purely on what the ASK could be
    granted. So a 16:9 game in a 16:9 window has no leftover, fill adds nothing,
    and the drop notice fires exactly as it did before. Make the ask elastic
    instead and "dropped" becomes a state nothing can reach -- a notice that
    never fires is worse than no notice, because it reads as an all-clear.

    IT ALSO CANNOT OVERLAP THE GAME, for the same reason nothing here can: the
    game rect is computed from what is left, and the leftover is BY DEFINITION
    what the game did not take. The regions touch its edges and stop.
  ]]
  local fills = opts.fill or {}
  local function filling(k) return (shown[k] and fills[k]) and true or false end
  local function fill(a, b, ga, gb_, slack)
    if slack <= 0 then return ga, gb_ end
    local fa, fb = filling(a), filling(b)
    local n = (fa and 1 or 0) + (fb and 1 or 0)
    if n == 0 then return ga, gb_ end
    local share = slack / n
    return ga + (fa and share or 0), gb_ + (fb and share or 0)
  end
  gl, gr = fill("left", "right", gl, gr, inner_w - gw)
  gt, gb = fill("top", "bottom", gt, gb, inner_h - gh)

  inner_w = max(0, avail_w - gl - gr)
  inner_h = max(0, avail_h - gt - gb)
  local gx = gl + (inner_w - gw) / 2
  local gy = gt + (inner_h - gh) / 2

  -- Regions. Top/bottom are full-width bands and own the corners: the legend
  -- is wide and the input columns are narrow, so the corners are worth more to
  -- the bands. The side columns occupy the vertical strip between them, and
  -- run all the way to the game's edge -- which is how they collect the
  -- pillarbox slack for free.
  local band_y = gt
  local band_h = max(0, avail_h - gt - gb)

  local function region(x, y, w, h, key, wanted)
    return {
      x = x, y = y, w = max(0, w), h = max(0, h),
      shown = shown[key] or false,
      reason = reason[key],
      want = wanted,
      clamped = (shown[key] and clamped[key]) or false,
    }
  end

  return {
    allow_shrink = allow_shrink,
    game = { x = gx, y = gy, w = gw, h = gh },
    regions = {
      top    = region(0, 0, avail_w, gt, "top", wt),
      bottom = region(0, avail_h - gb, avail_w, gb, "bottom", wb),
      left   = region(0, band_y, gx, band_h, "left", wl),
      right  = region(gx + gw, band_y, avail_w - (gx + gw), band_h, "right", wr),
    },
    order = { "top", "bottom", "left", "right" },
  }
end

--[[
  ===========================================================================
  THE CONFIG, AND WHAT IS DELIBERATELY NOT IN IT
  ===========================================================================

  CONFIGURABLE, because they are preferences and nobody should be guessing
  them for the user: which panel sits on which side, how thick each margin is,
  whether a panel is on at all, and whether the game is allowed to shrink to
  make room.

  NOT CONFIGURABLE, on purpose: font size, line height, glyph advance,
  padding. Those are MEASUREMENTS (see METRICS above), and a settings field
  turns a measured fact into a number the user has to get right. That is the
  exact shape of the defect this module was written after: `LINE_H = 11` was
  hand-set, disagreed with the font's real line box for months, and no spec
  could catch it because every rectangle derived from that one constant. A
  config field would make that easier to reach, not harder. They are measured,
  pinned, and audited by tools/font_metrics.py --check, and the layout adapts
  around them.

  TWO OWNERS, AND THEY OWN DIFFERENT FACTS. This is the split that keeps the
  training menu and the shell's viewer panel from becoming two writers of one
  setting:

    LAYOUT       -- which panel is on which side, how thick, on/off, whether
                    the game may shrink. Owned by the TRAINING MENU (it is
                    what you change without a mouse, mid-session), lives in
                    training_settings.json, resolved here, published to the
                    shell. MENU_ITEMS below is the list.
    THE VIEWER   -- what a row of inputs contains: the mode, how many entries
                    are shown, how long they are kept. Owned by the SHELL's
                    Input Viewer panel, because sliders and a live preview are
                    native there and a list-of-choices menu fits them poorly.
                    Lua never writes these; `resolve` READS the mode back
                    (through margin.layout()) only to size an Auto column.

  No key is written by both, so they cannot drift. That is deliberate: this
  repo's standing example of one fact with two writers is
  globals.stats.p*_current_move_list against globals.state.char_moves, where a
  same-frame character switch yields a nil move object.

  THE DEFAULTS ARE THE PATH THAT HAS TO BE GOOD. Every choice list starts at
  "Default" and an entirely absent options table resolves to inputs left and
  right and the legend along the bottom -- which is the feature working. This
  repo has a drawer full of configurable-but-never-configured features
  (move-conditions.lua sat with 100 populated conditions and zero callers), so
  nothing here waits to be switched on.
]]

-- The panels that can be placed. "inputs_p1"/"inputs_p2" are drawn natively
-- from the emulator's own input ring buffer; "legend" is a published band
-- (whatever a script puts in it -- today, the phase legend).
MarginLayout.PANELS = { "inputs_p1", "inputs_p2", "legend" }

-- Menu choices. 1 is always "Default" and means the built-in placement, the
-- same contract as scripts/trainers/vsav-video-layers.lua's lists.
MarginLayout.PLACE_DEFAULT = 1
MarginLayout.PLACE_CHOICES = { "default", "left", "right", "top", "bottom", "off" }
MarginLayout.PLACE_COUNT   = #MarginLayout.PLACE_CHOICES

-- Where each panel goes when its choice is "Default". P1 on the left and P2
-- on the right is the request; the legend goes in a band because a band is
-- wide and a legend is a wrapping row of chips.
MarginLayout.DEFAULT_PLACEMENT = {
  inputs_p1 = "left",
  inputs_p2 = "right",
  legend    = "bottom",
}

-- Thickness choices. 1 = "Auto", which is the panel's own derived size (the
-- widest input row for a column; the published band's own request, or a
-- readable two-line band, for a band). The rest are fixed pixel steps -- a
-- menu cannot offer a slider, and these span "just the numbers" to "a wide
-- reference panel".
-- Thickness choices. 1 is "Default", the same contract every other list here
-- keeps -- and for an input column Default now means the FIXED width
-- (FIXED_INPUT_COLUMN_PX), not size-to-content. See the argument there: a
-- width that follows its content moves the game rect while you are playing.
--
-- Auto is still reachable, at the END of the list rather than at the front.
-- That ordering is deliberate: appending kept indices 2..8 meaning exactly the
-- pixel values they already meant, so a training_settings.json written before
-- this change still selects the same width it selected then. Putting Auto at
-- index 1 and shifting everything would have silently re-armed every saved
-- choice as the next size up.
MarginLayout.THICK_DEFAULT = 1
MarginLayout.THICK_AUTO    = 9
-- Indices 1 and 9 carry no pixel value of their own -- they are resolved from
-- the panel and its content. They are 0 here only so the array is dense.
MarginLayout.THICK_PX      = { 0, 60, 90, 120, 160, 200, 240, 300, 0 }
MarginLayout.THICK_COUNT   = #MarginLayout.THICK_PX

-- A band with nothing published yet still needs a height, or the legend would
-- have nowhere to appear the first time a script publishes into it.
MarginLayout.DEFAULT_BAND_PX = 52

MarginLayout.SHRINK_DEFAULT = 1   -- allowed
MarginLayout.SHRINK_ALLOW   = 2
MarginLayout.SHRINK_NEVER   = 3
MarginLayout.SHRINK_COUNT   = 3

-- The settings the training menu exposes and the config key each reads. Here
-- rather than in the menu tree so the menu cannot drift from the module that
-- knows what a choice means.
MarginLayout.MENU_ITEMS = {
  { kind = "place",  panel = "inputs_p1", option = "margin_inputs_p1" },
  { kind = "place",  panel = "inputs_p2", option = "margin_inputs_p2" },
  { kind = "place",  panel = "legend",    option = "margin_legend" },
  { kind = "thick",  region = "left",     option = "margin_thick_left" },
  { kind = "thick",  region = "right",    option = "margin_thick_right" },
  { kind = "thick",  region = "top",      option = "margin_thick_top" },
  { kind = "thick",  region = "bottom",   option = "margin_thick_bottom" },
  { kind = "shrink",                      option = "margin_shrink_game" },
}

local REGIONS = { "top", "bottom", "left", "right" }

local function choice_of(options, key, count, dflt)
  if type(options) ~= "table" then return dflt end
  local v = options[key]
  -- Anything not a legal choice comes back as the default, so a stale or
  -- hand-edited training_settings.json cannot arm a layout the menu could
  -- not produce.
  if type(v) == "number" and v == math.floor(v) and v >= 1 and v <= count then
    return v
  end
  return dflt
end

--[[
  resolve(options, [band_wants], [viewer_mode]) -> plan

  The pure config -> layout mapping. No emulator, no drawing, no globals; the
  sweep in the spec is only possible because of that.

  `band_wants` is optional: { top = px, bottom = px, ... }, what a publisher
  says its content needs (chips_height_for()). Used only where the thickness
  choice is Auto.

  `viewer_mode` is likewise only consulted at Auto: a mode that draws no hold
  counts needs a narrower column, and Auto's whole job is to be the width the
  content needs. It is NOT read from `options` -- the viewer's own settings are
  owned by the shell's viewer panel and read back through margin.layout(), and
  putting a second copy in the training settings would be two writers for one
  fact. A fixed thickness ignores the mode entirely, which is the point of
  picking one.

  returns:
    {
      content = { left = panel|nil, right = ..., top = ..., bottom = ... },
      want    = { left = px, ... },
      allow_shrink = bool,
      ok      = bool,
      errors  = { {region =, message =}, ... },
      conflicts = { [region] = {panel, panel, ...} },
    }

  AN UNSATISFIABLE CONFIG FAILS LOUDLY. Two panels assigned to the same side
  is the case that would otherwise draw one on top of the other: it is
  reported here, `ok` is false, the region's content is set to nil and an
  `errors` entry names both panels. The renderer draws that message IN the
  region, in red. It never resolves the tie by picking one, because a HUD that
  silently shows P2's inputs where P1's were configured is the single failure
  an input display must not have.
]]
function MarginLayout.resolve(options, band_wants, viewer_mode)
  band_wants = band_wants or {}

  local placed = {}      -- region -> array of panels wanting it
  for _, r in ipairs(REGIONS) do placed[r] = {} end

  for _, item in ipairs(MarginLayout.MENU_ITEMS) do
    if item.kind == "place" then
      local c = choice_of(options, item.option, MarginLayout.PLACE_COUNT,
                          MarginLayout.PLACE_DEFAULT)
      local where = MarginLayout.PLACE_CHOICES[c]
      if where == "default" then where = MarginLayout.DEFAULT_PLACEMENT[item.panel] end
      if where and where ~= "off" and placed[where] then
        local list = placed[where]
        list[#list + 1] = item.panel
      end
    end
  end

  local shrink_choice = choice_of(options, "margin_shrink_game",
                                  MarginLayout.SHRINK_COUNT, MarginLayout.SHRINK_DEFAULT)

  local out = {
    content = {}, want = {}, fill = {}, errors = {}, conflicts = {},
    allow_shrink = (shrink_choice ~= MarginLayout.SHRINK_NEVER),
    ok = true,
  }

  for _, r in ipairs(REGIONS) do
    local list = placed[r]
    if #list > 1 then
      out.ok = false
      out.conflicts[r] = list
      out.content[r] = nil
      out.errors[#out.errors + 1] = {
        region = r,
        message = "config conflict: " .. table.concat(list, " and ")
                  .. " are both set to " .. r,
      }
      -- The region still reserves space, so the message has somewhere to be
      -- drawn. Reserving nothing would make a broken config indistinguishable
      -- from a working one with the panel switched off.
      out.want[r] = MarginLayout.DEFAULT_BAND_PX
      -- A region holding an error message is sized to hold the message, not to
      -- swallow the window. A broken config must look broken, not spacious.
      out.fill[r] = false
    elseif #list == 1 then
      out.content[r] = list[1]
      local tc = choice_of(options, "margin_thick_" .. r,
                           MarginLayout.THICK_COUNT, MarginLayout.THICK_DEFAULT)
      local is_input = (list[1] == "inputs_p1" or list[1] == "inputs_p2")
      if tc == MarginLayout.THICK_DEFAULT then
        -- An input column gets the FIXED width -- constant across viewer modes
        -- and across whatever the player happens to be pressing, so the game
        -- rect does not move. A band has no fixed size worth designing: its
        -- content is published and varies by publisher, so Default and Auto
        -- mean the same thing for it.
        out.want[r] = is_input and MarginLayout.FIXED_INPUT_COLUMN_PX
                      or max(num(band_wants[r], 0), MarginLayout.DEFAULT_BAND_PX)
        -- WHICH SIDES MAY ABSORB THE LEFTOVER -- compute()'s `fill`. The test
        -- is "was this number the USER'S?", not "which region is it":
        --
        --   a fixed step (60..300) is an instruction and is honoured exactly
        --   Auto was always derived from content, on every region
        --   Default is derived FOR A BAND (the comment above says Default and
        --     Auto mean the same thing there) and CHOSEN for an input column
        --     (FIXED_INPUT_COLUMN_PX, picked so the game rect does not move
        --     while you play)
        --
        -- so a Default band fills and a Default column does not, and neither
        -- of those is a special case -- they are the same rule reading two
        -- different origins for the number.
        out.fill[r] = not is_input
      elseif tc == MarginLayout.THICK_AUTO then
        out.want[r] = is_input and MarginLayout.default_input_margin_px(viewer_mode)
                      or max(num(band_wants[r], 0), MarginLayout.DEFAULT_BAND_PX)
        out.fill[r] = true
      else
        out.want[r] = MarginLayout.THICK_PX[tc]
        out.fill[r] = false
      end
    else
      out.content[r] = nil
      out.want[r] = 0
      out.fill[r] = false
    end
  end

  return out
end

--[[
  plan(opts) -> { config = <resolve()>, layout = <compute()> }

  One entry point, so the shell and a spec go through the same two steps in
  the same order. opts carries avail_w/avail_h/aspect plus `options`,
  `band_wants` and `viewer_mode`.

  `game_w`/`game_h` -- the committed size, zoom included -- pass straight
  through to compute(). They are the caller's to supply because the zoom is the
  SHELL's fact (nWindowSize, resolved by GameScale.fit), not a training
  setting; resolve() has no business inventing one.
]]
function MarginLayout.plan(opts)
  opts = opts or {}
  local cfg = MarginLayout.resolve(opts.options, opts.band_wants, opts.viewer_mode)
  local layout = MarginLayout.compute{
    avail_w = opts.avail_w, avail_h = opts.avail_h, aspect = opts.aspect,
    want = cfg.want, min = opts.min,
    min_game_w = opts.min_game_w, min_game_h = opts.min_game_h,
    allow_shrink = cfg.allow_shrink,
    fill = cfg.fill,
    game_w = opts.game_w, game_h = opts.game_h,
  }
  return { config = cfg, layout = layout }
end

-- Sub-pixel slack for the overlap test. A margin and the game are MEANT to
-- share an edge -- the band starts exactly where the game ends -- and in
-- floating point "exactly" is not exact: the config sweep found a bottom band
-- whose top edge sat 5.7e-14 px inside the game, purely because
-- `avail_h - granted` and `game.y + game.h` reach the same number by different
-- routes. That is not an overlap, it is arithmetic.
--
-- A MILLIONTH OF A PIXEL, deliberately: large enough to absorb any rounding
-- this arithmetic can produce, and seven orders of magnitude smaller than the
-- smallest defect worth catching. The spec perturbs the layout by 10px and
-- still fails, which is the check that this tolerance did not quietly turn the
-- assertion off.
MarginLayout.EPS = 1e-6

-- Do two rects overlap by more than EPS? Touching edges do not count. Exposed
-- because the spec asserts with it and the shell can assert with the SAME
-- predicate rather than a second one that rounds differently.
function MarginLayout.overlaps(a, b)
  local e = MarginLayout.EPS
  return a.x + e < b.x + b.w and b.x + e < a.x + a.w
     and a.y + e < b.y + b.h and b.y + e < a.y + a.h
end

--[[
  input_rows(opts) -> { rows = {...}, capacity = n, too_narrow = bool,
                        widest_px = n, used_h = n }

  Lays out input-history entries down a side column. One row per entry, newest
  first (the caller passes them in draw order).

  opts:
    region_w, region_h  REQUIRED, from a region returned by compute().
    entries             array of { direction = 1..9, buttons = {6 booleans},
                                   hold = frames } -- the shape
                        input_history_data.h's InputHistoryEntry carries.
    align               "left" (default) or "right". A right column is mirrored
                        so the count sits against the game and the icons run
                        outward, which reads as a pair rather than two copies.
    metrics             optional METRICS override (the shell passes the values
                        it actually measured at runtime).
    mode                viewer mode index (MarginLayout.VIEWER_*). Decides
                        whether a row carries a count at all -- and therefore
                        whether the count's slot is reserved, which changes how
                        many buttons fit inline. Illegal values are `full`.
    max_rows            optional cap on rows emitted, the viewer's `shown`
                        setting. The column is ALSO bounded by its height; this
                        is a cap BELOW that, for someone who wants the last
                        eight inputs and not a full tall column of them. nil or
                        <= 0 means "as many as fit".

  Callers filter idle entries themselves via `visible_entries` -- this function
  lays out what it is handed. Two steps rather than one because the caller has
  the whole ring and this only ever sees what fits.

  Each row is { y=, h=, items = { {kind, x, w, ...}, ... } } where every item
  carries the width it will actually OCCUPY, not the width of its slot. That
  distinction is the whole point: the count's slot is `count_reserve_px` and
  its occupied width is `#text * digit_advance_px`, and those two numbers come
  from different places, so a spec comparing them can fail.
]]
function MarginLayout.input_rows(opts)
  opts = opts or {}
  local m = opts.metrics or M
  local region_w = num(opts.region_w, 0)
  local region_h = num(opts.region_h, 0)
  local entries = opts.entries or {}
  local mirror = (opts.align == "right")
  local vmode  = MarginLayout.viewer_mode(opts.mode)
  local max_rows = num(opts.max_rows, 0)

  local dir_px  = num(m.dir_px, M.dir_px)
  local btn_px  = num(m.btn_px, M.btn_px)
  local gap     = num(m.icon_gap_px, M.icon_gap_px)
  local row_gap = num(m.row_gap_px, M.row_gap_px)
  local reserve = num(m.count_reserve_px, M.count_reserve_px)
  local digit_w = num(m.digit_advance_px, M.digit_advance_px)
  local minus_w = num(m.minus_advance_px, M.minus_advance_px)
  local line_h  = num(m.text_line_h_px, M.text_line_h_px)

  -- THE GRID. Every x below comes from here, so no row's field position can
  -- depend on that row's contents.
  local C = MarginLayout.columns(region_w, opts.mode, m)

  local out = { rows = {}, capacity = 0, too_narrow = false, widest_px = 0, used_h = 0,
                mode = vmode.key, columns = C }
  -- The narrowest useful column: the direction icon and (when the mode draws
  -- one) the count, with their padding and field gap. Below this the column
  -- cannot say anything true, so it says nothing at all rather than a clipped
  -- half-row.
  if not C.ok or region_h <= 0 then
    out.too_narrow = true
    return out
  end

  -- How many buttons fit in the button FIELD -- the same number on the first
  -- line and on a continuation line, because both are laid out in that field.
  -- (It used to differ: continuation lines got the whole column width, which
  -- put them in a different column from the buttons they continue.)
  local function n_fit(budget)
    if budget + 1e-9 < btn_px then return 0 end
    return math.floor((budget + gap) / (btn_px + gap))
  end
  local inline_cap = n_fit(C.btn_w)
  local wrap_cap   = inline_cap

  local first_line_h = max(dir_px, line_h)

  -- The count string, capped at three digits so the reserve is a bounded
  -- promise rather than a hope. "-" is what "longer than we will print" looks
  -- like -- the convention the old Lua input overlay used, carried over
  -- because it is already what a reader of this HUD expects. margin_panels.cpp
  -- prints the same "-" for the same case.
  local function count_text(hold)
    if type(hold) ~= "number" or hold < 0 then return "-" end
    if hold > 999 then return "-" end
    return string.format("%d", math.floor(hold))
  end
  local function text_w(s)
    if s == "-" then return minus_w end
    return #s * digit_w
  end

  local y = 0
  for i = 1, #entries do
    -- The viewer's `shown` cap, checked BEFORE the row is measured so the cap
    -- and the height limit cannot disagree about what "the last row" was.
    if max_rows > 0 and #out.rows >= max_rows then break end
    local e = entries[i] or {}
    local pressed = {}
    local btns = e.buttons or {}
    for b = 1, 6 do
      if btns[b] then pressed[#pressed + 1] = b end
    end

    -- Height first, so a row that does not fit is not half-emitted.
    local n_wrapped = max(0, #pressed - inline_cap)
    local wrap_lines = 0
    if n_wrapped > 0 then
      if wrap_cap <= 0 then
        -- Cannot wrap either: the buttons that do not fit are dropped, and
        -- the row says so rather than drawing outside the region.
        n_wrapped = 0
      else
        wrap_lines = math.ceil(n_wrapped / wrap_cap)
      end
    end
    local row_h = first_line_h + wrap_lines * (btn_px + row_gap)
    if y + row_h > region_h + 1e-9 then break end

    local items = {}
    items[#items + 1] = { kind = "dir", direction = e.direction or 5,
                          x = C.dir_x, w = dir_px, h = dir_px, line = 0 }

    local x = C.btn_x
    local shown_inline = min2(#pressed, inline_cap)
    for k = 1, shown_inline do
      items[#items + 1] = { kind = "btn", button = pressed[k],
                            x = x, w = btn_px, h = btn_px, line = 0 }
      x = x + btn_px + gap
    end

    -- The count is right-aligned inside its reserved slot at the region's
    -- right edge. Its slot is what the layout PROMISED it; `w` is what the
    -- glyphs actually take. A mode that does not show counts emits no item at
    -- all rather than a zero-width one -- an item nothing draws is an item a
    -- later overlap check still has to reason about.
    if vmode.counts then
      local txt = count_text(e.hold)
      local tw = text_w(txt)
      local slot_x = C.count_x
      items[#items + 1] = { kind = "count", text = txt,
                            x = slot_x + (C.count_w - tw), w = tw,
                            h = line_h, slot_x = slot_x, slot_w = C.count_w, line = 0 }
    end

    -- Continuation lines for the buttons that did not fit inline.
    local dropped = 0
    if wrap_lines > 0 then
      local k = shown_inline + 1
      for ln = 1, wrap_lines do
        -- Under the button field, not under the direction icon: a
        -- continuation line is more buttons and belongs in the buttons column.
        local cx = C.btn_x
        for _ = 1, wrap_cap do
          if k > #pressed then break end
          items[#items + 1] = { kind = "btn", button = pressed[k],
                                x = cx, w = btn_px, h = btn_px, line = ln }
          cx = cx + btn_px + gap
          k = k + 1
        end
      end
    else
      dropped = #pressed - shown_inline
    end

    -- Mirror for a right-hand column. A reflection of an interval is
    -- [w - (x + width), w - x], applied to every item -- so if the unmirrored
    -- row does not overlap, neither does this one, and a spec that asserts
    -- both is asserting the reflection is a reflection.
    if mirror then
      for _, it in ipairs(items) do
        it.x = region_w - (it.x + it.w)
        if it.slot_x then it.slot_x = region_w - (it.slot_x + it.slot_w) end
      end
    end

    local widest = 0
    for _, it in ipairs(items) do
      if it.x + it.w > widest then widest = it.x + it.w end
    end
    if widest > out.widest_px then out.widest_px = widest end

    out.rows[#out.rows + 1] = {
      y = y, h = row_h, items = items, dropped = dropped,
      wrap_lines = wrap_lines, index = i,
    }
    y = y + row_h + row_gap
  end

  out.capacity = #out.rows
  out.used_h = max(0, y - row_gap)
  return out
end

--[[
  chips(opts) -> { lines = {{ {text=,x=,w=}, ... }, ...}, height = n,
                   overflow = n }

  The other half: a top/bottom band holds a wrapping row of labelled chips --
  what the phase legend is. Same discipline as input_rows, one dimension
  simpler.

  opts:
    band_w      REQUIRED. Usually a full-width band from compute().
    band_h      REQUIRED. Rows past it are counted in `overflow`, not drawn.
    items       array of { text = string } (extra fields are carried through).
    metrics     optional METRICS override.
    pad_x       inner padding per chip (default 6 each side).
    gap_x/gap_y spacing between chips / lines (default 6 / 3).

  A chip's width is measured, not assumed: `#text` glyph advances plus padding.
  For the digits-and-latin labels the legend uses, M+ 1p is tabular in the
  digits and close to uniform elsewhere, so `avg_advance_px` is a deliberate
  over-estimate -- a chip reserved slightly too WIDE wraps a line early, which
  is visible and harmless; one reserved too narrow overlaps its neighbour,
  which is the defect this module exists to prevent.
]]
function MarginLayout.chips(opts)
  opts = opts or {}
  local m = opts.metrics or M
  local band_w = num(opts.band_w, 0)
  local band_h = num(opts.band_h, 0)
  local items  = opts.items or {}
  local pad_x  = num(opts.pad_x, 6)
  local gap_x  = num(opts.gap_x, 6)
  local gap_y  = num(opts.gap_y, 3)
  local line_h = num(m.text_line_h_px, M.text_line_h_px)
  -- Widest advance among the characters a chip label uses. Digits are the
  -- widest thing M+ 1p puts in these labels at 8.0px; using the digit advance
  -- for every character is the over-estimate described above.
  local adv = num(m.digit_advance_px, M.digit_advance_px)

  local chip_h = line_h + 4
  local out = { lines = {}, height = 0, overflow = 0 }
  if band_w <= 0 or band_h <= 0 then
    out.overflow = #items
    return out
  end

  local line, x, y = {}, 0, 0
  local function flush()
    if #line > 0 then out.lines[#out.lines + 1] = line end
    line, x = {}, 0
  end

  for i = 1, #items do
    local it = items[i] or {}
    local text = tostring(it.text or "")
    local w = #text * adv + pad_x * 2
    if w > band_w then w = band_w end          -- a single chip wider than the band
    if #line > 0 and x + gap_x + w > band_w + 1e-9 then
      flush()
      y = y + chip_h + gap_y
    end
    if y + chip_h > band_h + 1e-9 then
      out.overflow = #items - i + 1
      break
    end
    if #line > 0 then x = x + gap_x end
    line[#line + 1] = { text = text, x = x, y = y, w = w, h = chip_h,
                        kind = it.kind, index = i }
    x = x + w
  end
  flush()

  local nlines = #out.lines
  out.height = nlines > 0 and (nlines * chip_h + (nlines - 1) * gap_y) or 0
  return out
end

-- The band height a set of chips needs in order to show all of them at this
-- width. What a publisher asks `want.bottom` for, instead of a literal.
function MarginLayout.chips_height_for(band_w, items, metrics)
  local probe = MarginLayout.chips{
    band_w = band_w, band_h = math.huge, items = items, metrics = metrics,
  }
  return probe.height
end

--[[
  ---------------------------------------------------------------- the tape --

  A BAND CAN CARRY A TIMELINE, and this is the geometry that lets it.

  WHY IT IS HERE AND NOT IN phase-strip.lua. The strip draws itself on the game
  through gui.hires*; the band is drawn by the shell in ImGui. Those are two
  renderers, and this module is already the place where a layout rule lives so
  that the C++ mirror has something specced to be compared against
  (margin_panels.cpp, DrawTape). phase-strip.lua remains the owner of what the
  tape MEANS -- the palette, the labels, which cells exist -- and it is the only
  writer of the publication.

  X IS IN TICKS. THERE IS NO `total` AND NO DIVISION BY A SPAN.

      x = centre + (tick - now) * PX_PER_TICK

  Three rounds of work in phase-strip.lua removed a normalised axis, because a
  denominator that changes makes every cell slide when the span changes: nothing
  in the game moves and the coordinate system does. That is the "phase strip
  jumps around a lot" defect, and re-introducing it at this seam would be the
  same bug wearing a different hat. So `from`/`to` arrive as signed TICK offsets
  from the playhead and the only arithmetic done to them is a multiply by a
  constant.

  PX_PER_TICK IS THE STRIP'S, RESTATED ONCE AND SAID SO. It cannot be required
  from phase-strip.lua -- that module requires scripts/ui/margin.lua, so the
  dependency would be a cycle -- and it is 5 in both places. The tape spec
  asserts the two agree, which is the cheapest form of "one number, checked"
  available across a cycle.

  WHOLE PIXELS, for the reason the strip gives at PX_PER_TICK and which gets
  STRONGER on a scrolling surface: a fractional cell rounds differently at
  different offsets, so the cells shimmer as they slide. A still photograph
  cannot show that and motion makes it obvious, so it is pinned here rather than
  discovered.

  THE ROW HEIGHT IS THE BAND'S DECISION, NOT THE DATA'S. `row_h` is a constant,
  and MARGIN_TAPE_ROWS rows are reserved whether or not they are used. The
  strip's own `row_height(H)` scales with the surface it is drawn over, which is
  right when the surface is the game view and wrong here: a band that grew when
  a third lane appeared would move the game image mid-round. This is also the
  answer to "why is it so huge" -- over the game the strip sized itself against
  the whole play area, and in a band it gets exactly `tape_px()` and no more.
]]
MarginLayout.TAPE = {
  -- Mirrors PhaseStrip.PX_PER_TICK. See above for why it is restated.
  px_per_tick = 5,
  -- Mirrors PhaseStrip.MAX_ROWS: the MEASURED maximum concurrency (a defender's
  -- reaction / pushback / blockstun), reserved always so the height is constant.
  rows       = 3,
  lanes      = 2,
  row_h      = 10,   -- one lane's bar. 5px wide per tick against 10px tall
                     -- reads as a bar; below ~8 a phase has a colour and no
                     -- shape, which is the floor row_height() also found.
  row_gap    = 2,
  block_gap  = 6,    -- between P1's block and P2's
  pad_y      = 4,    -- above the first block and below the last
  -- The "P1"/"P2" column, left of the track. Costs WIDTH, which a full-width
  -- band has to spare, rather than height, which comes out of the game's.
  gutter_px  = 30,
  -- One player's BODY ribbon -- crouching / guarding, per tick. See
  -- MarginLayout.body_row_y for where it goes and why that costs nothing.
  body_h     = 3,
}

--[[
  ------------------------------------------------------ the body ribbons ----

  A ROW PER PLAYER THAT COSTS THE BAND NOTHING, because it is drawn in room
  `tape_px()` already reserves and nothing paints.

  WHY THAT CONSTRAINT IS THE DESIGN. `[MEASURED 2026-08-07, offline]` the
  bottom band at the rig's 1041px asks `band_height_for` for 129px (47px of
  chips + 82px of tape) and, with `margin_shrink_game` set to Never, cannot be
  granted it -- margin_panels.cpp computes the vertical budget from "the
  letterbox the aspect-fit was already wasting" (:140-150), marks the band
  `clamped` (:162), prints `narrowed` (:1263), and gives the chips
  `r.h - TapePx()` (:1088-1092), which comes to one chip line. So the band is
  ALREADY dropping chips, and a design that added a tape ROW would cost
  `row_h + row_gap` per row PER PLAYER -- 24px -- straight out of a budget that
  is already short. A row is not affordable. Three pixels of padding are free.

  WHERE THE FREE PIXELS ARE. `tape_px()` is 82: 4px pad, a 34px block, a 6px
  gap, a 34px block, 4px pad. Two of those five are unpainted, and the third is
  spoken for:

      y  0.. 4   pad     -- the SCRUB ribbon lives here (3px, TAPE_SCRUB_H)
      y  4..38   P1 block
      y 38..44   block_gap   <- free
      y 44..78   P2 block
      y 78..82   pad         <- free

  MINUS ONE PIXEL AT EACH BLOCK EDGE, which is not padding-pedantry: an `event`
  cell is deliberately drawn a pixel PROUD of its block on both sides
  (tape_cell_rect: `y1, y2 = by - 1, by + block + 1`), so a lane-1 event
  already reaches y 43 and a lane-0 event already reaches y 39. The usable runs
  are therefore y 39..43 and y 79..82, and a 3px ribbon fits in both with the
  block-edge pixel left clear.

  ONE RULE, STATED ONCE: a player's body ribbon sits directly BENEATH that
  player's own block. P1's lands in the gap between the blocks, P2's in the
  bottom pad. That is not two rules -- it is the same rule producing two
  positions, which is why the ribbon can be read without a caption telling you
  whose it is.

  IT DOES NOT CHANGE `tape_px()`, AND THE SPEC ASSERTS THAT rather than this
  comment claiming it. If a future change makes the ribbon need real height,
  `tape_px()` moves, `band_height_for` moves, the band asks for more, and the
  game gets smaller -- so the invariant is the feature, not a detail.
]]

-- The ribbon for one player's block, relative to the top of the TAPE area --
-- the same origin tape_block_y() uses. Returns { y1, y2 }.
--
-- Deliberately NOT clamped to the tape: an out-of-range lane returns the
-- position that lane WOULD have, so a caller passing 7 gets an obviously wrong
-- rectangle instead of a plausible one silently stacked on lane 1's.
function MarginLayout.body_row_y(lane, t)
  t = t or MarginLayout.TAPE
  if lane < 0 then lane = 0 end
  local block = MarginLayout.tape_block_px(t)
  -- One pixel clear of the block's bottom edge, which is where an `event` cell
  -- is allowed to reach. See the note above.
  local y1 = MarginLayout.tape_block_y(lane, t) + block + 1
  return { y1 = y1, y2 = y1 + t.body_h }
end

-- True when every player's ribbon fits inside tape_px() without touching a
-- block, an event's one-pixel bleed, or the scrub ribbon.
--
-- THIS IS A CHECK THAT CAN FAIL, and it is here rather than only in the spec so
-- that a change to row_h, rows, pad_y or block_gap is caught by whoever changes
-- it. Raising `rows` to 4, for instance, makes the last ribbon run past the
-- tape and this returns false -- which is the honest answer, because at that
-- point the ribbon DOES cost height and the design decision has to be retaken.
function MarginLayout.body_rows_fit(t, scrub_h)
  t = t or MarginLayout.TAPE
  scrub_h = scrub_h or 3
  local total = MarginLayout.tape_px(t)
  local block = MarginLayout.tape_block_px(t)
  for lane = 0, t.lanes - 1 do
    local r = MarginLayout.body_row_y(lane, t)
    if r.y2 > total then return false end
    -- Clear of the scrub ribbon at the very top.
    if r.y1 < scrub_h then return false end
    -- Clear of every block, and of the pixel an event is allowed to bleed into
    -- on either side of one.
    for other = 0, t.lanes - 1 do
      local by = MarginLayout.tape_block_y(other, t)
      if r.y1 < by + block + 1 and r.y2 > by - 1 then return false end
    end
  end
  return true
end

-- One player's block: MARGIN_TAPE_ROWS rows and the gaps between them.
function MarginLayout.tape_block_px(t)
  t = t or MarginLayout.TAPE
  return t.rows * t.row_h + (t.rows - 1) * t.row_gap
end

-- The whole tape's height. CONSTANT: it does not depend on how many cells were
-- published, which is the property that keeps the game rect still.
function MarginLayout.tape_px(t)
  t = t or MarginLayout.TAPE
  local block = MarginLayout.tape_block_px(t)
  return t.pad_y * 2 + t.lanes * block + (t.lanes - 1) * t.block_gap
end

-- The band height a legend of `chips` plus a tape needs, at this width. What
-- scripts/ui/margin.lua asks `want.bottom` for. `with_tape` false gives back
-- exactly the pre-tape answer, so a band with no tape published does not grow.
function MarginLayout.band_height_for(band_w, chips, with_tape, metrics)
  local h = MarginLayout.chips_height_for(band_w, chips, metrics)
  if with_tape then h = h + MarginLayout.tape_px() end
  return h
end

--[[
  band_overflow(band_w, band_h, chips, with_tape, [metrics])
      -> { asked, granted, shortfall, chip_lines, chips_shown, chips_dropped }

  HOW MUCH OF THE BAND'S CONTENT DID NOT FIT -- as a NUMBER, computed from the
  height the shell actually granted.

  WHY THIS EXISTS, and it is the same failure `selftest_check.py` exists to
  close. The shell already knows both answers and publishes NEITHER: a clamped
  band prints the word `narrowed` (margin_panels.cpp:1263) and a band whose
  chips ran out of room prints `+N` (:1124-1134), and both are `AddText` and
  nothing else. `MarginGeometry` carries no `clamped` field and no chip-overflow
  field, and `margin.readback` reports what the STORE kept, never what the
  RENDERER failed to fit. So "9 of the 25 chips are missing, including the whole
  scrub key" was a fact discoverable only by photographing the band -- which is
  how it was in fact discovered, and which is why nothing regressed on it for as
  long as it did.

  Everything needed to compute it IS readable from Lua: `band_w`/`band_h` come
  from `margin.layout().regions.<r>`, and the chips are ours. So this reproduces
  DrawBand's own arithmetic -- `chipsH = r.h - TapePx()` (:1088-1092), then the
  same wrap -- and hands back the count. `Margin.band_fit()` is the live caller.

  IT MUST AGREE WITH THE RENDERER OR IT IS WORSE THAN NOTHING, which is the
  standing risk with any mirrored rule in this repo. It is computed through
  `MarginLayout.chips()` -- the same function the band's layout already goes
  through, not a second copy of the wrap -- so the only mirrored line is the
  subtraction of `tape_px()`, and the spec pins that against `band_height_for`.
]]
function MarginLayout.band_overflow(band_w, band_h, chips, with_tape, metrics)
  local asked = MarginLayout.band_height_for(band_w, chips, with_tape, metrics)
  local granted = num(band_h, 0)
  local tape = with_tape and MarginLayout.tape_px() or 0
  local room = granted - tape
  if room < 0 then room = 0 end
  local laid = MarginLayout.chips{
    band_w = band_w, band_h = room, items = chips, metrics = metrics,
  }
  local shown = 0
  for _, line in ipairs(laid.lines) do shown = shown + #line end
  return {
    asked         = asked,
    granted       = granted,
    -- 0 when the band got everything it asked for. Positive is the gap the
    -- shell draws `narrowed` for; it is never negative, because a band granted
    -- MORE than it asked for has no shortfall to report.
    shortfall     = (asked > granted) and (asked - granted) or 0,
    chip_lines    = #laid.lines,
    chips_shown   = shown,
    chips_dropped = laid.overflow,
  }
end

-- The track a tape's cells are placed in, inside a band of `band_w`.
-- `centre` is the PLAYHEAD, and it is a whole pixel: a half-pixel centre makes
-- the two halves round differently and the tape shimmers as it scrolls.
function MarginLayout.tape_track(band_w, t)
  t = t or MarginLayout.TAPE
  local x = t.gutter_px
  local w = num(band_w, 0) - x
  if w < 0 then w = 0 end
  return { x = x, w = w, centre = x + math.floor(w / 2) }
end

-- The top of one lane's block, relative to the top of the TAPE area (which
-- itself sits below the chips).
function MarginLayout.tape_block_y(lane, t)
  t = t or MarginLayout.TAPE
  if lane < 0 then lane = 0 end
  return t.pad_y + lane * (MarginLayout.tape_block_px(t) + t.block_gap)
end

--[[
  tape_cell_rect(cell, track, tape_y, [t]) -> { x1, y1, x2, y2 }

  ONE RULE FOR EVERY CELL, so a span and an event are placed by the same
  arithmetic and only their EXTENT differs. That is what keeps them
  distinguishable rather than merely differently coloured:

    span   a bar on its own row -- from..to wide, row_h tall
    full   the same bar across the whole block (the past, skipped ticks)
    event  ONE TICK wide and a pixel taller than the block, drawn over the
           spans. A tall thin mark cannot be read as a duration, which is
           exactly the confusion an event must not cause.

  A zero-width cell is widened to one pixel rather than dropped: a one-tick
  phase is a real thing and must not vanish because the arithmetic rounded.
]]
function MarginLayout.tape_cell_rect(cell, track, tape_y, t)
  t = t or MarginLayout.TAPE
  cell = cell or {}
  local px     = t.px_per_tick
  local from   = num(cell.from, 0)
  local to     = num(cell.to, from)
  local shape  = cell.shape or "span"
  local block  = MarginLayout.tape_block_px(t)
  local by     = num(tape_y, 0) + MarginLayout.tape_block_y(num(cell.lane, 0), t)

  local x1 = track.centre + from * px
  local x2 = (shape == "event") and (x1 + px) or (track.centre + to * px)
  local y1, y2
  if shape == "span" then
    local row = num(cell.row, 0)
    if row > t.rows - 1 then row = t.rows - 1 end
    y1 = by + row * (t.row_h + t.row_gap)
    y2 = y1 + t.row_h
  elseif shape == "event" then
    y1, y2 = by - 1, by + block + 1
  else
    y1, y2 = by, by + block
  end
  if x2 < x1 + 1 then x2 = x1 + 1 end
  return { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
end

--[[
  CROSS-LANGUAGE DRIFT, stated rather than assumed. compute() is mirrored in
  C++ (fbneo-rr/src/intf/video/win32/margin_panels.cpp, MarginLayoutCompute)
  because the shell has to place the regions at render time and cannot call
  into Lua there. Two implementations of one rule is exactly the shape that
  drifts, so the shell publishes the geometry it ACTUALLY used and
  `margin.layout()` reads it back; scripts/probes/engine/verify_margin_geometry.lua
  computes the same inputs through this module and asserts they agree.

  That probe has NOT been run -- see its header. Until it has, "the C++ agrees
  with this module" is [OPEN], not measured.
]]

return MarginLayout
