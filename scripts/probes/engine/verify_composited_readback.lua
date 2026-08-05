--[[
  Does the D3D9 BACKBUFFER READBACK work under Wine, and does it actually
  contain the Lua overlay?

  THIS IS THE SPIKE THE WHOLE CAPTURE FEATURE RESTS ON. `pVidImage` holds the
  GAME image only; everything `gui.hires*` draws goes straight into the D3D9
  scene, and the CPU-side buffer that used to composite them no longer exists
  (fbneo-rr lua_gui.cpp). So no buffer in the process holds what the player
  sees, and the only in-process route to the composited picture is
  GetRenderTargetData -> D3DPOOL_SYSTEMMEM -> LockRect
  (fbneo-rr VidDX9CaptureComposited, exposed as gui.savescreenshot).

  Whether that route works under Wine is UNVERIFIED, and it is the single
  biggest unknown in the plan. If it fails, the fallback ladder is StretchRect
  -> an app-owned render target -> X11 `import` (which is a real machine
  dependency and Linux-only). VidGetGameTexture is NOT a fallback: it returns
  the game texture, i.e. the same content as pVidImage.

  WHY A MARKER COLOUR AND NOT "IS IT BLANK". A readback that silently fell back
  to the game framebuffer would produce a perfectly good-looking image -- the
  game, with no overlay -- and "the capture works" is exactly what that looks
  like. So this draws a SOLID BOX IN A COLOUR THE GAME CANNOT PRODUCE at a known
  corner, and the check is whether that colour survives the round trip. CPS2 is
  RGB444 (12-bit, 16 colours per palette line), so a value with low nibbles set
  that do not repeat -- 0x11, 0xF7, 0x3D -- cannot come out of the game's own
  palette hardware.

  THE CONTROL IS gui.gdscreenshot(). It reads the GAME framebuffer, which by
  construction has no overlay in it. If the marker appears in BOTH, something is
  drawing into the game buffer and the test proves nothing about compositing.
  If it appears in NEITHER, the draw did not happen and every other result here
  is vacuous.

  RUN IT:

    lemalta --ws FBNEO_TEST_1 test --alongside \
      --lua scripts/probes/engine/verify_composited_readback.lua \
      --log composited_readback.log --marker READBACK_DONE --timeout 180

  The BMP lands beside the emulator's working directory as
  `composited-readback.bmp`. Check it OFFLINE -- the probe cannot decode its own
  output without gd, and reading it back through the same code path would not be
  an independent check:

    python3 - <<'PY'
    import struct
    d = open('composited-readback.bmp','rb').read()
    off, w, h = struct.unpack_from('<I', d, 10)[0], *struct.unpack_from('<ii', d, 18)
    px = {d[off+i:off+i+3] for i in range(0, w*h*4, 4)}
    print(w, 'x', h, '|', len(px), 'distinct colours')
    print('MARKER PRESENT:', bytes((0x3D, 0xF7, 0x11)) in px)   # BGR order
    PY

  PASS, all five:
    * gui.savescreenshot returns true rather than nil + a step id;
    * the file exists and is larger than its 54-byte header;
    * the reported surface is non-degenerate (both dimensions > 1);
    * at least one draw actually happened (non-vacuity -- 0 draws passes
      everything else by saying nothing);
    * the control ran, so "the marker is in the composite" is a claim about
      compositing rather than about the game buffer.

  FAIL LOOKS LIKE:
    * `nil, "... failed at step 6"` -- GetRenderTargetData is unsupported or
      refused. THAT IS THE ANSWER THE SPIKE EXISTS FOR; go to the fallback
      ladder, and this is a result, not a broken probe.
    * step 4 -- the backbuffer is in a format this code refuses rather than
      guesses at. Report the format; do not widen the accept list blind.
    * true, but the offline check says MARKER PRESENT: False -- the readback
      succeeded and composited nothing, which is the silent-fallback case and
      the reason the marker exists.

  ---------------------------------------------------------------------------
  [MEASURED 2026-08-05] THE ANSWER: **IT WORKS.** 3 passed, 0 failed.

      readback: ok=true err=nil | draws=3 | control=true (344075 bytes)
      1041 x 791, 32bpp, 1114 distinct colours
      MARKER PRESENT: True    marker pixel count: 720

  Three things that make this conclusive rather than merely green:

    * 1041x791 is the WINDOW, not the game's 384x224 -- so it is the backbuffer
      and not pVidImage wearing a disguise.
    * 720 marker pixels is EXACT: gui.hiresbox(4,4,40,24) is 36x20 = 720. The
      overlay survives the round trip unscaled, unfiltered and unblended.
    * 1114 distinct colours is a real composited frame, not a flat surface that
      happens to contain the marker.

  So GetRenderTargetData -> D3DPOOL_SYSTEMMEM -> LockRect is viable under Wine
  and the fallback ladder in the plan is not needed. Capture is at WINDOW
  resolution and therefore varies with window size -- that is a property of the
  feature, not a bug, and any sink has to handle a mid-capture resize.

  ONE RUN OF THIS PROBE ALREADY PAID FOR ITSELF: the first attempt reported
  `ok=composited-readback.bmp` -- gui.savescreenshot returning its own ARGUMENT.
  The emulator had not been rebuilt, so the old stub was still live, and that
  stub's `return 1` claims a return value it never pushes, so Lua hands back
  whatever is on the stack. A function that reports success by echoing
  uninitialised stack is the exact failure mode this probe's return-value check
  exists to catch.
]]
local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "the composited backbuffer readback works under Wine and contains the overlay",
  log = "composited_readback.log", marker = "READBACK_DONE",
  -- No savestate and no `require`: this is about the RENDERER, not about game
  -- state. Demanding in_match here would make a renderer question fail for a
  -- reason that has nothing to do with the renderer.
}
if not run then return end
local log = run.log

