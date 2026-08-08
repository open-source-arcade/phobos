--[[
  THE LIVE DRAW PATH -- scripts/ui/phase-strip.lua's `draw()`, driven for real.

  HOW TO RUN IT

      lua scripts/tests/run.lua                       # the whole suite
      lua -e 'package.path="./scripts/tests/?.lua;./scripts/?.lua;"..package.path;
              require("draw_path_spec"); os.exit(require("harness").run() and 0 or 1)'

  WHAT A PASS LOOKS LIKE: every case below `ok`, and in particular
  `draw-path: the shell really is installed` reporting a non-empty scrub map --
  a zero there means the rest of this file asserted nothing.

  WHY IT EXISTS

  `[MEASURED 2026-08-08]` `ScrubLive.classify` referenced `PhaseFeed` as a bare
  global and raised on EVERY DRAWN FRAME, blanking the tape, while the suite was
  green at 1558 passed / 0 failed. `PhaseStrip.draw` calls it at
  phase-strip.lua:1542. It was found by an agent reading across the seam, not by
  a test, because `layout()` was specced to death (phase_strip_spec.lua, 1892
  lines) and NOTHING CALLED `draw()`. The gap was precisely the glue between
  them: which dependencies the draw calls, in which order, with what.

  SO THIS DRIVES THE REAL ENTRY POINT and injects values around it. It does NOT
  re-implement the call sequence -- a spec that re-stated
  `layout(pub, filters, recent, events, classify)` would have agreed with itself
  forever and passed with `classify` broken, which is the same failure one level
  up. `PhaseStrip.draw` is called; everything else is a stub it reaches through.

  THE TRAP THIS SPEC HAD TO AVOID, AND IT IS THE WHOLE DESIGN

  `ScrubLive.classify` opens `local ring = ScrubLive.ring(); if not ring then
  return nil end`, and `ring()` returns nil unless the `rewind` global exists.
  Offline it does not. So a spec that merely called `draw()` under
  `Fake.install()` would take the early return, never reach the bare global, and
  PASS AGAINST THE BROKEN CODE -- a check that cannot fail, added to close a
  section about checks that cannot fail.

  That is why `Fake.shell` is separate from `Fake.install`, why the first case
  below asserts the shell is present before anything else asserts on the draw,
  and why the scrub map's size is asserted rather than its mere non-nilness.

  PERTURBATIONS RUN AGAINST THIS FILE (each reverted):
    1. re-broke `scripts/state/scrub-live.lua` by moving the PhaseFeed require
       back inside `seek` -> 6 cases FAIL, naming the bare global.
    2. deleted the `rewind` stub from the shell -> the non-vacuity case FAILS
       ("the ring is what makes the classify path live"), proving cases 2..n
       are not passing by early return.
    3. made `PhaseStrip.draw` return before `Margin.set_tape` -> the band case
       FAILS on 0 tape publications.
]]

local H     = require("harness")
local Fake  = require("scripts.tests.fake-emulator")
local eq, ok = H.assert.eq, H.assert.ok

-- Required lazily inside each case: these modules read globals at call time,
-- not at load time, but keeping them local to the case makes the dependency
-- obvious to the next reader.
local PhaseStrip = require("scripts.ui.phase-strip")
local PhaseFeed  = require("scripts.state.phase-feed")
local ScrubLive  = require("scripts.state.scrub-live")
local Margin     = require("scripts.ui.margin")

-- A publication in the shape `vsav.publishedlanes(player, 8)` returns.
local function publication()
  return {
    lanes = {
      { label = "roll slide",    kind = "recovery", frames = 24, start = 0,
        pending = false },
      { label = "roll recovery", kind = "recovery", frames = 21, start = 24,
        pending = true },
    },
    span = 45,
    actionable = { frames = 46, exact = true },
    skips = {}, skip_span = 0, dropped = 0,
  }
end

-- A model tick in the shape `PhaseFeed.record` expects.
local function tick_model(label)
  return {
    lanes = { { label = label, kind = "recovery", frames = 12, start = 0 } },
    reason = { code = "committed" },
    actionable = { frames = 12, exact = true },
  }
