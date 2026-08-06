--[[
  INVESTIGATION: hook the sleep/wake TRAP the game loop uses, live.

      lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/investigate_trap_hook.lua \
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

  Output: scripts/probes/engine/investigate_trap_hook.log, plus one
  trap_hook.result record in investigate_trap_hook.ndjson beside it.

  EXPECT: THREE checks, and all three are "did it fire at all" floors --
  hooks armed, the TRAP vector fired, the reference clock fired. The middle
  one is the non-vacuity check; without it a run where registerexec silently
  failed would report 0 firings, 0 distinct TCBs, and a tidy conclusion
  built on nothing. `SUMMARY: 3 passed, 0 failed` is therefore NOT the
  result. Read the log body.

  As of the committed run -- scripts/investigate_trap_hook.log, 2026-07-28
  (pre-move location; a fresh run writes beside this file), and carried into
  docs/game-loop.md §1: `[MEASURED]`

      # armed 3/3 hooks
      # 240 ticks observed
      # TRAP #3 vector (0x001422):     480 firings  (2.00 / tick)
      # scheduler tail (0x0011FA):   11413 firings  (47.55 / tick)
      # Get_CPS2_Inputs (0x001528):    240 firings  (1.00 / tick)
      # trap-firings per drawn-frame-clock tick: 2.000
      # 2 distinct current-TCB-pointer value(s) seen at trap time:
      #   0xFF02BC (TCB index 3): 240 firings
      #   0xFF02DC (TCB index 4): 240 firings
      SUMMARY: 3 passed, 0 failed

  So doc §13 item 1 came back MULTIPLE, not one: exactly two tasks sleep
  through TRAP #3, each once per drawn frame. The header's guess above --
  "consistent with MainGameLoop being the sole active loop" -- is the branch
  that did NOT happen.

  DIVERGE IS THE RIGHT ANSWER, NOT A FAILURE. The trap and scheduler-tail
  counts differ by ~11,000 and the log calls that "the doc's reading of the
  assembly did not anticipate this". It has since been resolved:
  docs/game-loop.md §1 shows 0x0011FA is a shared return-to-scheduler
  trampoline reached by three syscalls, and TRAP #4's tail alone accounts
  for 10,917 of the firings (investigate_trap_family_hook.lua, same rig).
  A MATCH here would now be the surprising result.

  DENOMINATOR, AND THIS IS THE ONE TO GET RIGHT. `run.frame` counts
  frameskip-stream emissions, so every "/ tick" column inherits whatever
  that stream is doing -- and this capture predates the 2026-07-31 stream
  fix. The figure that does NOT inherit it is
  "trap-firings per drawn-frame-clock tick: 2.000", because both numerator
  and denominator are exec hooks on the same clock and Get_CPS2_Inputs is
  independently established at exactly 1.00 per DRAWN frame
  (docs/frame-order-measured.md). Two TCBs at 240 firings each against 240
  Get_CPS2_Inputs firings is the claim: two sleepers, one yield per drawn
  frame each. Quote that ratio, not the /tick columns.

  FAIL LOOKS LIKE:
    * "# 1 distinct current-TCB-pointer value(s)" with the trap ratio at
      1.000. One of the two sleepers stopped yielding, contradicting the
      committed 2-TCB result and docs/game-loop.md with it.
    * "# armed 2/3 hooks". Whichever count reads 0 is a confident zero, not
      an absence -- and if the missing one is Get_CPS2_Inputs, the ratio
      line is suppressed entirely and only the stream-denominated columns
      survive, which are the ones not to trust.
    * a trap ratio near 4.000 with everything else doubled. Speculation is
      reaching Lua again; cross-check investigate_runahead_engaged.lua
      before treating any count here as an execution count.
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
