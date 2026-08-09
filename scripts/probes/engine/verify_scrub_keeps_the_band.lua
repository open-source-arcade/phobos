--[[
  verify_scrub_keeps_the_band -- AFTER A BACKWARDS SCRUB, WITH THE MACHINE
  PAUSED, IS THERE STILL A TIMELINE ON SCREEN?

  The user, twice, on two different builds: "the timeline still disappears on
  scrub. it comes back when advancing frames".

  WHY THIS PROBE EXISTS RATHER THAN THE ONE NEXT TO IT.
  scripts/probes/engine/investigate_scrub_blanks_the_tape.lua measured the
  MECHANISM -- the announcement was heard, the history survived, the LANES
  publication was re-stamped -- and passed 21/0 while the bug was fully
  present. It asserted on `vsav.publishedlanes`, which feeds the C++ timeline
  PANEL and the Lua strip's claim. The thing the user is looking at is the
  bottom margin BAND, and the band is three more publications that nothing
  republished:

    margin.publishconfig  -> MarginConfigIsPublished  (margin_publish.cpp:450)
    margin.publish        -> MarginBandStatus         (margin_publish.cpp:175)
    margin.publishtape    -> MarginTapeStatus         (margin_publish.cpp:334)

  Each WAS stamped with the game's own tick byte 0xFF8081 and refused when
  `((now - stamp) + 256) % 256 > 8`, exactly as the lanes are. And the CONFIG
  one was the whole disappearance: `MarginEffectiveConfig` fell back to
  `DefaultConfig()` when the config was judged stale, and DefaultConfig has NO
  BAND at all -- "with nothing published a band would be an empty stripe taking
  space off the game for no reason" (margin_publish.cpp:106). So a stale config
  did not grey the timeline out. It removed the region the timeline is drawn in.

  BOTH OF THOSE WERE FIXED ON 2026-08-08 and both are still asserted here --
  see "THREE MORE DEFECTS" below. The config is on SpecConfirmedFrame() now and
  the stale fallback retains the layout; the band, the tape, the lanes and the
  readout are all still on the tick byte and still depend on the republish.

  scripts/ui/margin.lua's `tick` is the only writer of all three and it rides
  the frameskip service, i.e. one call per LOGIC TICK. A scrub pauses the
  machine on the frame it landed on (ScrubLive.pause_after_seek), so no tick
  runs and none of the three is ever re-stamped -- until the user advances a
  frame, which is precisely the "it comes back when advancing frames" half of
  the report.

  WHAT THIS RUN ASSERTS, and it is the USER-VISIBLE outcome rather than the
  mechanism underneath it: with the machine standing exactly where the seek
  left it and NOT ONE FRAME ADVANCED, every surface the band is made of must
  answer FRESH, and it must still answer fresh on every later poll -- because
  "it comes back when you advance" means a check that runs after one more tick
  passes while the bug is at its worst.

  THE PAUSE IS ASSERTED, NOT ASSUMED. 0xFF8081 is re-read at every poll and
  must be UNCHANGED from the value the seek landed on. If it moves, a tick ran,
  the run is measuring the recovery instead of the bug, and every check below
  it is worthless -- so that is a check of its own.

  PHASE A IS THE CONTROL AND IT IS SUPPOSED TO GO STALE. It seeks with nothing
  wired and asserts the band DOES blank, which is what makes phase B's green
  mean something: a cure whose defect cannot be reproduced is not evidence.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_scrub_keeps_the_band.lua \
      --log verify_scrub_keeps_the_band.log \
      --marker SCRUB_BAND_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it, so the log lands at
  scripts/probes/engine/verify_scrub_keeps_the_band.log.

  `lemalta status` must be EMPTY first -- a second instance stalls inside
  Dev.begin's settle and looks exactly like a hang in here.

  WHAT IT ALSO COVERS SINCE 2026-08-08 -- THREE MORE DEFECTS, EACH ASSERTED
  SEPARATELY SO A RED LINE NAMES ONE OF THEM RATHER THAN "THE BAND".

    DEFECT 1, THE CLOCK. `margin.publishconfig` is no longer stamped with
    0xFF8081. It carries SpecConfirmedFrame() (fbneo-rr
    src/burner/margin_publish.cpp, MarginConfigIsPublished), which does not step
    during a seek and does not step during a pause -- so after a seek the stamp
    equals now and the age is 0. Asserted in PHASE A, with nothing wired at all,
    which is the only place it can be seen in isolation. THE OTHER FOUR
    PUBLICATIONS STAY ON THE TICK BYTE deliberately, so phase A's band and tape
    still go stale and the control still controls.

    DEFECT 2, THE FIFTH PUBLICATION. `vsav.publishreadout` carries the same
    stamp (vsav_timeline_record.cpp:519) and the same > 8 refusal (:532) and had
    NO entry in scripts/hooks/machine-jump-policy.lua -- the morning's fix
    covered 1 of 5, the afternoon's 4 of 5. It now gets a republish entry, and
    phase B mirrors it.

    DEFECT 3, REFUSE READINGS / RETAIN FURNITURE. `MarginEffectiveConfig` used
    to fall back to `DefaultConfig()` when it judged a config stale, and
    DefaultConfig has NO BAND -- so refusing a READING deleted the REGION it
    lives in. It now returns the last published layout whenever anything was
    ever published. Checked by FORCING the stale branch with
    `margin.publishedconfig(-1)`, because the clock fix means a seek no longer
    reaches it and an unreached branch is an unchecked one.

  WHAT A PASS LOOKS LIKE, specific enough that a wrong result is recognisable.
  `[MEASURED 2026-08-08]`, twice, byte-for-byte identical:

    SUMMARY: 41 passed, 0 failed
    # region: bottom
    # before:    tick=218 cframe=132 cfg=yes band=yes tape=yes cells=43 lanes=yes readout=yes
    # A/control: tick=187 cframe=132 cfg=yes band=NO  tape=NO  cells=0  lanes=NO  readout=NO
    # A/clocks:  tick 218 -> 187 (-31), cframe 132 -> 132 (UNCHANGED)
    # A/order:   announcements=1 tick-inside-callback=187 (leaving=218, landed=187)
    # stale-fallback: published=false bottom.content=band want_px=129
    # B/wired:   tick=207 cframe=152 cfg=yes band=yes tape=yes cells=37 lanes=yes readout=yes
    # B/poll 1..5: tick=207 (UNCHANGED) cframe=152 (UNCHANGED) cfg=yes band=yes tape=yes cells=37 readout=yes
    # C/resume:  tick=217 cframe=162 cfg=yes band=yes tape=yes cells=6 lanes=yes readout=yes

  FIVE LINES DECIDE WHETHER TO BELIEVE THE REST:

    `# A/control: cfg=NO` is the PRE-FIX tree. It means this build still ages
    the config against 0xFF8081 and defect 1 is not in it.

    `# A/control: band=yes` or `tape=yes` invalidates the whole run the other
    way: those two are still on the tick byte, so freshness there would mean
    this build no longer ages publications at all and phase B cures nothing.

    `# A/clocks: cframe ... MOVED` refutes the entire recommendation in
    phobos/docs/unified-state-store.md. The clock swap rests on that counter
    standing still across a seek; if it moves, revert it.

    `# B/poll: tick MOVED` invalidates every freshness reading under it -- a
    tick ran, and the run measured the recovery instead of the pause. That is
    the shape of the earlier false positive and it is asserted, not eyeballed.

    `# A/order: tick-inside-callback` equal to `leaving` rather than `landed`
    would mean rewind.registerseek fires BEFORE the RAM swap, in which case the
    cure below is worthless and the fix belongs in C++ instead.

  MEASURED RED FIRST, THREE TIMES, EACH FIX REVERTED ON ITS OWN.
  `[MEASURED 2026-08-08]`

    * the whole pre-fix tree (C++ unbuilt, no readout mirror): 37 passed,
      4 failed --
        # A/control: tick=187 cframe=132 cfg=NO band=NO tape=NO readout=NO
        # stale-fallback: published=false bottom.content=none want_px=0
        # B/wired: tick=207 cframe=152 cfg=yes band=yes tape=yes lanes=yes readout=NO
      `readout=NO` beside FOUR yes is defect 2 exactly as
      phobos/docs/unified-state-store.md §1 predicted it, and `cframe 132 -> 132`
      confirmed the replacement clock before a line of C++ was compiled.
    * the clock swap alone reverted (MarginConfigIsPublished back on the tick
      byte): 40 passed, 1 failed -- only `DEFECT 1`, with `A/control: cfg=NO`.
    * the fallback alone reverted (MarginEffectiveConfig back to
      DefaultConfig()): 40 passed, 1 failed -- only `DEFECT 3`, with
      `stale-fallback: bottom.content=none want_px=0`.

  And on the tree before the fix in scripts/ui/margin.lua (2026-08-08, the
  afternoon): 21 passed, 5 failed, phase A green and every band check RED --

    # B/wired:     tick=207 cfg=NO band=NO tape=NO cells=0 lanes=yes
    # B/poll 1..5: tick=207 (UNCHANGED) cfg=NO band=NO tape=NO cells=0
    # C/resume:    tick=217 cfg=yes band=yes tape=yes cells=6 lanes=yes

  `lanes=yes` beside three NOs is b9e3c83 working on the ONE publication it
  covered, and `# C/resume` is the user's "it comes back when advancing frames"
  reproduced in the same run that shows it blank while paused.
]]

