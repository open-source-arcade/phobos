--[[
  Does 0x0182B4 (the per-move properties read, A3+0x1C) EVER execute at all,
  for ANY object, during a real match -- not just filtered to P1? Two prior
  attempts (blocking, then a real unguarded hit) both showed zero firings
  for a1==P1_BASE. Before concluding anything about when this path is taken,
  check whether it fires for ANYONE (P2, projectiles, etc.) in the same
  window, to tell "rare/conditional" from "not modeled by my test at all."
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute

local run = Dev.begin{
  title = "does 0x0182B4 fire at all, for any object?",
  log = "investigate_0182b4_ever_fires.log",
  marker = "0182B4_EVER_FIRES_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local total = 0
local a1_histogram = {}
local handle = cpu.setbreak(0x0182B4, "exec", function(address, kind, value, pc)
  total = total + 1
  local oka1, a1 = pcall(cpu.getregister, "a1")
  if oka1 then
    a1_histogram[a1] = (a1_histogram[a1] or 0) + 1
  end
end)
log(("# armed: %s"):format(tostring(handle ~= nil)))

local function x_of(base) return memory.readword(base + P.X_POS) end

local phase = "close_distance"
local p2_ticks_left = 0
local done = false
local TICKS_MAX = 600

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  local set = {}
  if phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "attacking"; p2_ticks_left = 4 end
  elseif phase == "attacking" then
    if p2_ticks_left <= 0 and (run.frame % 15) == 0 then p2_ticks_left = 4 end
    if p2_ticks_left > 0 then
      -- Mash a variety: lp, then hp, then mk, cycling, to raise the odds
      -- of hitting whatever specific condition this path needs.
      local cycle = math.floor(run.frame / 60) % 3
      local role = ({"lp","hp","mk"})[cycle + 1]
      set[keys2[role]] = true
      p2_ticks_left = p2_ticks_left - 1
    end
  end
  pcall(joypad.set, set)

  if run.frame >= TICKS_MAX then
    done = true
    log(("# %d total firings of 0x0182B4 over %d ticks"):format(total, TICKS_MAX))
    local n = 0
    for a1, count in pairs(a1_histogram) do
      n = n + 1
      local tag = (a1 == MemoryMap.P1_BASE) and "P1" or ((a1 == MemoryMap.P2_BASE) and "P2" or "OTHER")
      log(("#   a1=0x%06X (%s): %d firings"):format(a1, tag, count))
    end
    log(("# %d distinct a1 value(s) seen"):format(n))
    run.streams:emit("0182b4_ever_fires.result", { total = total, a1_histogram = a1_histogram })
    pcall(cpu.clearbreak, handle)
    Dev.check(run, true, "ran full window")
    Dev.finish(run)
  end
end)
