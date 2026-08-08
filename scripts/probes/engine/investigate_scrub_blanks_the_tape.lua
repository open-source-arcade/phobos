--[[
  investigate_scrub_blanks_the_tape -- WHY THE TIMELINE DISAPPEARS WHEN YOU
  SCRUB BACKWARD, measured rather than argued.

  The user's words: "whenever scrobbling backward, the timeline disappears".
  Two fixes had already landed and it still reproduced, so this run is written
  to separate three candidate causes with ONE measurement each, and to say
  which of them is actually happening.

  THE EXPECTATION, WRITTEN DOWN FIRST SO A WRONG RESULT IS RECOGNISABLE:
  THE PAST DOES NOT CHANGE. Rewinding does not un-happen history. After a
  backwards seek the recorded ticks must still be in scripts/state/phase-feed.lua's
  ring, both seats, and the only thing that moved is the playhead.

  THE THREE CANDIDATES, and the line that decides each:

    1. NOBODY ANNOUNCES. scripts/state/scrub-live.lua's `announce` returns
       early when `MachineJump.rewind_hooked` is true, on the argument that the
       emulator is then the single writer. If the C++ callback does not fire
       for a Lua-initiated seek, two writers means NEITHER writes.
       -> `# announce: seeks=1 heard=N`. N must be exactly 1. ZERO AND TWO ARE
          BOTH DEFECTS and the module's own comment says so.

    2. THE HISTORY IS WIPED. `PhaseFeed.record` calls `forget` on a backwards
       jump it was not told about.
       -> `# past: recent before=H0 after=H1 seq=S0/S1`. H1 must equal H0.

    3. THE PUBLICATION EXPIRES, WHICH IS THE ONE THIS RUN WAS WRITTEN FOR.
       fbneo-rr stamps every publication with the GAME's own tick counter
       (0xFF8081, src/burner/vsav_timeline_record.cpp:412 and
       src/burner/margin_publish.cpp:183/342/412) and rejects it when
       `((now - stamp) + 256) % 256 > max_age`. A rewind seek moves that byte
       BACKWARDS, so a seek of N ticks makes every publication read as
       (256 - N) ticks old -- stale for every N from 1 to 247. The projection
       is still stored; only the age test hides it.
       -> `# lanes: stored=yes fresh=no` is the defect, and the two together
          are the proof: the same buffer answers when asked with a wide enough
          max_age and refuses at 8.

  AND THE CONSEQUENCE THAT MAKES IT VISIBLE: scripts/ui/phase-strip.lua's
  `layout` returns nil when there is no publication, so the intact PAST is not
  laid out either -- the whole tape goes, not just the claim. Then
  `ScrubLive.pause_after_seek` (landed 2026-08-08 01:49) stops the machine, so
  no tick runs, so nothing republishes, so it STAYS gone until the user
  unpauses. That is the reported symptom exactly.

  WHAT THIS RUN CANNOT SEE. The pause itself: `Dev.begin` drives frames rather
  than going through `GameLoop.tick()`, which is the only consumer of the
  request (see verify_machine_jump_seam.lua, same limitation, same reason). And
  no mouse is pressed -- the click path is verify_scrub_click.lua's. This is
  the SEEK's effect on the publication and on the ring, which is what the three
  candidates are about.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/investigate_scrub_blanks_the_tape.lua \
      --log investigate_scrub_blanks_the_tape.log \
      --marker SCRUB_BLANK_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it, so the log lands at
  scripts/probes/engine/investigate_scrub_blanks_the_tape.log.

  WHAT A PASS LOOKS LIKE, once the fix is in -- specific enough that a WRONG
  result is recognisable as one:

    SUMMARY: 21 passed, 0 failed
    # tick: 0xFF8081 before=T0 after=T1 delta=-31      (delta NEGATIVE, ~ -31)
    # announce: seeks=1 heard=1 hooked=true
    # past: recent before=100 after=100 seq 130/130    (before == after)
    # lanes: stored=yes fresh=NO                       (STILL no -- see below)
    # layout: with-pub=yes without-pub=yes past-cells=45   (both, and equal:
    #   `with-pub` passes the nil `fresh` above, so the two agree by
    #   construction once the past no longer depends on a claim)
    # republish: players=2 fresh-after=yes recent=100 seq=130
    # B/wired: moved=true fresh-before=yes fresh-after=yes layout=yes
    #          past-cells=34 seq 150/150       (seq identical either side)

  MEASURED GREEN 2026-08-08 on build/debug/fbneods.exe of 10:23: 21 passed, 0
  failed, and `# announce: seeks=1 heard=1 hooked=true landed=101` -- which is
  the first live measurement that `rewind.registerseek` fires for a seek made
  from Lua. The two-writers hypothesis (the hook installed, the callback never
  firing, so scrub-live stands down and nobody announces) is REFUTED.

  IT TIMED OUT TWICE BEFORE THAT, at 240s and 200s, with the emulator's known
  intermittent spin -- 103% CPU on the main thread, workers in futex_wait, ten
  log lines written. A TIMEOUT IS NOT A RESULT (phobos/CLAUDE.md); the third
  attempt on a cleared rig ran to SUMMARY in under a minute.

  READ `# lanes: fresh=NO` CAREFULLY, because it is the one line that looks
  like a failure and is not. The C++ age test is arithmetically correct and
  cannot be fixed from Lua: a byte counter cannot tell a 31-tick jump backwards
  from a 225-tick-old publication. What changes is that the tape no longer
  depends on the answer (`without-pub=yes`) and that the rebuild re-stamps it
  (`fresh-after=yes`). The two checks that assert on freshness are therefore
  the ones AFTER the republish, not before it.

  AND WHAT IT LOOKED LIKE BEFORE THE FIX, measured on 73ae439 -- run it there to
  see it again:

    SUMMARY: 10 passed, 5 failed
    # lanes: stored=yes fresh=NO       <- the publication is there and hidden
    # layout: with-pub=NO without-pub=NO past-cells=0
                                       <- so the intact past is not drawn either

  `# lanes: stored=yes fresh=no` is the load-bearing line. If `stored` is also
  no, the publication was never made and this run is measuring a different bug;
  if both are yes before any fix, the freshness story is wrong and every line
  under it is a coincidence.

  `lemalta status` must be EMPTY first -- a second instance stalls inside
  Dev.begin's settle and looks exactly like a hang in here.
]]

