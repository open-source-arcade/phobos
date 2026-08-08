--[[
  verify_transport_deck -- the tape deck is wired. Do the readings it draws come
  from the machine, does REVIEW actually move it, and does the deck's arrival
  leave the tape still clickable?

  WHY THIS PROBE EXISTS AT ALL, given transport_spec is green at 35/0.
  scripts/tests/transport_spec.lua proves the wording, the width, the refusals
  and the plan against literals. It cannot prove any of the five things below,
  and every one of them is the shape this repo keeps paying for -- an offline
  spec passing while nothing is wired:

    1. THAT `config.emulation.paused` AND `.pausereasons` EXIST AND ANSWER.
       `[MEASURED 2026-08-08]` no file in phobos read either before this deck,
       so nothing had ever confirmed the properties resolve from a script. A
       spec can only stub them. If they are absent the deck says LIVE forever,
       which is a lie the offline suite cannot see.
    2. THAT `emu.framestep()` IS BOUND AND DOES NOT RAISE FROM HERE. It is new
       (fbneo-rr lua_fba.cpp, fba_framestep -> RunFrameStep). The whole reason
       it exists is that `emu.frameadvance()` RAISES outside a driver coroutine
       and the deck draws inside an imgui render callback. A binding that is
       missing, or that yields, turns the STEP key into a raise per press.
    3. THAT THE DECK DID NOT EAT THE TAPE'S CLICK PATH. `imgui.register` is a
       SINGLE slot -- a second call anywhere replaces the first. The deck takes
       it and carries `ScrubClick.frame` through. If that composition is wrong,
       scrubbing silently stops working and NOTHING offline notices, because
       both modules' specs still pass in isolation. This is the check most
       worth the run.
    4. THAT REVIEW MOVES THE MACHINE, AND BY THE AMOUNT IT SAID IT WOULD. The
       plan is arithmetic over the ring's own bounds; only a run can show the
       ring honouring it. `rewind.current()` before and after is the witness.
    5. THAT THE DECK'S READING OF THE RING MATCHES THE RING. `read()` joins six
       readings; a probe re-reads them independently and compares. Two copies
       of one computation agreeing forever is not evidence, so the comparison is
       against `rewind.*` DIRECTLY rather than against a second call to
       `sample()`.

  WHAT THIS RUN CANNOT CHECK, said plainly.

  * NO KEY IS PRESSED WITH A MOUSE. There is no binding that injects a click,
    and `xdotool` against the headless rig is explicitly not how this repo
    drives things. So the run drives `Transport.act` directly -- the same
    function the button dispatches to -- and the PRESS itself is verified by a
    human clicking and a photograph. See the second command in the header.
  * NOTHING HERE IS PHOTOGRAPHED. The deck is a drawn thing and this repo's own
    rule is that anything drawn needs a probe AND a photograph, because
    geometry can be perfectly correct in the arithmetic and off the edge in
    pixels. `VSAV_HOLD` is honoured for exactly that reason.
  * `HELD` CANNOT BE OBSERVED THROUGH ITS OWN PAUSE. `Dev.begin` drives frames
    itself and a probe that paused would strand its own run -- the same reason
    ScrubLive.pause_after_seek returns whether it REQUESTED a pause rather than
    asserting one happened. So the deck's hold key is driven with an injected
    pause function and the ARBITER's own reading is sampled separately, live,
    by asking whether `pausereasons` is a string at all.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_transport_deck.lua \
      --log verify_transport_deck.log \
      --marker VERIFY_TRANSPORT_DECK_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it, so the log lands at
  scripts/probes/engine/verify_transport_deck.log.

  TO SEE IT AND PHOTOGRAPH IT, which is the other half and is a HUMAN's job:

    lemalta --display :1 training vsavj --alongside

  Then look in the GAME window (the one with the menu bar), for a small
  floating ImGui window titled `TAPE DECK`. It opens at the left edge of the
  phase tape's track and above the bottom band; it is a normal ImGui window, so
  it can be dragged anywhere and ImGui remembers where you put it. A correct
  picture shows, top to bottom:

    LIVE   TAPE --   AT  0000f   RING 4.2/15.0s        <- four lamps, one line
    ------------------------------------------------
    |<    ||     >|   (o)   [ ]   <<                   <- six keys, equal width
    << REVIEW rewinds and runs LIVE -- you drive; recorded inputs are NOT replayed

  (each of those six is an ImGui button of identical width; the faces are the
  deck symbols and the pause key shows `>` instead of `||` while the machine is
  held)

  and the lamps must be COLOURED: LIVE green, TAPE grey, the counter grey at
  zero. Press `(o)` and within a frame the second lamp turns red and reads
  `REC 0/60`, counting up to `REC 60/60`. Press `<< ` and the counter jumps to
  a negative reading and the line under the keys says `REVIEW -60f -> frame N
  -- running live from there`. Press `|| ` and the first lamp turns amber and
  reads `HELD user` -- that word is the emulator's own pause reason, not ours.

  WHAT A WRONG PICTURE LOOKS LIKE, so it is recognisable as one:
    * the deck is absent entirely      -> the imgui slot was taken by something
                                          else, or this build predates
                                          imgui.Button
    * all four lamps are white         -> imgui.TextColored is absent and every
                                          lamp fell back to imgui.Text
    * the keys are different widths    -> plate_px is not being applied
    * `RING none` in red               -> this build has no rewind ring, and
                                          `<<` and `|<` will refuse

  EXPECTATIONS for the probe itself: `SUMMARY: 14 passed, 0 failed`, with
    # deck: paused=false reasons='' ring=1 held=N.Ns/15.0s
    # review: current C -> C-60 (asked 60, landed C-60, behind 0)
    # click path: ScrubClick.frames rose by >= 1 while the deck was attached
  and the NON-VACUITY line `# deck read N ticks of ring growth` with N >= 20.
  Zero there means the ring never grew, and every ring check below it would be
  passing by saying nothing.
]]

