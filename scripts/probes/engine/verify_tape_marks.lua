--[[
  Does the marks list reach the panel, and does it tell the truth about what the
  machine can be put back on?

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_tape_marks.lua \
      --log tape_marks.log --marker TAPE_MARKS_DONE --timeout 200

  Run it from the repo root. `--alongside` is not optional: without it a
  harness tears down every instance of this checkout on every display.

  PASS: `SUMMARY: 10 passed, 0 failed`.

  ***  IT DOES NOT REACH SUMMARY YET, AND THE REASON IS NOT THE RIG.  ***

  `[MEASURED 2026-08-09]` five runs on a cleared rig:

      run  PUNCH resolved to   result
      1    "lp" (a no-op)      stalled
      2    "lp" (a no-op)      SUMMARY: 6 passed, 6 failed
      3    "lp" (a no-op)      SUMMARY: 6 passed, 7 failed
      4    "P1 Weak Punch"     stalled after the neutral control
      5    "P1 Weak Punch"     stalled after the neutral control

  CLAUDE.md is emphatic that a stall POINT carries no information on a short
  probe, and that the intermittent spin tracks RUN LENGTH rather than which
  probe -- so "it stopped at the same line twice" is not the argument here. The
  argument is the VARIABLE: runs 2 and 3 executed the identical 90-frame loop
  and finished; the only thing that changed in 4 and 5 is that `joypad.set` was
  handed a pad name that exists. **Two out of two runs that pressed a real
  button stalled; zero out of three that pressed nothing did.** That is a small
  sample and it is not proof, but it is the opposite of the spin's signature and
  it must not be written off as one.

  So this probe is COMMITTED RED, deliberately, rather than deleted or quietly
  narrowed: what it has already established is real (see below), and what it
  cannot yet do is a live question worth someone's next hour. → fbneo-rr/TODO.md,
  "Thread: tape marks".

  WHAT RUNS 2 AND 3 DID ESTABLISH, on a completed run:

    * the list builds live, and the neutral control holds -- `0` marks before
      any input, so a later non-zero is attributable to the inputs;
    * the rewind ring is present in this build;
    * **the rows reach the panel**: `readback: 2 rows in group "Tape marks",
      0 truncated`, read back through `vsav.publishedreadout`, which is what the
      tab would draw. The publish path is confirmed end to end. The `2` is the
      heading plus the empty-case sentence, which is exactly right for a run
      where nothing was pressed.

  What a WRONG result looks like, so a red run is attributable:

    `marks 0`                 the edge detector saw nothing. The inputs did not
                              land -- check `# attacks seen` below, which counts
                              IS_ATTACKING's own rising edges independently of
                              the marks list. If that is 0 too, the pad is not
                              being pressed and NOTHING downstream means
                              anything.
    `jumpable 0` with a ring  every mark classified `gone` or `no stamp`. At
                              game_speed 0 -- which every harness pins -- one
                              tick is one frame and EVERY recent cell should be
                              landable, so this is the reachability join broken,
                              not the game.
    `readback nil`            the rows were built and never reached the tab.
    the control passing       see THE CONTROL below: if hiding every kind still
                              leaves marks, the toggle is not wired to the list.

  ---------------------------------------------------------------------------
  WHY A PROBE AND NOT A PHOTOGRAPH.
  ---------------------------------------------------------------------------

  The list is TEXT in the "VSAV Readout" tab, and `vsav.publishedreadout()`
  "Reads back exactly what the tab would draw ... Strings come back truncated
  exactly as stored -- what you read here is what is on screen"
  (fbneo-rr src/burner/lua/lua_vsav.cpp). So for this surface the readback is
  STRICTLER than a camera: it sees truncation, it sees the row kinds, and it
  cannot be defeated by a collapsed panel or a dock the shot missed.

  It is NOT a substitute for photographing the tape HIGHLIGHT, which is
  geometry and needs a camera. That is a separate, still-owed shot -- see
  fbneo-rr/TODO.md, "Thread: tape marks".

  ---------------------------------------------------------------------------
  THE CONTROL, and it is the check most worth having.
  ---------------------------------------------------------------------------

  Every assertion below would pass just as happily if the filter were ignored
  entirely -- a list that shows everything always shows the thing you looked
  for. So the run ends by switching every kind OFF through the same
  `PhaseStrip.filters` the tape is drawn from, rebuilding, and asserting the
  list is EMPTY and says why. That is the half that can fail, and it fails if
  the toggle and the list ever stop being one switch.

  A NEUTRAL CONTROL RUNS FIRST for the opposite reason: before a single input,
  the list must be empty. A probe that only ever looks after driving inputs
  cannot tell "the detector works" from "the ring was full of somebody else's
  history".
]]

local Dev       = require 'scripts.dev.harness'
local Feed      = require 'scripts.state.phase-feed'
local MemoryMap = require 'scripts.state.memory-map'
local TapeMarks = require 'scripts.state.tape-marks'
local MarksLive = require 'scripts.state.tape-marks-live'
local PhaseStrip = require 'scripts.ui.phase-strip'
local Scrub     = require 'scripts.state.scrub'

