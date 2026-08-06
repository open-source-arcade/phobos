--[[
  IS THE HUD SPRITES, OR IS IT ON A SCROLL LAYER? Answered by counting pixels,
  not by taking a photograph.

  THE PHOTOGRAPH ROUTE IS BLOCKED AND THIS IS WHY THIS FILE EXISTS. The ImGui
  panels are folded into the MAIN window and composited over the game view, so
  every capture path returns a frame with panels in it -- gui.savescreenshot
  (which uses VidDX9CaptureComposited, the composited BACKBUFFER),
  `lemalta screenshot --which game`, and `import` on either display. Two probes
  (investigate_hud_layer, hold_sprites_off) passed all their checks while
  producing unusable images. Details in their headers.

  gui.gdscreenshot reads XBuf -- the GAME FRAME BUFFER, with no UI in it at all
  -- and hands it back as a gd v1 truecolor string. So the game picture IS
  reachable from Lua; it just is not reachable as a file. Comparing pixels is
  strictly better than looking at one anyway: it is a measurement with a
  pass/fail rather than a judgement call about a screenshot.

  XBuf DANGLES OUTSIDE THE GUI CALLBACK. Both FBA_LuaGui call sites hand Lua a
  pointer into a surface that is UnlockRect()ed a few lines later
  (fbneo-rr/TODO.md, capture thread). So every grab here happens INSIDE
  gui.register, and never from the main body.

  THE METHOD. Grab the frame with sprites ON, then with sprites OFF via
  emu.setlayers{sprites = false}, and count how many pixels changed in two
  bands:

    the FIGHTER band -- the middle of the screen, where the characters are.
    the HUD band     -- the top rows, where the life bars and timer live.

  Sprites off must gut the fighter band; that is the control, and without it a
  quiet run would mean "the toggle did nothing" rather than "the HUD is not
  sprites". Then:

    HUD band changes a lot  -> the HUD IS SPRITES, confirming the decode's
                               inference. Hiding it alone needs nSpriteEnable,
                               whose 8 bits are per sprite-priority band.
    HUD band barely changes -> the HUD is on a SCROLL layer and CAN be hidden
                               with scripts/state/video/layers.lua. The decode
                               is wrong and video-layers-decoded.md section 8.1
                               changes.

  RUN IT (the whole line; --alongside is not optional):

    lemalta test vsavj --alongside \
      --lua scripts/probes/video/verify_hud_is_sprites.lua \
      --log hud_is_sprites.log --marker HUD_SPRITES_DONE --timeout 240

  Log lands beside this script.

  PASS is SUMMARY: 6 passed, 0 failed. The VERDICT is a log line reading
  `VERDICT: the HUD IS sprites` or `VERDICT: the HUD is NOT sprites`, and the
  checks are the things that would make that verdict meaningless:

    1  this build exposes emu.setlayers -- without it nothing is toggled
    2  two frames were actually grabbed, same dimensions
    3  NON-VACUITY: the fighter band changed by more than 5% of its pixels.
       A quiet fighter band means the sprite toggle did not reach the
       renderer, and then the HUD band says nothing at all.
    4  the sprite mask really cleared (0xFF -> 0xFE)
    5  the two bands are disjoint and non-empty
    6  the mask was restored

  FAIL LOOKS LIKE: a fighter band that did not change (check 3) -- the toggle
  did not take, and no verdict is printed; or two frames of different size,
  which means the grab raced a resolution change.

  MEASURED 2026-08-06, first run, clean rig: SUMMARY: 6 passed, 0 failed.

    fighter band: 7093 of 17472 sampled pixels changed (40.6%)
    HUD band:     4920 of  8640 sampled pixels changed (56.9%)
    VERDICT: the HUD IS sprites

  The control is what makes it usable: the fighter band changed 40.6%, so the
  toggle genuinely reached the renderer, and the HUD then changed MORE than the
  fighters did. Not a marginal call -- the threshold is 5% and the two possible
  outcomes are an order of magnitude apart.

  So docs/video-layers-decoded.md 8.1 is CLOSED and the decode's inference was
  right: the HUD is drawn as objects, it cannot be hidden with the scroll-layer
  shadow, and nSpriteEnable's 8 per-priority-band bits are the only route to
  hiding it without also hiding the fighters.
]]

local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "is the HUD sprites, counted rather than photographed",
  log = "hud_is_sprites.log", marker = "HUD_SPRITES_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local have = type(emu.setlayers) == "function" and type(emu.layers) == "function"
              and type(gui.gdscreenshot) == "function"
Dev.check(run, have,
  "this build exposes emu.setlayers / emu.layers / gui.gdscreenshot")
if not have then Dev.finish(run); return end

-- gd v1 truecolor: 2 bytes magic, 2 width, 2 height, 1 truecolor flag,
-- 4 bytes transparent colour, then width*height*4 (alpha, r, g, b).
local HEADER = 11
local function parse(gd)
  if type(gd) ~= "string" or #gd < HEADER then return nil end
  local b = { gd:byte(1, HEADER) }
  return b[3] * 256 + b[4], b[5] * 256 + b[6]
end

-- Pixel index -> byte offset of the RGB triple, skipping the alpha byte.
local function rgb_at(gd, w, x, y)
  local off = HEADER + ((y * w) + x) * 4 + 1  -- +1 for the alpha byte
  local r, g, bl = gd:byte(off + 1, off + 3)
  return r, g, bl
