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

    VSAV_TAPE_CYCLES=2 lemalta test --alongside \
      --lua scripts/probes/engine/playground_scrolling_tape.lua \
      --setup 'for i in $(seq -w 1 24); do DISPLAY=:3 import -window root ~/Documents/screencaps4claude/tape-$i.png; sleep 0.3; done' \
      --log scrolling_tape.log --marker TAPE_READY --timeout 200

  A SWEEP, NOT `sleep 14`, AND THE SHOTS ARE JUDGED BY THEIR mtime. This line
  used to read `--setup 'sleep 14; ...4 shots 1s apart'`, and that number was
  calibrated for the six-cycle default this header now tells you NOT to run.

  `[MEASURED 2026-08-07]` at `VSAV_TAPE_CYCLES=2` the probe finished at
  18:40:28 and the four shots landed at 18:40:37-:40 -- NINE TO TWELVE SECONDS
  AFTER `Dev.finish`. What they photographed was the rig with nothing
  publishing: `MARGIN_MAX_AGE_TICKS` is 8 (fbneo-rr margin_panels.cpp:30) and
  `MarginEffectiveConfig` falls back to `DefaultConfig()` once the config
  publication is older than that, so within 8 ticks of the script ending the
  shell reverts to its built-in layout -- P1's inputs left, P2's right, NO
  BANDS. scripts/ui/margin.lua's `detach()` note says exactly this ("put it
  back is achieved by going quiet"). So the photograph showed a full-size game
  with no tape anywhere, WHILE THE SAME RUN'S LOG SAID `65 cells drawn`, and
  that read as the read-back lying about a band nobody had drawn.

  IT WAS NOT LYING. Re-run with the sweep above, all 24 shots inside the run:
  shots 19-24 show the band, and the geometry matches the log TO THE PIXEL --
  `track 30.0+1011.0` predicts `centre = 30 + floor(1011/2) = 535`, and the
  white playhead is at x=535 in every one of the six. `margin.layout().tape`
  reports what was drawn, and every probe built on it stands.

  SO: BEFORE READING ANYTHING INTO A SHOT, CHECK IT AGAINST THE LOG.

      stat -c '%y %n' scripts/probes/engine/scrolling_tape.log \
                      ~/Documents/screencaps4claude/tape-*.png

  A shot whose mtime is AFTER the log's last line is a photograph of the
  default layout and says nothing about this probe. The first shots of a sweep
  are black (the window has not mapped yet); the ones that matter are the LAST
  few before the log completes. `VSAV_HOLD` below buys that window outright
  when the race is not worth running twice.

  `import -window root` RATHER THAN A LEMALTA SCREENSHOT, AND DO NOT "FIX" IT
  BACK TO `--which canvas`. Two true facts pull in opposite directions here:

    * `--which game` is lemalta's DEFAULT and does NOT composite the hires
      overlay, so it returns a bare game frame -- which reads exactly like a
      strip that failed to draw. `--which any` resolves back to the game window
      and is no better. Never use either for this probe.
    * `--which canvas` does composite the overlay -- and it also CROPS SILENTLY
      at some rig sizes. `[MEASURED 2026-08-06]` it returned 712x806 against a
      1041x791 shell, cutting a whole margin off. THIS TAPE LIVES IN THE BOTTOM
      MARGIN BAND, which is precisely what that crop takes, so a canvas shot of
      a perfectly healthy tape can come back with no tape in it -- and the
      photograph is the entire deliverable of a playground.

  `DISPLAY=:3 import -window root <path>` returns the full frame, bands
  included, which is why it is the one in the command above. ImageMagick is an
  OPTIONAL dependency (`python3 tools/deps.py --check`), so if `import` is
  missing, fall back to canvas:

      lemalta --display :3 screenshot --which canvas ~/Documents/screencaps4claude/tape-$i.png

  and when you do, check the PNG's pixel dimensions against the shell window
  BEFORE reading anything into a band that is not in the shot.

  EXPECT: `SUMMARY: 8 passed, 0 failed`, and four PNGs in which

  THE TAPE IS IN THE BOTTOM MARGIN BAND, not over the game: `draw_on_game` is
  false, so `Strip.last` is nil by design and the evidence is `# band tape:` and
  `# tape payload:`. Photograph the BAND at the bottom of the shell window.

  BOTH EVIDENCE LINES NOW COME FROM THE LIVE PUBLISHER, not from a second
  derivation next to it -- `# band tape:` is `margin.layout().tape.bottom`
  (what the shell DREW) and `# tape payload:` is `margin.publishedtape` (what
  the shell was HANDED). See the note above the payload block for why that
  matters and what the old parallel copy was quietly hiding.

    * the white playhead sits at the horizontal CENTRE of each lane and does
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

  WHAT THE RIBBON LOOKS LIKE, now that it has been photographed
  (`[MEASURED 2026-08-07]`, `VSAV_TAPE_CYCLES=2`, 1041px shell). It is easy to
  miss: 3px of ink in the tape's top pad, ABOVE P1's block and above P1's
  label, inside neither block.

    * an unbroken 3px rail in 0x59A7DA -- TAPE_SCRUB_LANDABLE (96,180,235,235)
      over the band -- from the oldest painted tick to the playhead;
    * it GROWS LEFTWARD as history accumulates and then stops: measured
      x = 350 -> 215 -> 65 -> 40 -> 40 -> 40 across six consecutive shots, and
      40 is offset -99 at `centre + off*5`, i.e. the horizon rather than a clip;
    * NOTHING right of the playhead. The row covers the past only, so the claim
      half of the tape carries no ribbon and that is correct.

  `[OBSERVED, one tick, not chased]` there is exactly ONE `gone` pixel, at
  x = centre (0x8A5158 = TAPE_SCRUB_GONE over the band), in all six shots --
  the newest tick of the published row reads `gone` while the probe's own
  `# scrub:` line counts 0 gone. Either the current tick genuinely has no ring
  entry yet, or `Margin.scrub_row`'s dense packing is off by one at the `hi`
  end. One tick, consistent across shots, and it does not break the rail.

  READ THE `# tape payload:` LINE, because it is what makes a wrong photograph
  recognisable: its `past` and `events` must BOTH be non-zero by the end. A tape
  with zero past segments is the `forget`-every-frame failure above, and it
  looks like a working tool that simply has nothing to show yet. (This used to
  point at a `# tape:` line, which the probe has never written -- the numbers
  are and were on `# tape payload:`.)

  FAIL LOOKS LIKE: `# tape payload: ... past 0` -- the history ring is being
  cleared, so something is moving the machine. `# tape payload: none (stale)` --
  a tape was published once and then the ticks stopped. `# lanes published: -1`
  -- publishedlanes returned nothing, or returned a publication with no `lanes`
  field at all. **`0` IS NOT A FAILURE**: `lanes` are the segments a player is
  CURRENTLY committed to, so both players standing neutral when the probe reads
  is honestly zero, and the line says so in words when it happens. The sample
  below shows `2` because that take was still mid-move at read time. Judge the
  tape's substance from `# tape payload:` and `# band tape:`, which are
  separately non-vacuity-checked. A playhead that MOVES between shots --
  position is being accumulated per draw instead of computed from the tick
  distance, which is the jitter this design exists to prevent.

  AND `# band tape: none` -- NOTHING PUBLISHED A TAPE, which is the defect this
  probe shipped with from f09d4d0 until 2026-08-07 and is worth naming because
  it did not look like one. `Strip.attach()` alone is not enough: the layer it
  registers only fills `Margin.set_tape`'s slot, and `Margin.tick` is the ONLY
  Lua caller of `margin.publishtape` (scripts/ui/margin.lua). Without a tick
  the shell is handed no tape, `MarginTapeGrid.valid` stays 0, lua_margin.cpp
  skips the region, and `margin.layout().tape.bottom` is nil forever. The live
  stack gets its ticks from `Margin.attach` (scripts/hooks/register-start.lua);
  a bare probe has no register-start, so it calls `Margin.tick(nil)` itself --
  see `step()`.

  A LOG THAT STOPS AT `# preconditions ok` IS NOT THIS. That is the run never
  reaching the measurement at all, and the `# cycle N/M` lines exist to tell
  the two apart -- if they stop mid-count, the emulator did not come back (the
  intermittent spin in CLAUDE.md), not the tape.

  THE `# cycle N/M` LINES WERE NOT FINE ENOUGH, so there is a FRAME TRACE under
  them. A cycle is 126 frames, and a run that dies on frame 3 produces exactly
  the same eight-line log as one that dies on frame 125 -- which is what was
  observed twice on 2026-08-07 at a 300s timeout, with no cycle marker at all.
  `VSAV_TAPE_TRACE` is the stride (default 20; 0 turns it off), and the first
  three frames are always traced. Each traced frame writes four lines naming
  the statement about to run:

    # f1 joypad.set / # f1 Feed.publish / # f1 Margin.tick / # f1 advance

  READ THE LAST ONE, because it names the failing statement rather than the
  failing frame. `advance` last means the emulator did not come back -- the
  intermittent spin, not this probe. `Margin.tick` last means the C++ seam did.
  Nothing at all after `# toward:` means the run died before the first frame.

  ---------------------------------------------------------------------------
  `[MEASURED 2026-08-07]` THIS PROBE IS NOT DEFECTIVE. IT IS TOO LONG.

  It had never been observed to reach a SUMMARY, and that was being read as a
  defect in the probe. It is not: at `VSAV_TAPE_CYCLES=1` it passes, twice,
  byte-identically --

    # cycle 1/1 done
    # lanes published: 2
    # band tape: 52 cells drawn (0 unfiltered), track 30.0+1011.0 at y=30.0
    # tape payload: 52 cells, 0 hidden, 0 dropped, age 1 -- P1 past 7 events 4
    # scrub: 100 cells -- 100 landable, 0 near, 0 gone
    # ring: 128 frames held, 2.1s of 15.0s
    SUMMARY: 8 passed, 0 failed

  -- which is every check this file asks for, including the two non-vacuity
  ones (`past 7`, `events 4`) and the `landable == cells` best case the header
  pins above.

  WHAT STOPS IT IS THE DOCUMENTED SPIN, and it was identified rather than
  assumed. The trace's last line is `advance` on every stalled run, and the
  instance measured at that moment (pid from `lemalta status`, NOT from
  `pgrep -f`, which matches the launching shell):

      ps -L -o pid,tid,pcpu,stat,wchan -p <pid>
      main thread  98-101% CPU  STAT R      every worker  0.0%  futex_wait_queue

  That is CLAUDE.md's spin signature exactly, and it is NOT the savestate block
  investigate_savestate_stall.lua chases -- that one was measured at 0.0% CPU.
  Same machine, different failure.

  AND IT TRACKS RUN LENGTH, WHICH IS WHY THIS PROBE LOOKED CURSED. Counted
  2026-08-07 on one binary (build 14:32) with one savestate
  (vsavj_p1_morrigan.fs), rig confirmed empty before the launches marked
  certified:

    investigate_savestate_stall     60 frames    5 passes / 6 launches
    this probe, VSAV_TAPE_CYCLES=1  126 frames   3 passes / 4 launches
    this probe, VSAV_TAPE_CYCLES=6  756 frames   0 passes / 11 launches

  (7 of those 11 were launched with the rig CONFIRMED empty; the rest are
  reported because they agree, not counted on. The furthest any of them got was
  `# cycle 1/6 done`.)

  One per-frame hazard of about 0.25% fits all three rows, so nothing
  probe-specific is needed to explain the zero: 0.9975^756 is ~15%, and eleven
  failures in a row at 15% has probability 0.17 -- unremarkable. THE DEFAULT SIX
  CYCLES IS A COIN THAT COMES UP ~1 IN 7. Budget retries, or shorten the run.

  `Strip.attach()` WAS RULED OUT, and it was the best theory at the time --
  this is the only probe that runs `PhaseStrip.draw` inside a gui layer every
  frame, and no currently-passing probe does. `VSAV_TAPE_STRIP=off` stalls
  identically (`# f11 advance`). Do not re-run that one.

  ALSO RULED OUT, so nobody pays for them again: the `--setup` screenshot loop
  (it stalls with no `--setup` at all), the savestate (the control loads the
  same one and passes), and `Dev.hold` (investigate_savestate_stall never calls
  it and passes).

  SO RUN IT SHORT, AND RETRY. For a photograph, two cycles is ~4s of live
  action and roughly a coin-flip per launch:

    VSAV_TAPE_CYCLES=2 lemalta test --alongside \
      --lua scripts/probes/engine/playground_scrolling_tape.lua \
      --setup 'for i in $(seq -w 1 24); do DISPLAY=:3 import -window root ~/Documents/screencaps4claude/tape-$i.png; sleep 0.3; done' \
      --log scrolling_tape.log --marker TAPE_READY --timeout 200

  `VSAV_TAPE_BODY=on` DRIVES THE BODY RIBBON'S FOUR STATES, and it is the
  variant to run when the ribbon rather than the scroll is the subject:

    VSAV_TAPE_BODY=on VSAV_TAPE_CYCLES=2 lemalta test --alongside \
      --lua scripts/probes/engine/playground_scrolling_tape.lua \
      --setup 'for i in $(seq -w 1 30); do DISPLAY=:3 import -window root ~/Documents/screencaps4claude/body-$i.png; sleep 0.4; done' \
      --log scrolling_tape.log --marker TAPE_READY --timeout 240

  It appends ~144 frames per cycle: P1 crouches, P1 jumps, then P1 crouch-blocks
  a P2 punch. Combined with the base cycle's sweep that is all four states, and
  three extra `Dev.check`s fire ONLY under this flag -- `jumped`, `launched` and
  `crouch` must each have painted at least one tick.

  EXPECT, in the log:

    # body P1: N ticks in M runs -- none .. crouch >0 guard .. jumped >0 launched >0
    # legend budget: bottom band asked 154px, granted .., .. 0 DROPPED

  and in the PNGs, under P1's block: ochre while Down is held on the ground,
  slate blue for the jump, mauve for the ticks after the sweep, bone while
  blocking. THE SPECIFIC THING TO LOOK FOR IS A NEGATIVE: no ochre anywhere on
  an airborne tick. The crouch byte is RESIDUE through a launch (the launch path
  never clears it -- `[MEASURED 2026-08-08]`, 731 ticks, all 15 characters), so
  a crouch mark under a player who is in the air is what a lost precedence rule
  looks like, and it is the single most confusing thing this ribbon can draw.

  `# legend budget:` IS A DEFECT LINE, not a statistic. A non-zero `DROPPED`
  means some chip is in the band's `+N` overflow, and if the dropped chip is one
  of the ribbon's four the picture contains a colour with no key -- the
  undecodable colour the legend exists to prevent. `asked 154` is correct since
  the airborne pair joined the legend; `129` means an old build.

  `VSAV_HOLD` (frames, default 0) IS THE OTHER SIDE OF THAT TRADE. The sweep
  wins the race by outlasting nothing in particular -- it works because the
  window takes several seconds to map and the shots that land are the last few.
  VSAV_HOLD keeps the tape LIVE and MOVING for that many extra frames after the
  cycles and before the measurement, so a capture cannot miss it. It buys
  determinism with run length, and run length is the spin's only currency: 252
  frames survives about half the time, +300 is about a quarter. Use it when a
  picture is the deliverable and you would rather pay in retries than in
  ambiguity, and leave it at 0 otherwise.

  A TIMEOUT HERE IS STILL NOT A RESULT. Re-run before reading anything into it.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Feed      = require 'scripts.state.phase-feed'
