--[[
  scripts/core/hotkey-bindings.lua -- turning an input.gethotkeys() descriptor
  into "what do I press", without turning an absence into a claim.

    Run:      lua scripts/tests/run.lua
    Pass:     every case below green, inside a run reporting 0 failed.
    Isolated: lua -e 'package.path="./scripts/tests/?.lua;./scripts/?.lua;"..package.path' \
                  -e 'require("hotkey_bindings_spec"); os.exit(require("harness").run() and 0 or 1)'
              -> "19 passed, 0 failed"

  What a WRONG result looks like, so a red line is readable:

  * "describe: unbound slot with no chord" going green with describe() ==
    "" is the whole failure this file exists to catch. An empty string is
    printable, and a help screen prints it as a blank where a key should be.
  * "describe: chord is not claimed unless chordactive is true" failing means
    the module is offering Alt+n as an instruction on a build where run.cpp's
    kNetLua gate has it switched off -- a key the player will press and watch
    do nothing.
  * "rows: unreachable and unregistered are different" failing means the two
    have been folded together. They are opposite problems: one is a key that
    does not exist, one is a key that exists and does nothing.

  PERTURBATION (gate 5) -- both were RUN, 2026-08-07, not reasoned about:

    1. `and info.chordactive == true` -> `and info.chordactive ~= false`
       in describe()  ->  18 passed, 1 failed
       FAIL "chord is not claimed unless chordactive is true": expected nil,
       got alt+1. The nil-chordactive descriptor is the one that flips.

    2. delete the `if #ways == 0 then return nil end` guard, so describe()
       falls through to table.concat on an empty list  ->  13 passed, 6 failed
       FAIL "unbound slot with no chord": expected nil, got <empty>. The
       other five reds are the same "" leaking through describe() into rows().

  Both were reverted; the file passes 19/0 as committed.

  Pure: no emulator globals are touched by describe()/rows(). available() and
  query() are exercised against a stubbed `input` global, restored before the
  assertion in every case -- the assert helpers raise, so a stub restored
  afterwards would leak into every later spec (CLAUDE.md, docs/harness.md §7).
]]

local H = require("harness")
local eq = H.assert.eq
local ok = H.assert.ok

local HB = require("scripts.core.hotkey-bindings")

-- Absence has to be spelled. `info({ chord = nil })` does NOT remove the
-- default: pairs() never visits a key whose value is nil, so the override
-- silently does nothing and the case then passes for the wrong reason. That
-- happened on the first run of this file -- six cases went red because the
-- fixture kept handing describe() a chord it was supposed to have dropped.
local NONE = setmetatable({}, { __tostring = function() return "NONE" end })

-- A descriptor shaped exactly like input.gethotkey() builds one
-- (fbneo-rr/src/burner/lua/lua_input.cpp, PushHotkeyInfo).
local function info(t)
  local d = {
    slot = 1,
    name = "Lua Hotkey 1",
    registered = true,
    status = "unbound",
    chord = "alt+1",
    chordkeys = { "alt", "1" },
    chordactive = true,
  }
  for k, v in pairs(t or {}) do
    if v == NONE then d[k] = nil else d[k] = v end
  end
  return d
end

-- The fixture's own guard: NONE must actually remove the field, or every
-- "absent" case below is vacuous.
H.test("hotkey-bindings: [fixture] NONE removes a field", function()
  eq(info({}).chord, "alt+1")
  eq(info({ chord = NONE }).chord, nil)
  eq(info({ chordactive = NONE }).chordactive, nil)
end)

-- --- describe -------------------------------------------------------------

H.test("hotkey-bindings: describe names the assigned control and the chord", function()
  eq(HB.describe(info({ status = "bound", binding = "LEFT CONTROL", code = 0x1D })),
     "LEFT CONTROL or alt+1")
end)

H.test("hotkey-bindings: describe falls back to the chord when unbound", function()
  eq(HB.describe(info({ status = "unbound" })), "alt+1")
end)

H.test("hotkey-bindings: describe keeps the chord when status is unknown", function()
  -- "unknown" means the emulator could not answer about the ASSIGNED control
  -- (no game loaded). The hardcoded chord is unaffected and still true.
  eq(HB.describe(info({ status = "unknown" })), "alt+1")
end)

H.test("hotkey-bindings: describe: unbound slot with no chord", function()
  -- The case the whole module exists for. nil, never "".
  eq(HB.describe(info({ status = "unbound", chord = NONE, chordkeys = NONE,
                        chordactive = NONE })), nil)
end)

