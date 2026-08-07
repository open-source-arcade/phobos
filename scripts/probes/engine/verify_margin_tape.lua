--[[
  verify_margin_tape -- the phase tape in the bottom margin band: does the
  SHELL draw what MarginLayout says, and does a hidden lane actually vanish?

  WHAT MOVED, AND WHY THIS EXISTS. The phase strip used to be drawn over the
  play area, where it sized itself against the whole game view and took
  everything ("why is it so huge"). It now also publishes into the bottom
  margin band, beside the legend it already had, through a new payload:
  margin.publishtape (fbneo-rr src/burner/margin_publish.h, "the tape").

  FOUR QUESTIONS, ONE RUN:

    1. THE MIRROR   -- DrawTape (C++) vs MarginLayout.tape_cell_rect (Lua)
    2. THE COST     -- how much height the tape takes and what the game loses
    3. THE FILTER   -- unticking a lane removes its cells AND says how many
    4. THE SCRUB    -- the reachability ribbon: does it draw what was published,
                       and does publishing NOTHING draw nothing?

  THE DRAWING YOU CAN READ IS ONE FRAME OLD, AND TWO CHECKS HERE RUN ON
  DIFFERENT CLOCKS BECAUSE OF IT. `[MEASURED 2026-08-07]` `margin.layout()`
  reports the last COMPLETED draw pass, and those run inside
  `emu.frameadvance()` -- so what it returns describes the draw made from the
  PREVIOUS iteration's publication. A check comparing "what I just published"
  against "what is drawn" is therefore off by one frame. On a CONSTANT fixture
  that is invisible: it passes for the same reason it would pass if it compared
  nothing. It shows up on the single frame the fixture CHANGES, and the first
  run of question 4 duly reported `withheld on 16, drawn on 1` and accused the
  shell of inventing reachability. IT HAD NOT. Every number fell out of the skew
  exactly -- 24 published, 13 drawn (frames 1-11 logged `bottom=0.0`, no band
  yet), 1 ghost at the boundary frame. The mirror check has always had the same
  exposure and never showed it, for the same constant-fixture reason.

  So the two halves are judged on their own clocks rather than the reads being
  moved:

    the STORE  `margin.publishedtape` read synchronously right after the
               publish, judged against THIS frame's `sent_scrub`. No draw can
               intervene, so a row here on a frame that published none accuses
               `MarginTapeSetScrub` and nothing else. BOTH of its checks -- the
               round trip and the withheld-must-be-empty -- live on this clock.
    the DRAW   `margin.layout().tape.bottom.scrub`, judged against
               `drew_from` -- the PREVIOUS frame's publication, which is the one
               that drawing came from.

  AND THE SAME OFF-BY-ONE CAUGHT THE FIX ITSELF, one layer up. `[MEASURED
  2026-08-07]` The corrected run went 19/1: the ghost was gone and every pinned
  number matched again, but `publications whose stored row differed` came back 1.
  The round-trip check was reading `stored` (synchronous, THIS frame) while
  gated on `drew_from` (the PREVIOUS frame's publication) -- so on the boundary
  frame `drew_from` was truthy and the store legitimately held nothing, because
  that frame published nothing. A store defect and a mis-gated comparison look
  identical from a count, which is why the check now NAMES the frame and the
  first differing index instead of tallying. Two off-by-ones, one cause: an
  operand read on one clock and judged on another.

  DO NOT "FIX" THIS BY READING AGAIN AFTER THE ADVANCE. That is the obvious
  version and it was tried: it lines the two up directly, and it hung the
  emulator at frame 23-24 on FOUR straight runs, while the unmodified probe ran
  to completion on the same cleared rig -- `[MEASURED 2026-08-07]`, control at
  16:08:52. An extra `margin.layout()` immediately after `frameadvance()` is not
  free. The loop keeps the original call pattern exactly and carries one extra
  local instead.

  WHY QUESTION 4 IS TWO HALVES AND BOTH ARE REQUIRED. The scrub row answers "can
  the machine be put back on this tick", and its four states are landable / near
  / gone / unknown, where 0 is unknown so an unwritten row promises nothing. The
  failure it exists to prevent is a tick DRAWN AS REACHABLE that nobody said was
  reachable -- so it is not enough to check that a published row draws. The run
  also publishes a payload with NO `scrub` key at all and asserts the shell drew
  no ribbon: `margin.layout().tape.bottom.scrub` absent, not a ribbon of
  landables. A check that only ever sees a populated row cannot fail that way.

  WHY QUESTION 1 CAN FAIL. Every x and y it compares is the literal float handed
  to an ImGui draw call, captured AT the call site (margin_panels.cpp, the
  `grid.first_*` writes; the struct is MarginTapeGrid). Nothing recomputes the
  rectangle for publication -- had it, the two copies would agree forever while
  the drawing did whatever it liked, which is the failure mode phobos/CLAUDE.md
  opens with. This side predicts the same rectangle from the pure module and
  compares. Two languages, two code paths.

  WHY QUESTION 3 IS THE ONE TO READ. The tape is a surface that can drop rows,
  and "a surface that looks complete while quietly dropping rows" is this repo's
  standing failure mode. So the filter is checked in BOTH directions on the same
  tick, against the same published model:

      cells of kind K present with the lane shown   (the non-vacuity half)
      zero cells of kind K with the lane hidden     (the filter half)
      `hidden` > 0 on the tape                      (it is SAID, not silent)

  A filter that matches nothing passes the second alone. That is exactly what a
  checkbox hiding something it was never showing looks like, and it is the
  failure verify_ingame_strip already guards one level down ("the filtered label
  was actually present to be hidden").

  IT DRIVES THE FILTER THAT ALREADY EXISTS. `Margin.hide_filter` is handed to
  `PhaseStrip.layout` as `filters.hide` -- the strip's own filter, unchanged --
  rather than a second one added for the band. Two filters would give the tape
  and the strip-over-the-game two answers.

  WHAT THIS RUN CANNOT CHECK, said plainly rather than left as a gap: that the
  Input Viewer's CHECKBOX writes the hidden set. `margin.layout().hidden_kinds`
  is READ-ONLY from Lua by design -- the panel is that setting's only writer,
  the same contract `viewer_mode` keeps (margin_publish.h, "One fact, one
  writer") -- so a probe cannot tick a box, and adding a Lua setter to make this
  prettier would break the property the design rests on. What it does instead:
  if a lane IS hidden in the shell when the run starts, it asserts the shell's
  own cross-check (`tape.unfiltered == 0`, the renderer counting cells of a
  hidden kind that were published anyway); if none is, it SAYS SO in the output
  rather than passing quietly. The checkbox itself is verified by photograph.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_margin_tape.lua \
      --log verify_margin_tape.log \
      --marker VERIFY_MARGIN_TAPE_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it. A --log carrying any other
  directory points the poller at a file nothing writes and reports a HANG on a
  run that succeeded.

  TO PHOTOGRAPH IT, set VSAV_HOLD to lengthen the run so a capture lands on a
  live moment rather than in the gap between two:

    VSAV_HOLD=240 lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_margin_tape.lua \
      --log verify_margin_tape.log \
      --marker VERIFY_MARGIN_TAPE_DONE --timeout 400
    DISPLAY=:3 import -window root ~/Documents/screencaps4claude/tape.png

  VSAV_HOLD is a FRAME COUNT for the drawn phase (default 40). The last 40% of
  those frames leave the FILTERED tape up, so a late capture shows the "N
  hidden" note -- which is the state worth a picture.

  `lemalta screenshot --which canvas` was measured to crop at this rig size;
  `import -window root` returns the full frame.

  A PASS looks like `SUMMARY: 20 passed, 0 failed`, with these lines. The
  numbers marked [pinned] are stated in advance and MUST come out exactly; the
  rest are from the run below and only their SHAPE is what to check.

    # band: bottom true h=82.0, tape reserves 82.0 (chips 0.0)
    # game: 394.3x230.0 in avail 1041.0x312.0
    # cost: the tape's 82px of band cost the game 0.0px of height (230.0 -> 230.0)
    # overlap: deepest shown-region intrusion into the game rect 0.000031px (right)
    # mirror: 29 tick(s) compared, 0 field(s) disagreeing
    # scrub: published on N frame(s), drawn on N; withheld on M, drawn on 0
    # scrub: withheld frames whose STORE still held a row: 0
    # scrub: publications whose STORED row differed from the one sent: 0
    # scrub: from=-24 count=25 runs=3  [pinned]
    #        ticks gone=8 unknown=4 near=8 landable=5  [pinned]
    # scrub: first painted run off=-24 state=gone width=40.0px  [pinned]
    # filter: 'slide' was on the tape on 63 tick(s); removed on 63; counted on 63
    VERIFY_MARGIN_TAPE_DONE ok=true

  THE SCRUB'S PINNED NUMBERS come straight from SCRUB_RUNS below and nothing
  measures them: 8 gone, 4 unknown, 8 near, 5 landable from offset -24, so the
  row is 25 ticks and THREE runs get painted because unknown paints none. The
  first painted run starts at -24 and is 8 ticks x 5px = 40px wide, at
  `track.centre - 120` in band-relative pixels. If any of those differ the
  ribbon is not drawing the row it was handed.

  A WRONG result is recognisable as one:
    - "N drawn cells disagreeing" NAMES the field and both numbers, e.g.
      `first.y1: drawn 611.0 vs tape_cell_rect() 601.0`. That is DrawTape and
      MarginLayout.tape_cell_rect having drifted. Fix the C++ to match the
      module; the module is the one with the spec.
    - "0 ticks with a published tape carrying cells" is a FAILURE, not a pass:
      nothing was published, the band never got a tape, and every comparison
      above would be vacuous.
    - "0 frames with both a drawn cell and its payload" means nothing was DRAWN
      -- the layout never published, or the tape never reached the band. Every
      mirror comparison would then be vacuous, which is why it is a separate
      check from the disagreement count.
    - "'slide' was present on 0 ticks" means the filter half went vacuous --
      the run never produced the lane it was going to hide, so it proved
      nothing. Re-run on a character whose knockdown has a roll slide.
    - "removed on N" < "was on the tape on M" means the filter is leaking. That
      is how the past-segment gap below was found.
    - "the band cost Npx of height" with N > 0 is the number to read rather
      than a failure: the tape is spending the game's pixels rather than the
      letterbox slack.
    - "withheld on M, drawn on K" with K > 0 is THE failure this feature exists
      to prevent: the shell drew a reachability ribbon on frames where nothing
      published one, so it is painting a default. There must be no default.
      NAMES THE FRAMES, and read them before blaming the renderer: a single
      ghost on the FIRST withheld frame is the read-skew above, not a leak.
    - "whose STORED row differed" NAMES the frame and the first differing
      index, e.g. `states[9] = 1 (landable), sent 0 (unknown), at tick offset
      -16`. Read it before blaming the store: both operands must be on the
      SYNCHRONOUS clock, and a difference reported on the boundary frame alone
      is the comparison being mis-gated rather than MarginTapeSetScrub failing.
    - the published/drawn/withheld split is counted on the DRAW clock, so it sits
      one frame later than the publishing loop: 24/14/15, not 24/13/16. That
      shift is the correction working, not a defect.
    - "whose STORE still held a row" is the half that can attribute the fault.
      It is read before any advance, so drawing cannot reach it -- non-zero
      means `MarginTapeSetScrub` is not clearing and no renderer change will
      help. Zero there with a non-zero ghost above means the fault is in the
      draw path or in this probe's timing, in that order of suspicion.
    - a run that stops mid-loop at `# frame N/40 drawn, advancing` did not
      come back from `emu.frameadvance()`. Before blaming the emulator's
      documented spin, check `lemalta status` for a SECOND instance: another
      agent's probe on the same rig stalls this one inside Dev.begin and looks
      identical. Four timeouts here were once split between the two causes.
    - "published on 0 frame(s)" means the scrub half went vacuous -- the build
      has no scrub seam, or Margin.tick stopped forwarding the key -- and every
      pinned number below it would be checking nothing.
    - a pinned tick tally that is off by a constant is the run-length coalescing
      miscounting; one that is off at ONE state is that state's arm.
    - "the ribbon left the tape's top pad" means it is now overlapping a lane
      block. It is allowed exactly MarginLayout.TAPE.pad_y (4px) above the first
      block, which is space the tape already reserved and never drew in -- the
      whole point being that the ribbon costs the game no height at all.

  `[MEASURED 2026-08-07]` SUMMARY: 12 passed, 0 failed, morrigan, on the headless
  rig. So the C++ DrawTape and MarginLayout.tape_cell_rect agree on what is
  actually drawn (29 frames, 0 fields over 0.5px), and unticking a lane removes
  it and says so (63/63, 63/63). Photographs:
  ~/Documents/screencaps4claude/tape-shown-crop.png and tape-hidden-crop.png --
  the same tape with `slide` shown and hidden, the green segment gone and
  "1 hidden" in amber on the band.

  `[MEASURED 2026-08-07]` THREE THINGS THIS RUN FOUND, recorded because each
  looked like a different failure first:

    1. THE STRIP'S FILTER NEVER TOUCHED THE PAST. `PhaseStrip.layout()` applies
       `visible()` to `pub.lanes` only; `out.past` and `out.events` are copied
       unfiltered. First run: 'slide' present on 42 ticks, removed on 14. The
       other 28 were history. Compensated in Margin.tape_from_layouts and the
       real fix belongs in phase-strip.lua -- see that function's comment.
    2. A ROLLOUT NEVER DRAWS, so margin.layout() is nil on every tick of one
       (measured: nil on all 190). The drawn phase is therefore FIRST and uses
       ordinary frames. A version that sampled inside the rollout reported "the
       shell published a layout to measure: FAIL" and looked like a broken seam.
    3. THE OVERLAP PREDICATE'S TOLERANCE IS FOR A DIFFERENT COMPARISON.
       ML.overlaps carries EPS = 1e-6, sized for double-vs-double; the shell's
       rects are 32-bit floats and float spacing at ~718px is ~6e-5. It reported
       the right column overlapping the game by 0.000031px. This probe measures
       the DEPTH instead. verify_margin_geometry still uses the predicate and
       has the same exposure at other window sizes.

  `[MEASURED 2026-08-07]` THE 82px BAND RESIZES THE GAME VIEW ON THIS RIG, and
  a control says it is not the tape. On the headless window the shell sizes
  itself to the game, so publishing ANY bottom band collapses the content region
  (avail 1041x791 -> 1041x312) at the frame the band first appears. Run
  `VSAV_TAPE_MODE=off` (band 52px, no tape) and it happens identically, at the
  same frame, with the game at 445.7x260.0 instead of 394.3x230.0. So the tape's
  share of that is 30px of band, and the pre-existing legend band is the rest.
  On the real training window (1041x791 with ~184px of vertical letterbox slack)
  the offline model puts the cost at 0px -- see MarginLayout.band_height_for.

  THE CONTROL LADDER, and use it before blaming this feature for a hang:

    VSAV_TAPE_MODE=off    no tape at all; the band is 52px, DrawTape never runs
    VSAV_TAPE_MODE=empty  a tape with NO cells; the band is 82px, DrawTape runs
    VSAV_TAPE_MODE=full   the fixture (default)

  `off` and `empty` both completed 40 drawn frames, which is how "the cells hang
  the renderer" was ruled out after three consecutive stalls made it look
  certain. It was the spin below. Do not skip this ladder and do not trust a
  single stall.

  `[MEASURED 2026-08-06]` THE EMULATION SOMETIMES HALTS MID-RUN and it is not
  this probe. See verify_margin_geometry's header for the bisection and
  scripts/probes/engine/investigate_savestate_stall.lua for the cheap control.
  Only a PASS is trustworthy; a timeout is not evidence about the change.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'
local Scenario  = require 'scripts.dev.scenario'
local Feed      = require 'scripts.state.phase-feed'
local Strip     = require 'scripts.ui.phase-strip'
local Margin    = require 'scripts.ui.margin'
local ML        = require 'scripts.ui.margin-layout'

local want = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end
-- THE CONTROL LADDER. Three runs that differ by one thing each, because "the
-- tape hangs the emulator" and "an 82px bottom band hangs it" look identical
-- from one run:
--   off    no tape published at all -- the band is 52px and DrawTape never runs
--   empty  a tape with NO cells -- the band is 82px and DrawTape runs
--   full   the fixture (default)
local TAPE_MODE = (os.getenv("VSAV_TAPE_MODE") or "full"):lower()
-- VSAV_HOLD is a FRAME COUNT for the drawn phase, the same meaning it has in
-- verify_margin_geometry -- so `VSAV_HOLD=240` is long enough to photograph.
-- It does NOT lengthen the rollout: the rollout draws nothing, so extra ticks
-- there buy no picture and only add exposure to the stall.

local run = Dev.begin{
  title = "the margin band's phase tape: geometry, cost and the lane filter",
  log = "verify_margin_tape.log", marker = "VERIFY_MARGIN_TAPE_DONE",
  savestate = want,
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

if type(margin) ~= "table" or type(margin.publishtape) ~= "function" then
  Dev.check(run, false, "this build has margin.publishtape")
  Margin.set_tape(nil)
Dev.finish(run); return
end
if type(vsav) ~= "table" or not vsav.publishedlanes then
  Dev.check(run, false, "this build exposes vsav.publishedlanes")
  Margin.set_tape(nil)
Dev.finish(run); return
end

-- The label -> legend key mapping, and the palette, from the strip's OWN
-- exports. A second copy of either here is the mistake this whole arrangement
-- exists to avoid. `info.ambiguous` is checked because the resolver inverts the
-- palette and two keys sharing a hue would make it guess.
local ENTRIES = Strip.legend_entries()
local KEY_OF, KEYINFO = Margin.key_resolver(ENTRIES, Strip.colours_for)
Dev.check(run, #KEYINFO.ambiguous == 0,
  ("the label->lane resolver is unambiguous (%d clash(es))"):format(#KEYINFO.ambiguous))

-- WHICH LANE THE FILTER HALF HIDES. `slide` is the roll slide, which a driven
-- knockdown reliably produces and which verify_ingame_strip already hides one
-- level down -- so a run where it never appears is a run whose scenario went
-- wrong, and that is worth failing on rather than papering over.
local HIDE_KIND = "slide"
local HIDDEN_SET = { [HIDE_KIND] = true }

-- WHAT THE SHELL HAS HIDDEN, read before anything else so the run can say which
-- half of question 3 it was able to check. Read-only: the Input Viewer panel is
-- the only writer.
local shell_hidden = Margin.hidden_kinds()
local shell_hidden_n = 0
for _ in pairs(shell_hidden) do shell_hidden_n = shell_hidden_n + 1 end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6
local APPROACH, HORIZON = 60, 130
local plan = {}
for i = 1, APPROACH do plan[i] = Scenario.row{ p2 = { dir = p2_toward } } end
for i = 1, HORIZON do
  local p1 = (i > 12) and { dir = p2_toward, lp = (i % 2 == 0) } or nil
  plan[APPROACH + i] = Scenario.row{
    p1 = p1, p2 = { dir = i < 4 and 2 or 5, hk = i < 4 },
  }
end

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.WAKEUP, name = slug }

-- Build a tape payload from both players' layouts under `filters`.
-- `hidden_set`, when given, is applied to the cells the strip's filter does not
-- reach (past segments and events -- see Margin.tape_from_layouts).
local function build(filters, hidden_n, hidden_set)
  local layouts, labels, labels_seen = {}, {}, {}
  for player = 0, 1 do
    local pub = vsav.publishedlanes(player, 8)
    local g = Strip.layout(pub, filters, Feed.recent(player),
                           Feed.recent_events(player))
    layouts[player] = g
    labels[player] = ("P%d"):format(player + 1)
    for _, l in ipairs((pub and pub.lanes) or {}) do
      labels_seen[#labels_seen + 1] = l.label
    end
  end
  -- THE HIDDEN COUNT COMES FROM THE LAYOUTS NOW, not from a lane-label tally.
  --
  -- `PhaseStrip.layout` filters the past and the events as well as the lanes as
  -- of 2026-08-07, and counts what it removed -- so `g.hidden` is the whole
  -- loss and `Margin.hidden_count` sees only a third of it. That third is
  -- exactly what this probe caught when the source fix landed: `slide` was on
  -- the tape on 63 ticks, removed on 63, and COUNTED on 38 -- the 25 where it
  -- lived only in the history. A caller-supplied tally is now a second answer
  -- to a question the layout already answers.
  local from_layouts = 0
  for _, g in pairs(layouts) do from_layouts = from_layouts + (g.hidden or 0) end
  return Margin.tape_from_layouts{
    layouts = layouts, labels = labels, entries = ENTRIES, key_of = KEY_OF,
    hidden = from_layouts,
    hidden_set = hidden_set,
  }, labels_seen
end

-- ---------------------------------------------------- the DRAWN phase ------
--
-- FIRST, AND NOT AFTER THE ROLLOUT. Two things force the order, and the second
-- was paid for:
--
--   * A ROLLOUT NEVER DRAWS. `MarginPanelsLayout` runs in the shell's draw
--     pass, so margin.layout() is nil on every tick of a rollout -- measured
--     2026-08-07, nil on all 190. The publications were real; there was no
--     frame to place them on.
--   * `emu.frameadvance()` AFTER A ROLLOUT DID NOT RETURN. Twice, at the same
--     line, on a rig whose control run was clean -- so this is not the
--     intermittent spin documented in verify_margin_geometry, it is
--     reproducible. Not diagnosed here; avoided, and recorded so the next
--     reader does not spend the same two runs on it.
--
-- A FIXED PAYLOAD, WHICH IS BETTER THAN A CAPTURED ONE FOR THIS CHECK. The
-- mirror is about GEOMETRY -- does DrawTape place a cell where
-- MarginLayout.tape_cell_rect says -- and the expected rectangle for a cell at
-- a known tick can be stated BEFORE the run, which is what gate 5 asks for. A
-- captured payload would make the pass condition whatever the run happened to
-- produce. Every shape, both lanes and every row are covered, so no branch of
-- the rule goes unvisited.
-- THE SCRUB ROW, stated as runs so the expected tallies are the fixture itself
-- rather than a second list that can drift from it. All four states appear, and
-- `unknown` is in the MIDDLE on purpose: a renderer that coalesced across it, or
-- treated it as "same as the neighbours", would paint one run where three belong
-- and the pinned `runs = 3` would catch it.
local SCRUB_FROM = -24
local SCRUB_RUNS = {
  { state = "gone",     n = 8 },   -- aged out of the rewind ring
  { state = "unknown",  n = 4 },   -- no frame stamp: paints NOTHING
  { state = "near",     n = 8 },   -- a seek lands early
  { state = "landable", n = 5 },   -- a seek lands exactly here
}
local SCRUB_STATES, SCRUB_WANT_TICKS = {}, { unknown = 0, landable = 0, near = 0, gone = 0 }
local SCRUB_WANT_RUNS = 0
for _, r in ipairs(SCRUB_RUNS) do
  for _ = 1, r.n do SCRUB_STATES[#SCRUB_STATES + 1] = Margin.SCRUB_CODE[r.state] end
  SCRUB_WANT_TICKS[r.state] = SCRUB_WANT_TICKS[r.state] + r.n
  if r.state ~= "unknown" then SCRUB_WANT_RUNS = SCRUB_WANT_RUNS + 1 end
end

local FIXTURE = {
  -- Published as a ROW beside the cells, not as a field on one: reachability is
  -- a fact about the machine at a tick, identical for P1 and P2, and per-cell
  -- copies of one fact are copies that can disagree.
  scrub = { from = SCRUB_FROM, states = SCRUB_STATES },
  cells = {
    { from = -24, to = -8, lane = 0, row = 0, shape = "full",  kind = "airborne",  col = 0x2FB4D8FF },
    { from = -8,  to = 0,  lane = 0, row = 0, shape = "full",  kind = "slide",     col = 0x2FC15EFF },
    { from = 0,   to = 6,  lane = 0, row = 0, shape = "span",  kind = "startup",   col = 0x3C7FD0FF },
    { from = 6,   to = 9,  lane = 0, row = 1, shape = "span",  kind = "active",    col = 0xFF3B1FFF },
    { from = 9,   to = 30, lane = 0, row = 2, shape = "span",  kind = "recovery",  col = 0xA855D8FF },
    { from = -8,  to = -7, lane = 0, row = 0, shape = "event", kind = "knockdown", col = 0xFFD02DFF },
    { from = -16, to = 4,  lane = 1, row = 0, shape = "full",  kind = "blockstun", col = 0x5C8AA8FF },
    { from = 4,   to = 12, lane = 1, row = 1, shape = "span",  kind = "pushback",  col = 0x1FB9A0FF },
    { from = -16, to = -15, lane = 1, row = 0, shape = "event", kind = "blocked",  col = 0x2D9BFFFF },
  },
  lanes = { { label = "P1 30", actionable = 30 }, { label = "P2" } },
  kinds = (function() local k = {} for _, e in ipairs(ENTRIES) do k[#k+1] = e.key end return k end)(),
  hidden = 0,
}
-- The same fixture with one lane unticked, built through the SAME transform the
-- live publisher uses, so the "N hidden" note on screen is produced by the code
-- under test rather than by this file.
--
-- IT CARRIES NO `scrub` KEY, and that is the negative control rather than an
-- oversight: the frames drawn from this payload must show NO ribbon at all. A
-- shell that draws a default row when nobody published one is drawing a claim it
-- was never given, which is the exact lie the four-state encoding exists to
-- prevent -- and a check that only ever sees a populated row cannot catch it.
local FIXTURE_HIDDEN = { cells = {}, lanes = FIXTURE.lanes, kinds = FIXTURE.kinds,
                         hidden = 0 }
for _, c in ipairs(FIXTURE.cells) do
  if HIDDEN_SET[c.kind] then FIXTURE_HIDDEN.hidden = FIXTURE_HIDDEN.hidden + 1
  else FIXTURE_HIDDEN.cells[#FIXTURE_HIDDEN.cells + 1] = c end
end

local drawn = {}
do
  local DRAW_FRAMES = tonumber(os.getenv("VSAV_HOLD") or "") or 40
  -- What the PREVIOUS iteration published, carried forward because that is the
  -- publication the drawing read this iteration describes. See the note at the
  -- margin.layout() call below.
  local prev_sent_scrub = nil
  for frame_i = 1, DRAW_FRAMES do
    Dev.hold(run)                -- re-assert the speed pin / round timer
    pcall(joypad.set, {})
    -- The last 40% leaves the FILTERED tape up, so a photograph catches the
    -- "N hidden" note -- the state that could be lying is the one worth a
    -- picture.
    local filtered = frame_i > DRAW_FRAMES * 0.6
    local payload = filtered and FIXTURE_HIDDEN or FIXTURE
    -- THE CONTROL. VSAV_TAPE_OFF publishes the band WITHOUT a tape, which is
    -- exactly what this rig did before the tape existed. It exists because the
    -- first runs showed the game view collapsing (avail 791 -> 312) as soon as
    -- a bottom band appeared, and "the tape did that" and "publishing any band
    -- on a window sized to the game does that" are different findings that look
    -- identical from one run.
    --
    -- `sent_scrub` is what was ACTUALLY handed to the shell this frame, tracked
    -- per branch rather than inferred from `payload` -- the two control modes
    -- publish a different table, and inferring would make the scrub half assert
    -- against a row that was never sent.
    local sent_scrub = nil
    if TAPE_MODE == "off" then
      -- nothing published: the band falls back to its legend-only height
    elseif TAPE_MODE == "empty" then
      Margin.set_tape{ cells = {}, lanes = payload.lanes, kinds = payload.kinds,
                       hidden = 0 }
    else
      Margin.set_tape(payload)
      sent_scrub = payload.scrub
    end
    Margin.tick(nil)

    -- THE STORE, READ SYNCHRONOUSLY -- immediately after the publish and BEFORE
    -- any advance, so no draw pass can have run in between. This is the lag-free
    -- half of the scrub check and the reason it can attribute a fault: if the
    -- C++ store ever retained a scrub row across a publication that carried
    -- none, it shows HERE, whatever the renderer did with it.
    local stored = margin.publishedtape("bottom", 8)

    -- WHAT THE SHELL LAST DREW. `margin.layout()` reports the last COMPLETED
    -- draw pass, and those run inside emu.frameadvance() -- so this describes
    -- the draw made from the PREVIOUS iteration's publication, one frame behind.
    --
    -- THE SKEW IS CORRECTED BY ALIGNING THE COMPARISON, NOT BY MOVING THE READ.
    -- Reading again AFTER the advance would line the two up directly, and that
    -- version hung the emulator at frame 23-24 on four straight runs while the
    -- unmodified probe ran to completion on the same cleared rig -- an extra
    -- margin.layout() immediately after frameadvance() is evidently not free.
    -- So the loop keeps the ORIGINAL call pattern exactly, and `drew_from`
    -- carries the previous frame's publication forward to be compared against
    -- the drawing it actually produced.
    local geom = margin.layout()
    -- ONE LINE PER FRAME, IMMEDIATELY BEFORE THE ADVANCE. Everything measured
    -- for this frame happens above it, so a log that ENDS here says the
    -- emulator did not come back -- which separates "the emulation halted"
    -- from "the probe is broken". Borrowed from verify_margin_geometry, where
    -- not having it cost three rebuilds.
    if geom then
      drawn[#drawn + 1] = { geom = geom,
                            drawn = geom.tape and geom.tape.bottom or nil,
                            stored = stored,
                            -- SYNCHRONOUS, so the STORE check is exactly aligned
                            sent_scrub = sent_scrub,
                            -- ONE FRAME BEHIND, so the DRAW check is aligned too
                            drew_from  = prev_sent_scrub,
                            frame = frame_i,
                            first_cell = payload.cells[1], filtered = filtered }
    end
    run.log(("# frame %d/%d drawn, advancing  avail=%.1fx%.1f bottom=%.1f game=%.1fx%.1f")
            :format(frame_i, DRAW_FRAMES,
                    geom and geom.avail.w or -1, geom and geom.avail.h or -1,
                    geom and geom.regions.bottom.h or -1,
                    geom and geom.game.w or -1, geom and geom.game.h or -1))
    emu.frameadvance()
    prev_sent_scrub = sent_scrub
  end
end
log(("# drawn: %d frame(s) with a published layout"):format(#drawn))

local samples = {}
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end
local tick = 0
local unsub = frameskip.get_current_frame_frameskip_data():subscribe(function()
  Feed.publish()
  tick = tick + 1

  -- A: everything shown. This is the non-vacuity half -- it establishes that the
  -- lane about to be hidden was there to hide.
  local shown_payload, labels_seen = build(Strip.filters, 0)
  Margin.set_tape(shown_payload)
  Margin.tick(nil)
  local shown_tape = margin.publishedtape("bottom", 8)

  -- B: the SAME tick with one lane unticked, through the strip's own filter.
  local n_hidden = Margin.hidden_count(labels_seen, HIDDEN_SET, KEY_OF)
  local hide_payload = build({ hide = Margin.hide_filter(HIDDEN_SET, KEY_OF),
                               hide_empty = true }, n_hidden, HIDDEN_SET)
  Margin.set_tape(hide_payload)
  Margin.tick(nil)
  local hide_tape = margin.publishedtape("bottom", 8)

  -- Leave the unfiltered tape published, so the band shows the fuller picture
  -- if anything looks at it. NOTHING IS DRAWN DURING A ROLLOUT (see the DRAWN
  -- phase above), so this is bookkeeping rather than a display decision.
  Margin.set_tape(shown_payload)
  Margin.tick(nil)

  local function count_kind(t, kind)
    local n = 0
    for _, c in ipairs((t and t.cells) or {}) do
      if c.kind == kind then n = n + 1 end
    end
    return n
  end
  local shapes = {}
  for _, c in ipairs((shown_tape and shown_tape.cells) or {}) do
    shapes[c.shape] = (shapes[c.shape] or 0) + 1
  end

  samples[#samples + 1] = {
    cells        = shown_tape and shown_tape.count or 0,
    dropped      = shown_tape and shown_tape.dropped or 0,
    shape_span   = shapes.span or 0,
    shape_full   = shapes["full"] or 0,
    shape_event  = shapes.event or 0,
    kind_shown   = count_kind(shown_tape, HIDE_KIND),
    kind_hidden  = count_kind(hide_tape, HIDE_KIND),
    hidden_said  = hide_tape and hide_tape.hidden or 0,
    n_hidden     = n_hidden,
  }
end)

rec:start()
local r = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()
if unsub then unsub() end

log(("# rollout: %s, %d tick(s) sampled"):format(tostring(r and r.ok), #samples))


-- ------------------------------------------------------------ non-vacuity --

local with_cells, with_both, with_events = 0, 0, 0
for _, s in ipairs(samples) do
  if s.cells > 0 then with_cells = with_cells + 1 end
  if s.shape_span > 0 and s.shape_full > 0 then with_both = with_both + 1 end
  if s.shape_event > 0 then with_events = with_events + 1 end
end
log(("# tape: %d tick(s) with cells, %d with a span AND a full, %d with an event")
    :format(with_cells, with_both, with_events))
Dev.check(run, with_cells >= 30,
  ("non-vacuity: ticks with a published tape carrying cells (%d)"):format(with_cells))
Dev.check(run, with_both >= 20,
  ("non-vacuity: ticks carrying a `span` AND a `full` cell (%d)"):format(with_both))

-- --------------------------------------------------------- the band's cost --

local geom = nil
for i = #drawn, 1, -1 do if drawn[i].geom then geom = drawn[i].geom; break end end
Dev.check(run, geom ~= nil, "the shell published a layout to measure")
if geom then
  local band = geom.regions and geom.regions.bottom or nil
  local av, gm = geom.avail, geom.game
  log(("# band: bottom %s h=%.1f, tape reserves %.1f (chips %.1f)")
      :format(tostring(band and band.shown), band and band.h or -1,
              ML.tape_px(), (band and band.h or 0) - ML.tape_px()))
  log(("# game: %.1fx%.1f in avail %.1fx%.1f"):format(gm.w, gm.h, av.w, av.h))

  -- WHAT THE TAPE COST THE GAME, measured rather than asserted. The same
  -- layout is recomputed through the pure module with the tape's height removed
  -- from the bottom band; the difference in the game rect IS the cost.
  local aspect = ML.GAME_W / ML.GAME_H
  local function game_h_with(bottom_px)
    local L = ML.compute{
      avail_w = av.w, avail_h = av.h, aspect = aspect,
      want = { left = geom.regions.left.w, right = geom.regions.right.w,
               top = geom.regions.top.h, bottom = bottom_px },
      allow_shrink = true,
    }
    return L.game.h, L.game.w
  end
  local h_with = game_h_with(band and band.h or 0)
  local h_without = game_h_with(math.max((band and band.h or 0) - ML.tape_px(), 0))
  local cost = h_without - h_with
  log(("# cost: the tape's %.0fpx of band cost the game %.1fpx of height "
       .. "(%.1f -> %.1f)"):format(ML.tape_px(), cost, h_without, h_with))
  Dev.check(run, cost >= -0.5,
    ("cost: removing the tape never SHRINKS the game (%.1fpx)"):format(cost))

  -- No shown region may touch the game rect -- MEASURED BY HOW MUCH, not by
  -- ML.overlaps.
  --
  -- `[MEASURED 2026-08-07]` ML.overlaps reported the RIGHT column overlapping
  -- here, and it is an artefact rather than a defect. That predicate carries
  -- ML.EPS = 1e-6, sized for the double-vs-double case its comment describes
  -- (a shared edge reached by two routes, 5.7e-14 out). These numbers arrive
  -- from the SHELL as 32-bit floats: `right.x` is `float(gx + gw)` while this
  -- side recomputes `game.x + game.w` in double, and float spacing at ~718px is
  -- about 6e-5 -- thirty times ML.EPS. So the predicate is right and its
  -- tolerance is for a different comparison.
  --
  -- Measuring the depth instead keeps the check able to fail on anything that
  -- matters: 0.5px is the same tolerance the mirror comparison uses, it is half
  -- a pixel of a HUD, and a real overlap is whole columns.
  local overlaps, worst, worst_key = 0, 0, nil
  for _, key in ipairs({ "top", "bottom", "left", "right" }) do
    local rg = geom.regions[key]
    if rg and rg.shown then
      local dx = math.min(rg.x + rg.w, gm.x + gm.w) - math.max(rg.x, gm.x)
      local dy = math.min(rg.y + rg.h, gm.y + gm.h) - math.max(rg.y, gm.y)
      local depth = (dx > 0 and dy > 0) and math.min(dx, dy) or 0
      if depth > worst then worst, worst_key = depth, key end
      if depth > 0.5 then
        overlaps = overlaps + 1
        log(("  %s overlaps the game rect by %.4fpx"):format(key, depth))
      end
    end
  end
  log(("# overlap: deepest shown-region intrusion into the game rect %.6fpx (%s)")
      :format(worst, worst_key or "none"))
  Dev.check(run, overlaps == 0,
    ("overlap: shown regions intersecting the game rect by more than 0.5px (%d)")
    :format(overlaps))
end

-- ------------------------------------------------------------- the mirror --

local compared, bad, whole_px = 0, 0, 0
local first_bad = nil
for _, s in ipairs(drawn) do
  local d, c = s.drawn, s.first_cell
  if d and d.first and c then
    compared = compared + 1
    if d.centre_x == math.floor(d.centre_x) then whole_px = whole_px + 1 end
    -- Predict the SAME rectangle from the pure module. The track is derived
    -- from the region's width, not from what the renderer reported, so the two
    -- sides are independent -- reusing d.track_x would compare the drawing
    -- against itself.
    local band = s.geom.regions.bottom
    local tr = ML.tape_track(band.w)
    local want_rect = ML.tape_cell_rect(c, tr, d.tape_y)
    local got = { x1 = d.first.x1 - d.origin_x, y1 = d.first.y1 - d.origin_y,
                  x2 = d.first.x2 - d.origin_x, y2 = d.first.y2 - d.origin_y }
    for _, f in ipairs({ "x1", "y1", "x2", "y2" }) do
      if math.abs(got[f] - want_rect[f]) > 0.5 then
        bad = bad + 1
        first_bad = first_bad or ("first.%s: drawn %.1f vs tape_cell_rect() %.1f "
          .. "(from=%d to=%d row=%d shape=%s)")
          :format(f, got[f], want_rect[f], c.from, c.to, c.row or 0, c.shape)
      end
    end
  end
end
log(("# mirror: %d tick(s) compared, %d field(s) disagreeing"):format(compared, bad))
if first_bad then log("  " .. first_bad) end
Dev.check(run, compared >= 20,
  ("non-vacuity: frames with both a drawn cell and its payload (%d)"):format(compared))
Dev.check(run, bad == 0,
  ("mirror: drawn cells disagreeing with tape_cell_rect() by >0.5px (%d)"):format(bad))
Dev.check(run, compared > 0 and whole_px == compared,
  ("mirror: the playhead sat on a whole pixel on every tick (%d/%d)")
  :format(whole_px, compared))

-- -------------------------------------------------------------- the scrub --
--
-- Two halves, and the second is the one that can catch a lie. With a row
-- published the ribbon must draw exactly it; with NO row published it must draw
-- nothing at all, because 0 is `unknown` and a shell that fills in a default is
-- promising reachability nobody claimed.

local sc_sent, sc_drawn, sc_withheld, sc_ghost = 0, 0, 0, 0
local sc_roundtrip_bad, sc_first_bad = 0, nil
local sc_rt_at, sc_rt_why = {}, nil
local sc_shape, sc_first, sc_pad = nil, nil, 0
local sc_ticks_bad, sc_geom_bad, sc_store_bad = 0, 0, 0
local sc_ghost_at, sc_store_at = {}, {}
for _, s in ipairs(drawn) do
  local d = s.drawn
  -- THE STORE, ON ITS OWN CLOCK, AND BOTH OF ITS CHECKS BELONG HERE. Both
  -- operands are synchronous: `sent_scrub` is what this frame published and
  -- `stored` was read immediately after it, before any advance. So this half
  -- needs no allowance for the draw lag -- and it must NOT borrow the drawing's
  -- gate. It did, for one revision, and produced exactly one spurious failure on
  -- the boundary frame: `drew_from` is truthy there (the previous frame
  -- published) while the store legitimately holds nothing (this frame did not).
  -- Same off-by-one as the ghost, one layer up.
  if s.sent_scrub then
    -- THE ROUND TRIP, in the model's own codes, and it NAMES the difference.
    -- A count with no identity cannot be acted on cold, and this is the check
    -- that is supposed to accuse MarginTapeSetScrub specifically.
    local st = s.stored and s.stored.scrub or nil
    local why = nil
    if st == nil then
      why = "the store held no scrub row at all"
    elseif st.from ~= SCRUB_FROM then
      why = ("from = %d, sent %d"):format(st.from, SCRUB_FROM)
    elseif #(st.states or {}) ~= #SCRUB_STATES then
      why = ("%d state(s), sent %d"):format(#(st.states or {}), #SCRUB_STATES)
    else
      for i = 1, #SCRUB_STATES do
        if st.states[i] ~= SCRUB_STATES[i] then
          why = ("states[%d] = %d (%s), sent %d (%s), at tick offset %d")
                :format(i, st.states[i], Margin.SCRUB_NAME[st.states[i]] or "?",
                        SCRUB_STATES[i], Margin.SCRUB_NAME[SCRUB_STATES[i]] or "?",
                        SCRUB_FROM + i - 1)
          break
        end
      end
    end
    if why then
      sc_roundtrip_bad = sc_roundtrip_bad + 1
      sc_rt_at[#sc_rt_at + 1] = s.frame
      sc_rt_why = sc_rt_why or ("frame %d: %s"):format(s.frame, why)
    end
  elseif s.stored and s.stored.scrub then
    -- A row on a frame that published none accuses MarginTapeSetScrub and
    -- nothing else -- no draw pass can have run between the two reads.
    sc_store_bad = sc_store_bad + 1
    sc_store_at[#sc_store_at + 1] = s.frame
  end

  -- THE DRAWING, on ITS clock: what is on screen now came from the PREVIOUS
  -- publication, so it is judged against `drew_from`.
  if s.drew_from then
    sc_sent = sc_sent + 1

    -- WHAT WAS DRAWN FROM IT.
    local g = d and d.scrub or nil
    if g then
      sc_drawn = sc_drawn + 1
      sc_shape = sc_shape or ("from=%d count=%d runs=%d"):format(g.from, g.count, g.runs)
      if not (g.from == SCRUB_FROM and g.count == #SCRUB_STATES
              and g.runs == SCRUB_WANT_RUNS
              and g.ticks.gone == SCRUB_WANT_TICKS.gone
              and g.ticks.unknown == SCRUB_WANT_TICKS.unknown
              and g.ticks.near == SCRUB_WANT_TICKS.near
              and g.ticks.landable == SCRUB_WANT_TICKS.landable) then
        sc_ticks_bad = sc_ticks_bad + 1
      end

      -- (c) THE FIRST PAINTED RUN, placed by the tape's own rule. The track is
      -- derived from the band width through the pure module, never from what the
      -- renderer reported -- reusing d.track_x would compare the drawing against
      -- itself.
      local band = s.geom.regions.bottom
      local tr = ML.tape_track(band.w)
      local px = ML.TAPE.px_per_tick
      if g.first then
        local want_x1 = tr.centre + SCRUB_FROM * px
        local want_w  = SCRUB_RUNS[1].n * px
        local got_x1  = g.first.x1 - d.origin_x
        local got_w   = g.first.x2 - g.first.x1
        sc_first = sc_first or
          ("first painted run off=%d state=%s x1=%.1f width=%.1fpx")
          :format(g.first.off, g.first.state, got_x1, got_w)
        if g.first.state ~= SCRUB_RUNS[1].state or g.first.off ~= SCRUB_FROM
           or math.abs(got_x1 - want_x1) > 0.5 or math.abs(got_w - want_w) > 0.5 then
          sc_first_bad = sc_first_bad or
            ("first run: drawn %s@%d x1=%.1f w=%.1f vs expected %s@%d x1=%.1f w=%.1f")
            :format(g.first.state, g.first.off, got_x1, got_w,
                    SCRUB_RUNS[1].state, SCRUB_FROM, want_x1, want_w)
        end
      else
        sc_first_bad = sc_first_bad or "no painted run at all, with 21 non-unknown ticks published"
      end

      -- (d) IT COSTS THE GAME NOTHING. The ribbon is allowed exactly the tape's
      -- own `pad_y` above the first lane block -- reserved space the tape has
      -- never drawn in -- so the band's height, and the game rect under it, are
      -- unchanged by this feature. Leaving that pad means it is overlapping a
      -- lane, and the fix is the renderer's, not this number's.
      local y1 = g.y1 - d.origin_y
      local y2 = g.y2 - d.origin_y
      sc_pad = math.max(sc_pad, y2 - d.tape_y)
      if not (y1 >= d.tape_y - 0.5 and y2 <= d.tape_y + ML.TAPE.pad_y + 0.5 and y2 > y1) then
        sc_geom_bad = sc_geom_bad + 1
      end
    end
  elseif d then
    -- THE CONTROL: the publication this drawing came from carried no scrub row,
    -- so there must be no ribbon on screen.
    sc_withheld = sc_withheld + 1
    if d.scrub then
      sc_ghost = sc_ghost + 1
      sc_ghost_at[#sc_ghost_at + 1] = s.frame
    end
  end
end

log(("# scrub: published on %d frame(s), drawn on %d; withheld on %d, drawn on %d%s")
    :format(sc_sent, sc_drawn, sc_withheld, sc_ghost,
            #sc_ghost_at > 0 and (" at frame " .. table.concat(sc_ghost_at, ",")) or ""))
log(("# scrub: withheld frames whose STORE still held a row: %d%s (read before "
     .. "any advance, so this accuses the store and not the renderer)")
    :format(sc_store_bad,
            #sc_store_at > 0 and (" at frame " .. table.concat(sc_store_at, ",")) or ""))
log(("# scrub: publications whose STORED row differed from the one sent: %d%s")
    :format(sc_roundtrip_bad,
            #sc_rt_at > 0 and (" at frame " .. table.concat(sc_rt_at, ",")) or ""))
if sc_rt_why then log("  " .. sc_rt_why) end
if sc_shape then
  log(("# scrub: %s  [pinned from=%d count=%d runs=%d]")
      :format(sc_shape, SCRUB_FROM, #SCRUB_STATES, SCRUB_WANT_RUNS))
  log(("#        ticks gone=%d unknown=%d near=%d landable=%d  [pinned]")
      :format(SCRUB_WANT_TICKS.gone, SCRUB_WANT_TICKS.unknown,
              SCRUB_WANT_TICKS.near, SCRUB_WANT_TICKS.landable))
  log(("# scrub: %s  [pinned off=%d state=%s width=%.1fpx]")
      :format(sc_first or "NO painted run", SCRUB_FROM, SCRUB_RUNS[1].state,
              SCRUB_RUNS[1].n * ML.TAPE.px_per_tick))
  log(("# scrub: ribbon reaches %.1fpx into the tape's %dpx top pad")
      :format(sc_pad, ML.TAPE.pad_y))
end
if sc_first_bad then log("  " .. sc_first_bad) end

if TAPE_MODE == "full" then
  Dev.check(run, sc_drawn >= 10,
    ("non-vacuity: frames where a published scrub row was actually DRAWN (%d)")
    :format(sc_drawn))
  Dev.check(run, sc_withheld >= 5,
    ("non-vacuity: frames drawn with NO scrub row published, so the control "
     .. "half is real (%d)"):format(sc_withheld))
else
  log(("# scrub: TAPE_MODE=%s publishes no scrub row, so the scrub half is not "
       .. "checked this run"):format(TAPE_MODE))
end
Dev.check(run, sc_store_bad == 0,
  ("scrub: withheld frames whose STORE still held a row (%d) -- non-zero means "
   .. "MarginTapeSetScrub is not clearing, which is a fault no renderer can fix")
  :format(sc_store_bad))
Dev.check(run, sc_ghost == 0,
  ("scrub: frames that drew a ribbon with NOTHING published (%d) -- non-zero "
   .. "means the shell invents reachability"):format(sc_ghost))
Dev.check(run, sc_roundtrip_bad == 0,
  ("scrub: publications whose stored row differed from the one sent (%d)")
  :format(sc_roundtrip_bad))
Dev.check(run, sc_ticks_bad == 0,
  ("scrub: frames whose painted tick tally differed from the fixture (%d)")
  :format(sc_ticks_bad))
Dev.check(run, sc_first_bad == nil,
  "scrub: the first painted run is where centre + off*px_per_tick puts it")
Dev.check(run, sc_geom_bad == 0,
  ("scrub: frames where the ribbon left the tape's top pad (%d) -- it must cost "
   .. "the game no height"):format(sc_geom_bad))

-- ------------------------------------------------------------- the filter --

local had_kind, removed, said = 0, 0, 0
for _, s in ipairs(samples) do
  if s.kind_shown > 0 then
    had_kind = had_kind + 1
    if s.kind_hidden == 0 then removed = removed + 1 end
    if s.hidden_said > 0 then said = said + 1 end
  end
end
log(("# filter: '%s' was on the tape on %d tick(s); removed on %d; counted on %d")
    :format(HIDE_KIND, had_kind, removed, said))
Dev.check(run, had_kind >= 10,
  ("non-vacuity: '%s' was actually present to be hidden (%d tick(s))")
  :format(HIDE_KIND, had_kind))
Dev.check(run, had_kind > 0 and removed == had_kind,
  ("filter: every tick that had '%s' lost it when the lane was unticked (%d/%d)")
  :format(HIDE_KIND, removed, had_kind))
Dev.check(run, had_kind > 0 and said == had_kind,
  ("filter: the tape SAID what it hid on every such tick (%d/%d) -- a silent "
   .. "omission is the failure this whole check is for"):format(said, had_kind))

-- The renderer's own cross-check on the publisher. Only meaningful when a lane
-- is hidden in the shell, and it says which case it was rather than passing
-- quietly either way.
local unfiltered = 0
for _, s in ipairs(drawn) do
  if s.drawn then unfiltered = unfiltered + (s.drawn.unfiltered or 0) end
end
if shell_hidden_n > 0 then
  local names = {}
  for k in pairs(shell_hidden) do names[#names + 1] = k end
  table.sort(names)
  log(("# shell: %d lane(s) hidden in the Input Viewer (%s)")
      :format(shell_hidden_n, table.concat(names, ", ")))
  Dev.check(run, unfiltered == 0,
    ("shell: cells of a hidden kind published anyway (%d) -- non-zero means the "
     .. "checkbox is not reaching the strip"):format(unfiltered))
else
  log("# shell: no lane hidden in the Input Viewer, so the checkbox half is "
      .. "photograph-only this run (see the header)")
end

Margin.set_tape(nil)
Dev.finish(run)
