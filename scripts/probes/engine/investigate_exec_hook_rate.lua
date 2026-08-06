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

    lemalta --no-nuke test --alongside --lua scripts/probes/engine/investigate_exec_hook_rate.lua \
      --log exec_hook_rate.log --marker EXEC_RATE_DONE --timeout 300

  EXPECT: `SUMMARY: 8 passed, 0 failed`, and the number the whole file turns on
  is a RATE that must read ~1.000, not a count:

    #   counter advanced          300 ticks
    #   memory.registerexec       300 hits -> 1.000 per increment
    #   cpu.setbreak              300 hits -> 1.000 per increment

  ~1.000 MEANS HOOK FIRINGS ARE EXECUTION COUNTS. ~2.000 means speculative
  run-ahead steps are reaching Lua, and then EVERY exec-hook measurement in
  this project is doubled -- which is why the INTERPRETATION block prints a
  different paragraph for each case rather than leaving the reader to divide.

  AND 1.000 DOES NOT PROVE THE GATE WORKS. "run-ahead absent" and "run-ahead
  gated" both read 1.000, and an earlier version of this file asserted the
  former from exactly this number. Telling them apart needs
  `investigate_runahead_engaged.lua`, which the log points at.

  The speed-3 interleaving line is the second claim -- `firings per framecount`
  must contain at least one `2`, because one displayed frame computing a drawn
  tick AND a skipped one is exactly the case a framecount dedupe throws away.

  Three guards must pass before any rate is meaningful: the counter advanced in
  the ground-truth window, the hook fired at all, and the counter advanced in
  all three speed regimes.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE. `exec_hook_rate.log` does not
  exist in `scripts/probes/engine/`. A healthy 2026-07-31 run survives at the
  PRE-MOVE path `scripts/exec_hook_rate.log` -- 8 passed, 0 failed, 1.000 per
  tick at every address and speed, ground truth 300/300/300, speed-3
  interleaving `1 1 1 1 1 2 1 1 1 1 1 1 2 1`. It predates the move into
  `probes/engine/` and its own INTERPRETATION block still names the old
  `scripts/investigate_runahead_engaged.lua` path, so it is demonstrably a run
  of an older copy.

  FAIL LOOKS LIKE: a rate near 2.000 (the gate absent or regressed). A rate
  that collapses at turbo for both addresses -- hooks do not fire on undrawn
  ticks. `registerexec` and `cpu.setbreak` disagreeing on the same instruction
  -- a mechanism bug rather than a rate. `all-single=true any-double=false` at
  speed 3 -- the condition the speed-3 assertion was written to catch is gone.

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
-- What does MORE THAN ONE firing inside one emu.framecount() mean?
--
-- The answer INVERTED on 2026-07-31 and the stakes are high either way.
--
-- BEFORE: run-ahead stepped each displayed frame twice and both steps reached
-- Lua, so a second firing was the SPECULATIVE step. Keeping it was fine for
-- OBSERVING (both steps simulate the same inputs) and broken for ACTING -- a
-- joypad.set made there is undone by RunaheadLoadState(). That is exactly how
-- the blockstun sweep started timing out. The rule was "keep the first".
--
-- NOW: fbneo-rr 74377fd75 gates every Lua hook on !SpecIsResim(), so no
-- speculative step reaches a script at all. A second firing inside one
-- framecount is therefore a SECOND REAL LOGIC TICK -- at turbo one displayed
-- frame legitimately computes a drawn tick and a skipped one. "Keep the
-- first" now DROPS it, which is the 0.909/tick and 41 gaps
-- verify_tick_stream_rate.lua measured at speed 3.
--
-- So the trace below is printed rather than assumed, and the assertion is on
-- the CURRENT contract: one firing per framecount at speed 0 (nothing
-- speculative leaks), and a mix of 1s and 2s at turbo (real extra ticks).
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
  -- At speed 0 every displayed frame computes exactly one logic tick, and
  -- speculation is gated out, so every framecount must show exactly ONE
  -- firing. At turbo a displayed frame can compute two ticks, so a mix of 1s
  -- and 2s is the expected shape -- and every one of those is real.
  local all_one, any_two = true, false
  for _, fc in ipairs(order) do
    if per_fc[fc] ~= 1 then all_one = false end
    if per_fc[fc] >= 2 then any_two = true end
  end
  return all_one, any_two
end

local all_one_0 = trace_at(0, 12)
local all_one_3, any_two_3 = trace_at(3, 16)

run.log("# RULE")
run.log("#   Every firing is a REAL logic tick -- speculative steps are gated")
run.log("#   out of Lua entirely (fbneo-rr 74377fd75, !SpecIsResim()).")
run.log("#   So a framecount carrying TWO firings computed TWO ticks, and a")
run.log("#   dedupe keyed on emu.framecount() throws the second one away.")
Dev.check(run, all_one_0,
  "speed 0: exactly one firing per framecount (no speculative step leaks through)")
run.log(("#   speed 3: all-single=%s any-double=%s (a double is one displayed"):
  format(tostring(all_one_3), tostring(any_two_3)))
run.log("#   frame computing a drawn tick AND a skipped one -- both real)")
-- The turbo shape is the whole reason the tick stream cannot key on
-- framecount. If this stops being true, verify_tick_stream_rate's speed-3
-- assertion has lost the condition it was written to catch.
Dev.check(run, any_two_3,
  "speed 3: at least one framecount computes two logic ticks (the case a "
  .. "framecount dedupe would drop)")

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

-- THE FINDING. Both addresses fire at the SAME rate, so the rate is a property
-- of the emulator's stepping and not of where the hook sits -- the opposite of
-- what commit ccb59e8 concluded from the shared-rts shape of 0x8E6A. It read
-- 2.000 while speculative steps reached Lua and reads 1.000 now that they are
-- gated out (fbneo-rr 74377fd75).
local same = math.abs(old0 - new0) < 0.02
  and math.abs(old3 - new3) < 0.02 and math.abs(old6 - new6) < 0.02
Dev.check(run, same,
  ("both addresses fire at the same rate (%.3f/%.3f, %.3f/%.3f, %.3f/%.3f)")
    :format(old0, new0, old3, new3, old6, new6))
Dev.check(run, new0 > 0.95 and new3 > 0.95 and new6 > 0.95,
  "the rate does not collapse at turbo (hooks DO fire on undrawn ticks)")

run.log("# INTERPRETATION")
if new0 > 1.5 then
  run.log("#   ~2.000 per tick at every address and speed. Speculative steps are")
  run.log("#   REACHING LUA: fbneo-rr steps each displayed frame twice")
  run.log("#   (run.cpp:380-393) and discards the second. Hook firings are not")
  run.log("#   execution counts. Expected only if the !SpecIsResim() gate")
  run.log("#   (74377fd75) is absent or regressed.")
else
  run.log("#   ~1.000 per tick. Hook firings ARE execution counts, so any 2x in")
  run.log("#   a measurement is coming from elsewhere.")
  run.log("#   THIS ALONE DOES NOT SAY THE GATE WORKS -- 'run-ahead absent' and")
  run.log("#   'run-ahead gated' both read 1.000, and an earlier version of this")
  run.log("#   file asserted the former from exactly this number. To tell them")
  run.log("#   apart you need emu.resim_steps() to have MOVED while")
  run.log("#   emu.is_resim() never read true inside a hook:")
  run.log("#   scripts/probes/engine/investigate_runahead_engaged.lua does that.")
end
Dev.finish(run)
