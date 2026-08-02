--[[
  INVESTIGATION: hook the sleep/wake TRAP the game loop uses, live.

      lemalta test --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/investigate_trap_hook.lua \
        --log investigate_trap_hook.log --marker TRAP_HOOK_DONE --timeout 300

  docs/game-loop.md decoded VSAV's frame pacing as a small cooperative kernel:
  MainGameLoop calls 0x001416 ("sleep until woken"), which executes TRAP #3.
  The TRAP #3 VECTOR (0x001422) saves the calling task's state into its TCB
  and falls through to the SCHEDULER TAIL (0x0011FA). That much is read
  straight from the disassembly [ROM]. What was NOT decoded, and is genuinely
  open (doc §13, items 1 and 3):

    1. Whether MainGameLoop is the only thing sleeping via this path during a
       live match, or whether other top-level loops (0x004E82, 0x005050) are
       ALSO actively yielding through the same TRAP at the same time.
    3. What actually marks a sleeping task runnable again at vblank -- i.e.
       whether "one loop iteration per vblank" is a real 1:1 relationship or
       just usually true.

  This hooks the TRAP live and answers what a live capture CAN answer without
  more disassembly: how many distinct tasks use this sleep path, and whether
  the trap's firing rate locks to a known-good per-frame clock
  (Get_CPS2_Inputs, already measured elsewhere at exactly 1.00/drawn frame).
  It does NOT answer the wake side by itself (that needs the scheduler's
  dispatch logic, still undecoded) -- flagged here rather than overclaimed.

  METHOD. Three hooks via memory.registerexec, all addresses HARDWARE
  addresses per docs/game-loop.md's own note (the whole game loop lives under
  0x15C000, where the Ghidra image's drift is +0 -- no shift correction
  needed here):

    0x001422  the TRAP #3 vector itself -- fires whenever ANY task sleeps.
              At each firing, also read 0xFF0460 (current task pointer) to
              see whether it's always the same TCB or several.
    0x0011FA  the scheduler tail 0x001422 branches into unconditionally per
              the decoded assembly (BRA $11FA at 0x001444) -- if its count
              ever diverges from 0x001422's, that BRA is not the only way in,
              which the doc's read of the assembly did not anticipate.
    0x001528  Get_CPS2_Inputs, the reference clock: already established at
              exactly 1.00 firings per DRAWN frame in an earlier
              investigation (frame-order-measured.md). Used here as a known-
              good yardstick, not re-measured from scratch.
]]

local Dev = require 'scripts.dev.harness'

local TRAP_VECTOR      = 0x001422
local SCHEDULER_TAIL   = 0x0011FA
local GET_CPS2_INPUTS  = 0x001528
local CURRENT_TCB_PTR  = 0xFF0460
local TCB_BASE, TCB_STRIDE = 0xFF025C, 0x20

local run = Dev.begin{
  title = "hook the TRAP #3 sleep/wake path live",
  log = "investigate_trap_hook.log",
  marker = "TRAP_HOOK_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local counts = { trap = 0, scheduler = 0, inputs = 0 }
-- current-TCB-pointer -> firing count, so we can see whether one task or
-- several are actually using this sleep path.
local tcb_histogram = {}

local function tcb_index(ptr)
  if ptr < TCB_BASE then return nil end
  local i = (ptr - TCB_BASE) / TCB_STRIDE
  if i ~= math.floor(i) or i >= 16 then return nil end
  return i
end

local armed = 0
local hooks = {
  { TRAP_VECTOR, function()
      counts.trap = counts.trap + 1
      local ok, ptr = pcall(memory.readdword, CURRENT_TCB_PTR)
      if ok then
        tcb_histogram[ptr] = (tcb_histogram[ptr] or 0) + 1
      end
    end },
  { SCHEDULER_TAIL, function() counts.scheduler = counts.scheduler + 1 end },
  { GET_CPS2_INPUTS, function() counts.inputs = counts.inputs + 1 end },
}
for _, h in ipairs(hooks) do
  local ok = pcall(memory.registerexec, h[1], h[2])
  if ok then armed = armed + 1 end
end
log(("# armed %d/%d hooks"):format(armed, #hooks))

local TICKS = 240
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local done = false
frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1

  if run.frame >= TICKS then
    done = true
    log(("# %d ticks observed"):format(run.frame))
    log(("# TRAP #3 vector (0x%06X):     %d firings  (%.2f / tick)")
          :format(TRAP_VECTOR, counts.trap, counts.trap / run.frame))
    log(("# scheduler tail (0x%06X):     %d firings  (%.2f / tick)")
          :format(SCHEDULER_TAIL, counts.scheduler, counts.scheduler / run.frame))
    log(("# Get_CPS2_Inputs (0x%06X):    %d firings  (%.2f / tick)")
          :format(GET_CPS2_INPUTS, counts.inputs, counts.inputs / run.frame))

    if counts.inputs > 0 then
      log(("# trap-firings per drawn-frame-clock tick: %.3f (1.00 would mean "
          .. "exactly one sleep-yield per drawn frame, no more, no less)")
          :format(counts.trap / counts.inputs))
    end

    log(("# trap vs scheduler-tail firing count: %s")
          :format(counts.trap == counts.scheduler
            and "MATCH -- the decoded BRA at 0x001444 is confirmed the only path in"
            or "DIVERGE -- some other path reaches the scheduler tail; the doc's "
               .. "reading of the assembly did not anticipate this"))

    local distinct = 0
    for _ in pairs(tcb_histogram) do distinct = distinct + 1 end
    log(("# %d distinct current-TCB-pointer value(s) seen at trap time:")
          :format(distinct))
    for ptr, n in pairs(tcb_histogram) do
      local idx = tcb_index(ptr)
      log(("#   0x%06X%s: %d firings")
            :format(ptr, idx and (" (TCB index " .. idx .. ")") or " (outside the 16-TCB table?)", n))
    end
    log(distinct <= 1
        and "# -> only ONE task is using this sleep path during this capture -- "
            .. "consistent with MainGameLoop being the sole active loop in a live match"
        or "# -> MULTIPLE distinct tasks are using this sleep path -- "
            .. "the other top-level loops are NOT idle during a live match")

    run.streams:emit("trap_hook.result", {
      ticks = run.frame, counts = counts,
      tcb_histogram = tcb_histogram, distinct_tcbs = distinct,
    })

    Dev.check(run, armed == #hooks, "all hooks armed")
    Dev.check(run, counts.trap > 0, "the TRAP #3 vector fired at all")
    Dev.check(run, counts.inputs > 0, "the reference clock (Get_CPS2_Inputs) fired at all")
    Dev.finish(run)
  end
end)
