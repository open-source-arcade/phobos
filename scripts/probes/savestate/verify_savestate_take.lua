--[[
  verify_savestate_take -- does a savestate actually CARRY the take that was
  recorded against it, and does it come back as the same rows?

  ---------------------------------------------------------------------------
  WHY A PROBE, given savestate_take_spec is green at 24/0 and every one of its
  checks was perturbed.

  The spec proves the codec, the six statuses and the store against a stubbed
  `macro` and a stubbed `savestate`. It cannot prove the thing that was actually
  broken for the whole life of this repo, because the broken part was the
  EMULATOR SEAM, and an offline spec passes with nothing wired at all -- which
  is precisely the state the seam was in.

  `[ROM/source, read 2026-08-08]` What it was: scripts/hooks/savestate.lua's
  registerSave called the vendor macro module and DID NOT RETURN IT. FBNeo
  builds the sidecar purely from that callback's return values
  (luasav.cpp:650-673); with an empty stack `LuaSaveData::SaveRecord` finds
  `cur->size <= 0`, deletes the record (luasav.cpp:480), and `luasav_save` then
  `unlink()`s the `.luasav` outright (lua_savestate.cpp:47-65). Not an empty
  sidecar -- no sidecar. The `a .luasav sidecar was written` check below is
  the direct witness: the file exists.

  The path this run exercises end to end is real emulator plumbing:
  `savestate.save(path)` reaches `luasav_save` through BurnStateSave
  (src/burner/state.cpp:586) and `savestate.load(path)` reaches `luasav_load`
  through BurnStateLoad, but ONLY on a load that actually happened
  (state.cpp:299-305). Nothing about that is stubbable.

  ---------------------------------------------------------------------------
  RUN IT (the whole line; `--alongside` is not optional -- without it the
  harness tears down every instance of this checkout on every display,
  including the game you have open. phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/savestate/verify_savestate_take.lua \
      --log verify_savestate_take.log \
      --marker VERIFY_SAVESTATE_TAKE_DONE --timeout 240

  The `--log` is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it, so the log lands at
  scripts/probes/savestate/verify_savestate_take.log.

  ---------------------------------------------------------------------------
  WHAT A PASS LOOKS LIKE, specifically enough that a wrong result is
  recognisable as one.

      SUMMARY: 16 passed, 0 failed

  and these lines, which are the evidence rather than decoration:

      # mode: FULL WIRING   (or: DATA PATH ONLY -- see below)
      # recorded 60 rows, 24 of them with an input pressed
      # sidecar: scripts/probes/savestate/take_probe.fs.luasav is NNN bytes
      # loaded back: present, 60 rows, base_frame F
      # rows compared: 60 of 60 identical, 0 differing
      # anchor at save time: D of T bytes differed
      # empty control: status `none`

  (16 rather than 18 because two pairs of checks are mutually exclusive: the
  timing check and the empty control each have a failing branch for when their
  precondition is missing, so exactly one of each pair runs.)

  THE NON-VACUITY LINE IS THE SECOND ONE. `24 of them with an input pressed`
  must be >= 10. A take of sixty all-neutral rows passes "the rows match" by
  saying nothing at all -- every row is `dir 5, no buttons` on both sides, so a
  codec that dropped every field would still compare equal. The check named
  `NON-VACUITY: at least N recorded rows carry an input` fails on that, and it
  is the one most worth having: a probe that presses nothing looks exactly like
  a probe that works. `[MEASURED, CLAUDE.md]` a probe that
  pressed `"hp P2"` ran to completion, passed its neutral control and reported
  zero exchanges, because `joypad.set` had pressed nothing for 180 frames. So
  the key names come from `run.keys` and are never invented here.

  FOUR KINDS OF WRONG, and what each looks like:

    * `# sidecar: ... MISSING` and `a .luasav sidecar was written` red
        -> registerSave returned nothing again, or threw. A raise is the nasty
           one: FBNeo nils the callback out of the registry for the rest of the
           session (luasav.cpp:657-659) with only a stderr line, so every LATER
           savestate in the same run silently carries nothing too. If the
           sidecar check passes and `the loaded savestate reports a take`
           fails, suspect exactly that.
    * `# loaded back: none` with `the loaded savestate reports a take` red
        -> the sidecar was written but the payload was not found in it. Either
           the magic did not survive serialization or `find` is looking at the
           wrong position -- it must not care about position, because legacy
           MacroLua contributes five values ahead of ours when it is running.
    * `rows compared: 60 of 60 identical` but the NON-VACUITY check red
        -> the take is all neutral. The comparison proved nothing; fix the
           driving, not the codec.
    * `# empty control: status `present`` and the empty control red
        -> THE MOST IMPORTANT FAILURE HERE. It means a savestate with no take
           reported one, which is absence being read as a claim. `none`,
           `empty` and `unknown` are three different facts and the empty
           control is what keeps them apart on live plumbing, not in a stub.

  ---------------------------------------------------------------------------
  TWO MODES, AND THE RUN SAYS WHICH ONE IT IS IN.

  FULL WIRING -- `require 'scripts.hooks.savestate'` succeeded, so the probe
  registers the REAL SavestateHooks.registerSave/registerLoad and the load path
  runs through scripts/core/machine-jump.lua and the policy's `savestate take`
  entry, exactly as it does in the training stack.

  DATA PATH ONLY -- that require failed (it pulls in the whole training stack:
  config, gameState, the legacy script, hitboxes), so the probe registers
  TakeLive.capture directly and calls TakeLive.adopt_from_slot itself. Every
  check below still runs and still means what it says; what is NOT covered in
  this mode is that the policy entry is attached and fires. That half is
  covered offline by savestate_take_spec and machine_jump_spec.

  `[OPEN]` Whichever mode this reports, THE IN-APP PATH HAS NOT BEEN OBSERVED:
  a human saving and loading with a hotkey while the training stack runs. That
  needs `lemalta --display :1 training vsavj --alongside`, a recorded macro, a
  save, and a load. It is the one thing neither this probe nor any spec covers.

  ---------------------------------------------------------------------------
  WHAT THIS RUN DELIBERATELY DOES NOT DO.

  IT DOES NOT REPLAY THE TAKE. Feeding the pad needs an arbiter that does not
  exist -- scripts/hooks/register-before.lua:132 is an if/else that cannot
  express a third writer -- and that is the `input arbitration` thread,
  deliberately not started. Loading and showing a take is safe; replaying it is
  not, and this probe stops at showing.

  IT DOES NOT CALIBRATE THE ANCHOR THRESHOLD. The anchor check records
  `macro.anchor_diff()` and asserts only that the comparison HAPPENED, not that
  the number is small. The binding's own doc is explicit that a bare nonzero
  result proves nothing on its own -- the frame's pre-step work perturbs bytes
  on both sides -- so turning the count into a verdict needs a recording-side
  control this probe does not run. That stays `[OPEN]` in
  scripts/state/savestate-take.lua's anchor_note().
]]

local Dev       = require 'scripts.dev.harness'
local Puppet    = require 'scripts.dev.puppet'
local MacroTake = require 'scripts.state.macro-take'
local TakeLive  = require 'scripts.state.savestate-take-live'

local FRAMES     = 60
local MIN_ACTIVE = 10          -- the non-vacuity floor; see the header

local run = Dev.begin{
  title = "a savestate carries the take recorded against it",
  log = "verify_savestate_take.log", marker = "VERIFY_SAVESTATE_TAKE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true, inputs = true },
}
if not run then return end
local log, keys = run.log, run.keys

----------------------------------------------------------------------------
-- The bindings, and the mode this run is in.
----------------------------------------------------------------------------

local have = type(macro) == "table" and type(macro.record_frames) == "function"
         and type(macro.get_row) == "function"
         and type(savestate) == "table" and type(savestate.save) == "function"
         and type(savestate.load) == "function"
Dev.check(run, have,
  "the macro and savestate bindings this probe needs all exist")
if not have then Dev.finish(run); return end

Dev.check(run, type(keys) == "table" and type(keys.lp) == "string",
  "Dev.begin discovered a joypad key name for LP -- never invent one, a probe "
  .. "pressing nothing passes every later check by saying nothing")
if not (keys and keys.lp) then Dev.finish(run); return end

-- FULL WIRING if the training stack loads, DATA PATH ONLY if it does not.
local mode, Hooks = "DATA PATH ONLY", nil
local ok_hooks, mod = pcall(require, 'scripts.hooks.savestate')
if ok_hooks and type(mod) == "table" and type(mod.registerSave) == "function" then
  mode, Hooks = "FULL WIRING", mod
end
log(("# mode: %s"):format(mode))

if Hooks then
  savestate.registersave(Hooks.registerSave)
  savestate.registerload(Hooks.registerLoad)
else
  savestate.registersave(function() return TakeLive.capture() end)
end

----------------------------------------------------------------------------
-- Record a take with REAL inputs in it.
----------------------------------------------------------------------------

-- Declare the regime before arming, so the take is keyed and the timing check
-- has something to compare. MacroTiming.publish does this every frame in the app.
if macro.set_timing_key then macro.set_timing_key(1) end

local take, arm_err = Puppet.arm(FRAMES)
Dev.check(run, take ~= nil,
  "the recording armed: " .. tostring(arm_err or "ok"))
if not take then Dev.finish(run); return end

-- 4 frames on, 6 off, repeating -- alternating rather than held, because a held
-- button records one identical row after another and would make a weaker
-- witness that the rows track the frame they were pressed on.
local budget, n, pressed = FRAMES + MacroTake.ARM_TIMEOUT_FRAMES + 60, 0, 0
while n < budget do
  n = n + 1
  local press = (take.state == "recording") and ((n % 10) < 4)
  if press then pressed = pressed + 1 end
  pcall(joypad.set, press and { [keys.lp] = true } or {})
  emu.frameadvance()
  Puppet.poll(take)
  Dev.hold(run)
  if take.state == "done" or take.state == "failed" then break end
end
pcall(joypad.set, {})

Dev.check(run, take.state == "done",
  ("the take ran to completion (state %s%s)")
    :format(tostring(take.state), take.reason and (": " .. take.reason) or ""))

local rows_before = macro.row_count() or 0
local snapshot = {}
for i = 0, rows_before - 1 do snapshot[i + 1] = macro.get_row(i) end

-- How many recorded rows actually hold an input. THE NON-VACUITY MEASURE.
local function active_rows(rows)
  local a = 0
  for i = 1, #rows do
    local r = rows[i] or {}
    local function live(p)
      p = p or {}
      if (p.dir or 5) ~= 5 then return true end
      for b = 1, 6 do if (p.buttons or {})[b] then return true end end
      return false
    end
    if live(r.p1) or live(r.p2) then a = a + 1 end
  end
  return a
end
local active = active_rows(snapshot)
log(("# recorded %d rows, %d of them with an input pressed (%d frames driven)")
  :format(rows_before, active, pressed))

local base_before = macro.base_frame and macro.base_frame() or nil
local adiff_n, adiff_first, adiff_total
if macro.anchor_diff then adiff_n, adiff_first, adiff_total = macro.anchor_diff() end

----------------------------------------------------------------------------
-- Write the savestate, and prove the sidecar exists.
----------------------------------------------------------------------------

local path = "take_probe.fs"          -- beside this script; FBNeo chdir()s here
local saved, sdetail = Dev.save_state_file(path)
Dev.check(run, saved, "the savestate was written and re-read as one: "
  .. tostring(sdetail))

-- THE DIRECT WITNESS that this change did anything at all. Before it, this file
-- was unlink()ed on every save.
local sidecar_bytes = nil
do
  local fh = io.open(path .. ".luasav", "rb")
  if fh then sidecar_bytes = fh:seek("end"); fh:close() end
end
log(("# sidecar: %s.luasav is %s")
  :format(path, sidecar_bytes and (sidecar_bytes .. " bytes") or "MISSING"))
Dev.check(run, sidecar_bytes ~= nil and sidecar_bytes > 0,
  "a .luasav sidecar was written beside the savestate -- before this change "
  .. "luasav_save unlink()ed it, because registerSave returned nothing")

Dev.check(run, active >= MIN_ACTIVE,
  ("NON-VACUITY: at least %d recorded rows carry an input (got %d). A take of "
   .. "all-neutral rows passes the row comparison by saying nothing")
    :format(MIN_ACTIVE, active))

----------------------------------------------------------------------------
-- Clear the macro, load the savestate, and see what came back.
----------------------------------------------------------------------------

-- CLEAR FIRST, or reading the rows back proves nothing: they would still be
-- sitting in the live macro and the comparison would be against itself.
macro.new()
Dev.check(run, (macro.row_count() or 0) == 0,
  "the live macro was cleared, so anything read back came from the savestate "
  .. "and not from what was still open")

local lok, lerr = savestate.load(path)
Dev.check(run, lok ~= false, "the savestate loaded: " .. tostring(lerr or "ok"))

-- In FULL WIRING the load already ran the policy. Otherwise, do the read here.
if not Hooks then TakeLive.adopt_from_slot(path) end

local cur = TakeLive.current()
log(("# loaded back: %s, %d rows, base_frame %s")
  :format(tostring(cur.status), cur.count or 0, tostring(cur.base_frame)))
log("# headline: " .. tostring(cur.headline))

Dev.check(run, cur.status == "present",
  ("the loaded savestate reports a take (status %s, expected `present`)")
    :format(tostring(cur.status)))
Dev.check(run, (cur.count or 0) == rows_before,
  ("the row count survived: %d back, %d recorded")
    :format(cur.count or 0, rows_before))

----------------------------------------------------------------------------
-- Every row, field for field.
----------------------------------------------------------------------------

local function row_eq(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  if (a.drawn and true or false) ~= (b.drawn and true or false) then return false end
  for _, side in ipairs({ "p1", "p2" }) do
    local x, y = a[side] or {}, b[side] or {}
    if (x.dir or 5) ~= (y.dir or 5) then return false end
    if (x.open and true or false) ~= (y.open and true or false) then return false end
    for i = 1, 6 do
      if ((x.buttons or {})[i] and true or false)
         ~= ((y.buttons or {})[i] and true or false) then return false end
    end
  end
  return true
end

local identical, first_bad = 0, nil
for i = 1, rows_before do
  if row_eq(TakeLive.row(i - 1), snapshot[i]) then identical = identical + 1
  elseif not first_bad then first_bad = i - 1 end
end
log(("# rows compared: %d of %d identical, %d differing%s")
  :format(identical, rows_before, rows_before - identical,
          first_bad and (" (first at row " .. first_bad .. ")") or ""))
Dev.check(run, rows_before > 0 and identical == rows_before,
  "every recorded row came back field for field -- both dirs, all twelve "
  .. "buttons, both open flags and drawn")

Dev.check(run, cur.base_frame == base_before,
  ("the join key survived: base_frame %s back, %s recorded. macro-take.lua "
   .. "matches row r to samples at base + r; without it the rows cannot be "
   .. "lined up against any observation at all")
    :format(tostring(cur.base_frame), tostring(base_before)))

----------------------------------------------------------------------------
-- The anchor comparison, reported and not judged.
----------------------------------------------------------------------------

log(("# anchor at save time: %s of %s bytes differed (first at %s)")
  :format(tostring(adiff_n), tostring(adiff_total), tostring(adiff_first)))
log("# anchor note: " .. tostring(cur.anchor_note))
Dev.check(run, (adiff_n == nil) == (cur.anchor.comparable == false),
  "the anchor comparison travelled with the take: it is `comparable` exactly "
  .. "when macro.anchor_diff() answered at save time. THE THRESHOLD IS NOT "
  .. "ASSERTED -- a bare nonzero diff proves nothing without a control run")

----------------------------------------------------------------------------
-- The timing regime, live.
----------------------------------------------------------------------------

log(("# timing: take key %s, live key %s")
  :format(tostring(cur.timing.key), tostring(cur.timing.live)))
if macro.set_timing_key then
  macro.set_timing_key(9)                 -- the machine changes regime
  local after = TakeLive.current()
  Dev.check(run, after.timing.mismatch ~= nil,
    "changing the machine's timing regime AFTER the load is reported -- the "
    .. "mismatch is recomputed on every read, so a take that agreed when it "
    .. "arrived cannot go on silently reading as a match")
  log("# timing mismatch: " .. tostring(after.timing.mismatch))
  macro.set_timing_key(1)
else
  Dev.check(run, false, "macro.set_timing_key is missing, so the regime check "
    .. "could not run -- this is a gap, not a pass")
end

----------------------------------------------------------------------------
-- THE CONTROL: a savestate with no take must say `none`.
----------------------------------------------------------------------------

-- Absence must not read as a claim, and this is the live half of that. Without
-- it every check above would still pass if the store simply never cleared.
macro.new()
local empty_path = "take_probe_empty.fs"
local eok = Dev.save_state_file(empty_path)
if eok then
  local ehandle = io.open(empty_path .. ".luasav", "rb")
  local ebytes = nil
  if ehandle then ebytes = ehandle:seek("end"); ehandle:close() end
  log(("# empty control: sidecar is %s")
    :format(ebytes and (ebytes .. " bytes") or "absent, as it should be"))
  savestate.load(empty_path)
  if not Hooks then TakeLive.adopt_from_slot(empty_path) end
  local e = TakeLive.current()
  log(("# empty control: status `%s` -- %s")
    :format(tostring(e.status), tostring(e.headline)))
  Dev.check(run, e.status == "none",
    ("a savestate saved with no macro open reports `none`, not `present` and "
     .. "not `empty` (got `%s`). This is the check that stops the previous "
     .. "take staying on screen belonging to a state that is no longer loaded")
      :format(tostring(e.status)))
else
  Dev.check(run, false,
    "the empty control savestate could not be written, so the most important "
    .. "negative check did not run -- this is a gap, not a pass")
end

pcall(os.remove, path)
pcall(os.remove, path .. ".luasav")
pcall(os.remove, empty_path)
pcall(os.remove, empty_path .. ".luasav")

Dev.finish(run)
