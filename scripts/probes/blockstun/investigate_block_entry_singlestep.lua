--[[
  "Why not just run the game step by step after the dummy is blocking?"
  Exactly right -- every attempt so far to infer control flow from static
  disassembly + scattered exec/write breakpoints has produced at least one
  wrong assumption (0x270DC, the table-index arithmetic, and now 0x026144
  never firing despite BLOCKING_OR_HIT_FLAG genuinely becoming 2). This
  sidesteps all of that: arm a write-breakpoint on player+0x005
  (BLOCKING_OR_HIT_FLAG) becoming 2, then single-step instruction by
  instruction (cpu.onstep/cpu.stepinto) from that exact moment, logging
  every real PC the CPU actually executes. No inference, no assumed table
  arithmetic, no guessing which register read is meaningful -- just the
  ground-truth instruction stream.

  cpu.stepinto()'s own docs: "Meant to be called from inside a breakpoint
  or onstep callback." So: the write-breakpoint's callback registers
  cpu.onstep and kicks off the first step; onstep's own callback logs PC
  and calls stepinto() again, for a fixed instruction budget.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/blockstun/investigate_block_entry_singlestep.lua \
      --log investigate_block_entry_singlestep.log \
      --marker BLOCK_ENTRY_SINGLESTEP_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/blockstun/investigate_block_entry_singlestep.log.

  EXPECT: SUMMARY: 1 passed, 0 failed -- "captured the full step budget", i.e.
  the trace reached all 400 instructions of STEP_BUDGET. Anything short means
  cpu.stepinto stopped feeding and the tail of the trace is missing rather than
  absent; anything at 0 means the write-breakpoint never armed and the run is
  reporting on nothing. The early-exit branch fires "single-step trace
  captured" as a FAILURE on purpose when the scenario times out before the flag
  ever reaches 2.

  THE INTERESTING OUTPUT IS THE PC LIST, not the SUMMARY. What this probe
  already produced, `[MEASURED]` and written up in docs/game-loop.md ("The real
  hit/block-registration site, and why it's not 0x026144"): the flag is set
  from collision/hit-application code, NOT from the Status1-dispatch chain --
  0x026144 fired ZERO times across 217 exec-hook events in the same window, and
  the trace runs back through 0x014E8A (Get_Next_RNG) and 0x017F6A (collision
  step 12). A re-run that shows 0x026144 in the stream contradicts that, and
  the doc is what would need correcting.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local base = MemoryMap.P1_BASE

local run = Dev.begin{
  title = "single-step trace from the exact instant BLOCKING_OR_HIT_FLAG becomes 2",
  log = "investigate_block_entry_singlestep.log",
  marker = "BLOCK_ENTRY_SINGLESTEP_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local STEP_BUDGET = 400
local pc_trace = {}
local stepping_armed = false
local write_handle = nil

local function on_step(pc)
  pc_trace[#pc_trace + 1] = pc
  if #pc_trace >= STEP_BUDGET then
    cpu.onstep(nil)
    return
  end
  cpu.stepinto()
end

local function on_flag_write(address, kind, value, pc)
  if stepping_armed then return end  -- only trigger once
  local okv, v = pcall(memory.readbyte, base + P.BLOCKING_OR_HIT_FLAG)
  if okv and v == 2 then
    stepping_armed = true
    log(("# BLOCKING_OR_HIT_FLAG became 2 -- starting single-step trace (budget %d)"):format(STEP_BUDGET))
    cpu.onstep(on_step)
    cpu.stepinto()
  end
end

write_handle = cpu.setbreak(base + P.BLOCKING_OR_HIT_FLAG, "write", on_flag_write)
log(("# armed write-breakpoint on BLOCKING_OR_HIT_FLAG: %s"):format(tostring(write_handle ~= nil)))

local function x_of(b) return memory.readword(b + P.X_POS) end
local function p1_facing() return memory.readbyte(base + P.FACING) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end

local phase = "close_distance"
local p2_ticks_left = 0
local done = false
local TICKS_MAX = 900

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log("# TIMEOUT -- flag never became 2, or trace never completed")
    pcall(cpu.clearbreak, write_handle)
    Dev.check(run, false, "single-step trace captured")
    Dev.finish(run)
    return
  end

  local set = {}
  if phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "blocking"; p2_ticks_left = 4 end
  elseif phase == "blocking" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_ticks_left <= 0 and (run.frame % 20) == 0 then p2_ticks_left = 4 end
    if p2_ticks_left > 0 then
      set[keys2.lp] = true
      p2_ticks_left = p2_ticks_left - 1
    end
  end
  pcall(joypad.set, set)

  if stepping_armed and #pc_trace >= STEP_BUDGET and not run.marker_emitted then
    run.marker_emitted = true
    done = true
    log(("# %d instruction(s) single-stepped:"):format(#pc_trace))
    for i, pc in ipairs(pc_trace) do
      log(("#   step %4d: pc=0x%06X"):format(i, pc))
    end
    run.streams:emit("block_entry_singlestep.result", { pc_trace = pc_trace })
    pcall(cpu.clearbreak, write_handle)
    Dev.check(run, #pc_trace >= STEP_BUDGET, "captured the full step budget")
    Dev.finish(run)
  end
end)
