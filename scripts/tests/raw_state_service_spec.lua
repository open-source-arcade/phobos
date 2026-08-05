--[[
  Spec for scripts/state/rawStateService.lua's tick/frame arithmetic.

  This module had NO spec at all, which is how its clock came to be wrong at 15
  of the 16 game speeds without anything noticing. It reaches two user-visible
  surfaces (the console input log and the dash-attack-cancel HUD), so "untested"
  was not the same as "unused".

  WHAT THIS COVERS AND WHAT IT DOES NOT. `get_frame_from_tick` is exported and
  pure, so it is testable here. The `framer` advance rule is inline in a
  subscription inside `registerStart` and is NOT reachable from the plain
  runner -- see the note at the end for what would actually cover it.

  Run: lua scripts/tests/run.lua
]]

local H = require("harness")

-- The module builds Reactive signals at require time but touches no emulator
-- API until registerStart, so requiring it here is safe.
local Raw = require("scripts.state.rawStateService")
local frame_of = Raw.get_frame_from_tick

-- Reference triple, all from one tick: tick 100 was frame 75, at cycle 0.
-- The 4:3 ratio is speed 8's, which is what this function hardcodes.
local T, F, C = 100, 75, 0

H.test("rawStateService: the reference tick returns its own frame", function()
  H.assert.eq(frame_of(T, T, F, C), F,
    "asking about the known tick cannot need any walking")
end)

H.test("rawStateService: walking back one whole cycle loses exactly one frame", function()
  -- 4 ticks back is 3 frames back at speed 8: one of the four is not drawn.
  H.assert.eq(frame_of(T - 4, T, F, C), F - 3)
  H.assert.eq(frame_of(T - 8, T, F, C), F - 6)
end)

H.test("rawStateService: the held frame is the tick ENTERING cycle 2", function()
  -- Cycle 1 is the skipped tick; the drawn-frame counter does not advance on
  -- the tick AFTER it, i.e. on the 1 -> 2 transition. With T at cycle 0 the
  -- ticks walk backwards 0, 3, 2, 1 -- so the held step is T-3 -> T-2, NOT
  -- T-2 -> T-1. Getting that wrong is what this test caught on its first run.
  local c3 = frame_of(T - 1, T, F, 0)
  local c2 = frame_of(T - 2, T, F, 0)
  local c1 = frame_of(T - 3, T, F, 0)
  H.assert.eq(c2 - c1, 0,
    "entering cycle 2 (from the skipped cycle 1) does NOT advance the frame -- "
    .. "this is the whole rule")
  H.assert.eq(c3 - c2, 1, "cycle 2 -> 3 is an ordinary drawn frame")
end)

H.test("rawStateService: monotonic -- an earlier tick is never a later frame", function()
  local prev = frame_of(T, T, F, C)
  for back = 1, 40 do
    local f = frame_of(T - back, T, F, C)
    H.assert.ok(f <= prev,
      ("tick %d gave frame %d after tick %d gave %d -- frames must not go "
       .. "backwards as ticks do"):format(T - back, f, T - back + 1, prev))
    prev = f
  end
end)

-- ----------------------------------------------------------- the sign error

H.test("rawStateService: a FUTURE target terminates and is consistent", function()
  -- THIS IS THE REGRESSION. The negative-delta branch read
  --   known_tick + 4 * math.ceil(tick_delta / 4)
  -- with tick_delta already NEGATIVE, so it stepped the reference AWAY from a
  -- future target and recursed with a larger-magnitude negative delta --
  -- forever. Note the failure mode: before the fix this test does not fail, it
  -- HANGS, so a timeout in the runner is the signal, not a red line.
  H.assert.eq(frame_of(T + 4, T, F, C), F + 3,
    "four ticks forward is three frames forward, same ratio as backwards")
  H.assert.eq(frame_of(T + 8, T, F, C), F + 6)
end)

H.test("rawStateService: forward and back agree about the same tick", function()
  -- Ask for tick T+4 from T, then ask for T from that answer. A consistent
  -- walker round-trips; one that mishandles a sign does not.
  local fwd = frame_of(T + 4, T, F, C)
  H.assert.eq(frame_of(T, T + 4, fwd, C), F,
    "the walk must be reversible -- T -> T+4 -> T returns the original frame")
end)

--[[ NOT COVERED HERE, and worth stating rather than implying.

  `framer`'s advance rule now watches the game's own drawn-frame counter
  (0xFF80B4, arriving as `animation_frame_counter` on the frameskip service's
  emission) instead of the old hardcoded `if cycle ~= 2`. That rule lives inside
  a subscription created in registerStart and needs a live emulator, so no spec
  in this runner can reach it.

  WHAT WOULD COVER IT: a probe that loads the training stack, subscribes to
  `globals.modules.truth.framer`, and asserts

    * at game_speed 0 -- which the harness pins -- framer advances on EVERY
      tick. The old rule dropped one in four, so this single assertion is
      exactly the regression;
    * at a non-zero speed, framer's advance count over N ticks equals
      N - #Frameskip.upcoming_skips(speed, start_counter, N).

  The first is the one that matters and it is cheap; it is unwritten because a
  probe cannot currently load the training stack through Dev.begin.
]]
