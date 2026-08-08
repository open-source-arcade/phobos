--[[
  WHEN THE PROJECTION EXPIRES, THE PAST IS STILL THE PAST -- and something has
  to REBUILD the publication after the machine jumps.

  HOW TO RUN IT

      lua scripts/tests/run.lua                       # the whole suite
      lua -e 'package.path="./scripts/tests/?.lua;./scripts/?.lua;"..package.path;
              require("scrub_rebuild_spec"); os.exit(require("harness").run() and 0 or 1)'

  WHAT A PASS LOOKS LIKE: every case below `ok`. The load-bearing pair is
  `the past draws with NO publication at all` (a layout with `#past > 0` from a
  nil `pub`) and `republish does not append a tick` (`seq` identical before and
  after) -- the first is the blank tape, the second is the rule that stops the
  cure from rewriting history.

  WHY IT EXISTS -- the user's report, and the third cause behind it.

  "whenever scrobbling backward, the timeline disappears". Two fixes had landed
  and it still reproduced. `[MEASURED 2026-08-08]`
  scripts/probes/engine/investigate_scrub_blanks_the_tape.lua, on a 31-tick
  backwards seek:

      # tick: 0xFF8081 before=218 after=187 delta=-31 (the age test: 225 old)
      # past: recent before=100 after=100 seq 130/130      <- history INTACT
      # lanes: stored=yes fresh=NO                         <- and hidden anyway
      # layout: with-pub=NO without-pub=NO past-cells=0    <- so nothing drew

  fbneo-rr stamps every publication with the GAME's tick byte (0xFF8081) and
  rejects it when `((now - stamp) + 256) % 256 > 8`
  (src/burner/vsav_timeline_record.cpp:416, and three more copies of the same
  test in src/burner/margin_publish.cpp). A rewind seek moves that byte
  BACKWARDS, so EVERY backwards seek of 1..247 ticks makes every publication
  read as ancient. `PhaseStrip.layout` then returned nil for want of a claim and
  took the intact past down with it, and `ScrubLive.pause_after_seek` stopped
  the machine so nothing republished -- blank until the user resumed.

  Two fixes, one case each below:

    * `pub` is optional in `PhaseStrip.layout`. The past belongs to
      scripts/state/phase-feed.lua's ring, not to the projection.
    * `PhaseFeed.republish()` re-derives and re-stamps the publication at the
      tick the machine landed on, WITHOUT recording a tick. Wired in
      scripts/hooks/machine-jump-policy.lua on `anchors_survive`.

  PERTURBATIONS RUN AGAINST THIS FILE (each reverted, each named where it
  applies):
    1. restored `if not pub or not pub.lanes then return nil end` at the top of
       `PhaseStrip.layout` -> 3 cases FAIL (the two layout cases and the draw
       case), naming an empty tape.
    2. made `PhaseFeed.republish()` call `pass(true)` instead of `pass(false)`
       -> `republish does not append a tick` FAILS on seq 40 -> 41.
    3. deleted the `"timeline republish"` entry from the policy -> the policy
       case FAILS, which is the only thing standing between the mirror below
       and a policy that does not actually carry the entry it mirrors.
]]

local H     = require("harness")
local Fake  = require("scripts.tests.fake-emulator")
local eq, ok = H.assert.eq, H.assert.ok

local PhaseStrip  = require("scripts.ui.phase-strip")
local PhaseFeed   = require("scripts.state.phase-feed")
local Margin      = require("scripts.ui.margin")
local MachineJump = require("scripts.core.machine-jump")

local function tick_model(label)
  return {
    lanes = { { label = label, kind = "recovery", frames = 12, start = 0 } },
    reason = { code = "committed" },
    actionable = { frames = 12, exact = true },
  }
end

