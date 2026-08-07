--[[
  WHICH SPRITE PRIORITY BAND IS THE HUD ON?

  verify_hud_is_sprites established [MEASURED 2026-08-06] that the HUD IS
  sprites: with sprites off the HUD band changed 56.9% against a 40.6%
  fighter-band control. So `emu.setlayers{sprites = false}` hides the HUD AND
  the fighters together, which is not a HUD toggle.

  nSpriteEnable is the way in. On CPS2 its 8 bits filter by the object's 3-bit
  hardware PRIORITY BAND (cps_obj.cpp: `if ((nSpriteEnable & (1 << v)) == 0)
  continue;`), and emu.setlayers exposes it as `sprite_mask`. If the HUD sits in
  bands the fighters do not, then a HUD-only toggle is simply a mask value --
  and so is a fighters-only toggle.

  So this clears ONE BIT AT A TIME and reports, per band, how much the HUD
  region and the fighter region each changed against the all-on baseline.

  SAME METHOD AS verify_hud_is_sprites, and for the same reason: every
  file-producing capture path composites the ImGui panels over the game, which
  cost two probes a night. gui.gdscreenshot reads XBuf -- the game frame with no
  UI in it -- and counting pixels gives numbers rather than a judgement call
  about an image. XBuf dangles outside the gui callback, so every grab happens
  inside gui.register.

  RUN IT (the whole line; --alongside is not optional):

    lemalta test vsavj --alongside \
      --lua scripts/probes/video/investigate_sprite_bands.lua \
      --log sprite_bands.log --marker SPRITE_BANDS_DONE --timeout 300

  Log lands beside this script.

  PASS is SUMMARY: 6 passed, 0 failed, which means only that the SWEEP WAS
  VALID -- eight bands were each actually cleared, the frames were comparable,
  the mask was restored, the confirmation was decisive, and the table did not
  over-claim. THE ANSWER is the per-band table in the log and the BANDS: line
  that names which bands moved the HUD.

  This is an `investigate_` probe: it answers a question rather than asserting a
  known result. What it finds becomes a constant in the HUD toggle, and THAT
  gets a verify_ probe.

  FAIL LOOKS LIKE: a band whose mask did not change (the write did not land, so
  its row is meaningless); frames of differing size, meaning a grab raced a
  resolution change; or a mask left un-restored, which would leave the operator
  with sprites missing.

  MEASURED 2026-08-06, REPRODUCED 2026-08-07: ALL VSAV OBJECTS APPEAR TO BE IN
  PRIORITY BAND 7, so nSpriteEnable cannot separate the HUD from the fighters
  and a HUD-ONLY TOGGLE IS NOT POSSIBLE this way.

  The decisive line is the confirmation, not the per-band table:

    CONFIRM 0x7F vs 0x00 (band 7 cleared vs ALL sprites off):
      fighter region differs by 0.0%
      HUD region differs by 0.0%

  Clearing band 7 alone produces a frame IDENTICAL to clearing every sprite.
  Bands 0-6 move nothing above the drift floor because nothing uses them; band 7
  looks like "the HUD band" only because it is the entire sprite plane.

  THE VERDICT LINE USED TO CONTRADICT THE CONFIRMATION TWO LINES ABOVE IT, and
  that is fixed here rather than left as a caveat in prose. Measured 2026-08-07,
  the run that produced the table above ALSO printed:

    VERDICT: a HUD-ONLY toggle IS possible -- band(s) 7 carry the HUD and not
    the fighters. sprite_mask 0x7F hides the HUD alone.

  which is false, and it is the line a reader copies. The cause is a threshold,
  not the data: a band must beat 3x the animation drift floor to "count", the
  fighter drift floor measured 21.2% so the bar was 63.7%, and band 7's real
  fighter reading was 32.7% -- ABOVE THE NOISE AND BELOW THE BAR. The classifier
  read that as "the fighters did not move", which is not what a reading between
  the two means. A reading in that gap is INCONCLUSIVE, and it is now labelled
  and excluded from the HUD-only set, so the verdict falls through to the same
  answer the confirmation gives. A new check asserts the two cannot disagree
  again, and it FAILS on the pre-fix classifier.

  TWO THINGS THIS RUN TAUGHT ABOUT MEASURING IT, both of which invalidated an
  earlier answer:

  1. THE NULL CONTROL IS MANDATORY. The game animates between grabs. The first
     sweep compared every band against ONE baseline taken at the start, so the
     whole sweep's animation accumulated into every row and all eight bands read
     15-19% in both regions. Drift measured 15.8% / 21.2% -- larger than most
     real effects. Without the control that noise reads as a finding.
  2. THE FIGHTER BAND MUST EXCLUDE THE LOWER HUD. VSAV's meter bars sit around
     70-80% of frame height, inside a naive "middle of the screen" band, so a
     HUD change leaks into the fighter number and looks like fighters moving.

  [OPEN] whether band 7 is genuinely the hardware priority for every object or
  whether sprite_mask's bit 7 is acting as a master enable in this build. The
  two are indistinguishable from Lua and the frames are identical either way;
  separating them means reading the objects' priority nibble in cps_obj.cpp.
]]

