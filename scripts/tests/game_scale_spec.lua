--[[
  Spec for scripts/ui/game-scale.lua -- the rule behind the shell's "Game size"
  zoom (fbneo-rr src/intf/video/win32/vid_imguioverlay.cpp, menu Video > Game
  size).

  HOW TO RUN IT, and what a pass looks like:

      cd ~/dev/anita/phobos && lua scripts/tests/run.lua

  Pass is the whole suite green with these cases in it; a wrong result here is
  recognisable because every case below names the picture it expects in pixels
  ("2x of 384x224 is 768x448"), not merely that some number came back.

  WHY IT IS TESTED HERE AT ALL. The zoom is applied by C++ at render time in a
  window this suite cannot open, and no probe can read back the rect it drew --
  MarginGeometry publishes the ALLOWANCE, which is deliberately a different
  number once a zoom is in play. So a clamp bug or an off-by-one in the fit
  would be invisible to every automated check in either repo. Same argument
  margin_layout_spec.lua and provenance_row_spec.lua make: push the decision
  into a pure module, test it with literals, and leave the renderer with
  nothing but a rectangle.

  MADE TO FAIL, ON PURPOSE. Three cases here are gate 5 rather than coverage,
  and each one names the wrong implementation it exists to catch:

    * `auto_and_1x_are_different_pictures` -- an implementation that ignored
      the request and always returned the allowance passes every "it fits"
      assertion by saying nothing. This is the non-vacuity check.
    * `a_request_that_does_not_fit_is_clamped_and_says_so` -- an implementation
      that never clamped would hand back a 1152px image for a 940px box, which
      still "has the right aspect ratio" and still "is an integer multiple".
    * `never_exceeds_the_allowance` -- the sweep. This is the property the
      margins' safety rests on, so it is asserted over the whole config space
      rather than at one point.

  THE ALLOWANCES ARE NOT INVENTED. 940x1025 is the user's live window measured
  with xwininfo on 2026-08-08 (an i3 half-width tile), which is precisely the
  case where 3x does not fit -- so the clamp is the normal experience on this
  rig, not an edge case.
]]

local H = require("harness")
local GS = require("scripts.ui.game-scale")

local A = H.assert

-- VSAV's native pixel grid, as the driver row declares it (fbneo-rr
-- d_cps2.cpp: `&CpsRecalcPal, 0x1000, 384, 224, 4, 3`). The 4,3 is the
-- separate display-aspect fact this module deliberately does not consume --
-- see its header.
local NW, NH = 384, 224

local function fit(req, allowW, allowH)
  return GS.fit(req, NW, NH, allowW, allowH)
end

-- --- what each row means ----------------------------------------------------

H.test("auto fills the allowance exactly, which is today's behaviour", function()
  local r = fit(GS.AUTO, 940, 548)
  A.eq(r.w, 940, "auto width")
  A.eq(r.h, 548, "auto height")
  A.eq(r.scale, 0, "auto is not a whole multiple")
  A.ok(r.fill, "auto fills")
  A.ok(not r.clamped, "auto cannot be clamped - it asked for whatever fits")
end)

H.test("2x of 384x224 is 768x448, whatever room is left over", function()
  local r = fit(2, 1600, 900)
  A.eq(r.w, 768, "2x width")
  A.eq(r.h, 448, "2x height")
  A.eq(r.scale, 2, "scale")
  A.ok(not r.fill, "an integer result is not a fill")
  A.ok(not r.clamped, "2x fits in 1600x900")
end)

H.test("1x is the native grid untouched", function()
  local r = fit(1, 1600, 900)
  A.eq(r.w, 384, "1x width")
  A.eq(r.h, 224, "1x height")
  A.eq(r.scale, 1, "scale")
end)

H.test("maximum picks the largest whole multiple that fits", function()
  -- 1600/384 = 4.16, 900/224 = 4.01 -> 4 on both axes.
  local r = fit(GS.MAXIMUM, 1600, 900)
  A.eq(r.scale, 4, "maximum scale")
  A.eq(r.w, 384 * 4, "maximum width")
  A.eq(r.h, 224 * 4, "maximum height")
  A.ok(not r.clamped, "maximum asked for what fits, so nothing was refused")
  A.eq(r.max_fit, 4, "max_fit agrees with what was drawn")
end)

