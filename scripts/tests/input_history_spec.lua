--[[
  Spec for scripts/ui/inputHistory.lua -- the two properties that stop the
  input history from crashing the emulator's overlay layer.

  Background: the fbneo overlay releases a one-shot texture the moment its
  per-frame list overflows (64 entries), while ImGui's draw list still
  references it -- a use-after-free that surfaces as an access violation
  inside d3d9.dll. The C++ side is fixed separately; these tests pin the
  Lua side that TRIGGERS it, because a full 80-entry ring was issuing 294
  gui.image calls per frame (246 of them entirely off-screen) and every
  one of those is a texture create in the overlay.

  1. off-screen culling: the ring draws only what is actually visible, so
     one frame stays well under the overlay's 64-texture cap.
  2. no garbage on idle: the per-frame input read reuses a scratch entry,
     so frames that record nothing allocate nothing.

  STUBBING: inputHistory.lua reads gd/gui/emu/globals at REQUIRE time
  (its icon strings are built at load). Every stub here is installed and
  torn down inside each test body, and the module is loaded through a
  fresh package.loaded slot per test -- a require-time assignment would be
  clobbered by whichever spec loads last, and would clobber others in turn
  (this repo has been bitten by that twice).
]]

local H = require("harness")

local SCREEN_W, SCREEN_H = 384, 224

-- Installs stubs, requires a FRESH copy of the module, runs fn(module,
-- counts), then restores every global it touched.
local function with_module(fn)
  local saved = { gd = _G.gd, gui = _G.gui, emu = _G.emu, globals = _G.globals }
  local counts = { image = 0, offscreen = 0, text = 0, box = 0 }

  _G.gd = { createFromPng = function()
    return { gdStr = function() return "PNG" end }
  end }
  package.preload["gd"] = function() return _G.gd end

  _G.gui = {
    image = function(x)
      counts.image = counts.image + 1
      -- an icon is ~11px wide: fully invisible if it ends left of 0
      if x + 11 < 0 or x > SCREEN_W then counts.offscreen = counts.offscreen + 1 end
    end,
    text = function() counts.text = counts.text + 1 end,
    box  = function() counts.box = counts.box + 1 end,
  }
  _G.emu = {
    screenwidth  = function() return SCREEN_W end,
    screenheight = function() return SCREEN_H end,
    framecount   = function() return 1 end,
  }
  _G.globals = {
    ui = { gc_event = nil, input_history = { {}, {} }, show_menu = false },
    config = { options = {
      show_gc_trainer = false,
      skip_nedge_displays = false,
      inp_history_scroll = 0,
    } },
    modules = {},
  }

  local key = "scripts.ui.inputHistory"
  local prev_loaded = package.loaded[key]
  package.loaded[key] = nil
  local ok, err = pcall(function()
    local IH = require(key)
    fn(IH, counts)
  end)
  package.loaded[key] = prev_loaded

  _G.gd, _G.gui, _G.emu, _G.globals = saved.gd, saved.gui, saved.emu, saved.globals
  package.preload["gd"] = nil
  if not ok then error(err, 0) end
end

-- A realistically busy ring: most entries hold at least one button, which
-- is the 7-images-per-entry case (1 direction + 6 button glyphs).
local function busy_history(n)
  local h = {}
  for i = 1, n do
    h[i] = {
      frame = i,
      direction = (i % 9) + 1,
      buttons = { i % 3 == 0, false, false, i % 5 == 0, false, false },
      gc_event = nil,
    }
  end
  return h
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

H.test("input history: a full ring stays under the overlay's 64-texture cap", function()
  with_module(function(IH, counts)
    _G.globals.ui.input_history[1] = busy_history(80)
    IH.guiRegister(1)
    -- Pre-culling this was 294. The cap that matters is 64; assert a real
    -- margin rather than the exact number, so harmless layout tweaks don't
    -- fail the test but a regression to "draw the whole ring" does.
    H.assert.ok(counts.image > 0, "the ring drew something at all")
    H.assert.ok(counts.image < 64,
      ("one frame issued %d gui.image calls, must stay under the 64 cap"):format(counts.image))
  end)
end)

H.test("input history: culls only entries that are genuinely off-screen", function()
  with_module(function(IH, counts)
    _G.globals.ui.input_history[1] = busy_history(80)
    IH.guiRegister(1)
    -- The complement of the test above: the cull must not be so eager that
    -- it clips visible entries. Some off-screen draws are EXPECTED (the
    -- boundary entry, drawn with slack) -- what matters is that the visible
    -- ones are all still there. A 384px-wide screen fits ~10 entries.
    local visible = counts.image - counts.offscreen
    H.assert.ok(visible >= 30,
      ("only %d on-screen images drawn -- the cull is clipping visible entries"):format(visible))
  end)
end)

H.test("input history: idle frames record nothing and allocate nothing", function()
  with_module(function(IH)
    local input = idle_input()
    _G.globals.ui.input_history = { {}, {} }
    -- One priming frame: the first read always records (empty history).
    IH.registerBefore(input)
    local recorded = #_G.globals.ui.input_history[1]

    collectgarbage("collect")
    local before = collectgarbage("count")
    for _ = 1, 600 do IH.registerBefore(input) end
    local after = collectgarbage("count")

    H.assert.eq(#_G.globals.ui.input_history[1], recorded,
      "an unchanged input must not append to the ring")
    -- Pre-fix this allocated ~205 KB (two tables per player per frame).
    -- 20 KB over 600 frames is generous headroom for interpreter noise
    -- while still failing loudly if per-frame allocation returns.
    H.assert.ok(after - before < 20,
      ("600 idle frames allocated %.0f KB -- the scratch entry is not being reused"):format(after - before))
  end)
end)

H.test("input history: a changed input still records a fresh, independent entry", function()
  with_module(function(IH)
    local input = idle_input()
    _G.globals.ui.input_history = { {}, {} }
    IH.registerBefore(input)

    -- Same frame_number is deduped by design, so advance the frame.
    local n = 1
    _G.emu.framecount = function() n = n + 1; return n end

    input["P1 Weak Punch"] = true
    IH.registerBefore(input)
    input["P1 Weak Punch"] = false
    input["P1 Right"] = true
    IH.registerBefore(input)

    local hist = _G.globals.ui.input_history[1]
    H.assert.ok(#hist >= 3, ("expected 3+ recorded entries, got %d"):format(#hist))
    -- The scratch is reused, so a kept entry must be its OWN table: if the
    -- ring held the scratch itself, every entry would alias the newest one.
    local a, b = hist[#hist - 1], hist[#hist]
    H.assert.ok(a ~= b, "consecutive entries must not be the same table")
    H.assert.ok(a.buttons ~= b.buttons, "consecutive entries must not share a buttons table")
    H.assert.eq(a.buttons[1], true, "the older entry kept its own Weak Punch value")
    H.assert.eq(b.buttons[1], false, "the newer entry has its own Weak Punch value")
  end)
end)
