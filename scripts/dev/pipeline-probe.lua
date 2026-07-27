--[[
  Does the Lua overlay draw inside the frame it reads, or after
  emulation has already moved on?

  This is a different question from scripts/dev/sync-probe.lua. That one
  measures how stale the hitbox DELAY BUFFER is. This one measures the
  floor underneath it: whether a value read from RAM at draw time even
  belongs to the picture being composited. If it does not, then no
  DRAW_DELAY setting can align the boxes with the sprites, because the
  error lives in the render pipeline rather than in the script -- and
  every sync number measured elsewhere needs this subtracted from it.

  METHOD. Sample the same three clocks at three points in a frame:

    before  emu.registerbefore  -- before the frame is emulated
    after   emu.registerafter   -- RAM is final for this frame
    draw    the gui callback    -- the overlay is being painted

  The interesting delta is draw-minus-after. If it is always zero, the
  overlay is painted with RAM in exactly the state that produced the
  picture, and you CAN draw a value on the frame you discovered it. Any
  consistent non-zero is the architectural offset.

  Deltas are tracked per clock because they can disagree, and the
  disagreement is informative: emu.framecount() counts emulator frames,
  while the game's own counters advance on its internal frameskip
  cadence. A draw that is 0 emulator frames but 1 animation tick behind
  is a frameskip artefact, not a render-pipeline one.

  Pure: no emulator globals, no drawing. The caller reads the clocks.
]]

local PipelineProbe = {}

local function byte_delta(now, then_)
  if now == nil or then_ == nil then return nil end
  return (now - then_) % 256
end

local function new_hist() return { hist = {}, n = 0 } end

local function record(h, v)
  if v == nil then return end
  h.hist[v] = (h.hist[v] or 0) + 1
  h.n = h.n + 1
end

local function summarise(h)
  local rows, mode, mode_n = {}, nil, -1
  for v, n in pairs(h.hist) do
    rows[#rows + 1] = { value = v, n = n }
    if n > mode_n then mode, mode_n = v, n end
  end
  table.sort(rows, function(a, b) return a.value < b.value end)
  for _, r in ipairs(rows) do r.pct = h.n > 0 and (100 * r.n / h.n) or 0 end
  return {
    rows = rows, n = h.n, mode = mode,
    min = rows[1] and rows[1].value or nil,
    max = rows[#rows] and rows[#rows].value or nil,
    constant = #rows <= 1,
  }
end

function PipelineProbe.new()
  return setmetatable({
    before = nil, after = nil,
    d_emu = new_hist(),      -- draw - after, in emulator frames
    d_anim = new_hist(),     -- draw - after, in animation ticks
    d_logic = new_hist(),    -- draw - after, in logic ticks
    emulated = new_hist(),   -- after - before, i.e. did the frame advance
    samples = 0,
    last = nil,
  }, { __index = PipelineProbe })
end

-- `clocks` = { emu = n, anim = n, logic = n }
function PipelineProbe:mark_before(clocks)
  self.before = { emu = clocks.emu, anim = clocks.anim, logic = clocks.logic }
end

function PipelineProbe:mark_after(clocks)
  self.after = { emu = clocks.emu, anim = clocks.anim, logic = clocks.logic }
  if self.before then
    record(self.emulated, byte_delta(self.after.anim, self.before.anim))
  end
end

-- Call while the overlay is painting. Returns the sample, or nil if no
-- end-of-frame reading has been taken yet (the very first draw).
function PipelineProbe:mark_draw(clocks)
  local a = self.after
  if not a then return nil, "no end-of-frame sample yet" end

  local s = {
    emu = (clocks.emu ~= nil and a.emu ~= nil) and (clocks.emu - a.emu) or nil,
    anim = byte_delta(clocks.anim, a.anim),
    logic = byte_delta(clocks.logic, a.logic),
  }
  record(self.d_emu, s.emu)
  record(self.d_anim, s.anim)
  record(self.d_logic, s.logic)
  self.samples = self.samples + 1
  self.last = s
  return s
end

function PipelineProbe:report()
  return {
    samples = self.samples,
    emu = summarise(self.d_emu),
    anim = summarise(self.d_anim),
    logic = summarise(self.d_logic),
    emulated_per_frame = summarise(self.emulated),
  }
end

-- The headline. True when every clock says the overlay is painted with
-- RAM in exactly the state that produced the picture -- i.e. a value can
-- be drawn on the frame it was discovered.
function PipelineProbe:draws_in_frame()
  local r = self:report()
  if r.samples == 0 then return nil end
  return r.emu.mode == 0 and r.anim.mode == 0 and r.logic.mode == 0
     and r.emu.constant and r.anim.constant and r.logic.constant
end

-- A one-line human verdict, so the panel and the log agree on wording.
function PipelineProbe:verdict()
  local r = self:report()
  if r.samples == 0 then return "no samples yet" end
  local ok = self:draws_in_frame()
  if ok then
    return "overlay draws IN-FRAME (a RAM value can be drawn on the frame it was read)"
  end
  local parts = {}
  if r.emu.mode ~= 0 or not r.emu.constant then
    parts[#parts + 1] = ("emu %s"):format(tostring(r.emu.mode))
  end
  if r.anim.mode ~= 0 or not r.anim.constant then
    parts[#parts + 1] = ("anim %s"):format(tostring(r.anim.mode))
  end
  if r.logic.mode ~= 0 or not r.logic.constant then
    parts[#parts + 1] = ("logic %s"):format(tostring(r.logic.mode))
  end
  return "overlay draws AHEAD of end-of-frame by " .. table.concat(parts, ", ")
      .. " -- subtract this from every sync figure"
end

return PipelineProbe