local Dev         = require 'scripts.dev.harness'
local Feed        = require 'scripts.state.phase-feed'
local Strip       = require 'scripts.ui.phase-strip'
local Margin      = require 'scripts.ui.margin'
local ScrubLive   = require 'scripts.state.scrub-live'
local MachineJump = require 'scripts.core.machine-jump'
local Frameskip   = require 'scripts.state.frameskip'
-- THE FIFTH PUBLICATION'S WRITER. In the live stack this is called once per
-- FRAME from scripts/hooks/register-after.lua:48; a bare probe runs no hooks,
-- so `step` below calls it by hand for the same reason it calls Margin.tick by
-- hand -- without a publisher there is no readout to strand and every readout
-- line here would pass by measuring its own absence.
local VideoPublish = require 'scripts.state.video.publish'

local run = Dev.begin{
  title = "a backwards scrub must leave a band on screen while paused",
  log = "verify_scrub_keeps_the_band.log", marker = "SCRUB_BAND_DONE",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

-- ---------------------------------------------------------------------
-- The build's own surface. Every check below is about one of these moving,
-- so a build missing one measures a different question entirely.
-- ---------------------------------------------------------------------

local have_lanes = type(vsav) == "table"
                   and type(vsav.publishlanes) == "function"
                   and type(vsav.publishedlanes) == "function"
local have_band  = type(margin) == "table"
                   and type(margin.publishconfig) == "function"
                   and type(margin.published) == "function"
                   and type(margin.publishedtape) == "function"
                   and type(margin.publishedconfig) == "function"
local have_ring  = ScrubLive.ring() ~= nil

Dev.check(run, have_lanes, "this build has vsav.publishlanes / publishedlanes")
Dev.check(run, have_band,
  "this build has the margin seam AND its read-backs (publishconfig, "
  .. "published, publishedtape, publishedconfig) -- the band is what the user "
  .. "is looking at and none of it is checkable without the read-backs")
Dev.check(run, have_ring, "this build has the rewind ring bound to Lua")

if not (have_lanes and have_band and have_ring) then
  log("# stopping: a build that cannot do this is a different finding from a "
      .. "band that disappears")
  Dev.finish(run)
  return
end

-- ---------------------------------------------------------------------
-- Read the three band surfaces the way the RENDERER reads them: at the
-- 8-tick limit the shell itself uses, never a wider one.
-- ---------------------------------------------------------------------

local MAX_AGE = 8
local REGIONS = { "top", "bottom", "left", "right" }

-- `published` is MarginConfigIsPublished -- i.e. "is a SCRIPT's config fresh",
-- which since 2026-08-08 is judged on SpecConfirmedFrame().
--
-- IT NO LONGER MEANS "IS THERE A TIMELINE REGION ON SCREEN", and this comment
-- said it did. Those two facts came apart when MarginEffectiveConfig stopped
-- falling back to DefaultConfig() on staleness (defect 3): a stale config now
-- RETAINS the region and only the readings inside it are refused. The region
-- question is the `stale-fallback` block below, which reads the effective
-- config's content per region; this one is the freshness question.
local function cfg_fresh()
  local c = margin.publishedconfig(MAX_AGE)
  return (c and c.published) and true or false
end

local function band_fresh(r)  return margin.published(r, MAX_AGE) ~= nil end
local function tape_at(r)     return margin.publishedtape(r, MAX_AGE) end

-- THE FIFTH PUBLICATION. `vsav.publishreadout` carries the same 0xFF8081 stamp
-- (fbneo-rr src/burner/vsav_timeline_record.cpp:519) and the same
-- `((now - stamp) + 256) % 256 > 8` refusal (:532) as the four above, and until
-- 2026-08-08 it had NO entry in scripts/hooks/machine-jump-policy.lua at all --
-- neither of the two earlier fixes covered it. Read here because a census
-- nobody polls is a list somebody has to remember.
local function readout_fresh()
  if type(vsav.publishedreadout) ~= "function" then return nil end
  return vsav.publishedreadout(MAX_AGE) ~= nil
end

-- THE CLOCK THE CONFIG NOW USES. Monotonic, and the whole recommendation in
-- phobos/docs/unified-state-store.md rests on it standing still across a seek
-- and across a pause. Logged at every point the tick byte is, so the two can be
-- compared rather than argued about.
local function cframe_now()
  if type(emu) ~= "table" or type(emu.frame_confirmed) ~= "function" then
    return nil
  end
  return emu.frame_confirmed()
end

local function snapshot(r)
  local t = tape_at(r)
  return {
    tick    = memory.readbyte(Frameskip.COUNTER_ADDR),
    cframe  = cframe_now(),
    cfg     = cfg_fresh(),
    band    = band_fresh(r),
    tape    = t ~= nil,
    cells   = t and (t.count or (t.cells and #t.cells) or 0) or 0,
    lanes   = vsav.publishedlanes(0, MAX_AGE) ~= nil,
    readout = readout_fresh(),
  }
end

local function yn(v) return v and "yes" or "NO" end

local function say(tag, s)
  log(("# %s: tick=%d cframe=%s cfg=%s band=%s tape=%s cells=%d lanes=%s "
       .. "readout=%s")
      :format(tag, s.tick, tostring(s.cframe), yn(s.cfg), yn(s.band),
              yn(s.tape), s.cells, yn(s.lanes), yn(s.readout)))
end

-- ---------------------------------------------------------------------
-- Fill a band, the way register-start would: the strip's draw sets the legend
-- and the tape payload, Margin.tick publishes them.
-- ---------------------------------------------------------------------

--[[ ATTACH, BECAUSE THE LIVE STACK DOES (scripts/hooks/register-start.lua:122)
  AND BECAUSE `republish` IS DELIBERATELY QUIET WITHOUT IT.

  `Margin.republish` returns nil when this module is not the attached publisher
  -- going quiet is how `detach` hands the margins back to the shell's own
  layout, and re-stamping a config from a detached module would assert a layout
  at the moment it is not responsible for one.

  A PROBE THAT ONLY CALLS `Margin.tick` BY HAND IS NOT ATTACHED, so it measures
  a republish that correctly declines and reads it as a republish that does not
  work. `[MEASURED 2026-08-08]` that is exactly what the first run with the fix
  in place reported -- 24 passed, 4 failed, `# B/wired: cfg=NO band=NO tape=NO`,
  indistinguishable from no fix at all. The instrument was answering a different
  question, so the attachment is asserted below rather than assumed.

  The manual `Margin.tick(nil)` in `step` STAYS beside it: attach rides the
  frameskip service's exec hook, and a headless probe driving its own frames
  cannot count on that hook firing, so the hand call is what guarantees there is
  a band to lose in the first place. Publishing twice a tick costs one
  recomputation and cannot disagree with itself.
]]
Margin.attach(function() return nil end)
Dev.check(run, Margin.republish ~= nil and Margin.republish() ~= nil,
  "THIS MODULE IS THE ATTACHED PUBLISHER, so a nil from republish below means "
  .. "the rebuild failed rather than that it correctly declined. Without this "
  .. "line a probe that never attached would read a working fix as a broken one")

local FRAMES = tonumber(os.getenv("VSAV_HOLD") or "") or 130
local function step(set)
  pcall(joypad.set, set or {})
  Feed.publish()
  pcall(Strip.draw)          -- sets the legend rows and the tape payload
  Margin.tick(nil)           -- publishes config, band and tape
  VideoPublish.tick()        -- and the fifth publication, as register-after does
  emu.frameadvance()
end

for i = 1, FRAMES do
  if i % 20 < 10 then step{ [key("P2 Right")] = true }
  else                step{ [key("P1 Strong Punch")] = (i % 2 == 0) or nil } end
end

-- GATE ON WHAT THE RING PUBLISHES rather than "advance N frames and hope": a
-- seek into an underfilled ring refuses, and a refusal looks exactly like a
-- silent success.
local WANT = 90
for _ = 1, 240 do
  if rewind.count() >= WANT then break end
  step()
end
log(("# ring: count=%d oldest=%s newest=%s")
    :format(rewind.count(), tostring(rewind.oldest()), tostring(rewind.newest())))
Dev.check(run, rewind.count() >= WANT,
  ("the ring holds at least %d frames to seek within"):format(WANT))
if rewind.count() < WANT then Dev.finish(run) return end

-- WHICH REGION THE BAND LANDED IN, discovered rather than assumed: the
-- placement is a menu choice (MarginLayout.DEFAULT_PLACEMENT) and hardcoding
-- "bottom" would make a moved band read as a blanked one.
local REGION = nil
for _, r in ipairs(REGIONS) do
  if tape_at(r) then REGION = r break end
end
log("# region: " .. tostring(REGION))
Dev.check(run, REGION ~= nil,
  "a tape is published in SOME region before any seek -- without one there is "
  .. "no band for a scrub to blank and every check below would pass by saying "
  .. "nothing")
if not REGION then Dev.finish(run) return end

-- ---------------------------------------------------------------------
-- NON-VACUITY. There must be a timeline to lose.
-- ---------------------------------------------------------------------

local before = snapshot(REGION)
local g_before = Strip.layout(vsav.publishedlanes(0, MAX_AGE), nil,
                              Feed.recent(0), Feed.recent_events(0),
                              ScrubLive.classify(0, 120))
say("before", before)
log(("# before: layout=%s past-cells=%d recent=%d")
    :format(g_before and "yes" or "NO", g_before and #g_before.past or 0,
            #Feed.recent(0)))
Dev.check(run, before.cfg and before.band and before.tape and before.cells > 0,
  "THE BAND IS ON SCREEN BEFORE THE SEEK -- config fresh (so the region "
  .. "exists), band fresh, tape fresh and carrying cells. 0 of any of these "
  .. "and 'no band afterwards' proves nothing")
Dev.check(run, before.lanes, "and the projection is fresh before the seek")
Dev.check(run, g_before ~= nil and #g_before.past > 0,
  "and the strip lays out a tape with a past on it before the seek")
Dev.check(run, before.readout == true,
  "AND THE FIFTH PUBLICATION IS FRESH BEFORE THE SEEK -- vsav.publishedreadout "
  .. "answers, so there is a readout for a scrub to strand. A nil here is an "
  .. "older build without the read-back and every readout line below would be "
  .. "measuring its own absence")
Dev.check(run, type(before.cframe) == "number",
  "and emu.frame_confirmed() answers -- the whole recommendation in "
  .. "phobos/docs/unified-state-store.md rests on this counter, so a build "
  .. "without it cannot check any of it")

-- ---------------------------------------------------------------------
-- PHASE A -- THE CONTROL. Seek with nothing wired and watch the band go.
-- This is the defect, reproduced, and it is what makes phase B evidence.
-- ---------------------------------------------------------------------

local installed, why = MachineJump.install_rewind_hook()
Dev.check(run, installed == true,
  ("install_rewind_hook succeeded%s")
  :format(installed and "" or (" -- " .. tostring(why))))

--[[ WHEN DOES THE ANNOUNCEMENT ARRIVE, RELATIVE TO THE RAM SWAP?

  This settles a hypothesis that would otherwise send the fix to entirely the
  wrong place: that `rewind.registerseek` fires BEFORE the restored RAM is in,
  so a rebuild run from it stamps the publication with the tick being LEFT and
  the age test refuses it for the same reason it refused the old one. That
  would look identical to no fix at all, so it has to be measured rather than
  argued -- and the proposed remedy (route through `savestate.registerload`
  instead, which fires after a load by definition) is a large change to make on
  a guess.

  ONE READING DECIDES IT: 0xFF8081 sampled INSIDE the callback. If it equals
  the tick we are leaving, the callback is early and every rebuild wired to it
  is worthless. If it equals the tick we land on, the ordering is already right
  and the cure belongs elsewhere.

  `[ROM/source]` the same answer from the other side, and it is why no C++
  change is needed here: fbneo-rr src/burner/lua/lua_rewind.cpp:145 calls
  `RewindSeek(want)` and only then `RewindAnnounceSeek`, and RewindSeek
  (src/burner/rewind_buffer.cpp:164) is `SpecLoadFrom(...)` followed by a
  return -- synchronous, no deferral.

  AND `savestate.registerload` IS NOT AN OPTION ANYWAY: it fires from
  `CallRegisteredLuaLoadFunctions` (src/burner/lua/lua_savestate.cpp:80), which
  is on `savestate.load`'s path only. `SpecLoadFrom` -- the primitive the
  rewind ring restores through -- never reaches it, so a rewind seek fires NO
  load callback. Wiring one would also have been the original defect inverted:
  a file load declares history_survives = false and a seek declares it true
  (scripts/core/machine-jump.lua), so an undiscriminated load hook that forgets
  history would wipe the tape on every scrub.
]]
local in_cb = {}
MachineJump.subscribe{ name = "probe: when does the announcement arrive",
  fact = "anchors_survive",
  on_lost = function()
    in_cb.n = (in_cb.n or 0) + 1
    in_cb.tick = memory.readbyte(Frameskip.COUNTER_ADDR)
  end }

local BACK = 30
local a0 = memory.readbyte(Frameskip.COUNTER_ADDR)
local a0c = cframe_now()
Dev.check(run, rewind.seek(rewind.newest() - BACK) == true,
  "phase A's seek moved the machine")
local A = snapshot(REGION)
local a_fwd = ((A.tick - a0) + 256) % 256
say("A/control", A)
log(("# A/control: tick %d -> %d, which the modular age test reads as %d ticks "
     .. "old against a limit of %d"):format(a0, A.tick, a_fwd, MAX_AGE))
log(("# A/clocks: tick %d -> %d (%+d), cframe %s -> %s (%s)")
    :format(a0, A.tick, A.tick - a0, tostring(a0c), tostring(A.cframe),
            (a0c and A.cframe and (A.cframe - a0c) == 0) and "UNCHANGED"
              or "MOVED"))
Dev.check(run, a_fwd > MAX_AGE,
  ("THE STAMP CLOCK WENT BACKWARDS: 0xFF8081 %d -> %d, read as %d ticks old. "
   .. "This is the mechanism; if it fails, the seek did not move the game's "
   .. "own counter and nothing below means what it says"):format(a0, A.tick, a_fwd))
log(("# A/order: announcements=%s tick-inside-callback=%s (leaving=%d, "
     .. "landed=%d)"):format(tostring(in_cb.n), tostring(in_cb.tick), a0, A.tick))
Dev.check(run, in_cb.n == 1,
  "the seek announced EXACTLY ONCE -- 0 is the two-writers failure "
  .. "(scrub-live stands down for a hook that never fires), 2 means both wrote")
Dev.check(run, in_cb.tick == A.tick and in_cb.tick ~= a0,
  ("THE ANNOUNCEMENT ARRIVES AFTER THE RAM SWAP: 0xFF8081 read INSIDE the "
   .. "rewind.registerseek callback is %s, which is the tick landed on (%d) "
   .. "and not the one being left (%d). So a rebuild wired here stamps the "
   .. "LANDING tick and the age test accepts it -- the hook's ordering is not "
   .. "the bug, and routing through savestate.registerload instead would fix "
   .. "nothing (it does not fire on a seek at all: SpecLoadFrom never reaches "
   .. "CallRegisteredLuaLoadFunctions)")
  :format(tostring(in_cb.tick), A.tick, a0))
--[[ THE CONTROL, AND ITS MEANING CHANGED ON 2026-08-08. READ THIS BEFORE
  "FIXING" A RED LINE HERE.

  This used to assert `(not A.cfg) and (not A.band) and (not A.tape)` -- the
  WHOLE band refused with nothing wired -- and that was right while all three
  were stamped with the game's tick byte. `margin.publishconfig` is now stamped
  with SpecConfirmedFrame() instead (fbneo-rr src/burner/margin_publish.cpp,
  MarginConfigIsPublished), so it is EXPECTED FRESH here, with nothing wired at
  all. That is the fix, measured at the only place it can be seen in isolation.

  The control still controls, because BAND AND TAPE ARE STILL ON THE TICK BYTE
  and are asserted stale below. If those two came back fresh here, this build no
  longer ages publications against 0xFF8081 and phase B would be curing nothing.
]]
Dev.check(run, A.cfg,
  "DEFECT 1, THE CLOCK: THE CONFIG SURVIVES THE SEEK WITH NOTHING WIRED. It is "
  .. "stamped with SpecConfirmedFrame(), which does not step during a seek and "
  .. "does not step during a pause, so stamp == now and the age is 0 -- against "
  .. "a tick byte that just moved backwards by " .. tostring(BACK) .. ". A NO "
  .. "here is the pre-fix tree: the modular test read the same publication as "
  .. "225 ticks old and the shell fell back to DefaultConfig")
Dev.check(run, (not A.band) and (not A.tape),
  "AND THE TWO STILL ON THE TICK BYTE ARE REFUSED -- band stale, tape stale, "
  .. "with nothing wired. This is what keeps the line above meaningful: the "
  .. "defect still reproduces for every publication that was NOT converted, so "
  .. "the config's freshness is the clock and not the rig")
Dev.check(run, A.readout == false,
  "DEFECT 2, THE FIFTH PUBLICATION: the readout is refused too. It carries the "
  .. "same 0xFF8081 stamp (fbneo-rr src/burner/vsav_timeline_record.cpp:519) "
  .. "and the same > 8 refusal (:532), and until today it had NO entry in "
  .. "scripts/hooks/machine-jump-policy.lua -- so on the tree as it stood, this "
  .. "stayed NO through phase B as well, beside four yes")
Dev.check(run, a0c ~= nil and A.cframe == a0c,
  ("THE CONFIRMED FRAME DID NOT MOVE ACROSS THE SEEK: %s -> %s, against a tick "
   .. "byte that went %d -> %d. This is the property the whole recommendation "
   .. "rests on (phobos/docs/unified-state-store.md §2-3); any movement here "
   .. "refutes it and the clock swap above should be reverted")
  :format(tostring(a0c), tostring(A.cframe), a0, A.tick))

--[[ DEFECT 3 -- REFUSE READINGS, RETAIN FURNITURE.

  Judged separately from the clock ON PURPOSE, because the clock fix hides it:
  with the config now fresh after a seek, the stale branch is never taken here
  and a bug in it would go unnoticed until the next thing that strands a config.

  FORCING THE BRANCH RATHER THAN WAITING FOR IT. `margin.publishedconfig(-1)`
  passes maxAge = -1, so MarginConfigIsPublished's `age <= maxAge` is false for
  ANY age -- the same branch the renderer takes when it judges a config stale,
  reached deliberately. What comes back is MarginEffectiveConfig's answer for
  "I cannot trust this reading".

  WHAT IT MUST BE. The band's REGION, still named and still asking for width.
  Before this fix MarginEffectiveConfig returned DefaultConfig(), which carries
  NO BAND (margin_publish.cpp:106) -- so refusing a READING deleted the REGION
  it lives in, the game image grew into the hole, and the user reported the
  timeline "disappearing" rather than going blank. The chips and the tape inside
  it are readings and are still refused, so what draws is an EMPTY band saying
  "publisher stopped" (margin_panels.cpp DrawBand).
]]
local forced = margin.publishedconfig(-1)
local forced_r = forced and forced[REGION] or nil
log(("# stale-fallback: published=%s %s.content=%s want_px=%s")
    :format(tostring(forced and forced.published), tostring(REGION),
            tostring(forced_r and forced_r.content),
            tostring(forced_r and forced_r.want_px)))
Dev.check(run, forced ~= nil and forced.published == false,
  "the forced-stale read really did take the stale branch (published=false) -- "
  .. "without this the check below would be reading the fresh config and "
  .. "passing by measuring nothing")
Dev.check(run, forced_r ~= nil and forced_r.content == "band"
                and (forced_r.want_px or 0) > 0,
  "DEFECT 3: A CONFIG IT CANNOT TRUST STILL CARRIES THE BAND'S REGION -- "
  .. "content is still \"band\" and it still asks for width, so the region "
  .. "survives and draws EMPTY. \"none\" here is DefaultConfig() coming back, "
  .. "which is the pre-fix behaviour and is the whole visible symptom: "
  .. "rejecting a reading deleted the furniture it lives in")

-- ---------------------------------------------------------------------
-- PHASE B -- the same seek with the policy's rebuild attached, which is what
-- the running stack has.
--
-- MIRRORS scripts/hooks/machine-jump-policy.lua's THREE `republish` entries.
-- The policy itself cannot be required from a bare probe (it pulls the whole
-- training stack and its globals), so this calls the same three functions on
-- the same fact, in the same order. scripts/tests/scrub_rebuild_spec.lua's
-- three "the policy carries ... entry" cases are what stop the two drifting --
-- a mirror is only evidence if the original exists.
-- ---------------------------------------------------------------------

-- DELIBERATELY NOT AN EARLY RETURN when the function is missing. Phase B is
-- the whole point of this run, and stopping here on a build without the cure
-- would report ONE red line about a missing function instead of the six red
-- lines that say what the user sees. It runs either way.
Dev.check(run, type(Margin.republish) == "function",
  "Margin.republish() exists -- the band's three publications are stamped "
  .. "with the same clock the lanes are and nothing re-stamps them, so the "
  .. "timeline's REGION disappears for the whole time the machine is paused")
local margin_republish = type(Margin.republish) == "function"
                         and Margin.republish or function() end

MachineJump.subscribe{ name = "timeline republish (policy mirror)",
  fact = "anchors_survive", on_lost = function() Feed.republish() end }
MachineJump.subscribe{ name = "margin republish (policy mirror)",
  fact = "anchors_survive", on_lost = function() margin_republish() end }
-- THE THIRD MIRROR, added 2026-08-08. There is deliberately no
-- `VideoPublish.republish`: the readout holds no model of its own, so `tick`
-- re-samples memory and publishes, which IS the republish. Same call, same
-- fact, same order as the policy's `readout republish` entry.
MachineJump.subscribe{ name = "readout republish (policy mirror)",
  fact = "anchors_survive", on_lost = function() VideoPublish.tick() end }

-- Back to the present and refill, so phase B seeks from a live band rather
-- than from phase A's wreckage.
rewind.seeknewest()
for _ = 1, 20 do step() end
local b0state = snapshot(REGION)
local seq_b0  = Feed.history[0].seq
Dev.check(run, b0state.cfg and b0state.band and b0state.tape,
  "phase B seeks from a LIVE band -- without one the checks below would pass "
  .. "by measuring nothing")

local b0 = memory.readbyte(Frameskip.COUNTER_ADDR)
local b0c = cframe_now()
local moved_b = rewind.seek(rewind.newest() - BACK)
-- NOT ONE FRAME ADVANCED between the seek and this read, and none will be:
-- the real flow pauses the machine here, so whatever is readable at this
-- instant is everything the user gets to look at.
local B = snapshot(REGION)
local g_b = Strip.layout(vsav.publishedlanes(0, MAX_AGE), nil, Feed.recent(0),
                         Feed.recent_events(0), ScrubLive.classify(0, 120))
say("B/wired", B)
log(("# B/wired: moved=%s tick %d -> %d layout=%s past-cells=%d seq %s/%s")
    :format(tostring(moved_b), b0, B.tick, g_b and "yes" or "NO",
            g_b and #g_b.past or 0, tostring(seq_b0),
            tostring(Feed.history[0].seq)))
Dev.check(run, moved_b == true, "phase B's seek moved the machine")
Dev.check(run, ((B.tick - b0) + 256) % 256 > MAX_AGE,
  "and it moved the stamp clock backwards by more than the age limit, so the "
  .. "rebuild is being asked to cure a real staleness rather than none")
Dev.check(run, B.cfg,
  "THE CONFIG IS FRESH ON THE LANDING FRAME, so the shell uses the published "
  .. "layout instead of DefaultConfig -- the band REGION is still on screen. "
  .. "This is the check the previous fix's probe never made")
Dev.check(run, B.band, "the band's chips are fresh on the landing frame")
Dev.check(run, B.tape and B.cells > 0,
  "AND THERE IS A TIMELINE IN IT -- the tape reads back fresh with cells on "
  .. "it, which is the thing the user says disappears")
Dev.check(run, B.lanes,
  "the projection is fresh too (what the previous fix already covered)")
Dev.check(run, g_b ~= nil and #g_b.past > 0,
  "and the strip lays out a tape, past and claim together, on the frame the "
  .. "user is looking at")
Dev.check(run, B.readout == true,
  "AND THE FIFTH PUBLICATION IS FRESH TOO -- the readout republish entry added "
  .. "on 2026-08-08. Before it existed this line read readout=NO beside four "
  .. "yes, which is exactly the shape phobos/docs/unified-state-store.md §1 "
  .. "predicted and is why the count was under by one, twice")
Dev.check(run, b0c ~= nil and B.cframe == b0c,
  ("and the confirmed frame held across phase B's seek as well: %s -> %s "
   .. "(tick %d -> %d). Two seeks agreeing is the cheapest control there is")
  :format(tostring(b0c), tostring(B.cframe), b0, B.tick))
Dev.check(run, Feed.history[0].seq == seq_b0,
  "and the rebuild wrote NO history -- the past does not change when you "
  .. "rewind into it")

-- ---------------------------------------------------------------------
-- AND IT STAYS. "It comes back when advancing frames" means a check taken one
-- tick later passes while the bug is fully present, so the assertion that
-- matters is that this holds with the machine STANDING STILL.
-- ---------------------------------------------------------------------

local POLLS = 5
local held, moved_clock = 0, false
local held_readout, moved_cframe = 0, false
for i = 1, POLLS do
  -- Burn wall-clock without touching the machine. emu.frameadvance() here
  -- would BE the thing this loop exists to rule out.
  local x = 0
  for _ = 1, 200000 do x = x + 1 end
  local s = snapshot(REGION)
  if s.tick ~= B.tick then moved_clock = true end
  if s.cframe ~= B.cframe then moved_cframe = true end
  if s.readout then held_readout = held_readout + 1 end
  if s.cfg and s.band and s.tape and s.cells > 0 then held = held + 1 end
  log(("# B/poll %d: tick=%d (%s) cframe=%s (%s) cfg=%s band=%s tape=%s "
       .. "cells=%d readout=%s")
      :format(i, s.tick, s.tick == B.tick and "UNCHANGED" or "MOVED",
              tostring(s.cframe),
              s.cframe == B.cframe and "UNCHANGED" or "MOVED",
              yn(s.cfg), yn(s.band), yn(s.tape), s.cells, yn(s.readout)))
end
Dev.check(run, not moved_clock,
  ("the machine really was standing still for all %d polls -- 0xFF8081 never "
   .. "moved. If it did, a tick ran, and every 'still fresh' below is "
   .. "measuring the recovery instead of the pause"):format(POLLS))
Dev.check(run, not moved_cframe,
  ("AND THE CONFIRMED FRAME STOOD STILL THROUGH THE PAUSE TOO, for all %d "
   .. "polls. This is the second half of the property the clock swap rests on: "
   .. "a seek does not step it (asserted above) and neither does a pause, "
   .. "because RunFrame's `if (bPause && !bAppDoFast)` branch skips the whole "
   .. "emulation path. If it moved here, the config would age out while the "
   .. "user sits still, which is the old bug back in a new unit")
  :format(POLLS))
Dev.check(run, held == POLLS,
  ("and the band was drawable at EVERY ONE of the %d polls (%d) -- not just "
   .. "on the instant after the seek. This is the check the report 'it comes "
   .. "back when advancing frames' demands, because a one-shot taken a tick "
   .. "later passes with the bug at its worst"):format(POLLS, held))
Dev.check(run, held_readout == POLLS,
  ("and the readout held at every one of the %d polls too (%d) -- the fifth "
   .. "publication is on the tick byte still, so this is the republish entry "
   .. "working rather than the clock swap"):format(POLLS, held_readout))

-- ---------------------------------------------------------------------
-- PHASE C -- and the ordinary path still works. A rebuild that somehow left
-- the per-tick publisher wedged would be a worse bug than the one being fixed.
-- ---------------------------------------------------------------------

for _ = 1, 10 do step() end
local C = snapshot(REGION)
say("C/resume", C)
Dev.check(run, C.cfg and C.band and C.tape and C.cells > 0,
  "after resuming, the per-tick publisher still owns the band -- the rebuild "
  .. "did not wedge it")
Dev.check(run, C.readout == true,
  "and the per-frame readout publisher still owns the readout -- the republish "
  .. "entry did not wedge it either")
Dev.check(run, #Feed.recent(0) > 0,
  "and the feed is still recording history on the tick clock")

MachineJump.reset()
Dev.finish(run)
