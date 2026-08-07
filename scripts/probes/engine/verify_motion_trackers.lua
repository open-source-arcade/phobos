--[[
  Are the per-move MOTION TRACKERS live in RAM, and is the window really 14..19?

  docs/input-system-decoded.md makes three claims that were read out of the ROM
  and never observed running. All three are load-bearing -- the visualizer
  verdict in that doc rests entirely on the first, and the other two are the
  headline numbers:

    1. There is no input buffer. Each MOVE has its own 8-byte tracker slot in
       the player struct (+0x300, stride 8), whose byte +0 is a state and whose
       byte +4 is that motion's remaining window, and both are ordinary RAM.
    2. Every time an element of a special-move motion matches, the window is
       ARMED FROM AN RNG TABLE (0x02A55A) -- 14..19 ticks, redrawn per element.
       So armed values must vary, and must never leave 14..19.
    3. Dashes do NOT use that table. Check6644Input (0x02A4C8) arms a FIXED 12
       at 0x02A550, in its own trackers at +0x1F0 / +0x1F8.

  WHAT AN ARMING EVENT IS, and why the probe watches for it rather than
  sampling the window. A window armed at 19 counts 19, 18, 17 ... 1, so it
  passes THROUGH 14 on the way down. "I saw a 14" is therefore no evidence at
  all about what was rolled. The draw is the tick the window goes UP (or 0 ->
  nonzero); that value is the roll, and only those are scored. A probe that
  scored raw samples would report a beautiful 1..19 histogram whatever the
  table said, which is the shape of check that reads exactly like success.

  THE CONTROL IS THE IDLE PHASE. No pattern in this game begins on neutral, so
  with the stick untouched every tracker must sit at state 0 and arm nothing.
  If the idle phase shows arming events, something other than this probe's
  inputs is driving the trackers and every number below is unattributable.

  NON-VACUITY. `arm_count == 0` passes every value check by saying nothing, and
  it is exactly what a probe pressing nothing looks like (the `"hp P2"`
  incident). At least 10 arming events are required. Input driving is
  Harness.qcf_program / dp_program, which are the definitions the strength
  probes already land hits with -- not a hand-built table.

  !! THREE DEFECTS, FOUND STATICALLY AFTER THIS PROBE'S ONLY COMPLETED RUN.
  !! Its 2026-08-07 result (3 passed, 3 failed) IS NOT EVIDENCE ABOUT THE GAME
  !! until all three are fixed. Design for the replacement:
  !! docs/input-shape-measurement-plan.md. [MEASURED 2026-08-07, static]
  !!
  !! 1. WRONG SLOT SET. The loop below scans twelve slots (+0x300..+0x358) for
  !!    every character. Demitri's attempt block has SEVEN -- 0x300, 0x308,
  !!    0x310, 0x318, 0x320, 0x328, 0x330 (`tools/attempt_tables_from_rom.py
  !!    --char DE`). The other five belong to other characters, so five of the
  !!    twelve sampled bytes are not trackers at all here. Read the slot set
  !!    from the ROM per char_id; memory-map.lua says so and this ignored it.
  !! 2. WRONG RULE PER SLOT. Of Demitri's seven, 0x310 is Check360720Input and
  !!    0x330 is CheckCommandEXInput. Only the other five are CheckArcInput.
  !!    The {0,2,4,6} state assertion and the 14..19 assertion are the ARC
  !!    engine's rules and were applied to all twelve. Check360720Input also
  !!    enters the arm tail four bytes in (0x02A528) WITHOUT advancing the
  !!    pattern index, per the annotation at 0x02A524.
  !! 3. WRONG CLOCK. The paragraph that stood here said "ONE FRAME IS ONE TICK
  !!    HERE -- Dev.begin pins game_speed 0, so there is no frameskip and
  !!    frameadvance is the tick clock". THAT IS FALSE. game_speed 0 pins the
  !!    EMULATOR's frameskip; VSAV's own skipped tick is a separate mechanism
  !!    it does not touch, and MainGameLoop runs a second logic tick inside the
  !!    same video frame on a skip (docs/game-loop.md, and recorder.lua's own
  !!    header measured a 24-tick slide as 23 for exactly this reason). So on a
  !!    doubled-tick frame the window is armed AND decremented before this
  !!    per-frame poll ever reads it, and the recorded "armed value" is the
  !!    roll minus one or two. That fits the two largest outliers: 13 x20 where
  !!    the floor should be 14, and dash 11 x10 where the constant should be 12.
  !!    Sample the tick stream (scripts/dev/recorder.lua), or better, hook the
  !!    WRITE (0x02A532 / 0x02A548 / 0x02A552) and read the slot from a4.

    lemalta test --alongside \
      --lua scripts/probes/engine/verify_motion_trackers.lua \
      --log verify_motion_trackers.log --marker MOTION_TRACKERS_DONE \
      --timeout 300

  Character defaults to Demitri because he carries BOTH 236+P and 623+P
  (attempt block 0x02FF44); override with VSAV_ROLL_CHAR=<name>.

  PASS, all six:
    * idle control: 0 arming events and 0 ticks with any tracker off state 0;
    * at least 10 arming events on the +0x300 slots during the motion phases
      -- without this every check below is vacuous;
    * every state byte observed is one of 0 / 2 / 4 / 6;
    * every value ARMED on a +0x300 slot is in 14..19;
    * at least two DISTINCT armed values -- the window is randomised, not a
      constant, and ~36 draws all landing on one number is a 2^-36 event;
    * every value armed on a DASH tracker (+0x1F0 / +0x1F8) is exactly 12.

  FAIL LOOKS LIKE: 0 arming events (the probe pressed nothing, or the slots are
  not where the decode says); an armed value outside 14..19, which would mean
  the window table was read from the wrong ROM view or is not the source; a
  single distinct armed value, which would mean the RNG index is not live; a
  dash tracker arming anything but 12; or arming during the idle control, which
  would mean the trackers are not driven by this probe's stick at all.
]]
local Dev       = require 'scripts.dev.harness'
local Harness   = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local want = (os.getenv("VSAV_ROLL_CHAR") or "demitri"):lower()

