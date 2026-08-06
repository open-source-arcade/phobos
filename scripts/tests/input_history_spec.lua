--[[
  Spec for scripts/state/input-stream.lua -- the per-player input capture that
  feeds rawStateService.lua's console input log.

  WHAT THIS FILE USED TO COVER, and why half of it is gone. Until 2026-08-06
  this specced scripts/ui/inputHistory.lua, which both CAPTURED inputs and DREW
  a scrolling input display over the bottom of the game. Two of its four cases
  were about that display's off-screen culling: the fbneo overlay releases a
  one-shot texture the moment its per-frame list overflows (64 entries) while
  ImGui's draw list still references it -- a use-after-free surfacing as an
  access violation inside d3d9.dll -- and a full 80-entry ring was issuing 294
  gui.image calls per frame, 246 of them entirely off-screen.

  THAT DISPLAY IS DELETED. The margin input columns replaced it and draw from
  the emulator's own native ring, which never goes near the overlay's texture
  list at all -- so the culling cases are not "no longer checked", they are
  checks on a code path that cannot be reached. Deleting them with the renderer
  is the honest bookkeeping; leaving them passing against a stub would be two
  green tests for a thing that does not exist.

  The two cases below are the ones about CAPTURE, and they survive unchanged in
  substance because the capture did:

  1. no garbage on idle: the per-frame input read reuses a scratch entry, so
     frames that record nothing allocate nothing.
  2. a recorded entry is its OWN table, not the reused scratch.

  STUBBING: the module reads globals/emu at call time (no longer at require
  time -- the icon strings that forced that went with the renderer). Every stub
  is installed and torn down inside each test body, and the module is loaded
  through a fresh package.loaded slot per test: a require-time assignment would
  be clobbered by whichever spec loads last, and would clobber others in turn
  (this repo has been bitten by that twice).
]]

local H = require("harness")

-- Installs stubs, requires a FRESH copy of the module, runs fn(module), then
-- restores every global it touched.
local function with_module(fn)
  local saved = { emu = _G.emu, globals = _G.globals }

  _G.emu = { framecount = function() return 1 end }
  _G.globals = {
    ui = { gc_event = nil, show_menu = false },
    config = { options = { show_gc_trainer = false } },
    modules = {},
  }

  local key = "scripts.state.input-stream"
  local prev_loaded = package.loaded[key]
  package.loaded[key] = nil
  local ok, err = pcall(function()
    local IS = require(key)
    fn(IS)
  end)
  package.loaded[key] = prev_loaded

  _G.emu, _G.globals = saved.emu, saved.globals
  if not ok then error(err, 0) end
end

local function idle_input()
  local input = {}
  for _, p in ipairs({ "P1", "P2" }) do
    for _, k in ipairs({ " Up", " Down", " Left", " Right",
        " Weak Punch", " Medium Punch", " Strong Punch",
        " Weak Kick", " Medium Kick", " Strong Kick" }) do
      input[p .. k] = false
    end
  end
  return input
end

-- Collects everything pushed onto a player's stream, so the assertions are
-- about what SUBSCRIBERS see rather than about a ring this module no longer
-- keeps. That is the whole remaining product of this file.
local function recorder(stream)
  local seen = {}
  stream:subscribe(function(e) seen[#seen + 1] = e end)
  return seen
end

H.test("input stream: idle frames record nothing and allocate nothing", function()
  with_module(function(IS)
    local input = idle_input()
    local seen = recorder(IS.get_history_p1())
    -- One priming frame: the first read always records (nothing recorded yet).
    IS.registerBefore(input)
    local recorded = #seen

    collectgarbage("collect")
    local before = collectgarbage("count")
    for _ = 1, 600 do IS.registerBefore(input) end
    local after = collectgarbage("count")

    H.assert.eq(#seen, recorded, "an unchanged input must not push again")
    -- Pre-fix this allocated ~205 KB (two tables per player per frame). 20 KB
    -- over 600 frames is generous headroom for interpreter noise while still
    -- failing loudly if per-frame allocation returns.
    H.assert.ok(after - before < 20,
      ("600 idle frames allocated %.0f KB -- the scratch entry is not being reused"):format(after - before))
  end)
end)

H.test("input stream: a changed input records a fresh, INDEPENDENT entry", function()
  with_module(function(IS)
    local input = idle_input()
    local seen = recorder(IS.get_history_p1())
    IS.registerBefore(input)

    -- Same frame_number is deduped by design, so advance the frame.
    local n = 1
    _G.emu.framecount = function() n = n + 1; return n end

    input["P1 Weak Punch"] = true
    IS.registerBefore(input)
    input["P1 Weak Punch"] = false
    input["P1 Right"] = true
    IS.registerBefore(input)

    H.assert.ok(#seen >= 3, ("expected 3+ pushed entries, got %d"):format(#seen))
    -- The scratch is reused, so a pushed entry must be its OWN table: if the
    -- stream carried the scratch itself, every subscriber would see the newest
    -- input in place of the one it was handed -- and the console log would
    -- print the same line three times.
    local a, b = seen[#seen - 1], seen[#seen]
    H.assert.ok(a ~= b, "consecutive entries must not be the same table")
    H.assert.ok(a.buttons ~= b.buttons, "consecutive entries must not share a buttons table")
    H.assert.eq(a.buttons[1], true, "the older entry kept its own Weak Punch value")
    H.assert.eq(b.buttons[1], false, "the newer entry has its own Weak Punch value")
    H.assert.eq(b.direction, 6, "the newer entry recorded the new direction")
  end)
end)

H.test("input stream: the menu's own presses are not game inputs", function()
  with_module(function(IS)
    local seen = recorder(IS.get_history_p1())
    local input = idle_input()
    _G.globals.ui.show_menu = true
    local n = 1
    _G.emu.framecount = function() n = n + 1; return n end
    input["P1 Weak Punch"] = true
    for _ = 1, 5 do IS.registerBefore(input) end
    H.assert.eq(#seen, 0,
      "inputs made while the training menu is open must not reach the log")
    -- and it starts recording again the moment the menu closes
    _G.globals.ui.show_menu = false
    IS.registerBefore(input)
    H.assert.eq(#seen, 1, "closing the menu must resume recording")
  end)
end)

H.test("input stream: a savestate load drops the dedup anchor", function()
  with_module(function(IS)
    local seen = recorder(IS.get_history_p1())
    local input = idle_input()
    local n = 1
    _G.emu.framecount = function() n = n + 1; return n end
    input["P1 Weak Punch"] = true
    IS.registerBefore(input)
    H.assert.eq(#seen, 1)

    -- Same input again: deduped, nothing pushed.
    IS.registerBefore(input)
    H.assert.eq(#seen, 1, "an unchanged input must still dedup")

    -- After a load the pre-load entry says nothing about the restored state,
    -- so the next read must record -- otherwise the first input after a load
    -- is silently swallowed, which reads as the log missing it.
    IS.reset()
    IS.registerBefore(input)
    H.assert.eq(#seen, 2, "the first input after a load must be recorded")
  end)
end)
