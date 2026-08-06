--[[
  IS THE HUD DRAWN AS SPRITES, OR ON SCROLL1?

  This is the first [OPEN] in docs/video-layers-decoded.md, and everything about
  hiding the HUD turns on it. The decode's inference is SPRITES (HUD objects
  live in the 0xFFE800 array and go through BuildSpriteList), which would mean
  the HUD cannot be hidden from Lua at all -- Cps2Layers() sets nDrawMask = 1
  unconditionally and there is no OBJ enable bit in the CPS2 register file.

  An inference is not an answer. One photograph settles it, and this is the
  cheapest decisive experiment available: switch each scroll layer off in turn
  and look at where the HUD went.

    HUD survives all three scroll layers off  -> it is SPRITES. Confirmed.
    HUD disappears with a scroll layer        -> it is on that layer, and it
                                                 CAN be hidden. The decode's
                                                 recommendation changes.

  This is an `investigate_` probe on purpose: it produces pictures and a
  question's answer, not an assertion. The only things it CHECKS are the ones
  that would make the pictures meaningless -- that the writes actually landed,
  and that the machine was put back.

  RUN IT (the whole line; --alongside is not optional):

    lemalta test vsavj --alongside \
      --lua scripts/probes/video/investigate_hud_layer.lua \
      --log hud_layer.log --marker HUD_LAYER_DONE --timeout 240

  Log lands beside this script. Images land in captures/video/ as
  hud_layer_<state>.png -- five of them: baseline, no_scroll1, no_scroll2,
  no_scroll3, restored.

  PASS is SUMMARY: 5 passed, 0 failed, which means only that the experiment was
  VALID: each write landed and read back, five images were written, and the
  layer control word came back to what it was. THE ANSWER IS IN THE IMAGES --
  read the `# LOOK AT:` lines in the log, open the files, and record the verdict
  in docs/video-layers-decoded.md.

  FAIL LOOKS LIKE: a write that does not read back (the shadow is not what we
  think, or the per-frame commit overwrote us -- either would invalidate every
  picture); fewer than five images (gui.savescreenshot returns nil + msg since
  2026-08-06, and the reason is logged); or a restore that does not match, which
  means this probe left the operator's machine changed.

  FIRST RUN 2026-08-06: 5 passed, 0 failed AND THE RESULT IS UNUSABLE. That
  combination is the point of writing this down.

  gui.savescreenshot captures the WINDOW BACKBUFFER (1041x791), not the game
  frame -- so when the second window is over the game, the picture is of the
  second window. Baseline came back as a clean full-window game frame and
  no_scroll1 as a re-laid-out desktop with ImGui panels on top, which are not
  comparable images at all.

  THE FIVE CHECKS ALL PASSED BECAUSE THEY CHECK THE WRONG HALF. They verify the
  memory writes landed and were restored -- which they did -- and say nothing
  about whether the capture shows the game. A probe whose validity gate cannot
  see its own output is exactly the shape this repo keeps paying for, and it
  passed while producing nothing.

  TO FIX BEFORE RE-RUNNING, either:
    * capture with `lemalta --display :3 screenshot --which game <path>` from
      outside, which selects the game window rather than the backbuffer; or
    * assert the capture is of the GAME -- e.g. that the frame's dimensions are
      the game's and not the window's, or that a known game pixel is where it
      should be. Whatever the check, it must be able to fail when the second
      window is in front, which is the case that broke this run.

  [OPEN] -- the HUD question is NOT answered. The decode's inference (sprites)
  still stands unconfirmed.
]]

local Dev       = require 'scripts.dev.harness'
local Layers    = require 'scripts.state.video.layers'
local Harness   = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "is the HUD sprites or SCROLL1",
  log = "hud_layer.log", marker = "HUD_LAYER_DONE",
  require = { in_match = true },
}
if not run then return end
local log = run.log

-- Settle so the per-frame commit has run at least once with the stage up.
local function settle(n)
  for _ = 1, (n or 8) do Dev.hold(run); emu.frameadvance() end
end

local shots, shot_fail = 0, nil
local function shoot(name)
  settle(6)
  local path, why = Harness.capture_path("hud_layer_" .. name .. ".png", "video")
  if not path then
    shot_fail = shot_fail or tostring(why)
    log("# capture_path refused: " .. tostring(why))
    return
  end
  local ok, err = gui.savescreenshot(path)
  if ok then
    shots = shots + 1
    log(("# LOOK AT: %-12s -> %s"):format(name, path))
  else
    shot_fail = shot_fail or tostring(err)
    log(("# screenshot FAILED for %s: %s"):format(name, tostring(err)))
  end
end

local before = Layers.read()
log(("# layer control before: primary 0x%04X  alternate 0x%04X")
    :format(before.primary, before.alternate))

shoot("baseline")

-- One layer at a time, each restored before the next, so a picture is never
-- the sum of two changes.
local landed, missed = 0, {}
for _, layer in ipairs({ "scroll1", "scroll2", "scroll3" }) do
  local ok, err = Layers.set({ [layer] = false })
  if not ok then
    missed[#missed + 1] = layer .. ": " .. tostring(err)
  else
    settle(4)
    -- THE WRITE MUST HAVE LANDED. If the per-frame commit overwrote us, or the
    -- shadow is not the word we think it is, the picture below shows an
    -- unchanged frame and would be read as "the HUD is not on this layer".
    -- That is the failure this check exists to catch.
    local now = Layers.read()
    if now.primary ~= before.primary or now.alternate ~= before.alternate then
      landed = landed + 1
    else
      missed[#missed + 1] = layer .. ": write did not change the control word"
    end
    shoot("no_" .. layer)
  end
  Layers.restore()
  settle(4)
end

Layers.restore()
settle(6)
shoot("restored")

local after = Layers.read()
log(("# layer control after:  primary 0x%04X  alternate 0x%04X")
    :format(after.primary, after.alternate))

Dev.check(run, #missed == 0,
  ("every layer write landed and changed the control word (%d failed%s)")
  :format(#missed, #missed > 0 and (": " .. table.concat(missed, "; ")) or ""))
Dev.check(run, landed == 3,
  ("all three scroll layers were actually switched off (%d of 3) -- fewer "
   .. "means a picture below shows an unchanged frame"):format(landed))
Dev.check(run, shots == 5,
  ("five images written (%d)%s"):format(shots,
    shot_fail and (" -- first failure: " .. shot_fail) or ""))
Dev.check(run, after.primary == before.primary and after.alternate == before.alternate,
  ("the layer control word was restored (0x%04X/0x%04X vs 0x%04X/0x%04X)")
  :format(after.primary, after.alternate, before.primary, before.alternate))
Dev.check(run, not Layers.overridden(),
  "no override is left in force -- this probe must not change what the "
  .. "operator sees after it exits")

log("#")
log("# THE ANSWER IS NOT IN THIS LOG. Open the five images. If the HUD is")
log("# present in all of no_scroll1/2/3, it is SPRITES and cannot be hidden")
log("# from Lua; if it vanishes with one of them, it is on that layer and can.")

Dev.finish(run)
