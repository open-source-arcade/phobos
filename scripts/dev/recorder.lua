--[[
  A per-TICK state recorder, and the two ways to drive it.

  WHY NOT `watch`. spec.rollout's `watch` list samples once per STEP, i.e. once
  per emulated FRAME, and VSAV computes one to two logic ticks inside one frame
  (scripts/state/frameskip.lua predicts exactly which). So a rollout could
  never observe a tick that was computed and never drawn -- and that is most of
  what a wakeup timeline is made of. It is also not hypothetical: the roll
  probe measured the same 24-tick slide as 23 in one run and 24 in another,
  purely from where the frame boundaries fell.

  So this samples the TICK stream (scripts/core/frameskip-service.lua, an exec
  hook at 0x8E26 that emits exactly once per logical tick, forward-only gated
  against repeats and rollbacks) rather than any frame callback.

  TWO DRIVERS, ONE RECORDER. The recorder does not care how the machine is
  being advanced; it records whenever the tick stream fires.

    * `rollout` -- spec.rollout{hooks = true}. ATOMIC: the machine is saved,
      stepped, and restored, so a capture perturbs nothing and can be repeated
      from the same anchor. Requires the observable-rollout support added in
      fbneo-rr 550c0ac4; before it, exec hooks were silent inside a rollout and
      this driver would have recorded nothing at all.
    * `live` -- ordinary frame advance with input driven through the tape.
      Not atomic, but it is the INDEPENDENT path: two capture routes that must
      agree is a much better control than either alone, and the plan keeps it
      for exactly that reason.

  WHAT NOT TO DO INSIDE A ROLLOUT. The Lua tier is forced to OBSERVER for the
  rollout's duration, so a memory WRITE is refused by name. That includes
  Dev.hold(), which re-pins game speed. Hold outside the rollout, never in the
  tick callback -- the recorder does not call it, and a caller should not
  either while `in_rollout` is true.

  USE

    local rec = Recorder.open{
      run  = run,                       -- a Dev.begin run, for log + streams
      base = MemoryMap.P2_BASE,         -- whose struct to read
      observers = Observers.WAKEUP,
      name = "wakeup",
    }
    rec:start()
    rec:rollout{ steps = 120, inputs = plan }
    rec:stop()
    -- rec.rows: one entry per TICK, in order
]]

local Observers = require 'scripts.state.observers'
local Tape      = require 'scripts.dev.tape'

local Recorder = {}
Recorder.__index = Recorder

-- The service registers its exec hook in ITS registerStart, which only runs
-- during a full app boot. A lightweight harness deliberately does not boot the
-- app, so it must start the service itself or the stream never fires and the
-- run times out with no samples and no error -- the documented failure.
local function ensure_tick_service()
  local frameskip = require 'scripts.core.frameskip-service'
  if frameskip.registerStart then frameskip.registerStart() end
  return frameskip
end

function Recorder.open(opts)
  opts = opts or {}
  assert(opts.base, "Recorder.open needs a player struct base")
  local self = setmetatable({}, Recorder)
  self.run       = opts.run
  self.base      = opts.base
  self.name      = opts.name or "recording"
  self.plan      = Observers.plan(opts.observers or Observers.WAKEUP)
  self.rows      = {}
  self.scratch   = {}
  self.started   = false
  self.unsub     = nil
  self.log       = opts.run and opts.run.log or function() end
  -- Change-only NDJSON, on the tick clock, rendered by tools/tape.py.
  self.tape      = Tape.open{
    name    = self.name,
    streams = opts.run and opts.run.streams or nil,
  }
  -- The tick counter the game itself increments (0xFF8081). Recorded beside
  -- the engine's frame number so tick/frame drift is DATA rather than an
  -- assumption -- it is the only witness that cannot be faked by the
  -- recorder's own bookkeeping.
  self.first_tick, self.last_tick = nil, nil
  -- THE TICK COUNTER IS A BYTE and wraps every 256 ticks (~4 seconds), so it is
  -- not usable as a key. tools/timeline.py keys the model's claims on it
  -- (`model.get(r["tick"])`), which means on any recording longer than 256
  -- ticks two real ticks collide onto one claim and the later one wins --
  -- silently, and a knockdown study is easily that long.
  --
  -- `tick_abs` is the same clock unwrapped: monotonic, from 0, for the life of
  -- this recorder. The wrapped `tick` stays too, because it is what the game
  -- actually holds and a reader comparing against a live watch window needs it.
  self.tick_wraps, self.prev_tick = 0, nil
  return self
end

