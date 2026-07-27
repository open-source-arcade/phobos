--[[
  The middle tier: load the WHOLE training application off-emulator and
  drive frames through it.

  This was impossible until two things changed. scripts/app.lua now
  returns instead of ending in `while true do ... end` (so a caller gets
  control back), and scripts/tests/fake-emulator.lua supplies the
  emulator globals (so the modules load at all). Together they cover the
  gap between unit specs over pure modules and full lemalta runs that
  need a ROM and take minutes.

  What these tests are for: WIRING. That every module loads and composes,
  that the lifecycle hooks get bound, that a frame can run end to end
  without throwing, and that the per-frame hot path does not quietly
  start allocating again. They deliberately assert nothing about game
  behaviour -- the fake returns zeros, not Vampire Savior.

  Every test installs and restores the globals inside its own body, and
  unloads the app's module tree first. Specs are all required before any
  test runs, so anything installed at require time would be clobbered by
  whichever spec loaded last -- and would clobber the others in turn.
]]

local H = require("harness")
local Fake = require("scripts.tests.fake-emulator")

-- Load a fresh copy of the app against freshly-installed stubs. Returns
-- the app, the env handle, and a done() that restores everything.
local function load_app()
  local env = Fake.install()
  -- Drop cached copies so the app rebuilds against THESE stubs; several
  -- modules capture emulator globals at load time.
  Fake.unload("scripts")
  package.loaded["harness"] = package.loaded["harness"]  -- keep the harness
  local ok, app = pcall(require, "scripts.app")
  local function done()
    Fake.unload("scripts")
    env.restore()
  end
  return ok, app, env, done
end

H.test("app: the whole application loads off-emulator", function()
  local ok, app, env, done = load_app()
  local err = app
  done()
  H.assert.ok(ok, "require 'scripts.app' succeeded (error: " .. tostring(err) .. ")")
end)

H.test("app: requiring it RETURNS instead of trapping the caller in a loop", function()
  -- The regression this guards is the whole reason for the split: the
  -- old entry point ended in `while true`, so require never came back
  -- and every harness that loaded it looked like a silent hang. If
  -- someone moves the loop back into app.lua, this test hangs the suite
  -- rather than failing -- which is itself a loud signal.
  local ok, app, env, done = load_app()
  local has_run, has_step = false, false
  if ok and type(app) == "table" then
    has_run = type(app.run) == "function"
    has_step = type(app.step) == "function"
  end
  done()
  H.assert.ok(ok, "app loaded")
  H.assert.ok(has_step, "app.step() exists so a caller can drive one frame")
  H.assert.ok(has_run, "app.run() exists and is the ONLY thing that loops")
end)

H.test("app: binds the emulator lifecycle hooks", function()
  local ok, app, env, done = load_app()
  local reg = ok and env.registered or {}
  local bound = {}
  for k in pairs(reg) do bound[#bound + 1] = k end
  table.sort(bound)
  done()
  H.assert.ok(ok, "app loaded")
  H.assert.ok(reg.before ~= nil, "registered a before-frame hook")
  H.assert.ok(reg.after ~= nil, "registered an after-frame hook")
  H.assert.ok(reg.start ~= nil, "registered a start hook")
  H.assert.ok(reg.exit ~= nil, "registered an exit hook")
end)

H.test("app: a frame runs end to end without throwing", function()
  local ok, app, env, done = load_app()
  if not ok then done(); H.assert.ok(false, "app loaded: " .. tostring(app)); return end

  -- Drive the before-hook directly rather than app.step(): step() calls
  -- gameLoopService.tick(), which frameadvances, and the point here is
  -- the training pipeline rather than the emulator's clock.
  local ran, err = pcall(env.registered.before)
  done()
  H.assert.ok(ran, "one before-frame pass completed (error: " .. tostring(err) .. ")")
end)

H.test("app: the per-frame path does not allocate unboundedly", function()
  local ok, app, env, done = load_app()
  if not ok then done(); H.assert.ok(false, "app loaded: " .. tostring(app)); return end

  local before_fn = env.registered.before
  if type(before_fn) ~= "function" then
    done(); H.assert.ok(false, "no before-hook to drive"); return
  end

  for _ = 1, 30 do pcall(before_fn) end        -- settle one-time setup
  collectgarbage("collect")
  collectgarbage("stop")                        -- measure allocation, not survival
  local start = collectgarbage("count")
  for _ = 1, 100 do pcall(before_fn) end
  local per_frame = (collectgarbage("count") - start) / 100
  collectgarbage("restart")
  done()

  -- A guard rail, not a target. The live figure against a real match is
  -- larger (the fake returns zeros, so many code paths bail early), so
  -- this is here to catch a regression of the class already fixed twice
  -- -- rebuilding a big table every frame -- not to pin an exact number.
  H.assert.ok(per_frame < 50,
    ("per-frame allocation is bounded (%.2f KB/frame)"):format(per_frame))
end)
