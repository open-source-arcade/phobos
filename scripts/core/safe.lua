--[[
  Per-frame hook error isolation.

  The training script's per-frame pipeline runs ~60x/sec. Without isolation,
  one throwing step aborts the whole frame and every sibling after it -- which
  is how a single bad memory read in an edge state takes down the entire
  HUD / input / trainers until a reload.

  Safe.call(label, fn, ...) runs fn(...) under pcall: on success it returns
  fn's first result; on error it's caught, logged ONCE per distinct message
  (no 60fps spam), and returns nil so the caller can fall back.
]]

local Safe = {}

local seen = {}

function Safe.call(label, fn, ...)
  local ok, res = pcall(fn, ...)
  if ok then return res end
  local msg = tostring(label) .. ": " .. tostring(res)
  if not seen[msg] then
    seen[msg] = true
    print("[safe] isolated frame-hook error -- " .. msg)
  end
  return nil
end

-- Clear the once-per-message dedup (e.g. after fixing a script live).
function Safe.reset() seen = {} end

return Safe
