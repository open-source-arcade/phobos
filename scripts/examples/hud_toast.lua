--[[
  Example: animated HUD feedback with the vendored `flux` tweening lib.

  A "toast" that eases in when something happens (combo confirmed, reversal
  detected, GC landed), holds, then fades out -- instead of a hard on/off
  gui.text.

  CAVEAT: flux assumes a wall-clock dt. Under FBNeo frameskip/turbo, drive it
  with a FRAME delta, not os.clock -- pass 1 per drawn frame (or the real
  frame delta) from wherever the HUD updates.
]]

local flux = require './scripts/vendor/flux'

local M = {}
local toast = { alpha = 0, y = 20, text = "" }

-- Fire once, when the event happens.
function M.show(text)
  toast.text, toast.alpha, toast.y = text, 0, 20
  flux.to(toast, 8, { alpha = 255, y = 0 }):ease("quadout") -- 8 frames in
      :after(toast, 30, {})                                 -- hold 30
      :after(toast, 12, { alpha = 0 }):ease("quadin")       -- 12 frames out
end

-- Call every frame; pass a frame delta (1 per drawn frame).
function M.update(frame_dt)
  flux.update(frame_dt or 1)
  if toast.alpha > 0 then
    -- Alpha packs into the low byte of an RRGGBBAA colour:
    local colour = 0xFFFFFF00 + math.floor(toast.alpha)
    gui.text(120, 20 + toast.y, toast.text, colour)
  end
end

-- Usage:
--   local toast = require './scripts/examples/hud_toast'
--   -- on event: toast.show("GUARD CANCEL!")
--   -- each frame (in a registerAfter/gui hook): toast.update(1)

return M