local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "which sprite priority band carries the HUD",
  log = "sprite_bands.log", marker = "SPRITE_BANDS_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local have = type(emu.setlayers) == "function" and type(emu.layers) == "function"
             and type(gui.gdscreenshot) == "function"
Dev.check(run, have, "this build exposes emu.setlayers / emu.layers / gui.gdscreenshot")
if not have then Dev.finish(run); return end

local HEADER = 11
local function parse(gd)
  if type(gd) ~= "string" or #gd < HEADER then return nil end
  local b = { gd:byte(1, HEADER) }
  return b[3] * 256 + b[4], b[5] * 256 + b[6]
end
local function rgb_at(gd, w, x, y)
  local off = HEADER + ((y * w) + x) * 4 + 1
  return gd:byte(off + 1, off + 3)
end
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
  return 100.0 * diff / math.max(1, total)
end

local grabbed = nil
gui.register(function() if grabbed == false then grabbed = gui.gdscreenshot() end end)
local function grab()
  grabbed = false
  for _ = 1, 30 do
    Dev.hold(run); emu.frameadvance()
    if type(grabbed) == "string" then return grabbed end
  end
  return nil
end
local function settle(n) for _ = 1, (n or 8) do Dev.hold(run); emu.frameadvance() end end

settle(12)
local base = emu.layers()
log(("# baseline mask 0x%02X  sprite_mask 0x%02X")
    :format(base.mask, base.sprite_mask or 0xFF))
local on = grab()
local w, h = parse(on)
Dev.check(run, w and h and w > 0 and h > 0,
  ("the baseline frame was grabbed (%sx%s)"):format(tostring(w), tostring(h)))
if not (w and h) then Dev.finish(run); return end

-- THE FIGHTER BAND MUST EXCLUDE THE LOWER HUD. VSAV's meter bars sit near the
-- BOTTOM of the screen, around 70-80% of frame height -- inside a naive
-- "middle of the screen" fighter band. The first controlled run read 29.9% in
-- the fighter band when band 7 was cleared, which would say band 7 carries
-- fighters too; it is far more likely to be those meter bars. So the fighter
-- band stops at 70% and the HUD is measured in BOTH of its regions, top and
-- bottom, which is also more honest about what "the HUD" is.
local hud_y0, hud_y1   = 0, math.floor(h * 0.20)                    -- life bars, names, timer
local hud2_y0, hud2_y1 = math.floor(h * 0.86), math.floor(h * 0.99) -- meter bars
local fig_y0, fig_y1   = math.floor(h * 0.45), math.floor(h * 0.70) -- fighters only
log(("# HUD rows %d..%d and %d..%d | fighter rows %d..%d | frame %dx%d")
    :format(hud_y0, hud_y1, hud2_y0, hud2_y1, fig_y0, fig_y1, w, h))
-- THE NULL CONTROL, and the first sweep was WRONG without it. The game keeps
-- animating between grabs, so two frames differ even with nothing changed. The
-- first version compared every band against ONE baseline taken at the start,
-- accumulating the whole sweep's worth of animation into every row -- every
-- band read 15-19% in both regions, which was drift, not filtering.
--
-- So: measure the drift floor first, from two frames taken the same distance
-- apart as a real pair, and require a band to beat it by a margin.
local drift_a = grab()
settle(6)
local drift_b = grab()
local drift_hud = math.max(differing(drift_a, drift_b, w, hud_y0, hud_y1),
                           differing(drift_a, drift_b, w, hud2_y0, hud2_y1))
local drift_fig = differing(drift_a, drift_b, w, fig_y0, fig_y1)
local THRESH_HUD = math.max(5.0, drift_hud * 3.0)
local THRESH_FIG = math.max(5.0, drift_fig * 3.0)
log(("# NULL CONTROL (nothing changed): HUD %.1f%%  fighters %.1f%% -- this is "
     .. "animation drift"):format(drift_hud, drift_fig))
