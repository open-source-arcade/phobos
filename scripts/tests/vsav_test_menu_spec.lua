--[[
  Spec for scripts/trainers/vsav-test-menu.lua -- the one place that writes
  the game's speed.

  ONE BUG, AND IT IS THE KIND THAT NEVER LOOKS LIKE A BUG. The module used to
  remember the last value it wrote in a Lua variable and skip the write while
  the config still matched it. A Lua variable cannot see the machine being
  MOVED IN TIME: a savestate load restores 0xFF8116 out of the state, the cache
  still says "already at the configured speed", and the correcting write never
  happens. RAM and the module disagree from then on, with the module believing
  itself right.

  WHY IT MATTERS BEYOND A MENU. Frameskip decides how many logic ticks an
  emulated frame computes, and macro playback advances per emulated FRAME -- so
  a speed the user did not choose is a timing change, and a replay that should
  be frame-exact quietly is not. It presents as an inconsistent game rather than
  as a fault here, which is why it wants a test rather than care.

  These stub `memory` per test and restore it before asserting: the assert
  helpers raise, so a stub restored afterwards leaks into every later spec.
  -> docs/harness.md section 7
]]

local H = require("harness")

local FRAMESKIP_ADDR = 0xFF8116
local MENU_ADDR      = 0xFF80A3

-- A fake machine: a byte store plus a log of what was written to it, so a test
-- can assert on the WRITES and not only on the resting state. "It ended up
-- right" and "it corrected it" are different claims, and only the second one
-- says the stale cache is gone.
local function machine(initial)
  local m = { ram = {}, writes = 0 }
  for addr, v in pairs(initial or {}) do m.ram[addr] = v end
  m.memory = {
    readbyte = function(a) return m.ram[a] or 0 end,
    writebyte = function(a, v) m.ram[a] = v; m.writes = m.writes + 1 end,
  }
  return m
end

-- Load the module against a given machine, and hand back a stepper. The module
-- is re-required each time so no state can survive between tests -- which is
-- the whole subject here.
local function withMachine(m, fn)
  local saved = rawget(_G, "memory")
  rawset(_G, "memory", m.memory)
  package.loaded["scripts.trainers.vsav-test-menu"] = nil
  local ok, err = pcall(function()
    local mod = require("scripts.trainers.vsav-test-menu")
    fn(mod)
  end)
  rawset(_G, "memory", saved)
  package.loaded["scripts.trainers.vsav-test-menu"] = nil
  if not ok then error(err, 0) end
end

H.test("test-menu: the configured speed is written when RAM disagrees", function()
  local m = machine{}
  local frameskip, menu, writes
  withMachine(m, function(mod)
    mod.registerBefore(3)
    frameskip, menu, writes = m.ram[FRAMESKIP_ADDR], m.ram[MENU_ADDR], m.writes
  end)
  H.assert.eq(frameskip, 0x08, "game speed 3 sets frameskip 0x08")
  H.assert.eq(menu, 3, "and the menu byte the game reads back")
  H.assert.ok(writes > 0, "it actually wrote")
end)

H.test("test-menu: a settled speed is not rewritten every frame", function()
  -- The cache existed for a reason and dropping it must not turn this into two
  -- writes per frame forever. Reading the bytes back gets the same saving
  -- without being able to go stale.
  local m = machine{ [FRAMESKIP_ADDR] = 0x08, [MENU_ADDR] = 3 }
  local writes
  withMachine(m, function(mod)
    for _ = 1, 10 do mod.registerBefore(3) end
    writes = m.writes
  end)
  H.assert.eq(writes, 0, "ten frames at a speed already set write nothing")
end)

H.test("test-menu: a savestate load does NOT desync the speed", function()
  -- THE REGRESSION, and the one this file exists for.
  --
  -- Run a while at the configured speed, then have the machine come back at a
  -- different one -- which is exactly what loading a savestate recorded at
  -- another speed does. The module must notice and put it back.
  --
  -- With the old Lua cache this test fails: `current_speed` still reads 3, the
  -- write is skipped, and RAM keeps the savestate's 0x00 while the config says
  -- 3. Nothing anywhere reports a problem.
  local m = machine{}
  local frameskip, menu
  withMachine(m, function(mod)
    for _ = 1, 5 do mod.registerBefore(3) end        -- settled at speed 3
    m.ram[FRAMESKIP_ADDR] = 0x00                     -- <- the savestate load
    m.ram[MENU_ADDR]      = 0
    mod.registerBefore(3)                            -- the very next frame
    frameskip, menu = m.ram[FRAMESKIP_ADDR], m.ram[MENU_ADDR]
  end)
  H.assert.eq(frameskip, 0x08,
    "the frame after a savestate load restores the configured frameskip")
  H.assert.eq(menu, 3, "and the menu byte with it")
end)

H.test("test-menu: HALF a match is still a disagreement", function()
  -- The two bytes are written together and can be restored apart -- a state
  -- saved mid-write, or anything else touching one of them. Checking only the
  -- frameskip byte would leave the menu byte the game reads permanently wrong
  -- while everything looked settled.
  local m = machine{ [FRAMESKIP_ADDR] = 0x08, [MENU_ADDR] = 0 }
  local menu, writes
  withMachine(m, function(mod)
    mod.registerBefore(3)
    menu, writes = m.ram[MENU_ADDR], m.writes
  end)
  H.assert.eq(menu, 3, "the menu byte is corrected even though frameskip matched")
  H.assert.ok(writes > 0, "and the disagreement was acted on")
end)

H.test("test-menu: speed 0 is a real setting, not an absence", function()
  -- 0x00 is the frameskip value for "draw every tick" and also the value an
  -- untouched byte has. A check written as `if not ram[addr]` would treat the
  -- correct resting state as unset and write every frame forever.
  local m = machine{ [FRAMESKIP_ADDR] = 0x00, [MENU_ADDR] = 0 }
  local writes
  withMachine(m, function(mod)
    for _ = 1, 5 do mod.registerBefore(0) end
    writes = m.writes
  end)
  H.assert.eq(writes, 0, "speed 0 already set writes nothing")
end)
