--[[
  Spec for scripts/ui/scrub-click.lua -- the click path, and the two facts about
  it that a photograph cannot check.

  WHAT IS ACTUALLY AT RISK HERE, in order of how expensive it is to get wrong:

    1. THE Y BAND. `margin.layout().tape.<region>` publishes `track_x`,
       `track_w` and `centre_x` as ABSOLUTE screen pixels and `tape_y` as
       RELATIVE to `origin_y`, and nothing in the publication says so (see the
       header of scrub-click.lua for the two draw-site lines that prove it).
       Reading `tape_y` as absolute puts the whole clickable band off the top of
       the window, and the symptom is that nothing happens when you click --
       which is exactly what a click path that was never wired looks like.
    2. THE SENTENCE. A `near` seek moves the machine to a tick the user did not
       point at. If that comes back with no message, the tool has silently lied,
       and `rewind.seeknearest` guarantees it will never fail loudly. So the
       load-bearing assertion in this file is: NO plan that moved the playhead
       away from the requested tick may produce an empty notice.
    3. THE REFUSAL. A refused click must SAY it was refused. A refusal drawn as
       nothing and a broken click path are the same picture.
    4. THE HOVER AGREEING WITH THE CLICK. `hover_of` is `hit` plus the cell's
       verdict, and it must stay `hit` -- a second inverse of the draw rule
       would eventually name one frame while the press seeks to its neighbour,
       which is the most confusing shape this defect has.

  MADE TO FAIL, six ways -- run the perturbation driver described in the
  commit, or by hand. `[MEASURED 2026-08-08]`, this file 26 cases, suite
  1581/0 before each edit and after every revert; the counts are this file's
  own reds:

    * `hit` reading `tape_y` as absolute (drop the `origin_y +`) -> 7 reds; the
      whole clickable band moves off the top of the window.
    * `Scrub.cell_at` truncating instead of rounding -> 1 red here ("a click
      BETWEEN two cells goes to the nearer one") and 1 in scrub_spec. NOT the
      hover-agreement case, and that is correct: the hover calls `hit`, so they
      truncate together and genuinely agree.
    * `notice_of` dropping the `seek_early` branch's `plan.message` -> 1 red
      ("act does not decide anything -- it asks and reports").
    * `ScrubLive.seek` announcing to one player again
        -> "a seek announces itself to BOTH seats" fails
    * `hover_of` keeping its own truncating inverse instead of using `hit`'s
      answer -> 1 red ("the hover is the click's own hit-test, not a second
      one"). This is the case that had to be probed OFF the exact cell pixel to
      be able to fail at all.
    * `hover_of` treating a nil verdict as `gone` -> 1 red ("a build with no
      ring hovers with no verdict, which is not `gone`"). A ring that was never
      built and a history that aged out are different facts, and only one of
      them is the user's problem.

  Nothing here touches the emulator: `hit` and `notice_of` are pure, and `act`
  takes its seek function as an argument.

    lua scripts/tests/run.lua      # register as "scrub_click_spec"
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok
local SC = require("scripts.ui.scrub-click")
local MarginLayout = require("scripts.ui.margin-layout")

-- A published tape geometry, in the shape lua_margin.cpp pushes it: x's
-- absolute, `tape_y` relative to `origin_y`. The numbers are a plausible rig --
-- a 1041px shell with a 30px gutter -- but nothing depends on their being real,
-- only on the two conventions being different from each other.
local function tape(t)
  t = t or {}
  return {
    origin_x = t.origin_x or 100,
    origin_y = t.origin_y or 600,     -- region top, screen px
    track_x  = t.track_x  or 130,     -- origin_x + gutter, ABSOLUTE
    track_w  = t.track_w  or 900,
    centre_x = t.centre_x or 580,     -- track_x + floor(track_w/2)
    tape_y   = t.tape_y   or 47,      -- RELATIVE to origin_y
  }
end

-- The absolute top of the tape band, computed the way the DRAWING does
-- (margin_panels.cpp: tapeTop = y0 + tapeY), so the spec and the module cannot
-- agree by both being wrong in the same direction.
local function tape_top(g) return g.origin_y + g.tape_y end

-- ---------------------------------------------------------------------
-- Geometry
-- ---------------------------------------------------------------------

H.test("a click round-trips to the cell it was drawn from", function()
  -- The draw rule is x = centre + off * px. Click the pixel a cell was drawn
  -- at, get that cell back. If these disagree the user lands on a neighbour and
  -- blames the ring.
  local g = tape()
  local y = tape_top(g) + 10
  for _, off in ipairs({ 0, -1, -7, -42, -89 }) do
    local x = SC.x_of(g, off)
    eq(SC.hit(g, x, y), off, ("offset %d round-trips through the pixel"):format(off))
  end
end)

H.test("a click BETWEEN two cells goes to the nearer one", function()
  -- THE CHECK THE ROUND-TRIP ABOVE CANNOT MAKE, and it was missing until a
  -- perturbation run proved it: a TRUNCATING `cell_at` round-trips every exact
  -- cell pixel perfectly, so the test above stays green while every click a
  -- human actually makes -- which is never on the exact pixel -- lands one cell
  -- to the left. That is a systematic half-cell bias, invisible at 5px.
  local g = tape()
  local y = tape_top(g) + 10
  local at = SC.x_of(g, -7)
  eq(SC.hit(g, at, y),     -7, "the cell's own pixel")
  eq(SC.hit(g, at + 2, y), -7, "two pixels right is still cell -7")
  eq(SC.hit(g, at - 2, y), -7, "and two pixels left -- TRUNCATION SAYS -8")
  eq(SC.hit(g, at + 3, y), -6, "three right crosses into cell -6")
  eq(SC.hit(g, at - 3, y), -8, "and three left into cell -8")
end)

H.test("a cell scrolled off the track is not clickable", function()
  -- The track is clipped (margin_panels.cpp pushes a clip rect), so a cell far
  -- enough in the past is not DRAWN -- and something that is not drawn must not
  -- be clickable, or the user is acting on a cell they cannot see. At this
  -- fixture's width the oldest visible cell is offset -90.
  local g = tape()
  local y = tape_top(g) + 10
  eq(SC.hit(g, SC.x_of(g, -90), y), -90, "the last visible cell IS clickable")
  eq(SC.hit(g, SC.x_of(g, -100), y), nil, "ten cells further back is not drawn")
end)

H.test("the y band is origin_y + tape_y, NOT tape_y", function()
  -- THE TRAP. `tape_y` alone is 47px from the top of the WINDOW, which is in
  -- the menu bar. Read it that way and every real click misses and every click
  -- in the menu bar hits.
  local g = tape()
  local x = g.centre_x
  ok(SC.hit(g, x, tape_top(g) + 1) ~= nil,
     "a click just inside the top of the band is on the tape")
  ok(SC.hit(g, x, tape_top(g) + MarginLayout.tape_px() - 1) ~= nil,
     "and one just inside the bottom")
  eq(SC.hit(g, x, g.tape_y + 1), nil,
     "a click at the RELATIVE y is not on the tape -- that pixel is elsewhere")
  eq(SC.hit(g, x, tape_top(g) - 2), nil, "above the band is not the band")
  eq(SC.hit(g, x, tape_top(g) + MarginLayout.tape_px() + 2), nil, "nor below it")
end)

-- ---------------------------------------------------------------------
-- The hover -- the same geometry and the same verdict, without the press
-- ---------------------------------------------------------------------

H.test("the hover is the click's own hit-test, not a second one", function()
  -- THE PROPERTY WORTH PINNING. Two inverses of one draw rule is the drift this
  -- whole module exists to avoid, and a hover that disagreed with the click by
  -- one cell would be the most confusing possible version of that: the readout
  -- names a frame and the press seeks to its neighbour.
  --
  -- AND IT IS PROBED OFF THE EXACT PIXEL, which is the whole reason this case
  -- can fail. A truncating inverse round-trips every exact cell pixel
  -- perfectly -- the lesson two cases up -- so comparing only at `x_of(off)`
  -- would stay green against precisely the copy this is here to forbid.
  local g = tape()
  local y = tape_top(g) + 10
  local classify = function() return { state = "landable" } end
  for _, off in ipairs({ 0, -1, -7, -42, -90 }) do
    for _, d in ipairs({ 0, -2, -1, 1, 2 }) do
      local x = SC.x_of(g, off) + d
      local h = SC.hover_of(g, x, y, classify)
      eq(h and h.off, SC.hit(g, x, y),
         ("hover and hit disagree at offset %d, %+dpx"):format(off, d))
    end
  end
end)

H.test("a hover carries the cell's frame and how far early a click lands", function()
  -- The frame stamp is the ask; `behind` is the number `rewind.seeknearest`
  -- never tells anybody, surfaced BEFORE the click rather than in a notice
  -- afterwards.
  local g = tape()
  local y = tape_top(g) + 10
  local asked
  local h = SC.hover_of(g, SC.x_of(g, -12), y, function(off)
    asked = off
    return { state = "near", frame = 4242, behind = 2 }
  end)
  eq(asked, -12, "the classifier was asked about the wrong cell")
  eq(h.off, -12, "off")
  eq(h.state, "near", "state")
  eq(h.frame, 4242, "frame")
  eq(h.behind, 2, "behind")
end)

H.test("the pointer off the tape is nil plus a reason, not a hover at zero", function()
  -- A hover of offset 0 is a REAL answer -- it is the playhead -- so "not
  -- hovering" cannot be spelled that way. The reason is carried through because
  -- "outside the track" and "outside the tape" are different mistakes.
  local g = tape()
  local classify = function() return { state = "landable" } end
  local h, why = SC.hover_of(g, g.track_x - 1, tape_top(g) + 10, classify)
  eq(h, nil, "left of the track")
  eq(why, "outside track", "and it says which way it missed")
  h, why = SC.hover_of(g, g.centre_x, tape_top(g) - 5, classify)
  eq(h, nil, "above the band")
  eq(why, "outside tape", "and says so")
  eq(SC.hover_of(nil, 1, 1, classify), nil, "no tape drawn at all")
end)

H.test("a build with no ring hovers with no verdict, which is not `gone`", function()
  -- `ScrubLive.classify_one` returns nil when there is no rewind surface. That
  -- is "nobody can answer", and reading it as `gone` would tell the user their
  -- history had aged out on a machine that never retained any.
  local g = tape()
  local h = SC.hover_of(g, SC.x_of(g, -5), tape_top(g) + 10, function() return nil end)
  eq(h.off, -5, "the offset is still a fact worth showing")
  eq(h.state, nil, "and the verdict is absent rather than invented")
  eq(h.frame, nil, "frame")
  -- The same with no classifier at all, which is what a probe passes.
  eq(SC.hover_of(g, SC.x_of(g, -5), tape_top(g) + 10, nil).state, nil, "no classifier")
end)

H.test("outside the track is not a miss-hit, it is not a hit at all", function()
  local g = tape()
  local y = tape_top(g) + 10
  local off, why = SC.hit(g, g.track_x - 1, y)
  eq(off, nil, "left of the track")
  eq(why, "outside track", "and it says which way it missed")
  eq(SC.hit(g, g.track_x + g.track_w + 1, y), nil, "right of the track")
  -- The gutter is where the "P1"/"P2" labels are drawn, and it is INSIDE the
  -- region but OUTSIDE the track. A click there must not seek.
  ok(g.track_x > g.origin_x, "the fixture actually has a gutter to miss into")
  eq(SC.hit(g, g.origin_x + 2, y), nil, "the P1/P2 gutter is not clickable")
end)

H.test("no tape published means no hit, and it says so", function()
  local off, why = SC.hit(nil, 500, 620)
  eq(off, nil)
  eq(why, "no tape")
  eq((select(2, SC.hit(tape(), nil, 620))), "no pointer")
  eq((select(2, SC.hit({ origin_y = 600, tape_y = 47 }, 500, 620))), "no track",
     "a table with no track is not a tape")
end)

H.test("the future is reachable as an OFFSET and refused as a PLAN", function()
  -- Right of the playhead is the projection. `hit` returns it honestly (it is a
  -- real cell on screen) and `Scrub.plan` is the one that refuses -- so the two
  -- responsibilities stay separate and the refusal has a sentence.
  local g = tape()
  local y = tape_top(g) + 10
  eq(SC.hit(g, g.centre_x + 5 * 10, y), 10, "ten cells right of now is offset +10")
end)

H.test("px_per_tick is the band's, not a third copy", function()
  eq(SC.px_per_tick(), MarginLayout.TAPE.px_per_tick,
     "the click rule and the draw rule use one number")
end)

H.test("tape_geometry finds the region the tape was actually drawn in", function()
  -- The tape follows the legend, and the legend's region is a menu setting, so
  -- hardcoding "bottom" would break silently for anyone who moved it.
  local g, name = SC.tape_geometry({ tape = { top = tape() } })
  eq(name, "top")
  ok(g ~= nil)
  eq(SC.tape_geometry({ tape = {} }), nil, "no tape drawn anywhere is nil")
  eq(SC.tape_geometry({}), nil, "and so is a layout with no tape key")
end)

-- ---------------------------------------------------------------------
-- The sentence
-- ---------------------------------------------------------------------

H.test("every seek that MOVED says how far", function()
  -- THE LOAD-BEARING ASSERTION. `rewind.seeknearest` always succeeds, so a
  -- caller that does not say "you were moved" can never be caught by playing.
  -- Sweep every non-zero `behind` a 200-tick horizon can produce.
  for behind = 1, 200 do
    local plan = { ok = true, action = "seek_early", frame = 1234, behind = behind,
                   message = ("moved %d tick%s early -- no state for that tick")
                             :format(behind, behind == 1 and "" or "s") }
    local n = SC.notice_of(plan, -behind)
    ok(n.text:find(tostring(behind), 1, true) ~= nil,
       ("behind=%d appears in the notice"):format(behind))
    eq(n.kind, "warn", "a move you did not ask for is a warning, not a success")
  end
end)

H.test("a clean landing is confirmed, not silent", function()
  -- `Scrub.plan` returns message = nil here, correctly -- there is nothing to
  -- EXPLAIN. There is still something to SHOW, or a working click and a dead
  -- one look the same.
  local n = SC.notice_of({ ok = true, action = "seek", frame = 90210,
                           behind = 0, landed = 90210 }, -42)
  eq(n.kind, "good")
  ok(n.text:find("-42", 1, true) ~= nil, "it names the tick you asked for")
  ok(n.text:find("90210", 1, true) ~= nil, "and the frame it landed on")
end)

H.test("a refusal is drawn, with the reason the plan gave", function()
  for _, case in ipairs({
    { message = "that far back is no longer held" },   -- gone
    { message = "that tick was never stamped" },       -- unknown
    { message = "that has not happened yet" },         -- the projection
    { message = "this build has no rewind ring" },     -- no ring at all
  }) do
    local n = SC.notice_of({ ok = false, action = "refuse",
                             message = case.message }, -300)
    eq(n.kind, "bad")
    ok(n.text:find(case.message, 1, true) ~= nil,
       ("the refusal carries its own reason: %s"):format(case.message))
    ok(n.text:find("refused", 1, true) ~= nil, "and says it refused")
  end
end)

H.test("no plan at all is still a sentence", function()
  -- A nil plan is a bug somewhere upstream. Drawing nothing for it would hide
  -- the bug behind a working-looking click.
  local n = SC.notice_of(nil, -5)
  eq(n.kind, "bad")
  ok(#n.text > 0)
end)

H.test("every notice kind has a colour", function()
  for _, kind in ipairs({ "good", "warn", "bad" }) do
    ok(SC.NOTICE_COLOUR[kind] ~= nil, kind .. " has a colour")
    eq(#SC.NOTICE_COLOUR[kind], 3, "as three components")
  end
end)

-- ---------------------------------------------------------------------
-- Acting
-- ---------------------------------------------------------------------

H.test("act does not decide anything -- it asks and reports", function()
  SC.reset()
  local asked = nil
  local plan = SC.act(-17, function(player, off)
    asked = { player = player, off = off }
    return { ok = true, action = "seek_early", frame = 55, behind = 3,
             message = "moved 3 ticks early -- no state for that tick" }
  end)
  eq(asked.off, -17, "the offset is passed through untouched")
  eq(asked.player, SC.player)
  eq(plan.behind, 3)
  eq(SC.last.off, -17)
  ok(SC.notice.text:find("3", 1, true) ~= nil, "and the notice carries behind")
  eq(SC.notice.kind, "warn")
  SC.reset()
end)

H.test("a refused act leaves a notice and no claim of success", function()
  SC.reset()
  local plan = SC.act(-9000, function()
    return { ok = false, action = "refuse",
             message = "that far back is no longer held" }
  end)
  eq(plan.ok, false)
  eq(SC.notice.kind, "bad")
  eq(SC.last.plan.ok, false)
  SC.reset()
end)

H.test("reset takes no arguments, so it cannot leave a fixture behind", function()
  SC.frames, SC.clicks, SC.hits = 9, 9, 9
  SC.reset()
  eq(SC.frames, 0); eq(SC.clicks, 0); eq(SC.hits, 0)
  eq(SC.last, nil); eq(SC.notice, nil)
end)

-- ---------------------------------------------------------------------
-- The seek announces itself to BOTH seats
-- ---------------------------------------------------------------------

H.test("a seek announces itself to BOTH seats", function()
  -- ONE rewind.seek MOVES BOTH PLAYERS' TIMELINES. `expected_seek` is per
  -- player because `record` is, so announcing to one leaves the other to see an
  -- unexplained backwards jump in the game's counter and call `forget` -- and
  -- the tape comes back from the scrub with one player's past wiped. That reads
  -- as a rendering bug in the half that is correct.
  --
  -- IT NOW TRAVELS THROUGH THE SEAM, which is what this case grew to cover:
  -- ScrubLive no longer calls `expect_seek` itself, it announces a
  -- `rewind_seek` to scripts/core/machine-jump.lua and
  -- scripts/hooks/machine-jump-policy.lua routes it. The policy cannot be
  -- required off-emulator (it pulls the whole training stack), so the
  -- subscription below MIRRORS the policy's `phase feed` entry and calls the
  -- same two phase-feed functions the policy calls. Both halves of the path
  -- are therefore asserted: that the seek announces, and that the announcement
  -- reaches both seats.
  local PhaseFeed = require("scripts.state.phase-feed")
  local ScrubLive = require("scripts.state.scrub-live")
  local MachineJump = require("scripts.core.machine-jump")

  local announced = {}
  local real_expect, real_recent = PhaseFeed.expect_seek, PhaseFeed.recent
  local real_rewind = rewind
  PhaseFeed.expect_seek = function(p, f) announced[p] = f end
  MachineJump.reset()
  MachineJump.subscribe{ name = "phase feed (policy mirror)",
    fact       = "history_survives",
    on_lost    = function()   PhaseFeed.forget_all() end,
    on_kept    = function(ev) PhaseFeed.expect_seek_all(ev.cframe or ev.frame) end,
    on_retract = function()   PhaseFeed.expect_seek_all(nil) end }
  PhaseFeed.recent = function()
    return { { seq = 1, cframe = 500, first = true },
             { seq = 2, cframe = 501, first = true },
             { seq = 3, cframe = 502, first = true } }
  end
  rewind = { has = function(f) return f == 500 or f == 501 or f == 502 end,
             oldest = function() return 500 end,
             newest = function() return 502 end,
             count  = function() return 3 end,
             seek   = function() return true end,
             seeknearest = function(f) return f end }

  local okrun, plan = pcall(ScrubLive.seek, 0, -2)

  PhaseFeed.expect_seek, PhaseFeed.recent = real_expect, real_recent
  rewind = real_rewind
  MachineJump.reset()

  ok(okrun, "the seek ran: " .. tostring(plan))
  eq(plan.ok, true, "and the plan allowed it")
  eq(announced[0], 500, "P1's feed was told a seek is coming")
  eq(announced[1], 500, "AND SO WAS P2's -- the machine moved for both")
end)

H.test("a seek asks for a pause, and says that it did", function()
  -- The user, after clicking the tape on a build without this: "it should be
  -- seamless when i rewind, the player shouldn't be able to input new inputs at
  -- first". A paused machine accepts none, which is why this is the answer
  -- rather than suppressing or replaying inputs -- and why this feature needs
  -- no input arbiter (see scrub-live.lua's argument).
  --
  -- IT ASSERTS THE REQUEST, NOT THE PAUSE. GameLoop.tick() consumes the flag at
  -- the top of the next frame and this spec advances no frames, so asserting
  -- "the emulator stopped" here would be asserting something unobservable --
  -- the failure mode CLAUDE.md calls a check that cannot fail.
  local ScrubLive = require("scripts.state.scrub-live")
  local GameLoop  = require("scripts.core.game-loop")
  local PhaseFeed = require("scripts.state.phase-feed")
  local MachineJump = require("scripts.core.machine-jump")

  local real_recent, real_rewind = PhaseFeed.recent, rewind
  PhaseFeed.recent = function()
    return { { seq = 1, cframe = 700, first = true },
             { seq = 2, cframe = 701, first = true } }
  end
  rewind = { has = function() return true end,
             oldest = function() return 700 end,
             newest = function() return 701 end,
             count  = function() return 2 end,
             seek   = function() return true end,
             seeknearest = function(f) return f end }
  MachineJump.reset()

  GameLoop.takePause()                       -- drain whatever a prior case left
  local before = GameLoop.pausePending()
  local _, plan = pcall(ScrubLive.seek, 0, -1)
  local after = GameLoop.pausePending()

  PhaseFeed.recent, rewind = real_recent, real_rewind
  MachineJump.reset()
  GameLoop.takePause()                       -- and do not leak ours onward

  eq(before, false, "nothing was pending beforehand -- so the flag below is ours")
  eq(after, true, "a landed seek arms the pause")
  eq(plan.paused, true, "and the plan SAYS it did, so a caller can tell the user")
end)

H.test("a refused seek does not leave a pause armed", function()
  -- A pause armed by a seek that never happened stops the emulator for no
  -- reason the user can see, which reads exactly like the hang this whole
  -- feature is trying not to look like.
  local ScrubLive = require("scripts.state.scrub-live")
  local GameLoop  = require("scripts.core.game-loop")
  local PhaseFeed = require("scripts.state.phase-feed")
  local MachineJump = require("scripts.core.machine-jump")

  local real_recent, real_rewind = PhaseFeed.recent, rewind
  PhaseFeed.recent = function()
    return { { seq = 1, cframe = 700, first = true },
             { seq = 2, cframe = 701, first = true } }
  end
  rewind = { has = function() return true end,
             oldest = function() return 700 end,
             newest = function() return 701 end,
             count  = function() return 2 end,
             seek   = function() return false end,        -- the ring refuses
             seeknearest = function() return nil end }
  MachineJump.reset()

  GameLoop.takePause()                       -- drain whatever a prior case left
  local _, plan = pcall(ScrubLive.seek, 0, -1)
  local pending = GameLoop.pausePending()

  PhaseFeed.recent, rewind = real_recent, real_rewind
  MachineJump.reset()
  GameLoop.takePause()

  eq(plan.ok, false, "the seek was refused")
  eq(pending, false, "and nothing was left armed")
  eq(plan.paused, nil, "a refusal carries no pause claim at all")
end)

H.test("a seek the ring refuses withdraws BOTH announcements", function()
  -- A stale announcement is a suppressed `forget`: the next genuine savestate
  -- load would be mistaken for a scrub and the edge detector would compare two
  -- unrelated timelines. Both seats have to be cleared, for the same reason
  -- both were set.
  local PhaseFeed = require("scripts.state.phase-feed")
  local ScrubLive = require("scripts.state.scrub-live")
  local MachineJump = require("scripts.core.machine-jump")

  local announced = { [0] = "unset", [1] = "unset" }
  local real_expect, real_recent = PhaseFeed.expect_seek, PhaseFeed.recent
  local real_rewind = rewind
  PhaseFeed.expect_seek = function(p, f) announced[p] = f end
  MachineJump.reset()
  MachineJump.subscribe{ name = "phase feed (policy mirror)",
    fact       = "history_survives",
    on_lost    = function()   PhaseFeed.forget_all() end,
    on_kept    = function(ev) PhaseFeed.expect_seek_all(ev.cframe or ev.frame) end,
    on_retract = function()   PhaseFeed.expect_seek_all(nil) end }
  PhaseFeed.recent = function()
    return { { seq = 1, cframe = 500, first = true },
             { seq = 2, cframe = 501, first = true } }
  end
  rewind = { has = function() return true end,
             oldest = function() return 500 end,
             newest = function() return 501 end,
             count  = function() return 2 end,
             seek   = function() return false end,          -- the ring refuses
             seeknearest = function() return nil end }

  local okrun, plan = pcall(ScrubLive.seek, 0, -1)

  PhaseFeed.expect_seek, PhaseFeed.recent = real_expect, real_recent
  rewind = real_rewind
  MachineJump.reset()

  ok(okrun, "the seek ran: " .. tostring(plan))
  eq(plan.ok, false, "and reported the refusal")
  eq(announced[0], nil, "P1's announcement was withdrawn")
  eq(announced[1], nil, "and P2's")
end)

H.test("no rewind ring refuses instead of raising", function()
  local ScrubLive = require("scripts.state.scrub-live")
  local real_rewind = rewind
  rewind = nil
  local okrun, plan = pcall(ScrubLive.seek, 0, -1)
  rewind = real_rewind
  ok(okrun, "a build with no ring does not raise")
  eq(plan.ok, false)
  ok(plan.message:find("rewind ring", 1, true) ~= nil,
     "and says the build has none, rather than 'nothing is retained'")
end)

-- ---------------------------------------------------------------------
-- The DRAG, where the gesture meets the seek
-- ---------------------------------------------------------------------
--
-- `Scrub.drag` is specced on its own in scrub_spec. What is at risk HERE is the
-- join: that `step` performs exactly the seeks the rule asked for and no
-- others, that the counters can tell a drag from a click, and that a gesture
-- does not survive a `reset`.
--
-- MADE TO FAIL `[MEASURED 2026-08-09]`:
--
--   * `step` calling `act` on every frame rather than only when `d.seek` is set
--     -> 2 reds here ("a drag seeks once per cell, through the real act path",
--     "a held pointer on one cell acts once") and 3 in scrub_spec.
--   * `reset` not clearing `ScrubClick.drag` -> 1 red, "reset ends any gesture
--     in progress".
--   * `pause_after_seek` dropping the already-paused guard -> 1 red, "a seek on
--     an ALREADY PAUSED machine arms nothing".

H.test("a drag seeks once per cell, through the real act path", function()
  -- The counters are the non-vacuity check: `steps` rising is what separates a
  -- drag from a click whose button happened to stay down.
  SC.reset()
  local asked = {}
  local seek = function(_, off)
    asked[#asked + 1] = off
    return { ok = true, action = "seek", frame = 1000 + off, behind = 0,
             landed = 1000 + off }
  end
  local frames = { { pressed = true, down = true, off = -3 } }
  for _, off in ipairs({ -3, -4, -4, -5, -5, -5 }) do
    frames[#frames + 1] = { down = true, off = off }
  end
  frames[#frames + 1] = { down = false, off = -5 }
  for _, s in ipairs(frames) do SC.step(s, seek) end

  eq(table.concat(asked, ","), "-3,-4,-5", "three cells, three seeks, in order")
  eq(SC.hits, 1, "one press landed on the tape")
  eq(SC.steps, 2, "and two more seeks happened while it was held")
  eq(SC.drags, 1, "which is one confirmed gesture, not three clicks")
  eq(SC.drag.active, false, "the release closed it")
  eq(SC.drag.at, -5, "committed where the pointer left off")
  SC.reset()
end)

H.test("a held pointer on one cell acts once", function()
  SC.reset()
  local n = 0
  local seek = function() n = n + 1
    return { ok = true, action = "seek", frame = 7, behind = 0, landed = 7 } end
  SC.step({ pressed = true, down = true, off = -20 }, seek)
  for _ = 1, 59 do SC.step({ down = true, off = -20 }, seek) end
  eq(n, 1, "sixty frames on one cell is one SpecLoadFrom, not sixty")
  eq(SC.steps, 0, "and no continuation steps were counted")
  eq(SC.drags, 1, "though it is still a gesture -- it outlived its press")
  SC.reset()
end)

H.test("a press and release inside one frame pair is a click, not a drag", function()
  SC.reset()
  local seek = function()
    return { ok = true, action = "seek", frame = 7, behind = 0, landed = 7 } end
  SC.step({ pressed = true, down = true, off = -2 }, seek)
  SC.step({ down = false, off = -2 }, seek)
  eq(SC.hits, 1, "the press landed")
  eq(SC.drags, 0, "and nothing was dragged")
  eq(SC.steps, 0)
  SC.reset()
end)

H.test("a press off the tape performs nothing at all", function()
  SC.reset()
  local n = 0
  local seek = function() n = n + 1 return { ok = true, action = "seek" } end
  SC.step({ pressed = true, down = true, off = nil }, seek)
  SC.step({ down = true, off = -40 }, seek)     -- dragged onto the tape
  SC.step({ down = false, off = -40 }, seek)
  eq(n, 0, "arriving over the tape mid-press does not seek")
  eq(SC.hits, 0)
  SC.reset()
end)

H.test("reset ends any gesture in progress", function()
  -- A gesture left ACTIVE would read the next released button as the end of a
  -- drag nobody made, and would report a previous run's `origin`.
  SC.reset()
  local seek = function() return { ok = true, action = "seek" } end
  SC.step({ pressed = true, down = true, off = -6 }, seek)
  ok(SC.drag.active, "a gesture is open")
  SC.reset()
  eq(SC.drag, nil, "and reset closed it")
  eq(SC.steps, 0); eq(SC.drags, 0)
end)

H.test("mouse_down falls back to the press edge on a build without the level", function()
  -- Not gated in `attach`: gating would turn a build that can still click into
  -- one with no scrubbing at all.
  local real_imgui = imgui
  imgui = { IsMouseClicked = function() return false end }
  local without = { SC.mouse_down(true), SC.mouse_down(false), SC.drag_supported() }
  imgui = { IsMouseClicked = function() return false end,
            IsMouseDown = function() return true end }
  local with = { SC.mouse_down(false), SC.drag_supported() }
  imgui = real_imgui

  eq(without[1], true,  "no level binding: the edge stands in for it")
  eq(without[2], false, "so a frame with no press is not held")
  eq(without[3], false, "and the build says it cannot drag")
  eq(with[1], true,  "with the binding, the level is read directly")
  eq(with[2], true,  "and the build says it can drag")
end)

H.test("a seek on an ALREADY PAUSED machine arms nothing", function()
  -- `[SOURCE 2026-08-09]` GameLoop.requestPause's flag can only be consumed by
  -- GameLoop.tick, and tick cannot run while the machine is stopped: emu.pause
  -- yields the coroutine and run.cpp's paused branch never reaches a Lua frame
  -- boundary (run.cpp:223, :629-665). So a flag armed while paused OUTLIVES the
  -- pause and stops the machine again one frame after the user resumes -- the
  -- resume key looks broken. A drag makes that certain rather than rare: every
  -- gesture after the first happens on a paused machine.
  local ScrubLive = require("scripts.state.scrub-live")
  local GameLoop  = require("scripts.core.game-loop")
  local PhaseFeed = require("scripts.state.phase-feed")
  local MachineJump = require("scripts.core.machine-jump")

  local real_recent, real_rewind, real_config = PhaseFeed.recent, rewind, config
  PhaseFeed.recent = function()
    return { { seq = 1, cframe = 700, first = true },
             { seq = 2, cframe = 701, first = true } }
  end
  rewind = { has = function() return true end,
             oldest = function() return 700 end,
             newest = function() return 701 end,
             count  = function() return 2 end,
             seek   = function() return true end,
             seeknearest = function(f) return f end }
  MachineJump.reset()
  GameLoop.takePause()

  config = { emulation = { paused = true } }
  local _, held = pcall(ScrubLive.seek, 0, -1)
  local pending_after_held = GameLoop.pausePending()

  config = { emulation = { paused = false } }
  local _, running = pcall(ScrubLive.seek, 0, -1)
  local pending_after_running = GameLoop.pausePending()

  PhaseFeed.recent, rewind, config = real_recent, real_rewind, real_config
  MachineJump.reset()
  GameLoop.takePause()

  eq(held.ok, true, "the seek itself still happens on a paused machine")
  eq(held.paused, false, "but it asks for no pause -- the machine is already stopped")
  eq(pending_after_held, false, "so nothing is left armed to survive the pause")
  eq(running.paused, true, "while a running machine IS stopped, as before")
  eq(pending_after_running, true, "and that request is pending for the next tick")
end)

H.test("machine_paused reads the emulator, not a flag of our own", function()
  -- `config.emulation.paused` is `bRunPause` itself (lua_config.cpp:160), so it
  -- is true whoever stopped the machine -- including the user's own pause key,
  -- which a flag owned by GameLoop could not see.
  local ScrubLive = require("scripts.state.scrub-live")
  local real_config = config
  config = nil
  local none = ScrubLive.machine_paused()
  config = { emulation = {} }
  local unset = ScrubLive.machine_paused()
  config = { emulation = { paused = true } }
  local set = ScrubLive.machine_paused()
  config = real_config

  eq(none, false, "no config table at all is 'running', not a raise")
  eq(unset, false, "and neither is an unset property")
  eq(set, true)
end)
