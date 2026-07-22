--[[
  Guards the hotkey-events migration to the lean reactive core.

  Reproduces the joypad.getup() release-edge the real consumers
  (controller.lua, stage-select.lua) react to: a key reads `false` the
  frame before release and is absent (nil) the frame of release, so
  `delta.current == nil and delta.previous == false` is the release.

  Stubs the host `joypad` global; hotkey-events only touches it inside
  push(), so requiring the module is safe.
]]

local H = require("harness")
local eq = H.assert.eq

joypad = { _frame = {}, getup = function() return joypad._frame end }

local HE = require("./scripts/core/hotkey-events")

local function frame(tbl)
  joypad._frame = tbl
  HE.push()
end

H.test("hotkey-events: watchJoypadKey memoizes per key", function()
  eq(HE.watchJoypadKey("P1 Coin"), HE.watchJoypadKey("P1 Coin"))
end)

H.test("hotkey-events: reports the release edge (prev=false, current=nil)", function()
  local coin = HE.watchJoypadKey("P1 Coin")
  frame({ ["P1 Coin"] = false }) -- up-but-present
  frame({}) -- released: key absent
  local d = coin:getValue()
  eq(d.current, nil)
  eq(d.previous, false)
end)

H.test("hotkey-events: no false edge while held", function()
  local vol = HE.watchJoypadKey("P1 Volume Up")
  frame({ ["P1 Volume Up"] = false })
  frame({ ["P1 Volume Up"] = false })
  local d = vol:getValue()
  eq(d.current, false)
  eq(d.previous, false)
end)

H.test("hotkey-events: delta updates live via subscribe", function()
  local key = HE.watchJoypadKey("P1 Coin")
  local last
  key:subscribe(function(v) last = v end)
  frame({ ["P1 Coin"] = false })
  frame({}) -- release
  eq(last.current, nil)
  eq(last.previous, false)
end)
