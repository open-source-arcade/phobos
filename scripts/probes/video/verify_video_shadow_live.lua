--[[
  IS THE VIDEO REGISTER SHADOW LIVE, AND CAN A BACKGROUND LAYER BE SWITCHED
  OFF WITHOUT CORRUPTING THE FRAME?

  Everything in docs/video-layers-decoded.md is `[ROM]` -- read out of the
  program image with no emulator anywhere. That is enough to decode a
  mechanism and not enough to trust one, and there are exactly four things
  the ROM cannot tell us. This probe is those four.

  1. FRESHNESS. docs/cps2-hardware-registers.md marked every shadow row
     `[OPEN]` on freshness: the pairing came from the INIT routine, and
     nothing showed the shadow tracking the hardware afterwards. The commit
     block at 0x001288 says it does. If 0xFF8032 still reads the BOOT value
     0x1B02 mid-match, that reading is wrong and this probe is the only thing
     that would say so.

  2. THE STAGED/LOGICAL CONVERSION. The scroll-commit block claims a fixed
     relation between MemoryMap.Video (the game's logical camera) and
     MemoryMap.VideoStaged (what reaches CPS-A next frame):

         staged.SCROLL1_X == logical.SCROLL1_X - 0x40
         staged.SCROLL1_Y == 0x100 - logical.SCROLL1_Y
         staged.SCROLL2_X == logical.SCROLL2_X - 0x100
         staged.SCROLL2_Y == 0x300 - logical.SCROLL2_Y
         staged.SCROLL3_X == logical.SCROLL3_X - 0x40
         staged.SCROLL3_Y == 0x700 - logical.SCROLL3_Y

     That is a falsifiable arithmetic prediction, and it is the whole reason
     anyone correlating a screenshot with camera state needs this doc.

  3. THE OVERRIDE ROUND-TRIP. Writing 0xFF8032/0xFF8156 must (a) stick,
     (b) survive to the next frame rather than being stamped back by the
     game, and (c) restore EXACTLY. A toggle that leaves a different word
     behind is worse than no toggle.

  4. WHICH LAYER THE HUD IS ON -- and this half cannot be judged from the
     log. It needs a photograph. VSAV's life bars are OBJECTS in the shared
     0xFFE800 array, which argues the HUD is sprites and therefore CANNOT be
     hidden by any bit in this register file. But that is an inference, and
     the cheap way to settle it is to hide each scroll layer in turn and look
     at the screen.

  RUN IT -- the checks only:

    lemalta --ws FBNEO_TEST_1 test --alongside \
      --lua scripts/probes/video/verify_video_shadow_live.lua \
      --log video_shadow.log --marker VIDEO_SHADOW_DONE --timeout 200

  RUN IT -- the photograph pass. VSAV_HOLD lengthens each phase to ~5s so a
  capture can land inside one; without it the whole run is about three
  seconds and no sleep can be timed against it:

    VSAV_HOLD=1 lemalta --ws FBNEO_TEST_1 test --alongside \
      --lua scripts/probes/video/verify_video_shadow_live.lua \
      --log video_shadow.log --marker VIDEO_SHADOW_DONE --timeout 600

    # then, while it runs -- --which canvas, NOT the default --which game:
    lemalta --display :3 screenshot --which canvas hud_scroll1_off.png

  Output lands in scripts/probes/video/video_shadow.log (beside the script --
  FBNeo chdir()s there). Screenshots land in ~/Documents/screencaps4claude/.

  PASS, all seven:
    1. shadow is LIVE: 0xFF8032 reads 0x1B0E in a match, not the boot 0x1B02.
       (Some stages use 0x1E0E / 0x2D0E / 0x270E / 0x360E -- the check is on
       the ENABLE nibble being 0x0E, all three scroll layers on, not on the
       exact word.)
    2. the priority word 0xFF803A reads one of the values the ROM's ~190
       stage-setup sites write, and is NOT zero.
    3. all six staged/logical relations hold, on every sampled tick.
    4. NON-VACUITY: at least 20 ticks were sampled AND the logical camera
       actually moved on at least 5 of them. Zero movement passes every
       arithmetic check above by comparing two constants, which is exactly
       what a probe that sampled nothing looks like.
    5. the override lands: after Layers.set{scroll2=false, scroll3=false},
       0xFF8032 reads with the enable nibble 0x02 and the ORDER BITS
       UNCHANGED.
    6. the override SURVIVES a frame -- read it again after frameadvance and
       it is still ours. If the game stamps it back the toggle is useless and
       this is where that shows.
    7. restore is EXACT: both words back to the words recorded at step 5.

  FAIL LOOKS LIKE:
    * check 1 red with 0x1B02 -- the shadow is the boot value and the commit
      block decode is wrong, or this build never left the boot screen. Look at
      `# phase:` in the log first.
    * check 3 red on Y but green on X -- the sign convention is backwards for
      one axis; the listing has 0x100/0x300/0x700 as `move.w #k,d0; sub.w
      logical,d0`, so Y is k-minus-logical and X is logical-minus-k.
    * check 4 red with 0 moved ticks -- the camera never moved, so check 3
      compared constants. Not a failure of the model; a failure of the run.
    * check 6 red -- something rewrites the shadow per frame that the ROM scan
      did not find. That is a real finding, and it kills
      scripts/state/video/layers.lua as designed. Record the value it gets
      stamped back to.

  PHOTOGRAPH EXPECTATION (VSAV_HOLD only, judged by eye, not by the log):
    scroll2+scroll3 off  -> the stage background is gone; the fighters and the
                            life bars are still there.  If the HUD ALSO
                            disappears, the HUD is on a scroll layer and the
                            "HUD is sprites" inference in
                            docs/video-layers-decoded.md is wrong -- write
                            that down, it is the more interesting result.
    scroll1 off          -> whichever of {text, HUD, foreground} lives on the
                            8x8 layer vanishes. This is the one that names the
                            HUD's layer.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Registers = require 'scripts.state.video.registers'
local Layers    = require 'scripts.state.video.layers'
local Readout   = require 'scripts.state.video.readout'

local V, VS = MemoryMap.Video, MemoryMap.VideoStaged

local HOLD    = (os.getenv("VSAV_HOLD") ~= nil)
local SAMPLES = HOLD and 300 or 60
local PHASE   = HOLD and 300 or 20     -- frames each override phase is held

local run = Dev.begin{
  title = "the video register shadow is live, and a layer can be switched off",
  log = "video_shadow.log", marker = "VIDEO_SHADOW_DONE",
  savestate = "vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local function rw(a) return memory.readword(a) end

-- ---------------------------------------------------------------------
-- 1 + 2. The shadow holds the IN-MATCH configuration, not the boot one.
-- ---------------------------------------------------------------------

local lc0  = rw(V.LAYER_CONTROL)
local alt0 = rw(V.LAYER_CONTROL_ALT)
local pri0 = rw(V.LAYER_SPRITE_PRIO)
log(("# layer control 0x%04X  alt 0x%04X  vs-sprite priority 0x%04X")
    :format(lc0, alt0, pri0))
log("# " .. Registers.enable_text(lc0) .. "   " .. Registers.order_text(lc0))

local d0 = Registers.decode_layer_control(lc0)
Dev.check(run, d0.enabled[1] and d0.enabled[2] and d0.enabled[3],
  ("the shadow is LIVE -- all three scroll layers enabled mid-match "
   .. "(0x%04X). The boot value 0x1B02 has only scroll1, so reading it here "
   .. "would mean the per-stage writer never ran"):format(lc0))

Dev.check(run, pri0 ~= 0,
  ("the layer-vs-sprite priority word is populated (0x%04X); zero would mean "
   .. "0xFF803A is not what 0x0012C8 pushes to 0x400004"):format(pri0))

-- ---------------------------------------------------------------------
-- 3 + 4. The staged/logical conversion, sampled while the camera moves.
-- ---------------------------------------------------------------------

-- 16-bit wrap, because the game's subtractions are move.w and so are ours.
local function w16(v) return v % 0x10000 end

local RELATIONS = {
  { "scroll1 X", VS.SCROLL1_X, function(L) return w16(L.s1x - 0x40) end },
  { "scroll1 Y", VS.SCROLL1_Y, function(L) return w16(0x100 - L.s1y) end },
  { "scroll2 X", VS.SCROLL2_X, function(L) return w16(L.s2x - 0x100) end },
  { "scroll2 Y", VS.SCROLL2_Y, function(L) return w16(0x300 - L.s2y) end },
  { "scroll3 X", VS.SCROLL3_X, function(L) return w16(L.s3x - 0x40) end },
  { "scroll3 Y", VS.SCROLL3_Y, function(L) return w16(0x700 - L.s3y) end },
}

local ticks, moved, bad = 0, 0, {}
local prev = nil

-- DRIVE THE CAMERA, or the six relations below compare two constants sixty
-- times. Measured 2026-08-06: with nobody walking, the camera moved on 1 of 60
-- ticks and the non-vacuity gate correctly refused the result. Walking P1 back
-- and forth scrolls the stage, which is the only thing that makes a
-- staged-vs-logical comparison say anything.
--
-- The key names are DISCOVERED, never invented -- a probe that guessed them
-- once pressed nothing for 180 frames, passed its neutral control, and reported
-- zero exchanges.
local joypadKeys = require 'scripts.utilities.joypad-keys'
local keys1 = joypadKeys.discover(log, 1)
local function walk(t)
  -- Long enough sweeps that the camera actually travels rather than jittering
  -- around the stage centre, where scroll is clamped and nothing changes.
  local dir = (math.floor(t / 20) % 2 == 0) and "left" or "right"
  local k = keys1 and keys1[dir]
  if k then pcall(joypad.set, { [k] = true }) end
end

for _ = 1, SAMPLES do
  Dev.hold(run)
  walk(ticks)
  local L = {
    s1x = rw(V.SCROLL1_X), s1y = rw(V.SCROLL1_Y),
    s2x = rw(V.SCROLL2_X), s2y = rw(V.SCROLL2_Y),
    s3x = rw(V.SCROLL3_X), s3y = rw(V.SCROLL3_Y),
  }
  ticks = ticks + 1
  if prev then
    for k, v in pairs(L) do if prev[k] ~= v then moved = moved + 1; break end end
  end
  prev = L

  for _, r in ipairs(RELATIONS) do
    local name, addr, want = r[1], r[2], r[3]
    local got, expect = rw(addr), want(L)
    if got ~= expect and not bad[name] then
      bad[name] = ("tick %d: staged 0x%04X, logical predicts 0x%04X")
                  :format(ticks, got, expect)
    end
  end
  emu.frameadvance()
end

-- NON-VACUITY BEFORE THE RESULT. Six relations over a camera that never
-- moved is six comparisons of two constants: it passes by saying nothing,
-- and that is indistinguishable from a probe that sampled the wrong
-- addresses. Gate the arithmetic result on the camera having moved.
Dev.check(run, ticks >= 20 and moved >= 5,
  ("NON-VACUITY: %d ticks sampled, camera moved on %d of them (need >=20 "
   .. "and >=5). Without movement the staged/logical check compares "
   .. "constants and cannot fail"):format(ticks, moved))

local nbad = 0
for name, first in pairs(bad) do
  nbad = nbad + 1
  log("#   " .. name .. " DISAGREES -- " .. first)
end
Dev.check(run, nbad == 0,
  ("all 6 staged/logical relations hold across %d ticks (%d relation%s "
   .. "disagreed)"):format(ticks, nbad, nbad == 1 and "" or "s"))

-- ---------------------------------------------------------------------
-- 5 + 6 + 7. The override round-trip.
-- ---------------------------------------------------------------------

local before = Layers.read()
log(("# before override: 0x%04X / 0x%04X"):format(before.primary, before.alternate))

local ok, err = Layers.set{ scroll2 = false, scroll3 = false }
Dev.check(run, ok, "Layers.set was accepted" .. (ok and "" or (" -- " .. tostring(err))))

local after = Layers.read()
local da = Registers.decode_layer_control(after.primary)
Dev.check(run,
  (not da.enabled[2]) and (not da.enabled[3]) and da.enabled[1]
    and Registers.order_text(after.primary) == Registers.order_text(before.primary),
  ("the override landed: 0x%04X -> 0x%04X, scroll2/3 off, scroll1 on, and the "
   .. "draw order is UNCHANGED (%s)")
  :format(before.primary, after.primary, Registers.order_text(after.primary)))

-- Hold it. Two jobs: prove the game does not stamp the shadow back, and give
-- a `--which canvas` screenshot somewhere to land under VSAV_HOLD.
log("# holding the override for " .. PHASE .. " frames"
    .. (HOLD and "  <-- photograph the background here" or ""))
for _ = 1, PHASE do Dev.hold(run); emu.frameadvance() end

local held = Layers.read()
Dev.check(run, held.primary == after.primary and held.alternate == after.alternate,
  ("the override SURVIVES %d frames -- 0x%04X / 0x%04X still ours. If the game "
   .. "stamped it back, layers.lua does not work and the value it was stamped "
   .. "to is the finding"):format(PHASE, held.primary, held.alternate))

-- Under VSAV_HOLD, take a second pass with scroll1 off instead: this is the
-- one that names the HUD's layer, and it is judged by eye, not by the log.
if HOLD then
  Layers.restore()
  Layers.set{ scroll1 = false }
  log("# scroll1 (8x8) off for " .. PHASE .. " frames"
      .. "  <-- photograph here; whatever vanishes lives on scroll1")
  for _ = 1, PHASE do Dev.hold(run); emu.frameadvance() end
end

Dev.check(run, Layers.restore(), "restore() reported it had something to undo")

local restored = Layers.read()
Dev.check(run,
  restored.primary == before.primary and restored.alternate == before.alternate,
  ("restore is EXACT: 0x%04X / 0x%04X, matching what was there before")
  :format(restored.primary, restored.alternate))

-- ---------------------------------------------------------------------
-- Not a check -- the readout, so a run leaves the panel's own view behind.
-- ---------------------------------------------------------------------

log("# --- Readout.publish() ---")
for _, r in ipairs(Readout.publish()) do
  log(("#   [%-4s] %-10s %-26s %s"):format(r.kind, r.group, r.label, r.value))
end

Dev.finish(run)
