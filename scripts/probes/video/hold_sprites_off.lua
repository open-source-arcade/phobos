--[[
  HOLD THE GAME WITH SPRITES OFF, SO IT CAN BE PHOTOGRAPHED FROM OUTSIDE.

  This answers docs/video-layers-decoded.md §8 item 1 -- is the HUD sprites or
  SCROLL1 -- which `investigate_hud_layer.lua` failed to answer. That probe used
  gui.savescreenshot, which captures the WINDOW BACKBUFFER, so with the second
  window in front the picture was of the second window. The fix is not a better
  Lua capture: it is to capture from OUTSIDE with lemalta, which selects the
  game window.

  So this file's whole job is to put the machine in a photographable state and
  hold it there. It asserts nothing about the HUD -- it cannot see the screen.

  emu.setlayers{sprites = false} is the clean instrument here, better than
  writing the game's layer-control shadow: it drops the object plane in the
  RENDERER without touching emulated memory, so the game is not perturbed and
  the backgrounds are untouched for comparison.

  RUN IT (launch, not test -- this must persist so you can photograph it):

    lemalta launch vsavj --alongside \
      --lua scripts/probes/video/hold_sprites_off.lua

  THEN, from another shell:

    lemalta screenshot --which game ~/Documents/screencaps4claude/sprites_off.png

  and to compare, set VSAV_SPRITES=on in the environment and launch again for
  the baseline.

  WHAT THE PHOTOGRAPH ANSWERS:

    HUD still visible with sprites off  -> the HUD is NOT sprites. It is on a
                                           scroll layer and CAN be hidden with
                                           scripts/state/video/layers.lua.
    HUD gone with the fighters          -> the HUD IS sprites, confirming the
                                           decode's inference. Hiding it alone
                                           then needs nSpriteEnable, whose 8
                                           bits are per sprite-priority band.

  The fighters MUST be gone in the sprites-off shot. If they are not, the
  binding did not take and the picture says nothing -- that is the one thing
  this file logs loudly enough to catch before you read the image.

  RUN 2026-08-06, AND THE ANSWER IS STILL [OPEN] -- because of the CAMERA, not
  the experiment. The binding worked exactly as intended: mask 0xFF -> 0xFE,
  sprite bit cleared, non-vacuity check green.

  EVERY CAPTURE PATH AVAILABLE COMPOSITES THE SECOND WINDOW OVER THE GAME.
  Tried, all on a held instance with the mask confirmed changed:
    * gui.savescreenshot          -> the window BACKBUFFER, second window and all
    * lemalta screenshot --which game on :1 -> "capture failed"; the window is on
      the FBNeo workspace and X cannot read an unmapped window
    * import -window <game id> on :1        -> "Resource temporarily
      unavailable", same reason
    * lemalta screenshot --which game on :3 -> succeeded, and the image still
      shows the ImGui panels over the game
    * xdotool windowraise on :3 then recapture -> byte-identical result

  What the occluded frames DO show, in the visible strip: stage art, no
  fighters, no HUD. That is consistent with the HUD being sprites and is NOT
  sufficient, because the region the HUD occupies is partly covered and the
  window layout differs from the baseline shot.

  THE MECHANISM, found on the second attempt and worth more than the attempt:
  THE PANELS ARE FOLDED INTO THE MAIN WINDOW BY DEFAULT and composited over the
  game view. They are NOT a separate window sitting on top. On :3, xdotool shows
  exactly two windows -- the game at 0,0 (1041x791) and the FBNeo Debugger
  parked at 3000,2000, NOT OVERLAPPING -- and the capture still contains panels.
  So this is not an occlusion problem and no amount of raising, moving or
  choosing a window id will fix it. Alt+L makes it worse: it opens a large panel
  over the game.

  THE CHEAP WORKAROUND, untested: the panels appear DURING a run, not at its
  start -- captures/video/hud_layer_baseline.png is a clean full-window game
  frame taken at the very beginning of one. Capturing in the first moments, or
  finding what toggles them (or a launch flag that suppresses them), is the
  route. That is the next thing to try, not another window-management trick.

  EXPECT: `SUMMARY: 2 passed, 0 failed` -- AND THAT IS NOT THE RESULT. This
  file holds a machine state so a human can photograph it; it asserts nothing
  about the HUD because it cannot see the screen. The two checks establish
  only that the rig is CPS2 and that the sprite bit really cleared:

    # hardware cps2 | mask 0xFF | sprites true | scroll1 true
    # after setlayers: mask 0xFE | sprites false

  `mask 0xFF -> 0xFE` IS THE NON-VACUITY CHECK, and the file says so. If the
  mask does not change, the frame you are about to photograph is an ordinary
  one and every conclusion drawn from it is wrong.

  THE ACTUAL PASS IS AN IMAGE, and it has a precondition: THE FIGHTERS MUST BE
  ABSENT in the sprites-off shot. If they are still there the picture says
  nothing, whatever the SUMMARY says. Whether the HUD goes with them is the
  answer to docs/video-layers-decoded.md section 8.1 -- HUD still visible means
  the HUD is not sprites; HUD gone with the fighters means it is.

  Note the header command is `launch`, not `test`: this holds for ten minutes
  so a screenshot can be taken from another shell.

  [MEASURED 2026-08-06] `hold_sprites_off.log` beside this file: 2 passed, 0
  failed, `mask 0xFF | sprites true` before and `mask 0xFE | sprites false`
  after -- so the hold is real and the state is photographable.

  `[OPEN]` THE PHOTOGRAPH ITSELF IS STILL NOT USABLE, and the blocker is the
  camera rather than the experiment: every capture path composites the ImGui
  panels over the game, so the shots taken so far contain panels rather than a
  clean frame. Moving the windows apart did not help. Until a clean capture
  exists, this probe has held a correct state that nobody has been able to
  read -- a passing SUMMARY here has never yet produced an answer.

  FAIL LOOKS LIKE: `# after setlayers: mask 0xFF | sprites true` with the
  non-vacuity check failing -- the binding did not take. `the binding
  recognises this as CPS2 (got cps1)` or `(got nil)` -- the bit meanings belong
  to a different driver, so the bit that cleared is not necessarily the sprite
  bit. And, invisible to the log entirely, a photograph in which the fighters
  are still present.

]]

