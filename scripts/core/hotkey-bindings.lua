--[[
  What does a player have to press to reach a Lua hotkey?

  Until now nothing on screen could answer that. hooks/hotkeys.lua registers
  seven slots via input.registerhotkey, and the binding those slots are reached
  BY lives entirely on the emulator side -- so the training menu (slot 1) was
  documented in exactly one hand-written English string and nowhere the
  software could read. docs/settings-inventory.md §6.3 counted the damage:
  10 bindings, 4 of them documented anywhere a player can see.

  fbneo-rr's input.gethotkeys() (src/burner/lua/lua_input.cpp) now reports the
  binding per slot. This module is the consumer: it turns one of those
  descriptors into "what do I press", and it is the piece that must not turn
  an ABSENCE into a CLAIM.

  Three things it deliberately refuses to guess:

  * A slot with no control assigned and no working chord returns nil from
    describe(), not "". A caller that prints "" prints a blank where a key
    should be, and a player reads that as a key they failed to see.
  * status == "unknown" (the emulator has no game's inputs loaded, so the
    question is unanswerable) is NOT folded into "unbound". Only the assigned
    control is dropped; the built-in chord still stands on its own.
  * The Alt+N chord is only claimed when the emulator affirms chordactive.
    A descriptor carrying a chord but no chordactive is treated as unknown and
    the chord is NOT offered -- offering a dead key is a worse failure than
    omitting a live one.

  Game-agnostic: no addresses, no character ids, no VSAV anything. The action
  LABELS are the caller's, which is what keeps it that way -- and is also what
  makes rows() pure and testable without an emulator.
    -> scripts/tests/hotkey_bindings_spec.lua
]]

local HotkeyBindings = {}

-- Printed in place of a key for a slot nothing reaches. A literal, on purpose:
-- it is a statement, not a blank that reads as a missing glyph.
HotkeyBindings.UNREACHABLE = "(not bound)"

-- Joins two ways of reaching the same slot ("LEFT CONTROL or alt+1").
HotkeyBindings.OR = " or "

-- describe(info) -> string | nil
--
-- What to press, given one descriptor from input.gethotkey/gethotkeys.
-- nil means NOTHING reaches this slot -- not "unknown formatting", not "".
--
-- Both ways of reaching a slot are listed when both exist, because both work:
-- a user-assigned control (config/games/<set>.ini's `macro "Lua Hotkey n"`)
-- and the built-in Alt+n chord hardcoded in run.cpp's message loop.
function HotkeyBindings.describe(info)
  if type(info) ~= "table" then return nil end

  local ways = {}

  -- The assigned control. Only when the emulator SAYS bound: "unbound" and
  -- "unknown" both mean there is no control to name, and an empty or missing
  -- `binding` alongside status=="bound" is a malformed descriptor, not a key.
  if info.status == "bound"
    and type(info.binding) == "string" and info.binding ~= "" then
    ways[#ways + 1] = info.binding
  end

  -- The built-in chord. `chordactive == true` and nothing looser: nil is the
  -- emulator declining to answer, and a chord we cannot confirm is live must
  -- not be printed as an instruction.
  if type(info.chord) == "string" and info.chord ~= ""
    and info.chordactive == true then
    ways[#ways + 1] = info.chord
  end

  if #ways == 0 then return nil end
  return table.concat(ways, HotkeyBindings.OR)
end

-- rows(actions, infos) -> array of row tables
--
-- `actions` maps slot number -> what that slot does, in the caller's own
-- words. `infos` is what input.gethotkeys() returned. Pure: hand it a literal
-- table and it never touches the emulator.
--
-- One row per slot that HAS an action label, in slot order. A slot with no
-- label is not a row -- a help screen should not advertise an empty key.
--
-- Each row:
--   slot        the slot number
--   action      the caller's label
--   press       what to press, or UNREACHABLE
--   reachable   false when press is UNREACHABLE
--   registered  false when no Lua function is registered for the slot, i.e.
--               the key is reachable and does NOTHING. Distinct from
--               unreachable, and a help screen that conflates them lies twice.
function HotkeyBindings.rows(actions, infos)
  local out = {}
  if type(actions) ~= "table" then return out end

  for slot = 1, 9 do
    local action = actions[slot]
    if action ~= nil and action ~= "" then
      local info = (type(infos) == "table") and infos[slot] or nil
      local press = HotkeyBindings.describe(info)
      out[#out + 1] = {
        slot = slot,
        action = action,
        press = press or HotkeyBindings.UNREACHABLE,
        reachable = press ~= nil,
        -- nil infos means we were never told; that is not evidence of a
        -- missing registration, so only an explicit false counts.
        registered = (type(info) == "table") and (info.registered == true) or false,
      }
    end
  end

  return out
end

-- available() -> boolean
-- Whether this emulator build exposes the query at all. An older fbneo has
-- input.registerhotkey and no input.gethotkeys, and the difference must be
-- visible rather than looking like nine unbound slots.
function HotkeyBindings.available()
  return type(input) == "table" and type(input.gethotkeys) == "function"
end

-- query() -> infos | nil, reason
-- The one emulator-touching call. Returns nil plus a reason string rather than
-- an empty table, so "this build cannot answer" never reads as "nothing bound".
function HotkeyBindings.query()
  if not HotkeyBindings.available() then
    return nil, "input.gethotkeys is missing - fbneo-rr build predates it"
  end
  local ok, infos = pcall(input.gethotkeys)
  if not ok or type(infos) ~= "table" then
    return nil, "input.gethotkeys failed: " .. tostring(infos)
  end
  return infos
end

return HotkeyBindings
