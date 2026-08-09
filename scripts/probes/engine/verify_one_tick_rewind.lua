--[[
  verify_one_tick_rewind -- ONE TICK INTO THE PAST, THEN ONE TICK FORWARD.
  IS THE TIMELINE PRESERVED, AND DOES THE PICTURE FOLLOW THE MACHINE?

  THE DEFECT THIS IS ABOUT. Drawing is a side effect of STEPPING, and nothing
  else in the build regenerates the picture. `RunFrame(_, bPause = 1, _)` takes
  the `if (bPause) { GetInput(false); }` arm and never runs the driver, so XBuf
  is not regenerated and `VidPaint` faithfully repaints whatever was last
  drawn. That is correct while the machine is merely stopped and wrong the
  moment something MOVES it without stepping it: a rewind seek restores RAM and
  CPU but not the framebuffer, so the screen shows the frame you LEFT while the
  machine sits on the frame you LANDED on. It corrects itself on the next frame
  advance, because advancing renders. Reported live by the user 2026-08-08;
  fixed by a `VidRedraw()` in run.cpp's paused branch, and exposed to Lua as
  `emu.redraw()` so it can be measured at all.

  WHY A PROBE COULD NOT SEE IT UNTIL NOW, and this is why it survived three
  "fixed" reports with green probes: `ScrubLive.pause_after_seek` returns false
  when a harness drives its own frames -- deliberately, so a probe cannot
  strand itself paused -- so no probe reaches `RunIdle`'s paused branch at all.
  THIS PROBE STILL DOES NOT REACH IT. It measures the MECHANISM that branch
  calls, through `emu.redraw()`, on the ordinary running path.

  THE ORDERING THIS PROBE IS BUILT ON, and it is the whole reason a Lua-side
  measurement is possible (fbneo-rr/src/burner/win32/run.cpp):

    RunFrame  494  SpecStep(..., SPEC_DRAW)      <- the frame's picture is drawn
    RunFrame  512  FBA_LuaFrameBoundary          <- emu.frameadvance() RETURNS HERE
    RunIdle   707  VidPaint(3)                   <- gui.register callbacks fire

  So the script body, right after `emu.frameadvance()` returns, sits BETWEEN
  the draw and the paint. A seek plus `emu.redraw()` there lands in the paint
  that follows, and the `gui.register` callback sees the redrawn picture on
  that same paint. Nothing else in the Lua surface has that window.

  WHY EVERY BOUNDARY, AND WHY EACH PHASE IS PRIMED FIRST. `RunIdle` runs a
  variable number of frames per paint -- mid-frames `RunFrame(0, 0, 1)` then
  one drawn end-frame, and only then `VidPaint`. The script resumes at EVERY
  frame's boundary, drawn or not, so a seek done at one arbitrary boundary can
  be overwritten by a later frame's draw before the paint arrives. Every phase
  below therefore repeats its work at every boundary until the callback has
  actually taken a shot. `[MEASURED 2026-08-08]` only 11 of 40 driven ticks are
  ever painted on this rig, about one paint per 3.6 frames.

  Each phase also runs PRIME iterations with the camera off before it records.
  Without that the shot can land on the loop's FIRST iteration, whose machine
  state is whatever the previous phase left rather than what the phase sets up
  -- and the CPS2 sprite buffers (below) need two iterations to converge. That
  was not hypothetical: the first version had no priming and two consecutive
  runs disagreed on ORACLE(N), 3435407065 vs 3494408161, from that alone.

  HOW A REFERENCE PICTURE IS OBTAINED. An earlier version fingerprinted every
  tick of forward play and looked for an adjacent PAIR of frame numbers to use
  as (N-1, N). At one paint per 3.6 frames there is essentially never one; the
  run reported `# pair: N-1=nil N=nil` and correctly refused a verdict. So
  pictures are RECONSTRUCTED on demand instead:

    ORACLE(f)  seek to f-1 at every boundary, no redraw. The drawn end-frame
               advances f-1 -> f through the ORDINARY render path and the paint
               shows f. Also the DEFECT in one line: the machine is standing on
               f-1 while the screen shows f.
    MATCHED(f) let the end-frame step to f exactly as ORACLE(f) does, then
               `emu.redraw()` BEFORE seeking back. Same machine state, same
               renderer state, different render entry -- CpsRedraw/DoDraw(1)
               instead of Cps2Frame/CpsDraw/DoDraw(CpsRecalcPal).

  MATCHED(f) == ORACLE(f) IS THE ORACLE OF THIS PROBE. It is equality against
  an independently produced picture, so a redraw that drew garbage, drew
  nothing, or drew a stale buffer all fail it. A change-detector would not.

  WHAT A BACKWARDS SEEK CANNOT YET RECOVER -- `[MEASURED 2026-08-08]`, and it
  is the finding this run exists to pin down. After `rewind.seek(N-1)` plus
  `emu.redraw()` the picture is a THIRD fingerprint: not the frame you left
  (good -- the redraw did happen and the screen no longer lies about which
  frame it is showing) and not frame N-1's real picture either. The cause is in
  the driver, not in the redraw:

    fbneo-rr/src/burn/drv/capcom/cps_obj.cpp:77-92 -- the extracted CPS2 object
    list is `static struct ObjFrame of[3]` with `nFrameCount = 2`, "CPS2
    sprites lagged by 1 frame and double buffered", indexed by
    `static INT32 nGetNext`. `CpsObjGet()` fills of[nGetNext] from sprite RAM
    each frame and the draw reads the OTHER buffer.
    fbneo-rr/src/burn/drv/capcom/cps_mem.cpp:384 -- `CpsAreaScan` scans
    CpsRam708, nCpsObjectBank and the 68000, and mentions `of`, `ObjMem` and
    `nGetNext` NOWHERE. Grep it: none of them is in the savestate.

  So one frame's worth of sprite state lives outside every savestate and every
  rewind snapshot. Restore a state and the backgrounds, palettes and scroll are
  the frame you landed on while the SPRITES are the frame the emulator last
  stepped -- whether the picture is regenerated by a redraw or by stepping.
  That was a pre-existing savestate defect this probe surfaced, and it is
  FIXED as of 2026-08-09: `of[]`, `ObjMem` and `nGetNext` are in `CpsAreaScan`
  now, appended LAST because a state blob is a flat untagged positional stream
  and an insertion anywhere else silently shifts every following area. So the
  `[OPEN]` branch this probe used to log is a `Dev.check` now, and reverting
  that scan addition turns it red.

  ASSERT THE EQUALITY, NEVER A FIXED FINGERPRINT. When the fix landed, the
  prediction "FRESH becomes 653493881" was WRONG, instructively: `ORACLE(f)` is
  itself reconstructed by seeking to `f-1` and re-advancing, so the oracle path
  ran through the very unrestored sprite ring the defect was about. All three
  fingerprints moved together. A pinned constant would have failed a correct
  fix; the invariant that survives is that FRESH and ORACLE(N-1) AGREE.

  NON-VACUITY, AND IT SUPPRESSES THE VERDICT. On a static screen every equality
  here is trivially true. Two gates: at least 6 DISTINCT fingerprints across
  forward play, and ORACLE(N) must differ from ORACLE(N-1) -- if adjacent ticks
  looked identical, "right" and "stale" would be the same fingerprint. Either
  gate red prints INCONCLUSIVE and NO verdict, because this repo has shipped a
  probe that printed a conclusion while its own non-vacuity gate was red
  (scripts/probes/video/investigate_render_determinism.lua, first live run).

  THE FINGERPRINT is the djb2-at-a-257-byte-stride walk from
  scripts/probes/video/investigate_render_determinism.lua, reused rather than
  rewritten. It is a fingerprint, not a proof of equality: it can miss a
  difference, it cannot invent one. Every grab happens INSIDE the gui.register
  callback -- XBuf is a pointer into a D3D texture that is UnlockRect()ed a few
  lines after FBA_LuaGui() stores it (fbneo-rr/src/intf/video/win32/
  vid_directx9.cpp:960-968), so a grab from the script body reads unlocked
  memory.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_one_tick_rewind.lua \
      --log verify_one_tick_rewind.log \
      --marker ONE_TICK_REWIND_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it, so the log lands at
  scripts/probes/engine/verify_one_tick_rewind.log.

  `lemalta status` must be EMPTY first -- a second instance stalls inside
  Dev.begin's settle and looks exactly like a hang in here.

  WHAT A PASS LOOKS LIKE, specific enough that a wrong result is recognisable
  as a wrong one rather than as "some checks failed":

  `[MEASURED 2026-08-09]` on the default savestate, twice, byte-identical:

    SUMMARY: 19 passed, 0 failed
    # shot: 384x224
    # forward: 40 tail ticks, 11 painted, 11 distinct
    # target: N=103 N-1=102 N-2=101, all retained = yes
    # seek: asked 102, landed 102, announced 1
    # timeline: recent 100 -> 100, seq 110 -> 110, stamps identical
    # ORACLE(N) and ORACLE(N-1) differ = yes
    # FRESH (seek N-1 + redraw) = <n> and <n>, redrew=true, and FRESH == ORACLE(N-1)

  THE FINGERPRINTS ARE DELIBERATELY NOT PINNED HERE. Before the CPS2 scan fix
  they read 3494408161 / 653493881 / 88316473; after it, all three moved
  together, because the oracle is itself reconstructed through a seek. Anything
  that changes what a savestate holds moves them again. Pin the RELATIONS --
  ORACLE(N) differs from ORACLE(N-1), MATCHED equals ORACLE, FRESH equals
  ORACLE(N-1) -- and let the numbers be whatever they are.
    VERDICT: emu.redraw() reproduces the picture of the state it is given, and
             a one-tick seek plus a redraw stops the screen showing the frame
             you left; the timeline is untouched throughout

  FIVE LINES DECIDE WHETHER TO BELIEVE THE REST:

    `# shot:` anything other than 384x224 means gui.gdscreenshot is reading the
      composited window instead of the game framebuffer, and every fingerprint
      below is of a different picture from the one being reasoned about.
    `# forward: ... 1 distinct` (or under 6) means the screen was not moving.
      INCONCLUSIVE; the run says nothing either way.
    `# ORACLE ... differ = no` means adjacent ticks look identical, so "right"
      and "stale" are indistinguishable. Also INCONCLUSIVE.
    `# MATCHED(N)` not equal to `ORACLE(N)` means the redraw entry and the
      frame entry render differently even with nothing moved under them. That
      would invalidate the oracle itself, and it is the check to read first.
    `# seek: announced 0` means the rewind hook is not installed, so the
      timeline check is asserting that a seam nothing reached changed nothing
      -- vacuously true.

  HOW TO MAKE IT FAIL, and the separation is the point. Neuter the binding in
  fbneo-rr/src/burner/lua/lua_fba.cpp -- make `fba_redraw` push true without
  calling `VidRedraw()` -- and `lemalta build`. `[MEASURED 2026-08-08]` that
  gives exactly `SUMMARY: 16 passed, 2 failed`:

    # MATCHED(N)=3349308901 (want 3494408161)  MATCHED(N-1)=3349308901 (want 653493881)
    # FAIL emu.redraw() REPRODUCES THE PICTURE OF THE STATE IT IS GIVEN
    # FRESH (seek N-1 + redraw) = 3494408161 and 3494408161, redrew=true
    # FAIL THE SCREEN NO LONGER SHOWS THE FRAME YOU LEFT

  3349308901 is the blank field the layer mask leaves behind -- the same value
  for BOTH frames, which is what a redraw that never happened looks like. FRESH
  lands exactly on ORACLE(N), the frame you left, which is the original bug
  reproduced. Everything else stays green: the timeline checks, the seek, both
  ORACLE phases, both non-vacuity gates, and the reproducibility check. That
  separation is the whole point -- a red here names WHICH claim broke.

  WHAT THIS CANNOT PROVE, stated plainly rather than left to be assumed:

    * It does not exercise `RunIdle`'s paused branch, which is where the fix
      the user reported actually lives. A harness drives its own frames and
      `ScrubLive.pause_after_seek` refuses to pause under one, so that branch
      is unreachable from Lua. REVERTING `VidRedraw()` IN run.cpp DOES NOT TURN
      THIS PROBE RED.
    * It proves a backwards seek plus a redraw shows frame N-1's REAL picture
      only to the extent the FINGERPRINT can see (~1339 sampled bytes, below).
      That check went from `[OPEN]` to asserted on 2026-08-09 when the CPS2
      sprite list joined `CpsAreaScan`; before that it was the one thing this
      probe surfaced and could not claim.
    * It says nothing about what a human SEES. `VidPaint` presenting the
      redrawn surface to a window is untested here; that needs a photograph.
    * The fingerprint samples ~1339 bytes per frame. A PASS means "no
      difference found at those sample points", not pixel equality.
    * One character (whatever the savestate holds, Morrigan by default) and one
      held input. Per phobos/CLAUDE.md a rule measured on one character is that
      character's until a second agrees. The render path is not per-character,
      so the risk is low here, but it is unmeasured.
]]

