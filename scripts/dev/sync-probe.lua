--[[
  How far behind the game is the hitbox display, measured in the GAME'S
  OWN time rather than the emulator's?

  Why this is not obvious. VSAV runs its logic on an internal frameskip
  cadence, and the emulator draws on a schedule of its own; the two do
  not advance together. So "the boxes are one frame late" is ambiguous
  until you say WHICH clock. cps2-hitboxes carries a delay buffer whose
  depth is a constant inherited from the MAME-era script --

      local DRAW_DELAY = 1
      if fba then DRAW_DELAY = DRAW_DELAY + 1 end

  -- i.e. 2 under FBNeo, with nothing in the tree justifying the number.
  Whether the resulting display is actually in sync has been argued about
  rather than measured.

  METHOD. cps2-hitboxes stamps every buffer slot with the game's own
  counters at the moment its box data was read (LOGICAL_FRAME_COUNTER,
  ANIMATION_FRAME_COUNTER, FRAMESKIP_FLAG, LAST_FRAME_SKIPPED) plus
  emu.framecount(). At draw time this reads the stamp off the slot being
  drawn and subtracts it from the live counters. That is a direct
  measurement of the lag, not an inference from draw-call timing -- which
  matters, because an earlier attempt to infer it from draw calls
  measured only the phase drift between the two clocks.

  Both clocks are reported because they answer different questions:
    logic lag -- how stale is the box data relative to the simulation
                 the player is actually fighting (the one that matters
                 for training);
    emu lag   -- how stale relative to what the screen is showing.
  A gap between them IS the frameskip effect, made visible.

  The per-cycle breakdown is the interesting part: if lag varies with
  position in the frameskip cycle, then NO single DRAW_DELAY constant can
  be correct, and that is a finding rather than a tuning exercise.

  MEASURED (600 samples, Morrigan mid-jump, FBNeo, DRAW_DELAY=2):

      lag 2 logic frames : 33.2%   (frameskip flag 0xFF)
      lag 3 logic frames : 66.8%   (frameskip flag 0x00)

  Perfectly correlated with FRAMESKIP_FLAG and never mixed.

  WHAT THAT ACTUALLY MEANS -- an earlier reading of this was wrong. The
  buffer's delay is CONSTANT: DRAW_DELAY = 2 slots, shifted once per
  emulator frame, so the drawn boxes are always exactly 2 EMULATOR FRAMES
  old, with no variation. What varies is the ruler. Measured in the same
  run, the game's logic counter advances by 1 on two thirds of emulator
  frames and by 2 on the remaining third -- VSAV runs 4 logic ticks per 3
  displayed frames. A constant 2-frame delay therefore reads as 2 OR 3
  logic ticks depending on whether one of those two frames was a
  double-advance. Same 2:1 ratio in both distributions, which is why they
  match exactly.

  So this is not an inconsistent buffer, and "no single DRAW_DELAY fits"
  (as an earlier verdict string put it) was wrong: DRAW_DELAY is in
  frames and is perfectly consistent in frames. The real question is
  which unit alignment should be judged in -- and it exposes something
  sharper: the skipped tick's state is never given a frame of its own,
  so one logic state per cycle is never displayed at all. For a training
  tool that is the finding worth chasing, not the constant.

  THE FRAMESKIP RULE IS NOT EMPIRICAL -- IT IS IN THE ROM. The Ghidra
  annotations (fbneo-rr/annotations/vsavj.json, 0x008E4C-0x008E66)
  document the whole decision:

      D0 = game_speed            (0xFF8116)
      D0 = 0x8e6c + D0           frameskip_pattern base + speed
      D1 = frame_counter         (0xFF8081 = LOGICAL_FRAME_COUNTER)
      D1 = D1 % 31               limited to 0-31
      if bit D1 of pattern[D0]:  0xFF8118 = 0xFF, this frame is skipped

  The table at ROM 0x8e6c is a ramp of bit patterns, dumped and decoded
  (tools/ghidra/DumpBytes.py over 0x8e60-0x8ec0): all zeros at the slow
  end (never skip) through 0x55555555 at the fast end (skip every other
  frame). So the cadence is deterministic and predictable per speed, not
  something to sample a distribution of.

  MEASURED, AND STILL OPEN: the skip rate is 0.332 of frames, identical
  across two runs (199/598 and 133/400 -- both 33.2%). The byte the
  routine actually reads at 0xFF8116 is 8, while
  training_settings.game_speed is 3, so those two are NOT the same
  quantity. Neither a byte offset (0x8e6c+8) nor a longword-indexed one
  (0x8e6c+8*4) predicts 0.332 -- they give 0.065 and 0.258. The exact
  addressing mode has to come from the instructions at 0x8E56, not from
  the comment, and until it does the ROM table cannot be used to predict
  the cadence. Recorded here so the next attempt starts from the
  discrepancy rather than rediscovering it.

  NOTE ON THE KEY: `cycle` here is whatever the caller passes, and
  hitbox_sync_run.lua passes FRAMESKIP_FLAG, which is a boolean (0x00 or
  0xFF) -- not the 0..3 cycle index. rawStateService's cycler derives the
  finer 4-tick position if a breakdown at that resolution is wanted; the
  flag alone already separates the two populations cleanly.

  Pure measurement: no drawing, no emulator globals beyond the reads.
  scripts/dev/sync-hud.lua renders it; sync_probe_spec covers the maths.
]]