H.test("hotkey-bindings: describe: chord is not claimed unless chordactive is true", function()
  eq(HB.describe(info({ chordactive = false })), nil)
  -- nil is the emulator declining to answer, not permission to assume.
  eq(HB.describe(info({ chordactive = NONE })), nil)
end)

H.test("hotkey-bindings: describe ignores a binding when status is not bound", function()
  -- A stale `binding` alongside status ~= "bound" must not be printed.
  eq(HB.describe(info({ status = "unbound", binding = "LEFT CONTROL",
                        chord = NONE, chordactive = NONE })), nil)
end)

H.test("hotkey-bindings: describe rejects a malformed bound descriptor", function()
  -- status says bound, binding is empty: that is malformed, not a key name.
  eq(HB.describe(info({ status = "bound", binding = "", chord = NONE,
                        chordactive = NONE })), nil)
end)

H.test("hotkey-bindings: describe of a non-table is nil", function()
  eq(HB.describe(nil), nil)
  eq(HB.describe("alt+1"), nil)
end)

-- --- rows -----------------------------------------------------------------

H.test("hotkey-bindings: rows only covers slots with an action label", function()
  local r = HB.rows({ [1] = "toggle the training menu", [4] = "back to select" },
                    { info({ slot = 1 }), nil, nil, info({ slot = 4 }) })
  eq(#r, 2)
  eq(r[1].slot, 1)
  eq(r[2].slot, 4)
end)

H.test("hotkey-bindings: rows are in slot order regardless of table order", function()
  local r = HB.rows({ [7] = "oracle", [2] = "capture", [3] = "macro loop" }, {})
  eq(#r, 3)
  eq(r[1].slot, 2)
  eq(r[2].slot, 3)
  eq(r[3].slot, 7)
end)

H.test("hotkey-bindings: rows carry the press text", function()
  local r = HB.rows({ [1] = "toggle the training menu" }, { info({}) })
  eq(r[1].press, "alt+1")
  eq(r[1].reachable, true)
  eq(r[1].action, "toggle the training menu")
end)

H.test("hotkey-bindings: rows: unreachable and unregistered are different", function()
  local unreachable = HB.rows({ [1] = "x" },
    { info({ chord = NONE, chordactive = NONE, registered = true }) })[1]
  local dead = HB.rows({ [1] = "x" }, { info({ registered = false }) })[1]

  eq(unreachable.reachable, false)
  eq(unreachable.registered, true)   -- a real action, no way to press it

  eq(dead.reachable, true)
  eq(dead.registered, false)         -- a pressable key that does nothing
end)

H.test("hotkey-bindings: an unreachable row says so instead of going blank", function()
  local r = HB.rows({ [5] = "dead slot" },
                    { [5] = info({ chord = NONE, chordactive = NONE }) })
  eq(r[1].press, HB.UNREACHABLE)
  ok(r[1].press ~= "", "press must never be the empty string")
end)

H.test("hotkey-bindings: rows with no descriptors at all report unreachable, not registered", function()
  -- Nothing was ever told to us. Neither field may be optimistic.
  local r = HB.rows({ [1] = "toggle the training menu" }, nil)
  eq(#r, 1)
  eq(r[1].reachable, false)
  eq(r[1].registered, false)
end)

H.test("hotkey-bindings: rows of a non-table action set is empty", function()
  eq(#HB.rows(nil, {}), 0)
end)

-- --- available / query ----------------------------------------------------

H.test("hotkey-bindings: available is false without the binding", function()
  local saved = input
  input = { registerhotkey = function() end }   -- an older fbneo build
  local got = HB.available()
  input = saved
  eq(got, false)
end)

H.test("hotkey-bindings: query reports the missing binding rather than an empty set", function()
  local saved = input
  input = { registerhotkey = function() end }
  local infos, reason = HB.query()
  input = saved
  eq(infos, nil)
  ok(reason and reason:find("gethotkeys"), "reason must name the missing binding")
end)

H.test("hotkey-bindings: query returns what the emulator reported", function()
  local saved = input
  input = { gethotkeys = function() return { info({ slot = 1 }) } end }
  local infos, reason = HB.query()
  input = saved
  eq(reason, nil)
  eq(type(infos), "table")
  eq(infos[1].slot, 1)
end)
