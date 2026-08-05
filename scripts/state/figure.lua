--[[
  A figure: a duration on BOTH clocks, with how strongly it is held.

  THE PROBLEM THIS SOLVES. A training tool answers the same question two ways
  and until now they were two systems producing two numbers on one screen:

    real-time / empirical  counted from what just happened. Always available,
                           always yields a figure, may be off by a frame.
                           trainers/framedata.lua.
    verified / derived     computed from the program image. Exact, or withheld.
                           state/phase-model.lua.

  They look like rivals and are not, because THE VERIFIED ANSWER IS FULLY
  DERIVABLE -- including the DISPLAYED-frame count, which is the part that was
  being counted for want of a rule:

    * how many TICKS an animation frame lasts is the +0x00 duration byte
      (516 frames, all 15 characters, 0 wrong -- verify_anim_dwell)
    * which ticks are DRAWN is bit(counter % 32) of PATTERNS[speed % 16],
      decoded from 0x008E4C (state/frameskip.lua)
    * where in the 32-tick cycle we are is 0xFF8081, readable now

  So ticks -> frames is arithmetic, not measurement. framedata.lua's hardcoded
  `delay = {startup = -1, atk_recover = 1, hit_recover = 1}` fudge factors exist
  precisely because it counts displayed frames while blind to the pattern.

  WHAT A FIGURE IS:

    { ticks   = 36,                 -- logic-tick duration
      frames  = 27,                 -- DISPLAYED frames (ticks minus skips)
      skipped = { 3, 7, 11, ... },  -- OFFSETS from the start that never draw
      speed   = 8, at = 12,         -- what it was computed against
      evidence = <Evidence claim> }

  Both views are then one figure rendered two ways rather than two systems:
  the derived side fills ticks/frames/skipped, and the real-time side calls
  `observe` on the SAME figure. A disagreement is then recorded instead of
  being lost to having two surfaces.

  FOUR RULES, each one paid for:

  * NEVER RETURN A BARE NUMBER. A figure without its evidence level is the
    thing this codebase keeps getting wrong.
  * WITHHOLD RATHER THAN ESTIMATE. An unknown speed pattern returns nil, not a
    guess -- "an advantage figure that looks precise is worse than none: it is
    the number a player would actually act on."
  * REPORT BOTH CLOCKS. ticks and frames differ by up to 1.33x (measured:
    speed 0 -> 64 ticks / 64 frames; speed 8 -> 85 ticks / 64 frames). A figure
    that does not say which clock it is on has been wrong here before.
  * A CONFLICT IS A RESULT, NOT AN ERROR. Surface it; do not pick a side.

  Pure: no emulator, no io, no globals. Testable in the plain runner.
]]

local Frameskip = require 'scripts.state.frameskip'
local Evidence  = require 'scripts.state.evidence'

local Figure = {}

--[[ Derive a figure from a tick count.

  `ticks` is the logic-tick duration. `speed` is game_speed (0xFF8116) and `at`
  is the frame counter (0xFF8081) AT THE TICK THE FIGURE STARTS -- not now, and
  not a frame count. Those differ by up to a factor of two at turbo, which is
  the entire reason this module exists.

  `level` defaults to ROM: a figure derived from the duration byte and the
  frameskip pattern is decoded from the program image, not observed. A caller
  deriving from something weaker must say so.

  Returns nil when it cannot answer:
    - ticks is nil or negative
    - the speed has no known pattern

  nil is a refusal, not a zero. A zero-tick figure is legitimate (0 frames,
  nothing skipped) and is returned as one.
]]
function Figure.of(ticks, speed, at, level, source)
  if type(ticks) ~= "number" or ticks < 0 then return nil end
  if type(speed) ~= "number" or type(at) ~= "number" then return nil end

  -- nil and empty mean different things here and frameskip.lua says so: an
  -- empty list claims "all of these are drawn", nil claims nothing at all.
  local skipped = Frameskip.upcoming_skips(speed, at, ticks)
  if not skipped then return nil end

  return {
    ticks    = ticks,
    frames   = ticks - #skipped,
    skipped  = skipped,
    speed    = speed,
    at       = at,
    evidence = Evidence.new(level or Evidence.ROM, source),
  }
end

--[[ Feed a real-time count at the same figure.

  `live_frames` is what an empirical counter actually saw, on the DISPLAYED
  clock -- that is what such counters can see. Agreement is exact: a frame
  count is an integer and "close" is how a fudge factor gets born.

  Evidence does the rest, and its ROM rule is the one that matters here: a
  disagreement against a ROM claim raises `conflicts` and records
  "live data disagrees with ROM -- check the reader", WITHOUT moving the
  claim. The program image is the authority; a mismatch is a finding about
  the reader.

  Returns the figure, mutated in place, so this composes in a per-tick loop.
]]
function Figure.observe(fig, live_frames)
  if not fig then return nil end
  if type(live_frames) ~= "number" then return fig end
  fig.evidence = Evidence.observe(fig.evidence, live_frames == fig.frames)
  fig.live = live_frames
  return fig
end

-- True when a real-time count has been seen and did not match. Callers show
-- this rather than silently preferring one side.
function Figure.conflicted(fig)
  return fig ~= nil
     and fig.evidence ~= nil
     and (fig.evidence.conflicts or 0) > 0
end

--[[ The difference between two figures, on both clocks.

  This is what frame advantage is: defender.actionable minus attacker's. Kept
  here rather than in a caller so the withholding rule is applied once -- if
  either side is missing, the difference is missing, and the evidence of the
  result is the WEAKER of the two. A difference is never better evidenced than
  its worst term.
]]
function Figure.minus(a, b)
  if not (a and b) then return nil end
  local al = a.evidence and a.evidence.level or Evidence.TENTATIVE
  local bl = b.evidence and b.evidence.level or Evidence.TENTATIVE
  local weaker = (al < bl) and a.evidence or b.evidence
  return {
    ticks    = a.ticks - b.ticks,
    frames   = a.frames - b.frames,
    -- Deliberately NOT a skipped list: the difference of two intervals is not
    -- itself an interval on the cycle, and inventing one would be the
    -- "matching total is not a confirmed decomposition" mistake again.
    skipped  = nil,
    evidence = Evidence.new(weaker.level, weaker.source),
  }
end

-- One line for a panel or a log. Names both clocks, because a figure that does
-- not say which clock it is on has been misread here before.
function Figure.describe(fig)
  if not fig then return "withheld" end
  local s = ("%dt/%df"):format(fig.ticks, fig.frames)
  if fig.skipped and #fig.skipped > 0 then
    s = ("%s (-%d skipped)"):format(s, #fig.skipped)
  end
  return ("%s [%s]"):format(s, Evidence.describe(fig.evidence))
end

-- Display colour, straight through to Evidence so a panel shows confidence
-- without a legend -- and so the strip's ad-hoc `~` can retire.
function Figure.colour(fig)
  return Evidence.colour(fig and fig.evidence and fig.evidence.level
                         or Evidence.TENTATIVE)
end

return Figure
