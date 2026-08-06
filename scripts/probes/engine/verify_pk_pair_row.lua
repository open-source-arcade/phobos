--[[
  verify_pk_pair_row -- what does the margin input display ACTUALLY draw when a
  punch and a kick are held at the same time?

  WHY THIS EXISTS. The complaint was "it doesn't look good when you press P + K
  together", and nobody who has worked on this display had seen it. There is no
  combined P+K texture -- the set is six separate buttons -- so such a row must
  render as two adjacent icons, but whether it looked wrong from overlap,
  spacing, wrapping or colour was unknown, and guessing at the cause of an
  unreproduced visual defect is how the last one in this file's neighbourhood
  cost a day. So: press it, publish what was drawn, check the geometry, and
  HOLD THE FRAME so it can be photographed.

  WHAT THIS CHECKS, and it is only the geometric half. A photograph is the
  other half and this probe cannot take one for you -- see the capture command
  below.

    1. NON-VACUITY. At least MIN_PAIR_ROWS frames on which a published row
       actually carried TWO inline buttons. Zero passes every check below by
       saying nothing, and zero is exactly what a probe that pressed nothing
       looks like.
    2. THE PAIR FITS ITS FIELD. Both icons lie inside the button cell the
       layout reserved (cell_x .. cell_x + cell_w). A pair that overflowed
       would sit on the hold count or outside the gutter.
    3. IT DOES NOT WRAP. Two buttons is under INPUT_INLINE_BUTTONS (3), so a
       pair must cost one line. A wrapped pair would be the row growing to two
       lines for an input a hand makes constantly.
    4. BOTH COLUMNS. P1 and P2 are driven, so the mirrored column is checked
       too -- under mirroring the FIRST icon drawn is at the field's far end,
       which is the asymmetry a P1-only check would miss.

  THE MEASUREMENT IS THE RENDERER'S OWN. `margin.layout().rows[region]` carries
  the x co-ordinates the draw calls were handed, captured at the call site
  (MarginRowGrid, margin_publish.h). This side predicts nothing except from
  MarginLayout's pinned button width -- so a disagreement is the drawing being
  wrong, not two copies of one computation.

  IT NEEDS A BUILD THAT PUBLISHES `rows`. If `margin.layout().rows` is absent
  the probe FAILS with that as the reason rather than passing on an empty
  sample -- an older shell would otherwise read as "no pair was ever drawn".

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_pk_pair_row.lua \
      --log verify_pk_pair_row.log \
      --marker VERIFY_PK_PAIR_ROW_DONE --timeout 240

  AND TO PHOTOGRAPH IT, which is the half that answers the actual complaint.
  VSAV_HOLD keeps the P+K cycle running for ~40s after the checks, so a capture
  lands on a live moment rather than in the gap between two:

    VSAV_HOLD=1 lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_pk_pair_row.lua \
      --log verify_pk_pair_row.log \
      --marker VERIFY_PK_PAIR_ROW_DONE --timeout 300 \
      --setup 'sleep 25; lemalta --display :3 screenshot --which canvas ~/Documents/screencaps4claude/pk-pair.png'

  `--which canvas` is load-bearing: the default `--which game` does not
  composite the ImGui shell, and returns a bare game frame with no margins in
  it at all -- which reads exactly like the margins being off.

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it. A --log carrying any other
  directory points the poller at a file nothing writes and reports a HANG on a
  run that succeeded.

  A PASS looks like:

    non-vacuity: N >= 20 frames where a row drew TWO inline buttons
    pairs: saw a pair on BOTH a mirrored and an unmirrored column
    fit: 0 pairs drawn outside the button cell they were laid out in
    wrap: 0 two-button rows that wrapped to a second line
    VERIFY_PK_PAIR_ROW_DONE ok=true

  A WRONG result is recognisable as one:
    - "0 frames where a row drew TWO inline buttons" is a FAILURE. Either the
      pads pressed nothing (check the `# keys:` line names six real keys), or
      the margins are off, or the ring is not recording. Every other check
      would be vacuous.
    - a pair outside its cell NAMES the region, the span drawn and the cell it
      should have been inside -- e.g. `right: pair spans 18.0..64.0, cell is
      22.0..92.0`. That is the button field and the button drawing having
      drifted, and it is the shape a P+K pair would show first because it is
      the widest thing that still fits inline.
    - a wrapped two-button row means inline_cap has fallen to 1, i.e. the
      column is being drawn narrower than MarginLayout.columns() thinks.

  `[MEASURED]` see the SUMMARY in the log this writes.
]]

