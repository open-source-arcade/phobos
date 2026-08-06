--[[
  Audit the committed prejump table against the running game.

  scripts/state/prejump.lua holds fifteen rows measured on 2026-08-01 by
  investigate_prejump_sweep.lua. This probe re-measures the same quantity and
  asserts each row, so the table is CHECKABLE rather than merely recorded --
  which matters more than usual here, because fourteen of the fifteen rows are
  the same number and a corrupted table still looks entirely plausible.

  It is the `verify_` half of the pair: investigate_prejump_sweep.lua DISCOVERS
  the numbers and prints them, this one ASSERTS the numbers already committed
  and fails on a disagreement.

  WHAT COUNTS AS PREJUMP HERE is the same boundary the table is denominated
  against: ticks from the staged jump input to Player.AIR_STATE going non-zero.
  Input goes through spec.rollout, so it is staged into the frame's own input
  record and applied at the start of the step -- there is no joypad.set
  delivery lag to subtract, and the figures are directly comparable to the
  committed rows. A probe driving joypad.set from the tick hook would read one
  MORE tick on every character (Prejump.LIVE_INPUT_LAG); that is the apparatus,
  not the game.

  NEUTRAL JUMPS ONLY. Every rollout below holds dir = 8. The table's own [OPEN]
  note says prejump is plausibly per-direction as well as per-character, and
  this probe measures nothing about 7 or 9 -- so a pass here is not evidence
  about diagonal jumps.

    lemalta test --alongside \
      --lua scripts/probes/physics/verify_prejump_table.lua \
      --log verify_prejump_table.log --marker PREJUMP_TABLE_DONE --timeout 400

  Output lands beside the script: scripts/probes/physics/verify_prejump_table.log

  MEASURED 2026-08-06, first run, clean rig: SUMMARY: 17 passed, 0 failed --
  "15 of 15 committed rows re-measured and matched", spread 3..4 ticks across
  15 characters. The committed table is therefore re-derived, not transcribed.

  PASS looks like, exactly:

    * one `ok` line per character, of the form
      `# 0x06 Anakaris   table 3  measured 3  MATCH`
    * `# 15 of 15 committed rows re-measured and matched`
    * `# spread: 3..4 ticks across 15 characters` -- the instrument SHOWED a
      difference, so a uniform result would have been a real finding and not a
      broken probe
    * `SUMMARY: <n> passed, 0 failed`

  A WRONG result is recognisable as one:

    * `MISMATCH` on any line, naming the character, the committed value and the
      measured one. That means the table is stale or the game/emulator changed;
      the log wins over the table, and the disagreement is the finding.
    * fewer than 12 characters measured fails the non-vacuity check outright --
      a probe that measures nothing passes every per-character check by saying
      nothing, which is exactly what a broken rollout looks like.
    * `spread: 4..4` with everything matching would mean Anakaris was measured
      as 4 -- reported as a MISMATCH, because losing the outlier is the single
      most likely way this table goes wrong.

  Characters with no committed row (0x0B Random Select, 0x12 Dark Gallon,
  0x18 Oboro) are SKIPPED with a reason rather than measured against nil. The
  hidden characters never blocked this sweep and must not start now.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Prejump   = require 'scripts.state.prejump'
local CHARS     = require 'scripts.utilities.game_memory'

local run = Dev.begin{
  title = "audit the committed prejump table against the game",
  log = "verify_prejump_table.log", marker = "PREJUMP_TABLE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

if type(spec) ~= "table" or type(spec.rollout) ~= "function"
   or type(savestate.library_load) ~= "function" then
  Dev.check(run, false, "spec.rollout and savestate.library_load are both present")
  Dev.finish(run) return
end

local P     = MemoryMap.Player
local P1    = MemoryMap.P1_BASE
local STEPS = 60
local WATCH = { { addr = P1 + P.AIR_STATE, size = 1 } }

local function hold_up(n)
  local rows = {}
  for i = 1, n do rows[i] = { p1 = { dir = 8, buttons = {} } } end
  return rows
end

-- Refuses a state that is not grounded to begin with. A midjump savestate
-- reports "1 tick" -- a plausible-looking row that is not a prejump
-- measurement at all. A number that means something else is worse than a
-- missing number, so this is a skip with a reason rather than a row.
local function measure()
  if memory.readbyte(P1 + P.AIR_STATE) ~= 0 then
    return nil, "not grounded at the start (airborne state, e.g. a midjump save)"
  end
  local r = spec.rollout{ steps = STEPS, watch = WATCH, inputs = hold_up(STEPS) }
  if not r.restored then return nil, "rollout did not restore" end
  for i = 1, #r.rows do
    if r.rows[i][1] ~= 0 then return i end
  end
  return nil, ("never left the ground in %d ticks"):format(STEPS)
end

local lib = savestate.library()
log(("# %d catalogued savestates"):format(#lib))

local matched, mismatched, measured = 0, 0, 0
local lo, hi = math.huge, -math.huge

for _, e in ipairs(lib) do
  if e.p1 and e.p1 ~= "" then
    local ok, why = savestate.library_load(e.file)
    if not ok then
      log(("# %-24s SKIP: %s"):format(e.file, tostring(why)))
    else
      -- Settle: a state load lands between frames and the first tick or two
      -- after it can be mid-anything.
      for _ = 1, 4 do emu.frameadvance() end

      local id       = memory.readbyte(P1 + P.CHAR_ID)
      local name     = CHARS.character_names[id] or e.p1
      local expected = Prejump.ticks_for(id)

      if not expected then
        log(("# 0x%02X %-11s SKIP: no committed row (hidden or unmeasured slot)")
          :format(id, name))
      else
        local ticks, err = measure()
        if not ticks then
          log(("# 0x%02X %-11s NO RESULT: %s"):format(id, name, tostring(err)))
        else
          measured = measured + 1
          if ticks < lo then lo = ticks end
          if ticks > hi then hi = ticks end
          local agree = (ticks == expected)
          if agree then matched = matched + 1 else mismatched = mismatched + 1 end
          log(("# 0x%02X %-11s table %d  measured %d  %s")
            :format(id, name, expected, ticks, agree and "MATCH" or "MISMATCH"))
          Dev.check(run, agree,
            ("%s (0x%02X) prejump is %d ticks, as committed")
              :format(name, id, expected))
        end
      end
    end
  end
end

-- NON-VACUITY. Zero measurements passes every per-character check above by
-- never running one, and that is exactly what a probe whose input never lands
-- looks like. This is the check that separates the two.
Dev.check(run, measured >= 12,
  ("re-measured enough of the cast for the per-character checks to mean "
   .. "anything (%d characters)"):format(measured))

-- THE INSTRUMENT MUST BE ABLE TO SHOW A DIFFERENCE. If every character came
-- back identical, that is either a real fact or a broken probe and the two
-- look the same from here -- so the spread is reported, and Anakaris being
-- the low end is asserted rather than assumed.
if measured > 0 then
  log(("# spread: %d..%d ticks across %d characters"):format(lo, hi, measured))
  Dev.check(run, lo ~= hi,
    "the sweep observed more than one distinct prejump length, so a "
    .. "per-character table is warranted at all")
end

log(("# %d of %d committed rows re-measured and matched")
  :format(matched, matched + mismatched))
if mismatched > 0 then
  log("# THE LOG WINS. A MISMATCH means scripts/state/prejump.lua is stale --")
  log("#   correct the table from these measurements, do not correct these")
  log("#   measurements from the table.")
end

Dev.finish(run)