-- One tick. Public so a caller can drive it by hand in an odd situation, but
-- normally invoked by the subscription.
function Recorder:sample(tickdata)
  local row = {}
  Observers.read(self.base, self.plan, row)

  row.tick  = tickdata and tickdata.logical_frame or nil
  row.frame = (type(emu) == "table" and emu.frame_confirmed) and emu.frame_confirmed() or nil

  -- THE REST OF WHAT THE TICK SERVICE ALREADY SENDS. It emits five fields and
  -- this consumed one; the other four were computed, handed over and dropped.
  --
  -- `skipped` is the one that matters most and it is the whole reason a TICK
  -- recorder exists: it says the game computed this tick and never showed it.
  -- A window that opens and closes across skipped ticks is a window no human
  -- could have used, and until now that was invisible in the tape.
  if tickdata then
    row.skipped   = tickdata.last_frame_was_skipped or false
    row.will_skip = tickdata.next_frame_will_be_skipped or false
    row.skip_ix   = tickdata.calculated_frameskip_index
    row.anim_ctr  = tickdata.animation_frame_counter
  end

  -- The unwrapped clock. See the comment where tick_wraps is initialised.
  if row.tick then
    if self.prev_tick and row.tick < self.prev_tick then
      self.tick_wraps = self.tick_wraps + 1
    end
    self.prev_tick = row.tick
    row.tick_abs = self.tick_wraps * 256 + row.tick
  end
  -- Whether this tick was observed inside an observable rollout. A recording
  -- that mixes the two without saying so would be exactly the counting hazard
  -- emu.in_rollout() exists to prevent.
  row.in_rollout = (type(emu) == "table" and emu.in_rollout) and emu.in_rollout() or false

  if row.tick then
    if not self.first_tick then self.first_tick = row.tick end
    self.last_tick = row.tick
  end

  self.rows[#self.rows + 1] = row

  -- The tape keeps only CHANGED rows, so a quiet stretch collapses to one
  -- line while the tick of every transition is preserved.
  local values = {}
  for _, f in ipairs(self.plan) do values[f.key] = row[f.key] end
  -- `skipped` rides in VALUES, not meta: it is an observation about this tick
  -- and it CHANGES, so a tick that was not drawn is a row worth keeping even if
  -- nothing else moved. The counters go in meta, where they cannot defeat the
  -- change-only compression.
  values.skipped = row.skipped
  self.tape:row{ tick = row.tick, phase = row.in_rollout and "rollout" or "live",
                 values = values,
                 meta = { tick_abs = row.tick_abs, frame = row.frame,
                          anim_ctr = row.anim_ctr } }
  return row
end

function Recorder:start()
  if self.started then return self end
  local frameskip = ensure_tick_service()
  self.unsub = frameskip.get_current_frame_frameskip_data():subscribe(function(d)
    self:sample(d)
  end)
  self.started = true
  return self
end

function Recorder:stop()
  if self.unsub then self.unsub() end
  self.unsub, self.started = nil, false
  return self
end

-- ---------------------------------------------------------------------
-- Drivers
-- ---------------------------------------------------------------------

-- Atomic capture. Returns the spec.rollout result plus how many ticks were
-- recorded during it.
function Recorder:rollout(opts)
  opts = opts or {}
  assert(self.started, "Recorder:rollout before :start() -- nothing would be recorded")
  if type(spec) ~= "table" or not spec.rollout then
    error("spec.rollout is unavailable", 2)
  end
  local before = #self.rows
  local r = spec.rollout{
    steps  = opts.steps,
    inputs = opts.inputs,
    watch  = opts.watch,
    -- The whole point. Without this the exec hook is silent inside the
    -- rollout and `before == after`, which the caller should assert.
    hooks  = true,
  }
  return r, #self.rows - before
end

-- Non-atomic capture: advance N frames, recording every tick that occurs.
-- `on_tick(i)` runs once per FRAME before the advance, for driving input.
function Recorder:live(frames, on_tick)
  assert(self.started, "Recorder:live before :start()")
  local before = #self.rows
  for i = 1, frames do
    if on_tick then on_tick(i) end
    emu.frameadvance()
  end
  return #self.rows - before
end

-- ---------------------------------------------------------------------
-- What the recording claims about itself
-- ---------------------------------------------------------------------

-- The check the whole design exists to pass: the number of samples must equal
-- the distance the GAME'S OWN tick counter travelled. A recorder whose
-- bookkeeping had come unstuck would still produce a tidy, strictly-increasing
-- sequence -- which is exactly what makes that failure invisible -- so the
-- oracle has to be the machine's clock, not ours.
--
-- LOGICAL_FRAME_COUNTER is a byte and wraps at 256, so the span is computed
-- mod 256. Returns recorded, expected.
function Recorder:coverage()
  local n = #self.rows
  if not self.first_tick or not self.last_tick or n == 0 then return n, nil end
  local span = (self.last_tick - self.first_tick) % 256
  return n, span + 1     -- inclusive of both ends
end

function Recorder:summary()
  local n, expected = self:coverage()
  local rollout_rows = 0
  for _, r in ipairs(self.rows) do
    if r.in_rollout then rollout_rows = rollout_rows + 1 end
  end
  return {
    rows = n, expected = expected, rollout_rows = rollout_rows,
    first_tick = self.first_tick, last_tick = self.last_tick,
    tape = self.tape:summary(),
  }
end

return Recorder
