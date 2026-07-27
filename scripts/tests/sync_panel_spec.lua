--[[
  Spec for scripts/dev/sync-panel.lua -- the ImGui panel of the
  hitbox-sync playground.

  Worth having because writing this panel produced two bugs that only
  reading the C++ binding caught, both of which would have looked like
  "the panel is a bit broken" rather than erroring:

    * imgui.TextColored takes 0-255 components in this binding, not
      ImGui's native 0.0-1.0 floats. Passing floats renders everything
      near-black.
    * imgui.Checkbox returns (changed, new_value). Keeping only the first
      return makes every toggle snap back on the following frame.

  The fake's imgui stub reproduces both, so those mistakes fail here
  instead of on screen.
]]

local H = require("harness")
local Fake = require("scripts.tests.fake-emulator")
local SyncProbe = require("scripts.dev.sync-probe")

-- A probe with a known, cycle-dependent distribution.
local function seeded_probe()
  local p = SyncProbe.new()
  for i = 1, 60 do
    local flag = (i % 3 == 0) and 255 or 0
    local lag = (flag == 255) and 2 or 3
    p:observe({ logic = i + lag, anim = i + lag, skip = flag, emu = 1000 + i },
              { logic = i, anim = i, emu = 997 + i, draw_delay = 2, active = true })
  end
  return p
end

local function with_panel(fn)
  local env = Fake.install()
  package.loaded["scripts.dev.sync-panel"] = nil
  local Panel = require("scripts.dev.sync-panel")
  local ok, err = pcall(fn, Panel, env)
  package.loaded["scripts.dev.sync-panel"] = nil
  env.restore()
  if not ok then error(err, 0) end
end

local function joined(env) return table.concat(env.imgui.text, "\n") end

H.test("sync panel: draws the lag, distribution and verdict", function()
  with_panel(function(Panel, env)
    local ui = { paused = false, overlay = false, recording = false }
    Panel.draw(seeded_probe(), { logic = 10, anim = 10, skip = 0, emu = 99 }, nil, ui)
    local text = joined(env)
    H.assert.ok(text:find("logic lag"), "shows the distribution heading")
    H.assert.ok(text:find("by frameskip flag"), "breaks lag down by skip state")
    -- Wording matters here: a tick-lag that varies does NOT mean the
    -- buffer is inconsistent (DRAW_DELAY is denominated in frames and is
    -- constant there), so the panel must describe the observation rather
    -- than diagnose a fault.
    H.assert.ok(text:find("tick%-lag varies"),
      "reports the tick-lag variation for a cycle-dependent probe")
    H.assert.ok(text:find("4 logic ticks per 3 frames"),
      "and explains why a fixed frame delay reads as two tick values")
  end)
end)

H.test("sync panel: every Begin is matched by an End", function()
  with_panel(function(Panel, env)
    local ui = {}
    Panel.draw(seeded_probe(), { logic = 1, anim = 1, skip = 0, emu = 1 }, nil, ui)
    H.assert.eq(env.imgui.ends, #env.imgui.windows,
      "ImGui requires End() even when Begin() returned false")
  end)
end)

H.test("sync panel: still calls End when the window is collapsed", function()
  with_panel(function(Panel, env)
    env.imgui.visible = false        -- Begin() returns false
    local ui = {}
    Panel.draw(seeded_probe(), { logic = 1, anim = 1, skip = 0, emu = 1 }, nil, ui)
    H.assert.eq(env.imgui.ends, 1, "unbalanced Begin/End corrupts the whole UI")
  end)
end)

H.test("sync panel: uses 0-255 colours, not floats", function()
  with_panel(function(Panel, env)
    local ui = {}
    Panel.draw(seeded_probe(), { logic = 1, anim = 1, skip = 0, emu = 1 }, nil, ui)
    H.assert.eq(env.imgui.suspect_float_colour, 0,
      "a 0.0-1.0 colour would render near-black on the real binding")
  end)
end)

H.test("sync panel: a toggled checkbox sticks", function()
  with_panel(function(Panel, env)
    -- Reproduces the real bug: taking Checkbox's FIRST return (changed)
    -- instead of its second (new value) makes the flag flip back as soon
    -- as the click frame passes.
    env.imgui.toggle["Pause"] = true
    local ui = { paused = false }
    Panel.draw(seeded_probe(), { logic = 1, anim = 1, skip = 0, emu = 1 }, nil, ui)
    H.assert.eq(ui.paused, true, "the new value is kept")

    env.imgui.toggle["Pause"] = nil     -- no further interaction
    Panel.draw(seeded_probe(), { logic = 1, anim = 1, skip = 0, emu = 1 }, nil, ui)
    H.assert.eq(ui.paused, true, "and it survives the next frame")
  end)
end)

H.test("sync panel: Reset only REQUESTS a reset", function()
  with_panel(function(Panel, env)
    -- The panel owns no state; resetting the probe from inside it would
    -- rebind a local and silently do nothing to the caller's copy.
    env.imgui.click = "Reset stats"
    local ui = {}
    Panel.draw(seeded_probe(), { logic = 1, anim = 1, skip = 0, emu = 1 }, nil, ui)
    H.assert.eq(ui.reset_requested, true, "the caller is told to reset")
  end)
end)

H.test("sync panel: says WHY there is no reading", function()
  with_panel(function(Panel, env)
    -- "no reading" and "perfectly in sync" must never look the same.
    local ui = {}
    Panel.draw(SyncProbe.new(), { logic = 1, anim = 1, skip = 0, emu = 1 },
      "hitbox pipeline inactive", ui)
    local text = joined(env)
    H.assert.ok(text:find("no reading"), "states that there is no measurement")
    H.assert.ok(text:find("inactive"), "and passes through the reason")
  end)
end)
