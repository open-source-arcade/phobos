--[[
  PLAYGROUND: hitbox display sync, as a live ImGui panel.

  Not a test. There is no marker, no pass/fail, and it never finishes --
  it loads the normal trainer and adds a panel you can sit in front of
  while playing. Use it to poke at the question rather than to answer it
  once:

      lemalta --lua playground_hitbox_sync training

  (--lua takes a path or a fuzzy substring of scripts/ + dev-scripts/,
  and is a TOP-LEVEL option, so it precedes the subcommand.)

  WHAT IT MEASURES. VSAV runs its logic on an internal frameskip cadence
  while the emulator draws on its own schedule, so "are the hitboxes in
  sync?" is ambiguous until you name the clock. cps2-hitboxes stamps each
  delay-buffer slot with the game's own counters when its box data is
  read; this reads that stamp back off the slot being drawn and
  subtracts it from the live counters. See scripts/dev/sync-probe.lua.

  A headless, fixed-length version of the same measurement lives in
  scripts/hitbox_sync_run.lua, for when you want a number in a log
  rather than something to watch.

  Sampling happens in the ImGui callback -- i.e. at draw time, which is
  the moment the question is about -- and continues whether or not the
  panel is visible, so collapsing it does not silently stop the
  measurement.
]]

local MemoryMap = require 'scripts.state.memory-map'
local Hitboxes  = require 'scripts.state.cps2-hitboxes'
local SyncProbe = require 'scripts.dev.sync-probe'
local SyncHud   = require 'scripts.dev.sync-hud'
local Streams   = require 'scripts.dev.streams'

local BASE    = MemoryMap.SYSTEM_BASE
local A_LOGIC = BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER
local A_ANIM  = BASE + MemoryMap.Match.ANIMATION_FRAME_COUNTER
local A_SKIP  = BASE + MemoryMap.Match.FRAMESKIP_FLAG
local A_LAST  = BASE + MemoryMap.Match.LAST_FRAME_SKIPPED

local probe = SyncProbe.new{ window = 3600 }
local pipeline = PipelineProbe.new()

-- Reused clock table: this is read three times per frame and a fresh
-- table each time would be exactly the per-frame garbage the allocation
-- profiler exists to find.
local clocks = {}
local function read_clocks()
  clocks.emu   = emu.framecount()
  clocks.anim  = memory.readbyte(BASE + MemoryMap.Match.ANIMATION_FRAME_COUNTER)
  clocks.logic = memory.readbyte(BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER)
  return clocks
end

local ui = {
  paused = false,
  overlay = false,       -- also draw the compact readout on the game screen
  recording = false,     -- stream every sample to NDJSON
}
local stream = nil
local note = nil
local live = {}          -- reused; a fresh table here would be per-frame garbage

local function read_live()
  live.logic = memory.readbyte(A_LOGIC)
  live.anim  = memory.readbyte(A_ANIM)
  live.skip  = memory.readbyte(A_SKIP)
  live.last_skipped = memory.readbyte(A_LAST)
  live.emu   = emu.framecount()
  return live
end

local function ensure_stream()
  if stream or ui.stream_err then return end
  ui.stream_path = "hitbox_sync_playground.ndjson"
  local ok, s = pcall(Streams.open, {
    path = ui.stream_path,
    run_id = "playground-" .. tostring(emu.framecount()),
    frame_fn = emu.framecount,
  })
  if ok and s then stream = s else ui.stream_err = tostring(s) end
end

local function sample()
  if ui.paused then return end
  local l = read_live()
  local stamp = Hitboxes.debug_draw_stamp()
  local s, why = probe:observe(l, stamp)
  note = s and nil or why
  if s and ui.recording then
    ensure_stream()
    if stream then
      stream:emit("sync.sample", {
        logic_lag = s.logic_lag, anim_lag = s.anim_lag, emu_lag = s.emu_lag,
        skipflag = s.cycle, logic = l.logic, anim = l.anim,
        draw_delay = s.draw_delay,
      })
    end
  end
end

local SyncPanel = require 'scripts.dev.sync-panel'
local PipelineProbe = require 'scripts.dev.pipeline-probe'

imgui.register(function()
  sample()        -- before Begin, so collapsing the panel does not stop it
  pipeline:mark_draw(read_clocks())
  SyncPanel.draw(probe, live, note, ui, pipeline)
  -- The panel only asks; performing the reset is the caller's job.
  if ui.reset_requested then
    ui.reset_requested = false
    probe = SyncProbe.new{ window = 3600 }
    pipeline = PipelineProbe.new()
    note = nil
  end
end)

-- Optional compact readout over the game itself, for when the panel is
-- not where you are looking. Layered by wrapping gui.register once --
-- App.step re-registers every frame, so rebuilding the wrapper here
-- would allocate per frame.
-- Chain onto the app's frame hooks by intercepting the registrations
-- before it makes them. emu.registerbefore/after REPLACE rather than
-- chain, so registering afterwards would silently drop the app's own.
local real_before, real_after = emu.registerbefore, emu.registerafter
local app_before, app_after
emu.registerbefore = function(fn)
  app_before = fn
  return real_before(function()
    if app_before then app_before() end
    pipeline:mark_before(read_clocks())
  end)
end
emu.registerafter = function(fn)
  app_after = fn
  return real_after(function()
    if app_after then app_after() end
    pipeline:mark_after(read_clocks())
  end)
end

local app = require 'scripts.app'
local real_register = gui.register
local base_fn, wrapper
gui.register = function(fn)
  if fn ~= base_fn then
    base_fn = fn
    wrapper = function()
      if base_fn then base_fn() end
      if ui.overlay then SyncHud.draw(probe, live, nil, note) end
    end
  end
  return real_register(wrapper)
end

print("[hitbox-sync] playground loaded -- see the 'Hitbox sync' ImGui panel")
app.run()
