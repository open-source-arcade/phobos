--[[
  Keep the tape MOVING so it can be photographed in motion.

  WHY THIS EXISTS RATHER THAN REUSING playground_hold_knockdown.lua. That one
  pins the game: it snapshots the moment P1 is on the ground and reloads that
  snapshot every frame, so the state never advances. That is exactly right for
  photographing a STATIC projection and exactly wrong here -- the strip is a
  scrolling tape now, and its whole quality is how it moves. Worse, the pin
  reloads a savestate every frame, which `phase-feed.lua` correctly reads as
  "the machine was moved under us" and answers by calling `PhaseFeed.forget` --
  so the history ring is emptied every frame and the past half of the tape is
  permanently blank. A pinned tape cannot be photographed at all.

  So this drives real, repeating knockdowns with live frames and never pins.
  P2 walks in, sweeps, P1 rolls, both recover, repeat -- so at any instant there
  are spans on both sides of the playhead and a trail of events scrolling left.

  PLAYGROUND, not a check: it asserts almost nothing and produces no artifact of
  its own. The evidence is the PNGs, and they must be several, because a single
  still cannot show jitter.

    lemalta test --alongside --lua scripts/probes/engine/playground_scrolling_tape.lua \
      --setup 'sleep 14; for i in 1 2 3 4; do lemalta --display :3 screenshot --which canvas ~/Documents/screencaps4claude/tape-$i.png; sleep 1; done' \
      --log scrolling_tape.log --marker TAPE_READY --timeout 300

  `--which canvas` IS NOT OPTIONAL. `--which game` is the default and does not
  composite the hires overlay, so it returns a bare game frame -- which reads
  exactly like a strip that failed to draw.

  EXPECT: `SUMMARY: 7 passed, 0 failed`, and four PNGs in which

    * the white playhead sits at the horizontal CENTRE of each block and does
      not move between shots -- it is the current frame, and the tape moves
      past it rather than the other way round;
    * coloured spans sit on BOTH sides of it, and a given span is further LEFT
      in each successive shot -- that is the scroll;
    * event marks (full block height, one tick wide) drift left with them;
    * the tape is otherwise BLANK -- an opaque track, nothing painted where
      nothing happened;
    * the two blocks are the same height in every shot regardless of how many
      lanes are live, and they sit in the lower half, leaving the fighters
      visible.

  READ THE `# scrub:` LINE TOO. At the harness's pinned `game_speed 0` there is
  one logic tick per frame, so `landable` should equal `cells` and `near` should
  be 0 -- that is the best case, and pinning it is what makes a non-landable
  cell during real play attributable to the frameskip rather than to a defect
  here. `# ring:` should show a few hundred frames held; 0 means the ring is not
  being captured into, and every cell would then read `gone`.

  READ THE `# tape:` LINE, because it is what makes a wrong photograph
  recognisable: `events` and `past` must both be non-zero by the end. A tape
  with zero past segments is the `forget`-every-frame failure above, and it
  looks like a working tool that simply has nothing to show yet.

  FAIL LOOKS LIKE: `# tape: ... past 0` -- the history ring is being cleared, so
  something is moving the machine. `# lanes published: -1` -- publishedlanes
  returned nothing. A playhead that MOVES between shots -- position is being
  accumulated per draw instead of computed from the tick distance, which is the
  jitter this design exists to prevent.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Feed      = require 'scripts.state.phase-feed'
local Strip     = require 'scripts.ui.phase-strip'
local ScrubLive = require 'scripts.state.scrub-live'

local run = Dev.begin{
  title = "keep the scrolling tape moving so it can be photographed",
  log = "scrolling_tape.log", marker = "TAPE_READY",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- The strip normally rides on register-start's hooks; a bare probe has none.
-- Publish must run every frame or the panel's staleness window closes and the
-- strip stops being drawn at all.
Strip.attach()

local toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
               and "Left" or "Right"

local function step(set)
  pcall(joypad.set, set or {})
  Feed.publish()
  emu.frameadvance()
end

-- One cycle: close the distance, sweep, let P1 roll out and both recover.
local function cycle()
  for _ = 1, 30 do step{ [key("P2 " .. toward)] = true } end
  for _ = 1, 6  do step{ [key("P2 Down")] = true, [key("P2 Strong Kick")] = true } end
  for i = 1, 70 do
    step{ [key("P1 " .. toward)] = true,
          [key("P1 Strong Punch")] = (i % 2 == 0) or nil }
  end
  for _ = 1, 20 do step{} end
end

-- LONG ENOUGH TO PHOTOGRAPH SEVERAL TIMES. ~126 frames a cycle at speed 0 is
-- about two seconds, and the capture window above spans four shots a second
-- apart -- so every shot lands inside live action rather than in the gap
-- between two.
local CYCLES = tonumber(os.getenv("VSAV_TAPE_CYCLES") or "") or 6
for _ = 1, CYCLES do cycle() end

local pub = vsav and vsav.publishedlanes and vsav.publishedlanes(0, 8) or nil
log(("# lanes published: %d"):format(pub and #(pub.lanes or {}) or -1))

local last = Strip.last
if last then
  log(("# tape: %dpx/tick, %d ticks visible (%d each side), events %d, past %d")
      :format(last.px_per_tick or -1, last.ticks_visible or -1,
              last.ticks_each_side or -1, last.events or -1,
              last.past_segments or -1))
  log(("# strip placed: surface %dx%d  block y=%d h=%d  rows %d (dropped %d)")
      :format(last.W, last.H, last.y, last.h, last.rows or -1,
              last.rows_dropped or 0))
end

-- THE SCRUB, live. At `game_speed 0` the harness pins one tick per frame, so
-- EVERY cell should be landable -- which is the honest best case and the one
-- worth pinning, because it means a non-landable cell in play is the frameskip
-- and not a defect here.
local cov = ScrubLive.coverage(0, 120)
if cov then
  log(("# scrub: %d cells -- %d landable, %d near, %d gone")
      :format(cov.cells, cov.landable, cov.near, cov.gone))
  log(("# ring: %d frames held, %.1fs of %.1fs")
      :format(rewind.count(), rewind.secondsheld(), rewind.secondscapacity()))
else
  log("# scrub: no rewind ring in this build")
end

Dev.check(run, cov ~= nil, "the rewind ring is reachable from Lua")
Dev.check(run, (cov and cov.cells or 0) > 10,
  ("cells were classified at all (%d) -- the non-vacuity check")
    :format(cov and cov.cells or 0))
Dev.check(run, (cov and cov.landable or 0) > 0,
  ("and some of the tape is actually landable (%d)")
    :format(cov and cov.landable or 0))

Dev.check(run, pub ~= nil, "the publication reached the strip")
Dev.check(run, last ~= nil, "the strip drew at least once")
-- THE NON-VACUITY CHECK. A tape with no history is the `forget`-every-frame
-- failure, and it looks exactly like a healthy tool with nothing to say yet.
Dev.check(run, (last and last.past_segments or 0) > 0,
  ("the past half has something on it (%d segments)")
    :format(last and last.past_segments or 0))
Dev.check(run, (last and last.events or 0) > 0,
  ("and events were detected (%d)"):format(last and last.events or 0))

Dev.finish(run)