local Strip     = require 'scripts.ui.phase-strip'
local ScrubLive = require 'scripts.state.scrub-live'
local Margin    = require 'scripts.ui.margin'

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
--
-- THIS IS ONLY HALF OF WHAT register-start DOES, and the missing half is what
-- made this probe unpassable from f09d4d0 until 2026-08-07. `Strip.attach`
-- registers the gui layer, and `PhaseStrip.draw` fills the tape slot via
-- `Margin.set_tape` (scripts/ui/phase-strip.lua) -- but a slot is not a
-- publication. `Margin.tick` is the only Lua caller of `margin.publishtape`,
-- and register-start reaches it through `Margin.attach` (line 103 there), off
-- the frameskip service.
--
-- `Margin.attach` is deliberately NOT used here. It publishes from a frameskip
-- subscription while everything else in this probe -- `Feed.publish`, the
-- inputs, the frame advance -- is hand-driven from `step()`, and one publisher
-- on each clock is how the two cadences drift apart. It also returns nil and
-- says nothing on a build with no margin seam, which would reproduce exactly
-- the bug above in silence. `step()` calls `Margin.tick(nil)` instead, which is
-- the pattern verify_margin_tape.lua uses to pass 12/0.
-- THE CONTROL LADDER, borrowed from verify_margin_tape.lua for the same reason
-- it has one: "the overlay layer stops the frame clock" and "the rig is
-- spinning" look identical from a single timeout, and this probe had four of
-- them (2026-08-07) with nothing to tell them apart.
--
--   VSAV_TAPE_STRIP=off   Strip.attach() is NOT called, so PhaseStrip.draw
--                         never runs and nothing fills Margin.set_tape. The
--                         tape checks below then FAIL on purpose -- an `off`
--                         run is diagnostic, and reaching SUMMARY at all is
--                         its result.
--   VSAV_TAPE_STRIP=on    the real thing (default)
local STRIP = (os.getenv("VSAV_TAPE_STRIP") or "on"):lower()

