--[[
  Run the trainer with a live hitbox-sync readout on screen, and stream
  every sample for offline analysis.

  The question: VSAV's internal frameskip means game logic and the
  emulator's draw loop do not advance together, so "are the hitboxes in
  sync?" depends on which clock you mean. cps2-hitboxes delays its
  display by a constant (DRAW_DELAY, 2 under FBNeo) inherited from the
  MAME-era script and never measured here. This measures it.

  WATCH IT (desktop, so the HUD is visible):
    lemalta test --alongside --target desktop \
      --lua /home/nbee/dev/anita/phobos/scripts/hitbox_sync_run.lua \
      --log hitbox_sync.log --marker HITBOX_SYNC_DONE --timeout 600

  HEADLESS (streams to hitbox_sync.ndjson, no window needed):
    lemalta test --alongside \
      --lua /home/nbee/dev/anita/phobos/scripts/hitbox_sync_run.lua \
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
local PipelineProbe = require 'scripts.dev.pipeline-probe'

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
-- 0xFF8116, the value the frameskip routine at 0x008E4C actually reads
-- (per the Ghidra annotations) to index the pattern table at ROM 0x8e6c.
-- Read rather than assumed: the training setting of the same name did
-- not predict the observed skip rate, so the mapping between them is not
-- the identity.
local A_SPEED = BASE + 0x116

local probe = SyncProbe.new{ window = 900 }
local pipeline = PipelineProbe.new()

local clocks = {}
local function read_clocks()
  clocks.emu   = emu.framecount()
  clocks.anim  = memory.readbyte(A_ANIM)
  clocks.logic = memory.readbyte(A_LOGIC)
  return clocks
end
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
  -- The floor under every figure above: is the overlay even painted with
  -- RAM in the state that produced the picture?
  -- Observed skip cadence vs what the ROM pattern table predicts.
  local speed = memory.readbyte(A_SPEED)
  log(("# GAME SPEED byte at 0xFF8116 = %d (0x%02X)"):format(speed, speed))
  log(("# training_settings.game_speed = %s")
    :format(tostring(globals and globals.config and globals.config.options
            and globals.config.options.game_speed)))

  local pr = pipeline:report()
  log(("# PIPELINE draw-vs-end-of-frame  emu %s  anim %s  logic %s  (n %d)")
    :format(tostring(pr.emu.mode), tostring(pr.anim.mode),
            tostring(pr.logic.mode), pr.samples))
  log(("#   consistent? emu=%s anim=%s logic=%s")
    :format(tostring(pr.emu.constant), tostring(pr.anim.constant),
            tostring(pr.logic.constant)))
  log("# " .. pipeline:verdict())
  Dev.check(run, true, pipeline:verdict())

  local varies = probe:varies_by_cycle()
  -- Careful with the wording: a lag that varies in LOGIC TICKS does not
  -- mean the buffer is inconsistent. DRAW_DELAY is denominated in
  -- emulator frames and is constant there; the game advances 1 or 2
  -- logic ticks per frame (4 per 3), so a fixed frame delay reads as two
  -- different tick values. Say what was measured, not a diagnosis.
  log(("# VERDICT: logic-tick lag %s"):format(varies
    and ("varies (" .. tostring(d.min) .. ".." .. tostring(d.max)
         .. ") with skip state -- expected for a fixed frame delay, since "
         .. "the game runs 4 logic ticks per 3 frames")
    or ("is constant at " .. tostring(d.mode))))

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
  pipeline:mark_draw(read_clocks())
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
-- Chain onto the app's frame hooks by intercepting the registrations
-- before it makes them: emu.registerbefore/after REPLACE rather than
-- chain, so registering afterwards would drop the app's own.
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
      tick()
    end
  end
  return real_register(wrapper)
end

log(("# measuring hitbox sync for %d samples"):format(WANT))
app.run()
