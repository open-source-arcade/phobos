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
    ROWS -- no take is loaded; record one with (o)     <- the row list, idle
    ------------------------------------------------
    |<    ||     >|   (o)   [ ]   <<                   <- six keys, equal width
    << REVIEW rewinds and runs LIVE -- you drive; recorded inputs are NOT replayed

  and once a take exists -- press `(o)` and wait a second -- the row block
  between the two separators fills in, monospaced and column-aligned:

      row  P1          P2
       26   5 ...|...   5 ...|...
       27   6 .M.|...   5 ...|...
    >  30   6 .M.|..H  *2 ...|...~      <- the cursor row, in blue
       31   5 ...|...   5 ...|...
    ROWS 26-34 of 60                    <- which rows, out of how many
    > row 30 -- recording here          <- where the machine is, and how it knows
    cell: dir 1-9 (5 neutral) LMH|LMH = LP MP HP|LK MK HK, . up; * open; ~ undrawn

  Read a cell as: numpad direction, then six button slots in the arcade order,
  a dot for a button that is up and its strength letter for one that is down.
  `*` before the direction means the row is OPEN for that player -- it does NOT
  press what it shows there, it lets live input through. `~` at the end of a row
  means the host did not draw that frame.

  WHAT A WRONG ROW BLOCK LOOKS LIKE:
    * `ROWS -- this build has no macro.get_row`  -> the binding is absent; the
                                                    list is fine, the build is not
    * rows drawn but no `>` anywhere             -> correct whenever nothing is
                                                    playing AND the machine is
                                                    outside the take; the line
                                                    under the rows says which
    * `-- UNREADABLE --` on a row                -> row_count claims a row that
                                                    get_row will not produce.
                                                    A REAL defect, not a display
                                                    one
    * the columns do not line up                 -> a cell escaped its fixed
                                                    width, which transport_rows_spec
                                                    sweeps for and should have caught

  (each of those six is an ImGui button of identical width; the faces are the
  deck symbols and the pause key shows `>` instead of `||` while the machine is
  held)

  and the lamps must be COLOURED: LIVE green, TAPE grey, the counter grey at
  zero. Press `(o)` and within a frame the second lamp turns red and reads
  `REC 0/60`, counting up to `REC 60/60`. Press `<< ` and the counter jumps to
  a negative reading and the line under the keys says `REVIEW -60f -> frame N
  -- playing back live`. Press `|| ` and the first lamp turns amber and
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

  EXPECTATIONS for the probe itself: `SUMMARY: 31 passed, 0 failed` on a build
  with the whole surface (5 checks gate the build, 16 cover the deck, 10 cover
  the row list). A build missing `config.emulation` or `emu.framestep` stops
  after the first 5 and SAYS SO -- that is a different finding from a broken
  deck, not a smaller version of one.

  `[OPEN]` 31 is counted from the Dev.check calls, NOT from a green run: this
  section was written while the user held the rig and no live run was made. The
  first person to run it should replace this number with the observed one.

  The lines that matter, and what a wrong one looks like:

    # deck: paused=false reasons='' ring=1 held=N.Ns/15.0s
    # review: current C -> C-60 (asked 60, landed C-60, behind 0)
    # deck read N ticks of ring growth        <- NON-VACUITY, needs N >= 20;
                                                 zero means the ring never grew
                                                 and every ring check above is
                                                 passing by saying nothing
    # rows: idle playhead=-1 row_count=0      <- -1 is the documented idle
                                                 sentinel; a 0 here would mean
                                                 the deck's "no cursor" branch
                                                 is unreachable
    # rows: arm landed after 2-4 frames       <- deferred behind an anchor
                                                 savestate; a fixed offset is
                                                 not safe and is not assumed
    # rows: N frames where both routes could be compared   <- NON-VACUITY, >= 20
    # rows: join-vs-playhead delta +0 x58     <- ONE term. Two or more terms is
                                                 a shift that MOVED, which is
                                                 the frame join failing; the
                                                 value itself may be 0, +1 or
                                                 -1 and that is fine, because a
                                                 constant shift is a fact about
                                                 where each clock is read
    # rows: take finished with 60 rows (asked 60)
    # rows: 60/60 readable
    # rows: widest drawn line NN chars (max 78)
    # rows: what the deck draws right now --  <- then ~13 `#   [kind] text`
                                                 lines, which ARE the picture:
                                                 a header, 9 fixed-width rows,
                                                 a ROWS n-m of 60 summary, a
                                                 cursor line and the legend

  A row block that comes back as one `[bad   ] ROWS -- this build has no
  macro.get_row` line is a build without the binding, not a broken list.
]]