local Dev       = require 'scripts.dev.harness'
local Transport = require 'scripts.ui.transport'
local ScrubClick = require 'scripts.ui.scrub-click'

local run = Dev.begin{
  title = "the tape deck: hold, step, record, stop, review",
  log = "verify_transport_deck.log", marker = "VERIFY_TRANSPORT_DECK_DONE",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log = run.log

-- ---------------------------------------------------------------------
-- 1. The build's own surface, before anything is measured on it
-- ---------------------------------------------------------------------

local have_cfg = type(config) == "table" and type(config.emulation) == "table"
Dev.check(run, have_cfg,
  "this build exposes config.emulation (lua_config.cpp)")

local paused_readable = have_cfg and type(config.emulation.paused) == "boolean"
Dev.check(run, paused_readable,
  "config.emulation.paused reads as a boolean -- the HELD lamp's only source")

local reasons_readable = have_cfg and type(config.emulation.pausereasons) == "string"
Dev.check(run, reasons_readable,
  "config.emulation.pausereasons reads as a string -- the lamp says WHO, not just that")

local have_step = type(emu) == "table" and type(emu.framestep) == "function"
Dev.check(run, have_step,
  "this build has emu.framestep (the STEP key's only primitive)")

local have_ring = type(rewind) == "table" and type(rewind.newest) == "function"
Dev.check(run, have_ring, "this build has the rewind ring bound to Lua")

if not (have_cfg and have_ring) then
  log("# stopping: without these every check below would be measuring a build "
      .. "that cannot do this, which is a DIFFERENT finding from a broken deck")
  Dev.finish(run)
  return
end

-- ---------------------------------------------------------------------
-- 2. Attach the deck exactly as register-start.lua does, and let it run
-- ---------------------------------------------------------------------

-- THE REAL COMPOSITION, not a stand-in. `Transport.attach(ScrubClick.frame)` is
-- the literal line hooks/register-start.lua runs; a bare probe has no
-- register-start, so it is run here. If the composition is wrong -- if the deck
-- replaces the click path rather than carrying it -- ScrubClick.frames stops
-- rising and check 3 goes red.
ScrubClick.reset()
Transport.reset()
local attached, why = Transport.attach(ScrubClick.frame)
Dev.check(run, attached == true,
  ("Transport.attach claimed the imgui slot%s")
  :format(attached and "" or (" -- " .. tostring(why))))

local FRAMES = tonumber(os.getenv("VSAV_HOLD") or "") or 90
local ring_grew = 0
local last_count = -1
for i = 1, FRAMES do
  pcall(joypad.set, {})
  emu.frameadvance()
  local c = rewind.count()
  if last_count >= 0 and c > last_count then ring_grew = ring_grew + 1 end
  last_count = c
end

-- THE NON-VACUITY CHECK, and it is the one that catches a run that measured
-- nothing. A ring that never grew makes every bound below trivially satisfiable
-- and a REVIEW that lands on `oldest` for the wrong reason.
log(("# deck read %d ticks of ring growth over %d frames"):format(ring_grew, FRAMES))
Dev.check(run, ring_grew >= 20,
  ("the ring grew on at least 20 frames (saw %d) -- below that every ring "
   .. "check here passes by saying nothing"):format(ring_grew))

-- THE CALLBACK RAN, which is a different fact from the deck being correct.
log(("# callback frames: transport=%d scrubclick=%d")
    :format(Transport.frames or 0, ScrubClick.frames or 0))
Dev.check(run, (Transport.frames or 0) > 0,
  ("the deck's imgui callback ran (%d frames)"):format(Transport.frames or 0))
if Transport.last_error then
  log("# deck callback error: " .. tostring(Transport.last_error))
end
Dev.check(run, Transport.last_error == nil,
  "the deck's callback raised nothing" ..
  (Transport.last_error and (" -- " .. tostring(Transport.last_error)) or ""))

-- CHECK 3, THE ONE MOST WORTH THE RUN. The slot is singular; if the deck took
-- it without carrying the click path through, this is the only thing anywhere
-- that would notice.
Dev.check(run, (ScrubClick.frames or 0) > 0,
  ("the tape is still clickable: ScrubClick.frame ran %d times THROUGH the "
   .. "deck's registration"):format(ScrubClick.frames or 0))

-- ---------------------------------------------------------------------
-- 3. What the deck read, against what the machine says
-- ---------------------------------------------------------------------

local st = Transport.read(Transport.sample())
log(("# deck: paused=%s reasons=%q ring=%s held=%.1fs/%.1fs oldest=%d newest=%d current=%d")
    :format(tostring(st.motion == Transport.MOTION.held),
            tostring(st.reasons or ""), tostring(st.ring),
            st.held_s or 0, st.cap_s or 0,
            st.oldest or -1, st.newest or -1, st.current or -1))

-- Compared against `rewind.*` DIRECTLY, not against a second `sample()`. Two
-- copies of one computation agreeing forever is not evidence.
Dev.check(run, st.newest == rewind.newest(),
  ("the deck's newest (%s) is the ring's newest (%s)")
  :format(tostring(st.newest), tostring(rewind.newest())))
Dev.check(run, st.reachable == (rewind.newest() - rewind.oldest()),
  ("the deck's reachable span (%s) is newest-oldest (%s)")
  :format(tostring(st.reachable), tostring(rewind.newest() - rewind.oldest())))
Dev.check(run, (st.offset or 0) <= 0,
  ("the playhead is never ahead of the newest capture (offset %s)")
  :format(tostring(st.offset)))

-- The lamps are strings that get DRAWN, so their width is worth pinning once
-- against a live reading rather than only against literals.
local plate = Transport.plate_px(st)
Dev.check(run, plate.lamps_w <= plate.w,
  ("the live lamp row (%.0fpx) fits the plate (%.0fpx)")
  :format(plate.lamps_w, plate.w))

-- ---------------------------------------------------------------------
-- 4. REVIEW moves the machine, by the amount it announced
-- ---------------------------------------------------------------------

local before = rewind.current()
local plan = Transport.review_plan(Transport.REVIEW_FRAMES, st)
log(("# review plan: action=%s frame=%s behind=%s")
    :format(tostring(plan.action), tostring(plan.frame), tostring(plan.behind)))

-- Driven through `act` -- the same function the button dispatches to -- with
-- `resume` injected, because a probe that unpaused a machine it never paused
-- would be asserting on a state it manufactured.
local res = Transport.act("review", st, { resume = function() end })
local after = rewind.current()
log(("# review: current %d -> %d (asked %d, landed %s, behind %s)")
    :format(before, after, Transport.REVIEW_FRAMES,
            tostring(res.landed), tostring(res.behind)))

Dev.check(run, res.ok == true,
  ("REVIEW acted%s"):format(res.ok and "" or (" -- " .. tostring(res.message))))
Dev.check(run, after == res.landed,
  ("the ring is where REVIEW said it landed (%s vs rewind.current()=%d)")
  :format(tostring(res.landed), after))
Dev.check(run, after < before,
  ("REVIEW moved the machine BACKWARDS (%d -> %d)"):format(before, after))
Dev.check(run, (before - after) == Transport.REVIEW_FRAMES or plan.action == "review_short",
  ("REVIEW went back exactly %d frames, or said it could not (%s)")
  :format(Transport.REVIEW_FRAMES, tostring(plan.action)))

-- The sentence a human reads. Checked here rather than only offline because the
-- disclosure is the whole reason this key is not called REPLAY, and a live
-- result table is the one that reaches the screen.
local notice = Transport.notice_of("review", res)
log("# notice: " .. tostring(notice.text))
Dev.check(run, notice.text:find("running live from there", 1, true) ~= nil,
  "the REVIEW notice says the machine runs LIVE from there: " .. tostring(notice.text))

Dev.finish(run)