end

-- Set the rig up the way a running frame has it: both feeds carrying real
-- history, both publications live, the fork's bindings present.
--
-- `frame` counts UP across the whole fixture. `PhaseFeed.record` calls
-- `forget` on a backwards jump, so a fixture that restarted its counter per
-- player would wipe the history it had just written -- and the spec would then
-- assert on an empty tape while looking like it was asserting on a full one.
local function rig(opts)
  opts = opts or {}
  local env = Fake.install()
  local sh  = Fake.shell(env, opts)
  PhaseFeed.reset()
  local frame, cframe = 1, 1
  for i = 1, 40 do
    for _, player in ipairs({ 0, 1 }) do
      PhaseFeed.record(player, frame, tick_model(i <= 20 and "roll slide"
                                                 or "roll recovery"),
                       cframe, i % 3 == 0 and "crouch" or nil)
    end
    frame, cframe = frame + 1, cframe + 1
  end
  sh.published[0] = publication()
  sh.published[1] = publication()
  return env, sh
end

--[[ RESTORE BEFORE ASSERTING, AND RESTORE EVEN WHEN THE BODY RAISES.

  Both halves are load-bearing and this spec got the second one wrong first.
  CLAUDE.md's rule is "stub `memory` per test and restore BEFORE asserting --
  the assert helpers raise, so a stub restored after an assertion leaks into
  every later spec". The same is true of the code UNDER test raising: the first
  draft called `PhaseStrip.draw()` bare in four cases, and when the C5
  perturbation re-broke it those four never reached `env.restore()`. The stubs
  leaked forward and two later cases failed for a reason that had nothing to do
  with what they assert -- "with no vsav binding" failed BECAUSE a leaked `vsav`
  meant there was one.

  A red run that mislabels which check broke is the failure mode this whole
  section is about, so the teardown cannot be a line at the bottom of a body.

  `body(env, sh)` runs inside a pcall; whatever it returns comes back with it,
  the rig is torn down unconditionally, and every assertion is made afterwards
  on plain values.
]]
local function drive(opts, body)
  local env, sh = rig(opts)
  local okd, res = pcall(body, env, sh)
  env.restore()
  return okd, res, sh, env
end



--[[ ------------------------------------------------------------------
  NON-VACUITY FIRST. Every case after this one is only worth its output if
  the classify path is genuinely live, and "live" here means one specific
  thing: `ScrubLive.ring()` is non-nil, so `classify` runs past its own
  early return and into `PhaseFeed.recent`.
]]
H.test("draw-path: the shell really is installed, so classify runs for real",
function()
  local okd, r = drive(nil, function()
    local map = ScrubLive.classify(0, 120)
    local n = 0
    if map then for _ in pairs(map) do n = n + 1 end end
    return { ring = ScrubLive.ring(), map = map, n = n }
  end)
  ok(okd, tostring(r))
  ok(r.ring ~= nil,
    "the rewind ring is what makes the classify path live; without it "
    .. "ScrubLive.classify returns nil at its first line and every case below "
    .. "passes by saying nothing")
  ok(r.map ~= nil, "and classify answered rather than refusing")
  ok(r.n > 0, "with per-cell verdicts, not an empty map -- got " .. tostring(r.n))
end)