local Dev          = require('scripts.dev.harness')
local MarginLayout = require('scripts.ui.margin-layout')
local JoypadKeys   = require('scripts.utilities.joypad-keys')

-- How many pair-rows must be seen before anything below counts as evidence.
local MIN_PAIR_ROWS = 20
-- Half a pixel, the same tolerance and for the same reason as
-- verify_margin_geometry: MarginGeometry publishes float, this side is double.
local TOL_PX = 0.5

local run = Dev.begin{
  title = "a punch and a kick held together, as the margin draws it",
  log = 'verify_pk_pair_row.log',
  marker = 'VERIFY_PK_PAIR_ROW_DONE',
  savestate = 'morrigan',
  require = { in_match = true, inputs = true, input_player = 1 },
}
if not run then return end
local log = run.log

if type(margin) ~= 'table' or not margin.layout then
  Dev.check(run, false, "this build exposes margin.layout()")
  Dev.finish(run); return
end

-- BOTH PADS. The harness resolves keys for ONE player; the mirrored column is
-- where the interesting half of this is, so P2's are resolved the same way
-- through the same module rather than by typing key names, which is the
-- mistake that produced a probe that pressed nothing for 180 frames.
local K1 = run.keys or {}
local K2 = JoypadKeys.discover(log, 2)

local PAIRS = { { 'lp', 'lk' }, { 'mp', 'mk' }, { 'hp', 'hk' } }

