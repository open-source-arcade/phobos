--[[
  verify_margin_geometry -- does the SHELL's margin layout agree with the Lua
  module that specifies it? Two questions, one run:

    1. THE REGIONS   -- ComputeLayout vs MarginLayout.compute
    2. THE ROW GRID  -- DrawInputRow vs MarginLayout.columns

  WHAT THIS IS FOR. The layout rule lives in scripts/ui/margin-layout.lua,
  where 50-odd spec cases sweep it across the config space. The shell mirrors
  that rule in C++ (fbneo-rr/src/intf/video/win32/margin_panels.cpp) because it
  has to place things at render time and cannot call into Lua there. Two
  implementations of one rule is the shape that drifts, and every offline spec
  in the world checks only one of them.

  WHY THE SECOND QUESTION EXISTS, and it was paid for. Check 1 passed 6/6 while
  the ROW inside those regions was laid out `space-between`: the direction
  glyph pinned to one edge, the hold count pinned to the other, ~185px of black
  between them on every row. Region geometry was perfect throughout -- the bug
  was one level down, where nothing was looking. It took a photograph
  (~/Documents/screencaps4claude/2026-08-06_12-03.png) to find. Check 2 is that
  level.

  THE THING THAT MAKES CHECK 2 A CHECK RATHER THAN A TAUTOLOGY: every x it
  compares is the literal float handed to an ImGui draw call, captured AT the
  call site (margin_panels.cpp, `probe->` writes; the struct is MarginRowGrid
  in margin_publish.h). Nothing recomputes the grid for publication. Had the
  renderer computed it a second time to publish, the two copies would agree
  forever while the drawing did whatever it liked -- a check that cannot fail,
  which is the failure mode phobos/CLAUDE.md opens with.

  This side then PREDICTS what should have been drawn, from
  MarginLayout.columns() plus the mirror rule, and compares. The prediction and
  the drawing come from different languages and different code paths, which is
  the only reason the comparison can fail.

  BOTH SIDES, AND THE MIRRORING SPECIFICALLY. P2 is where the bug was, and a
  P1-only check would have passed on the broken build. This asserts:
    - every field's drawn position against columns(), on BOTH columns;
    - that P2's internal order is REVERSED (count, buttons, direction along x)
      while P1's is not;
    - that nothing drawn lands outside the gutter at either end.
  Non-vacuity requires having seen a mirrored AND an unmirrored column, so a
  run where only one was on screen cannot read as "both agree".

  ONE VIEWER MODE, and that is a real limit rather than an oversight.
  `margin.layout().viewer_mode` is READ-ONLY from Lua by design -- the Input
  Viewer panel is that setting's only writer (margin_publish.h: "One fact, one
  writer"), and adding a Lua setter to make this probe prettier would break the
  property the design is built on. So this checks the mode that is actually
  being drawn, names it in the output, and does not pretend to cover the other
  two. The offline sweep in scripts/tests/margin_layout_spec.lua exercises all
  three on the Lua side; what is NOT covered anywhere is the C++ renderer in
  `motion` or `timing`. To check one of those, set the mode in the Input Viewer
  tab (Alt+L, find it by name) and run this again -- the header line below
  reports which mode it saw.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_margin_geometry.lua \
      --log verify_margin_geometry.log \
      --marker VERIFY_MARGIN_GEOMETRY_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it. A --log carrying any other
  directory points the poller at a file nothing writes and reports a HANG on a
  run that succeeded.

  A PASS looks like:

    metrics: digit_advance   8.000 shell == 8.000 pinned
    metrics: text_line_h    18.000 shell == 18.000 pinned
    metrics: count_reserve  26.000 shell == 26.000 pinned
    non-vacuity: N >= 30 frames sampled with a valid published geometry
    geometry: 0 regions disagreeing by more than 0.5px
    overlap: 0 shown regions intersecting the game rect
    row grid: viewer mode 'full' (the only mode a probe can reach)
    row grid: N >= 30 frames with a drawn row published
    row grid: saw both a mirrored and an unmirrored column
    row grid: 0 drawn fields disagreeing with columns() by more than 0.5px
    row grid: 0 mirrored columns whose internal order was not reversed
    row grid: 0 fields drawn outside the column gutter
    VERIFY_MARGIN_GEOMETRY_DONE ok=true

  A WRONG result is recognisable as one:
    - "N drawn fields disagreeing" NAMES the field, the region, the drawn
      offset and the predicted one -- e.g.
      `right.count_x: drawn 12.0 vs columns() 18.0`. That is the C++ grid and
      MarginLayout.columns() having drifted. Fix the C++ to match the module,
      never the other way round: the module is the one with the specs.
    - a mirrored column whose order is NOT reversed means P2 is being drawn
      with P1's anchors, which is what the compact-group rewrite fixed.
    - "0 frames with a drawn row published" is a FAILURE, not a pass. It means
      no input column ever drew a row -- margins off, icons not loaded, or the
      viewer showing nothing -- and every comparison above would be vacuous.
    - a metrics mismatch means MarginLayout.METRICS is pinned to a font that is
      not being drawn with. Re-run `python3 tools/font_metrics.py --check`.

  `[MEASURED 2026-08-06]` SUMMARY: 13 passed, 0 failed -- 90 frames sampled,
  both a mirrored and an unmirrored column seen, 0 fields disagreeing. So the
  C++ row grid and MarginLayout.columns() agree on what is actually drawn,
  which is the claim that was [OPEN] until this run.

  `[MEASURED 2026-08-06]` AND IT CAN FAIL. Gate 5, done rather than asserted:
  GUTTER_PX was changed from 6 to 8 in margin_panels.cpp ALONE -- the C++
  moves, the Lua module does not -- and the probe went red naming both columns:

    FAIL row grid: 6 drawn fields disagreeing with columns() by more than 0.5px
      left.dir_x:    drawn   8.00 vs columns()   6.00 (mirrored=false)
      left.cell_x:   drawn  42.00 vs columns()  38.00 (mirrored=false)
      left.cell_w:   drawn  68.00 vs columns()  70.00 (mirrored=false)
      left.count_x:  drawn 136.00 vs columns() 132.00 (mirrored=false)
      right.dir_x:   drawn 118.00 vs columns() 120.00 (mirrored=true)
      right.cell_x:  drawn  42.00 vs columns()  44.00 (mirrored=true)

  Note the mirrored column moves the OTHER WAY (-2 where the unmirrored moved
  +2), which is what a reflected gutter must do -- so the mirror path is
  genuinely being checked and not merely visited.

  `[MEASURED 2026-08-06]` THE EMULATION SOMETIMES HALTS MID-RUN, AND THIS IS
  NOT A FLAKE. An earlier version of this header called it one and told you to
  retry. That was wrong, and a recorded "just retry it" is worse than nothing
  because it trains the next reader to retry straight through a real defect.
  Here is what it actually is, bisected:

    - THE PROBE STALLS INSIDE `emu.frameadvance()`. Caught with a per-frame
      trace: the log's last line was `# frame 16/90 sampled, advancing` and
      nothing followed. Everything this probe measures happens before that
      line, so the sampling completed and the emulator never came back.
    - THE SHELL LOOKS ALIVE, WHICH IS THE TRAP. The timeout evidence shows five
      live windows and a screenshot of a normal match with both margins drawing
      their rows -- because the ImGui shell keeps presenting the last frame it
      rendered. Two stalls produced pixel-identical screenshots (same poses,
      same hold counts). Emulation has stopped; presentation has not.
    - IT IS NOT ACCUMULATION AND NOT A FRAME-COUNT THRESHOLD. Timings are flat
      (5/10/20/30/40/60 frames all finish in 3-4 seconds of wall clock, not a
      growing curve), and it is not monotonic in the frame count -- a 45-frame
      run stalled while a 60-frame run passed. So there is no knee to find and
      nothing is getting slower.
    - BOTH TRACED STALLS WERE EARLY, AND THAT IS THE OPEN LEAD. Frame 16 of a
      90-frame run, and frame 17 of a 40-frame run. Two points is not a
      distribution, but it is not what a uniform per-frame hazard looks like
      either -- that would scatter stalls across the run. Something around the
      fifteen-to-twenty frame mark is the place to look. It is NOT deterministic
      there: runs of 20, 30, 40, 60 and 90 frames have all completed repeatedly,
      passing straight through that window.
    - RATE, here: one stall in eleven runs at 90 frames, and one in two at 40.
      On another machine, three consecutive stalls at 90. Rig-dependent, and
      the sample is too small to rank frame counts against each other -- do NOT
      read the shorter default below as a fix for this.

  IT IS BELOW THIS PROBE. A control run of the COMMITTED probe against the
  COMMITTED build stalled identically, which is what exonerated the change
  being tested at the time. Nothing in the comparison code is implicated: the
  stall is in the emulator's frame advance. `[OPEN]` the cause has been
  characterised, not found, and it is outside this file.

  HOW TO TELL A STALL FROM A RESULT, in one look at the log:

    - the last line is `# frame N/M sampled, advancing`, no SUMMARY
        -> the emulation halted. Re-run it. Nothing is wrong with the check.
    - `# ok` / `# FAIL` lines and a SUMMARY
        -> the run finished and its verdict is REAL, whichever way it went.
    - nothing after `# preconditions ok`
        -> it never entered the loop. Check `lemalta status` is empty: firing
           this back-to-back with a previous run stalls reliably, because the
           last instance is still shutting down (phobos/CLAUDE.md gate 4), and
           that one is not this defect.
]]

