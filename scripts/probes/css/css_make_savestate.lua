--[[
  Build a savestate library: one live-match savestate per roster character
  (P1 = that character, P2 = Morrigan -- the default P2 cursor position, so
  P2 costs zero taps every round).

  Selection is done by the PRODUCTION driver (scripts/state/char-select.lua,
  the module behind the training menu's Matchup category), requested and
  ticked exactly the way hooks/register-after.lua does -- so a full sweep is
  also a 15-round stress test of that feature. Per character: request,
  drive to the match, verify who actually loaded through the authoritative
  table, and only then savestate.save -- a savestate named for the wrong
  fighter is worse than none, since everything downstream trusts the name.

  Output: savestates/vsavj_p1_<char>.fs beside this script, and a
  manifest entry per state in savestate-library.json (the committed
  catalog scripts/savestate/library.lua owns -- the blobs are
  regenerable by this sweep, the names/tags in the manifest are not).
  Verify the library afterwards with css_savestate_verify.lua.

  CSS_SAVESTATE_CHARS="Morrigan, Q-Bee" restricts the sweep (comma list,
  same forgiving name matching as CSS_MATCHUP). Default: all 15.

  CSS_SAVESTATE_CHARS format, exactly: a comma-separated list of names,
  matched after lowercasing and stripping every non-alphanumeric character, so
  "qbee", "Q-Bee" and "q bee" all hit the same fighter and spaces around the
  commas are free. Unset means all 15. A name that matches nothing is dropped
  SILENTLY; only an empty result is reported, as the "CSS_SAVESTATE_CHARS
  matched at least one character" failure. Random Select (0x0B) is excluded by
  the roster loop, and the hidden characters are outside it by construction --
  the loop bound is 0x0F, while Dark Gallon is 0x12 and Oboro is 0x18
  (game_memory.character_names), so neither can ever enter a sweep.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_make_savestate.lua \
      --log css_make_savestate.log --marker CSS_SAVE_DONE --timeout 400

    # one character, for a quick smoke test of the driver
    CSS_SAVESTATE_CHARS="Q-Bee" lemalta test --alongside \
      --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_make_savestate.lua \
      --log css_make_savestate.log --marker CSS_SAVE_DONE --timeout 400

  Log lands at scripts/probes/css/css_make_savestate.log, the stream beside it
  as css_make_savestate.ndjson.

  THE OUTPUT PATHS WERE STALE UNTIL 2026-08-06, AND THE STALENESS WAS SILENT.
  [MEASURED 2026-08-06 by inspection and by `ls`; not by a run]

  Two separate wrong paths, both dating from the move out of dev-scripts/ into
  scripts/probes/css/, three levels deeper:

    * `Library.open{ dir = "." }` -- "." is the SCRIPT'S OWN directory at load
      time and the CHECKOUT ROOT inside a callback (scripts/dev/harness.lua,
      "AND THERE IS A THIRD VARIABLE"); neither is dev-scripts/. There is no
      savestate-library.json at scripts/probes/css/ or at the checkout root, and
      Lib:load() answers a missing manifest with a fresh EMPTY one by design.
      So the sweep would have catalogued 15 characters into a manifest at
      scripts/probes/css/savestate-library.json that nothing else ever reads,
      while the real catalog at dev-scripts/savestate-library.json stayed on its
      2026-07-27 contents. No error, no warning.

    * `savestate.save("savestates/" .. file)` -- a bare relative path with no
      resolver at all. From the callback cwd that names savestates/ at the
      CHECKOUT ROOT, and `ls` says there is no such directory. savestate.save's
      binding discards BurnStateSave's return value and never raises, so
      `pcall` reports success on a write that never touched the disk, and the
      old `Dev.check(run, okSave, ...)` was reading that pcall status -- a check
      that could not fail, on the write it was named after.

  Fixed by the shared resolver the LOAD side already had: `Dev.library_dir`
  (passed as the FUNCTION, so it re-resolves per call across the cwd boundary)
  and `Dev.save_state_file`, which deletes, saves, then re-opens and reads the
  "FB1 " header back. Same fix as make_pointblank_savestate.lua and
  capture_motion_savestate.lua, which were broken the same way.

  EXPECT: SUMMARY: 45 passed, 0 failed -- and the count is load-bearing, because
  it is exactly THREE checks per character (P1 is X / a fresh blob landed /
  catalogued in the manifest) times 15. Any other total means a round was
  skipped or aborted, so read the number, not the word "passed". Characters run
  in char_id order with Random Select missing from the middle: 0x00..0x0A, then
  0x0C..0x0F.

  THE SWEEP DELETES EACH BLOB BEFORE RE-SAVING IT, which is what makes "a fresh
  blob landed" able to fail -- there is no mtime in stock Lua 5.1, so freshness
  has to be arranged rather than measured, and without it a stale July blob
  reads exactly like a successful save. The cost is that a broken writer
  destroys what it fails to replace, so THE SWEEP ABORTS ON THE FIRST SAVE
  FAILURE: one lost blob, not fifteen. If you see "aborting the sweep" in the
  log, the remaining characters were not attempted and the SUMMARY is a partial
  count by design.

  [MEASURED] dev-scripts/css_make_savestate.log, 2026-07-27: SUMMARY: 45
  passed, 0 failed, all 15 characters, 15 records emitted to
  dev-scripts/css_make_savestate.ndjson.

  THAT LOG IS STILL GOOD, and it is the one committed number here that survives.
  It predates the move, so it was produced when "." genuinely WAS dev-scripts/ --
  the run wrote real blobs to dev-scripts/savestates/ and real entries to
  dev-scripts/savestate-library.json, both of which are on disk today with that
  date. It is not evidence about the broken path, because the broken path had
  not been created yet. Nothing in between could have run correctly, and there
  is no log from in between. (The log is gitignored, so it may not be on your
  disk; the 15 .fs blobs and the manifest are the durable evidence.)

  From the ndjson, a round costs roughly 560-590 emulator frames end to end
  (Bulleta saved at f573, Jedah at f8635), so a full sweep is about 8,600
  frames -- budget the timeout for the whole queue, not for one character.

  UNRUN SINCE THE FIX. The expectations above are structural (three Dev.check
  calls per character, times the roster), not measured by this session, which
  could not launch the emulator. `[OPEN]`

  THE NON-VACUITY CHECK IS "%s: P1 is %s", and it gates the save: nothing is
  written unless the fighter that actually loaded matches the name the file is
  about to carry. That ordering is the point -- a savestate named for the
  wrong fighter is worse than a missing one, because everything downstream
  trusts the name (docs/harness.md, "Every savestate is P1 = the character,
  P2 = Morrigan").

  FAIL LOOKS LIKE: "X: P1 is Y" -- the driver reached a match with the wrong
  fighter, and note that NO file is written for that round, so a partial
  library plus a passing-looking SUMMARY is impossible by construction; "X:
  driver accepted the request" failing, which means the driver was still busy
  from the previous round; "X: driver finished within a minute", which aborts
  the WHOLE sweep on purpose rather than letting fourteen more rounds time out
  one by one; "X: a fresh blob landed at <path>", which is the write itself
  failing and also aborts the sweep -- read the "# on-disk verification:" line
  for the path it could not verify; or a SUMMARY that is a multiple of 3 but
  smaller than 45, which means CSS_SAVESTATE_CHARS was set and you are looking
  at a partial sweep.
]]

local MemoryMap  = require 'scripts.state.memory-map'
local GamePhase  = require 'scripts.state.game-phase'
local Dev        = require 'scripts.dev.harness'
local CharSelect = require 'scripts.state.char-select'
local gameMemory = require 'scripts.utilities.game_memory'
local Library    = require 'scripts.savestate.library'

local P2_ID = 0x05  -- Morrigan: where P2's cursor already starts every round

local function canon(s) return s:lower():gsub("[^%w]", "") end

-- The 15 selectable fighters, id order. Random Select excluded (the
-- driver refuses it anyway); ids past 0x0F (Dark Gallon, Oboro) are not
-- reachable slots on this screen.
local roster = {}
for id = 0x00, 0x0F do
  local name = gameMemory.character_names[id]
  if name and id ~= MemoryMap.CharSelect.RANDOM_SLOT then
    roster[#roster + 1] = { id = id, name = name, file = canon(name) }
  end
end

local filter = os.getenv("CSS_SAVESTATE_CHARS")
if filter then
  local want = {}
  for part in filter:gmatch("[^,]+") do want[canon(part)] = true end
  local kept = {}
  for _, c in ipairs(roster) do
    if want[canon(c.name)] then kept[#kept + 1] = c end
  end
  roster = kept
end

local run = Dev.begin{
  title = ("savestate library sweep: %d character(s)"):format(#roster),
  log = "css_make_savestate.log",
  marker = "CSS_SAVE_DONE",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log = run.log

-- Resolve ONCE here just to fail cleanly. Lib:base() raises when the resolver
-- finds nothing, and a raise inside emu.registerafter is a dead script with no
-- SUMMARY and no marker -- lemalta would sit out the whole timeout and report a
-- hang. Checking at load time turns that into a one-line failure instead.
if not Dev.library_dir() then
  Dev.check(run, false, "found dev-scripts/savestate-library.json (else set VSAV_LIBRARY_DIR)")
  Dev.finish(run)
  return
end

-- THE RESOLVER, NOT ITS RESULT. Dev.library_dir finds the directory that owns
-- savestates/ and the manifest by probing for savestate-library.json at every
-- depth; passing the function means every manifest read and write re-resolves
-- at CALL time, which is required because this file opens the library at load
-- time (cwd = scripts/probes/css/) and writes it from a callback (cwd = the
-- checkout root). This used to be `dir = "."`, which was neither. See header.
local lib = Library.open{ dir = Dev.library_dir }

if #roster == 0 then
  Dev.check(run, false, "CSS_SAVESTATE_CHARS matched at least one character")
  Dev.finish(run)
  return
end

local qi = 0
local mode, mframe = "next", 0

emu.registerafter(function()
  run.frame = run.frame + 1
  mframe = mframe + 1
  CharSelect.tick()

  if mode == "next" then
    qi = qi + 1
    if qi > #roster then
      Dev.finish(run)
      emu.registerafter(nil)
      return
    end
    local c = roster[qi]
    log(("# [%d/%d] %s (slot 0x%02X)"):format(qi, #roster, c.name, c.id))
    if CharSelect.request(c.id, P2_ID) then
      mode, mframe = "driving", 0
    else
      Dev.check(run, false, c.name .. ": driver accepted the request")
    end
    return
  end

  if mode == "driving" then
    if not CharSelect.active() then
      if GamePhase.in_match(1) then
        mode, mframe = "save", 0
      else
        -- Driver gave up (its status says why); record the failure and
        -- move on -- one bad round must not cost the other fourteen.
        Dev.check(run, false, roster[qi].name .. ": reached a match ("
                  .. CharSelect.status() .. ")")
        mode = "next"
      end
    elseif mframe > 3600 then
      -- The driver has its own timeouts; a minute means something is
      -- wedged beyond them. Stop the whole sweep rather than let every
      -- remaining round time out one by one.
      Dev.check(run, false, roster[qi].name .. ": driver finished within a minute")
      Dev.finish(run)
      emu.registerafter(nil)
    end
    return
  end

  if mode == "save" then
    if mframe < 120 then return end   -- let the match settle before freezing it
    local c = roster[qi]
    local who = Dev.character(1)
    if Dev.check(run, who == c.name,
        ("%s: P1 is %s"):format(c.name, tostring(who))) then
      local file = ("vsavj_p1_%s.fs"):format(c.file)
      -- Through the library, so the blob lands beside the manifest that is
      -- about to catalogue it. Was `"savestates/" .. file` -- a bare relative
      -- path naming a directory that does not exist. See header.
      local path = lib:state_path(file)
      -- Deletes, saves, re-opens, checks the FB1 header. pcall's status is
      -- never read: savestate.save does not raise and its binding discards
      -- BurnStateSave's return, so `pcall` said "saved" for writes that went
      -- nowhere -- which is the defect this probe carried.
      local okSave, detail = Dev.save_state_file(path)
      log("# on-disk verification: " .. tostring(detail))
      Dev.check(run, okSave, ("%s: a fresh blob landed at %s"):format(c.name, path))
      if not okSave then
        -- ABORT THE WHOLE SWEEP. save_state_file removes the destination
        -- before writing, so a broken writer destroys every blob it touches.
        -- Stopping at the first failure costs one; carrying on costs fifteen.
        log("# aborting the sweep -- the writer is broken, and continuing would "
            .. "delete the remaining baselines without replacing them")
        Dev.finish(run)
        emu.registerafter(nil)
        return
      end
      do
        -- Catalog what was just saved. overwrite=true: re-running the
        -- baseline sweep legitimately replaces its own earlier entries
        -- (fresh blob, fresh `created`), but user tags/notes added later
        -- live under the same key, so a re-sweep resets those too --
        -- that is the accepted cost of a regenerated baseline.
        local okAdd = lib:add(file, {
          char_p1 = { id = c.id, name = c.name },
          char_p2 = { id = P2_ID, name = gameMemory.character_names[P2_ID] },
          tags = { "baseline" },
          note = "",
          source = "css_make_savestate",
        }, { overwrite = true })
        Dev.check(run, okAdd ~= nil, ("%s: catalogued in the manifest"):format(c.name))
        if run.streams then
          run.streams:emit("savestate.saved", {char = c.name, id = c.id, path = path})
        end
      end
    end
    mode = "next"
    return
  end
end)
