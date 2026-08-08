--[[
  The timeline recording as a DURABLE store: does a save/load round trip return
  the same bytes, and are the two buffers really independent?

  WHAT THIS IS FOR. `VsavTimelineSaveLastRun()` / `LoadLastRun()` /
  `LoadedGet()` / `LoadedCount()` were implemented in
  fbneo-rr src/burner/vsav_timeline_record.cpp and called by exactly one thing:
  the VSAV Timeline panel's Save/Load buttons, deleted 2026-08-07
  (docs/panel-cannibalisation.md). For a day they were compiled into every build
  and reachable from nothing. They are now bound as `vsav.recordsave()`,
  `vsav.recordload()`, `vsav.loadedcount()` and `vsav.loadedget(i)`
  (fbneo-rr src/burner/lua/lua_vsav.cpp), and this is the check that the binding
  is a binding rather than four functions that return false.

  THE `logs/` DIRECTORY IS PART OF THE COMMAND, NOT AN ACCIDENT. `LastRunPath()`
  is the RELATIVE path `logs/vsav-timeline-lastrun.bin`
  (vsav_timeline_record.cpp:126), resolved against the process working
  directory -- which during a Lua callback is the running SCRIPT's directory,
  because FBNeo chdir()s there. So this probe writes
  scripts/probes/engine/logs/, and if that directory does not exist `fopen`
  fails. It used to return false WITH NO OTHER SYMPTOM, indistinguishable from
  an empty ring; since 2026-08-08 it returns `false, reason` and the reason
  names the directory it tried. `logs/` is gitignored, so it does not survive a
  clone. Hence the mkdir below: it is a prerequisite of the run, not tidying.

      mkdir -p /home/nbee/dev/anita/phobos/scripts/probes/engine/logs

      lemalta test --alongside --lua \
        /home/nbee/dev/anita/phobos/scripts/probes/engine/verify_record_store_roundtrip.lua \
        --log record_store_roundtrip.log --marker RECORD_STORE_DONE --timeout 180

  EXPECT: `SUMMARY: 15 passed, 0 failed`, and the lines that carry the finding
  are not the count -- they are:

    # ring holds N samples after 90 frames of capture
    # saved N samples; loaded N back
    # round trip: N samples compared, 0 differing fields
    # negative control: the comparator DID see a difference at sample N+1:
      live present, loaded nil

  N should be about 90. The harness pins game_speed 0, where one frame is one
  logic tick and the tick-clock recorder and a frame-clock recorder agree -- so
  N ~= 90 here is NOT evidence about granularity. verify_recorder_ticks.lua is
  the probe that separates those two clocks; this one is about the store.

  THE CHECK THAT MAKES THE ROUND TRIP MEAN ANYTHING is the negative control. A
  comparator that returns "identical" for everything passes a round-trip test
  perfectly, so after the compare this probe lets the live ring GROW and asserts
  the same comparator now reports a difference. If that line ever fails it
  retroactively voids the round-trip pass above it.

  THE INDEPENDENCE CHECK is the other half of the design claim: the loaded
  buffer is a second buffer, not a mode. `vsav.recordreset()` must empty the
  live ring and leave `vsav.loadedcount()` untouched. If loading ever shared
  storage with the live ring, reading a past run would destroy a capture in
  progress -- which is precisely the bug the deleted panel hit once and fixed
  (its PUPPET_REPLAY branch stopped clearing the ring for the same reason).

  AND THE OTHER NEGATIVE CONTROL, added 2026-08-08 with the reason string:
  `vsav.recordsave()` returns `false, reason` now, so this probe stages the one
  failure it can undo -- reset the ring, ask for a save, assert it refuses AND
  says the ring is empty -- then re-captures and asserts the count came back.
  A reason string nobody has watched fail is a reason string nobody has checked.

    # empty-ring save: false -- the ring is empty: nothing has been recorded
    #                  (vsav.recordcount() is 0)
    # re-captured 90 samples after the deliberate reset

  FAIL LOOKS LIKE:
    `vsav.recordsave() exists` -- the build predates the binding; rebuild
      (`cd ~/dev/anita/fbneo-rr && lemalta build`).
    `the save landed (ring held N)` with N > 0 -- the ring had samples, so the
      write itself failed, and the message now CARRIES the reason: it names the
      directory it tried and says the path resolves against the running
      script's directory.
    `and it says the ring is empty rather than returning a bare false` --
      the build predates the second return value; rebuild.
    `the ring refilled after the negative control` -- the deliberate reset was
      not undone, so every check after it is measuring an empty ring.
    `round trip is byte-exact -- first difference: sample 12, p1.blockstun
      3 vs 0` -- the file format and the struct have parted company; the
      version/stride guard in LoadLastRun should have refused instead, so this
      is a guard failure, not a data failure.
    `the comparator DID see a difference` failing -- the compare is vacuous and
      the pass above it means nothing.

  [OPEN] Not yet run. Written 2026-08-07 alongside the binding; the user has a
  training instance open and live runs were forbidden for this session.
]]
local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "the timeline recording as a durable store: save/load round trip",
  log = "record_store_roundtrip.log", marker = "RECORD_STORE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log

