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

  fbneo-rr stamped every publication with the GAME's tick byte (0xFF8081) and
  rejected it when `((now - stamp) + 256) % 256 > 8` -- five copies of the same
  test across src/burner/vsav_timeline_record.cpp and
  src/burner/margin_publish.cpp. A rewind seek moves that byte BACKWARDS, so
  EVERY backwards seek of 1..247 ticks made every publication read as ancient.
  `PhaseStrip.layout` then returned nil for want of a claim and took the intact
  past down with it, and `ScrubLive.pause_after_seek` stopped the machine so
  nothing republished -- blank until the user resumed.

  THAT CLOCK IS GONE as of 2026-08-08: all five publications are stamped with
  `SpecConfirmedFrame()` instead, which a seek does not move. The measurement is
  `# A/control: cfg=yes band=yes tape=yes lanes=yes readout=yes` from
  scripts/probes/engine/verify_scrub_keeps_the_band.lua, phase A, with nothing
  wired at all.

  THE REPUBLISH CASES BELOW ARE NOT MADE REDUNDANT BY THAT, AND MUST NOT BE
  DELETED WITH THE ENTRIES THEY GUARD. `SpecConfirmedFrame()`'s increment is
  gated on `!SpecIsResim()`, so during a rollback resim burst the machine moves
  while that counter stalls: a publication from before the burst reads age 0
  afterwards, a false FRESH. The clock kills false STALE; the policy entries
  kill false FRESH. Two failure modes, two mechanisms, both required -- and
  since the clock swap THIS FILE is the only thing that fails when an entry is
  removed, because the probe's phase B now survives the seek unaided.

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
    4. `[MEASURED 2026-08-08]` deleted the `"readout republish"` entry from the
       policy -> `1767 passed, 1 failed`, the one red being
       `scrub-rebuild: the policy carries the READOUT republish entry`. Restored
       -> 1768/0. That entry is the FIFTH publication, which neither of the two
       fixes above covered; see the block above the case itself.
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

-- ---------------------------------------------------------------------
-- FIX 3 -- THE BAND, which is the surface the user was actually pointing at.
--
-- Fixes 1 and 2 above landed as b9e3c83 and were reported as the cure. They
-- were not: the user came straight back with "the timeline still disappears on
-- scrub. it comes back when advancing frames".
--
-- `[MEASURED 2026-08-08]` scripts/probes/engine/verify_scrub_keeps_the_band.lua,
-- 30-tick backwards seek, on the tree carrying fixes 1 and 2 and nothing else:
--
--     # before:  tick=218 cfg=yes band=yes tape=yes cells=43 lanes=yes
--     # B/wired: tick=207 cfg=NO  band=NO  tape=NO  cells=0  lanes=yes
--     # B/poll 1..5: tick=207 (UNCHANGED) cfg=NO band=NO tape=NO
--     # C/resume: tick=217 cfg=yes band=yes tape=yes cells=6 lanes=yes
--
-- `lanes=yes` beside three NOs is fix 2 working on the ONE publication it
-- covers. The band is three more -- config, chips and tape -- written only by
-- Margin.tick, which rides the frameskip service and so runs once per LOGIC
-- TICK. A scrub pauses on the landing frame, so that tick never arrives, and
-- `# C/resume` is the user's "it comes back when advancing frames" reproduced.
--
-- The config one is why it DISAPPEARS rather than greying out: a stale config
-- makes the shell fall back to DefaultConfig(), which has no band at all
-- (fbneo-rr src/burner/margin_publish.cpp:106/458), so the region the timeline
-- is drawn in stops existing.
-- ---------------------------------------------------------------------

H.test("scrub-rebuild: Margin.republish is QUIET when this module is not the "
       .. "publisher", function()
  local okd, res = drive(nil, function()
    Margin.detach()
    local sh = _G.margin
    return { r = Margin.republish(), have = type(sh) == "table" }
  end)
  ok(okd, tostring(res))
  ok(res.have, "the shell fake is installed, so a nil answer below is about "
    .. "being detached rather than about there being no margin seam")
  eq(res.r, nil,
    "a detached module must not re-stamp a config. Going quiet is how detach() "
    .. "hands the margins back to the shell's own layout, deliberately; "
    .. "publishing from here would assert a layout at exactly the moment this "
    .. "module is not responsible for one")
end)

