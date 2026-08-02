--[[
  Does an exec hook fire exactly once per logic tick, and at WHICH address?

  WHY THIS EXISTS. The plan for a per-tick C++ recorder is to drive sampling
  from the m68k exec surface (CallLuaExec, src/cpu/m68000_intf.cpp:1063) instead
  of once per RunFrame, because above game_speed 0 a frame carries one to two
  logic ticks and the shipped panel loses about 21 of every 85 at turbo.

  THE PREMISE THAT HAS TO BE CHECKED FIRST. docs/game-loop.md #13 records an
  [OPEN]: TWO routines increment the logic tick counter 0xFF8081 --
  MainGameLoop at 0x008E10 and a second chain through 0x005050 -- and which one
  owns a live match is unresolved. A recorder hooked to the wrong one samples
  nothing; hooked to both without care it samples twice per tick. Neither
  failure looks like a failure in a recording: one produces a sparse ring and
  the other produces duplicate frames, and both render as plausible timelines.

  So this counts, per address, how many times an exec hook fires, and compares
  the total against the tick counter's OWN advance over the same window. The
  counter is the referee; the hooks are the thing on trial.

  WHAT A PASS LOOKS LIKE. Over a window of N ticks:
    * at least one address fires, or the whole exec-hook approach is dead
    * the winning address fires exactly N times -- once per tick, no more
  A hook that fires 2N times is as disqualifying as one that fires 0.

    lemalta test --alongside --lua scripts/probes/engine/investigate_tick_exec_site.lua \
      --log tick_exec_site.log --marker TICK_EXEC_DONE --timeout 200
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "which PC fires once per logic tick?",
  log = "tick_exec_site.log", marker = "TICK_EXEC_DONE",
  savestate = "zabel",
  require = { in_match = true },
}
if not run then return end
local log = run.log

-- The two candidates from docs/game-loop.md #13, plus the routine entries they
-- sit in, so a miss can be told from a near-miss.
local SITES = {
  { name = "MainGameLoop+4 (0x008E10)", addr = 0x008E10 },
  { name = "MainGameLoop  (0x008E0C)",  addr = 0x008E0C },
  { name = "second chain  (0x005050)",  addr = 0x005050 },
}

local TICK_COUNTER = 0xFF8081

local hits = {}
for _, s in ipairs(SITES) do
  hits[s.addr] = 0
  memory.registerexec(s.addr, function()
    hits[s.addr] = hits[s.addr] + 1
  end)
end

-- Run a fixed number of FRAMES and let the tick counter say how many ticks that
-- was. Deliberately not "run N ticks": the whole point is that frames and ticks
-- are different clocks, and assuming they match is the bug being hunted.
local FRAMES = 120
local t0 = memory.readbyte(TICK_COUNTER)
local wraps, prev = 0, t0
for _ = 1, FRAMES do
  emu.frameadvance()
  local t = memory.readbyte(TICK_COUNTER)
  if t < prev then wraps = wraps + 1 end
  prev = t
end
local ticks = (prev - t0) + wraps * 256

log(("# %d frames carried %d logic ticks (counter 0x%02X -> 0x%02X, %d wrap(s))")
  :format(FRAMES, ticks, t0, prev, wraps))
Dev.check(run, ticks > 0, "the logic tick counter advanced at all")

local best, best_n = nil, -1
for _, s in ipairs(SITES) do
  local n = hits[s.addr]
  log(("#   %-28s fired %5d  (%.3f per tick)")
    :format(s.name, n, ticks > 0 and (n / ticks) or 0))
  if n > best_n then best, best_n = s, n end
end

Dev.check(run, best_n > 0,
  "at least one candidate address fires -- the exec surface reaches the tick site")
if best_n > 0 then
  Dev.check(run, best_n == ticks,
    ("%s fires exactly once per tick (%d fired, %d ticks)")
      :format(best.name, best_n, ticks))
end

-- Report every address on the tick clock, not just the winner.
--
-- 0x008E0C and 0x008E10 both firing once per tick is EXPECTED and is not a
-- double-count risk: they are four bytes apart in one basic block, so they are
-- two points on the same instruction stream, not two competing tick sites. The
-- question that matters is whether a SECOND, independent chain also ticks --
-- because a C++ hook covering both would sample twice per tick, and a
-- recording with every frame duplicated still renders as a plausible timeline.
local on_clock = {}
for _, s in ipairs(SITES) do
  if hits[s.addr] == ticks and ticks > 0 then on_clock[#on_clock + 1] = s.name end
end
log("# addresses firing exactly once per tick: " ..
    (#on_clock > 0 and table.concat(on_clock, ", ") or "NONE"))

-- THE [OPEN] FROM docs/game-loop.md #13, settled here. Two routines increment
-- 0xFF8081 and it was unresolved which owns a live match. During gameplay the
-- 0x005050 chain does not execute at all, so MainGameLoop owns the tick and a
-- recorder can hook it alone.
Dev.check(run, hits[0x005050] == 0,
  ("the 0x005050 chain does NOT run during a match (%d hits) -- MainGameLoop owns the tick")
    :format(hits[0x005050]))

Dev.finish(run)