H.test("draw-path: the feed really has history, so the past half is populated",
function()
  local okd, n = drive(nil, function() return #PhaseFeed.recent(0) end)
  ok(okd, tostring(n))
  eq(n, 40, "40 recorded ticks survive into recent(); a lower number means "
    .. "record() called forget() and the fixture is wiping itself")
end)


--[[ ------------------------------------------------------------------
  THE DRAW ITSELF.

  `drive` pcalls the body, so a raise anywhere inside `draw()`'s dependencies
  fails the case carrying that dependency's own message. That is the whole
  point: the C5 defect WAS a raise, and no assertion about the return value
  was needed to catch it -- only a caller.
]]
H.test("draw-path: PhaseStrip.draw runs end to end and reports it drew",
function()
  local okd, r = drive(nil, function(env)
    local drew = PhaseStrip.draw()
    return { drew = drew, paint = env.calls.box + env.calls.text }
  end)
  ok(okd, "draw() raised: " .. tostring(r))
  eq(r.drew, true, "and it says it drew something")
  -- ZERO gui CALLS IS THE CORRECT ANSWER HERE, and asserting the opposite was
  -- this spec's own first wrong guess. `PhaseStrip.draw_on_game` is false by
  -- default -- the tape moved into the margin band, drawn by C++ -- so a
  -- default draw PUBLISHES and paints nothing on the game. "It drew" means the
  -- band got rows. The overlay renderer is exercised by the next case, which
  -- turns the flag on.
  eq(r.paint, 0,
    "with the overlay off, the Lua side paints nothing on the game surface")
end)

H.test("draw-path: with the overlay on, the strip really paints", function()
  local okd, r = drive(nil, function(env)
    local was = PhaseStrip.draw_on_game
    PhaseStrip.draw_on_game = true
    local raised, err = pcall(PhaseStrip.draw)
    PhaseStrip.draw_on_game = was          -- restored even on a raise
    if not raised then error(err, 0) end
    return { boxes = env.calls.box, texts = env.calls.text }
  end)
  ok(okd, "the overlay renderer raised: " .. tostring(r))
  ok(r.boxes > 0, "draw_one paints bars -- 0 boxes means it was never reached")
  ok(r.texts > 0, "and a label")
end)

H.test("draw-path: draw records where it put each player's block", function()
  local okd, last = drive(nil, function()
    PhaseStrip.draw()
    return PhaseStrip.last
  end)
  ok(okd, tostring(last))
  ok(last ~= nil, "PhaseStrip.last is what a probe reads back")
  eq(last.W, 384, "the surface width the stub reported")
  eq(last.H, 224)
  ok(last.rows and last.rows > 0, "with at least one row of tape")
  ok(last.past_segments and last.past_segments > 0,
    "and the recorded history reached the layout -- 0 past segments with 40 "
    .. "ticks recorded means the feed did not arrive")
end)

--[[ THE ONE THAT WOULD HAVE CAUGHT C5, AND IT CATCHES THE WHOLE CLASS.

  A bare global read is nil, and nil is only noticed when something indexes it.
  `Fake.strict_globals` makes the READ itself raise, so the next missing
  module-level require fails here naming itself, rather than three weeks later
  as "the timeline is missing".

  The allowlist is the set of globals this repo deliberately reads to test for
  their own absence at a fork boundary. Anything else is a defect.
]]
H.test("draw-path: the draw reads no bare globals", function()
  local okd, err = drive(nil, function()
    local strict = Fake.strict_globals{
      -- Read by `type(x) ~= "table"` guards, which is a legitimate question
      -- about a binding a stock FBNeo does not have.
      "vsav", "rewind", "margin", "spec", "gui", "emu", "memory", "imgui",
      "canvas", "joypad", "input", "savestate", "sound", "gd", "globals",
      "bit", "fba", "mame",
    }
    local raised, e = pcall(PhaseStrip.draw)
    strict.restore()                        -- restored even on a raise
    if not raised then error(e, 0) end
    return true
  end)
  ok(okd, "a global was read that nothing declares: " .. tostring(err))
end)

H.test("draw-path: strict globals can fail -- the guard itself is checked",
function()
  local strict = Fake.strict_globals{ "vsav" }
  local okd, err = pcall(function() return NoSuchModule.field end)
  local allowed_ok, allowed_err = pcall(function() return vsav end)
  strict.restore()
  eq(okd, false, "reading an undeclared global must raise")
  ok(tostring(err):find("NoSuchModule", 1, true) ~= nil,
    "and the message must name it, so the fix is obvious: " .. tostring(err))
  ok(allowed_ok, "while an allowlisted absent global still reads as nil: "
    .. tostring(allowed_err))
end)


--[[ ------------------------------------------------------------------
  THE SEAM PAST THE DRAW. `draw()` hands the band its rows through
  `Margin.set_legend` / `Margin.set_tape`, and `Margin.tick` publishes them.
  Two calls, two modules, and nothing before tonight ran both in one test --
  which is exactly where C5 lived.
]]
H.test("draw-path: the draw hands the band a tape, and tick publishes it",
function()
  local okd, r, sh = drive(nil, function()
    PhaseStrip.draw()
    Margin.tick(nil)
    return true
  end)
  ok(okd, tostring(r))
  local t = sh.tape_calls[1]
  eq(#sh.config_calls, 1, "the resolved margin config is published once per tick")
  eq(#sh.legend_calls, 1, "and the legend once")
  eq(#sh.tape_calls, 1, "and the tape once -- 0 means draw() never called set_tape")
  ok(t ~= nil and t.cells ~= nil, "with cells")
  ok(t ~= nil and t.lanes ~= nil and #t.lanes == 2, "and both players' lanes")
end)

H.test("draw-path: the scrub ribbon reaches the band, not just the model",
function()
  local okd, r, sh = drive(nil, function()
    PhaseStrip.draw()
    Margin.tick(nil)
    return true
  end)
  ok(okd, tostring(r))
  local scrub = sh.tape_calls[1] and sh.tape_calls[1].scrub or nil
  ok(scrub ~= nil,
    "`scrub` on the published tape is ScrubLive.classify's answer after a "
    .. "round trip through layout() and tape_from_layouts(); nil here is the "
    .. "C5 symptom with the raise removed -- a ribbon that draws nothing")
  -- `#scrub` IS ALWAYS 0 AND MEANS NOTHING. The row is `{ from = ..., states =
  -- {...} }` -- keyed, so the length operator never sees it, and the first
  -- draft of this line passed the C1 shape straight back into a spec written
  -- to close C1. Assert on the array that exists.
  ok(scrub.from ~= nil, "the row says which offset it starts at")
  ok(#scrub.states > 0,
    "and carries per-tick marks: " .. tostring(#scrub.states))
end)


--[[ ------------------------------------------------------------------
  THE OTHER SIDE OF THE FORK. Every guard above has to be checked in the
  direction where the binding is ABSENT too, because that is the branch a
  stock FBNeo takes and it is the branch nobody looks at.
]]
H.test("draw-path: with no vsav binding the draw refuses rather than raising",
function()
  local env = Fake.install()
  local okd, drew = pcall(PhaseStrip.draw)
  env.restore()
  ok(okd, "it must not raise on a build with no vsav: " .. tostring(drew))
  eq(drew, false, "it says it drew nothing")
end)

H.test("draw-path: with no rewind ring the draw still draws, without a ribbon",
function()
  local okd, drew, sh = drive({ ring = false }, function()
    local d = PhaseStrip.draw()
    Margin.tick(nil)
    return d
  end)
  ok(okd, "no rewind surface is not an error: " .. tostring(drew))
  eq(drew, true, "the tape is still worth drawing without a scrubber")
  -- THIS LINE FIRST, AND WITHOUT IT THE NEXT ONE IS VACUOUS. `sh.tape_calls[1]
  -- and ... or nil` is also nil when NO TAPE WAS PUBLISHED AT ALL -- a worse
  -- fact than "a tape without a ribbon", and one `drew == true` cannot rule out
  -- because that is draw()'s own return value, not evidence the seam ran.
  eq(#sh.tape_calls, 1, "a tape WAS published -- 0 makes the next line vacuous")
  eq(sh.tape_calls[1] and sh.tape_calls[1].scrub or nil, nil,
    "and the ribbon is ABSENT rather than a row of `unknown` -- "
    .. "\"cannot scrub\" and \"nothing is retained\" are different facts")
end)

H.test("draw-path: a hidden kind read back from the shell reaches the tape",
function()
  local okd, r, sh = drive({ hidden_kinds = { "recovery" } }, function()
    PhaseStrip.draw()
    Margin.tick(nil)
    return true
  end)
  ok(okd, tostring(r))
  local hidden = sh.tape_calls[1] and sh.tape_calls[1].hidden or nil
  ok(hidden ~= nil and hidden > 0,
    "the Input Viewer checkbox is the only writer and margin.layout() the "
    .. "only reader; a 0 here is the filter never being applied -- got "
    .. tostring(hidden))
end)