local run = Dev.begin{
  title = "the motion trackers are live RAM and the window is 14..19",
  log = "verify_motion_trackers.log", marker = "MOTION_TRACKERS_DONE",
  savestate = want, require = { in_match = true, inputs = true, input_player = 1 },
}
if not run then return end
local log, KEYS = run.log, run.keys

local P1 = MemoryMap.P1_BASE
local P  = MemoryMap.Player

-- The slots to watch. The 0x300 run is the special/super trackers -- twelve is
-- more than any character's block uses, and an unused slot simply never moves,
-- which costs nothing. The two dash trackers sit outside that run and are
-- scored SEPARATELY because they are the ones claimed to be a fixed 12.
local SPECIAL_SLOTS, DASH_SLOTS = {}, {P.DASH_TRACKER_FWD_UP, P.DASH_TRACKER_BACK_DOWN}
for i = 0, 11 do
  SPECIAL_SLOTS[#SPECIAL_SLOTS + 1] = P.MOTION_TRACKERS + i * P.MOTION_TRACKER_STRIDE
end

local prev_window, states = {}, {}
local armed = { special = {}, dash = {} }   -- value -> count
local arm_count = { special = 0, dash = 0 }
local off_zero_ticks = 0

-- One sample of one slot. Returns true if this tick ARMED a window, which is
-- the only event worth recording: a window that merely decremented tells you
-- what was rolled some ticks ago, not now.
local function sample(addr, bucket)
  local state = memory.readbyte(P1 + addr)
  local win   = memory.readbyte(P1 + addr + 4)
  states[state] = (states[state] or 0) + 1
  if state ~= 0 then off_zero_ticks = off_zero_ticks + 1 end
  local was = prev_window[addr]
  prev_window[addr] = win
  if win > 0 and (was == nil or win > was) then
    armed[bucket][win] = (armed[bucket][win] or 0) + 1
    arm_count[bucket] = arm_count[bucket] + 1
    return true
  end
  return false
end

local function scan()
  for _, a in ipairs(SPECIAL_SLOTS) do sample(a, "special") end
  for _, a in ipairs(DASH_SLOTS)    do sample(a, "dash") end
end

-- A dash: tap forward, release to NEUTRAL, tap forward again. Defined here
-- rather than in the harness because no other probe needs it, and the neutral
-- step is not optional -- Check6644Input resets unless the whole direction
-- nibble reaches zero between the taps (0x02A4F0).
local DASH_PROGRAM = {
  {3, {"right"}}, {3, {}}, {3, {"right"}}, {24, {}},
}

local function phase(name, program, frames)
  local d = Harness.new_driver(KEYS, program)
  local before = { arm_count.special, arm_count.dash, off_zero_ticks }
  for _ = 1, frames do
    Harness.drive(d)
    emu.frameadvance()
    scan()
  end
  Harness.release_all()
  log(string.format("# %-6s %3d frames -> %d special arms, %d dash arms, %d off-zero ticks",
    name, frames, arm_count.special - before[1], arm_count.dash - before[2],
    off_zero_ticks - before[3]))
  return arm_count.special - before[1], arm_count.dash - before[2],
         off_zero_ticks - before[3]
end

-- Prime prev_window without scoring: the first scan of a run has no previous
-- value, so every nonzero window would read as a fresh arming.
for _ = 1, 2 do
  for _, a in ipairs(SPECIAL_SLOTS) do prev_window[a] = memory.readbyte(P1 + a + 4) end
  for _, a in ipairs(DASH_SLOTS)    do prev_window[a] = memory.readbyte(P1 + a + 4) end
  emu.frameadvance()
end

local idle_s, idle_d, idle_off = phase("idle", Harness.PROGRAMS.idle, 90)
phase("qcf", Harness.qcf_program("lp"), 180)
phase("dp", Harness.dp_program("lp"), 180)
phase("dash", DASH_PROGRAM, 180)

local function histogram(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = string.format("%d x%d", k, t[k]) end
  return #parts > 0 and table.concat(parts, ", ") or "(none)", #keys, keys
end

local sp_text, sp_distinct, sp_keys = histogram(armed.special)
local dh_text = histogram(armed.dash)
local st_text = histogram(states)

log("# armed on the 0x300 slots : " .. sp_text)
log("# armed on the dash slots  : " .. dh_text)
log("# state bytes observed     : " .. st_text)

Dev.check(run, idle_s == 0 and idle_d == 0 and idle_off == 0,
  string.format("idle control is silent (arms %d/%d, off-zero ticks %d)",
    idle_s, idle_d, idle_off))

Dev.check(run, arm_count.special >= 10,
  string.format("at least 10 special-motion arming events (got %d) [NON-VACUITY]",
    arm_count.special))

local bad_state = nil
for s in pairs(states) do
  if s ~= 0 and s ~= 2 and s ~= 4 and s ~= 6 then bad_state = s end
end
Dev.check(run, bad_state == nil,
  "every state byte is 0/2/4/6 (offender: " .. tostring(bad_state) .. ")")

local out_of_range = nil
for _, v in ipairs(sp_keys) do
  if v < 14 or v > 19 then out_of_range = v end
end
Dev.check(run, arm_count.special > 0 and out_of_range == nil,
  "every armed special window is in 14..19 (offender: " ..
  tostring(out_of_range) .. ")")

Dev.check(run, sp_distinct >= 2,
  string.format("the window is randomised: %d distinct armed values", sp_distinct))

local bad_dash = nil
for v in pairs(armed.dash) do
  if v ~= 12 then bad_dash = v end
end
Dev.check(run, arm_count.dash > 0 and bad_dash == nil,
  string.format("every armed dash window is exactly 12 (%d arms, offender %s)",
    arm_count.dash, tostring(bad_dash)))

Dev.finish(run)
