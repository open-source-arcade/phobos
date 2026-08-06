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

    lemalta test --alongside --lua scripts/probes/savestate/verify_savestate_library.lua \
      --log verify_savestate_library.log --marker SSLIB_DONE --timeout 150

  The log lands beside this script, at
  scripts/probes/savestate/verify_savestate_library.log.

  EXPECT: it depends entirely on whether the rig has a manifest, and the two
  outcomes are five checks apart while BOTH read "0 failed". So read the
  "# entries: N" line before anything else.

    N == 0   SUMMARY: 3 passed, 0 failed, followed by "# NO ENTRIES."
             That is a pass for the API and a NON-RESULT for the capability.
             Only three things ran: savestate.library exists,
             savestate.library_load exists, and library() returned a table.
             Loading through the library -- the thing this probe is named
             for -- did not happen.
    N > 0    SUMMARY: 8 passed, 0 failed. The five extra checks are the load
             succeeding, the hash changing, P1's char_id changing, an
             out-of-range index being refused, and an unknown manifest key
             being refused.

  THERE IS NO NON-VACUITY CHECK, AND THAT IS THE DEFECT TO KNOW ABOUT.
  Nothing asserts #lib > 0, so an empty library produces a clean green
  SUMMARY. It is deliberate -- an empty library is a statement about the rig,
  not about the API -- but it means "3 passed, 0 failed" must never be quoted
  as "the savestate library works". [OPEN]

  ON THIS WORKSTATION TODAY THE EMPTY BRANCH IS WHAT YOU GET.
  fbneo-rr/savestates/vsavj/ holds zero files (checked 2026-08-06), and that
  is the ./savestates/<rom> path the Savestates panel populates. The harness
  savestates under dev-scripts/ are a separate, uncatalogued pile -- the
  probe says so itself, and Harness.state_path reaches the library's copies
  only through its LAST-RESORT root, "savestates/vsavj/savestates/", placed
  after every dev-scripts/ spelling at every depth, an ordering pinned by a
  spec so the canonical store always wins. Nothing in Lua fills the library;
  it is filled by saving states through the panel. [OBSERVED]

  SO THE RUN ACTUALLY WORTH MAKING is one against a populated rig, and its
  pass condition is the two lines the load prints:

    # library_load("<file>") -> true nil
    # hash <A> -> <B>   P1 char_id <a> -> <b>

  with A ~= B and a ~= b. Both halves are load-bearing: the hash alone says
  only that the machine moved, char_id alone says only that it landed a
  named state, and neither says both. The probe deliberately picks a
  non-Demitri entry so the second is answerable at all.

  Also read "# library dir: <path>". On the empty branch it is the only
  evidence distinguishing "the API resolved a directory that happens to be
  empty" from "the API is wired up wrong and returns nothing regardless",
  which is the distinction this probe was written to be able to make.

  FAIL LOOKS LIKE: a hash line whose two values are IDENTICAL with
  "char_id 1 -> 1" under a green "library_load(...) -> true" -- that is
  savestate.load's documented silent no-op (docs/savestate-api-handoff.md,
  "Mystery 3") wearing a success; "library_load(out of range) -> true",
  meaning an index was clamped and the caller loaded something arbitrary;
  or the check "the library has a non-Demitri character to switch to"
  failing, which is not the API breaking -- it is a manifest holding nothing
  but Demitri and orphans, and everything below it proves nothing either way.

  Orphans are expected and are not a failure. "# N of M entries have no
  catalogued character" counts manifest rows whose blob was deleted; the
  library reports those precisely ("blob missing on disk") rather than
  pretending to load them, which is the behaviour worth having.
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
