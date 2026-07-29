--[[
  Creates a savestate with P1/P2 already at point-blank range (pushbox-
  limited distance, dx~=32-36), so every future test can start from it
  directly instead of scripting a distance-closing dance each time -- the
  actual source of the drift/oscillation bug in investigate_contact_jitter.lua
  (holding no input once "close enough" let the characters wander apart
  again between attack attempts).

  Loads vsavj_p1_demitri.fs, closes distance, then holds BOTH players
  neutral (no input) for a settle window once close, and saves the result
  to vsavj_p1_demitri_pointblank.fs alongside the source savestate.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local SOURCE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"
local DEST = "../dev-scripts/savestates/vsavj_p1_demitri_pointblank.fs"

local run = Dev.begin{
  title = "create a point-blank-range savestate from vsavj_p1_demitri.fs",
  log = "make_pointblank_savestate.log",
  marker = "POINTBLANK_SAVESTATE_DONE",
  savestate = SOURCE,
  require = { in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local function x_of(b) return memory.readword(b + P.X_POS) end

local phase = "close_distance"
local settle_ticks = 0
local done = false
local TICKS_MAX = 600

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log("# TIMEOUT -- distance never closed")
    Dev.check(run, false, "point-blank distance reached")
    Dev.finish(run)
    return
  end

  local set = {}
  local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
  if dx < 0 then dx = -dx end

  if phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    if dx <= 36 then
      phase = "settle"
      log(("# tick %d: reached point-blank (dx=%d), settling %d ticks with no input")
            :format(run.frame, dx, 30))
    end
  elseif phase == "settle" then
    -- Explicitly neutral -- no input at all, let position/state settle
    -- fully before saving, so replays from this savestate start from a
    -- clean, quiescent frame rather than mid-approach momentum.
    settle_ticks = settle_ticks + 1
    if settle_ticks >= 30 then
      done = true
      local final_dx = dx
      local ok, err = pcall(savestate.save, DEST)
      log(("# saved to %s (dx=%d): %s"):format(DEST, final_dx, tostring(ok and "ok" or err)))
      Dev.check(run, ok, "savestate.save succeeded")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
