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

  RUN:
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_make_savestate.lua \
      --log css_make_savestate.log --marker CSS_SAVE_DONE --timeout 400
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

-- The emulator chdir()s to this script's directory, so "." is
-- dev-scripts/ -- the directory that owns savestates/ and the manifest.
local lib = Library.open{ dir = "." }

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
      local path = "savestates/" .. file
      local okSave = pcall(savestate.save, path)
      Dev.check(run, okSave, ("%s: saved %s"):format(c.name, path))
      if okSave then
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