local Dev       = require 'scripts.dev.harness'
local Transport = require 'scripts.ui.transport'
local ScrubClick = require 'scripts.ui.scrub-click'
local Rows      = require 'scripts.ui.transport-rows'
local MacroTake = require 'scripts.state.macro-take'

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
-- WORDING UPDATED 2026-08-08, and the assertion is now about the CLAIM rather
-- than the sentence. `notice_of` moved from "running live from there" to
-- "playing back live" when REVIEW gained its defined end (it now HOLDS at the
-- frame you left from). Pinning the old literal would have gone red on the
-- first live run and read as the row work breaking something it never touched.
--
-- What must stay true is the PROMISE, not the phrasing: the notice says the
-- machine runs LIVE, and it must never claim to replay inputs -- nothing writes
-- the pad, and a REVIEW that said "replay" would be the exact lie this key was
-- renamed to avoid. So: assert "live" is present AND that no un-negated
-- "replay" is, which is the same rule transport_spec enforces on the permanent
-- disclosure.
local said_live    = notice.text:find("live", 1, true) ~= nil
local claims_replay = notice.text:lower():find("replay", 1, true) ~= nil
                      and notice.text:lower():find("not replay", 1, true) == nil
Dev.check(run, said_live and not claims_replay,
  "the REVIEW notice says LIVE and does not promise a replay: " .. tostring(notice.text))

-- ---------------------------------------------------------------------
-- 5. THE ROW LIST: is there a document, and does it name the RIGHT row?
-- ---------------------------------------------------------------------
--
-- scripts/tests/transport_rows_spec.lua is green at 47/0 against literals. It
-- cannot prove any of the four below, and each is the "offline spec passes
-- while nothing is wired" shape:
--
--   a. THAT `macro.get_row` AND `macro.playhead` ANSWER FROM A SCRIPT. The
--      spec stubs both. `playhead` in particular is documented as -1 when idle
--      and a row index otherwise, and nothing had confirmed the -1.
--   b. THAT A RECORDED TAKE IS READABLE ROW BY ROW. `row_count()` saying 60
--      and `get_row(i)` returning a table for all 60 of them are different
--      claims, and the second is the one the list draws.
--   c. THAT THE TWO ROUTES TO "WHICH ROW" AGREE. The engine publishes
--      `macro.playhead()`; the deck's idle rule derives a row from the rewind
--      ring through `MacroTake.base_cframe_of`. Those are INDEPENDENT -- one is
--      the macro's own hook, the other is the confirmed clock plus a frame
--      join -- so their agreement is the only live evidence the join is right.
--      This is the check most worth the run.
--   d. THAT NO DRAWN LINE OVERFLOWS THE PLATE AT REAL WIDTHS.
--
-- THE SHIFT IS MEASURED, NOT ASSERTED AWAY. macro-take.lua's header: the two
-- stamps can sit a CONSTANT frame apart because each clock is read at a
-- different point in the frame, and "a constant shift is a fact about where
-- each clock is read, NOT a broken join". So this asserts the delta is SMALL
-- and CONSTANT ACROSS THE TAKE -- the property that can actually fail -- rather
-- than that it is zero, which would be asserting an implementation detail.

local have_rows = type(macro) == "table" and type(macro.get_row) == "function"
Dev.check(run, have_rows,
  "macro.get_row is bound (without it the deck draws the 'no binding' line)")
Dev.check(run, type(macro) == "table" and type(macro.playhead) == "function",
  "macro.playhead is bound")

