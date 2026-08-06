--[[
  Find the transient that made css_make_savestate think it had already arrived.

  css_cursor_watch proved the cursor is completely stable once CSS is up --
  0 changes across 720 frames with nothing pressed. But css_make_savestate read
  slot 0x01 in its to_css phase and 0x05 on the very next frame, concluding it
  had reached the target "after 0 taps". Both cannot be true of the same steady
  address, so the odd read must land in the one window css_cursor_watch does not
  sample: the frames right around on_css() first becoming true. That probe
  starts recording AFTER the transition; this one records straight through it.

  Logs every frame rather than bucketing, because a single-frame glitch is
  exactly what is being hunted and any aggregation would hide it.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_transient.lua \
      --log css_transient.log --marker CSS_TRANSIENT_DONE --timeout 260

  Log lands at scripts/probes/css/css_transient.log.

  THREE Dev.checks: "recorded at least one cursor value" (the non-vacuity
  check -- 0 distinct values means the registerafter hook never sampled and
  every line below it is empty), "on_css() became true during the window"
  (the transition happened at all), and "#vals == 1", which is the hypothesis
  under test.

  EXPECT ONE FAILURE, AND IT IS THE ANSWER: SUMMARY: 2 passed, 1 failed. The
  failing line is the third check. THE COMMITTED LOG DISAGREES WITH THE PROSE
  ABOVE and the log wins -- the prose expects to catch a single-frame glitch
  inside CSS, and no such glitch was found.

  [MEASURED] dev-scripts/css_transient.log, 2026-07-26, P1=Demitri
  P2=Morrigan. That log predates the move of these probes out of dev-scripts/
  and is gitignored, so it may not be on your disk. It recorded exactly two
  distinct states across the 420-frame window:

    f61    on_css=false P1cur=0x00 P2cur=0x00
    f164   on_css=true  P1cur=0x01 P2cur=0x05
    0x00 seen on 103 frame(s) / 0x01 seen on 317 frame(s)

  So the cursor takes two values, but not because it flickers: 0x00 is what
  the byte reads while the match is still tearing down, and 0x01 is the
  settled CSS value. on_css() first went true at f164 with P1cur ALREADY 0x01
  -- the cursors hold their final slots by the time the predicate flips.
  That is the finding css_pick_both.lua's `to_css` phase is built on, and the
  0x01 -> 0x05 jump css_make_savestate hit is NOT reproduced here.

  BECAUSE OF THAT, THIS CHECK IS MIS-SCOPED and cannot be made to pass. It
  counts distinct values from frame 61 -- before CSS exists -- so the pre-CSS
  0x00 is always in the tally and #vals can essentially never be 1. Scoping
  the tally to frames where on_css() is true is what would turn it into a real
  transient detector. Left as-is deliberately: the FAIL line is the record of
  what was measured, and rewriting the check to pass would erase it.

  FAIL LOOKS LIKE (i.e. a result that is genuinely wrong, not the expected
  FAIL above): three or more distinct P1 cursor values, or any change of state
  logged AFTER the `on_css() first true` line -- either would be the real
  intra-CSS transient this run went looking for and did not find. Also wrong:
  `on_css() became true during the window` failing, which means
  RETURN_TO_CSS_TRIGGER did not land and the whole window is in-match noise.
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "cursor across the CSS transition, frame by frame",
  log = "css_transient.log",
  marker = "CSS_TRANSIENT_DONE",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local CUR = MemoryMap.Player.CHAR_SEL_CURSOR

local function p1cur() return memory.readbyte(P1 + CUR) end
local function p2cur() return memory.readbyte(P2 + CUR) end

local TRIGGER_AT = 60
local WATCH_FOR  = 420

local triggered, first_css_frame = false, nil
local rows, distinct_p1 = {}, {}
local prev = nil

emu.registerafter(function()
  run.frame = run.frame + 1
  Dev.release_all()

  if run.frame == TRIGGER_AT then
    log("# forcing return to character select; recording every frame from here")
    memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
    triggered = true
    return
  end
  if not triggered then return end

  local css, a, b = GamePhase.on_css(), p1cur(), p2cur()
  distinct_p1[a] = (distinct_p1[a] or 0) + 1

  if css and not first_css_frame then
    first_css_frame = run.frame
    log(string.format("# on_css() first true at frame %d (P1cur=0x%02X P2cur=0x%02X)",
        run.frame, a, b))
  end

  -- Record only where something CHANGES, so the log is the transition itself
  -- rather than hundreds of identical lines.
  local key = string.format("%s/%02X/%02X", tostring(css), a, b)
  if key ~= prev then
    rows[#rows + 1] = string.format("#   f%-5d on_css=%-5s P1cur=0x%02X P2cur=0x%02X",
      run.frame, tostring(css), a, b)
    prev = key
  end

  if triggered and run.frame >= TRIGGER_AT + WATCH_FOR then
    log("# --- every distinct state, in order ---")
    for _, r in ipairs(rows) do log(r) end

    log("# --- P1 cursor values seen, with frame counts ---")
    local vals = {}
    for v in pairs(distinct_p1) do vals[#vals + 1] = v end
    table.sort(vals)
    for _, v in ipairs(vals) do
      log(string.format("#   0x%02X seen on %d frame(s)", v, distinct_p1[v]))
    end

    Dev.check(run, #vals >= 1, "recorded at least one cursor value")
    Dev.check(run, first_css_frame ~= nil, "on_css() became true during the window")
    -- The question this run exists to answer.
    Dev.check(run, #vals == 1,
      string.format("P1 cursor took exactly ONE value across the transition "
                    .. "(saw %d) -- more means a real transient", #vals))
    Dev.finish(run)
    emu.registerafter(nil)
  end
end)
