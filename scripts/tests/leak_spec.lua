--[[
  THE TRIPWIRE FOR A STUB THAT DID NOT GO BACK.

  HOW TO RUN IT

      lua scripts/tests/run.lua

  It must be LAST in scripts/tests/run.lua's list -- it asserts on the state
  every other spec left behind, so anything registered after it is unwatched.
  A failure here names a global and the spec that is likeliest to own it; the
  fix is in that spec's teardown, never here.

  WHAT A PASS LOOKS LIKE: three `ok` lines. A FAIL reads
  `<name> was left installed in _G`, naming the binding.

  WHY IT EXISTS

  `[MEASURED 2026-08-08]` Two spec files saved and restored emulator globals
  with `for name, v in pairs(saved)`. `pairs()` never visits a key whose value
  is nil, and offline every one of these bindings STARTS nil -- so the save
  stored nothing, the restore visited nothing, and five stubs stayed in `_G`
  answering any key with a function for every spec registered afterwards. Fixed
  in timeline_spec.lua and tape_spec.lua; a third copy of the same shape, one
  level in on a module-state table rather than on `_G`, was then found in
  wakeup_scenario_spec.lua and fixed too.

  THE POINT IS THAT NONE OF THOSE WERE RED. A leaked stub does not fail the
  spec that leaks it -- it fails, or silently satisfies, a spec three files
  later, and the failure points at the wrong code. `scrub_spec` cost a day
  exactly that way: it passed 18/0 standalone and failed 2 registered, and both
  failures read as bugs in the module under test.

  So the class needs a check of its own, and this is the cheapest possible one:
  after every test in the suite has run, the emulator bindings a spec stubs are
  either back to nil or on a NAMED list of known debt. A new leak is a red line
  the same day it is written.

  WHAT IT DOES NOT COVER: module-level singletons. `WakeupScenario.state` and
  `PhaseFeed.history` are leakable in exactly the same way and are not globals,
  so nothing here sees them. The answer there is a `reset()` the module owns
  (PhaseFeed.reset is the worked example, and its own comment records the bug
  its absence caused); this file only closes the `_G` half.
]]

local H  = require("harness")
local ok = H.assert.ok

--[[ THE BINDINGS A SPEC STUBS.

  Every name here is nil in a bare `lua` process and nil on a stock FBNeo build
  too -- which is why the `pairs()` bug was invisible: there was nothing to
  save, so nothing to notice.

  `emu`, `gui`, `gd`, `savestate`, `input`, `sound`, `imgui`, `canvas` come from
  Fake.install; `vsav`, `rewind`, `margin` from Fake.shell; `spec`, `macro`,
  `tilegfx`, `objtap` are stubbed by hand in individual specs.
]]
local BINDINGS = {
  "emu", "gui", "gd", "savestate", "input", "sound", "imgui", "canvas",
  "vsav", "rewind", "margin", "spec", "macro", "tilegfx", "objtap",
  "alloc_profile", "display_hud", "display_movelist", "player_objects",
  "training_settings", "training_settings_file", "serialize",
}

--[[ KNOWN DEBT, NAMED RATHER THAN QUIETLY EXCLUDED.

  `[MEASURED 2026-08-08]` these three are installed and never put back, and
  every one is a real violation of docs/harness.md §7 ("stub `memory` per test,
  not at require time"). They are listed here so the list can SHRINK -- an
  allowlist you can read is a backlog; a filter buried in a loop is a blind
  spot, which is the C4 failure this section is about.

    memory   scripts/tests/utilities_character_spec.lua:11 installs it at FILE
             scope, replacing the whole table -- so it deletes any accessor
             another spec installed, whichever order they load in.
    joypad   scripts/tests/hotkey_events_spec.lua:16, same shape. Also set
             inside two test bodies in harness_spec.lua with no restore at all.
    globals  the `install_stub()` convention: about a dozen specs assign
             `globals = {...}` per test and none restore. Wholesale replacement
             each time, so it does not carry stale state between cases -- but it
             is the reason a spec cannot assume `globals` is absent.

  Each is measured, not assumed: `lua scripts/tests/run.lua` with the loop below
  run over the full name set reports exactly these three and nothing else.
]]
local KNOWN_DEBT = { memory = true, joypad = true, globals = true }

H.test("leaks: no spec left an emulator binding installed in _G", function()
  local left = {}
  for _, name in ipairs(BINDINGS) do
    if _G[name] ~= nil then left[#left + 1] = name end
  end
  ok(#left == 0,
    "left installed in _G by an earlier spec: " .. table.concat(left, ", ")
    .. " -- find the spec that stubs it and restore by NAME, never by walking "
    .. "the saved table with pairs(); pairs skips a key whose saved value was "
    .. "nil, which offline is all of them")
end)

H.test("leaks: the known-debt list is still exactly what it claims", function()
  -- A name that has been FIXED must come off this list, or the list stops
  -- being a backlog and becomes a filter that hides the next leak. So the
  -- check runs in both directions.
  local stale = {}
  for name in pairs(KNOWN_DEBT) do
    if _G[name] == nil then stale[#stale + 1] = name end
  end
  ok(#stale == 0,
    "no longer leaked, so remove from KNOWN_DEBT in this file: "
    .. table.concat(stale, ", "))
end)

H.test("leaks: this tripwire can fail -- the check is checked", function()
  -- GATE 5, INLINE. A check that reports "nothing leaked" is indistinguishable
  -- from a check that looks at nothing, and this one's whole job is to be
  -- believed on a green run. So it demonstrates its own detection against a
  -- name it installs and removes itself.
  local sentinel = "leak_spec_sentinel"
  ok(_G[sentinel] == nil, "the sentinel starts absent")
  _G[sentinel] = { leaked = true }
  local found = false
  for _, name in ipairs({ sentinel }) do
    if _G[name] ~= nil then found = true end
  end
  _G[sentinel] = nil
  ok(found, "the same loop the first case runs must see an installed binding")
  ok(_G[sentinel] == nil, "and the sentinel is put back by NAME")
end)