H.test("the binding axis is whichever runs out first", function()
  -- Wide but short: 3000/384 = 7.8 across, 500/224 = 2.2 down. Height binds.
  local r = fit(GS.MAXIMUM, 3000, 500)
  A.eq(r.scale, 2, "height must bind, not width")
  A.eq(r.h, 448, "height")
end)

-- --- the clamp --------------------------------------------------------------

H.test("a request that does not fit is clamped and says so", function()
  -- The user's live window, 2026-08-08: a 940px-wide tile. 3x wants 1152px.
  local r = fit(3, 940, 548)
  A.eq(r.scale, 2, "3x does not fit in 940px, so 2x is drawn")
  A.eq(r.w, 768, "clamped width")
  A.eq(r.h, 448, "clamped height")
  A.ok(r.clamped, "the clamp MUST be reported - a silent one is the whole bug")
  A.eq(r.max_fit, 2, "max_fit names what was reachable")
  A.ok(not r.fill, "a clamp to a whole multiple is still a whole multiple")
end)

H.test("when not even 1x fits, it falls back to filling and reports the clamp", function()
  local r = fit(2, 300, 180)   -- narrower and shorter than 384x224
  A.ok(r.fill, "must fall back to the fill rather than overflow the box")
  A.eq(r.w, 300, "fill width")
  A.eq(r.h, 180, "fill height")
  A.eq(r.scale, 0, "no whole multiple was drawn")
  A.ok(r.clamped, "the request was still refused, so it is still reported")
  A.eq(r.max_fit, 0, "nothing fits")
end)

H.test("a fill forced by a tiny box is distinguishable from a chosen fill", function()
  -- Both return fill=true and scale=0. `clamped` is the ONLY thing separating
  -- "the user asked to fit the window" from "the user asked for 2x and could
  -- not have it", and those are opposite facts about the same picture.
  local chosen = fit(GS.AUTO, 300, 180)
  local forced = fit(2, 300, 180)
  A.ok(chosen.fill and forced.fill, "both fill")
  A.eq(chosen.scale, forced.scale, "both report no whole multiple")
  A.ok(not chosen.clamped, "a chosen fill is not a clamp")
  A.ok(forced.clamped, "a forced fill is a clamp")
end)

-- --- gate 5: the check that would pass while saying nothing ------------------

H.test("auto and 1x are different pictures", function()
  -- NON-VACUITY. An implementation that ignored `requested` and always handed
  -- back the allowance would satisfy every "it fits" and every "aspect is
  -- preserved" assertion in this file. This is the one it cannot survive.
  local auto = fit(GS.AUTO, 1600, 900)
  local one  = fit(1, 1600, 900)
  A.ok(auto.w ~= one.w or auto.h ~= one.h,
    string.format("auto and 1x produced the same rect (%gx%g) - the request is being ignored",
      auto.w, auto.h))
  A.eq(one.w, 384, "1x must be the native grid, not the box")
  A.eq(auto.w, 1600, "auto must be the box, not the native grid")
end)

-- --- the invariant the margins rest on --------------------------------------

