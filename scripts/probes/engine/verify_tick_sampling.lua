--[[
  Two ways to sample a tick. Do they see the same thing?

  THE DISAGREEMENT. verify_wakeup_coach steps a knockdown with emu.frameadvance()
  and watches the model's countdown move 26, 24, 22, 20, 20, 18 -- so the
  absolute actionable tick it implies alternates by one, twelve times in one
  knockdown. verify_actionable_total watches the same countdown through the
  frameskip service and finds it exact: 26 of 26, every tick equal to
  `finish - i`. Same model, same character, opposite answers.

  Only one of those can be a description of the game, and it matters which: the
  live coach judges the player against this number.

  THREE THINGS COULD EXPLAIN IT, and they are distinguishable:

    A. a frameadvance boundary is not one tick. If the game computes two logic
       ticks in a frame -- or none -- the loop that assumed 1:1 is counting the
       wrong clock, and the "drift" is the loop's, not the model's.
    B. the two sample at different POINTS inside a tick. The service hooks
       0x008E26, post-dispatch; a coroutine resumes at the frame boundary. If
       the animation cursor is updated between those, each reads a different
       half of the same tick.
    C. the model really is inconsistent, and verify_actionable_total's oracle
       happens not to expose it.

  This settles A first, because it is the cheapest and would make B and C moot.
  It joins both samplers on the GAME's own tick counter (0xFF8081) rather than on
  any local count -- the whole question is which local count is wrong.

    VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
      --lua scripts/probes/engine/verify_tick_sampling.lua \
      --log tick_sampling.log --marker SAMPLING_DONE --timeout 250
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Frameskip = require 'scripts.state.frameskip'
local Feed      = require 'scripts.state.wakeup-feed'

local run = Dev.begin{
  title = "does a frameadvance boundary equal one logic tick?",
  log = "tick_sampling.log", marker = "SAMPLING_DONE",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player
local SPEED_ADDR = MemoryMap.SYSTEM_BASE + 0x116

local function tickcount() return memory.readbyte(Frameskip.COUNTER_ADDR) end
local function actionable()
  local pub = vsav.publishedlanes and vsav.publishedlanes(0, 8) or nil
  return pub and pub.actionable and pub.actionable.frames or nil
end

-- SERVICE SIDE: one sample per logic tick, at the hook the live stack uses.
local byService = {}
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end
local unsub = frameskip.get_current_frame_frameskip_data():subscribe(function()
  Feed.publish()
  local t = tickcount()
  byService[#byService + 1] = { tick = t, act = actionable(),
                                landed = memory.readbyte(P1 + P.LANDED_STATE),
                                sub = memory.readbyte(P1 + P.MOVE_SUBSTATE) }
end)

-- BOUNDARY SIDE: one sample per emu.frameadvance().
local byBoundary = {}
local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6
local p2dir = key("P2 " .. (p2_toward == 4 and "Left" or "Right"))

local function step(keys)
  pcall(memory.writebyte, SPEED_ADDR, 0)   -- re-asserted; the game rewrites it
  pcall(joypad.set, keys or {})
  emu.frameadvance()
  byBoundary[#byBoundary + 1] = { tick = tickcount(), act = actionable(),
                                  landed = memory.readbyte(P1 + P.LANDED_STATE),
                                  sub = memory.readbyte(P1 + P.MOVE_SUBSTATE) }
end

for _ = 1, 40 do step{ [p2dir] = true } end
for _ = 1, 6  do step{ [key("P2 Down")] = true, [key("P2 Strong Kick")] = true } end
for _ = 1, 160 do step{} end
if unsub then unsub() end

Dev.check(run, memory.readbyte(SPEED_ADDR) == 0,
  ("the speed stayed pinned at 0 (byte %d)"):format(memory.readbyte(SPEED_ADDR)))
Dev.check(run, #byBoundary > 100 and #byService > 100,
  ("both samplers ran (boundary %d, service %d)"):format(#byBoundary, #byService))

log(("# samples: boundary %d, service %d"):format(#byBoundary, #byService))

-- A. IS A BOUNDARY ONE TICK? The counter is a byte and wraps at 256, so the
-- delta is taken mod 256 -- reading a wrap as a 255-tick jump would invent the
-- very anomaly this is looking for.
local deltas = {}
for i = 2, #byBoundary do
  local d = (byBoundary[i].tick - byBoundary[i - 1].tick) % 256
  deltas[d] = (deltas[d] or 0) + 1
end
local keys_sorted = {}
for d in pairs(deltas) do keys_sorted[#keys_sorted + 1] = d end
table.sort(keys_sorted)
local desc = {}
for _, d in ipairs(keys_sorted) do
  desc[#desc + 1] = ("%d tick(s) x%d"):format(d, deltas[d])
end
log("# ticks advanced per frameadvance: " .. table.concat(desc, ", "))

Dev.check(run, deltas[1] ~= nil,
  "at least some frames advanced exactly one tick")
Dev.check(run, (deltas[2] or 0) == 0 and (deltas[0] or 0) == 0,
  ("EVERY frameadvance advanced exactly one tick at speed 0 "
   .. "(saw %d frames of 2 ticks, %d of 0)")
    :format(deltas[2] or 0, deltas[0] or 0))

-- B. WHERE THEY DISAGREE, joined on the game's own counter. Only ticks the
-- service saw once and the boundary saw once are comparable; anything else is
-- symptom A and is reported as such rather than mixed in.
local svc = {}
for _, s in ipairs(byService) do
  if svc[s.tick] == nil then svc[s.tick] = s else svc[s.tick] = "dup" end
end

local compared, disagreed, shown = 0, 0, 0
for _, b in ipairs(byBoundary) do
  local s = svc[b.tick]
  if type(s) == "table" and b.sub == 10 and s.sub == 10 then
    compared = compared + 1
    if s.act ~= b.act then
      disagreed = disagreed + 1
      if shown < 6 then
        shown = shown + 1
        log(("#   tick %3d landed %d: service says %s, boundary says %s")
          :format(b.tick, b.landed, tostring(s.act), tostring(b.act)))
      end
    end
  end
end
log(("# comparable downed ticks: %d, disagreeing: %d"):format(compared, disagreed))

Dev.check(run, compared > 10,
  ("there were downed ticks both samplers saw (%d)"):format(compared))
Dev.check(run, disagreed == 0,
  ("the two samplers report the SAME countdown on the same tick "
   .. "(%d of %d disagree)"):format(disagreed, compared))

Dev.finish(run)