-- The whole probe is vacuous without these, and a missing binding must read as
-- "this build predates the change" rather than as a data failure.
local have = type(vsav) == "table"
  and type(vsav.recordsave)  == "function"
  and type(vsav.recordload)  == "function"
  and type(vsav.loadedcount) == "function"
  and type(vsav.loadedget)   == "function"
Dev.check(run, have,
  "vsav.recordsave/recordload/loadedcount/loadedget exist -- if not, this build "
  .. "predates the binding; rebuild fbneo-rr")
if not have then Dev.finish(run); return end

-- ------------------------------------------------------------------ capture
-- An explicit boundary, so the ring holds this run and nothing earlier. The
-- recorder is ON by default, so a savestate load leaves whatever preceded it.
vsav.recordreset()
vsav.recordenabled(true)

local FRAMES = 90
for _ = 1, FRAMES do emu.frameadvance() end

-- STOP BEFORE SAVING. The ring keeps growing while capture is enabled, so a
-- count read after the save would not be the count that was saved, and the
-- round-trip comparison would fail on a length that was never wrong.
vsav.recordenabled(false)

local n_live = vsav.recordcount()   -- reassigned after the negative control below
log(("# ring holds %d samples after %d frames of capture"):format(n_live, FRAMES))

-- NON-VACUITY. 0 samples passes every comparison below by saying nothing, and
-- that is exactly what a recorder that never fired looks like.
Dev.check(run, n_live >= FRAMES / 2,
  ("the ring captured something: %d samples over %d frames"):format(n_live, FRAMES))
if n_live == 0 then Dev.finish(run); return end

-- ---------------------------------------------------------------- the empty
-- ring, on purpose, BEFORE the real save -- because a reason string that is
-- never seen failing is a reason string nobody has checked. This is the one
-- failure a probe can cause deliberately and undo: reset the ring, ask for a
-- save, then re-capture. The OTHER cause (no logs/ directory) cannot be staged
-- from here without deleting a directory the harness is writing to.
--
-- The re-capture below is what makes this safe to do mid-run, and the sample
-- count is asserted again afterwards so a botched restore cannot pass as a
-- successful one.
vsav.recordreset()
local empty_ok, empty_why = vsav.recordsave()
log(("# empty-ring save: %s -- %s")
    :format(tostring(empty_ok), tostring(empty_why)))
Dev.check(run, empty_ok == false,
  "saving an empty ring fails (the negative control: if this SUCCEEDS, the "
  .. "file on disk is a file about nothing)")
Dev.check(run, type(empty_why) == "string" and empty_why:find("empty", 1, true) ~= nil,
  ("and it says the ring is empty rather than returning a bare false -- got %s")
  :format(tostring(empty_why)))

vsav.recordenabled(true)
for _ = 1, FRAMES do emu.frameadvance() end
vsav.recordenabled(false)
n_live = vsav.recordcount()
log(("# re-captured %d samples after the deliberate reset"):format(n_live))
Dev.check(run, n_live >= FRAMES / 2,
  ("the ring refilled after the negative control: %d samples"):format(n_live))
if n_live == 0 then Dev.finish(run); return end

-- ------------------------------------------------------------------ save
--
-- THE SECOND RETURN IS THE FIX FOR THIS PROBE'S OWN GUESSWORK. The line below
-- used to assert `saved == true` and then GUESS in its message which of the two
-- failures had happened, because a bare bool could not say -- an empty ring and
-- a missing logs/ directory need opposite fixes. `vsav.recordsave()` now
-- returns `false, reason`, and the reason names the directory it tried.
local saved, why = vsav.recordsave()
log(("# save: %s%s"):format(tostring(saved), why and (" -- " .. why) or ""))
Dev.check(run, saved == true,
  ("the save landed (ring held %d)%s"):format(n_live,
    why and (" -- it said: " .. why) or ""))
