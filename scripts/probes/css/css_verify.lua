--[[
  Verify GamePhase.on_css() against a real transition.

  css_probe.lua derived the detector from an A/B of sampled addresses. That
  shows the states are separable; it does NOT show the predicate built from them
  actually flips at the right moment. This drives the transition and asserts the
  predicate, so the detector is confirmed rather than inferred.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_verify.lua \
      --log css_verify.log --marker CSS_VERIFY_DONE --timeout 200

  Log lands at scripts/probes/css/css_verify.log.

  SEVEN Dev.checks, in two groups. Four run immediately, while the match is
  still up: in_match(1), NOT on_css(), name() == "match", match_begun(). Three
  run after the transition: on_css() became true, in_match(1) false, name() ==
  "css". The first group is the CONTROL and it is what stops the second from
  being vacuous -- a predicate that is simply always true would pass "on_css()
  became true" on its own and tell you nothing. `saw_css` is sampled across
  frames 421..600 rather than on one frame, so a detector that only holds for
  a single frame does not count as a pass either.

  EXPECT: SUMMARY: 7 passed, 0 failed, and the state line

    # after the transition: phase=css  csTimer=0x17  charActive=false/false
      animPtr=0x00000000

  [MEASURED] dev-scripts/css_verify.log, 2026-07-26, P1=Demitri P2=Morrigan.
  That log predates the move of these probes out of dev-scripts/ and is
  gitignored, so it may not be on your disk.

  csTimer is the per-player CHARSELECT_TIMER (+0x26), a live one-per-second
  countdown from 0x1E sampled at frame 600 -- a different value there is NOT a
  failure. charActive=false/false and animPtr=0x00000000 are the load-bearing
  parts of that line.

  FAIL LOOKS LIKE: "on_css() false during a match" failing -- the detector is
  true on something that is not CSS, and every downstream use of it is wrong;
  or `saw_css` false while "in_match() false" passes, which says the game left
  the match but landed somewhere on_css() correctly refuses (title, attract,
  continue) rather than on character select. A run where all four in-match
  checks fail means the rig never started in a match at all, and the whole A/B
  is meaningless -- Dev.begin's `require = { in_match = true }` should have
  caught that first.
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "GamePhase.on_css() verification",
  log = "css_verify.log",
  marker = "CSS_VERIFY_DONE",
  require = { in_match = true },
}
if not run then return end
local log = run.log

-- While in a match, the CSS detector must be false and in_match true.
Dev.check(run, GamePhase.in_match(1), "in_match() true during a match")
Dev.check(run, not GamePhase.on_css(), "on_css() false during a match")
Dev.check(run, GamePhase.name() == "match", "phase() reports 'match'")
Dev.check(run, GamePhase.match_begun(), "match_begun() true during a match")

local TRIGGER, SETTLE, DONE = 60, 420, 600
local saw_css, saw_phase = false, nil

emit = nil
emu.registerafter(function()
  run.frame = run.frame + 1

  if run.frame == TRIGGER then
    log("# forcing return to character select")
    memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)

  elseif run.frame > SETTLE and run.frame <= DONE then
    -- Sample across a window rather than one frame: a detector that only holds
    -- on a single frame would be useless to a caller polling it.
    if GamePhase.on_css() then saw_css = true end
    saw_phase = GamePhase.name()

  elseif run.frame > DONE then
    log(string.format("# after the transition: phase=%s  csTimer=0x%02X  "
                      .. "charActive=%s/%s  animPtr=0x%08X",
      tostring(saw_phase), GamePhase.charselect_timer(1),
      tostring(GamePhase.char_active(1)), tostring(GamePhase.char_active(2)),
      GamePhase.anim_pointer(1)))

    Dev.check(run, saw_css, "on_css() became true after the CSS transition")
    Dev.check(run, not GamePhase.in_match(1), "in_match() false once out of the match")
    Dev.check(run, saw_phase == "css", "phase() reports 'css' after the transition")
    Dev.finish(run)
    emu.registerafter(nil)
  end
end)
