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
local by_address = {}
for _, entry in ipairs(Catalog.entries or {}) do
  by_name[entry.name] = entry
  -- First label wins. Two labels on one address is a naming duplicate, not two
  -- breakpoints, and silently replacing would make `at()` depend on table order.
  if by_address[entry.address] == nil then by_address[entry.address] = entry end
end

Breakpoints.meta = Catalog.meta or {}

-- ---------------------------------------------------------------------
-- Lookup / filtering
-- ---------------------------------------------------------------------

function Breakpoints.get(name)
  return by_name[name]
end

--[[ Look an entry up by ADDRESS rather than by label.

  The catalogue is keyed by Ghidra label, but the addresses that matter most
  arrive as numbers from somewhere else. scripts/state/input-checks.lua's
  MOVE_MOTION table is the case this was added for: it carries, per character,
  `handler = 0x030026` -- the branch TARGET of a special-attempt recogniser,
  i.e. the address reached only when that move's motion actually matched. Going
  the other way turns that number back into "DE_SPCL_ChaosFlare", so a probe
  can say which move it just watched start.

  Returns nil for an address the catalogue does not name -- which is a real
  answer, not a failure: several handlers cited by MOVE_MOTION carry no
  character-prefixed label, and a couple are classified `table` rather than
  `handler` by the generator's label-shape rule.
]]
function Breakpoints.at(address)
  return by_address[address]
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

--[[ Resolve what a caller passed to (entry, armed-key).

  A STRING is a catalogue label and must exist -- an unknown one is a caller
  bug (usually a typo) and must not fail silently.

  A NUMBER is a raw ROM address, and is allowed NOT to be in the catalogue. A
  synthetic entry is built for it so every callback still receives the same
  shape, and `catalogued = false` says plainly that its name was made up here.
  Without this a probe hooking an uncatalogued handler would have to reach past
  this module to memory.registerexec, which is exactly the per-caller
  workaround the catalogue exists to prevent.
]]
local function resolve(what)
  if type(what) == "number" then
    local entry = by_address[what]
    if entry then return entry, entry.name end
    return {
      name = string.format("0x%06X", what),
      address = what, char = nil, kind = "uncatalogued",
      verified = false, catalogued = false,
    }, what
  end
  local entry = by_name[what]
  if not entry then
    return nil, nil, "no breakpoint named '" .. tostring(what) .. "'"
  end
  return entry, what
end

-- Accepts a catalogue label OR a bare address.
-- Returns true, or false plus a reason.
function Breakpoints.on(what, fn)
  local entry, key, err = resolve(what)
  if not entry then return false, err end
  if type(fn) ~= "function" then
    return false, "breakpoint '" .. tostring(entry.name) .. "' needs a callback function"
  end
  register(entry, fn)
  armed[key] = {entry = entry, fn = fn}
  return true
end

-- Unregisters by passing nil to registerexec, the same way
-- vsav-character-quirks.lua unhooks Lilith's puppet-show select.
function Breakpoints.off(what)
  local key = what
  if type(what) == "number" and by_address[what] then key = by_address[what].name end
  local state = armed[key]
  if not state then return false end
  memory.registerexec(state.entry.address, nil)
  armed[key] = nil
  return true
end

function Breakpoints.is_armed(what)
  local key = what
  if type(what) == "number" and by_address[what] then key = by_address[what].name end
  return armed[key] ~= nil
end

-- Arm if idle, disarm if armed. Needs a callback for the arming direction.
function Breakpoints.toggle(what, fn)
  if Breakpoints.is_armed(what) then
    Breakpoints.off(what)
    return false
  end
  local ok, err = Breakpoints.on(what, fn)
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
--
-- An uncatalogued address is armed under its NUMERIC key, so this list mixes
-- types unless they are normalised -- and table.sort raises on a mixed list
-- rather than returning something odd. Every key is rendered as the entry's
-- name (the synthetic "0x0300C4" form for an uncatalogued address), which also
-- makes the log line read the same either way.
function Breakpoints.armed_names()
  local out = {}
  for _, state in pairs(armed) do out[#out + 1] = tostring(state.entry.name) end
  table.sort(out)
  return out
end

return Breakpoints
