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

  EXPECT: `SUMMARY: 9 passed, 0 failed`, and three lines carry the claims:

    # ticks advanced per frameadvance: 1 tick(s) x205
    # service firing: 206 tick(s) seen once, 0 seen MORE than once, 1 tick(s)
    #   the game passed and it never saw
    #   offset +1 on 25 tick(s)

  `1 tick(s) x205` ALONE is the headline: at speed 0 every frameadvance is
  exactly one logic tick, so a probe may sample on the frame boundary without
  every duration coming out doubled. A second entry in that list (`2 tick(s)
  x40`) means the speed pin did not hold and the run is measuring turbo.

  `0 seen MORE than once` and `1 ... never saw` are the frameskip service's
  own rate. The single unseen tick is the one before the subscription
  attached, and the check says so; a second unseen tick is a service that
  skips.

  THE +1 IS EXPECTED, NOT A DEFECT. The publication is one tick older than the
  counter read beside it, which is a join between two samplers rather than a
  moving model -- so what is asserted is that the offset is SINGLE and
  CONSTANT, not that it is zero.

  [MEASURED 2026-08-03] `tick_sampling.log` beside this file (Morrigan): 9
  passed, 0 failed; 206 samples from both samplers, `1 distinct offsets`,
  `offset 1`.

  ONE ARITHMETIC ODDITY IN THAT LOG, so it is not read as an inconsistency:
  `# comparable downed ticks: 27, disagreeing: 27` sits above `offset +1 on 25
  tick(s)`. The two rows missing from the offset tally are ones where a
  sampler's figure was not a number -- visible as `service says 27, boundary
  says nil` -- which counts as a disagreement but has no offset to bucket.

  FAIL LOOKS LIKE: `2 tick(s) x40` in the per-frameadvance list, or a nonzero
  `seen MORE than once`. `(%d distinct offsets)` above 1, or a single offset
  that is not +1 -- that is the model moving under one sampler rather than the
  join being off by a constant, and the live coach would carry the drift.
  `both samplers ran (boundary 0, service 0)` means nothing was measured.

]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Frameskip = require 'scripts.state.frameskip'
local Feed      = require 'scripts.state.phase-feed'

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

-- 0. DOES THE SERVICE ACTUALLY FIRE ONCE PER TICK?
--
-- This was ASSUMED, not measured -- inherited from the docs and from
-- verify_actionable_total coming out exact, which is consistent with per-tick
-- firing but does not establish it. The assumption is load-bearing: the live
-- coach steps off this service, so if it fires per FRAME then the coach has
-- exactly the drift being blamed on frame-stepping probes, and the reassurance
-- that "the live path is the exact one" is worth nothing.
--
-- Measured against the game's own counter: a tick the service saw twice means
-- it is not per-tick; a tick it never saw means it is missing them.
local seenTimes = {}
for _, s0 in ipairs(byService) do
  seenTimes[s0.tick] = (seenTimes[s0.tick] or 0) + 1
end
local twice, once = 0, 0
for _, n in pairs(seenTimes) do
  if n > 1 then twice = twice + 1 else once = once + 1 end
end

-- Ticks the game actually passed through, from the boundary sampler's own
-- sequence -- it is the one that walks the counter forward.
local missed = 0
for i = 2, #byBoundary do
  local prev, cur = byBoundary[i - 1].tick, byBoundary[i].tick
  local gap = (cur - prev) % 256
  for k = 1, gap do
    local t = (prev + k) % 256
    if seenTimes[t] == nil then missed = missed + 1 end
  end
end

log(("# service firing: %d tick(s) seen once, %d seen MORE than once, "
     .. "%d tick(s) the game passed and it never saw")
  :format(once, twice, missed))
Dev.check(run, twice == 0,
  ("the frameskip service fires at most ONCE per logic tick (%d ticks got two)")
    :format(twice))
-- One unseen tick is the subscription boundary: the first sample is taken
-- before the callback is attached. More than that would be a real gap.
Dev.check(run, missed <= 1,
  ("...and never skips one, bar the tick before it was attached (%d unseen)")
    :format(missed))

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
local offsets = {}
for _, b in ipairs(byBoundary) do
  local s = svc[b.tick]
  if type(s) == "table" and b.sub == 10 and s.sub == 10 then
    compared = compared + 1
    if s.act ~= b.act then
      disagreed = disagreed + 1
      if type(s.act) == "number" and type(b.act) == "number" then
        local d = b.act - s.act
        offsets[d] = (offsets[d] or 0) + 1
      end
      if shown < 6 then
        shown = shown + 1
        log(("#   tick %3d landed %d: service says %s, boundary says %s")
          :format(b.tick, b.landed, tostring(s.act), tostring(b.act)))
      end
    end
  end
end
log(("# comparable downed ticks: %d, disagreeing: %d"):format(compared, disagreed))

local distinct, only = 0, nil
for d, n in pairs(offsets) do
  distinct = distinct + 1; only = d
  log(("#   offset %+d on %d tick(s)"):format(d, n))
end

Dev.check(run, compared > 10,
  ("there were downed ticks both samplers saw (%d)"):format(compared))

-- A CONSTANT OFFSET IS A JOIN ARTEFACT; a varying one would be the model.
--
-- The boundary sampler reads the tick counter AFTER the frame completes, but
-- the publication it reads was made by the service DURING that frame -- so it
-- pairs a newer counter with an older projection and every reading is exactly
-- one high. That is this probe's join being wrong, not the countdown.
--
-- The distinction is the whole point: a single offset means both samplers see
-- one consistent countdown and merely label it differently; a spread of offsets
-- would mean the model moves under one of them.
Dev.check(run, distinct == 1,
  ("the disagreement is a SINGLE constant offset, not a spread "
   .. "(%d distinct offsets)"):format(distinct))
Dev.check(run, only == 1,
  ("...and it is exactly +1 -- the publication is one tick older than the "
   .. "counter read beside it (offset %s)"):format(tostring(only)))

Dev.finish(run)