local SyncProbe = {}

-- The game's counters are single bytes, so they wrap at 256. A plain
-- subtraction goes hugely negative once per 256 frames; this keeps the
-- difference in a sane window and is why the lag readout does not
-- glitch every few seconds.
local function byte_delta(now, then_)
  if now == nil or then_ == nil then return nil end
  return (now - then_) % 256
end
SyncProbe.byte_delta = byte_delta

local MAX_SANE_LAG = 16   -- beyond this the stamp is stale/garbage, not lag

function SyncProbe.new(opts)
  opts = opts or {}
  local self = {
    window = opts.window or 600,     -- samples kept for the distribution
    samples = {},                    -- ring of recent logic lags
    head = 0,
    count = 0,
    hist = {},                       -- logic lag -> occurrences
    by_cycle = {},                   -- frameskip flag -> {n, sum, min, max}
    total = 0,
    skipped = 0,                     -- samples rejected as implausible
    last = nil,                      -- most recent sample, for the HUD
  }
  return setmetatable(self, { __index = SyncProbe })
end

-- Record one observation. `live` and `stamp` are tables of the same
-- counters, read now and recorded when the drawn slot was built.
-- Returns the sample, or nil plus a reason when it is not usable.
function SyncProbe:observe(live, stamp)
  if not stamp then return nil, "no stamp (hitbox buffer not populated)" end
  if stamp.active == false then return nil, "hitbox pipeline inactive" end

  local logic_lag = byte_delta(live.logic, stamp.logic)
  local anim_lag  = byte_delta(live.anim, stamp.anim)
  local emu_lag   = (live.emu and stamp.emu) and (live.emu - stamp.emu) or nil

  if logic_lag == nil then return nil, "counters unavailable" end
  if logic_lag > MAX_SANE_LAG then
    self.skipped = self.skipped + 1
    return nil, "implausible lag " .. logic_lag .. " (stale stamp?)"
  end

  local sample = {
    logic_lag = logic_lag,
    anim_lag = anim_lag,
    emu_lag = emu_lag,
    cycle = live.skip,
    draw_delay = stamp.draw_delay,
  }

  self.head = (self.head % self.window) + 1
  self.samples[self.head] = sample
  if self.count < self.window then self.count = self.count + 1 end
  self.total = self.total + 1
  self.last = sample

  self.hist[logic_lag] = (self.hist[logic_lag] or 0) + 1

  local c = sample.cycle
  if c ~= nil then
    local b = self.by_cycle[c]
    if not b then
      b = { n = 0, sum = 0, min = math.huge, max = -math.huge }
      self.by_cycle[c] = b
    end
    b.n = b.n + 1
    b.sum = b.sum + logic_lag
    if logic_lag < b.min then b.min = logic_lag end
    if logic_lag > b.max then b.max = logic_lag end
  end
  return sample
end

-- Distribution of logic lag over everything observed: sorted rows of
-- {lag, n, pct}, plus min/max/mode and whether it ever varied. `stable`
-- is the headline -- a single value means one constant can describe the
-- delay; more than one means it cannot.
function SyncProbe:distribution()
  local rows, total = {}, 0
  for lag, n in pairs(self.hist) do
    rows[#rows + 1] = { lag = lag, n = n }
    total = total + n
  end
  table.sort(rows, function(a, b) return a.lag < b.lag end)
  local mode, mode_n = nil, -1
  for _, r in ipairs(rows) do
    r.pct = total > 0 and (100 * r.n / total) or 0
    if r.n > mode_n then mode, mode_n = r.lag, r.n end
  end
  return {
    rows = rows,
    total = total,
    min = rows[1] and rows[1].lag or nil,
    max = rows[#rows] and rows[#rows].lag or nil,
    mode = mode,
    stable = #rows <= 1,
    skipped = self.skipped,
  }
end

-- Mean logic lag per frameskip-cycle position. If these differ, the lag
-- is a function of where in the cycle the draw landed, and a single
-- DRAW_DELAY cannot be right for all of them.
function SyncProbe:cycle_table()
  local out = {}
  for cycle, b in pairs(self.by_cycle) do
    out[#out + 1] = {
      cycle = cycle, n = b.n, mean = b.sum / b.n, min = b.min, max = b.max,
    }
  end
  table.sort(out, function(a, b) return a.cycle < b.cycle end)
  return out
end

-- True when the lag depends on cycle position (any two cycles disagree
-- by a whole frame or more) -- the "no single constant works" verdict.
function SyncProbe:varies_by_cycle()
  local t = self:cycle_table()
  if #t < 2 then return false end
  local lo, hi = math.huge, -math.huge
  for _, r in ipairs(t) do
    if r.mean < lo then lo = r.mean end
    if r.mean > hi then hi = r.mean end
  end
  return (hi - lo) >= 1.0
end

return SyncProbe
