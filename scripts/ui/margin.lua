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

-- The legend's current rows, as PhaseStrip.legend_entries() returns them:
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

  -- THE VIEWER MODE IS READ, NEVER WRITTEN. The Input Viewer panel in the
  -- second window owns it; this reads it back purely so an Auto-thickness
  -- input column can be sized for the mode that is actually being drawn (the
  -- `motion` mode has no hold counts, so it needs ~28px less). Writing it from
  -- here as well would make one fact have two writers, which is the failure
  -- this project keeps paying for.
  --
  -- Before the shell has laid out once there is no mode to read and
  -- `viewer_mode()` resolves nil to `full` -- the widest of the three, so the
  -- first frame is a column slightly too WIDE rather than one too narrow.
  local viewer_mode = geom and geom.viewer_mode or nil

  -- NO TITLE LINE, and that is what pays for the permanent legend.
  --
  -- The band used to draw "phase" above the chips, costing a full line box
  -- plus padding (18 + 8 = 26px of band height). With a DERIVED legend of
  -- three or four chips that was affordable; with the permanent 16-chip key it
  -- is not, because on a window narrower than 1138px the chips wrap to two
  -- rows and 26px is exactly what the second row needs.
  --
  -- Dropping it is not a trade, it is a redundancy removed: a key that lists
  -- every phase by name does not need a heading telling you it is about
  -- phases. `[MEASURED 2026-08-06]` at the pinned 18px metrics the 16 chips
  -- need 1138px for one row; one row is 22px and two are 47px, and the band's
  -- own floor (MarginLayout.DEFAULT_BAND_PX) is 52 -- so BOTH cases sit inside
  -- the height the band already had. The band does not grow, which matters
  -- because the band's height comes out of the game's.
  local chips = Margin.legend_chips(legend_rows)
  local band_wants = {}
  local need = MarginLayout.chips_height_for(band_w, chips)
  band_wants.top, band_wants.bottom = need, need

  local cfg = MarginLayout.resolve(options, band_wants, viewer_mode)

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
    -- No title: see the band_wants note above. The C++ side draws a heading
    -- only when title[0] is non-empty, so "" is "no heading" rather than an
    -- empty line reserved for one.
    margin.publish{ region = lr, title = "", chips = chips }
  end

  return cfg
end

--[[
  attach()

  Drive tick() once per LOGIC TICK, which is not the same as once per drawn
  frame: at turbo one frame computes one to two ticks, and the legend rows the
  strip pushes are a per-tick fact. Rides the frameskip service for the same
  reason scripts/state/phase-feed.lua does -- the Lua hook table holds ONE
  function per address, so a second registerexec on MAIN_LOOP_POST_DISPATCH
  would replace the service everything else here depends on.

  `options_fn` is called each tick rather than an options table being captured,
  because globals.config.options is REPLACED (not mutated) when the settings
  are reloaded -- capturing it once would pin the margins to whatever was
  configured at startup and look exactly like the menu not working.

  Returns the unsubscribe function, or nil when there is nothing to attach to
  (a stock FBNeo build with no margin seam, which is the normal case). It is
  also kept here so `detach()` can be called without the caller having to hold
  it -- a bare global for one subscription is how this codebase acquired the
  bare globals it keeps unpicking.

  Attaching twice would publish twice per tick, so a second call replaces the
  first rather than stacking.
]]
local unsubscribe = nil

function Margin.attach(options_fn)
  if type(margin) ~= "table" or type(margin.publishconfig) ~= "function" then
    return nil
  end
  local frameskip = require 'scripts.core.frameskip-service'
  if not (frameskip and frameskip.get_current_frame_frameskip_data) then return nil end
  Margin.detach()
  unsubscribe = frameskip.get_current_frame_frameskip_data():subscribe(function()
    Margin.tick(options_fn and options_fn() or nil)
  end)
  return unsubscribe
end

--[[
  detach()

  Stop publishing. NOT the same as publishing a default: the shell treats a
  publication older than 8 ticks as stale and falls back to its OWN built-in
  layout, which is deliberately the same arrangement (P1 left, P2 right).

  So "put it back" is achieved by going quiet, and that is the honest version
  -- writing a default on the way out would be this module asserting a layout
  at the moment it stops being responsible for one. It is also why quitting the
  trainer cannot strand anyone in a margin they cannot reach a menu to change:
  the margins revert on their own a few ticks later.

  Safe to call when never attached.
]]
function Margin.detach()
  if unsubscribe then
    pcall(unsubscribe)
    unsubscribe = nil
    return true
  end
  return false
end

return Margin
