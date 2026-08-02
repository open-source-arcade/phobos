--[[
  Verify GamePhase.on_css() against a real transition.

  css_probe.lua derived the detector from an A/B of sampled addresses. That
  shows the states are separable; it does NOT show the predicate built from them
  actually flips at the right moment. This drives the transition and asserts the
  predicate, so the detector is confirmed rather than inferred.

  RUN:
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_verify.lua \
      --log css_verify.log --marker CSS_VERIFY_DONE --timeout 200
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
