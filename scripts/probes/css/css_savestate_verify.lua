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

  THE MANIFEST PATH WAS STALE UNTIL 2026-08-06. [MEASURED 2026-08-06 by
  inspection and by `ls`; not by a run]

  `Library.open{ dir = "." }` was written when this probe lived in dev-scripts/.
  It now lives at scripts/probes/css/, three levels deeper, and "." is the
  SCRIPT'S OWN directory at load time and the CHECKOUT ROOT inside a callback
  (scripts/dev/harness.lua, "AND THERE IS A THIRD VARIABLE") -- neither of which
  is dev-scripts/. There is no savestate-library.json at scripts/probes/css/ or
  at the checkout root; the manifest lives at dev-scripts/savestate-library.json,
  16 entries, on disk today.

  Lib:load() answers a missing manifest with a fresh EMPTY one by design (first
  run has no file yet), so a run in that state would have stopped on the
  empty-queue check below and reported "manifest has at least one entry -- run
  css_make_savestate.lua first". THAT IS THE EXPENSIVE PART: the failure reads
  exactly like "the library was never built", when the library was built, is
  intact, and was simply being looked for in the wrong place. Anyone acting on
  it would have re-run the 8,600-frame sweep to fix nothing.

  Fixed by passing the RESOLVER, `Dev.library_dir`, rather than a literal --
  the same fix as css_make_savestate.lua, and a function rather than a string
  because this probe reads the manifest at LOAD time and stamps last_verified
  into it from a CALLBACK, so a dir resolved once is wrong for half the run.

  THE NON-VACUITY CHECK IS THE EMPTY-QUEUE ONE: "manifest has at least one
  entry -- run css_make_savestate.lua first". Without it, a missing manifest
  would produce SUMMARY: 0 passed, 0 failed, and "verified every savestate"
  would be indistinguishable from "verified none". It did its job -- it is the
  reason the breakage above was visible at all rather than silent.

  FOUR Dev.checks per entry: blob exists on disk, savestate.load succeeded,
  live match 60 frames after load, P1 matches the manifest's char_p1 (through
  the authoritative table, never a hand-written id). The last one is skipped
  for an entry with no char_p1, so the per-entry count can legitimately be 3.
  Each entry has its own 600-frame guard so one bad blob cannot cost the rest
  of the queue.

  EXPECT: 4 checks x every entry in dev-scripts/savestate-library.json, 0
  failed. THAT FILE HAS 16 ENTRIES TODAY (checked 2026-08-06), so the current
  expected total is SUMMARY: 64 passed, 0 failed -- the 15 baseline states from
  the css_make_savestate sweep plus vsavj_p1_morrigan_midjump.fs (source
  capture_motion_savestate, char_p1 Morrigan). Read the count, not the word
  "passed": it must be 4x the entry count, and a smaller multiple of 4 means
  entries were dropped from the queue.

  [MEASURED] dev-scripts/css_savestate_verify.log, 2026-07-27: SUMMARY: 60
  passed, 0 failed over 15 catalogued states -- every blob present, every load
  successful, every one live 60 frames later, every P1 matching its manifest
  name.

  THAT LOG IS STILL GOOD, and it is the one committed number here that survives.
  It predates the move, so it was produced when "." genuinely WAS dev-scripts/ --
  it read the real manifest and the real blobs, both of which are on disk today
  with that date. It is not evidence about the broken path, because the broken
  path had not been created yet, and nothing in between could have got past the
  empty-queue check. It also predates the 16th entry, so 60 and not 64 is
  correct FOR THAT DATE and is not a dropped entry. The log is gitignored, so it
  may not be on your disk.

  UNRUN SINCE THE FIX. 64 is arithmetic (4 checks x 16 manifest entries), not a
  measurement -- this session could not launch the emulator. `[OPEN]`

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

-- Resolve ONCE here just to fail cleanly -- Lib:base() raises when the resolver
-- finds nothing, and a raise inside emu.registerafter leaves no SUMMARY and no
-- marker, which lemalta reports as a hang after the full timeout.
if not Dev.library_dir() then
  Dev.check(run, false, "found dev-scripts/savestate-library.json (else set VSAV_LIBRARY_DIR)")
  Dev.finish(run)
  return
end

-- THE RESOLVER, NOT ITS RESULT. Dev.library_dir probes for
-- savestate-library.json at every depth; passing the function means the
-- manifest read here (cwd = this script's directory) and the touch_verified
-- writes from the callback (cwd = the checkout root) each resolve for their own
-- cwd. This used to be `dir = "."`, which was neither. See header.
local lib = Library.open{ dir = Dev.library_dir }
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