local Dev = require('scripts.dev.harness')
local MarginLayout = require('scripts.ui.margin-layout')

local TOL_PX = 0.5          -- half a pixel; the two sides use float vs double
local MIN_SAMPLES = 30

--[[
  DO NOT USE MarginLayout.overlaps() ON SHELL NUMBERS. `[MEASURED 2026-08-06]`
  this probe failed 1/6 on a 1041px window for that reason, and the failure was
  entirely spurious:

    right overlaps the game: region 757.07,0.00 283.93x276.00
                             vs game 283.93,0.00 473.14x276.00

  283.93 + 473.14 == 757.07: the region begins exactly where the game ends,
  which is the design. The module's EPS is 1e-6, chosen for DOUBLE arithmetic
  where the two routes to a shared edge differ by ~1e-13. But MarginGeometry
  publishes FLOAT, and one float32 ulp near 757 is ~9e-5 -- ninety times the
  tolerance. So a shared edge read as an intrusion.

  The fix is the tolerance this file already reasons in: the same half pixel
  TOL_PX uses, and for the same stated reason ("the two sides use float vs
  double"). A real one-pixel intrusion still fails, because 1.0 > 0.5.

  Measured by DEPTH rather than by a boolean, so the message can say how far in
  it actually is -- "overlaps" and "overlaps by 0.4px" are different findings
  and only one of them is a bug.
]]
local function overlap_depth(a, b)
  local ox = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x)
  local oy = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y)
  if ox <= 0 or oy <= 0 then return 0 end
  return math.min(ox, oy)
