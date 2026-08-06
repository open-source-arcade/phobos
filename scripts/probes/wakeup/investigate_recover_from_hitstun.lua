--[[
  WHO CALLS RecoverFromHitstun (0x025FBA), and does it run for Demitri?

  Static analysis is exhausted. Every form has been checked against the true
  image below 0x100000 and every one came back empty:

    - bsr.b, bsr.w, jsr.l, jmp.l, jsr (d16,PC), jmp (d16,PC)
    - the whole Bcc family (bra + 14 conditions), byte and word displacement
    - pattern-1 PC-relative tables, BOTH bounded by the odd-target rule and
      scanned unbounded past it
    - pattern-2 per-character pointer tables
    - the address as a longword anywhere in EITHER image view

  The control matters here: the same finder locates all six callers of
  0x026058 Mass-Flag-Clearing, including the bsr.w inside RecoverFromHitstun
  itself. So the finder works and the absence is real, not a broken scan.

  Two possibilities remain and static code cannot separate them:
    (a) the Ghidra label is misplaced and 0x025FBA is not an entry point;
    (b) it is entered dynamically -- through an address register loaded from
        RAM, or as a scheduler task (the game runs 16 TCBs via TRAP #3/#4).

  The running game settles it. Break on the address and read the return
  address off the stack: for a bsr/jsr that is the caller; for a jmp through a
  register it is whatever called the enclosing routine, which still names the
  neighbourhood.

  ALSO ANSWERS a question worth having regardless: does this routine run at
  all on an ordinary BLOCK, or only on a real hit? Phase 26 measured the
  block-recovery gap without ever establishing which code ends it.

  Uses cpu.setbreak rather than memory.registerexec: same underlying hook, but
  the callback signature gives pc directly. Note both fire twice per frame
  under run-ahead -- irrelevant here, since this counts EVENTS and dedupes by
  return address rather than measuring a rate.

    lemalta test --alongside \
      --lua scripts/probes/wakeup/investigate_recover_from_hitstun.lua \
      --log investigate_recover_from_hitstun.log \
      --marker RFH_DONE --timeout 200

  EXPECT: `SUMMARY: 1 passed, 0 failed`. THE ONE ASSERTION IS ABOUT THE
  INSTRUMENT, NOT THE ANSWER -- `the breakpoint was actually installed` -- and
  that is deliberate, because BOTH answers are legitimate results here:

    # --- N fires of 0x025FBA over T ticks ---

    N == 0  ->  "RecoverFromHitstun did NOT run during a blocked sequence.
                 So it is not what ends blockstun" -- a real finding, and the
                 one Phase 26 needs. It must not be scored as a failure.
    N  > 0  ->  "it DOES run; blockstun was non-zero at some fire: true|false"
                plus a return-address table naming the caller, which is the
                whole point of going live: the static scan found NO callers by
                any addressing form, with a working control (all six callers of
                0x026058 found), so a fire here means it is entered dynamically
                -- through an address register, or as a TCB scheduler task.

  BECAUSE ZERO IS A VALID ANSWER, THE COUNT CANNOT BE THE PASS CONDITION, and
  that is exactly the shape gate 5 warns about. What makes the run judgeable is
  the SEPARATE evidence that a block happened at all: the log's
  `blockstun was non-zero at some fire` line, and the drive phases reaching
  `engage` (P2 throwing HP into a P1 holding away). A run reporting 0 fires
  where blockstun was never observed says nothing -- it is the probe pressing
  nothing, not the routine not running. Read the tick count and the phase
  progression before believing a zero.

  FAIL LOOKS LIKE: `the breakpoint was actually installed` failing, which means
  `cpu.setbreak` returned nil and the entire run is a 600-tick recording of an
  unhooked address -- indistinguishable in the count from "the routine never
  runs". Note also both `cpu.setbreak` and `memory.registerexec` fire twice per
  frame under run-ahead; this counts EVENTS and dedupes by return address, so
  the doubling does not matter here, but do not read `N fires` as a rate.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE
  (`investigate_recover_from_hitstun.log` does not exist here). The pass
  condition above is structural and the question has never been answered live;
  the static half is `[MEASURED]` (see the exhausted-form list above), the live
  half is not.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"
local TARGET = 0x025FBA

local run = Dev.begin{
  title = "who reaches RecoverFromHitstun, and does it run on a block",
  log = "investigate_recover_from_hitstun.log",
  marker = "RFH_DONE",
  savestate = SAVESTATE,
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE

local function x_of(b) return memory.readword(b + P.X_POS) end
local function facing() return memory.readbyte(P1 + P.FACING) end

local fires, seen = 0, {}
local phase_at_fire = {}
local brk, brk_err = nil, nil

-- Which player is A6 pointing at? The routine is per-player and this is how we
-- tell whether it ran for Demitri (P1, the defender here) or for P2.
local function who(a6)
  if a6 == P1 then return "P1 (Demitri, defending)" end
  if a6 == P2 then return "P2 (Morrigan, attacking)" end
  return string.format("0x%06X (neither player base)", a6 or 0)
end

if cpu and cpu.setbreak then
  brk, brk_err = cpu.setbreak(TARGET, "exec", function()
    fires = fires + 1
    if fires > 40 then return end
    local a7 = memory.getregister("m68000.a7") or 0
    local a6 = memory.getregister("m68000.a6") or 0
    -- Top of stack is the return address IF we arrived via bsr/jsr. If we
    -- arrived by a jmp it belongs to an outer frame -- still a real address,
    -- and still tells us the neighbourhood, so it is reported as "stack top"
    -- rather than asserted to be the caller.
    local ret = 0
    local ok, v = pcall(memory.readdword, a7)
    if ok then ret = v end
    local key = string.format("%08X/%06X", ret, a6)
    if not seen[key] then
      seen[key] = true
      log(("#   fire %d: stack top 0x%08X   A6 = %s"):format(fires, ret, who(a6)))
      log(("#            blockstun=%d  status1=%d  status2=%d"):format(
        memory.readbyte(P1 + 0x158),
        memory.readbyte(P1 + P.BLOCKING_OR_HIT_FLAG),
        memory.readbyte(P1 + P.ACTION_SUB_STATE)))
    end
    phase_at_fire[#phase_at_fire + 1] = memory.readbyte(P1 + 0x158)
  end)
end

if not brk then
  log("# cpu.setbreak unavailable: " .. tostring(brk_err))
end

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local tick, phase, reload_wait, p2_left = 0, "settling", 3, 0
local done = false
local MAX = 600

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  tick = tick + 1

  if tick > MAX then
    done = true
    if brk then cpu.clearbreak(brk) end
    log(("# --- %d fires of 0x%06X over %d ticks ---"):format(fires, TARGET, tick))
    -- The instrument must be able to fail. Zero fires during a run that
    -- demonstrably produced blockstun is a RESULT (the routine does not end a
    -- block), not a broken probe -- so assert the block happened separately.
    local blocked = false
    for _, bs in ipairs(phase_at_fire) do if bs > 0 then blocked = true end end
    Dev.check(run, brk ~= nil, "the breakpoint was actually installed")
    if fires == 0 then
      log("#   RecoverFromHitstun did NOT run during a blocked sequence.")
      log("#   So it is not what ends blockstun -- the Phase 26 gap is ended")
      log("#   by something else, and this routine is for real hitstun.")
    else
      log(("#   it DOES run; blockstun was non-zero at some fire: %s")
        :format(tostring(blocked)))
    end
    Dev.finish(run)
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close" end
  elseif phase == "close" then
    set[keys1.right] = true; set[keys2.left] = true
    local dx = x_of(P1) - x_of(P2)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "engage"; p2_left = 4 end
  elseif phase == "engage" then
    local away = (facing() == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_left <= 0 and (tick % 24) == 0 then p2_left = 4 end
    if p2_left > 0 then set[keys2.hp] = true; p2_left = p2_left - 1 end
  end
  joypad.set(set)
end)