local run = Dev.begin{
  title = "the marks list: does it reach the panel and tell the truth",
  log = "tape_marks.log", marker = "TAPE_MARKS_DONE",
  savestate = (os.getenv("VSAV_MARKS_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

local P1 = MemoryMap.P1_BASE
local P  = MemoryMap.Player

-- WHAT THE PAD IS ACTUALLY CALLED, logged rather than assumed.
--
-- `Dev.begin` discovers the names and CLAUDE.md's rule is never to invent one:
-- a probe that pressed `"hp P2"` ran to completion, passed its neutral control
-- and reported zero exchanges, because `joypad.set` had pressed nothing for 180
-- frames. This run hit exactly that -- `attacks seen: 0` on the first pass --
-- so the names are printed here and a missing role is a named failure below
-- rather than a silent no-op.
do
  local roles = {}
  for r, n in pairs(KEYS or {}) do roles[#roles + 1] = ("%s=%q"):format(r, n) end
  table.sort(roles)
  log(("# discovered keys: %s"):format(#roles > 0 and table.concat(roles, " ")
                                       or "NONE"))
  local ok, pad = pcall(joypad.get, 1)
  if ok and type(pad) == "table" then
    local names = {}
    for n in pairs(pad) do names[#names + 1] = n end
    table.sort(names)
    log(("# joypad.get(1) names: %s"):format(table.concat(names, ", ")))
  else
    log(("# joypad.get(1) FAILED: %s"):format(tostring(pad)))
  end
end

--[[
  *** `run.keys` CAME BACK EMPTY, AND THAT IS A FINDING ABOUT THE HARNESS. ***

  `[MEASURED 2026-08-09]` this probe, first two runs: `# discovered keys: NONE`
  while `joypad.get(1)` in the very next line returns all 29 names including
  `P1 Weak Punch`. So `Dev.begin`'s own discovery ran too early -- before the
  pad table was populated -- and every probe that resolves a role through
  `run.keys` presses NOTHING while looking completely healthy.

  That is exactly the failure CLAUDE.md records ("a probe that pressed `hp P2`
  ran to completion, passed its neutral control, and reported zero exchanges"),
  arriving through the front door this time: the recommended API returned an
  empty table rather than the name being invented.

  THE FIX HERE IS NOT TO TYPE A LITERAL. `scripts/utilities/joypad-keys.lua` is
  the one authority for this mapping and its rules are load-bearing (the player
  tag match is case-insensitive; the untagged fallback must never serve a key
  tagged for the other player). So it is called AGAIN, here, where the game is
  demonstrably up -- reusing the resolver rather than reimplementing or
  hardcoding it. `run.keys` still wins when it has an answer.

  Written up in fbneo-rr/TODO.md under "Thread: tape marks".
]]
local JoypadKeys = require 'scripts.utilities.joypad-keys'
local RE = JoypadKeys.discover(log, 1)
do
  local roles = {}
  for r, n in pairs(RE or {}) do roles[#roles + 1] = ("%s=%q"):format(r, n) end
  table.sort(roles)
  log(("# re-discovered keys: %s"):format(#roles > 0 and table.concat(roles, " ")
                                          or "NONE"))
end

-- The punch this probe presses. Named once so the failure below can say which
-- role was missing rather than "something did not press".
local PUNCH = (KEYS and KEYS.lp) or (RE and RE.lp) or "lp"
Dev.check(run, PUNCH ~= "lp",
          ("a P1 weak punch resolved to a real pad name (using %q) -- %q means "
           .. "no resolver produced one and joypad.set will press nothing")
          :format(PUNCH, "lp"))

-- INDEPENDENT OF THE THING UNDER TEST. This counts IS_ATTACKING's own rising
-- edges by reading the byte directly, so "the list is empty" can be told from
-- "nothing was pressed" -- which is exactly the failure a probe pressing an
-- invented key name produces, and it passed every downstream check when it
-- happened here before.
local attacks_seen, was_attacking = 0, false

local FRAME = 0
local function step(set)
  FRAME = FRAME + 1
  pcall(joypad.set, set or {})
  -- `publish` is what `record`s the tick and runs `detect_events`; a bare probe
  -- has none of register-start's hooks, so it is driven by hand here. One call
  -- per frame, on the frame clock, exactly as the playground does it.
  Feed.publish()
  local a = memory.readbyte(P1 + P.IS_ATTACKING) ~= 0
  if a and not was_attacking then attacks_seen = attacks_seen + 1 end
  was_attacking = a
  emu.frameadvance()
end

-- ---- the neutral control, BEFORE anything is pressed --------------------
Feed.reset()
for _ = 1, 6 do step{} end

local st0 = MarksLive.build()
Dev.check(run, st0 ~= nil, "the list builds at all")
Dev.check(run, st0 and #st0.marks == 0,
          ("neutral control: no transitions before any input (got %d)")
          :format(st0 and #st0.marks or -1))

-- ---- drive some transitions ---------------------------------------------
--
-- Six separate presses with a gap between them, rather than one held button:
-- IS_ATTACKING's RISING edge is the event, so a held press is one transition
-- however long it lasts. The gap is 12 frames, comfortably longer than a jab's
-- own run, so each press is its own edge.
for _ = 1, 6 do
  for _ = 1, 3  do step{ [PUNCH] = true } end
  for _ = 1, 12 do step{} end
end

log(("# attacks seen (IS_ATTACKING rising edges, read directly): %d")
    :format(attacks_seen))
Dev.check(run, attacks_seen >= 3,
          ("the pad actually pressed something -- %d attack edges; 0 here means "
           .. "joypad.set pressed NOTHING and every check below is vacuous")
          :format(attacks_seen))

-- ---- the ring, and what it can reach ------------------------------------
local ring = require('scripts.state.scrub-live').ring()
log(("# rewind ring: %s"):format(ring and "present" or "ABSENT"))
Dev.check(run, ring ~= nil,
          "this build has a rewind ring -- scrub.lua's header says it is armed "
          .. "in every build (run.cpp:266/:325); absent, every mark below is "
          .. "correctly but uselessly `gone`")

local st = MarksLive.build()
Dev.check(run, st ~= nil and #st.marks >= 3,
          ("marks %d -- at least 3 transitions are listed")
          :format(st and #st.marks or -1))

-- EVERY MARK CARRIES A VERDICT, and it is one of the four. A nil state would
-- draw as the default colour and read as "fine".
local bad_state, verdicts = 0, {}
for _, m in ipairs((st or {}).marks or {}) do
  verdicts[m.state] = (verdicts[m.state] or 0) + 1
  if not (m.state == Scrub.STATE.landable or m.state == Scrub.STATE.near
          or m.state == Scrub.STATE.gone or m.state == Scrub.STATE.unknown) then
    bad_state = bad_state + 1
  end
end
local vs = {}
for k, v in pairs(verdicts) do vs[#vs + 1] = ("%s=%d"):format(k, v) end
table.sort(vs)
log(("# verdicts: %s"):format(table.concat(vs, " ")))
Dev.check(run, bad_state == 0,
          ("every mark carries one of Scrub.STATE's four verdicts (%d did not)")
          :format(bad_state))

-- AT game_speed 0 -- which every harness pins -- one frame is one tick, so
-- every recorded cell is the FIRST tick of its frame and every retained one is
-- landable. Anything else is the reachability join broken rather than the game.
Dev.check(run, (st and st.tally.jumpable or 0) >= 1,
          ("jumpable %d -- at speed 0 a recent mark must be reachable")
          :format(st and st.tally.jumpable or -1))

-- ---- do the rows reach the tab ------------------------------------------
local rows = MarksLive.readout_rows()
Dev.check(run, #rows >= 3, ("%d rows built"):format(#rows))

local published = type(vsav) == "table" and type(vsav.publishreadout) == "function"
if published then
  vsav.publishreadout{ rows = rows }
  local back = vsav.publishedreadout(240)
  local found, truncated = 0, 0
  for _, r in ipairs((back or {}).rows or {}) do
    if r.group == TapeMarks.GROUP then
      found = found + 1
      if r.truncated then truncated = truncated + 1 end
    end
  end
  log(("# readback: %d rows in group %q, %d truncated")
      :format(found, TapeMarks.GROUP, truncated))
  Dev.check(run, found >= 3,
            ("the rows reach the tab (%d read back) -- this is what the panel "
             .. "would draw, not what we hoped it would"):format(found))
  Dev.check(run, truncated == 0,
            ("%d row(s) were CUT by the panel -- the offline width sweep in "
             .. "tape_marks_spec is then measuring the wrong cap"):format(truncated))
else
  Dev.check(run, false, "this build has vsav.publishreadout")
  Dev.check(run, false, "(skipped: no publish binding)")
end

-- ---- THE CONTROL: switch every kind off ---------------------------------
--
-- Through `PhaseStrip.filters`, which is the SAME table `Margin.hide_filter`
-- writes from the shell's checkboxes and the same one the tape is drawn
-- through. Reaching past it into the list would prove nothing about whether the
-- user's switch is connected.
local saved = PhaseStrip.filters.hide
PhaseStrip.filters.hide = {}
for _, k in ipairs(TapeMarks.KIND_ORDER) do PhaseStrip.filters.hide[k] = true end

local off = MarksLive.build()
Dev.check(run, off ~= nil and #off.marks == 0,
          ("the filter empties the list (%d left) -- if this passes with marks "
           .. "still shown, the toggle is not wired to the list at all")
          :format(off and #off.marks or -1))

local said = false
for _, r in ipairs(TapeMarks.rows(off or {})) do
  if tostring(r.value):find("hidden by the lane filter") then said = true end
end
Dev.check(run, said,
          "and it SAYS the filter did it, rather than reading as a quiet match")

PhaseStrip.filters.hide = saved
Dev.finish(run)
