--[[
  On-screen readout for scripts/dev/sync-probe.lua -- how far behind the
  hitbox display is, in the game's clock and the emulator's, live.

  Kept separate from the probe so the measurement can be unit-tested
  without a screen, and so the layout can change without touching the
  maths.

  Reading it:

      SYNC  logic 142  anim 87  skipflag 0   <- live game clocks
      drawn logic-3  anim-3  emu-4  (dd 2)   <- lag of the boxes on screen
      logic lag: mode 3  range 2..3  n 600   <- distribution so far
        2: 33%  3: 67%
      by skipflag  0:3.0  255:2.0
      >> LAG VARIES WITH SKIP STATE - no single DRAW_DELAY fits

  `logic` is the lag that matters for training: how stale the drawn boxes
  are relative to the simulation the player is fighting. `emu` is how
  stale they are relative to the picture. The two differing is the
  frameskip effect made visible, not an error.
]]

local SyncHud = {}

local COL_OK    = "#8FE388"
local COL_WARN  = "#FFC857"
local COL_ALERT = "#FF6B6B"
local COL_DIM   = "#9AA0A6"
local BG        = "#000000B0"

-- Draw the readout. `x`,`y` default to a top-left corner that clears
-- VSAV's own life bars.
function SyncHud.draw(probe, live, stamp, note, x, y)
  x = x or 4
  y = y or 30
  local line_h = 8
  local function line(n) return y + n * line_h end

  gui.box(x - 2, y - 2, x + 190, y + 6 * line_h, BG, BG)

  if note then
    -- Say WHY there is no reading rather than showing a blank or a zero,
    -- which would be indistinguishable from "perfectly in sync".
    gui.text(x, line(0), "SYNC  no reading", COL_ALERT)
    gui.text(x, line(1), note, COL_DIM)
    return
  end

  gui.text(x, line(0), string.format("SYNC  logic %d  anim %d  skipflag %s",
    live.logic or -1, live.anim or -1, tostring(live.skip)), COL_DIM)

  local s = probe.last
  if not s then
    gui.text(x, line(1), "waiting for a sample...", COL_DIM)
    return
  end

  gui.text(x, line(1), string.format("drawn logic-%d  anim-%d  emu-%s  (dd %s)",
    s.logic_lag, s.anim_lag or -1,
    s.emu_lag and tostring(s.emu_lag) or "?", tostring(s.draw_delay)),
    s.logic_lag <= 1 and COL_OK or COL_WARN)

  local d = probe:distribution()
  gui.text(x, line(2), string.format("logic lag: mode %s  range %s..%s  n %d",
    tostring(d.mode), tostring(d.min), tostring(d.max), d.total),
    d.stable and COL_OK or COL_WARN)

  -- Distribution, most common first, capped to what fits on one line.
  local parts, shown = {}, 0
  for _, r in ipairs(d.rows) do
    if shown < 4 then
      parts[#parts + 1] = string.format("%d:%d%%", r.lag, math.floor(r.pct + 0.5))
      shown = shown + 1
    end
  end
  gui.text(x, line(3), "  " .. table.concat(parts, "  "), COL_DIM)

  local cyc, cparts = probe:cycle_table(), {}
  for _, r in ipairs(cyc) do
    cparts[#cparts + 1] = string.format("%s:%.1f", tostring(r.cycle), r.mean)
  end
  gui.text(x, line(4), "by skipflag  " .. table.concat(cparts, "  "), COL_DIM)

  -- The headline finding, if there is one.
  if probe:varies_by_cycle() then
    gui.text(x, line(5), ">> tick-lag varies with skip state (4 ticks per 3 frames)",
      COL_ALERT)
  elseif d.stable and d.total > 60 then
    gui.text(x, line(5), string.format(">> stable at %d logic frame(s) behind",
      d.mode), COL_OK)
  elseif d.skipped > 0 then
    gui.text(x, line(5), string.format("(%d sample(s) rejected as implausible)",
      d.skipped), COL_DIM)
  end
end

return SyncHud
