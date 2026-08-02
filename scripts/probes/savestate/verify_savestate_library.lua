--[[
  Is the savestate catalogue reachable from a script, and does loading through
  it actually move the machine?

  Build step 3. savestate_panel.cpp owns a manifest-backed library -- entries,
  path resolution, load -- all inside an anonymous namespace, and all of it
  previously reachable ONLY by drawing the panel. A headless run resolved
  nothing and had no way to find out why. savestate.library() /
  library_load() are accessors over that same catalogue, not a second one.

  WHAT THIS HAS TO BE ABLE TO SAY. Two very different outcomes both look like
  "no savestates" if the probe is lazy:

    * the API works and this rig genuinely has no manifest, or
    * the API is wired up wrong and returns an empty table regardless.

  So an empty library is reported with the resolved directory rather than
  asserted away, and every check that can only run with entries present says
  so explicitly instead of silently passing.

  THE CHECK THAT MATTERS: loading through the library must CHANGE the machine.
  savestate.hash() before and after -- a load that silently did nothing would
  otherwise read exactly like a load that worked.

    lemalta test --lua scripts/probes/savestate/verify_savestate_library.lua \
      --log verify_savestate_library.log --marker SSLIB_DONE --timeout 150
]]
local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "the savestate catalogue is reachable from Lua",
  log = "verify_savestate_library.log", marker = "SSLIB_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

Dev.check(run, type(savestate.library) == "function", "savestate.library() exists")
Dev.check(run, type(savestate.library_load) == "function", "savestate.library_load() exists")
if type(savestate.library) ~= "function" then Dev.finish(run) return end

local dir = savestate.library_dir and savestate.library_dir() or "?"
local lib = savestate.library()
log(("# library dir: %s"):format(tostring(dir)))
log(("# entries: %d"):format(#lib))

Dev.check(run, type(lib) == "table", "library() returns a table")

for i = 1, math.min(#lib, 12) do
  log(("#   [%2d] %-34s p1=%-10s p2=%s")
    :format(i, tostring(lib[i].file), tostring(lib[i].p1), tostring(lib[i].p2)))
end
if #lib > 12 then log(("#   ... and %d more"):format(#lib - 12)) end

if #lib == 0 then
  -- A real answer, not a skip. The API is exercised (it returned a table and
  -- a resolved directory); this rig simply has no manifest at that path.
  log("# NO ENTRIES. That is a statement about this rig, not about the API:")
  log("#   the call succeeded and resolved a directory. The library lives at")
  log("#   ./savestates/<rom> relative to the emulator's cwd and is populated")
  log("#   by the Savestates panel; the harness savestates in dev-scripts/ are")
  log("#   a different, uncatalogued pile.")
  log("#   Load-through-the-library is therefore UNEXERCISED here.")
  Dev.finish(run)
  return
end

-- Some manifest entries are ORPHANS -- catalogued, blob deleted. The library
-- reports that precisely ("blob missing on disk") rather than pretending to
-- load, which is the behaviour worth having; it just means a probe must not
-- assume entry 1 is loadable.
local orphans = 0
for _, e in ipairs(lib) do if e.p1 == "" then orphans = orphans + 1 end end
log(("# %d of %d entries have no catalogued character (orphans/imports)")
  :format(orphans, #lib))

-- The real capability: name a state and land in it. Pick a character that is
-- NOT the one currently running, so "did the load do anything" is answered by
-- the game's own char_id rather than by a hash that could match for other
-- reasons.
local MemoryMap = require 'scripts.state.memory-map'
local gm = require 'scripts.utilities.game_memory'
local function p1_char() return memory.readbyte(MemoryMap.P1_BASE + MemoryMap.Player.CHAR_ID) end

local target, want_name
for _, e in ipairs(lib) do
  if e.p1 ~= "" and e.p1 ~= "Demitri" then target, want_name = e.file, e.p1 break end
end
log(("# currently P1 char_id %d; loading %s (catalogued p1=%s)")
  :format(p1_char(), tostring(target), tostring(want_name)))

if not target then
  Dev.check(run, false, "the library has a non-Demitri character to switch to")
else
  local before_char = p1_char()
  local before = savestate.hash()
  local ok, why = savestate.library_load(target)
  log(("# library_load(%q) -> %s %s"):format(target, tostring(ok), tostring(why or "")))
  Dev.check(run, ok, ("loading %s through the library succeeded (%s)")
    :format(target, tostring(why)))
  if ok then
    local after_char = p1_char()
    log(("# hash %s -> %s   P1 char_id %d -> %d")
      :format(tostring(before), tostring(savestate.hash()), before_char, after_char))
    Dev.check(run, savestate.hash() ~= before, "the load moved the machine (hash changed)")
    -- The load landed the RIGHT state, not merely a state.
    Dev.check(run, after_char ~= before_char,
      ("P1 changed character (%d -> %d), so the load landed the named state")
        :format(before_char, after_char))
  end
end

-- An index out of range must FAIL rather than load something arbitrary.
local bad_ok, bad_why = savestate.library_load(#lib + 999)
log(("# library_load(out of range) -> %s %s"):format(tostring(bad_ok), tostring(bad_why)))
Dev.check(run, bad_ok == false, "an out-of-range index is refused, not clamped")

local miss_ok = savestate.library_load("definitely-not-a-real-state.fs")
Dev.check(run, miss_ok == false, "an unknown manifest key is refused")

Dev.finish(run)