-- NOT `Strip.attach() ~= nil`, WHICH READS AS A FAILURE WHEN IT SUCCEEDED.
-- `gui.registerlayer` returns the PREVIOUS callback for the layer
-- (fbneo-rr src/burner/lua/lua_gui.cpp:1194 -> LuaRegisterCallback), so a
-- first registration returns nil on every healthy run. The falsifiable fact is
-- whether the seam exists at all, which is what PhaseStrip.attach tests before
-- it registers.
local can_attach = type(gui) == "table" and gui.registerlayer ~= nil
if STRIP ~= "off" then Strip.attach() end
log(("# strip: VSAV_TAPE_STRIP=%s, gui.registerlayer %s")
    :format(STRIP,
            can_attach and "present" or "ABSENT -- no overlay layer in this build"))

local toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
               and "Left" or "Right"
log(("# toward: P2 walks %s"):format(toward))

-- THE FRAME TRACE, and it is here because the `# cycle N/M` lines were not
-- fine enough to localise anything. A cycle is 126 frames; a run that dies on
-- frame 3 and a run that dies on frame 125 both produce a log that stops at
-- `# preconditions ok`, and that is exactly what was observed on 2026-08-07 --
-- twice, at a 300s timeout, with not one cycle marker.
--
-- Four sub-stage lines per traced frame, because the four things `step` does
-- fail differently: `joypad.set` cannot (it is pcall'd), `Feed.publish` reads
-- the machine, `Margin.tick` crosses the C++ seam, and `emu.frameadvance` is
-- the one the intermittent spin stops inside. A log whose last line is
-- `advance` says the emulator did not come back; a log whose last line is
-- `margin.tick` says the seam did.
--
-- VSAV_TAPE_TRACE is the stride (default 20, 0 turns it off). The first three
-- frames are always traced: the first frame through a hand-driven step is
-- where a missing hook shows up, and it is one line of log.
local FRAME = 0
local TRACE = tonumber(os.getenv("VSAV_TAPE_TRACE") or "") or 20
local function step(set)
  FRAME = FRAME + 1
  local t = (FRAME <= 3) or (TRACE > 0 and FRAME % TRACE == 0)
  if t then log(("# f%d joypad.set"):format(FRAME)) end
  pcall(joypad.set, set or {})
  if t then log(("# f%d Feed.publish"):format(FRAME)) end
  Feed.publish()
  -- THE PUBLICATION, once per frame. Ordering: the gui layer runs during
  -- `emu.frameadvance()`, so the payload this tick hands the shell is the one
  -- the PREVIOUS frame's draw left in the slot. That one-frame lag is inherent
  -- to a hand-driven probe and harmless over ~756 frames; it is written down so
  -- nobody reads a one-tick offset here as the jitter defect.
  --
  -- `nil` options, deliberately: a bare probe loads no globals.config, so this
  -- resolves MarginLayout's defaults rather than a half-initialised table.
  if t then log(("# f%d Margin.tick"):format(FRAME)) end
  Margin.tick(nil)
  if t then log(("# f%d advance"):format(FRAME)) end
  emu.frameadvance()
end

-- THE BODY RIBBON'S FOUR STATES, driven deliberately. Opt-in via
-- VSAV_TAPE_BODY=on, default OFF so the documented short run above keeps its
-- measured frame count and nobody pays extra spin risk for a capture they are
-- not taking.
--
-- WHY THE BASE CYCLE IS NOT ENOUGH. It produces `launched` (the sweep) and
-- nothing else reliably: P1 never crouches, never jumps, and never blocks. A
-- photograph of that ribbon shows one colour, and one colour cannot show that
-- the OTHER three are painted correctly -- in particular it cannot show the
-- thing this ribbon's whole precedence rule exists for, which is that a crouch
-- mark must NOT appear on an airborne tick.
--
-- `toward` IS P2's APPROACH DIRECTION, so for P1 it is AWAY -- i.e. P1's guard
-- direction. That is not a coincidence to rely on silently: it is why the
-- block segment holds `P1 <toward>` and why the walk-off at the end of the base
-- cycle uses the same key. If `toward` is ever redefined as P1-relative, the
-- block segment stops blocking and starts walking into the attack.
local BODY = (os.getenv("VSAV_TAPE_BODY") or "off"):lower() == "on"

local function body_states()
  -- CROUCH, alone: no opponent involvement needed, so this one cannot fail for
  -- a spacing reason. Ochre on the ribbon.
  for _ = 1, 24 do step{ [key("P1 Down")] = true } end
  -- JUMPED: up, then the airborne frames that follow it. Slate blue. Held
  -- rather than tapped because prejump is 4 ticks on 14 characters and 3 on
  -- Anakaris -- a tap that lands inside prejump leaves the ground never left.
  for _ = 1, 40 do step{ [key("P1 Up")] = true } end
  for _ = 1, 20 do step{} end
  -- GUARD: P2 walks in and swings while P1 holds down-back. Bone, and the
  -- ribbon draws GUARD rather than crouch here on purpose -- guard wins, and
  -- that precedence is visible in the picture as the mark changing colour
  -- while Down stays held.
  for _ = 1, 20 do step{ [key("P2 " .. toward)] = true } end
  for i = 1, 40 do
    step{ [key("P1 Down")] = true, [key("P1 " .. toward)] = true,
          [key("P2 Strong Punch")] = (i % 4 == 0) or nil }
  end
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
  if BODY then body_states() end
end

-- LONG ENOUGH TO PHOTOGRAPH SEVERAL TIMES. ~126 frames a cycle at speed 0 is
-- about two seconds, and the capture window above spans four shots a second
-- apart -- so every shot lands inside live action rather than in the gap
-- between two.
local CYCLES = tonumber(os.getenv("VSAV_TAPE_CYCLES") or "") or 6
for c = 1, CYCLES do
  cycle()
  -- ONE LINE PER CYCLE, AFTER THE FRAMES AND BEFORE THE NEXT ONES. Borrowed
  -- from verify_margin_tape.lua, which pays for it the same way: the log
  -- between `# preconditions ok` and `# lanes published:` used to be EMPTY, so
  -- a run that stopped in here was indistinguishable from one that never
  -- started -- and the observed log (stops at line 8, no SUMMARY, ever)
  -- carried no way to tell which. A count that stops mid-way says the emulator
  -- did not come back; a count that completes and then nothing says the
  -- measurement below is where to look.
  log(("# cycle %d/%d done"):format(c, CYCLES))
end

-- THE PHOTOGRAPH WINDOW. Extra live frames, run BEFORE the measurement so the
-- numbers below describe the state a capture taken during the hold actually
-- saw -- a hold placed after `Dev.finish` would be photographing a rig with
-- nothing publishing, which is the exact failure this exists to prevent (see
-- the mtime note in the header).
--
-- It runs `cycle()`, not an idle loop: CLAUDE.md's rule is that a hold must
-- lengthen the run AND act more often, so a shot lands on a live moment rather
-- than in the gap between two. A tape held still is also a tape that cannot be
-- shown to scroll, which is this playground's whole subject.
--
-- Default 0, so the documented short run is unchanged and nobody pays the spin
-- hazard for a capture they are not taking.
local HOLD = tonumber(os.getenv("VSAV_HOLD") or "") or 0
if HOLD > 0 then
  local target = FRAME + HOLD
  log(("# hold: %d extra frame(s) so a capture can land on a live tape"):format(HOLD))
  while FRAME < target do
    cycle()
    log(("# hold %d/%d frames"):format(FRAME, target))
  end
end

-- THREE OUTCOMES, NOT TWO, and the old line could not tell two of them apart.
--
-- `# lanes published: 0` was being printed for BOTH "the publication arrived
-- carrying no running lanes" and "the publication arrived malformed", while the
-- only check on it -- `Dev.check(pub ~= nil)` -- passed on either, because a
-- table with an empty `lanes` is still a table. So a reader comparing 0 against
-- this header's sample `2` had no way to tell a quiet moment from a defect, and
-- the probe asserted nothing about which it was. `[MEASURED 2026-08-07]`
--
-- ZERO IS LEGITIMATE, and that is why this is not simply `> 0`. `lanes` are the
-- segments a player is CURRENTLY committed to -- they become the tape's `bars`
-- -- so both players standing neutral at read time is honestly 0. This run
-- measured 65 cells as 48 past + 6 events with no bars, which is exactly that.
-- The header's `2` came from a take still mid-move when it read. Asserting
-- `> 0` would invent a pass condition and fail a healthy rig for being calm.
--
-- What IS assertable is the shape: the publication either arrived with a
-- `lanes` table or it did not, and "did not" is the real failure the header
-- calls `-1`.
local pub = vsav and vsav.publishedlanes and vsav.publishedlanes(0, 8) or nil
local pub_lanes = (type(pub) == "table" and type(pub.lanes) == "table")
                  and #pub.lanes or nil
log(("# lanes published: %s%s"):format(
      pub_lanes or -1,
      pub_lanes == 0 and "  (none RUNNING -- both players neutral at read time;"
                     .. " the past is measured separately below)" or ""))

-- THE BAND IS THE HOME NOW, so the evidence comes from the publication rather
-- than from `Strip.last` -- which is nil by design, because the tape no longer
-- draws over the game (`PhaseStrip.draw_on_game` is false).
--
-- WHAT THE SHELL DREW: the bottom region's tape grid, not the container. The
-- `tape` table itself is written unconditionally by lua_margin.cpp and only its
-- per-region entries are skipped when `MarginTapeGrid.valid` is 0 -- so
-- `geom.tape ~= nil` is a check that CANNOT FAIL, and asserting it was reading
-- as evidence while saying nothing. `geom.tape.bottom` is the falsifiable one:
-- it is absent exactly when nothing published a tape.
local geom = (type(margin) == "table" and type(margin.layout) == "function")
             and select(2, pcall(margin.layout)) or nil
local band = type(geom) == "table" and type(geom.tape) == "table"
             and geom.tape.bottom or nil
log(band
    and ("# band tape: %d cells drawn (%d unfiltered), track %.1f+%.1f at y=%.1f")
        :format(band.cells or -1, band.unfiltered or -1,
                band.track_x or -1, band.track_w or -1, band.tape_y or -1)
    or "# band tape: none -- the shell laid out no tape in the bottom band")

-- WHY THERE IS NO BAND, when there is no band. `# band tape: none` on its own
-- says a tape was not drawn and says nothing about which of two very different
-- things happened: nobody published one, or the shell DROPPED the region it
-- would have gone in. `[MEASURED 2026-08-09]` those look identical in this log
-- and the second one cost a whole A/B run to rule out as the cause of an
-- unrelated change -- the payload line said `16 cells` while the band said
-- `none`, which reads as the publication failing when in fact the bottom
-- region was never laid out at all.
--
-- The shell publishes the reason (`margin.layout().regions.<side>.reason`,
-- which scripts/probes/engine/verify_margin_drop_reason.lua is the check on),
-- so printing it here costs one line and removes the ambiguity permanently.
if not band then
  local r = type(geom) == "table" and type(geom.regions) == "table"
            and geom.regions.bottom or nil
  log(r and ("# bottom region: shown=%s %.0fx%.0f at %.0f,%.0f -- reason %s")
            :format(tostring(r.shown), r.w or -1, r.h or -1, r.x or -1, r.y or -1,
                    tostring(r.reason))
        or "# bottom region: the shell reported no regions at all")
end

-- WHAT THE BODY RIBBONS DREW, per player, per state.
--
-- READ FROM THE SHELL, not recomputed here: `band.body[l].ticks` is what
-- margin_panels.cpp counted while PAINTING, so it is the only number that can
-- say a colour reached the screen. A Lua-side count of what was PUBLISHED
-- passes identically on a build whose ingest clamps the code away, which is
-- exactly the bug this ribbon spent a release blocked on -- codes 3 and 4 were
-- published, accepted, and silently turned into "nothing to say".
--
-- `jumped` and `launched` ARE THE NON-VACUITY CHECK, and only under
-- VSAV_TAPE_BODY. 0 airborne ticks is what a correct reading of a player who
-- never left the ground looks like AND what a build that still clamps at 2
-- looks like, so the count is what separates them and the picture cannot.
local body_seen = {}
if band and type(band.body) == "table" then
  for l, b in pairs(band.body) do
    local t = type(b) == "table" and b.ticks or {}
    for name, n in pairs(t) do
      body_seen[name] = (body_seen[name] or 0) + (tonumber(n) or 0)
    end
    log(("# body P%d: %d ticks in %d runs -- none %d crouch %d guard %d "
         .. "jumped %d launched %d")
        :format(l, b.count or -1, b.runs or -1, t.none or -1, t.crouch or -1,
                t.guard or -1, t.jumped or -1, t.launched or -1))
  end
else
  log("# body: no ribbon drawn for either player")
end

if BODY then
  -- The two states the shell could not paint before 2026-08-09. Asserted only
  -- when the segment that produces them was actually driven -- a check that
  -- demands them from the base cycle would fail for a reason that is not a
  -- defect, and a check nobody can pass gets deleted rather than fixed.
  Dev.check(run, (body_seen.jumped or 0) > 0,
    ("the ribbon painted JUMPED ticks (%d) -- 0 here is the old clamp, not a "
     .. "player who stayed grounded, because the segment holds Up for 40 frames")
      :format(body_seen.jumped or 0))
  Dev.check(run, (body_seen.launched or 0) > 0,
    ("the ribbon painted LAUNCHED ticks (%d) -- the sweep puts P1 in the air "
     .. "with AIR_STATE 0xFF every cycle"):format(body_seen.launched or 0))
  Dev.check(run, (body_seen.crouch or 0) > 0,
    ("and the ground states still paint: crouch %d"):format(body_seen.crouch or 0))
end

-- THE LEGEND'S OWN BUDGET, live. `Margin.band_fit` reads the granted geometry
-- back from the shell and reports what the renderer draws as `narrowed` and
-- `+N` and publishes nowhere else. It is here because the body ribbon's chips
-- took the band's ask from 129px to 154px on 2026-08-09, and "how many chips
-- are dropped after that" is a question about the GRANT, which only a live rig
-- can answer -- the offline arithmetic can only say what was asked for.
--
-- A mark whose key is in the `+N` overflow is an undecodable colour, so a
-- non-zero `dropped` here is a real defect to report rather than a statistic.
local fit = Margin.band_fit()
log(fit
    and ("# legend budget: %s band asked %dpx, granted %dpx, short %dpx -- "
         .. "%d chip line(s), %d chips shown, %d DROPPED")
        :format(tostring(fit.region), fit.asked, fit.granted, fit.shortfall,
                fit.chip_lines, fit.chips_shown, fit.chips_dropped)
    or "# legend budget: no band laid out, so nothing to measure")

-- WHAT THE SHELL WAS HANDED, read back from the live publisher rather than
-- re-derived beside it.
--
-- THIS USED TO CALL `Margin.tape_from_layouts` HERE and count its own result,
-- on the stated grounds that this made the count "the publication's rather than
-- a second derivation of it". It was the second derivation: the payload the
-- stack actually publishes is built at scripts/ui/phase-strip.lua:1606, and it
-- passes `labels` and `scrub` that this block did not -- so the two copies were
-- not even the same shape, and only the copy was ever asserted on. A count
-- rebuilt from the same inputs also passes whether or not `margin.publishtape`
-- was ever reached, which is exactly the defect this probe shipped with.
--
-- `margin.publishedtape` is documented as reading back "exactly what a band's
-- tape would draw", so it goes through set_tape -> Margin.tick ->
-- margin.publishtape -> C++. It returns nil plus a reason ("none", "stale",
-- "nodriver") when there is nothing, which is a real failure rather than a
-- zero. `8` is the staleness window, matching every other read-back here.
local pubtape, pubwhy = nil, "no margin seam in this build"
if type(margin) == "table" and type(margin.publishedtape) == "function" then
  local ok, t, why = pcall(margin.publishedtape, "bottom", 8)
  if ok then pubtape, pubwhy = t, why end
end
local pubcells = pubtape and (pubtape.count or #(pubtape.cells or {})) or 0

-- The model side, computed ONCE and reused by the payload line and the two
-- non-vacuity checks below -- these are a fact about phase-feed, which is a
-- different question from whether the publication reached the band.
local g0 = Strip.layout(vsav.publishedlanes(0, 8), Strip.filters,
                        Feed.recent(0), Feed.recent_events(0))
log(pubtape
    and ("# tape payload: %d cells, %d hidden, %d dropped, age %s -- P1 past %d events %d")
        :format(pubcells, pubtape.hidden or 0, pubtape.dropped or 0,
                tostring(pubtape.age), g0 and #g0.past or -1,
                g0 and #g0.events or -1)
    or ("# tape payload: none (%s) -- P1 past %d events %d")
        :format(tostring(pubwhy), g0 and #g0.past or -1,
                g0 and #g0.events or -1))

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

-- WAS `pub ~= nil`, WHICH COULD NOT FAIL THE WAY IT READ. `vsav.publishedlanes`
-- returns a table whenever it returns anything, so the old check passed on a
-- publication with no `lanes` field at all -- the one shape that would mean the
-- strip is being fed something it cannot read. Assert the FIELD, not the table.
Dev.check(run, pub_lanes ~= nil,
  ("the publication reached the strip with a lanes table (%s)")
    :format(pub_lanes and ("%d lane(s)"):format(pub_lanes)
            or (pub == nil and "publishedlanes returned nothing"
                            or "a publication with no lanes field")))
Dev.check(run, band ~= nil,
  ("the shell laid out a tape band in the bottom region (%s)")
    :format(band and ("%d cells"):format(band.cells or -1) or "absent"))
Dev.check(run, pubcells > 0,
  ("the live publisher put cells on the tape (%d) -- the non-vacuity check")
    :format(pubcells))
-- THE NON-VACUITY CHECK. A tape with no history is the `forget`-every-frame
-- failure, and it looks exactly like a healthy tool with nothing to say yet.
Dev.check(run, g0 ~= nil and #g0.past > 0,
  ("the past half has something on it (%d segments)")
    :format(g0 and #g0.past or -1))
Dev.check(run, g0 ~= nil and #g0.events > 0,
  ("and events were detected (%d)"):format(g0 and #g0.events or -1))

Dev.finish(run)
