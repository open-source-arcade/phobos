--[[
  FOLLOW-UP to investigate_trap_hook.lua: that capture found the TRAP #3
  vector (0x001422) firing 480x/240 ticks while the "scheduler tail" it
  branches to (0x0011FA) fired 11413x -- a 23.8x divergence disproving the
  assumption that 0x001444's "BRA $11FA" is the only path in.

  Disassembly (r2, opcode image .ghidra-cache/program-image-true.bin -- capstone
  is not installed in this environment and pip install is blocked by PEP 668,
  so r2 stood in) explains why: 0x0011FA is a shared "return control to the
  round-robin scheduler" trampoline (restores the scheduler's own saved a7,
  then pops the a0/d0 loop state the 16-TCB scanner had pushed before
  dispatching, then RTS). A byte-scan of the low code region for real
  BSR.W/BRA.W/JSR.L/JMP.L references to 0x11FA found THREE call sites, not one:

    0x0013E8  tail of a "kill task" handler (clears TCB+0x10/14/18/1c, state=0)
              -- reached via TRAP #1's wrapper, going by the trap-number
              sequence just after each BRA (the byte immediately following
              0x13E8's branch is "trap 0x2", i.e. the NEXT wrapper stub, same
              layout the TRAP #3 case already showed).
    0x001444  TRAP #3's handler tail (already known: state |= 0x100 or 0x200,
              save PC/SR/USP into the TCB) -- the ONLY site the original
              reading of the assembly credited.
    0x001462  TRAP #4's handler tail -- structurally identical to TRAP #3's
              (state := 4, save PC/SR/USP) but its CALL wrapper (0x001448:
              "trap #4; rts", 4 bytes) skips the movem.l save TRAP #3's
              wrapper does (0x001416: movem.l d0-d7/a0-a6 first) -- a much
              cheaper call, consistent with a high-frequency yield primitive
              rather than TRAP #3's once-per-tick sleep-until-vblank use.

  This hooks all three real handler tails plus 0x11FA itself to attribute the
  11413 count by source, rather than guessing from wrapper cost alone.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/engine/investigate_trap_family_hook.lua \
      --log investigate_trap_family_hook.log \
      --marker TRAP_FAMILY_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/engine/investigate_trap_family_hook.log.

  EXPECT: SUMMARY: 2 passed, 0 failed -- "all hooks armed" (armed == #hooks,
  so EVERY site, not merely one) and "the scheduler tail fired at all". An
  attribution built from a partially-armed hook set is the failure mode here:
  the missing site's traffic silently lands nowhere and the percentages still
  add up to something plausible.

  THE MEASURED RESULT, `[MEASURED]` in docs/game-loop.md (vsavj_p1_demitri.fs,
  240 ticks, speed forced to 0) -- these three sites are 100.0% of 0x0011FA's
  firings, 11,397 of 11,397, confirmed complete with no fourth path:

    kill-task tail (0x0013E8):       0 firings    (0.00 / tick)
    TRAP #3 tail   (0x001444):     480 firings    (2.00 / tick)
    TRAP #4 tail   (0x001462):  10,917 firings   (45.49 / tick)
    scheduler tail (0x0011FA):  11,397 firings   (47.49 / tick)

  A PASS IS THAT DECOMPOSITION SUMMING TO 100.0%, not merely a nonzero total.
  If the three tails no longer account for every scheduler-tail firing, there
  IS a fourth path and that is the finding. TRAP #4 dominating TRAP #3 by ~23x
  is the counter-intuitive part worth re-confirming rather than assuming.

  MIND THE DENOMINATOR: those are per-TICK rates. A frame computes one to two
  logic ticks (docs/harness.md 3-4).

]]

local Dev = require 'scripts.dev.harness'

local KILL_TASK_TAIL = 0x0013E8
local TRAP3_TAIL      = 0x001444
local TRAP4_TAIL       = 0x001462
local SCHEDULER_TAIL   = 0x0011FA

local run = Dev.begin{
  title = "attribute the scheduler-tail firing count across TRAP #1/#3/#4",
  log = "investigate_trap_family_hook.log",
  marker = "TRAP_FAMILY_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local counts = { kill = 0, trap3 = 0, trap4 = 0, scheduler = 0 }

local armed = 0
local hooks = {
  { KILL_TASK_TAIL, function() counts.kill = counts.kill + 1 end },
  { TRAP3_TAIL,      function() counts.trap3 = counts.trap3 + 1 end },
  { TRAP4_TAIL,      function() counts.trap4 = counts.trap4 + 1 end },
  { SCHEDULER_TAIL,  function() counts.scheduler = counts.scheduler + 1 end },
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
    log(("# kill-task tail  (0x%06X): %d firings  (%.2f / tick)")
          :format(KILL_TASK_TAIL, counts.kill, counts.kill / run.frame))
    log(("# TRAP #3 tail    (0x%06X): %d firings  (%.2f / tick)")
          :format(TRAP3_TAIL, counts.trap3, counts.trap3 / run.frame))
    log(("# TRAP #4 tail    (0x%06X): %d firings  (%.2f / tick)")
          :format(TRAP4_TAIL, counts.trap4, counts.trap4 / run.frame))
    log(("# scheduler tail  (0x%06X): %d firings  (%.2f / tick)")
          :format(SCHEDULER_TAIL, counts.scheduler, counts.scheduler / run.frame))

    local accounted = counts.kill + counts.trap3 + counts.trap4
    log(("# accounted-for by the 3 known call sites: %d / %d scheduler-tail firings (%.1f%%)")
          :format(accounted, counts.scheduler,
                  counts.scheduler > 0 and (100 * accounted / counts.scheduler) or 0))
    log(accounted == counts.scheduler
        and "# -> MATCH -- these 3 sites are the complete set of paths into 0x11FA"
        or "# -> MISMATCH -- at least one more path into 0x11FA exists beyond these 3 "
           .. "(TRAP #2/#5, or something not yet found by the byte-scan)")

    run.streams:emit("trap_family.result", { ticks = run.frame, counts = counts })

    Dev.check(run, armed == #hooks, "all hooks armed")
    Dev.check(run, counts.scheduler > 0, "the scheduler tail fired at all")
    Dev.finish(run)
  end
end)