local Dev         = require 'scripts.dev.harness'
local Feed        = require 'scripts.state.phase-feed'
local MachineJump = require 'scripts.core.machine-jump'

local run = Dev.begin{
  title = "one tick into the past, then one tick forward",
  log = "verify_one_tick_rewind.log", marker = "ONE_TICK_REWIND_DONE",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true, inputs = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

-- ---------------------------------------------------------------------
-- The build's own surface, before anything is measured on it
-- ---------------------------------------------------------------------

local have = type(emu) == "table" and type(emu.redraw) == "function"
             and type(rewind) == "table" and type(rewind.seek) == "function"
             and type(rewind.current) == "function"
             and type(rewind.has) == "function"
             -- emu.layers/setlayers is not decoration here: it is what makes
             -- the MATCHED check below capable of failing. See its comment.
             and type(emu.layers) == "function"
             and type(emu.setlayers) == "function"
             and type(gui) == "table" and type(gui.gdscreenshot) == "function"
Dev.check(run, have,
  "this build exposes emu.redraw(), emu.layers/setlayers, "
  .. "rewind.seek/current/has and gui.gdscreenshot")
if not have then Dev.finish(run); return end

-- ---------------------------------------------------------------------
-- The fingerprint. Copied from investigate_render_determinism.lua rather than
-- reinvented -- same gd v1 truecolor layout, same 257-byte stride, so the two
-- probes' numbers are directly comparable.
-- ---------------------------------------------------------------------

local HEADER, STRIDE = 11, 257

local function dims(gd)
  if type(gd) ~= "string" or #gd < HEADER then return nil end
  local b = { gd:byte(1, HEADER) }
  return b[3] * 256 + b[4], b[5] * 256 + b[6]
end

local function fingerprint(gd)
  local h, n = 5381, #gd
  for i = HEADER + 1, n, STRIDE do
    h = (h * 33 + gd:byte(i)) % 4294967296
  end
  return h
end

-- THE GRAB HAPPENS HERE AND NOWHERE ELSE. `capture` is set by the script body
-- immediately before it yields, so the shot the callback takes on the next
-- paint belongs to whatever the body last did. First shot for a key wins: a
-- second paint inside the same window would otherwise depend on arrival order.
local capture, seen_w, seen_h = nil, nil, nil
gui.register(function()
  local c = capture
  if not c then return end
  local gd = gui.gdscreenshot()
  if type(gd) ~= "string" then return end
  if not seen_w then seen_w, seen_h = dims(gd) end
  if c.store[c.key] == nil then c.store[c.key] = fingerprint(gd) end
end)

-- ---------------------------------------------------------------------
-- Forward play: a warm-up that fills the ring and the feed, then a TAIL under
-- one constant held input. The tail's fingerprints are used for ONE thing --
-- evidence that the picture moves at all. The reference pictures are
-- reconstructed below, not taken from here, because which ticks get painted is
-- not something this side controls.
--
-- WHY THE TAIL IS ONE HELD DIRECTION. Every phase below lets the emulator
-- re-advance a tick, and a re-advance reads the input latched at the previous
-- boundary; holding the same thing throughout is what makes the re-advance
-- reproduce the frame the ring captured. Holding a DIRECTION also translates
-- the sprite every tick, which is what makes adjacent pictures differ at all.
-- ---------------------------------------------------------------------

local HOLD = { [key("P1 Right")] = true }
local WARM = tonumber(os.getenv("VSAV_ONE_TICK_WARM") or "") or 70
local TAIL = tonumber(os.getenv("VSAV_ONE_TICK_TAIL") or "") or 40
local PRIME = 4

local fwd = {}

for i = 1, WARM do
  local press = {}
  if i % 16 < 8 then press[key("P1 Right")] = true
  else                press[key("P1 Left")]  = true end
  if i % 10 == 0 then press[key("P1 Strong Punch")] = true end
  pcall(joypad.set, press)
  Feed.publish()
  Dev.hold(run)
  emu.frameadvance()
end

for i = 1, TAIL do
  pcall(joypad.set, HOLD)
  Feed.publish()
  Dev.hold(run)
  capture = { store = fwd, key = i }
  emu.frameadvance()
end
capture = nil

local painted, distinct, seen = 0, 0, {}
for _, fp in pairs(fwd) do
  painted = painted + 1
  if not seen[fp] then seen[fp] = true; distinct = distinct + 1 end
end
log(("# shot: %sx%s"):format(tostring(seen_w), tostring(seen_h)))
log(("# forward: %d tail ticks, %d painted, %d distinct")
    :format(TAIL, painted, distinct))

Dev.check(run, seen_w == 384 and seen_h == 224,
  ("the grab is the GAME framebuffer, 384x224 (got %sx%s) -- the composited "
   .. "window would be a different picture from the one reasoned about here")
  :format(tostring(seen_w), tostring(seen_h)))

-- ---------------------------------------------------------------------
-- NON-VACUITY, GATE 1: the screen was moving at all.
-- ---------------------------------------------------------------------

local vacuous = false
if not Dev.check(run, painted >= 8,
  ("the forward pass painted enough ticks to judge motion from (%d, want >= 8)")
  :format(painted)) then vacuous = true end
if not Dev.check(run, distinct >= 6,
  ("NON-VACUITY: the picture MOVED during forward play -- %d distinct "
   .. "fingerprints over %d painted ticks (want >= 6). On a static screen "
   .. "every equality below is trivially true"):format(distinct, painted)) then
  vacuous = true
end

-- ---------------------------------------------------------------------
-- The target tick. Taken from the RING, which holds every confirmed frame,
-- rather than from the painted set, which holds about one in four. Backed off
-- from the newest so N, N-1 and N-2 are all inside the tail, i.e. all played
-- forward under the same held input every phase holds.
-- ---------------------------------------------------------------------

local BACK = 8
local N  = rewind.newest() - BACK
local N1, N2 = N - 1, N - 2
local retained = rewind.has(N) and rewind.has(N1) and rewind.has(N2)
log(("# target: N=%d N-1=%d N-2=%d, all retained = %s")
    :format(N, N1, N2, retained and "yes" or "NO"))
Dev.check(run, retained,
  ("the ring still holds %d, %d and %d -- a seek into an aged-out frame "
   .. "refuses, and a refusal looks exactly like a stale picture")
  :format(N2, N1, N))
if not retained then Dev.finish(run); return end

-- ---------------------------------------------------------------------
-- The timeline, as it stands before anything moves
-- ---------------------------------------------------------------------

local function stamps()
  local out = {}
  for i, e in ipairs(Feed.recent(0)) do out[i] = e.seq end
  return out
end
local function same(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end

local before_stamps = stamps()
local before_seq    = Feed.history[0].seq

-- INSTALL THE EMULATOR-SIDE PRODUCER. A bare probe has no register-start, so a
-- direct rewind.seek announces NOTHING and the timeline check below would be
-- asserting that a seam nothing reached changed nothing.
-- scripts/hooks/register-start.lua does this in the live stack.
local heard = { n = 0 }
MachineJump.subscribe{ name = "one-tick witness", fact = "anchors_survive",
  on_lost = function(ev) heard.n = heard.n + 1; heard.last = ev end }
local installed, why = MachineJump.install_rewind_hook()
Dev.check(run, installed == true,
  ("install_rewind_hook succeeded%s")
  :format(installed and "" or (" -- " .. tostring(why))))

-- ---------------------------------------------------------------------
-- ONE TICK INTO THE PAST. Assert the machine landed where it was asked.
-- ---------------------------------------------------------------------

local moved  = rewind.seek(N1)
local landed = rewind.current()
log(("# seek: asked %d, landed %s, announced %d")
    :format(N1, tostring(landed), heard.n))
Dev.check(run, moved == true and landed == N1,
  ("rewind.seek(%d) moved the machine and it landed on %d (got moved=%s "
   .. "current=%s)"):format(N1, N1, tostring(moved), tostring(landed)))
Dev.check(run, heard.n == 1,
  "the seek announced EXACTLY ONCE -- 0 means the hook never fired and the "
  .. "timeline check below is vacuous; 2 means two producers wrote it")

-- ---------------------------------------------------------------------
-- THE TIMELINE IS PRESERVED. Same count, same sequence stamps.
-- ---------------------------------------------------------------------

local after_stamps = stamps()
log(("# timeline: recent %d -> %d, seq %s -> %s, stamps %s")
    :format(#before_stamps, #after_stamps, tostring(before_seq),
            tostring(Feed.history[0].seq),
            same(before_stamps, after_stamps) and "identical" or "CHANGED"))
Dev.check(run, #before_stamps >= 20,
  ("the feed recorded a past to lose (%d ticks) -- 0 would pass the next check "
   .. "by saying nothing"):format(#before_stamps))
Dev.check(run, #after_stamps == #before_stamps
               and Feed.history[0].seq == before_seq
               and same(before_stamps, after_stamps),
  "THE TIMELINE SURVIVED THE SEEK -- same tick count and the same sequence "
  .. "stamps in the same order. Nothing was forgotten by going back one tick")

-- ---------------------------------------------------------------------
-- The phases. See the header: the work repeats at EVERY boundary because only
-- the last boundary before a paint decides what the paint shows, and each
-- phase is PRIMED so the shot cannot land on a first iteration that is still
-- carrying the previous phase's state.
-- ---------------------------------------------------------------------

local post   = {}
local redrew = nil

local function until_painted(k, prepare, tries)
  for _ = 1, PRIME do prepare(); emu.frameadvance() end
  capture = { store = post, key = k }
  for _ = 1, (tries or 60) do
    prepare()
    emu.frameadvance()
    if post[k] ~= nil then break end
  end
  capture = nil
  return post[k]
end

-- ORACLE(f): stand the machine on f-1 and let the ORDINARY draw path advance
-- it one tick. No emu.redraw() anywhere in here, which is what makes it an
-- independent reference for what frame f looks like.
local function oracle(k, from)
  return until_painted(k, function()
    pcall(joypad.set, HOLD)
    rewind.seek(from)
    Dev.hold(run)
  end)
end

-- MATCHED(f): the same step to f, then redraw BEFORE seeking back. The machine
-- state and the renderer's own cached state are exactly what the frame path
-- just drew from, so only the render ENTRY differs -- CpsRedraw/DoDraw(1)
-- versus Cps2Frame/CpsDraw. The trailing seek sets up the next iteration and
-- happens after the redraw, so it cannot affect the picture this one paints.
--
-- THE LAYER MASK IS NOT DECORATION -- IT IS WHAT LETS THIS CHECK FAIL, and the
-- first version of it could not. `[MEASURED 2026-08-08]` with `fba_redraw`
-- neutered to push true without calling VidRedraw(), MATCHED still PASSED for
-- both frames: the end-frame had already drawn f into the buffer, so "redraw f
-- and compare with f" is satisfied by doing nothing at all. A check that
-- cannot fail reads exactly like a passing one (phobos/docs/measurement.md).
--
-- So each iteration leaves `mask = 0` behind it, which means the end-frame that
-- opens the NEXT iteration draws f with every layer off -- a blank field. Only
-- a redraw that really re-renders can put f's picture back before the paint. A
-- no-op redraw leaves the blank field and the check goes red, which is what it
-- now does. nBurnLayer is not in any savestate (see emu.setlayers' own
-- luadoc), so the seeks in here cannot disturb it and the mask has to be put
-- back by hand -- which is what the `prev_mask` restore below is for.
local function matched(k, back_to)
  local prev_mask = emu.layers().mask
  local fp = until_painted(k, function()
    pcall(joypad.set, HOLD)
    Dev.hold(run)
    emu.setlayers{ mask = prev_mask }   -- every layer back on
    emu.redraw()                        -- ONLY a real redraw restores the picture
    rewind.seek(back_to)                -- set up the next iteration
    emu.setlayers{ mask = 0 }           -- ...whose end-frame draws a blank field
  end)
  emu.setlayers{ mask = prev_mask }
  return fp
end

local at_N  = oracle("oracle_N",  N1)   -- also THE DEFECT: machine on N-1,
                                        -- screen showing N
local at_N1 = oracle("oracle_N1", N2)   -- the reference picture of N-1

log(("# ORACLE(N)=%s  ORACLE(N-1)=%s  differ = %s")
    :format(tostring(at_N), tostring(at_N1),
            (at_N and at_N1 and at_N ~= at_N1) and "yes" or "no"))

Dev.check(run, at_N ~= nil and at_N1 ~= nil,
  "both reference phases got a shot -- a nil is the callback never firing, "
  .. "which says nothing about the picture")

-- NON-VACUITY, GATE 2.
if not Dev.check(run, at_N ~= nil and at_N1 ~= nil and at_N ~= at_N1,
  ("NON-VACUITY: frames %d and %d LOOK DIFFERENT (%s vs %s). If adjacent ticks "
   .. "were identical, 'the picture is right' and 'the picture is stale' would "
   .. "be the same fingerprint and this run would distinguish nothing")
  :format(N1, N, tostring(at_N1), tostring(at_N))) then
  vacuous = true
end

if vacuous then
  log("INCONCLUSIVE: the instrument could not measure. No verdict is drawn "
      .. "from a run whose own non-vacuity gate is red.")
  Dev.finish(run)
  return
end

-- ---------------------------------------------------------------------
-- THE ORACLE. Equality against an independently produced picture, twice.
-- ---------------------------------------------------------------------

local m_N  = matched("matched_N",  N1)
local m_N1 = matched("matched_N1", N2)

log(("# MATCHED(N)=%s (want %s)  MATCHED(N-1)=%s (want %s)")
    :format(tostring(m_N), tostring(at_N), tostring(m_N1), tostring(at_N1)))

Dev.check(run, m_N ~= nil and m_N1 ~= nil,
  "both redraw phases got a shot -- a nil is the callback never firing, which "
  .. "says nothing about the picture")

Dev.check(run, m_N == at_N and m_N1 == at_N1,
  ("emu.redraw() REPRODUCES THE PICTURE OF THE STATE IT IS GIVEN. Redrawing "
   .. "the frame the emulator just stepped equals that frame's own picture, "
   .. "for both %d (%s vs %s) and %d (%s vs %s). This is equality against an "
   .. "independently produced picture: a redraw that drew nothing, drew "
   .. "garbage, or repainted a stale buffer all fail it")
  :format(N, tostring(m_N), tostring(at_N), N1, tostring(m_N1), tostring(at_N1)))

-- ---------------------------------------------------------------------
-- ONE TICK INTO THE PAST, THEN A REDRAW. Measured twice: the same setup must
-- produce the same picture, or nothing below means anything.
-- ---------------------------------------------------------------------

local function fresh_run(k)
  return until_painted(k, function()
    pcall(joypad.set, HOLD)
    rewind.seek(N1)
    Dev.hold(run)
    redrew = emu.redraw()
  end)
end

local fresh_a = fresh_run("fresh_a")
local fresh_b = fresh_run("fresh_b")

log(("# FRESH (seek N-1 + redraw) = %s and %s, redrew=%s")
    :format(tostring(fresh_a), tostring(fresh_b), tostring(redrew)))

Dev.check(run, fresh_a ~= nil and fresh_b ~= nil,
  "both seek+redraw phases got a shot -- a nil is the callback never firing, "
  .. "which says nothing about the picture")

Dev.check(run, redrew == true,
  ("emu.redraw() REPORTED SUCCESS (got %s) -- a false would mean no redraw "
   .. "happened and every check around it would be measuring nothing")
  :format(tostring(redrew)))

Dev.check(run, fresh_a == fresh_b,
  ("the seek+redraw is REPRODUCIBLE (%s vs %s) -- two identical setups must "
   .. "paint the same picture, and this is the cheapest check that the phase "
   .. "loop is measuring what it thinks it is")
  :format(tostring(fresh_a), tostring(fresh_b)))

Dev.check(run, fresh_a ~= at_N,
  ("THE SCREEN NO LONGER SHOWS THE FRAME YOU LEFT. After seeking back to %d "
   .. "and redrawing, the picture is not %d's (%s vs %s). Equal here is the "
   .. "original bug: the machine on one frame and the screen on another")
  :format(N1, N, tostring(fresh_a), tostring(at_N)))

-- WAS `[OPEN]`, IS NOW ASSERTED. Until 2026-08-09 this was logged rather than
-- checked, and the reasoning was sound at the time: asserting the then-current
-- behaviour would have made the probe pass ON the defect, and asserting the
-- desired behaviour would have made it a permanent red that nobody reads.
--
-- The defect is fixed. The CPS2 extracted sprite list (`of[]`, `ObjMem`,
-- `nGetNext` -- cps_obj.cpp:77-92) was absent from `CpsAreaScan`
-- (cps_mem.cpp:384), so one frame of sprite state survived no savestate and the
-- sprites in a restored picture belonged to the frame the emulator last
-- STEPPED. It is in the scan now, appended LAST because a state blob is a flat
-- untagged positional stream and an insertion anywhere else silently shifts
-- every following area.
--
-- ASSERT THE EQUALITY, NEVER A FIXED FINGERPRINT. When the fix landed the
-- prediction "FRESH becomes 653493881" was WRONG, and instructively so:
-- `ORACLE(f)` is itself reconstructed by seeking to `f-1` and re-advancing, so
-- the oracle path ran through the very unrestored sprite ring the defect was
-- about. All three fingerprints moved together (88316473 -> 2227654933). A
-- pinned constant would have failed a correct fix. The invariant that survives
-- is that the two AGREE.
--
-- This is the check that stops the fix rotting: revert the scan addition and
-- this goes red instead of printing a note nobody reads.
Dev.check(run, fresh_a == at_N1,
  ("THE POST-SEEK PICTURE IS FRAME %d's REAL PICTURE. Seeking back to %d and "
   .. "redrawing must reproduce what %d actually looked like (%s vs %s). A "
   .. "mismatch means some part of the drawn state is outside the savestate "
   .. "again -- the CPS2 sprite list was exactly that until 2026-08-09")
  :format(N1, N1, N1, tostring(fresh_a), tostring(at_N1)))

if run.failed == 0 then
  log("VERDICT: emu.redraw() reproduces the picture of the state it is given, "
      .. "and a one-tick seek plus a redraw stops the screen showing the frame "
      .. "you left; the timeline is untouched throughout")
end

Dev.finish(run)
