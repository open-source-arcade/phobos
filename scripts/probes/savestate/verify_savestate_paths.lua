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

  Run: lemalta --ws FBNEO_TEST_1 test vsavj --alongside \
         --lua scripts/probes/savestate/verify_savestate_paths.lua \
         --log verify_savestate_paths.log --marker VERIFY_PATHS_DONE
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
