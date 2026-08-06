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
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_savestate_verify.lua \
      --log css_savestate_verify.log --marker CSS_SSVERIFY_DONE --timeout 400

  Log lands at scripts/probes/css/css_savestate_verify.log.

  READ THIS BEFORE RUNNING IT -- THE MANIFEST PATH IS STALE. [OPEN, found
  2026-08-06 by inspection, not by a run] The comment above says cwd is
  dev-scripts/, and it was, when this probe lived there. It now lives at
  scripts/probes/css/, three levels deeper, and scripts/dev/harness.lua's own
  cwd note (search it for "AND THERE IS A THIRD VARIABLE") records both
  candidate cwds: the SCRIPT'S OWN directory at load time, and the CHECKOUT
  ROOT from inside a callback. `Library.open{ dir = "." }` reaches
  dev-scripts/ from neither, and there is no savestate-library.json at the
  checkout root or at scripts/probes/css/. The manifest lives at
  dev-scripts/savestate-library.json. So a run today most likely stops on the
  empty-manifest check below rather than verifying anything -- and that
  failure reads exactly like "the library was never built". Same breakage as
  css_make_savestate.lua; the fix is a depth-resolved dir, not a new literal.

  THE NON-VACUITY CHECK IS THE EMPTY-QUEUE ONE: "manifest has at least one
  entry -- run css_make_savestate.lua first". Without it, a missing manifest
  would produce SUMMARY: 0 passed, 0 failed, and "verified every savestate"
  would be indistinguishable from "verified none". Given the path problem
  above, that is currently the check most likely to fire, and it is doing its
  job when it does.

  FOUR Dev.checks per entry: blob exists on disk, savestate.load succeeded,
  live match 60 frames after load, P1 matches the manifest's char_p1 (through
  the authoritative table, never a hand-written id). The last one is skipped
  for an entry with no char_p1, so the per-entry count can legitimately be 3.
  Each entry has its own 600-frame guard so one bad blob cannot cost the rest
  of the queue.

  EXPECT once the path above is sorted: 4 checks x every entry in
  dev-scripts/savestate-library.json, 0 failed. THAT FILE HAS 16 ENTRIES TODAY
  (checked 2026-08-06), so the current expected total is SUMMARY: 64 passed,
  0 failed -- the 15 baseline states from the css_make_savestate sweep plus
  vsavj_p1_morrigan_midjump.fs (source capture_motion_savestate, char_p1
  Morrigan). Read the count, not the word "passed": it must be 4x the entry
  count, and a smaller multiple of 4 means entries were dropped from the
  queue.

  [MEASURED] dev-scripts/css_savestate_verify.log, 2026-07-27: SUMMARY: 60
  passed, 0 failed over 15 catalogued states -- every blob present, every load
  successful, every one live 60 frames later, every P1 matching its manifest
  name. That log predates both the move and the 16th entry, and it is
  gitignored, so it may not be on your disk.

  NOTE dev-scripts/savestates/ also holds _not_a_savestate.fs, which is NOT
  catalogued. This probe walks the MANIFEST, not the directory, so that file
  is correctly never touched -- if it ever appears in the log, the manifest
  has been polluted.

  FAIL LOOKS LIKE: "X.fs: P1 is Y (manifest says Z)" -- the blob and the
  catalog disagree, and every measurement anyone took from that state is
  suspect; "X.fs: blob exists on disk" failing, which is a manifest entry
  whose file was deleted or renamed; or "X.fs: reached a live match within 600
  frames", which means the state loads onto a menu or CSS phase rather than a
  running match and is unusable as a probe fixture. Entries that pass are
  stamped last_verified in the manifest, so a run that changes no
  last_verified stamp verified nothing regardless of what the SUMMARY says.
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