end

local run = Dev.begin{
  log = 'verify_margin_geometry.log',
  marker = 'VERIFY_MARGIN_GEOMETRY_DONE',
}

local samples, disagreements, overlaps = 0, {}, {}
local metric_notes = {}

-- Check 2's tallies.
local row_samples = 0
local row_bad, order_bad, gutter_bad = {}, {}, {}
local saw_mirrored, saw_unmirrored = false, false
local row_error = nil
local observed_mode = nil

local REGIONS = { 'top', 'bottom', 'left', 'right' }

-- Cap each list so a systematic disagreement reports a readable sample rather
-- than the same line 240 times.
--
-- LAZY, and that is not micro-optimisation. A systematically broken grid
-- disagrees on every field of every region on every frame, so an eager
-- `push(list, string.format(...))` builds ~10 strings x 4 regions x 240 frames
-- and throws all but six away. On a loaded rig that was enough extra work to
-- push a 240-frame run past its timeout -- so the probe reported a HANG on
-- exactly the runs where it had the most to say, which is the worst possible
-- moment to stop producing output.
local MAX_REPORTED = 6
local function full(list) return #list >= MAX_REPORTED end
local function push(list, fmt, ...)
  if full(list) then return end
  list[#list + 1] = string.format(fmt, ...)
end

--[[
  compare_rows(g) -- check 2.

  `g.rows[region]` is what the renderer ACTUALLY drew, captured at its ImGui
  draw calls. This predicts the same positions from MarginLayout.columns() and
  the mirror rule, and compares.

  The prediction uses the SHELL's measured font metrics rather than the pinned
  ones, so a font difference surfaces as a metrics failure (checked separately,
  above) instead of as a spurious grid failure pointing at the wrong thing.
]]
local function compare_rows(g)
  if type(g.rows) ~= 'table' then return end
  local mode = g.viewer_mode
  observed_mode = observed_mode or mode

  local metrics = nil
  if g.metrics then
    metrics = {}
    for k, v in pairs(MarginLayout.METRICS) do metrics[k] = v end
    metrics.count_reserve_px = g.metrics.count_reserve_px
    metrics.digit_advance_px = g.metrics.digit_advance_px
    metrics.text_line_h_px   = g.metrics.text_line_h_px
  end

  local counted_this_frame = false

  for _, key in ipairs(REGIONS) do
    local rg = g.rows[key]
    -- A region with no drawn row is absent, not zeroed -- so this skips
    -- rather than comparing against nothing and calling it agreement.
    if rg and rg.region_w and rg.region_w > 0 and rg.dir_x then
      local C = MarginLayout.columns(rg.region_w, mode, metrics)
      local mirrored = rg.mirrored and true or false
      if mirrored then saw_mirrored = true else saw_unmirrored = true end
      if not counted_this_frame then
        row_samples = row_samples + 1
        counted_this_frame = true
      end

      -- The mirror rule, exactly as MarginLayout.input_rows applies it: a
      -- reflection of the interval [x, x+w].
      local function mir(x, w)
        if mirrored then return rg.region_w - (x + w) end
        return x
      end
      -- Drawn positions are in SCREEN pixels sharing origin_x; the module
      -- works in region-relative ones.
      local function drawn(v) return v - rg.origin_x end

      local function cmp(what, got, want)
        if math.abs(got - want) > TOL_PX and not full(row_bad) then
          push(row_bad, '%s.%s: drawn %.2f vs columns() %.2f'
            .. ' (region_w %.1f, mirrored=%s)',
            key, what, got, want, rg.region_w, tostring(mirrored))
        end
      end

      cmp('dir_x', drawn(rg.dir_x), mir(C.dir_x, C.dir_w))
      if rg.cell_x then
        cmp('cell_x', drawn(rg.cell_x), mir(C.btn_x, C.btn_w))
        cmp('cell_w', rg.cell_w, C.btn_w)
      end
      if rg.btn_x then
        -- The first inline button sits at the field's start before mirroring.
        cmp('btn_x', drawn(rg.btn_x), mir(C.btn_x, rg.btn_w))
      end
      if rg.count_x then
        cmp('count_slot_w', rg.count_slot_w, C.count_w)
        -- Right-aligned inside its slot, then mirrored: the same two steps the
        -- renderer takes, in the other language.
        local text_x = C.count_x + (C.count_w - rg.count_w)
        cmp('count_x', drawn(rg.count_x), mir(text_x, rg.count_w))
      end
      if rg.wrap_x then
        cmp('wrap_x', drawn(rg.wrap_x), mir(C.btn_x, rg.btn_w or C.btn_w))
      end

      -- INTERNAL ORDER. Unmirrored runs direction -> buttons -> count along x;
      -- a mirrored column must run the other way. This is the assertion a
      -- P1-only check cannot make, and P2 is where the bug was.
      if rg.count_x and rg.dir_x then
        local d, c = drawn(rg.dir_x), drawn(rg.count_x)
        local reversed = (c < d)
        if mirrored ~= reversed then
          push(order_bad,
            '%s: mirrored=%s but dir at %.1f and count at %.1f -- order %s',
            key, tostring(mirrored), d, c,
            reversed and 'reversed' or 'not reversed')
        end
      end

      -- THE GUTTER, on drawn values. "Nothing touches either edge" is the half
      -- of the complaint that was about the count almost overlapping the game.
      local function inside(what, x, w)
        if x < C.pad - TOL_PX or (x + w) > rg.region_w - C.pad + TOL_PX then
          push(gutter_bad,
            '%s.%s: drawn [%.1f, %.1f] outside the %.0fpx gutter of a %.1f column',
            key, what, x, x + w, C.pad, rg.region_w)
        end
      end
      inside('dir', drawn(rg.dir_x), rg.dir_w)
      if rg.count_x then inside('count', drawn(rg.count_x), rg.count_w) end
      if rg.cell_x then inside('cell', drawn(rg.cell_x), rg.cell_w) end
    end
  end
end

local function compare()
  if type(margin) ~= 'table' or type(margin.layout) ~= 'function' then return end
  local g = margin.layout()
  if not g or not g.avail or not (g.avail.w > 0) then return end

  local cfg = margin.publishedconfig and margin.publishedconfig() or nil
  if not cfg then return end

  -- Rebuild the module's answer from what the shell says it was given.
  local want = {}
  for _, r in ipairs(REGIONS) do
    want[r] = (cfg[r] and cfg[r].content ~= 'none') and (cfg[r].want_px or 0) or 0
  end
  local aspect = 384 / 224
  -- FILL AND THE COMMITTED SIZE, both read from the shell rather than assumed.
  -- They are the layout's other two inputs, and a mirror missing an input does
  -- not compute a wrong layout by a small amount -- it computes a DIFFERENT
  -- layout and reports the difference as the rule having drifted. `commit` is
  -- absent before the shell has a texture, and absent means "no commitment" on
  -- both sides, so nil passes straight through.
  local fill = {}
  for _, r in ipairs(REGIONS) do
    fill[r] = (cfg[r] and cfg[r].fill) and true or false
  end
  local mine = MarginLayout.compute{
    avail_w = g.avail.w, avail_h = g.avail.h, aspect = aspect,
    want = want, fill = fill, allow_shrink = cfg.allow_shrink,
    game_w = g.commit and g.commit.w or nil,
    game_h = g.commit and g.commit.h or nil,
  }

  samples = samples + 1

  local function note(what, a, b)
    if math.abs(a - b) > TOL_PX then
      disagreements[#disagreements + 1] = string.format(
        '%s: shell %.3f vs module %.3f (avail %.0fx%.0f)',
        what, a, b, g.avail.w, g.avail.h)
    end
  end
  note('game.x', g.game.x, mine.game.x)
  note('game.y', g.game.y, mine.game.y)
  note('game.w', g.game.w, mine.game.w)
  note('game.h', g.game.h, mine.game.h)
  for _, r in ipairs(REGIONS) do
    local sr, mr = g.regions[r], mine.regions[r]
    if (sr.shown and true or false) ~= (mr.shown and true or false) then
      disagreements[#disagreements + 1] = string.format(
        '%s.shown: shell %s vs module %s', r, tostring(sr.shown), tostring(mr.shown))
    end
    if sr.shown then
      note(r .. '.x', sr.x, mr.x); note(r .. '.y', sr.y, mr.y)
      note(r .. '.w', sr.w, mr.w); note(r .. '.h', sr.h, mr.h)
      -- And the invariant itself, against the SHELL's own numbers rather than
      -- the module's -- this is the only place it can be checked on what was
      -- actually drawn.
      local depth = overlap_depth(sr, g.game)
      if depth > TOL_PX then
        push(overlaps,
          '%s overlaps the game by %.3fpx: region %.2f,%.2f %.2fx%.2f'
          .. ' vs game %.2f,%.2f %.2fx%.2f',
          r, depth, sr.x, sr.y, sr.w, sr.h, g.game.x, g.game.y, g.game.w, g.game.h)
      end
    end
  end

  local ok_rows, err_rows = pcall(compare_rows, g)
  if not ok_rows and not row_error then row_error = tostring(err_rows) end

  if samples == 1 and g.metrics then
    local M = MarginLayout.METRICS
    local pairs_to_check = {
      { 'digit_advance', g.metrics.digit_advance_px, M.digit_advance_px },
      { 'text_line_h',   g.metrics.text_line_h_px,   M.text_line_h_px },
      { 'count_reserve', g.metrics.count_reserve_px, M.count_reserve_px },
    }
    for _, p in ipairs(pairs_to_check) do
      metric_notes[#metric_notes + 1] = string.format(
        'metrics: %-14s %.3f shell %s %.3f pinned', p[1], p[2],
        (math.abs(p[2] - p[3]) <= 0.01) and '==' or '!=', p[3])
      if math.abs(p[2] - p[3]) > 0.01 then
        disagreements[#disagreements + 1] = string.format(
          'metric %s: shell %.3f vs pinned %.3f', p[1], p[2], p[3])
      end
    end
  end
end

-- LIVE FRAMES. The shell only publishes a geometry when it has actually drawn
-- the game view, so this has to advance real frames rather than roll out --
-- a rollout never draws, and this probe would then measure nothing and say so
-- through the non-vacuity check below rather than passing quietly.
--
-- HOW MANY FRAMES, AND WHY AS FEW AS POSSIBLE.
--
-- EVERY FRAME PAST THE SAMPLE FLOOR IS PURE RISK AND BUYS NO EVIDENCE. The
-- layout is static: frame 40's comparison is bit-identical to frame 10's, so a
-- longer run repeats one measurement rather than making a better one. What a
-- longer run does add is exposure to the stall documented at the top of this
-- file -- so the default is the non-vacuity floor plus a small margin for
-- frames where nothing has published yet, and nothing more.
--
-- VSAV_HOLD lengthens it when you actually want to photograph the margins:
--
--     VSAV_HOLD=240 lemalta test ... --timeout 240
--
-- THIS IS NOT A FIX FOR THE STALL, and must not be read as one. Both traced
-- stalls happened at frames 16 and 17, which a 40-frame run passes through
-- just as a 90-frame one does. The justification for the shorter default is
-- only the paragraph above -- extra frames add no evidence -- and the honest
-- position on the stall is that this probe does not control it.
local FRAMES = tonumber(os.getenv('VSAV_HOLD') or '') or (MIN_SAMPLES + 10)
for frame_i = 1, FRAMES do
  Dev.hold(run)                 -- re-assert the speed pin / round timer
  pcall(joypad.set, {})
  compare()
  -- ONE LINE PER FRAME, WRITTEN IMMEDIATELY BEFORE THE ADVANCE, and it is the
  -- difference between a diagnosable stall and an unattributable hang.
  --
  -- Everything this probe measures happens ABOVE this line, so if the log ends
  -- here the sampling for that frame completed and the emulator did not come
  -- back from frameadvance. That single fact separates "the emulation halted"
  -- from "the probe is broken", which cost three rebuilds and a wrong
  -- "flaky, retry it" note in this header before it was written down.
  --
  -- run.log flushes on every call (scripts/dev/harness.lua, Harness.logger),
  -- so the last line on disk is the last line reached -- which is the only
  -- reason this works on a run that never terminates.
  run.log(string.format('# frame %d/%d sampled, advancing', frame_i, FRAMES))
  emu.frameadvance()
end

for _, line in ipairs(metric_notes) do Dev.check(run, true, line) end

-- NON-VACUITY FIRST. Zero samples passes every comparison above by making none
-- of them, and reads exactly like a clean run.
Dev.check(run, samples >= MIN_SAMPLES,
  string.format('non-vacuity: %d >= %d frames sampled with a valid published '
    .. 'geometry', samples, MIN_SAMPLES))

Dev.check(run, #disagreements == 0,
  string.format('geometry: %d regions disagreeing by more than %.1fpx%s',
    #disagreements, TOL_PX,
    (#disagreements > 0) and ('\n  ' .. table.concat(disagreements, '\n  ')) or ''))

Dev.check(run, #overlaps == 0,
  string.format('overlap: %d shown regions intersecting the game rect by more '
    .. 'than half a pixel%s',
    #overlaps, (#overlaps > 0) and ('\n  ' .. table.concat(overlaps, '\n  ')) or ''))

-- ---------------------------------------------------------------- check 2 --

Dev.check(run, row_error == nil,
  'row grid: the comparison ran without error'
    .. (row_error and ('\n  ' .. row_error) or ''))

local MODE_NAMES = { 'full', 'motion', 'timing' }
Dev.check(run, true, string.format(
  "row grid: viewer mode '%s' (the only mode a probe can reach -- it is "
  .. "read-only from Lua by design)",
  MODE_NAMES[observed_mode or 0] or ('unknown(' .. tostring(observed_mode) .. ')')))

-- NON-VACUITY, and it has two halves. Zero drawn rows passes every comparison
-- above by making none of them; and having seen only ONE column would let a
-- mirroring bug through, which is the specific thing check 2 exists for.
Dev.check(run, row_samples >= MIN_SAMPLES,
  string.format('row grid: %d >= %d frames with a drawn row published',
    row_samples, MIN_SAMPLES))

Dev.check(run, saw_mirrored and saw_unmirrored,
  string.format('row grid: saw both a mirrored and an unmirrored column '
    .. '(mirrored=%s, unmirrored=%s)',
    tostring(saw_mirrored), tostring(saw_unmirrored)))

Dev.check(run, #row_bad == 0,
  string.format('row grid: %d drawn fields disagreeing with columns() by more '
    .. 'than %.1fpx%s', #row_bad, TOL_PX,
    (#row_bad > 0) and ('\n  ' .. table.concat(row_bad, '\n  ')) or ''))

Dev.check(run, #order_bad == 0,
  string.format('row grid: %d mirrored columns whose internal order was not '
    .. 'reversed%s', #order_bad,
    (#order_bad > 0) and ('\n  ' .. table.concat(order_bad, '\n  ')) or ''))

Dev.check(run, #gutter_bad == 0,
  string.format('row grid: %d fields drawn outside the column gutter%s',
    #gutter_bad,
    (#gutter_bad > 0) and ('\n  ' .. table.concat(gutter_bad, '\n  ')) or ''))

Dev.finish(run)
