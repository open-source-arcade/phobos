--[[
  End-to-end check of the training-mode char-select driver
  (scripts/state/char-select.lua) -- the same module the Matchup menu
  calls, ticked the same way hooks/register-after.lua ticks it, minus the
  menu. Requests Felicia vs Sasquatch (never picked by any harness before)
  and verifies who loads.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_feature_check.lua \
      --log css_feature_check.log --marker CSS_FEATURE_DONE --timeout 200

  Log lands at scripts/probes/css/css_feature_check.log.

  SIX Dev.checks. Three fire before a frame is advanced -- driver starts idle,
  request accepted, second request refused while busy (the re-entrancy guard,
  and the only check here that is pure Lua). Three fire when the driver goes
  idle -- ended in a live match, P1 is Felicia, P2 is Sasquatch. A seventh
  path exists and must NOT be taken: "driver completed within 6000 frames".

  THE CHARACTER CHECKS ARE THE NON-VACUITY CHECK, and they carry it in an
  awkward way worth knowing. This probe starts INSIDE a match
  (`require = { in_match = true }`), so a driver that silently did nothing
  would go idle at frame 61 with `GamePhase.in_match(1)` still TRUE -- the
  original match. Only the two name assertions, resolved through the
  authoritative table (Dev.character -> game_memory.character_names), can tell
  "it drove a new match" from "it never left the old one". Felicia (0x07) vs
  Sasquatch (0x0A) is picked precisely because no other harness selects that
  pair, so those names cannot be inherited from a savestate.

  EXPECT: SUMMARY: 6 passed, 0 failed, with

    # driver went idle after 452 frames: matchup loaded: Felicia vs Sasquatch

  [MEASURED] dev-scripts/css_feature_check.log, 2026-07-26, starting from
  P1=Demitri P2=Morrigan. That log predates the move of these probes out of
  dev-scripts/ and is gitignored, so it may not be on your disk. 452 frames is
  a whole round trip -- leave the match, settle on CSS, wait out the 30-frame
  restriction timer, navigate both cursors, confirm, load.

  FAIL LOOKS LIKE: "P1 is Demitri (wanted Felicia)" with "ended in a live
  match" PASSING -- the signature of a driver that no-opped and left the
  original match running, not of a mis-navigation; "second request refused
  while busy" failing, which means a menu double-click could start two drivers
  against each other; or the 6000-frame branch with a CharSelect.status()
  naming the phase it wedged in, which is the failure that names its own
  cause.
]]

local Dev        = require 'scripts.dev.harness'
local CharSelect = require 'scripts.state.char-select'
local GamePhase  = require 'scripts.state.game-phase'

local run = Dev.begin{
  title = "char-select driver: request Felicia vs Sasquatch, tick, verify",
  log = "css_feature_check.log",
  marker = "CSS_FEATURE_DONE",
  require = { in_match = true, inputs = true },
}
if not run then return end
local log = run.log

Dev.check(run, not CharSelect.active(), "driver starts idle")
Dev.check(run, CharSelect.request(0x07, 0x0A), "request accepted")
Dev.check(run, not CharSelect.request(0x01, 0x05), "second request refused while busy")

local frames = 0
emu.registerafter(function()
  run.frame = run.frame + 1
  frames = frames + 1
  CharSelect.tick()

  if not CharSelect.active() and frames > 60 then
    log("# driver went idle after " .. frames .. " frames: " .. CharSelect.status())
    Dev.check(run, GamePhase.in_match(1), "ended in a live match")
    Dev.check(run, Dev.character(1) == "Felicia",
      string.format("P1 is %s (wanted Felicia)", tostring(Dev.character(1))))
    Dev.check(run, Dev.character(2) == "Sasquatch",
      string.format("P2 is %s (wanted Sasquatch)", tostring(Dev.character(2))))
    Dev.finish(run)
    emu.registerafter(nil)
  elseif frames > 6000 then
    log("# driver never went idle: " .. CharSelect.status())
    Dev.check(run, false, "driver completed within 6000 frames")
    Dev.finish(run)
    emu.registerafter(nil)
  end
end)