-- The same rig draw_path_spec builds, for the same reason: a fixture whose
-- frame counter restarted per player would make `record` call `forget` and the
-- spec would assert on an empty tape while looking like it asserted on a full
-- one.
local function rig(opts)
  opts = opts or {}
  local env = Fake.install()
  local sh  = Fake.shell(env, opts)
  PhaseFeed.reset()
  local frame = 1
  for i = 1, 40 do
    for _, player in ipairs({ 0, 1 }) do
      PhaseFeed.record(player, frame,
                       tick_model(i <= 20 and "roll slide" or "roll recovery"),
                       frame, nil)
    end
    frame = frame + 1
  end
  return env, sh
end

-- Tear down unconditionally, assert afterwards on plain values. The assert
-- helpers raise, so a restore at the bottom of a body leaks the stubs into
-- every later spec the first time a case goes red.
local function drive(opts, body)
  local env, sh = rig(opts)
  local okd, res = pcall(body, env, sh)
  env.restore()
  return okd, res, sh, env
end

-- ---------------------------------------------------------------------
-- NON-VACUITY. Every case below is about a tape SURVIVING something, and a
-- fixture with no history would pass all of them by saying nothing.
-- ---------------------------------------------------------------------

H.test("scrub-rebuild: the fixture really has a past to lose", function()
  local okd, n = drive(nil, function() return #PhaseFeed.recent(0) end)
  ok(okd, tostring(n))
  eq(n, 40, "40 recorded ticks survive into recent(); fewer means record() "
    .. "called forget() and the fixture is wiping itself")
end)

-- ---------------------------------------------------------------------
-- FIX 1 -- the past does not need a claim
-- ---------------------------------------------------------------------

H.test("scrub-rebuild: the past draws with NO publication at all", function()
  local okd, g = drive(nil, function()
    return PhaseStrip.layout(nil, PhaseStrip.filters, PhaseFeed.recent(0),
                             PhaseFeed.recent_events(0), nil)
  end)
  ok(okd, tostring(g))
  ok(g ~= nil,
    "a nil publication must not blank the tape: the recorded ticks are the "
    .. "feed's, and a backwards seek expires the projection without touching "
    .. "them")
  ok(g ~= nil and #g.past > 0,
    "and the past half is populated: " .. tostring(g and #g.past))
  eq(g and #g.bars or nil, 0,
    "with no claim, which is the honest half -- the projection is what went "
    .. "stale")
  eq(g and g.reach or nil, 0, "and no reach to draw a horizon from")
end)

H.test("scrub-rebuild: nothing at all is still nothing", function()
  -- The distinction that must survive the fix. "No claim yet" now draws; "no
  -- claim, no past, no events" must still refuse, or every offline caller and
  -- the first seconds of a match get an empty tape drawn at them instead of a
  -- blank screen.
  eq(PhaseStrip.layout(nil, PhaseStrip.filters, {}, {}, nil), nil)
  eq(PhaseStrip.layout({ lanes = {} }, PhaseStrip.filters, {}, {}, nil), nil)
end)

H.test("scrub-rebuild: the live draw still publishes a tape when the "
       .. "publication has expired", function()
  -- THE END-TO-END HALF, through the real `PhaseStrip.draw`. `published[p] =
  -- nil` is exactly what `vsav.publishedlanes(player, 8)` returns after a
  -- backwards seek -- the store still holds the model, the age test refuses it.
  local okd, r, sh = drive(nil, function()
    local drew = PhaseStrip.draw()
    Margin.tick(nil)
    return drew
  end)
  ok(okd, "draw() raised with no publication: " .. tostring(r))
  eq(#sh.tape_calls, 1, "the tape is published once -- 0 means draw() bailed "
    .. "before Margin.set_tape, which is the blank the user reported")
  local cells = sh.tape_calls[1] and sh.tape_calls[1].cells or nil
  ok(cells ~= nil and #cells > 0,
    "and it carries cells: " .. tostring(cells and #cells) .. " -- a tape "
    .. "published empty draws the same nothing as a tape not published")
end)

-- ---------------------------------------------------------------------
-- FIX 2 -- the rebuild
-- ---------------------------------------------------------------------

H.test("scrub-rebuild: republish publishes both players", function()
  local okd, r = drive(nil, function()
    local n = 0
    _G.vsav.publishlanes = function() n = n + 1; return true end
    local got = PhaseFeed.republish()
    return { got = got, calls = n }
  end)
  ok(okd, tostring(r))
  eq(r.calls, 2, "one publication per seat -- the panel reads them separately "
    .. "and a rebuild that did one would leave half the screen stale")
  eq(r.got, 2, "and it says how many, so a caller can tell a rebuild from a "
    .. "build with no publish binding at all")
end)

H.test("scrub-rebuild: republish does not append a tick", function()
  -- THE RULE THAT KEEPS THE CURE HONEST. A seek moves the machine back INTO
  -- ticks the ring already holds. A rebuild that recorded would put the landing
  -- tick on the tape a second time -- the past changing under a rewind, which
  -- is the one thing a scrub must not do.
  local okd, r = drive(nil, function()
    local before = { n = #PhaseFeed.recent(0), seq = PhaseFeed.history[0].seq }
    PhaseFeed.republish()
    return { before = before,
             after = { n = #PhaseFeed.recent(0), seq = PhaseFeed.history[0].seq } }
  end)
  ok(okd, tostring(r))
  eq(r.after.n, r.before.n, "the ring holds what it held")
  eq(r.after.seq, r.before.seq,
    "and the sequence did not advance -- seq is the adjacency the tape is "
    .. "drawn from, so a phantom tick is a phantom gap")
end)

H.test("scrub-rebuild: a rewind_seek announcement rebuilds the view", function()
  -- MIRRORS scripts/hooks/machine-jump-policy.lua's `timeline republish` entry.
  -- The policy itself cannot be required off-emulator -- it pulls the whole
  -- training stack -- which is the same limitation scrub_click_spec records
  -- against its own mirror. The case after this one is what stops the mirror
  -- from drifting away from the policy it mirrors.
  local okd, r = drive(nil, function()
    local rebuilt, real = 0, PhaseFeed.republish
    PhaseFeed.republish = function() rebuilt = rebuilt + 1; return 2 end
    MachineJump.reset()
    MachineJump.subscribe{ name = "timeline republish (policy mirror)",
      fact = "anchors_survive",
      on_lost = function() PhaseFeed.republish() end }
    MachineJump.announce{ reason = "rewind_seek", cframe = 500 }
    local seek = rebuilt
    MachineJump.announce{ reason = "savestate_load", slot = 1 }
    local load = rebuilt
    MachineJump.reset()
    PhaseFeed.republish = real
    return { seek = seek, load = load }
  end)
  ok(okd, tostring(r))
  eq(r.seek, 1, "a scrub rebuilds the view exactly once")
  eq(r.load, 2, "and so does a savestate load -- it lands on an unrelated tick "
    .. "count and strands the freshness stamp in the same way")
end)

H.test("scrub-rebuild: the policy actually carries the entry the mirror "
       .. "mirrors", function()
  -- A MIRROR IS ONLY EVIDENCE IF THE ORIGINAL EXISTS. The case above would
  -- stay green if the policy entry were deleted tomorrow, which is the shape
  -- CLAUDE.md calls a check that cannot fail. The policy cannot be REQUIRED
  -- here, so its source is read instead -- and an unreadable file FAILS rather
  -- than skipping, because "I could not look" must not report as "it is fine".
  local path = "scripts/hooks/machine-jump-policy.lua"
  local f = io.open(path, "r")
  ok(f ~= nil, "the policy is readable at " .. path .. " (run the suite from "
    .. "the repo root)")
  if not f then return end
  local src = f:read("*a")
  f:close()
  ok(src:find('name = "timeline republish"', 1, true) ~= nil,
    "the policy declares a `timeline republish` entry")
  ok(src:find("PhaseFeed%.republish%(%)") ~= nil,
    "and it calls PhaseFeed.republish()")
  ok(src:find('{ name = "timeline republish", fact = "anchors_survive"', 1, true)
     ~= nil,
    "on `anchors_survive` -- false for every jump, which is what a stranded "
    .. "freshness stamp is")
end)
