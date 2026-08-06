--[[
  Hold a knockdown on screen long enough to photograph it.

  WHY THIS EXISTS. The in-game strip draws with gui.hires*, which goes straight
  into the D3D9 backbuffer -- not into any CPU-side buffer Lua can read back.
  gui.gdscreenshot() and MakeScreenShot() both capture the GAME frame, so
  neither can see the overlay, and gui.savescreenshot() is a stub besides.

  What CAN see it is an X11 window grab, which is what `lemalta screenshot`
  does. The only problem is time: the downed machine runs 48 ticks -- under a
  second -- so there is nothing to aim at.

  So this pins it. It drives a real knockdown, snapshots the moment P1 is on the
  ground, and then reloads that snapshot every frame. The game keeps running
  frames (so the overlay keeps being drawn) while the state never advances, and
  the strip sits there showing the same projection until the run is killed.

  PLAYGROUND, not a check: it asserts nothing and produces no artifact of its
  own. The evidence is the PNG someone else takes.

    lemalta test --alongside --lua scripts/probes/engine/playground_hold_knockdown.lua \
      --setup 'sleep 15; lemalta screenshot ~/Documents/screencaps4claude/strip.png' \
      --log hold_knockdown.log --marker HOLD_READY --timeout 300

  EXPECT: `SUMMARY: 6 passed, 0 failed` -- AND THAT IS A STAGING REPORT, NOT A
  FINDING. This is a playground: it drives a real knockdown, pins P1 at the
  slide phase and holds it so the strip can be photographed. The downed machine
  runs 48 ticks -- under a second -- so without the pin there is nothing to aim
  a camera at. The evidence is the PNG.

    # P1 substate 10, landed 4
    # holding at LANDED_STATE 6 (slide phase 6), rolled=true
    # lanes published: 2, strip bars: 2, actionable: nil
    # strip placed: surface 380x222  bar x=22..358 y=145..154  label 'P1' at y=132

  CHECK `holding at LANDED_STATE N (slide phase M)` YOURSELF: N MUST EQUAL M.
  The slide-phase search result is deliberately not asserted, so a run that
  never reached the wanted phase holds whatever tick it stopped on and passes
  every check while photographing a different phase than intended. That one is
  on the reader.

  ONE OF THE SIX PASSES CANNOT FAIL -- `Dev.check(run, true, "holding the frame
  -- capture during this window")` is a timestamp, not an assertion. `6 passed`
  is five checked facts and one log line.

  [MEASURED 2026-08-04] `hold_knockdown.log` beside this file (Morrigan): 6
  passed, 0 failed; `LANDED_STATE 6 (slide phase 6)` -- the pin landed where it
  aimed -- `rolled=true`, 2 bars, and the rectangle above.

  FAIL LOOKS LIKE: `P1 reached the downed machine` failing -- the sweep traded
  as a normal hit, the run finishes early with no strip lines at all, and there
  is nothing to photograph. `# lanes published: -1` -- `vsav.publishedlanes`
  returned nothing. A `LANDED_STATE` that differs from the slide phase beside
  it -- passes silently, wrong photograph. Geometry off the surface, or a label
  overlapping the bar it names.

]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Feed      = require 'scripts.state.phase-feed'
local Strip     = require 'scripts.ui.phase-strip'

local run = Dev.begin{
  title = "hold a knockdown on screen so the strip can be photographed",
  log = "hold_knockdown.log", marker = "HOLD_READY",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- The strip normally rides on register-start's hooks; a bare probe has none, so
-- attach both halves here. Publish must run every frame or the panel's
-- staleness window closes and the strip stops being drawn.
Strip.attach()

local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6
local function step(p2set)
  pcall(joypad.set, p2set or {})
  Feed.publish()
  emu.frameadvance()
end

-- Walk P2 in and knock P1 down. Same shape the other knockdown probes use, but
-- with live frames rather than a rollout -- a rollout never draws.
for _ = 1, 40 do step{ [key("P2 " .. (p2_toward == 4 and "Left" or "Right"))] = true } end
for _ = 1, 6  do step{ [key("P2 Down")] = true, [key("P2 Strong Kick")] = true } end

-- P1 ROLLS, unless asked not to. A defender who just lies there produces the
-- get-up chain -- two segments, both pending -- while a roll produces the one
-- worth looking at: a slide RUNNING and a recovery ahead of it, which is what
-- the running/ghosted distinction exists to show.
--
-- The input is the one the wakeup measurements were taken with: hold toward and
-- tap through the knockdown.
local ROLL = (os.getenv("VSAV_HOLD_ROLL") or "1") ~= "0"
local p1_toward = (p2_toward == 4) and "Right" or "Left"
local nrolled = 0
local function rollKeys()
  if not ROLL then return {} end
  nrolled = nrolled + 1
  return { [key("P1 " .. p1_toward)] = true,
           [key("P1 Weak Punch")] = (nrolled % 2 == 0) }
end

local downed = false
for _ = 1, 240 do
  step(rollKeys())
  if memory.readbyte(P1 + P.MOVE_SUBSTATE) == 10 then downed = true; break end
end

log(("# P1 substate %d, landed %d"):format(
  memory.readbyte(P1 + P.MOVE_SUBSTATE), memory.readbyte(P1 + P.LANDED_STATE)))
Dev.check(run, downed, "P1 reached the downed machine")
if not downed then Dev.finish(run); return end

-- HOLD WHERE THERE IS SOMETHING TO SEE: once LANDED_STATE reaches the slide
-- phase, so one segment is running and the next is still ahead. Gated on the
-- state the game publishes rather than "wait N ticks" -- the phase index is
-- per-character, so a fixed count lands somewhere different for each of them.
local dec = require('scripts.state.wakeup-model').decoded_for(
  memory.readbyte(P1 + P.CHAR_ID))
local want_landed = dec and dec.slide_state or nil
local reached = false
for _ = 1, 60 do
  step(rollKeys())
  local l = memory.readbyte(P1 + P.LANDED_STATE)
  if want_landed == nil or l == want_landed then reached = true; break end
end
log(("# holding at LANDED_STATE %d (slide phase %s), rolled=%s")
  :format(memory.readbyte(P1 + P.LANDED_STATE), tostring(want_landed), tostring(ROLL)))
local _ = reached

if gui.hiresresolution then
  local ok, w, h = pcall(gui.hiresresolution)
  log(("# hires surface: %s x %s"):format(tostring(ok and w), tostring(ok and h)))
end

local pub = vsav.publishedlanes and vsav.publishedlanes(0, 8) or nil
local g   = pub and Strip.layout(pub, Strip.filters) or nil
log(("# lanes published: %d, strip bars: %d, actionable: %s")
  :format(pub and #pub.lanes or -1, g and #g.bars or -1,
          pub and pub.actionable and tostring(pub.actionable.frames) or "none"))
Dev.check(run, g ~= nil and #g.bars > 0,
  "the strip has geometry at the moment being held")

Strip.draw()
local L = Strip.last
if L then
  log(("# strip placed: surface %dx%d  bar x=%d..%d y=%d..%d  label %s at y=%s")
    :format(L.W, L.H, L.x, L.x + L.w, L.y, L.y + L.h,
            L.label and ("'" .. L.label .. "'") or "none", tostring(L.text_y)))
  Dev.check(run, L.y + L.h <= L.H and L.y >= 0,
    "the bar is inside the surface vertically")
  Dev.check(run, L.x + L.w <= L.W,
    "the bar is inside the surface horizontally")
  Dev.check(run, (L.text_y == nil) or (L.text_y >= 0 and L.text_y + 11 <= L.y),
    "the label sits ABOVE the bar, clear of it, and on the surface")
end

-- PIN IT. Save here, then reload every frame: frames keep advancing so the
-- overlay keeps being drawn, while the state never moves on.
local slot = "hold_knockdown.fs"
pcall(savestate.save, slot)

-- THE MARKER GOES OUT LAST, and that ordering is the whole trick.
--
-- `lemalta test` polls the log for the marker and tears the run down the moment
-- it appears. Emitting it before the hold killed the emulator instantly -- the
-- run reported three passes and there was nothing left to photograph. So the
-- hold runs first and the marker is what says it has finished.
--
-- The capture therefore comes from `--setup`, which lemalta runs after the
-- harness is up and BEFORE it starts polling:
--
--   lemalta test --alongside --setup 'sleep 15; lemalta screenshot <path>' ...
Dev.check(run, true, "holding the frame -- capture during this window")

for _ = 1, 60 * 45 do              -- ~45 seconds of held frames
  pcall(savestate.load, slot)
  Feed.publish()
  emu.frameadvance()
end

Dev.finish(run)