local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "hold with sprites off for an external photograph",
  log = "hold_sprites_off.log", marker = "SPRITES_HELD",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local WANT_ON = (os.getenv("VSAV_SPRITES") or "") == "on"

if type(emu.layers) ~= "function" or type(emu.setlayers) ~= "function" then
  Dev.check(run, false,
    "this build exposes emu.layers / emu.setlayers -- without them there is "
    .. "nothing to hold and the photograph would show an ordinary frame")
  Dev.finish(run)
  return
end

local before = emu.layers()
log(("# hardware %s | mask 0x%02X | sprites %s | scroll1 %s")
    :format(tostring(before.hardware), before.mask,
            tostring(before.sprites), tostring(before.scroll1)))

Dev.check(run, before.hardware == "cps2",
  ("the binding recognises this as CPS2 (got %s) -- the bit meanings are the "
   .. "driver's, so a wrong hardware string means wrong bits")
  :format(tostring(before.hardware)))

if not WANT_ON then
  emu.setlayers{ sprites = false }
  local now = emu.layers()
  log(("# after setlayers: mask 0x%02X | sprites %s")
      :format(now.mask, tostring(now.sprites)))
  -- NON-VACUITY. If the mask did not change, the frame you are about to
  -- photograph is an ordinary one and every conclusion drawn from it is wrong.
  -- This is the check investigate_hud_layer did not have.
  Dev.check(run, now.sprites == false and now.mask ~= before.mask,
    ("the sprite bit actually cleared (mask 0x%02X -> 0x%02X) -- an unchanged "
     .. "mask means the photograph shows a normal frame")
    :format(before.mask, now.mask))
else
  log("# VSAV_SPRITES=on -- holding the BASELINE, sprites untouched")
  Dev.check(run, before.sprites == true, "baseline really has sprites on")
end

log("#")
log("# HOLDING. Photograph it now, from another shell:")
log("#   lemalta screenshot --which game <path>")
log("# The fighters must be ABSENT in the sprites-off shot. Whether the HUD is")
log("# absent with them is the answer to video-layers-decoded.md section 8.1.")

Dev.finish(run)

-- Hold past the harness's own finish so the window stays photographable. The
-- marker is already written, so a `lemalta test` run would end here; under
-- `launch` there is no poller and this simply keeps the state up.
for _ = 1, 60 * 60 * 10 do
  Dev.hold(run)
  emu.frameadvance()
end
