--[[
  Can these checks actually FAIL?

  Every guard in scripts/dev/ was written in response to a real incident, and
  each is currently trusted on the strength of never having fired. That is the
  state CLAUDE.md's "verify that a check can actually fail" rule exists for: a
  guard only ever observed passing is indistinguishable from a guard wired to
  nothing.

  docs/re-harness-tooling-todo.md asks for a deliberate failure by name for
  three of the four features ("Make it fail on purpose once"). This is that,
  live, against real memory and the real savestate.load:

    1. The savestate resolver refuses a state that does not exist, and says
       everywhere it looked.
    2. Harness.load_state reports a load that RETURNED false -- the (false,
       err) return a bare pcall used to swallow, which is how a session once
       measured Demitri while reporting Morrigan.
    3. Situation.verify rejects the wrong character NAMING THE CLAUSE --
       the original bug, reproduced on purpose.
    4. Situation.hold invalidates a measurement when the situation breaks
       mid-measure, verified by actually breaking it: hold spacing, then walk.

  Feature 1's deliberate failure (an impossible gate naming its phase and its
  gate's value) is scripts/probes/engine/verify_impossible_gate.lua -- it has to FAIL to
  pass, so it cannot share a SUMMARY line with these.

  Each case asserts the SPECIFIC message, not merely that something failed. A
  guard that fires for the wrong reason is its own bug, and one that fires with
  an unreadable message costs the next session an afternoon.

  Run:
    lemalta test vsavj --alongside --lua scripts/probes/engine/verify_guards_fire.lua \
      --log verify_guards_fire.log --marker GUARDS_FIRE_DONE --timeout 180

  `--log` IS A BARE FILENAME ON PURPOSE -- lemalta resolves it beside this
  script, which is where FBNeo's chdir() puts it. This header used to say
  `--log scripts/verify_guards_fire.log`; the poller then watched a path
  nothing writes and would have reported a hang on a completed run. That is the
  verify_macro_playback defect, which cost six days.

  Log lands at scripts/probes/engine/verify_guards_fire.log.

  EXPECT: SUMMARY: 4 passed, 0 failed -- one per numbered case above, and the
  assertions are on the MESSAGE, so a guard that fires for the wrong reason
  fails here. Any case reporting passed with 0 failures BUT fewer than 4 checks
  means a guard did not fire at all, which is the state this probe exists to
  distinguish from health. `[OPEN]` -- no committed log sits beside this probe,
  so the 4/0 above is structural (four cases, each asserting once), not a
  measurement.
]]

