--[[
  Prejump length, per character, for the whole cast.

  Prejump -- ticks from the jump input landing to AIR_STATE going non-zero --
  is a PER-CHARACTER property. A single measurement is a fact about one
  character and nothing else, and this repo has published a
  measured-on-one-character number as though it were general before.

  This is the first thing that was impossible until now. It needs three pieces
  that only just landed together:

    savestate.library_load()  name a character's state and land in it (step 3)
    spec.rollout              drive input that is GUARANTEED to be delivered
    the corrected tick clock  durations denominated in LOGICAL_FRAME_COUNTER

  The third matters most. The previously published baseline of "9 ticks" was
  counted in stream emissions on a clock that fired ~2x per logical tick; the
  real figure for that character is 5 live / 4 through a rollout. Every number
  here is the rollout figure: input staged into the frame's own input record,
  applied at the start of the step, so there is no delivery lag to subtract and
  the characters are directly comparable to each other.

  WHY THE ROLLOUT NUMBER RATHER THAN THE LIVE ONE. joypad.set issued from
  inside the tick hook lands on the following tick's BufferInput, adding one
  tick that is a property of the measuring apparatus, not the character. It
  would be constant across the cast, so it would not change the RANKING -- but
  a table of absolute values should not carry a tool artifact in every row.

  EXPECTATION TO TEST, not to assume: Anakaris (id 6) should be the outlier.
  His jump-kinematics row at 0x000BDB7A is unlike anyone else's -- rise 2.69
  px/tick against a 6.6-13.0 range, gravity a fifth of everyone else's, and
  alone in the cast, zero air drift. Whether that also means a different
  PREJUMP is a separate question, because prejump is animation and the table is
  physics. Finding they are unrelated would be as useful as finding they agree.

    lemalta test --alongside \
      --lua scripts/probes/physics/investigate_prejump_sweep.lua \
      --log prejump_sweep.log --marker PREJUMP_SWEEP_DONE --timeout 400

  `--alongside` was MISSING from this header until 2026-08-06. Without it a
  `lemalta test` tears down every instance of this checkout on any display,
  so pasting the old line while the game was open killed it. Found by
  `python3 tools/probe_headers.py --check`.

  RESULT, and where it now lives. This probe's 2026-08-01 run (log:
  scripts/prejump_sweep.log) is the source of scripts/state/prejump.lua --
  4 ticks for fourteen characters, 3 for Anakaris. That table is asserted
  against the game by verify_prejump_table.lua in this directory, and by
  scripts/tests/prejump_spec.lua off-emulator. Re-run THIS probe to discover
  the numbers again; run the verify probe to check the committed ones.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "prejump length for every character",
  log = "prejump_sweep.log", marker = "PREJUMP_SWEEP_DONE",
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

local P  = MemoryMap.Player
local P1 = MemoryMap.P1_BASE
local CHARS = require 'scripts.utilities.game_memory'

local WATCH = {
  { addr = P1 + P.AIR_STATE, size = 1 },
  { addr = P1 + 0x44,        size = 4 },   -- Y velocity, from the 0xBDB7A table
}
local STEPS = 60

local function hold_up(n)
  local rows = {}
  for i = 1, n do rows[i] = { p1 = { dir = 8, buttons = {} } } end
  return rows
end

local function char_id() return memory.readbyte(P1 + P.CHAR_ID) end

-- Measure one character from whatever state is currently loaded.
--
-- REFUSES a state that is not grounded to begin with. vsavj_p1_morrigan_midjump.fs
-- is exactly that, and it reported "1 tick, Y velocity 2048" -- a plausible
-- looking row that is not a prejump measurement at all, because the character
-- was already in the air. A number that means something else is worse than a
-- missing number, so this is a skip with a reason rather than a row.
local function measure()
  if memory.readbyte(P1 + P.AIR_STATE) ~= 0 then
    return nil, "not grounded at the start (airborne state, e.g. a midjump save)"
  end
  local r = spec.rollout{ steps = STEPS, watch = WATCH, inputs = hold_up(STEPS) }
  if not r.restored then return nil, "rollout did not restore" end
  for i = 1, #r.rows do
    if r.rows[i][1] ~= 0 then
      return i, nil, r.rows[i][2]   -- prejump ticks, and Y velocity at takeoff
    end
  end
  return nil, ("never left the ground in %d ticks"):format(STEPS)
end

local lib = savestate.library()
log(("# %d catalogued savestates"):format(#lib))

local results, failures = {}, 0
for _, e in ipairs(lib) do
  -- Only entries the manifest knows a P1 character for. Orphans (catalogued,
  -- blob deleted) and un-tagged imports are skipped BY NAME rather than by
  -- trying and failing, so a load failure below is a real signal.
  if e.p1 and e.p1 ~= "" then
    local ok, why = savestate.library_load(e.file)
    if not ok then
      log(("# %-24s SKIP: %s"):format(e.file, tostring(why)))
      failures = failures + 1
    else
      -- Settle: a state load lands between frames and the first tick or two
      -- after it can be mid-anything.
      for _ = 1, 4 do emu.frameadvance() end
      local id = char_id()
      local name = CHARS.character_names and CHARS.character_names[id] or e.p1
      local ticks, err, yvel = measure()
      if ticks then
        results[#results + 1] = { id = id, name = e.p1, file = e.file,
                                  ticks = ticks, yvel = yvel }
        log(("# %-24s id=%-3d %-10s prejump %2d ticks   Yvel %d")
          :format(e.file, id, e.p1, ticks, yvel or -1))
      else
        log(("# %-24s id=%-3d %-10s NO RESULT: %s")
          :format(e.file, id, e.p1, tostring(err)))
        failures = failures + 1
      end
    end
  end
end

Dev.check(run, #results >= 8,
  ("measured enough of the cast to compare (%d characters)"):format(#results))

-- The instrument must be able to show a difference. If every character
-- returned the same number, that is either a real fact or a broken probe, and
-- the two look identical -- so report the spread rather than only the table.
local lo, hi = math.huge, -math.huge
for _, r in ipairs(results) do
  if r.ticks < lo then lo = r.ticks end
  if r.ticks > hi then hi = r.ticks end
end

table.sort(results, function(a, b)
  if a.ticks ~= b.ticks then return a.ticks < b.ticks end
  return a.name < b.name
end)

log("#")
log("# PREJUMP, sorted (ticks from staged input to AIR_STATE != 0)")
log("# id  character    prejump   Y velocity at takeoff")
for _, r in ipairs(results) do
  log(("#  %-3d %-11s  %3d      %d"):format(r.id, r.name, r.ticks, r.yvel or -1))
end
log(("# spread: %d..%d ticks across %d characters"):format(lo, hi, #results))

if lo == hi then
  log("# EVERY CHARACTER MEASURED THE SAME. That is a claim about the game only")
  log("#   if the probe could have shown a difference -- and nothing here proves")
  log("#   it could. Treat as unconfirmed until one character is shown to differ.")
end

-- Anakaris is the standing expectation. Report whether he is unusual rather
-- than asserting it: his jump PHYSICS are unique, but prejump is animation and
-- the two need not travel together.
for _, r in ipairs(results) do
  if r.id == 6 then
    local others = 0, 0
    local sum, n = 0, 0
    for _, o in ipairs(results) do
      if o.id ~= 6 then sum = sum + o.ticks; n = n + 1 end
    end
    local avg = n > 0 and (sum / n) or -1
    log(("# Anakaris: prejump %d vs cast average %.1f"):format(r.ticks, avg))
    log("#   His jump PHYSICS are unique (0xBDB7A row: rise 2.69px, a fifth of")
    log("#   normal gravity, zero air drift). Whether prejump follows is a")
    log("#   separate question -- prejump is animation, that table is physics.")
  end
end

log(("# %d entries could not be measured"):format(failures))
Dev.finish(run)
