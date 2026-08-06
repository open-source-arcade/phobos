--[[
  The live half of the margin panels: read the settings, resolve them, hand the
  result to the shell. Every decision it makes lives in
  scripts/ui/margin-layout.lua, which is pure and specced; this file is the
  part that talks to `margin.*` and to globals, and is therefore the part a
  spec cannot check.

  WHAT THE SHELL DRAWS, AND WHO DECIDES IT
    - the input columns are drawn by C++ from the emulator's OWN per-frame
      input ring (input_history_data.cpp). Nothing here sends rows. That is
      deliberate: the data already exists natively, and 80 entries x 7 icons x
      2 players per frame is the exact load that once overflowed the Lua
      overlay's one-shot texture list into a use-after-free.
    - the top/bottom bands are drawn from what Lua publishes, because Lua is
      what computes them. The phase legend is the first tenant.

  WHY THIS IS NOT THE hires OVERLAY. Two reasons, and the second is the one
  that settled it: the overlay is clipped to the game view and offset to the
  game IMAGE, so it fundamentally paints on the play area; and its text is
  GDI-rasterised from a bundled PIXEL font (PixelMplus12 by default -- the
  other three bundled faces are pixel fonts too). The shell's ImGui context
  draws with M+ 1p Regular, a real proportional TTF. A margin panel gets that
  for free; an overlay one cannot get it at all.
]]

local MarginLayout = require('scripts.ui.margin-layout')

local Margin = {}

-- The legend's current rows, as PhaseStrip.legend_held_rows() returns them:
-- an ordered array of { key = string, col = colour }. Held here rather than
-- read out of phase-strip, so the strip pushes and this module never has to
-- know when the strip recomputes.
local legend_rows = {}

-- Colour name -> chip kind. The shell owns the palette (one place to change
-- it), so what crosses the seam is what a chip MEANS, not what colour it is.
-- Unrecognised keys are "info", which is the honest default for "a phase we
-- have not classified" -- unlike a kind STRING typo, which the binding raises
-- on, because that is a script bug rather than a new phase.
local KIND_FOR_KEY = {
  startup   = "warn",
  active    = "bad",
  recovery  = "info",
  free      = "good",
  committed = "warn",
  skipped   = "accent",
}

--[[
  set_legend(rows)

  Called by whoever owns the legend (today scripts/ui/phase-strip.lua) with the
  rows it would otherwise have drawn on the game. Pure bookkeeping: the actual
  publication happens in Margin.tick(), so the legend does not have to know
  which region it ended up in or how often the shell reads.

  Passing nil or {} is meaningful and different from never calling: it says
  "the legend is empty right now", which the band draws as an empty band rather
  than as "no publisher".
]]
function Margin.set_legend(rows)
  legend_rows = rows or {}
end

-- The legend rows as chips, in order. Pure, so the mapping is checkable.
function Margin.legend_chips(rows)
  local chips = {}
  for _, r in ipairs(rows or {}) do
    local key = r.key or tostring(r)
    chips[#chips + 1] = { text = key, kind = KIND_FOR_KEY[key] or "info" }
  end
  return chips
end

-- Which region, if any, the legend was placed in by the current config.
local function legend_region(cfg)
  for _, key in ipairs({ "top", "bottom", "left", "right" }) do
    if cfg.content[key] == "legend" then return key end
  end
  return nil
end

-- Panel name -> what the shell calls that content.
local CONTENT_FOR_PANEL = {
  inputs_p1 = "inputs_p1",
  inputs_p2 = "inputs_p2",
  legend    = "band",
}

--[[
  tick(options, [avail_w])

  Resolve and publish. Call once per logic tick from wherever the training
  stack drives its per-tick work.

  `avail_w` is only used to work out how tall an Auto legend band needs to be
  (chips wrap, so the height depends on the width). It comes from margin.layout()
  when the shell has drawn at least once; before that a sensible width is
  assumed, and being wrong for one frame costs a band one row too tall.

  Returns the resolved config, so a caller can log or assert on it.
]]
function Margin.tick(options)
  if type(margin) ~= "table" or type(margin.publishconfig) ~= "function" then
    return nil   -- not running under a build with the margin seam
  end

  -- How wide the legend band will actually be, measured from the shell rather
  -- than assumed -- the same discipline the readout panel uses
  -- (GetContentRegionAvail, not a width someone saw once).
  local band_w = 900
  local geom = margin.layout and margin.layout() or nil
  if geom and geom.avail and geom.avail.w and geom.avail.w > 0 then
    band_w = geom.avail.w
  end

  local chips = Margin.legend_chips(legend_rows)
  local band_wants = {}
  local need = MarginLayout.chips_height_for(band_w, chips)
  -- The title line the band draws above the chips.
  need = need + MarginLayout.METRICS.text_line_h_px + 8
  band_wants.top, band_wants.bottom = need, need

  local cfg = MarginLayout.resolve(options, band_wants)

  -- Hand the shell the RESOLVED layout, including any conflict as a message
  -- to draw rather than a difference to notice.
  local payload = { allow_shrink = cfg.allow_shrink }
  for _, key in ipairs({ "top", "bottom", "left", "right" }) do
    local err = nil
    for _, e in ipairs(cfg.errors) do
      if e.region == key then err = e.message end
    end
    payload[key] = {
      content = err and "error" or (CONTENT_FOR_PANEL[cfg.content[key]] or "none"),
      want_px = cfg.want[key] or 0,
      error   = err,
    }
  end
  margin.publishconfig(payload)

  local lr = legend_region(cfg)
  if lr and not cfg.conflicts[lr] then
    margin.publish{ region = lr, title = "phase", chips = chips }
  end

  return cfg
end

return Margin