local Dev         = require 'scripts.dev.harness'
local Feed        = require 'scripts.state.phase-feed'
local Strip       = require 'scripts.ui.phase-strip'
local Margin      = require 'scripts.ui.margin'
local ScrubLive   = require 'scripts.state.scrub-live'
local MachineJump = require 'scripts.core.machine-jump'
local Frameskip   = require 'scripts.state.frameskip'

local run = Dev.begin{
  title = "why a backwards scrub blanks the tape",
  log = "investigate_scrub_blanks_the_tape.log", marker = "SCRUB_BLANK_DONE",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

-- ---------------------------------------------------------------------
-- The build's own surface, before anything is measured on it
-- ---------------------------------------------------------------------

local have_pub = type(vsav) == "table" and type(vsav.publishlanes) == "function"
                 and type(vsav.publishedlanes) == "function"
Dev.check(run, have_pub, "this build has vsav.publishlanes / publishedlanes")

local have_ring = ScrubLive.ring() ~= nil
Dev.check(run, have_ring, "this build has the rewind ring bound to Lua")

if not (have_pub and have_ring) then
  log("# stopping: without both of these every check below would be measuring "
      .. "a build that cannot do this, which is a different finding from a "
      .. "blanked tape")
  Dev.finish(run)
  return
end

-- ---------------------------------------------------------------------
-- Fill a tape, the way register-start would
-- ---------------------------------------------------------------------

Strip.attach()

local FRAMES = tonumber(os.getenv("VSAV_HOLD") or "") or 130
local function step(set)
  pcall(joypad.set, set or {})
  Feed.publish()
  Margin.tick(nil)
  emu.frameadvance()
end

for i = 1, FRAMES do
  if i % 20 < 10 then step{ [key("P2 Right")] = true }
  else                step{ [key("P1 Strong Punch")] = (i % 2 == 0) or nil } end
end

-- GATE ON WHAT THE RING PUBLISHES rather than "advance N frames and hope": a
-- seek into an underfilled ring refuses, and a refusal looks exactly like a
-- silent announcement.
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

-- ---------------------------------------------------------------------
-- NON-VACUITY. Every check after the seek is about something CHANGING, and a
-- tape that was empty to begin with would pass all of them by saying nothing.
-- ---------------------------------------------------------------------

local before_recent = #Feed.recent(0)
local before_seq    = Feed.history[0].seq
local pub_before    = vsav.publishedlanes(0, 8)
local g_before      = Strip.layout(pub_before, nil, Feed.recent(0),
                                   Feed.recent_events(0), ScrubLive.classify(0, 120))
log(("# before: recent=%d seq=%s lanes=%s layout=%s past-cells=%d")
    :format(before_recent, tostring(before_seq),
            pub_before and "fresh" or "NONE", g_before and "yes" or "NO",
            g_before and #g_before.past or 0))
Dev.check(run, before_recent >= 20,
  ("the feed recorded a past to lose (%d ticks) -- 0 would pass every check "
   .. "below by saying nothing"):format(before_recent))
Dev.check(run, pub_before ~= nil,
  "a projection is published and FRESH before the seek")
Dev.check(run, g_before ~= nil and #g_before.past > 0,
  "the strip lays out a tape with a past on it before the seek")

-- ---------------------------------------------------------------------
-- THE SEEK
-- ---------------------------------------------------------------------

local heard = { n = 0 }
MachineJump.subscribe{ name = "probe witness", fact = "anchors_survive",
  on_lost = function(ev) heard.n = heard.n + 1; heard.last = ev end }

-- INSTALL THE EMULATOR-SIDE PRODUCER, because that is what the live stack has
-- and it is the half the announcement hypothesis is about.
-- scripts/hooks/register-start.lua:58 calls this; a bare probe has no
-- register-start, so it is called here. Without it a direct `rewind.seek` from
-- Lua announces NOTHING and `heard` reads 0 -- which is a fact about this
-- probe, not about the build, and reading it as the latter would be the
-- instrument answering a different question.
local installed, why = MachineJump.install_rewind_hook()
Dev.check(run, installed == true,
  ("install_rewind_hook succeeded%s")
  :format(installed and "" or (" -- " .. tostring(why))))

local BACK   = 30
local target = rewind.newest() - BACK
local t0 = memory.readbyte(Frameskip.COUNTER_ADDR)
local moved = rewind.seek(target)
local t1 = memory.readbyte(Frameskip.COUNTER_ADDR)
Dev.check(run, moved == true, ("rewind.seek(%d) moved the machine"):format(target))

-- The tick counter is a byte, so state the jump in the modular arithmetic the
-- C++ freshness test actually uses -- a raw subtraction would report a
-- backwards jump of 30 as +226 and read as a very old publication, which is
-- precisely the confusion this run is about.
local fwd  = ((t1 - t0) + 256) % 256
local back = 256 - fwd
log(("# tick: 0xFF8081 before=%d after=%d delta=-%d (as the C++ age test sees "
     .. "it: %d ticks 'old')"):format(t0, t1, back, fwd))
Dev.check(run, fwd > 8,
  ("THE STAMP CLOCK WENT BACKWARDS: 0xFF8081 %d -> %d, which the modular age "
   .. "test reads as %d ticks old against a limit of 8. This is the mechanism; "
   .. "if it fails, the seek did not move the game's own counter and the whole "
   .. "story below is wrong"):format(t0, t1, fwd))

log(("# announce: seeks=1 heard=%d hooked=%s landed=%s")
    :format(heard.n, tostring(MachineJump.rewind_hooked),
            heard.last and tostring(heard.last.cframe) or "nil"))
Dev.check(run, heard.n == 1,
  "the seek announced EXACTLY ONCE -- with the emulator hook installed, a bare "
  .. "rewind.seek from Lua must reach the seam. 0 is the two-writers failure "
  .. "(scrub-live stands down for a hook that never fires); 2 means both wrote")

-- ---------------------------------------------------------------------
-- CANDIDATE 2 -- the past. THE PAST DOES NOT CHANGE.
-- ---------------------------------------------------------------------

local after_recent = #Feed.recent(0)
local after_seq    = Feed.history[0].seq
log(("# past: recent before=%d after=%d seq %s/%s")
    :format(before_recent, after_recent, tostring(before_seq), tostring(after_seq)))
Dev.check(run, after_recent == before_recent and after_seq == before_seq,
  "THE PAST DID NOT CHANGE across the seek -- the ring still holds every tick "
  .. "it held, which is the whole premise of scrubbing into it")

-- ---------------------------------------------------------------------
-- CANDIDATE 3 -- the publication. STORED, AND HIDDEN BY ITS OWN AGE TEST.
-- ---------------------------------------------------------------------

local stored = vsav.publishedlanes(0, 250)
local fresh  = vsav.publishedlanes(0, 8)
log(("# lanes: stored=%s fresh=%s")
    :format(stored and "yes" or "NO", fresh and "yes" or "NO"))
Dev.check(run, stored ~= nil,
  "the projection is STILL STORED after the seek (asked with a wide max_age) "
  .. "-- if this fails the publication was never made and this run is "
  .. "measuring a different bug")
-- ASSERTED AS A PAIR, and this is the whole finding. `stored` and not `fresh`
-- says the publication survived the jump and its own freshness clock hid it.
-- NOT asserted as `fresh == nil` alone: that would be a check that goes red the
-- day somebody legitimately fixes the C++ side, and it would read as a
-- regression rather than as the improvement it is.
Dev.check(run, stored ~= nil and fresh == nil,
  "THE MECHANISM: the projection is there and the 8-tick age test refuses it, "
  .. "because the stamp clock went backwards with the machine. If `fresh` is "
  .. "yes here, this build no longer measures age against 0xFF8081 and the "
  .. "phase-B cure below is a cure for nothing")

-- ---------------------------------------------------------------------
-- THE CONSEQUENCE -- the strip refuses to lay out a past it still holds
-- ---------------------------------------------------------------------

local g_with    = Strip.layout(fresh, nil, Feed.recent(0),
                               Feed.recent_events(0), ScrubLive.classify(0, 120))
local g_without = Strip.layout(nil, nil, Feed.recent(0),
                               Feed.recent_events(0), ScrubLive.classify(0, 120))
log(("# layout: with-pub=%s without-pub=%s past-cells=%d")
    :format(g_with and "yes" or "NO", g_without and "yes" or "NO",
            g_without and #g_without.past or 0))
Dev.check(run, g_without ~= nil and #g_without.past > 0,
  "THE PAST DRAWS WITHOUT A PUBLICATION. The recorded ticks are the feed's, "
  .. "not the projection's; a strip that needs a fresh claim to draw history "
  .. "blanks the whole tape whenever the claim expires")
Dev.check(run, g_with ~= nil and #g_with.past == #g_without.past,
  "and the tape is the same tape either way -- the publication adds a claim, "
  .. "it does not decide whether there is a past")

-- ---------------------------------------------------------------------
-- THE FIX -- rebuilding the view, which is what a savestate load already does
-- and what a scrub did not
-- ---------------------------------------------------------------------

if type(Feed.republish) ~= "function" then
  Dev.check(run, false,
    "PhaseFeed.republish() exists -- the view has to be REBUILT after a jump, "
    .. "not merely preserved; suppression keeps the data and nothing "
    .. "recomputes the publication the surfaces actually read")
  MachineJump.reset()
  Dev.finish(run)
  return
end

-- Called directly first, on the frame the run is already standing on: the
-- narrow claim, before the wired one.
local n = Feed.republish()
local after_direct = vsav.publishedlanes(0, 8)
log(("# republish: players=%s fresh-after=%s recent=%d seq=%s")
    :format(tostring(n), after_direct and "yes" or "NO", #Feed.recent(0),
            tostring(Feed.history[0].seq)))
Dev.check(run, after_direct ~= nil,
  "PhaseFeed.republish() re-stamps the projection at the tick the machine "
  .. "actually landed on, so the panel and the strip have something fresh to "
  .. "read for the whole time the machine is paused")
Dev.check(run, #Feed.recent(0) == before_recent
               and Feed.history[0].seq == before_seq,
  "and it did NOT append a tick -- a rebuild of the view must not write "
  .. "history, or the tape gains a tick that never happened")

-- ---------------------------------------------------------------------
-- PHASE B -- the same seek with the policy's entry attached, which is what
-- the running stack has. Measured after the defect rather than instead of it:
-- a cure whose defect cannot be reproduced is not evidence.
-- ---------------------------------------------------------------------

-- MIRRORS scripts/hooks/machine-jump-policy.lua's `timeline republish` entry.
-- The policy itself cannot be required here -- it pulls the whole training
-- stack, which a bare probe has no globals for -- so this calls the same
-- function on the same fact, exactly as scrub_click_spec's mirror does. The
-- spec case "the policy actually carries the entry the mirror mirrors" is what
-- stops the two drifting apart.
MachineJump.subscribe{ name = "timeline republish (policy mirror)",
  fact = "anchors_survive", on_lost = function() Feed.republish() end }

rewind.seeknewest()
for _ = 1, 20 do step() end
local pub_b0 = vsav.publishedlanes(0, 8)
local seq_b0 = Feed.history[0].seq
local target_b = rewind.newest() - BACK
local moved_b = rewind.seek(target_b)
-- NOT A SINGLE FRAME ADVANCED between the seek and this read. That is the
-- point: the machine is paused on the frame it landed on in the real flow, so
-- whatever is readable HERE is everything the user gets to look at.
local fresh_b = vsav.publishedlanes(0, 8)
local g_b = Strip.layout(fresh_b, nil, Feed.recent(0), Feed.recent_events(0),
                         ScrubLive.classify(0, 120))
log(("# B/wired: moved=%s fresh-before=%s fresh-after=%s layout=%s "
     .. "past-cells=%d seq %s/%s")
    :format(tostring(moved_b), pub_b0 and "yes" or "NO",
            fresh_b and "yes" or "NO", g_b and "yes" or "NO",
            g_b and #g_b.past or 0, tostring(seq_b0),
            tostring(Feed.history[0].seq)))
Dev.check(run, moved_b == true and pub_b0 ~= nil,
  "phase B seeks from a live publication -- without one the line below would "
  .. "pass by measuring nothing")
Dev.check(run, fresh_b ~= nil,
  "AND THE SEAM CURES IT: with the policy's rebuild attached, the projection "
  .. "is fresh the instant the seek returns -- no tick has run, and none will "
  .. "while the machine is paused")
Dev.check(run, g_b ~= nil and #g_b.past > 0,
  "so the strip lays out a tape, past and claim together, on the frame the "
  .. "user is looking at")
Dev.check(run, Feed.history[0].seq == seq_b0,
  "and the rebuild still wrote no history -- the past does not change when "
  .. "you rewind into it")

MachineJump.reset()
Dev.finish(run)