end

-- Count pixels that differ between two frames inside a row band. Sampling
-- every 2nd pixel keeps this well inside a frame's budget while still
-- covering thousands of points per band.
local function differing(a, bgd, w, y0, y1)
  local diff, total = 0, 0
  for y = y0, y1 do
    for x = 0, w - 1, 2 do
      local r1, g1, b1 = rgb_at(a, w, x, y)
      local r2, g2, b2 = rgb_at(bgd, w, x, y)
      total = total + 1
      if r1 ~= r2 or g1 ~= g2 or b1 ~= b2 then diff = diff + 1 end
    end
  end
  return diff, total
end

-- The grab has to happen inside gui.register, because XBuf is only valid
-- there. This drives one grab per call and stores it.
local grabbed = nil
gui.register(function() if grabbed == false then grabbed = gui.gdscreenshot() end end)

local function grab()
  grabbed = false
  for _ = 1, 30 do
    Dev.hold(run)
    emu.frameadvance()
    if type(grabbed) == "string" then return grabbed end
  end
  return nil
end

local function settle(n) for _ = 1, (n or 10) do Dev.hold(run); emu.frameadvance() end end

settle(12)
local before_mask = emu.layers()
local on = grab()

emu.setlayers{ sprites = false }
settle(8)
local after_mask = emu.layers()
local off = grab()

emu.setlayers{ mask = before_mask.mask }
settle(4)
local restored = emu.layers()

local w1, h1 = parse(on)
local w2, h2 = parse(off)
log(("# frame with sprites ON:  %s x %s"):format(tostring(w1), tostring(h1)))
log(("# frame with sprites OFF: %s x %s"):format(tostring(w2), tostring(h2)))
log(("# mask 0x%02X -> 0x%02X -> 0x%02X")
    :format(before_mask.mask, after_mask.mask, restored.mask))

Dev.check(run, w1 and w2 and w1 == w2 and h1 == h2 and w1 > 0 and h1 > 0,
  ("two frames grabbed at the same size (%sx%s vs %sx%s)")
  :format(tostring(w1), tostring(h1), tostring(w2), tostring(h2)))
Dev.check(run, after_mask.sprites == false and after_mask.mask ~= before_mask.mask,
  ("the sprite bit cleared (0x%02X -> 0x%02X)")
  :format(before_mask.mask, after_mask.mask))

if not (w1 and w2 and w1 == w2 and h1 == h2) then
  Dev.finish(run); return
end

-- The HUD occupies the top of the screen (life bars, names, timer); the
-- fighters occupy the middle. Both expressed as fractions so this does not
-- hardcode a resolution.
local hud_y0, hud_y1 = 0, math.floor(h1 * 0.20)
local fig_y0, fig_y1 = math.floor(h1 * 0.45), math.floor(h1 * 0.85)

Dev.check(run, hud_y1 < fig_y0 and hud_y1 > hud_y0 and fig_y1 > fig_y0,
  ("the bands are disjoint and non-empty: HUD rows %d..%d, fighters %d..%d "
   .. "of %d"):format(hud_y0, hud_y1, fig_y0, fig_y1, h1))

local fig_d, fig_t = differing(on, off, w1, fig_y0, fig_y1)
local hud_d, hud_t = differing(on, off, w1, hud_y0, hud_y1)
local fig_pct = 100.0 * fig_d / math.max(1, fig_t)
local hud_pct = 100.0 * hud_d / math.max(1, hud_t)

log(("# fighter band: %d of %d sampled pixels changed (%.1f%%)")
    :format(fig_d, fig_t, fig_pct))
log(("# HUD band:     %d of %d sampled pixels changed (%.1f%%)")
    :format(hud_d, hud_t, hud_pct))

-- NON-VACUITY, and it is the whole experiment. If turning sprites off did not
-- visibly change the fighters, the toggle never reached the renderer and the
-- HUD band's number means nothing.
local fighters_vanished = fig_pct > 5.0
Dev.check(run, fighters_vanished,
  ("NON-VACUITY: the fighter band changed by %.1f%% (need > 5%%) -- a quiet "
   .. "fighter band means the sprite toggle did not reach the renderer, and "
   .. "then the HUD number below says nothing"):format(fig_pct))

Dev.check(run, restored.mask == before_mask.mask,
  ("the mask was restored (0x%02X)"):format(restored.mask))

if fighters_vanished then
  -- A HUD made of sprites disappears with them. A HUD on a scroll layer does
  -- not. The threshold is deliberately generous either way: the two outcomes
  -- differ by an order of magnitude, not by a few percent.
  if hud_pct > 5.0 then
    log(("VERDICT: the HUD IS sprites -- it changed %.1f%% when sprites were "
         .. "switched off, alongside the fighters at %.1f%%")
        :format(hud_pct, fig_pct))
    log("  => it cannot be hidden with the scroll-layer shadow. nSpriteEnable's")
    log("     8 per-priority-band bits are the route to hiding it alone.")
  else
    log(("VERDICT: the HUD is NOT sprites -- it changed only %.1f%% while the "
         .. "fighters changed %.1f%%"):format(hud_pct, fig_pct))
    log("  => it is on a scroll layer and CAN be hidden from Lua today, with")
    log("     scripts/state/video/layers.lua. video-layers-decoded.md 8.1 changes.")
  end
end

Dev.finish(run)
