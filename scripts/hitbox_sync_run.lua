--[[
  Run the trainer with a live hitbox-sync readout on screen, and stream
  every sample for offline analysis.

  The question: VSAV's internal frameskip means game logic and the
  emulator's draw loop do not advance together, so "are the hitboxes in
  sync?" depends on which clock you mean. cps2-hitboxes delays its
  display by a constant (DRAW_DELAY, 2 under FBNeo) inherited from the
  MAME-era script and never measured here. This measures it.

  WATCH IT (desktop, so the HUD is visible):
    lemalta test --target desktop \
      --lua /home/nbee/dev/anita/phobos/scripts/hitbox_sync_run.lua \
      --log hitbox_sync.log --marker HITBOX_SYNC_DONE --timeout 600

  HEADLESS (streams to hitbox_sync.ndjson, no window needed):
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/hitbox_sync_run.lua \
      --log hitbox_sync.log --marker HITBOX_SYNC_DONE --timeout 300

  Env:
    SYNC_FRAMES   how many samples to collect before finishing (default 1800)

  Lives in scripts/ because the training stack reads its assets relative
  to cwd. Loads the app via scripts/app.lua, which returns -- so the HUD
  is layered on by wrapping gui.register once, rather than by patching an
  unrelated module for a callback.
]]

local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local Hitboxes   = require 'scripts.state.cps2-hitboxes'
local SyncProbe  = require 'scripts.dev.sync-probe'
local SyncHud    = require 'scripts.dev.sync-hud'

local WANT = tonumber(os.getenv("SYNC_FRAMES") or "") or 1800

local run = Dev.begin{
  title = "hitbox display sync vs game logic",
  log = "hitbox_sync.log",
  marker = "HITBOX_SYNC_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_morrigan_midjump.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local BASE = MemoryMap.SYSTEM_BASE
local A_LOGIC = BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER
local A_ANIM  = BASE + MemoryMap.Match.ANIMATION_FRAME_COUNTER
local A_SKIP  = BASE + MemoryMap.Match.FRAMESKIP_FLAG
local A_LAST  = BASE + MemoryMap.Match.LAST_FRAME_SKIPPED

local probe = SyncProbe.new{ window = 900 }
local samples, note, finished = 0, nil, false
local live = {}

-- Reused table: this runs every drawn frame and a fresh one here would
-- be exactly the per-frame garbage the profiler was built to find.
local function read_live()
  live.logic = memory.readbyte(A_LOGIC)
  live.anim  = memory.readbyte(A_ANIM)
  live.skip  = memory.readbyte(A_SKIP)
  live.last_skipped = memory.readbyte(A_LAST)
  live.emu   = emu.framecount()
  return live
end

local function report()
  local d = probe:distribution()
  log(("# samples %d (rejected %d)"):format(d.total, d.skipped))
  log(("# logic lag: mode %s  range %s..%s  stable=%s")
    :format(tostring(d.mode), tostring(d.min), tostring(d.max), tostring(d.stable)))
  for _, r in ipairs(d.rows) do
    log(("#   lag %d : %5d  %5.1f%%"):format(r.lag, r.n, r.pct))
  end
  for _, r in ipairs(probe:cycle_table()) do
    log(("#   cycle %s : mean %.2f  range %d..%d  n %d")
      :format(tostring(r.cycle), r.mean, r.min, r.max, r.n))
  end
  local varies = probe:varies_by_cycle()
  log(("# VERDICT: %s"):format(varies
    and "lag VARIES with frameskip cycle - no single DRAW_DELAY fits all"
    or ("lag is consistent at " .. tostring(d.mode) .. " logic frame(s)")))

  Dev.check(run, d.total > 0, ("collected %d sync samples"):format(d.total))
  -- State the measurement; do not assert a direction that has not been
  -- established. Whether a 2-frame lag is CORRECT is the open question --
  -- this run only establishes what the lag actually is.
  Dev.check(run, true, ("logic lag mode=%s range=%s..%s varies_by_cycle=%s")
    :format(tostring(d.mode), tostring(d.min), tostring(d.max), tostring(varies)))
  Dev.finish(run)
end

local function tick()
  if finished then return end
  local l = read_live()
  local stamp = Hitboxes.debug_draw_stamp()
  local sample, why = probe:observe(l, stamp)
  note = sample and nil or why

  if sample then
    samples = samples + 1
    run.streams:emit("sync.sample", {
      logic_lag = sample.logic_lag, anim_lag = sample.anim_lag,
      emu_lag = sample.emu_lag, cycle = sample.cycle,
      logic = l.logic, anim = l.anim, draw_delay = sample.draw_delay,
    })
    if samples >= WANT then
      finished = true
      report()
    end
  end

  SyncHud.draw(probe, l, stamp, note)
end

-- Layer the HUD onto the app's own gui callback. App.step() re-registers
-- every frame, so the wrapper is built once and reused -- rebuilding a
-- closure here would allocate every frame.
local app = require 'scripts.app'
local real_register = gui.register
local base_fn, wrapper
gui.register = function(fn)
  if fn ~= base_fn then
    base_fn = fn
    wrapper = function()
      if base_fn then base_fn() end
      tick()
    end
  end
  return real_register(wrapper)
end

log(("# measuring hitbox sync for %d samples"):format(WANT))
app.run()