Dev.check(run, saved == true or (type(why) == "string" and #why > 0),
  "and a failure SAYS WHICH failure it was -- an empty ring and an absent "
  .. "logs/ directory used to be the same false")
if not saved then Dev.finish(run); return end

-- ------------------------------------------------------------------ load
local loaded = vsav.recordload()
Dev.check(run, loaded == true,
  "the load landed -- false means no file, or a file this build's version/stride "
  .. "guard refused")

local n_file = vsav.loadedcount()
log(("# saved %d samples; loaded %d back"):format(n_live, n_file))
Dev.check(run, n_file == n_live,
  ("the file holds the whole ring: %d loaded vs %d saved"):format(n_file, n_live))

-- ------------------------------------------------------------------ compare
--
-- Returns nil when every field of every sample agrees, or a description of the
-- FIRST disagreement. Used twice: once expecting agreement, and once -- the
-- negative control -- expecting a difference, which is what stops "identical"
-- from being a thing this function says unconditionally.
local SIDE_FIELDS = {
  "status1", "status2", "hitfreeze", "blockstun", "invuln", "throw_invuln",
  "strength", "substate", "pursuable", "pushback_index", "action_state",
}

local function first_difference(count)
  for i = 1, count do
    local a, b = vsav.recordget(i), vsav.loadedget(i)
    if a == nil or b == nil then
      return ("sample %d: live %s, loaded %s")
        :format(i, a == nil and "nil" or "present", b == nil and "nil" or "present")
    end
    if a.frame ~= b.frame then
      return ("sample %d, frame %s vs %s"):format(i, tostring(a.frame), tostring(b.frame))
    end
    if a.tick ~= b.tick then
      return ("sample %d, tick %s vs %s"):format(i, tostring(a.tick), tostring(b.tick))
    end
    for _, side in ipairs({ "p1", "p2" }) do
      for _, f in ipairs(SIDE_FIELDS) do
        if a[side][f] ~= b[side][f] then
          return ("sample %d, %s.%s %s vs %s")
            :format(i, side, f, tostring(a[side][f]), tostring(b[side][f]))
        end
      end
    end
  end
  return nil
end

local diff = first_difference(n_live)
log(("# round trip: %d samples compared, %s")
  :format(n_live, diff and ("first difference " .. diff) or "0 differing fields"))
Dev.check(run, diff == nil,
  "round trip is byte-exact" .. (diff and (" -- first difference: " .. diff) or ""))

-- The tick clock is the store's own witness: consecutive samples must advance
-- 0xFF8081 by one, mod 256. A break means the recorder and the machine parted
-- company -- a rewind seek or a savestate load during the capture. Asserted on
-- the LOADED copy, so it is also a check that the file preserved the ordering.
local breaks = 0
for i = 2, n_file do
  local prev, cur = vsav.loadedget(i - 1), vsav.loadedget(i)
  if prev and cur and ((prev.tick + 1) % 256) ~= cur.tick then breaks = breaks + 1 end
end
Dev.check(run, breaks == 0,
  ("the loaded run is contiguous on the game's tick clock: %d break%s")
    :format(breaks, breaks == 1 and "" or "s"))

-- ------------------------------------------------------------ negative control
--
-- THE CHECK THAT MAKES THE ROUND TRIP MEAN ANYTHING. Let the live ring grow past
-- the saved length and the comparator must now report a difference at the first
-- sample the file does not have. Without this, a comparator that never returns
-- a difference passes the round trip perfectly.
vsav.recordenabled(true)
for _ = 1, 10 do emu.frameadvance() end
vsav.recordenabled(false)

local n_grown = vsav.recordcount()
Dev.check(run, n_grown > n_live,
  ("the live ring grew: %d -> %d -- if it did not, the control below cannot run")
    :format(n_live, n_grown))

local ctrl = first_difference(n_grown)
log(("# negative control: the comparator %s")
  :format(ctrl and ("DID see a difference at " .. ctrl) or "saw NO difference"))
Dev.check(run, ctrl ~= nil,
  "the comparator can see a difference -- so 'byte-exact' above is a real result")

-- ------------------------------------------------------------- independence
--
-- The two buffers are separate storage, not one buffer in two modes. Emptying
-- the live ring must leave the loaded run alone; if it did not, reading a past
-- run would destroy a capture in progress.
vsav.recordreset()
Dev.check(run, vsav.recordcount() == 0,
  "recordreset empties the live ring")
Dev.check(run, vsav.loadedcount() == n_file,
  ("the loaded buffer survives a reset of the live ring: %d still loaded")
    :format(vsav.loadedcount()))

vsav.recordenabled(true)
Dev.finish(run)