log(("# a band must beat 3x that to count: HUD > %.1f%%, fighters > %.1f%%")
    :format(THRESH_HUD, THRESH_FIG))
log("#")
log("# band  sprite_mask   HUD%    FIGHTER%   reads as")

local cleared, sized_ok = 0, 0
local hud_bands, fig_bands = {}, {}
-- Bands whose FIGHTER reading landed in the gap between the drift floor and
-- the 3x threshold. That is "above the noise, below proof", and reading it as
-- "the fighters did not move" is what made this probe print a false verdict on
-- 2026-08-07. Such a band cannot be called HUD-only by the table alone.
local fig_unclear = {}

for bit = 0, 7 do
  local want = 0xFF - (2 ^ bit)
  -- PAIRED GRABS. The "before" frame is taken immediately before this band's
  -- "after", so only a couple of frames of animation separate them instead of
  -- the whole sweep.
  local before = grab()
  emu.setlayers{ sprite_mask = want }
  settle(6)
  local now = emu.layers()
  local landed = (now.sprite_mask == want)
  if landed then cleared = cleared + 1 end

  local off = grab()
  local w2, h2 = parse(off)
  local same_size = (w2 == w and h2 == h)
  if same_size then sized_ok = sized_ok + 1 end

  if landed and same_size then
    local hud = math.max(differing(before, off, w, hud_y0, hud_y1),
                         differing(before, off, w, hud2_y0, hud2_y1))
    local fig = differing(before, off, w, fig_y0, fig_y1)
    -- A band "carries" a region if clearing it changes that region by more
    -- than three times the measured animation drift.
    if hud > THRESH_HUD then hud_bands[#hud_bands + 1] = bit end
    if fig > THRESH_FIG then fig_bands[#fig_bands + 1] = bit end
    local fig_gap = (fig > drift_fig) and (fig <= THRESH_FIG)
    if fig_gap then fig_unclear[#fig_unclear + 1] = bit end
    local reads = "-"
    if hud > THRESH_HUD and fig > THRESH_FIG then reads = "BOTH"
    elseif hud > THRESH_HUD and fig_gap then reads = "HUD + fighters UNCLEAR"
    elseif hud > THRESH_HUD then reads = "HUD ONLY"
    elseif fig > THRESH_FIG then reads = "fighters only"
    elseif fig_gap then reads = "fighters UNCLEAR" end
    log(("#   %d    0x%02X        %5.1f   %5.1f      %s")
        :format(bit, want, hud, fig, reads))
  else
    log(("#   %d    0x%02X        (skipped: landed=%s size=%s)")
        :format(bit, want, tostring(landed), tostring(same_size)))
  end

  emu.setlayers{ sprite_mask = base.sprite_mask or 0xFF }
  settle(4)
end

emu.setlayers{ sprite_mask = base.sprite_mask or 0xFF, mask = base.mask }
settle(6)
local restored = emu.layers()

-- DECISIVE CONFIRMATION: do the fighters SURVIVE band 7 being cleared?
-- The per-band table can only say "this region changed more than drift", and
-- for the fighter region band 7 lands between the drift floor and the
-- threshold -- above noise, below proof. So ask the question directly: hold
-- sprite_mask at 0x7F and compare against ALL sprites off. If the fighters are
-- still drawn at 0x7F the two frames differ hugely in the fighter region; if
-- band 7 had already taken them, they barely differ.
emu.setlayers{ sprite_mask = 0x7F }
settle(8)
local only7 = grab()
emu.setlayers{ sprite_mask = 0x00 }
settle(8)
local none = grab()
emu.setlayers{ sprite_mask = base.sprite_mask or 0xFF }
settle(6)

local surv_fig = differing(only7, none, w, fig_y0, fig_y1)
local surv_hud = math.max(differing(only7, none, w, hud_y0, hud_y1),
                          differing(only7, none, w, hud2_y0, hud2_y1))
log("#")
log(("# CONFIRM 0x7F vs 0x00 (band 7 cleared vs ALL sprites off):"))
log(("#   fighter region differs by %.1f%% -- large means the fighters were "
     .. "STILL THERE at 0x7F"):format(surv_fig))
log(("#   HUD region differs by %.1f%% -- small means band 7 had already taken "
     .. "the HUD"):format(surv_hud))
local fighters_survive = surv_fig > (drift_fig * 2.0)
local hud_already_gone = surv_hud < (drift_hud * 2.0)
log(("#   => fighters survive band 7: %s | HUD already gone at band 7: %s")
    :format(tostring(fighters_survive), tostring(hud_already_gone)))

local function list(t) return #t > 0 and table.concat(t, ",") or "none" end
log("#")
log(("BANDS: HUD moves on band(s) %s | fighters move on band(s) %s")
    :format(list(hud_bands), list(fig_bands)))

-- The finding this probe exists to produce, stated so it cannot be misread.
--
-- THREE WAYS A BAND FAILS TO BE HUD-ONLY, and only the first was checked
-- before 2026-08-07:
--   1. its fighter reading beat the threshold  -> the fighters moved
--   2. its fighter reading landed in the GAP   -> we do not know
--   3. the direct 0x7F-vs-0x00 confirmation says the fighters did not
--      survive it -> the band took them, whatever the table read
-- 2 and 3 are why the verdict used to contradict the confirmation printed two
-- lines above it. A verdict that outranks a direct measurement is worse than
-- no verdict.
local hud_only = {}
for _, b in ipairs(hud_bands) do
  local disqualified = false
  for _, f in ipairs(fig_bands) do if f == b then disqualified = true end end
  for _, u in ipairs(fig_unclear) do if u == b then disqualified = true end end
  -- The confirmation is run for band 7 only, so it can only speak about 7.
  if b == 7 and not fighters_survive then disqualified = true end
  if not disqualified then hud_only[#hud_only + 1] = b end
end
if #fig_unclear > 0 then
  log(("# NOTE band(s) %s read between the fighter drift floor (%.1f%%) and the "
       .. "%.1f%% bar -- above the noise, below proof. Not counted either way.")
      :format(list(fig_unclear), drift_fig, THRESH_FIG))
end
if #hud_only > 0 then
  local m = 0xFF
  for _, b in ipairs(hud_only) do m = m - (2 ^ b) end
  log(("VERDICT: a HUD-ONLY toggle IS possible -- band(s) %s carry the HUD and "
       .. "not the fighters. sprite_mask 0x%02X hides the HUD alone.")
      :format(list(hud_only), m))
else
  log("VERDICT: NO band carries the HUD without also carrying fighters, so a "
      .. "HUD-only toggle is NOT expressible as a sprite_mask value. The HUD "
      .. "would have to be hidden some other way, or not at all.")
end

-- THE CONFIRMATION MUST BE DECISIVE, or the verdict rests on noise. surv_fig
-- and surv_hud have to be clearly on one side of the drift floor: a 0.0% says
-- "identical" and a reading well above the floor says "different", but a
-- reading sitting ON the floor says nothing at all, and that is the state in
-- which this probe would silently invent an answer.
local confirm_decisive =
  (surv_fig < drift_fig * 0.5 or surv_fig > drift_fig * 2.0) and
  (surv_hud < drift_hud * 0.5 or surv_hud > drift_hud * 2.0)
Dev.check(run, confirm_decisive,
  ("the 0x7F-vs-0x00 confirmation is decisive, not noise-limited "
   .. "(fighters %.1f%% and HUD %.1f%% against drift floors %.1f%% / %.1f%%)")
  :format(surv_fig, surv_hud, drift_fig, drift_hud))

-- THE TABLE MAY NOT OVER-CLAIM AGAINST THE DIRECT MEASUREMENT. This is the
-- check that would have caught the false VERDICT of 2026-08-07: the table read
-- band 7 as "HUD ONLY" while the confirmation showed the fighters did not
-- survive it. Run against the pre-fix classifier it FAILS -- band 7 is in
-- hud_only, fighters_survive is false.
local overclaims = false
for _, b in ipairs(hud_only) do
  if b == 7 and not fighters_survive then overclaims = true end
end
Dev.check(run, not overclaims,
  "the per-band table does not report a band as HUD-only that the direct "
  .. "confirmation says took the fighters with it")

Dev.check(run, cleared == 8,
  ("all eight bands were actually cleared (%d of 8) -- a band that did not "
   .. "land has a meaningless row"):format(cleared))
Dev.check(run, sized_ok == 8,
  ("all eight frames matched the baseline size (%d of 8)"):format(sized_ok))
Dev.check(run, (restored.sprite_mask or 0xFF) == (base.sprite_mask or 0xFF)
               and restored.mask == base.mask,
  ("the masks were restored (sprite 0x%02X, layer 0x%02X)")
  :format(restored.sprite_mask or 0xFF, restored.mask))

Dev.finish(run)