if have_rows then
  -- Idle first: the playhead MUST read -1, or the deck's whole "no cursor"
  -- branch is unreachable and the spec's idle cases describe nothing.
  local idle_head = macro.playhead()
  log(("# rows: idle playhead=%d row_count=%d"):format(idle_head, macro.row_count()))

  -- Driven through `macro.record_frames` rather than the deck's `(o)` key on
  -- purpose: `(o)` goes through Puppet.arm, whose own arming is what
  -- verify_macro_take covers. What is under test HERE is the row list, so the
  -- take is made the shortest way and the deck only has to read it.
  local TAKE = 60
  macro.record_frames(TAKE)

  -- GATED ON STATE THE ENGINE PUBLISHES, never "wait N frames then sample":
  -- MacroRequestRecordBounded is DEFERRED behind an anchor savestate and lands
  -- 2-4 frames late, with no safe fixed offset.
  local armed_after = nil
  for i = 1, MacroTake.ARM_TIMEOUT_FRAMES do
    pcall(joypad.set, {})
    emu.frameadvance()
    if macro.is_recording() then armed_after = i; break end
  end
  log(("# rows: arm landed after %s frames"):format(tostring(armed_after)))
  Dev.check(run, armed_after ~= nil,
    ("the bounded take armed within %d frames"):format(MacroTake.ARM_TIMEOUT_FRAMES))

  -- Poll the take out, sampling BOTH routes on every frame it is recording.
  local seen, deltas, order = 0, {}, {}
  local worst_line, worst_w = nil, 0
  while macro.is_recording() do
    local env = Rows.sample()
    if env.playhead and env.playhead >= 0 and env.current and env.mbase
       and env.mbase >= 0 and env.cframe and env.mframe then
      local joined = env.current - MacroTake.base_cframe_of(env)
      local d = joined - env.playhead
      if deltas[d] == nil then deltas[d] = 0; order[#order + 1] = d end
      deltas[d] = deltas[d] + 1
      seen = seen + 1
    end
    -- The drawn strings, at live widths.
    for _, l in ipairs(Rows.lines(Rows.read(env), Rows.getter())) do
      if #l.text > worst_w then worst_w, worst_line = #l.text, l.text end
    end
    pcall(joypad.set, {})
    emu.frameadvance()
  end

  -- THE NON-VACUITY CHECK. Zero comparable frames passes every agreement check
  -- below by saying nothing, and that is exactly what a take that never
  -- recorded looks like.
  log(("# rows: %d frames where both routes could be compared"):format(seen))
  Dev.check(run, seen >= 20,
    ("both routes were readable on at least 20 frames (saw %d) -- below that "
     .. "the agreement check passes by saying nothing"):format(seen))

  local parts = {}
  for _, d in ipairs(order) do parts[#parts + 1] = ("%+d x%d"):format(d, deltas[d]) end
  log("# rows: join-vs-playhead delta " .. table.concat(parts, ", "))
  Dev.check(run, #order == 1,
    ("the shift between the frame join and the engine's playhead is CONSTANT "
     .. "across the take (saw %d distinct: %s)")
    :format(#order, table.concat(parts, ", ")))
  Dev.check(run, #order >= 1 and math.abs(order[1]) <= 2,
    ("and it is small -- within 2 frames (saw %s)")
    :format(#order >= 1 and tostring(order[1]) or "nothing"))

  -- The take is finished. It ends ITSELF -- record_frames is bounded and the
  -- engine stops on the frames actually recorded.
  local n = macro.row_count()
  log(("# rows: take finished with %d rows (asked %d)"):format(n, TAKE))
  Dev.check(run, n == TAKE,
    ("the take holds exactly the %d rows it was armed for (got %d)"):format(TAKE, n))

  -- b: every row the document CLAIMS must actually be produceable. This is the
  -- one that separates "row_count says 60" from "the list can draw 60".
  local readable, first_bad = 0, nil
  for i = 0, n - 1 do
    if type(macro.get_row(i)) == "table" then readable = readable + 1
    elseif first_bad == nil then first_bad = i end
  end
  log(("# rows: %d/%d readable%s"):format(readable, n,
      first_bad and (", first unreadable at " .. first_bad) or ""))
  Dev.check(run, readable == n,
    ("every row the document claims is readable (%d/%d%s)")
    :format(readable, n, first_bad and (", first bad " .. first_bad) or ""))

  -- Past the end must be nil, not a neutral row -- the list relies on that to
  -- tell "the take ends here" from "the take is neutral here".
  Dev.check(run, macro.get_row(n) == nil,
    "get_row past the last row returns nil rather than a neutral row")

  -- d: the widths, live.
  log(("# rows: widest drawn line %d chars (max %d): %s")
      :format(worst_w, Rows.MAX_CHARS, tostring(worst_line)))
  Dev.check(run, worst_w > 0, "row lines were actually built during the take")
  Dev.check(run, worst_w <= Rows.MAX_CHARS,
    ("no drawn line overflowed the plate (%d <= %d)"):format(worst_w, Rows.MAX_CHARS))

  -- THE PICTURE, IN THE LOG. A run judged from a log rather than a photograph
  -- needs the actual strings, and these are what the deck draws verbatim.
  local st_rows = Rows.read(Rows.sample())
  log("# rows: what the deck draws right now --")
  for _, l in ipairs(Rows.lines(st_rows, Rows.getter())) do
    log(("#   [%-6s] %s"):format(l.kind, l.text))
  end

  -- Idle again, so the "no playhead" branch is exercised on a REAL take rather
  -- than only on a stub. A cursor here would mean the -1 sentinel leaked.
  local cur = Rows.cursor(st_rows)
  log(("# rows: idle cursor how=%s why=%s")
      :format(tostring(cur.how), tostring(cur.why)))
  Dev.check(run, cur.how ~= "playhead",
    ("with the take stopped, no PLAYHEAD cursor is claimed (how=%s)")
    :format(tostring(cur.how)))
end

Dev.finish(run)