local Dev        = require 'scripts.dev.harness'
local Situation  = require 'scripts.dev.situation'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local run = Dev.begin{
  title = "every guard, made to fail on purpose",
  log = "verify_guards_fire.log",
  marker = "GUARDS_FIRE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local function contains(haystack, needle)
  return type(haystack) == "string" and haystack:find(needle, 1, true) ~= nil
end

-- ---------------------------------------------------------------------
-- 1. The resolver refuses a state that does not exist
-- ---------------------------------------------------------------------

local path, err = Dev.state_path("no_such_character")
Dev.check(run, path == nil, "state_path refuses a savestate that does not exist")
Dev.check(run, contains(err, "vsavj_p1_no_such_character.fs"),
          "and names the file it looked for")
Dev.check(run, contains(err, "dev-scripts/savestates/"),
          "and lists where it looked, so a wrong root is one line away")
log("# guard 1 said: " .. tostring(err))

-- ---------------------------------------------------------------------
-- 2. load_state reports a load that returned false
-- ---------------------------------------------------------------------
--
-- Against the REAL savestate.load. The path names a file that exists and is
-- not a savestate for this build, so the emulator returns (false, err) rather
-- than raising -- which is precisely the return a bare pcall reads as success.

-- The fixture is CREATED here rather than assumed. Without the file, this
-- case still "passes" -- but on the not-found path, testing the resolver over
-- again instead of the loader. A guard that fires for the wrong reason is its
-- own bug, so the assertions below name which failure they expect.
local BOGUS = "../dev-scripts/savestates/_not_a_savestate.fs"
local fixture = io.open(BOGUS, "wb")
if fixture then fixture:write("not a savestate"); fixture:close() end
Dev.check(run, io.open(BOGUS, "rb") ~= nil,
          "the not-a-savestate fixture exists, so this tests the LOADER not the resolver")

-- Report the raw return first. If load_state is going to be trusted, what the
-- emulator actually hands back for a malformed file is the fact underneath it,
-- and guessing at it is how the original silent-failure bug survived.
local rok, rerr = savestate.load(BOGUS)
log(("# raw savestate.load('%s') -> ok=%s err=%s")
      :format(BOGUS, tostring(rok), tostring(rerr)))

Dev.check(run, rok == false,
          "savestate.load itself reports failure for a file that is not a state")

local lpath, lerr = Dev.load_state(BOGUS)
Dev.check(run, lpath == nil, "load_state refuses a savestate that will not load")
Dev.check(run, contains(lerr, "could not load"),
          "for the RIGHT reason -- the load failed, not the path lookup")
log("# guard 2 said: " .. tostring(lerr))
os.remove(BOGUS)

-- ---------------------------------------------------------------------
-- 3. Situation.verify rejects the wrong character, naming the clause
-- ---------------------------------------------------------------------
--
-- Not a stubbed re-run of situation_spec.lua: the reader here is live memory,
-- and P1 really is Demitri (Dev.begin verified it above).

local okc, whyc = Situation.verify({ p1 = { character = "Morrigan" } })
Dev.check(run, okc == false, "verify rejects the wrong character")
Dev.check(run, contains(whyc, "p1.character"),
          "and NAMES THE CLAUSE rather than merely failing")
Dev.check(run, contains(whyc, "Demitri") and contains(whyc, "Morrigan"),
          "and reports both what was loaded and what was expected")
log("# guard 3 said: " .. tostring(whyc))

-- ---------------------------------------------------------------------
-- 4. Situation.hold invalidates a measurement whose situation breaks
-- ---------------------------------------------------------------------
--
-- Broken for real, not simulated: spacing is opted into the hold, then P1 is
-- walked. Nothing about the assertion knows that walking is what breaks it --
-- if hold were wired to nothing, this would pass and say so.

local keys1 = joypadKeys.discover(log, 1)
local spacing0 = Situation.spacing(Situation.reader, 1, 2)
log(("# spacing at the moment the hold was taken: %s"):format(tostring(spacing0)))

-- `spacing = N` means "at most N", so a hold declared that way is NOT broken by
-- walking closer -- it gets more satisfied. Declaring a floor is what makes
-- approaching a violation, and it is the honest shape here anyway: this hold
-- says "do not let them get closer than they are now".
local hold = Situation.hold({ spacing = { min = spacing0 } }, nil, { also = {"spacing"} })
Dev.check(run, hold.check() == true,
          "a hold over the situation that is actually true holds")

-- Walk P1 toward P2 for long enough that the distance must change.
local broke_at, why_broke = nil, nil
for i = 1, 60 do
  pcall(joypad.set, { [keys1.right] = true })
  emu.frameadvance()
  local still, why = hold.check()
  if not still and not broke_at then broke_at, why_broke = i, why end
end
pcall(joypad.set, {})

Dev.check(run, broke_at ~= nil,
          "hold NOTICES the situation breaking mid-measure")
Dev.check(run, contains(why_broke, "spacing"),
          "and names the clause that broke, not just that something did")
Dev.check(run, contains(why_broke, "broke at tick"),
          "and when it broke, so the affected part of the run is identifiable")
log(("# guard 4 said: %s (first noticed on walk tick %s)")
      :format(tostring(why_broke), tostring(broke_at)))

-- A hold is only evidence if it ran. This is the guard on the guard.
Dev.check(run, hold.ticks() > 1, "and it actually ticked, rather than passing by default")

log("# (every check above asserts a guard FIRING, not passing)")
Dev.finish(run)
