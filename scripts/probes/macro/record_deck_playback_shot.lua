--[[
  THE PHOTOGRAPH for the tape deck's `(>)` PLAY and `>->` PLAY FROM keys.

  The deck is DRAWN, and CLAUDE.md's rule for anything drawn is a probe AND a
  photograph: "geometry can be perfectly correct in 0..1 and off the edge in
  pixels". scripts/probes/macro/verify_deck_playback.lua is the probe half and
  proves the mechanism; this is the half that proves the mechanism reaches the
  screen -- the lamps, the two permanent captions, and the row list following a
  playing macro.

  IT IS A `record_` PROBE, NOT A `verify_`: it produces an artifact (a frame on
  :3 for `import` to capture) and asserts only that the deck actually drew.
  What the picture shows is judged by a human looking at it.

  Run (the rig must be EMPTY -- `lemalta status`):

    lemalta test vsavj --alongside \
      --lua scripts/probes/macro/record_deck_playback_shot.lua \
      --log record_deck_playback_shot.log \
      --marker DECK_SHOT_DONE --timeout 300

  ...and WHILE IT RUNS, once the log contains `# HOLDING`, take the picture:

    DISPLAY=:3 import -window root ~/Documents/screencaps4claude/deck-play.png

  `import -window root` rather than `lemalta screenshot --which canvas`: that
  one CROPS silently at this rig size (measured: 712x806 against a 1041x791
  shell, cutting the P2 margin off entirely), and the thing being photographed
  here is a floating window whose edges are the point.

  A SHORT RUN CANNOT BE PHOTOGRAPHED -- ~180 frames at speed 0 is about three
  seconds and no sleep can be timed against it. So this holds for HOLD_FRAMES
  after printing its marker, and it re-arms the playback every REPLAY_EVERY
  frames, so a capture lands on a live moment rather than in the gap between
  two.

  WHAT THE PICTURE MUST SHOW, and a wrong one is recognisable:

    * a window titled TAPE DECK with EIGHT keys: |<  ||  >|  (o)  [ ]  <<
      (>)  >->  -- all the same width. A row of unequal keys means `plate_px`
      is not sizing them from one number.
    * six lamps on one line, the last reading `PLAY nnnn/0060` in blue while a
      replay runs, and `PLAY ----/0060` in grey between replays.
    * TWO permanent caption lines under the keys. If only one is there, a
      caption was defined and left out of `Transport.CAPTIONS`.
    * the row list's `>` cursor sitting on a row that MOVES DOWN as the
      playback runs -- that is `macro.playhead()` reaching the surface.

  A WRONG RESULT: an empty window, or one whose lamp row is wider than the
  captions and pushes the plate out. Both are geometry defects that every
  offline check passes.
]]

local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "the tape deck draws a playback",
  log = "record_deck_playback_shot.log",
  marker = "DECK_SHOT_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local Transport  = require 'scripts.ui.transport'
local ScrubClick = require 'scripts.ui.scrub-click'
local Rows       = require 'scripts.ui.transport-rows'
local joypadKeys = require 'scripts.utilities.joypad-keys'
local k1 = joypadKeys.discover(log, 1)

-- COMPOSED, NOT REPLACED. `imgui.register` is a single slot and a second call
-- anywhere REPLACES the first, so the deck takes the previous tenant as an
-- argument and calls it first -- exactly what scripts/hooks/register-start.lua:162
-- does. Doing it any other way here would photograph a deck drawn without the
-- click path, which is not the deck that ships.
local attached = Transport.attach(ScrubClick.frame)
Dev.check(run, attached == true, "the deck claimed the imgui slot")

-- --- a real take to play ----------------------------------------------------

macro.record()
local n = 0
while not macro.is_recording() and n < 180 do emu.frameadvance(); n = n + 1 end
Dev.check(run, macro.is_recording(), ("recording armed (%d frames)"):format(n))

for i = 1, 60 do
  pcall(joypad.set, (i % 20 < 10) and { [k1.right] = true } or { [k1.lp] = true })
  emu.frameadvance()
end
pcall(joypad.set, {})
macro.stop()
emu.frameadvance()
local rows = macro.row_count()
log(("# take: %d rows"):format(rows))
Dev.check(run, rows > 0, "there is a take to play")

-- --- drive the deck's own keys, so the picture is of the REAL path ----------
--
-- `Transport.act(id, st)` and not `macro.play()` directly: what is being
-- photographed is the deck, and a picture of a playback the deck did not start
-- would not show its lamps, its notice line or its armed run.

local HOLD_FRAMES  = 900
local REPLAY_EVERY = 120

local presses, drew = 0, 0
log("# HOLDING -- take the picture now:")
log("#   DISPLAY=:3 import -window root ~/Documents/screencaps4claude/deck-play.png")

for i = 1, HOLD_FRAMES do
  if (i % REPLAY_EVERY) == 1 then
    local st = Transport.read(Transport.sample())
    -- Alternate the two keys, so a capture can land on either.
    -- math.floor, NOT `//`: FBNeo's Lua is 5.1 and the integer-division
    -- operator does not exist there. `luac -p` catches it; nothing else does.
    local id = (math.floor(i / REPLAY_EVERY) % 2 == 0) and "play" or "playfrom"
    local res = Transport.act(id, st)
    presses = presses + 1
    log(("# pressed %s -> %s (%s)"):format(id, tostring(res.ok),
                                           tostring(res.message or res.action)))
  end
  emu.frameadvance()
  if (Transport.frames or 0) > drew then drew = Transport.frames end
end

log(("# deck drew %d frames, %d presses, rows drawn %d, last error %s")
      :format(Transport.frames or 0, presses, Rows.shown or 0,
              tostring(Transport.last_error)))

-- NON-VACUITY, AND IT IS THE WHOLE POINT OF A DRAWN PROBE: `frames` rising is
-- "the callback ran", which is a DIFFERENT fact from `Rows.shown` being
-- non-zero, which is "rows reached the screen". A probe that cannot tell those
-- apart photographs an empty window and calls it a pass.
Dev.check(run, (Transport.frames or 0) > 100,
          ("the deck's callback really ran (%d frames)"):format(Transport.frames or 0))
Dev.check(run, (Rows.shown or 0) > 0,
          ("the row list really emitted lines (%d)"):format(Rows.shown or 0))
Dev.check(run, Transport.last_error == nil,
          "and it raised nothing: " .. tostring(Transport.last_error))
Dev.check(run, presses >= 2, ("both play keys were pressed (%d)"):format(presses))

Dev.finish(run)
