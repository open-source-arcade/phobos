--[[
  How often does an exec hook actually fire, per LOGICAL TICK, at each
  frameskip setting?

  WHY THIS EXISTS (and why it is not folded into verify_tick_stream_rate.lua):
  that script verifies the frameskip SERVICE's contract -- one emission per
  logical frame -- and it now passes at speed 0 and fails at speed 3. Two
  incompatible explanations fit that result:

    (a) the new hook address (0x8E16) is wrong at turbo, i.e. a regression;
    (b) memory.registerexec() itself does not fire on ticks the emulator
        computes but never draws, in which case the stream has NEVER seen
        those ticks and the service's whole premise is wrong.

  Guessing between them is exactly the "measure before explaining" failure
  this repo keeps paying for. So: register BOTH addresses at once, at three
  speeds, and count. Two hooks in one run means the comparison is immune to
  run-to-run variation -- the control is built in rather than being a second
  run I have to trust matches the first.

  ANSWER (2026-07-30): NEITHER. Both addresses fire at an identical ~2.000
  per tick, at every speed, through both memory.registerexec and
  cpu.setbreak. Hooking 0x8E10 -- the instruction that increments the counter
  -- gave 599 hits for 300 increments, which no story about addresses can
  explain. The cause is RUN-AHEAD: with `nVidRunahead 1` (the shipped default
  in fbneo-rr/config/fbneo-active.ini) run.cpp:390-403 steps each displayed
  frame twice and discards the second with RunaheadLoadState(). Control run
  with nVidRunahead 0: 1.000 everywhere. The rolled-back step is also why
  LOGICAL_FRAME_COUNTER can be seen running BACKWARDS.

  This retires the explanation in commit ccb59e8 ("the frameskip hook sits on
  a bare shared rts"). 0x8E6A's four converging paths are alternatives within
  one call; it fires exactly once per tick.

  Consequence far beyond frameskip: EVERY exec-hook count in this project is
  doubled while run-ahead is on, including the 585 in
  scripts/state/breakpoint-catalog.lua and the behavioural hooks in
  dummyState.lua. A hook that COUNTS is wrong; a hook that only tests "did
  this ever fire" is safe, since zero stays zero -- which is why the +0x1C
  disproof (0x0182B4 fires zero times) survives unaffected.

  GROUND TRUTH for ticks is LOGICAL_FRAME_COUNTER (0xFF8081), incremented
  once per MainGameLoop iteration at 0x008E10. It is a byte, so it is sampled
  every drawn frame and unwrapped; at turbo 3 it advances ~4 per drawn frame,
  far short of the 256 that would alias.

  EXPECTED, if the emulator services exec hooks on every computed tick:
    0x8E16 -> 1.000 at every speed (once per MainGameLoop iteration)
    0x8E6A -> >1 at every speed (a shared rts; 1.937 was measured at speed 0)
  A rate that COLLAPSES at higher speed for BOTH addresses is explanation (b).

    lemalta --no-nuke test --lua scripts/investigate_exec_hook_rate.lua \
      --log exec_hook_rate.log --marker EXEC_RATE_DONE --timeout 300
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "exec-hook firings per logical tick, by frameskip setting",
  log = "exec_hook_rate.log", marker = "EXEC_RATE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  normal_speed = false,          -- the whole point is to vary it
  require = { in_match = true },
}
if not run then return end

local COUNTER    = MemoryMap.SYSTEM_BASE + 0x081
local SPEED_ADDR = MemoryMap.SYSTEM_BASE + 0x116

local SHARED_RTS  = 0x8E6A   -- the old hook: FrameSkip_Confirmation's return
local LOOP_RETURN = 0x8E16   -- the new hook: the return site in MainGameLoop

local hits = { [SHARED_RTS] = 0, [LOOP_RETURN] = 0 }
memory.registerexec(SHARED_RTS,  function() hits[SHARED_RTS]  = hits[SHARED_RTS]  + 1 end)
memory.registerexec(LOOP_RETURN, function() hits[LOOP_RETURN] = hits[LOOP_RETURN] + 1 end)

local prior_speed = memory.readbyte(SPEED_ADDR)

-- Count logical ticks by sampling the byte counter once per DRAWN frame and
-- unwrapping. Sampling per drawn frame is safe here precisely because the
-- thing under test is whether undrawn ticks are observable -- the counter is
-- read from RAM, not from a hook, so it sees them either way.
local function measure(speed, drawn_frames)
  memory.writebyte(SPEED_ADDR, speed)
  for _ = 1, 8 do emu.frameadvance() end
  hits[SHARED_RTS], hits[LOOP_RETURN] = 0, 0
  local prev, ticks = memory.readbyte(COUNTER), 0
  for _ = 1, drawn_frames do
    emu.frameadvance()
    local c = memory.readbyte(COUNTER)
    ticks = ticks + ((c - prev) % 256)
    prev = c
  end
  local r_old = ticks > 0 and hits[SHARED_RTS]  / ticks or -1
  local r_new = ticks > 0 and hits[LOOP_RETURN] / ticks or -1
  run.log(("# speed %d: %d logical ticks over %d drawn frames (%.2f ticks/drawn)")
    :format(speed, ticks, drawn_frames, ticks / drawn_frames))
  run.log(("#   0x8E6A shared rts   %6d hits -> %.3f per tick"):format(hits[SHARED_RTS], r_old))
  run.log(("#   0x8E16 loop return  %6d hits -> %.3f per tick"):format(hits[LOOP_RETURN], r_new))
  return ticks, r_old, r_new
end

local t0, old0, new0 = measure(0, 300)
local t3, old3, new3 = measure(3, 300)
local t6, old6, new6 = measure(6, 300)

-- ------------------------------------------------------------------
-- The airtight version of the same question.
--
-- Above, two DIFFERENT addresses returned IDENTICAL hit counts (597/597,
-- 658/658, 739/739) at ~1.99 per tick. Identical counts from unrelated
-- addresses cannot be a property of either address. So hook the one
-- instruction whose execution count IS the ground truth by definition:
--
--   0x008E10  addq.b #1, 0x81(a5)      ; LOGICAL_FRAME_COUNTER++
--
-- If the hook is faithful, hits == counter delta, exactly, always. Any other
-- answer is the hook mechanism miscounting, not the game behaving oddly --
-- there is no interpretation in which the byte increments a different number
-- of times than the instruction that increments it executes.
--
-- Then run the same instruction through cpu.setbreak(), the modern debugger
-- API, as an independent second mechanism. If registerexec doubles and
-- setbreak does not, the fix is a mechanism swap and this probe names it.
-- ------------------------------------------------------------------
memory.writebyte(SPEED_ADDR, 0)
for _ = 1, 8 do emu.frameadvance() end

local INCREMENT = 0x8E10
local exec_hits, brk_hits = 0, 0
memory.registerexec(INCREMENT, function() exec_hits = exec_hits + 1 end)
local brk_handle, brk_err
if cpu and cpu.setbreak then
  brk_handle, brk_err = cpu.setbreak(INCREMENT, "exec", function() brk_hits = brk_hits + 1 end)
end

local prev, ticks = memory.readbyte(COUNTER), 0
for _ = 1, 300 do
  emu.frameadvance()
  local c = memory.readbyte(COUNTER)
  ticks = ticks + ((c - prev) % 256)
  prev = c
end
memory.registerexec(INCREMENT, nil)
if brk_handle then cpu.clearbreak(brk_handle) end

run.log("# GROUND TRUTH: hooking 0x8E10, the counter's own increment instruction")
run.log(("#   counter advanced       %6d ticks"):format(ticks))
run.log(("#   memory.registerexec    %6d hits -> %.3f per increment")
  :format(exec_hits, ticks > 0 and exec_hits / ticks or -1))
if brk_handle then
  run.log(("#   cpu.setbreak           %6d hits -> %.3f per increment")
    :format(brk_hits, ticks > 0 and brk_hits / ticks or -1))
else
  run.log("#   cpu.setbreak           unavailable: " .. tostring(brk_err))
end
Dev.check(run, ticks > 100, "the counter advanced during the ground-truth window")
Dev.check(run, exec_hits > 0, "the registerexec hook fired at all")

-- ------------------------------------------------------------------
-- WHICH of the two firings is the confirmed one?
--
-- This is not academic. A stream that keeps the wrong one is fine for
-- OBSERVING (both steps simulate the same inputs) and broken for ACTING: a
-- joypad.set or memory write made during the speculative step is undone by
-- RunaheadLoadState(). That is exactly how the blockstun sweep started
-- timing out -- it drives P2's inputs from the stream.
--
-- From run.cpp the confirmed step comes FIRST within a displayed frame, so
-- the expected trace is: framecount F -> counter N (confirmed), then counter
-- N+1 (speculative); framecount F+1 -> N+1 (confirmed), N+2 (speculative).
-- Print it rather than assume it -- the rule the service needs depends on
-- whether emu.framecount() actually ticks once per displayed frame here.
-- ------------------------------------------------------------------
local function trace_at(speed, want)
  memory.writebyte(SPEED_ADDR, speed)
  for _ = 1, 8 do emu.frameadvance() end
  local trace, tracing = {}, true
  memory.registerexec(INCREMENT, function()
    if not tracing then return end
    trace[#trace + 1] = { fc = emu.framecount(), c = memory.readbyte(COUNTER) }
    if #trace >= want then tracing = false end
  end)
  local spun = 0
  while tracing and spun < 200 do emu.frameadvance(); spun = spun + 1 end
  memory.registerexec(INCREMENT, nil)

  run.log(("# INTERLEAVING at speed %d -- (framecount, LOGICAL_FRAME_COUNTER):"):format(speed))
  local line = {}
  for _, t in ipairs(trace) do line[#line + 1] = ("(%d,%d)"):format(t.fc, t.c) end
  run.log("#   " .. table.concat(line, " "))

  local per_fc, order = {}, {}
  for _, t in ipairs(trace) do
    if not per_fc[t.fc] then per_fc[t.fc] = 0; order[#order + 1] = t.fc end
    per_fc[t.fc] = per_fc[t.fc] + 1
  end
  local counts = {}
  for _, fc in ipairs(order) do counts[#counts + 1] = tostring(per_fc[fc]) end
  run.log(("#   firings per framecount: %s"):format(table.concat(counts, " ")))
  -- A skipped frame takes run.cpp's `else` branch -- ONE SpecStep, no
  -- run-ahead, nothing rolled back. A drawn frame takes the run-ahead branch
  -- and produces two. So a mix of 1s and 2s here is the expected shape under
  -- frameskip, and "first firing at each framecount" stays the right rule for
  -- both: it is the confirmed step either way.
  local all_two, any_one = true, false
  for _, fc in ipairs(order) do
    if per_fc[fc] ~= 2 then all_two = false end
    if per_fc[fc] == 1 then any_one = true end
  end
  return all_two, any_one
end

local all_two_0 = trace_at(0, 12)
local all_two_3, any_one_3 = trace_at(3, 16)

run.log("# RULE")
run.log("#   The FIRST firing at each emu.framecount() is the CONFIRMED step.")
run.log("#   The second (when there is one) is speculative and gets rolled back,")
run.log("#   so anything WRITTEN there -- joypad.set, a register clamp -- is undone.")
Dev.check(run, all_two_0, "speed 0: every framecount has exactly 2 firings (run-ahead pair)")
run.log(("#   speed 3: all-pairs=%s any-singleton=%s (a singleton is a SKIPPED"):
  format(tostring(all_two_3), tostring(any_one_3)))
run.log("#   frame -- run.cpp's else branch runs one SpecStep and no run-ahead)")

memory.writebyte(SPEED_ADDR, prior_speed)

-- The instrument must prove it could have failed: if the counter never moved,
-- or turbo never actually skipped anything, every rate below is meaningless.
Dev.check(run, t0 > 100 and t3 > 100 and t6 > 100, "the counter advanced in all three regimes")
-- Turbo raises logical ticks per DRAWN frame, but only modestly (1.00 / 1.10
-- / 1.23 measured for speeds 0 / 3 / 6) -- emu.frameadvance() is not pinned
-- to the draw gate as tightly as "one tick in four is never displayed" would
-- suggest. Assert the ordering, not a ratio; an earlier version of this check
-- demanded t3 > 1.5 * t0 and failed on a correct run.
Dev.check(run, t3 > t0 and t6 > t3,
  ("higher speed means more logical ticks per drawn frame (%d < %d < %d)"):format(t0, t3, t6))

-- THE FINDING. Both addresses fire at the SAME rate, and that rate is 1.000
-- with run-ahead off and 2.000 with it on. So the rate is a property of the
-- emulator's stepping, not of where the hook sits -- which is the opposite of
-- what commit ccb59e8 concluded from the shared-rts shape of 0x8E6A.
local same = math.abs(old0 - new0) < 0.02
  and math.abs(old3 - new3) < 0.02 and math.abs(old6 - new6) < 0.02
Dev.check(run, same,
  ("both addresses fire at the same rate (%.3f/%.3f, %.3f/%.3f, %.3f/%.3f)")
    :format(old0, new0, old3, new3, old6, new6))
Dev.check(run, new0 > 0.95 and new3 > 0.95 and new6 > 0.95,
  "the rate does not collapse at turbo (hooks DO fire on undrawn ticks)")

run.log("# INTERPRETATION")
if new0 > 1.5 then
  run.log("#   ~2.000 per tick at every address and speed. RUN-AHEAD IS ON:")
  run.log("#   fbneo-rr steps each displayed frame twice (run.cpp:390-403) and")
  run.log("#   discards the second via RunaheadLoadState(). Hook firings are")
  run.log("#   not execution counts. Set nVidRunahead 0 to see 1.000.")
else
  run.log("#   ~1.000 per tick. Run-ahead is off; hook firings ARE execution")
  run.log("#   counts, and any 2x in a measurement is coming from elsewhere.")
end
Dev.finish(run)
