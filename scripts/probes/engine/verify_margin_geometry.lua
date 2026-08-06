--[[
  verify_margin_geometry -- does the SHELL's margin layout agree with the Lua
  module that specifies it?

  WHAT THIS IS FOR. The layout rule lives in scripts/ui/margin-layout.lua,
  where 30-odd spec cases sweep it across the config space. The shell mirrors
  that rule in C++ (fbneo-rr/src/intf/video/win32/margin_panels.cpp,
  ComputeLayout) because it has to place the regions at render time and cannot
  call into Lua there. Two implementations of one rule is the shape that
  drifts, and every offline spec in the world checks only one of them.

  RUN IT (the whole line; --alongside is not optional). NOTE the --log and
  --marker: they must match this file's own Dev.begin, and getting that wrong
  makes lemalta poll a file nothing writes and report a HANG on a run that
  succeeded -- which is exactly what happened the first time this was run, at a
  cost of one 240s timeout:

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_margin_geometry.lua \
      --log verify_margin_geometry.log \
      --marker VERIFY_MARGIN_GEOMETRY_DONE --timeout 240

  Log lands beside this script.

  MEASURED 2026-08-06, first clean run: SUMMARY: 6 passed, 0 failed --
  "238 >= 30 frames sampled with a valid published geometry", "0 regions
  disagreeing by more than 0.5px", "0 shown regions intersecting the game rect".
  So the C++ mirror and the Lua module agree, which is the whole point of
  keeping both.

  FAIL LOOKS LIKE: a region disagreeing by more than 0.5px -- the two
  implementations have drifted, and the offline sweep cannot see it because it
  only exercises the Lua one. Or a region intersecting the game rect, which is
  the one outcome the design says is inexpressible. Or fewer than 30 sampled
  frames, meaning nothing published and every number above is vacuous.

  So the shell publishes the geometry it ACTUALLY used, and this recomputes it
  from the same inputs through the module and compares. It also compares the
  FONT METRICS the module pins against the ones ImGui measured from the live
  font -- the pin is audited against the TTF by tools/font_metrics.py, and this
  is the other end of that: what is really being drawn with.

  =========================================================================
  [OPEN] THIS PROBE HAS NOT BEEN RUN. It was written alongside the feature in
  a session that was asked not to launch the emulator (the user had a training
  instance up). Nothing below is [MEASURED]. Until someone runs it, "the C++
  agrees with the module" is an unverified claim -- which is exactly why the
  read-back exists rather than the two sides simply being assumed equal.
  =========================================================================

  RUN IT:

    lemalta test --alongside --ws FBNEO_TEST_margin \
      scripts/probes/engine/verify_margin_geometry.lua \
      --log verify_margin_geometry.log \
      --marker VERIFY_MARGIN_GEOMETRY_DONE \
      --timeout 120

  (--alongside is not optional. Without it the harness tears down every
  instance of this checkout on every display, including the game you have
  open -- see phobos/CLAUDE.md gate 4.)

  Output lands in verify_margin_geometry.log beside this script.

  A PASS looks like:

    non-vacuity: N >= 30 frames sampled with a valid published geometry
    geometry: 0 regions disagreeing by more than 0.5px
    metrics: digit_advance 8.000 shell == 8.000 pinned
    metrics: text_line_h   18.000 shell == 18.000 pinned
    metrics: count_reserve 26.000 shell == 26.000 pinned
    overlap: 0 shown regions intersecting the game rect
    VERIFY_MARGIN_GEOMETRY_DONE ok=true

  A WRONG result is recognisable as one:
    - any "disagreeing" count above 0 names the region, the shell's rect and
      the module's, and means the two implementations have drifted. Fix the
      C++ to match the module, never the other way round -- the module is the
      one with the specs.
    - a metrics mismatch means MarginLayout.METRICS is pinned to a font that
      is not being drawn with. Re-run `python3 tools/font_metrics.py --check`
      and check the shell is still loading M+ 1p at 18px.
    - "0 frames sampled" is a FAILURE, not a pass. It means margin.layout()
      never returned anything, i.e. the margins never drew - which would make
      every comparison below vacuously true. That is what the non-vacuity
      count is for.
]]

local Dev = require('scripts.dev.harness')
local MarginLayout = require('scripts.ui.margin-layout')

local TOL_PX = 0.5          -- half a pixel; the two sides use float vs double
local MIN_SAMPLES = 30

local run = Dev.begin{
  log = 'verify_margin_geometry.log',
  marker = 'VERIFY_MARGIN_GEOMETRY_DONE',
}

local samples, disagreements, overlaps = 0, {}, {}
local metric_notes = {}

local REGIONS = { 'top', 'bottom', 'left', 'right' }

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
  local mine = MarginLayout.compute{
    avail_w = g.avail.w, avail_h = g.avail.h, aspect = aspect,
    want = want, allow_shrink = cfg.allow_shrink,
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
      if MarginLayout.overlaps(sr, g.game) then
        overlaps[#overlaps + 1] = string.format(
          '%s overlaps the game: region %.2f,%.2f %.2fx%.2f vs game %.2f,%.2f %.2fx%.2f',
          r, sr.x, sr.y, sr.w, sr.h, g.game.x, g.game.y, g.game.w, g.game.h)
      end
    end
  end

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
-- VSAV_HOLD lengthens the run so a screenshot has somewhere to land; the
-- comparison itself needs only a few dozen frames.
local FRAMES = tonumber(os.getenv('VSAV_HOLD') or '') or 240
for _ = 1, FRAMES do
  Dev.hold(run)                 -- re-assert the speed pin / round timer
  pcall(joypad.set, {})
  compare()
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
  string.format('overlap: %d shown regions intersecting the game rect%s',
    #overlaps, (#overlaps > 0) and ('\n  ' .. table.concat(overlaps, '\n  ')) or ''))

Dev.finish(run)