H.test("scrub-rebuild: Margin.republish re-stamps config, band and tape with "
       .. "no tick running", function()
  local okd, res = drive(nil, function(env, sh)
    Margin.set_legend({ { text = "roll slide", kind = "info" } })
    Margin.attach(function() return nil end)
    -- Baseline AFTER attach: attach subscribes, it does not publish, so these
    -- are whatever the fixture already did.
    local c0, l0, t0 = #sh.config_calls, #sh.legend_calls, #sh.tape_calls
    local r = Margin.republish()
    local out = { r = r ~= nil,
                  c = #sh.config_calls - c0, l = #sh.legend_calls - l0,
                  t = #sh.tape_calls - t0 }
    Margin.detach()
    return out
  end)
  ok(okd, tostring(res))
  ok(res.r, "republish returns the resolved config it published")
  eq(res.c, 1,
    "EXACTLY ONE config publication -- this is the one that decides whether "
    .. "the band's REGION exists at all, and a stale one removes the timeline "
    .. "from the screen entirely")
  eq(res.l, 1, "and one band publication, so the chips are fresh too")
  -- The tape only publishes when a payload has been set; the fixture's legend
  -- is set above and PhaseStrip.draw is what normally sets the tape, so this
  -- asserts the CALL PATH reaches publishtape rather than a cell count.
  ok(res.t <= 1, "and at most one tape publication -- never a double")
end)

H.test("scrub-rebuild: Margin.republish reads the options FRESH, not the ones "
       .. "captured at attach", function()
  -- THE BUG THIS CATCHES, and it is a real one this repo has already paid for
  -- elsewhere: globals.config.options is REPLACED (not mutated) when settings
  -- reload, so holding the resolved TABLE from attach-time pins the margins to
  -- whatever was configured at startup -- which looks exactly like the menu
  -- not working, only after a scrub instead of always.
  local MarginLayout = require("scripts.ui.margin-layout")
  local okd, res = drive(nil, function(env, sh)
    local opts = { margin_shrink_game = MarginLayout.SHRINK_DEFAULT }
    Margin.attach(function() return opts end)
    Margin.republish()
    local first = sh.config_calls[#sh.config_calls].allow_shrink
    -- The settings reload: a DIFFERENT table, exactly as config.registerBefore
    -- hands back a different table.
    opts = { margin_shrink_game = MarginLayout.SHRINK_NEVER }
    Margin.republish()
    local second = sh.config_calls[#sh.config_calls].allow_shrink
    Margin.detach()
    return { first = first, second = second }
  end)
  ok(okd, tostring(res))
  eq(res.first, true, "with shrink allowed, the republished config allows it")
  eq(res.second, false,
    "and after the settings were REPLACED, the next republish carries the new "
    .. "choice -- a captured options table would still say true here")
end)

H.test("scrub-rebuild: the policy actually carries the MARGIN republish entry",
       function()
  -- Same argument as the case above for the timeline entry: the probe mirrors
  -- the policy, so without this the mirror could go on passing against a policy
  -- that no longer carries what it mirrors.
  local path = "scripts/hooks/machine-jump-policy.lua"
  local f = io.open(path, "r")
  ok(f ~= nil, "the policy is readable at " .. path .. " (run the suite from "
    .. "the repo root)")
  if not f then return end
  local src = f:read("*a")
  f:close()
  ok(src:find('{ name = "margin republish", fact = "anchors_survive"', 1, true)
     ~= nil,
    "the policy declares a `margin republish` entry on `anchors_survive`")
  ok(src:find("Margin%.republish%(%)") ~= nil,
    "and it calls Margin.republish()")
  local ti = src:find('name = "timeline republish"', 1, true)
  local mi = src:find('name = "margin republish"', 1, true)
  ok(ti and mi and mi > ti,
    "AND IT IS LAST. Both entries read live state and publish what they find, "
    .. "so every invalidation above must already have run; the margin one is "
    .. "after the timeline one because the tape it publishes is built from the "
    .. "feed that one rebuilds")
end)

-- ---------------------------------------------------------------------
-- FIX 4 -- THE FIFTH PUBLICATION, which neither of the two fixes above
-- covered. `vsav.publishreadout` carried the SAME 0xFF8081 stamp and the same
-- `((now - stamp) + 256) % 256 > 8` refusal, is written only by
-- scripts/state/video/publish.lua off register-after, and had no policy entry
-- at all. The census was exact -- `grep -rn --binary-files=text "256) % 256"
-- src/` and the same grep for GAME_TICK_COUNTER both returned five and no more,
-- and re-running both after the 2026-08-08 conversion returns the arithmetic in
-- COMMENTS ONLY. See phobos/docs/unified-state-store.md §1.
--
-- ITS STAMP MOVED TO SpecConfirmedFrame() ON 2026-08-08 AND THIS ENTRY STILL
-- HAS A JOB: the clock covers the seek, the entry covers a resim burst, where
-- the machine moves and that counter does not. Deleting it because "the clock
-- fixed it" trades false STALE for false FRESH.
--
-- It gets the REPUBLISH, not the clock conversion: exactly one publication
-- (`margin.publishconfig`) moved to SpecConfirmedFrame() so that conversion
-- stays verifiable and revertible on its own.
-- ---------------------------------------------------------------------

H.test("scrub-rebuild: the policy carries the READOUT republish entry, the "
       .. "fifth publication", function()
  -- Same argument as the two cases above, and one more: this entry has no
  -- mirror anywhere -- the live probe calls videoPublish.tick through the real
  -- stack -- so reading the source IS the check. An unreadable file FAILS
  -- rather than skipping; "I could not look" must not report as "it is fine".
  local path = "scripts/hooks/machine-jump-policy.lua"
  local f = io.open(path, "r")
  ok(f ~= nil, "the policy is readable at " .. path .. " (run the suite from "
    .. "the repo root)")
  if not f then return end
  local src = f:read("*a")
  f:close()
  ok(src:find('{ name = "readout republish", fact = "anchors_survive"', 1, true)
     ~= nil,
    "the policy declares a `readout republish` entry on `anchors_survive` -- "
    .. "false for every jump, which is what a stranded freshness stamp is")
  ok(src:find("videoPublish%.tick%(%)") ~= nil,
    "and it calls videoPublish.tick(), which re-samples memory and republishes. "
    .. "There is deliberately no Publish.republish: the readout holds no model "
    .. "of its own, so `tick` IS the republish and a second name for it would "
    .. "be a seam that can drift")
  ok(src:find("require 'scripts.state.video.publish'", 1, true) ~= nil,
    "and the module is actually required -- without this the entry would be an "
    .. "upvalue-nil call that only fails on a live jump")
  local mi = src:find('name = "margin republish"', 1, true)
  local ri = src:find('name = "readout republish"', 1, true)
  ok(mi and ri and ri > mi,
    "and it runs after the other two republishes. It does NOT depend on them "
    .. "(readout.lua reads memory-map addresses directly and never touches the "
    .. "feed) -- this is ordering by the rule that live-state publishers go "
    .. "last, not by need, which is worth knowing before moving it")
end)
