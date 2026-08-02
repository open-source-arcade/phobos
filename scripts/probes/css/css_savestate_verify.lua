--[[
  Round-trip verify EVERY savestate the manifest catalogs.

  css_make_savestate.lua verified each character before SAVING; this
  loads every file back fresh and checks what a consumer will actually
  get: the state loads, a live match is running 60 frames later, and --
  when the manifest entry names a P1 character -- that character is the
  one loaded (through the authoritative table, never a hand-written id).
  Entries that pass are stamped last_verified in the manifest, so the
  catalog itself records when each state was last proven good.

  Queue semantics: one bad state must not cost the rest -- each entry
  gets its own checks and a 600-frame guard, then the queue moves on.

  RUN:
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_savestate_verify.lua \
      --log css_savestate_verify.log --marker CSS_SSVERIFY_DONE --timeout 400
]]

local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'
local Library   = require 'scripts.savestate.library'

local SETTLE = 60        -- frames after load before judging the state
local ENTRY_GUARD = 600  -- hard per-entry frame budget

local run = Dev.begin{
  title = "round-trip verify every manifest savestate",
  log = "css_savestate_verify.log",
  marker = "CSS_SSVERIFY_DONE",
  require = { in_match = true },
}
if not run then return end
local log = run.log

-- cwd is dev-scripts/ (the emulator chdir()s to the script's directory).
local lib = Library.open{ dir = "." }
local queue = lib:entries()

if #queue == 0 then
  Dev.check(run, false, "manifest has at least one entry -- run css_make_savestate.lua first")
  Dev.finish(run)
  return
end
log(("# %d catalogued state(s) to verify"):format(#queue))

local qi = 0
local mode, mframe = "next", 0

emu.registerafter(function()
  run.frame = run.frame + 1
  mframe = mframe + 1

  if mode == "next" then
    qi = qi + 1
    if qi > #queue then
      Dev.finish(run)
      emu.registerafter(nil)
      return
    end
    local item = queue[qi]
    log(("# [%d/%d] %s"):format(qi, #queue, item.file))
    if Dev.check(run, lib:probe_exists(item.file),
        item.file .. ": blob exists on disk") then
      local okLoad = pcall(savestate.load, lib:state_path(item.file))
      if Dev.check(run, okLoad, item.file .. ": savestate.load succeeded") then
        mode, mframe = "settle", 0
      end
    end
    return
  end

  if mode == "settle" then
    -- One two-exit check: judge as soon as the state is demonstrably a
    -- running match (>= SETTLE frames old), or fail it when the guard
    -- expires -- e.g. a state that loads onto a menu/CSS phase never
    -- goes live, and must not stall the rest of the queue.
    local item = queue[qi]
    if mframe >= SETTLE and GamePhase.in_match(1) then
      local good = Dev.check(run, mframe < ENTRY_GUARD,
        ("%s: live match %d frames after load"):format(item.file, mframe))
      if item.entry.char_p1 then
        local who = Dev.character(1)
        good = Dev.check(run, who == item.entry.char_p1.name,
          ("%s: P1 is %s (manifest says %s)"):format(
            item.file, tostring(who), item.entry.char_p1.name)) and good
      end
      if good then
        lib:touch_verified(item.file)
      end
      mode = "next"
    elseif mframe >= ENTRY_GUARD then
      Dev.check(run, false,
        ("%s: reached a live match within %d frames"):format(item.file, ENTRY_GUARD))
      mode = "next"
    end
    return
  end
end)
