--[[
  Filter, arm and toggle the breakpoint catalogue.

  scripts/state/breakpoint-catalog.lua is a GENERATED list of ~585
  character-scoped ROM addresses recovered from the Ghidra annotation export
  (regenerate with tools/gen_breakpoints.py). This is the runtime side: look an
  address up by name, arm a hook on it, disarm it again, or do that to a whole
  filtered group at once.

  The point is that hooking "Morrigan attempted Shadow Blade" should be a
  lookup, not an RE session:

      local BP = require 'scripts.core.breakpoints'

      BP.on("MO_ShadowBlade_Attempt", function() print("shadow blade!") end)
      BP.off("MO_ShadowBlade_Attempt")

      -- or a whole filtered set at once
      local n = BP.arm(BP.find{char = "MO", kind = "attempt"}, function(entry)
        print("attempt: " .. entry.name)
      end)
      BP.disarm_all()

  IMPORTANT -- catalogue entries are unverified. Every generated entry carries
  verified = false: the address is inferred from its label, not confirmed by
  watching the hook fire. MemoryMap.ExecHooks is the separate, hand-verified
  set, and the two are deliberately NOT merged (they barely overlap anyway --
  only 2 of the 5 ExecHooks appear in the annotations at all, one of them under
  the generic label 'return'). Treat a hit here as evidence, not proof.
]]

local Catalog = require 'scripts.state.breakpoint-catalog'

local Breakpoints = {}

-- name -> {entry = <catalog entry>, fn = <callback>}
local armed = {}

local by_name = {}
for _, entry in ipairs(Catalog.entries or {}) do
  by_name[entry.name] = entry
end

Breakpoints.meta = Catalog.meta or {}

-- ---------------------------------------------------------------------
-- Lookup / filtering
-- ---------------------------------------------------------------------

function Breakpoints.get(name)
  return by_name[name]
end

function Breakpoints.all()
  return Catalog.entries or {}
end

-- find{char = "MO", kind = "attempt", verified = false, name = "Blade"}
-- Every field is optional and they AND together. `name` is a plain substring
-- match (not a pattern) so a label containing '-' or '.' -- and plenty do,
-- e.g. AN_P.Salvation-L2_Attempt -- doesn't silently behave as a character
-- class.
function Breakpoints.find(filter)
  filter = filter or {}
  local out = {}
  for _, e in ipairs(Catalog.entries or {}) do
    local ok = true
    if filter.char and e.char ~= filter.char then ok = false end
    if ok and filter.kind and e.kind ~= filter.kind then ok = false end
    if ok and filter.verified ~= nil and e.verified ~= filter.verified then ok = false end
    if ok and filter.name and not string.find(e.name, filter.name, 1, true) then ok = false end
    if ok then out[#out + 1] = e end
  end
  return out
end

-- ---------------------------------------------------------------------
-- Arming
-- ---------------------------------------------------------------------

-- The callback receives the catalogue entry, so one shared function can serve
-- a whole armed group and still know which address fired.
local function register(entry, fn)
  memory.registerexec(entry.address, function()
    fn(entry)
  end)
end

-- Returns true, or false plus a reason -- an unknown name is a caller bug
-- (usually a typo'd label) and shouldn't fail silently.
function Breakpoints.on(name, fn)
  local entry = by_name[name]
  if not entry then
    return false, "no breakpoint named '" .. tostring(name) .. "'"
  end
  if type(fn) ~= "function" then
    return false, "breakpoint '" .. name .. "' needs a callback function"
  end
  register(entry, fn)
  armed[name] = {entry = entry, fn = fn}
  return true
end

-- Unregisters by passing nil to registerexec, the same way
-- vsav-character-quirks.lua unhooks Lilith's puppet-show select.
function Breakpoints.off(name)
  local state = armed[name]
  if not state then return false end
  memory.registerexec(state.entry.address, nil)
  armed[name] = nil
  return true
end

function Breakpoints.is_armed(name)
  return armed[name] ~= nil
end

-- Arm if idle, disarm if armed. Needs a callback for the arming direction.
function Breakpoints.toggle(name, fn)
  if armed[name] then
    Breakpoints.off(name)
    return false
  end
  local ok, err = Breakpoints.on(name, fn)
  if not ok then return nil, err end
  return true
end

-- ---------------------------------------------------------------------
-- Groups -- the reason filtering exists
-- ---------------------------------------------------------------------

-- Arm every entry in a list (typically straight from find()). Returns how many
-- were armed, and a list of any that failed.
function Breakpoints.arm(entries, fn)
  local count, failed = 0, {}
  for _, e in ipairs(entries or {}) do
    local ok, err = Breakpoints.on(e.name, fn)
    if ok then count = count + 1 else failed[#failed + 1] = err end
  end
  return count, failed
end

function Breakpoints.disarm(entries)
  local count = 0
  for _, e in ipairs(entries or {}) do
    if Breakpoints.off(e.name) then count = count + 1 end
  end
  return count
end

function Breakpoints.disarm_all()
  local count = 0
  for name in pairs(armed) do
    if Breakpoints.off(name) then count = count + 1 end
  end
  return count
end

-- Names currently armed, sorted so callers/logs are deterministic.
function Breakpoints.armed_names()
  local out = {}
  for name in pairs(armed) do out[#out + 1] = name end
  table.sort(out)
  return out
end

return Breakpoints