H.test("never exceeds the allowance", function()
  -- THE PROPERTY, SWEPT. fbneo-rr's MarginPanelsLayout reserves the margins and
  -- hands back what is left; this rule only ever shrinks that. So "a margin
  -- cannot overlap the game" stays arithmetic. If this ever fails, a margin is
  -- being drawn under the game somewhere.
  local reqs = { 0, 1, 2, 3, 4, 5, 9 }
  local boxes = {
    { 940, 548 }, { 1600, 900 }, { 300, 180 }, { 384, 224 }, { 768, 448 },
    { 3000, 500 }, { 100, 2000 }, { 1, 1 }, { 1920, 1080 },
  }
  local checked = 0
  for _, req in ipairs(reqs) do
    for _, b in ipairs(boxes) do
      local r = fit(req, b[1], b[2])
      A.ok(r.w <= b[1] + 1e-6 and r.h <= b[2] + 1e-6,
        string.format("req %d in %gx%g drew %gx%g - larger than the allowance",
          req, b[1], b[2], r.w, r.h))
      A.ok(r.w >= 0 and r.h >= 0,
        string.format("req %d in %gx%g drew a negative rect", req, b[1], b[2]))
      checked = checked + 1
    end
  end
  -- The sweep must actually have swept. A loop over an empty table asserts
  -- nothing and passes, which is the shape this repo keeps paying for.
  A.eq(checked, #reqs * #boxes, "the sweep did not cover the grid it claims to")
  A.ok(checked >= 60, "the sweep is too small to be evidence: " .. checked)
end)

H.test("an integer result never distorts the aspect ratio", function()
  -- "Keep the aspect ratio", as this module can honour it: both axes take the
  -- SAME whole multiple, so w/h is exactly nativeW/nativeH. Asserted as an
  -- exact integer identity rather than a float ratio, so it cannot pass on
  -- rounding.
  for _, req in ipairs({ 1, 2, 3, 4, 5, 9 }) do
    local r = fit(req, 1920, 1080)
    if not r.fill then
      A.eq(r.w * NH, r.h * NW,
        string.format("req %d drew %gx%g, which is not %d:%d", req, r.w, r.h, NW, NH))
      A.eq(r.w, NW * r.scale, "width must be the scale times native")
      A.eq(r.h, NH * r.scale, "height must be the scale times native")
    end
  end
end)

-- --- the stored fact's edges ------------------------------------------------

H.test("an allowance of exactly Nx yields N, not N-1", function()
  -- The float floor. 768.0 for a 384-wide game is exactly 2x and must not be
  -- read as 1x because the division landed at 1.9999998.
  local r = fit(GS.MAXIMUM, 768, 448)
  A.eq(r.scale, 2, "exactly 2x must be 2x")
  A.eq(r.w, 768, "and it must fill the box it exactly fits")
  A.eq(r.h, 448, "height")
end)

H.test("a hand-edited ini above 5 means maximum, exactly as menu.cpp reads it", function()
  -- ONE FACT, ONE READING. menu.cpp picks the numbered radio row when
  -- `nWindowSize <= 5` and the maximum row otherwise, so 7 already means
  -- "maximum" to the native menu. Inventing a second reading here is how the
  -- same stored byte comes to mean two things.
  local seven = fit(7, 1600, 900)
  local max   = fit(GS.MAXIMUM, 1600, 900)
  A.eq(seven.scale, max.scale, "7 must read as maximum")
  A.eq(seven.w, max.w, "and draw the same picture")
end)

H.test("a nonsense request degrades to auto rather than to nothing", function()
  local neg = fit(-3, 940, 548)
  A.ok(neg.fill, "a negative stored value fills")
  A.eq(neg.w, 940, "and fills the whole allowance")
  local nan = GS.fit("not a number", NW, NH, 940, 548)
  A.ok(nan.fill, "a non-numeric stored value fills")
end)

H.test("no texture yet is not a clamp", function()
  -- Before the first frame the texture is 0x0. Reporting that as a refused
  -- request would put a clamp notice on screen for a state nobody asked about.
  local r = GS.fit(3, 0, 0, 940, 548)
  A.ok(r.fill, "fills")
  A.ok(not r.clamped, "an absent texture is not a refused request")
  A.eq(r.max_fit, 0, "nothing fits into an unknown grid")
end)

-- --- the shared formatter ---------------------------------------------------

H.test("the label distinguishes every state it can be shown in", function()
  -- ONE FORMATTER, TWO SURFACES (the menu read-out and the on-screen clamp
  -- notice). If two states share a string, one of the surfaces is lying.
  local seen = {}
  local states = {
    fit(GS.AUTO, 940, 548),   -- chosen fill
    fit(2, 300, 180),         -- forced fill
    fit(2, 1600, 900),        -- 2x
    fit(3, 1600, 900),        -- 3x
  }
  for _, s in ipairs(states) do
    local L = GS.label(s)
    A.ok(L ~= nil and L ~= "", "every state must produce a label")
    A.ok(not seen[L], "two different states share the label " .. tostring(L))
    seen[L] = true
  end
  A.eq(GS.label(fit(2, 1600, 900)), "2x", "an integer scale reads as Nx")
end)
