--[[
  Resolve joypad.get key names to per-player roles (lp, up, ...).

  Extracted from scripts/dev/harness.lua so non-dev code (the char-select
  driver) can press buttons without requiring the dev harness. The
  matching rules encode two hard-won lessons:

  - The player tag match is CASE-INSENSITIVE. FBNeo names keys like
    "P2 Weak Punch"; a lowercase "p2" find never matched, so P2 discovery
    silently fell back to P1's keys and every "P2 confirm" landed on P1's
    pad.
  - The fallback (for single-player naming schemes with no tag anywhere)
    must never serve a key tagged for a DIFFERENT player: missing is
    safer than cross-wired.
]]

local M = {}

local WANT = {
  up = "Up", down = "Down", left = "Left", right = "Right",
  lp = "Weak Punch", mp = "Medium Punch", hp = "Strong Punch",
  lk = "Weak Kick",  mk = "Medium Kick",  hk = "Strong Kick",
}

-- Returns {role = "key name"} for the player (1 or 2). `log` is an
-- optional function called with a warning line when joypad.get is
-- unavailable (harness runs pass their logger; the trainer passes print).
function M.discover(log, player)
  local keys = {}
  local ok, t = pcall(joypad.get, player or 1)
  if not ok or type(t) ~= "table" then
    if log then log("# WARNING joypad-keys: joypad.get unavailable: " .. tostring(t)) end
    return keys
  end
  local names = {}
  for k in pairs(t) do names[#names + 1] = k end
  table.sort(names)
  local tag = "p" .. tostring(player or 1)
  for role, suffix in pairs(WANT) do
    for _, n in ipairs(names) do
      if n:sub(-#suffix) == suffix and n:lower():find(tag, 1, true) then
        keys[role] = n; break
      end
    end
    if not keys[role] then
      for _, n in ipairs(names) do
        local l = n:lower()
        if n:sub(-#suffix) == suffix
            and not (l:find("p1", 1, true) or l:find("p2", 1, true)) then
          keys[role] = n; break
        end
      end
    end
  end
  return keys
end

return M
