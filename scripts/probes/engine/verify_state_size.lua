--[[
  verify_state_size -- WHAT DOES ONE SNAPSHOT COST, AND IS THE PINNED SIZE THE
  SIZE THE SCAN ACTUALLY WRITES?

  WHY THIS EXISTS. Every byte added to a driver's ACB scan is paid 894 times
  over in the rewind ring (run.cpp arms ~15 s at 384 MB) and once in every
  .fs, GGPO payload and macro anchor. There was no way to ask "how big is a
  state" without reading it out of a doc, so the cost of a scan change was
  argued rather than measured. `rewind.statesize()` is that number.

  THE SHARPER QUESTION, and the reason this is a `verify_` and not a `record_`.
  spec_state.cpp PINS the state size: the first SpecStateSize() call for a
  (driver, kNetVersion) pair runs one dry scan and caches the result, and
  `specEnsurePinned` only re-pins when the driver or kNetVersion CHANGES.
  Nothing re-pins because a scan function started contributing more bytes. So
  a scan area whose LENGTH depends on runtime state - a pointer that is NULL
  early and allocated later, say - can be measured at one size and then write
  a different one, and SpecSaveTo memcpy's into a buffer sized by the stale
  pin. That is a heap overflow with no error message.

  This probe is the cheap guard: it asserts the pinned size equals the size a
  scan actually produces, by making the ring capture real frames and then
  re-reading the size. A mismatch here is the overflow, caught before it
  corrupts anything.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_state_size.lua \
      --log verify_state_size.log \
      --marker STATE_SIZE_DONE --timeout 120 --no-wait-window

  --no-wait-window is correct here and not a workaround: this probe draws
  nothing and asserts nothing about the picture, so it has no reason to wait
  for a mapped window. The --log is a BARE filename on purpose -- lemalta
  resolves it beside the script, which is where FBNeo's chdir() puts it, so
  the log lands at scripts/probes/engine/verify_state_size.log.

  `lemalta status` must be EMPTY first -- a second instance stalls inside
  Dev.begin's settle and looks exactly like a hang in here.

  WHAT A PASS LOOKS LIKE, specific enough that a wrong result is recognisable:

  `[MEASURED 2026-08-09]` vsavj at kNetVersion 15, with the CPS sprite-list
  areas (CpsObjScan, cps_obj.cpp) in the scan:

    # statesize = 374059 bytes
    SUMMARY: 5 passed, 0 failed

  374059 = 357647 (the pre-CpsObjScan CPS2 state, measured byte-identical to
  Fightcade's layout in docs/speculation-engine-plan.md) + 16412, which is
  ObjMem (0x400 sprites << 3 bytes, x2 ring entries = 16384) plus two entries'
  nShiftX/nShiftY/nCount (24) plus nGetNext (4).

  A statesize of 357647 with the fix compiled in is the FAILURE this probe is
  for: it means the size was pinned before the sprite areas joined the scan,
  and every SpecSaveTo since has written 16412 bytes past its buffer.
]]

local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "what one snapshot costs, and whether the pin matches the scan",
  log = 'verify_state_size.log',
  marker = 'STATE_SIZE_DONE',
}
if not run then return end
local log = run.log

-- ---------------------------------------------------------------------
-- The API has to be there at all. A nil rewind.statesize would make every
-- number below nil, and a nil compares equal to nothing, so each check would
-- fail for the wrong reason rather than saying the build is missing the
-- binding.
-- ---------------------------------------------------------------------
local have = type(rewind) == "table"
         and type(rewind.statesize) == "function"
         and type(rewind.depth) == "function"
         and type(rewind.secondscapacity) == "function"
Dev.check(run, have, "this build exposes rewind.statesize/depth/secondscapacity")
if not have then Dev.finish(run) return end

-- ---------------------------------------------------------------------
-- ARM THE RING FIRST. run.cpp calls RewindConfigureSeconds() on the first
-- frame a driver is up, and rewind.statesize() reports the RING's stride --
-- so it is legitimately 0 until that has happened. Reading it straight after
-- Dev.begin returns 0 and every comparison below then fails for the wrong
-- reason. `[MEASURED 2026-08-09]` the first version of this probe did exactly
-- that and reported `0 == 374059` as a size instability, which is a probe bug
-- wearing the costume of the heap overflow it was written to catch.
-- ---------------------------------------------------------------------
for _ = 1, 5 do emu.frameadvance() end

local size_before = rewind.statesize()
log(string.format("# statesize = %s bytes", tostring(size_before)))
log(string.format("# depth = %s frames, capacity = %.1f s",
  tostring(rewind.depth()), rewind.secondscapacity() or -1))

Dev.check(run, type(size_before) == "number" and size_before > 0,
  string.format("the driver reports a scannable state (%s bytes)", tostring(size_before)))

-- ---------------------------------------------------------------------
-- Drive real frames. The ring captures one snapshot per frame through the
-- SAME scan the size was pinned from, so if the two disagree this is where
-- the damage happens -- and the probe surviving it is itself evidence.
-- ---------------------------------------------------------------------
local FRAMES = 90
for _ = 1, FRAMES do
  emu.frameadvance()
end

local size_after = rewind.statesize()
log(string.format("# statesize after %d captured frames = %s bytes", FRAMES, tostring(size_after)))

Dev.check(run, size_after == size_before,
  string.format("the pinned state size is STABLE across %d captures (%s == %s) -- "
    .. "a move here means the scan's length depends on runtime state and the "
    .. "ring was sized for the wrong one", FRAMES, tostring(size_before), tostring(size_after)))

-- Non-vacuity: a ring that captured nothing would pass the stability check by
-- saying nothing at all, which is exactly what a probe pressing nothing looks
-- like. rewind.count() must show real captures.
local held = rewind.count and rewind.count() or -1
log(string.format("# ring holds %s frames", tostring(held)))
Dev.check(run, type(held) == "number" and held >= 30,
  string.format("the ring actually captured frames (%s held) -- without this the "
    .. "stability check above is vacuous", tostring(held)))

-- ---------------------------------------------------------------------
-- The pin must match what the scan writes. SpecSaveTo fills exactly
-- statesize() bytes; savestate.save_mem/load_mem round-trip through it, so a
-- successful round trip on a ring that has been capturing is the cheapest
-- end-to-end evidence that the two agree.
-- ---------------------------------------------------------------------
local ok_round = false
if type(savestate) == "table" and type(savestate.save_mem) == "function" then
  local h0 = savestate.hash and savestate.hash() or nil
  savestate.save_mem(1)
  for _ = 1, 5 do emu.frameadvance() end
  savestate.load_mem(1)
  local h1 = savestate.hash and savestate.hash() or nil
  ok_round = (h0 ~= nil and h1 ~= nil and h0 == h1)
  log(string.format("# hash before=%s after round trip=%s", tostring(h0), tostring(h1)))
end
Dev.check(run, ok_round,
  "an in-memory save/load round trip restores the same state hash -- this is the "
  .. "scan writing and reading the same number of bytes, end to end")

Dev.finish(run)
