--[[
  Live verification of the savestate path + failure-reporting chain.

  Everything else guarding this lives in scripts/tests/harness_spec.lua, against
  stubs. Stubs are exactly what could not have caught the original bug: the
  reasoning about path resolution was self-consistent and wrong. Only the real
  emulator, under Wine, chdir()'d into the real scripts/ symlink, can say
  whether "../dev-scripts/savestates/" names the directory holding the states.

  So this asserts the three things that failed, against the real filesystem:
    1. state_path resolves a bare slug and a legacy literal path to a file that
       genuinely opens.
    2. A load of a nonexistent state reports failure rather than returning
       quietly and leaving the previous character on screen.
    3. A load of a real state actually changes who is loaded -- checked by
       reading the character back, not by trusting the return value.

  Run it:

    lemalta --ws FBNEO_TEST_1 test vsavj --alongside \
      --lua scripts/probes/savestate/verify_savestate_paths.lua \
      --log verify_savestate_paths.log --marker VERIFY_PATHS_DONE --timeout 200

  EXPECT: `SUMMARY: 9 passed, 0 failed`, all nine named:

    1  a bare slug resolves to a real file
    2  the literal path all 26 existing scripts pass still resolves
    3  an absent state resolves to nil, not a path
    4  and the error names every candidate it looked at   (the string contains
       "tried:" -- an error that does not say where it looked is why the
       original incident took as long as it did)
    5  the character is derivable from the legacy literal path   (-> "Demitri")
    6  loading a nonexistent state returns false
    7  and hands back an error string
    8  loading a real state does not report failure
    9  morrigan.fs actually puts Morrigan on screen (not whoever was there)

  9 IS THE ONLY ONE THAT CANNOT BE FAKED BY A RETURN VALUE, and it is the check
  that would have caught the whole incident on day one: it loads, advances three
  frames, and reads the character back out of RAM. 6-8 trust what the binding
  says; 9 asks the game. Note the sibling failure this repo has already paid
  for: `savestate.save` returns 0 unconditionally and never raises, so four
  probes reported saving files they never wrote. Believe a load only because
  check 9 passed.

  IF 1 FAILS, 8 AND 9 DO NOT RUN AT ALL -- they are inside `if by_slug then` --
  so the summary reads `0 passed, 7 failed`-ish rather than 9 total. A count
  BELOW 9 is itself the signal that resolution failed early; do not read a
  smaller all-passing total as a pass.

  THIS FILE HAS NO HARNESS. It uses `Dev.logger` and a hand-rolled `check()`
  rather than the Dev.begin / Dev.check pair, so there is no `require`
  precondition gate -- and `tools/probe_headers.py` does not audit this header at
  all, because it recognises a probe by its harness entry point and there is
  none here. (Do not write those two entry-point names followed by a brace
  anywhere in this comment: the checker's regex would match the PROSE, start
  auditing the file, and then report the header as broken.) Two consequences:
  the `--log` above is verified by no tool, and a wrong rig will not abort --
  check 5 and check 9 are the only things standing in for a precondition.
  docs/probe-inventory.md records this file as the known false positive in its
  "no harness" scan for the same reason.

  FAIL LOOKS LIKE: 3 or 4 failing, which means an ABSENT state resolved to
  something -- a resolver that answers for a file that is not there is worse
  than one that cannot find a file that is. 6 failing is the original bug back:
  a failed load indistinguishable from success, leaving the previous character
  on screen while every later probe measures them. 9 failing with 8 passing is
  that same bug wearing the new binding's clothes.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE (`verify_savestate_paths.log` does
  not exist here), so the pass condition above is structural, read off the nine
  `check()` call sites.
]]

local Dev = require 'scripts.dev.harness'

local log = Dev.logger("verify_savestate_paths.log")
local passed, failed = 0, 0

local function check(cond, desc)
  if cond then
    passed = passed + 1
    log("# ok   " .. desc)
  else
    failed = failed + 1
    log("# FAIL " .. desc)
  end
  return cond
end

log("# live savestate path verification")
log("# players at start: " .. Dev.describe_players())

-- 1. Resolution -------------------------------------------------------------
local by_slug, slug_err = Dev.state_path("morrigan")
log("# state_path('morrigan') -> " .. tostring(by_slug or slug_err))
check(by_slug ~= nil, "a bare slug resolves to a real file")

local LEGACY = "../dev-scripts/savestates/vsavj_p1_demitri.fs"
local by_literal, lit_err = Dev.state_path(LEGACY)
log("# state_path(legacy literal) -> " .. tostring(by_literal or lit_err))
check(by_literal ~= nil,
      "the literal path all 26 existing scripts pass still resolves")

local missing, missing_err = Dev.state_path("nosuchcharacter")
check(missing == nil, "an absent state resolves to nil, not a path")
check(missing_err ~= nil and missing_err:find("tried:", 1, true) ~= nil,
      "and the error names every candidate it looked at")

check(Dev.character_in_state(LEGACY) == "Demitri",
      "the character is derivable from the legacy literal path")

-- 2. A failed load must SAY so ---------------------------------------------
-- The original bug in one line: this used to be indistinguishable from success.
local ok_bad, err_bad = savestate.load("../dev-scripts/savestates/__nope__.fs")
log("# load(nonexistent) -> ok=" .. tostring(ok_bad) .. " err=" .. tostring(err_bad))
check(ok_bad == false, "loading a nonexistent state returns false")
check(err_bad ~= nil, "and hands back an error string")

-- 3. A real load must actually land ----------------------------------------
if by_slug then
  local ok_good = savestate.load(by_slug)
  check(ok_good ~= false, "loading a real state does not report failure")
  for _ = 1, 3 do emu.frameadvance() end
  local who = Dev.character(1)
  log("# after loading " .. by_slug .. ", P1 is " .. tostring(who))
  -- The assertion that would have caught the whole incident on day one.
  check(who == "Morrigan",
        "morrigan.fs actually puts Morrigan on screen (not whoever was there)")
end

log(string.format("SUMMARY: %d passed, %d failed", passed, failed))
log("VERIFY_PATHS_DONE")