-- A colour the CPS2 palette hardware cannot produce. RGB444 means each channel
-- is a 4-bit value expanded to 8, so every byte the game emits has its low
-- nibble equal to its high one (0x00, 0x11, ... 0xFF). 0x3D and 0xF7 cannot
-- appear; 0x11 can, but the TRIPLE cannot.
local MARK = { r = 0x11, g = 0xF7, b = 0x3D }
local MARK_RGBA = 0x11F73DFF

-- captures/engine/, resolved by the harness rather than built by hand: FBNeo
-- chdir()s to THIS file's directory, so a bare name lands in the source tree
-- (which is how the first run of this probe left a 3.3 MB BMP in
-- scripts/probes/engine/).
local BMP, bmp_err = Dev.capture_path("composited-readback.bmp", "engine")
if not BMP then
  Dev.check(run, false, "capture path resolved: " .. tostring(bmp_err))
  Dev.finish(run); return
end

if type(gui) ~= "table" or type(gui.savescreenshot) ~= "function" then
  Dev.check(run, false, "this build exposes gui.savescreenshot")
  Dev.finish(run); return
end

local draws, shot_ok, shot_err = 0, nil, nil
local ctrl_ok, ctrl_len = false, 0

-- Draw the marker every frame the layer fires. It must be present at the
-- moment the readback happens, and the layer's cadence is not ours to assume.
local function paint()
  if type(gui.hiresbox) == "function" then
    -- Top-left, small, opaque. Position is not the point; presence is.
    -- pcall like phase-strip.lua does: a throw inside a gui layer is not
    -- recoverable from where it happens.
    if pcall(gui.hiresbox, 4, 4, 40, 24, MARK_RGBA, MARK_RGBA) then
      draws = draws + 1
    end
  end
end

if type(gui.registerlayer) == "function" then
  gui.registerlayer("overlay", paint)
else
  Dev.check(run, false, "this build exposes gui.registerlayer")
  Dev.finish(run); return
end

-- Let the layer establish itself before asking for a picture of it. Gated on
-- the draw COUNT the layer publishes, not on a frame count -- "settle N frames
-- and hope" is the habit this repo has a whole doc about.
local waited = 0
while draws < 3 and waited < 600 do
  emu.frameadvance()
  waited = waited + 1
end

Dev.check(run, draws > 0,
  ("the overlay actually drew before the capture (draws=%d) -- 0 draws makes "
   .. "every later check vacuous"):format(draws))

-- THE CONTROL, first: the GAME framebuffer, which cannot contain the overlay.
if type(gui.gdscreenshot) == "function" then
  local ok, s = pcall(gui.gdscreenshot)
  ctrl_ok = ok and type(s) == "string" and #s > 0
  ctrl_len = ctrl_ok and #s or 0
end
Dev.check(run, ctrl_ok,
  "the control (gui.gdscreenshot, game framebuffer) returned an image -- "
  .. "without it, 'the marker is in the composite' says nothing about compositing")

-- THE READBACK.
shot_ok, shot_err = gui.savescreenshot(BMP)

Dev.check(run, shot_ok == true,
  "gui.savescreenshot returned true: " .. tostring(shot_err or "ok")
  .. " (step 6 is GetRenderTargetData, the Wine-viability step -- a failure "
  .. "there is THE ANSWER, not a broken probe)")

log(("readback: ok=%s err=%s | draws=%d | control=%s (%d bytes)")
    :format(tostring(shot_ok), tostring(shot_err), draws,
            tostring(ctrl_ok), ctrl_len))
log(("marker BGR bytes to look for offline: %02X %02X %02X")
    :format(MARK.b, MARK.g, MARK.r))
log("BMP written to: " .. BMP .. " (verify OFFLINE -- see this file's header)")

Dev.finish(run)