local missing = {}
for _, pair in ipairs(PAIRS) do
  for _, role in ipairs(pair) do
    if not K1[role] then missing[#missing + 1] = 'P1 ' .. role end
    if not K2[role] then missing[#missing + 1] = 'P2 ' .. role end
  end
end
log("# keys: P1 " .. tostring(K1.lp) .. " / " .. tostring(K1.lk)
    .. "   P2 " .. tostring(K2.lp) .. " / " .. tostring(K2.lk))
if #missing > 0 then
  Dev.check(run, false, "every P/K key resolved (missing: "
    .. table.concat(missing, ', ') .. ")")
  Dev.finish(run); return
end

-- The pressed set for one frame of the cycle. HELD then RELEASED rather than
-- held forever: a released stretch starts a NEW ring entry, so the column
-- fills with repeated pair rows instead of one row with a growing hold count --
-- which is both a better photograph and more samples for the checks.
local HOLD_F, REST_F = 14, 8
local CYCLE = HOLD_F + REST_F
local function press_for(frame)
  local pair = PAIRS[(math.floor(frame / CYCLE) % #PAIRS) + 1]
  local set = {}
  if (frame % CYCLE) < HOLD_F then
    set[K1[pair[1]]] = true; set[K1[pair[2]]] = true
    set[K2[pair[1]]] = true; set[K2[pair[2]]] = true
  end
  return set
end

local BTN_PX  = MarginLayout.METRICS.btn_px
local ICON_GAP = MarginLayout.METRICS.icon_gap_px

-- The span two inline icons occupy, from the ONE x the renderer published.
--
-- Mirroring is why this is a function rather than an addition: `btn_x` is the
-- FIRST icon drawn, and a mirrored row reflects each icon individually, so the
-- first one lands at the field's far end and the run extends BACKWARDS from it.
-- Getting that backwards would make every mirrored pair look like it left the
-- column, which is a failure that points at the wrong thing.
local function pair_span(rg)
  if rg.mirrored then
    return rg.btn_x - (BTN_PX + ICON_GAP), rg.btn_x + BTN_PX
  end
  return rg.btn_x, rg.btn_x + 2 * BTN_PX + ICON_GAP
end

local samples, pair_rows = 0, 0
local saw_mirrored, saw_unmirrored = false, false
local outside, wrapped = {}, {}
local no_rows_field = false
local MAX_REPORTED = 6
local function push(list, fmt, ...)
  if #list >= MAX_REPORTED then return end
  list[#list + 1] = string.format(fmt, ...)
end

local function observe()
  local g = margin.layout()
  if type(g) ~= 'table' then return end
  samples = samples + 1
  if type(g.rows) ~= 'table' then no_rows_field = true; return end

  for _, region in ipairs({ 'left', 'right' }) do
    local rg = g.rows[region]
    -- PRESENCE IS ABSENCE, and getting this wrong made this probe unable to
    -- pass. margin.layout() OMITS a field that was not drawn rather than
    -- publishing a has_* flag beside it (lua_margin.cpp: "Fields for things
    -- that were not drawn ... are absent"), so `rg.has_btn` is nil on every
    -- row that ever existed -- and gating on it is a check that cannot
    -- succeed, which reads exactly like the feature being broken. Test the
    -- co-ordinate itself.
    --
    -- n_inline == 2 is the whole point: a punch AND a kick, both drawn on the
    -- first line. Any other count is some other row and says nothing here.
    if rg and rg.n_inline == 2 and rg.btn_x and rg.cell_x then
      pair_rows = pair_rows + 1
      if rg.mirrored then saw_mirrored = true else saw_unmirrored = true end

      local lo, hi = pair_span(rg)
      local cell_lo, cell_hi = rg.cell_x, rg.cell_x + rg.cell_w
      if lo + TOL_PX < cell_lo or hi - TOL_PX > cell_hi then
        push(outside, "%s: pair spans %.1f..%.1f, cell is %.1f..%.1f",
             region, lo, hi, cell_lo, cell_hi)
      end
      if rg.wrap_x then
        push(wrapped, "%s: a two-button row wrapped (first wrapped icon at %.1f)",
             region, rg.wrap_x)
      end
    end
  end
end

-- 150 rather than 240. Six full pair cycles is already ~90 held frames, which
-- is four times MIN_PAIR_ROWS, and a shorter loop spends less time exposed to
-- the emulator's mid-run stall (characterised in verify_margin_geometry.lua's
-- header -- it is below this probe and not a defect in it).
local FRAMES = 150
log(("# driving %d frames of P+K pairs on both pads"):format(FRAMES))
for f = 1, FRAMES do
  pcall(joypad.set, press_for(f))
  emu.frameadvance()
  observe()
  -- PROGRESS, so a stall is recognisable AS a stall. Without it the last line
  -- in the log is the setup line, and a halted emulator reads identically to a
  -- probe that hung before its loop -- which is the more expensive diagnosis
  -- because it points at this file.
  if f % 30 == 0 then
    log(("# frame %d/%d, %d pair rows so far"):format(f, FRAMES, pair_rows))
  end
end
log(("# %d frames sampled, %d pair rows seen"):format(samples, pair_rows))

Dev.check(run, not no_rows_field,
  "this build publishes margin.layout().rows -- without it nothing below is "
  .. "measured, and an empty sample would read as 'no pair was ever drawn'")

Dev.check(run, pair_rows >= MIN_PAIR_ROWS,
  ("non-vacuity: %d >= %d frames where a row drew TWO inline buttons")
    :format(pair_rows, MIN_PAIR_ROWS))

Dev.check(run, saw_mirrored and saw_unmirrored,
  ("pairs: saw a pair on BOTH a mirrored and an unmirrored column "
   .. "(mirrored=%s unmirrored=%s)"):format(tostring(saw_mirrored),
                                            tostring(saw_unmirrored)))

Dev.check(run, #outside == 0,
  ("fit: %d pairs drawn outside the button cell they were laid out in")
    :format(#outside))
for _, line in ipairs(outside) do log("#     " .. line) end

Dev.check(run, #wrapped == 0,
  ("wrap: %d two-button rows that wrapped to a second line"):format(#wrapped))
for _, line in ipairs(wrapped) do log("#     " .. line) end

-- ---------------------------------------------------------------------
-- Hold, so the thing being complained about can be photographed
-- ---------------------------------------------------------------------
--
-- The marker goes out AFTER this, as in the other hold rigs: `lemalta test`
-- polls the log and tears the run down the moment it appears, so emitting it
-- before the hold leaves nothing to photograph. ~240 frames at speed 0 is about
-- four seconds and no `sleep` can be timed against it.
if os.getenv("VSAV_HOLD") then
  log("# holding: P+K cycling for ~40s -- capture during this window")
  for f = 1, 60 * 40 do
    pcall(joypad.set, press_for(f))
    Dev.hold(run)
    emu.frameadvance()
  end
end

Dev.finish(run)
