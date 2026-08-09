--[[
  game-scale -- the RULE behind the shell's "Game size" zoom: given the box the
  margins left for the game and an integer scale the user picked, how big is the
  game image actually drawn, and did the request survive?

  WHAT IT MULTIPLIES, because this is the decision everything else follows from.
  "2x" means the game IMAGE at twice its NATIVE PIXEL GRID -- 384x224 for VSAV,
  read from the texture (`VidGetGameTexture`'s `nGameImageWidth/Height`), never
  a literal. It does NOT mean the OS window: the shell owns the window, and the
  window's own size is a different fact with a different writer (`Video > Window
  size`, nShellWindowPctX/Y in fbneo-rr's src/burner/win32/scrn.cpp). Conflating
  the two is exactly what scrn.cpp's ScrnSize() comment was written to end --
  "the integer-scale menu becomes a game-view zoom, handled in the shell".

  INTEGER ONLY, AND THE COST IS REAL BUT SMALLER THAN IT LOOKS. The draw
  installs a POINT sampler for crisp pixel art, so a non-integer scale gives
  unevenly sized pixels -- at 1.5x a 384-wide image alternates 1px and 2px
  source columns, which is a visible defect and not a purist objection. Two
  further reasons it is integer here:

    * The stored fact cannot express 1.5. `nWindowSize` is an int whose domain
      is {0,1,2,3,4,5,9} and it has two other readers that depend on that
      encoding -- menu.cpp maps `MENU_AUTOSIZE + nWindowSize` onto the native
      radio group, and scrn.cpp's non-shell branch uses it as `nMaxSize`. A
      fractional step needs either a parallel key or a re-encoding that breaks
      both, and a parallel key is exactly the thing the settings inventory says
      not to add.
    * Anything >5 already means MAXIMUM to menu.cpp (`nWindowSize <= 5` picks
      the numbered row, else the maximum row). This module reuses that reading
      rather than inventing a second one, so a hand-edited ini says the same
      thing to the shell that it says to the native menu.

  THE HONEST COUNTERWEIGHT: `auto` -- today's default and still the default --
  is ALREADY fractional and already has the uneven-pixel defect, because it
  fills whatever box it is given. So integer steps are strictly an improvement
  on the status quo, and the only thing the ladder costs is coarseness. That is
  what `maximum` pays back: the largest whole multiple that fits is the biggest
  crisp picture available at any window size, and it needs no arithmetic from
  the person choosing it.

  ASPECT RATIO IS NEVER DISTORTED HERE, and that is the whole of "keep the
  aspect ratio" as this module can honour it: an integer result scales both axes
  by the SAME integer, so w/h is exactly nativeW/nativeH. There is a second,
  separate aspect question -- vsavj's driver row declares `384, 224, 4, 3`, so
  the game's 12:7 pixel grid was DISPLAYED at 4:3 on an arcade monitor, and the
  fork already owns that control (`bVidCorrectAspect`, default 1, plus
  `BurnDrvGetAspect`) even though the ImGui shell path currently ignores it and
  fits on iw/ih. That is not settled here and no competing control is added for
  it, because 4:3 correction and pixel-exact integer scaling are MUTUALLY
  EXCLUSIVE: 4:3 of a 384x224 image is 384x288, a 1.2857x vertical stretch that
  no integer scale can express. Picking integer scaling is picking the pixel
  grid, deliberately.

  THE INVARIANT THAT MAKES THIS SAFE TO COMPOSE WITH THE MARGINS. The result is
  never larger than the allowance it was given. The margins decide the game rect
  first (fbneo-rr's MarginPanelsLayout), this only ever shrinks what they left,
  so "a margin cannot overlap the game" stays arithmetic rather than a promise.
  `never_exceeds_the_allowance` in the spec sweeps that.

  SAID, NOT SWALLOWED. A scale that does not fit is clamped to the largest one
  that does and REPORTS it (`clamped`), and if not even 1x fits the result falls
  back to filling the allowance rather than drawing nothing. A request that
  silently becomes a different picture is the failure this repo just spent an
  evening on with a margin that vanished when it could not fit.

  WHY THE RULE LIVES IN LUA. Same seam, and the same argument, as
  scripts/ui/provenance-row.lua and scripts/ui/margin-layout.lua: the shell
  draws this at render time in a window no test here can open, so the decision
  lives where it has a spec and the renderer mirrors it.
  fbneo-rr/src/intf/video/win32/vid_imguioverlay.cpp carries the mirror
  (`GameScaleCompute`) and a static-init self-test over the same cases, gated by
  `python3 tools/selftest_check.py --check` under the tag `GameScale`.
]]

local S = require 'scripts.i18n.strings'

local GameScale = {}

-- What `nWindowSize` means. The names are the shell menu's rows; the numbers
-- are the stored fact's existing domain, not a new encoding.
GameScale.AUTO    = 0   -- fill the allowance (fractional) - the default
GameScale.MAXIMUM = 9   -- the largest whole multiple that fits
GameScale.MAX_STEP = 5  -- 1x..5x are the numbered rows the native menu carries

-- Floating-point slack for the floor() below. An allowance of exactly 768.0 for
-- a 384-wide game must yield 2, and a float that arrives as 767.99998 must not
-- silently become 1x. Small enough that it cannot promote a genuinely short box.
local EPS = 1e-4

local function floorish(v)
  return math.floor(v + EPS)
end

--[[
  fit(requested, nativeW, nativeH, allowW, allowH) -> result

    requested  the stored nWindowSize: 0 = auto/fill, 1..5 = that many times
               native, anything >= 6 = maximum (menu.cpp's own reading).
               Negative or non-numeric is treated as auto.
    nativeW/H  the game texture's own pixel size (384x224 for VSAV).
    allowW/H   the box the margins left for the game -- already aspect-fit by
               MarginPanelsLayout, so this only ever shrinks it.

  result fields:

    w, h       the size to draw the game image at. Never exceeds the allowance.
    scale      the whole multiple actually drawn, or 0 when the result is the
               fractional fill. 0 is not "1x"; the two are different pictures.
    fill       true when w,h is the allowance rather than a whole multiple.
    clamped    true when the request could not be honoured as asked. Auto and
               maximum always get what they ask for, so they are never clamped
               unless not even 1x fits.
    max_fit    the largest whole multiple that fits in the allowance, 0 when
               none does. Exposed so a menu can say which rows are reachable
               BEFORE one is clicked, rather than only after.
]]
function GameScale.fit(requested, nativeW, nativeH, allowW, allowH)
  nativeW = tonumber(nativeW) or 0
  nativeH = tonumber(nativeH) or 0
  allowW  = tonumber(allowW) or 0
  allowH  = tonumber(allowH) or 0
  requested = tonumber(requested) or GameScale.AUTO
  if requested < 0 then requested = GameScale.AUTO end

  -- Degenerate: no texture yet, or no room. Fill and say nothing was clamped --
  -- there is no request that could have been honoured differently.
  if nativeW <= 0 or nativeH <= 0 or allowW <= 0 or allowH <= 0 then
    return { w = allowW, h = allowH, scale = 0, fill = true,
             clamped = false, max_fit = 0 }
  end

  -- The largest whole multiple that fits BOTH axes. The allowance is already
  -- aspect-fit so one axis is normally binding, but taking the min of the two
  -- is what makes this correct for an allowance of any shape.
  local max_fit = floorish(math.min(allowW / nativeW, allowH / nativeH))
  if max_fit < 0 then max_fit = 0 end

  local function filled(clamped)
    return { w = allowW, h = allowH, scale = 0, fill = true,
             clamped = clamped, max_fit = max_fit }
  end

  if requested == GameScale.AUTO then
    return filled(false)
  end

  -- >= 6 is MAXIMUM, matching menu.cpp's `nWindowSize <= 5` test exactly.
  local want = (requested > GameScale.MAX_STEP) and max_fit or requested
  local clamped = false
  if want > max_fit then
    want = max_fit
    clamped = true
  end

  -- Not even 1x fits. Drawing nothing, or drawing a 1x image wider than the box
  -- it is supposed to sit in, are both worse than falling back to the fill --
  -- and this is a clamp, so it is reported as one.
  if want < 1 then
    return filled(true)
  end

  return { w = nativeW * want, h = nativeH * want, scale = want,
           fill = false, clamped = clamped, max_fit = max_fit }
end

--[[
  label(result) -> string

  One formatter, so the menu read-out and the on-screen clamp notice cannot come
  to describe the same state differently -- the argument margin_panels.h makes
  for MarginPanelsSideStatus. Short enough to sit in the letterbox slack.
]]
function GameScale.label(result)
  if not result then return "" end
  if result.fill then
    return result.clamped and S.game_scale.FIT_TO_WINDOW_CLAMPED
                          or  S.game_scale.FIT_TO_WINDOW
  end
  -- Not localised: "2x" is a number and a unit, not a word, and
  -- game_scale_spec.lua asserts on this exact form.
  return string.format("%dx", result.scale)
end

return GameScale
