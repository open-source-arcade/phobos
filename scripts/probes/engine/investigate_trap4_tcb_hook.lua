--[[
  FOLLOW-UP #2 to investigate_trap_hook.lua / investigate_trap_family_hook.lua.

  Established so far:
    - TRAP #3 (0x001422 vector) fires 2.00x/tick -- exactly 2 TCBs (index 3 at
      0xFF02BC, index 4 at 0xFF02DC), one sleep-until-vblank yield each,
      matching Get_CPS2_Inputs' known 1.00/drawn-frame clock.
    - TRAP #4 (0x00144C vector) fires 45.49x/tick -- the dominant traffic into
      the shared scheduler-return trampoline at 0x0011FA (confirmed as the
      complete accounting: kill-task-tail + TRAP3 + TRAP4 == scheduler-tail,
      100% match, no 4th path).

  Open: WHICH TCB(s) call TRAP #4 45 times a tick? One TCB doing it 45x, or
  several TCBs doing it ~a few times each? This also answers what TCB index 4
  (0xFF02DC) actually is, if it turns out to be a TRAP #4-only user rather than
  (or in addition to) the TRAP #3 sleep already seen.

  Hooks the TRAP #4 VECTOR itself (0x00144C, before it overwrites the TCB's
  state -- reading 0xFF0460 there is exactly the same technique the TRAP #3
  capture already used and trusted).

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/engine/investigate_trap4_tcb_hook.lua \
      --log investigate_trap4_tcb_hook.log \
      --marker TRAP4_TCB_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/engine/investigate_trap4_tcb_hook.log.

  EXPECT: SUMMARY: 2 passed, 0 failed -- "hook armed" (armed == 1) and
  "TRAP #4 fired at all" (total > 0). The first is the check that matters:
  cpu.setbreak failing silently and TRAP #4 genuinely never firing produce the
  same empty capture otherwise.

  THE MEASURED RESULT, `[MEASURED]` in docs/game-loop.md (vsavj_p1_demitri.fs,
  240 ticks, speed forced to 0):

    TRAP #4 is ONE SINGLE TASK -- TCB index 15 (0xFF043C) accounts for all
    10,915 firings on its own, ~45 per tick.

  A re-run under the same conditions should reproduce a single dominant TCB at
  index 15 with a per-tick rate near 45. Several distinct TCBs sharing the
  traffic would contradict "not a general per-object mechanism", which is the
  claim this probe is the evidence for -- and would mean docs/game-loop.md
  needs correcting, not this header.

  MIND THE DENOMINATOR: the per-tick figures above are ticks, not frames. A
  frame computes one to two logic ticks (docs/harness.md 3-4), so a rate
  computed against emu frames comes out about half.

]]

local Dev = require 'scripts.dev.harness'

local TRAP4_VECTOR    = 0x00144C
local CURRENT_TCB_PTR  = 0xFF0460
local TCB_BASE, TCB_STRIDE = 0xFF025C, 0x20

local run = Dev.begin{
  title = "which TCB(s) call TRAP #4, the dominant scheduler-tail traffic",
  log = "investigate_trap4_tcb_hook.log",
  marker = "TRAP4_TCB_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local function tcb_index(ptr)
  if ptr < TCB_BASE then return nil end
  local i = (ptr - TCB_BASE) / TCB_STRIDE
  if i ~= math.floor(i) or i >= 16 then return nil end
  return i
end

local total = 0
local tcb_histogram = {}

local armed = 0
local ok = pcall(memory.registerexec, TRAP4_VECTOR, function()
  total = total + 1
  local okr, ptr = pcall(memory.readdword, CURRENT_TCB_PTR)
  if okr then
    tcb_histogram[ptr] = (tcb_histogram[ptr] or 0) + 1
  end
end)
if ok then armed = 1 end
log(("# armed %d/1 hooks"):format(armed))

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
    log(("# TRAP #4 vector (0x%06X): %d firings  (%.2f / tick)")
          :format(TRAP4_VECTOR, total, total / run.frame))

    local distinct = 0
    for _ in pairs(tcb_histogram) do distinct = distinct + 1 end
    log(("# %d distinct current-TCB-pointer value(s) seen at TRAP #4 time:")
          :format(distinct))
    -- Sort by pointer for a stable, readable report.
    local ptrs = {}
    for ptr in pairs(tcb_histogram) do ptrs[#ptrs + 1] = ptr end
    table.sort(ptrs)
    for _, ptr in ipairs(ptrs) do
      local n = tcb_histogram[ptr]
      local idx = tcb_index(ptr)
      log(("#   0x%06X%s: %d firings  (%.2f / tick)")
            :format(ptr, idx and (" (TCB index " .. idx .. ")") or " (outside the 16-TCB table?)",
                    n, n / run.frame))
    end

    run.streams:emit("trap4_tcb.result", {
      ticks = run.frame, total = total,
      tcb_histogram = tcb_histogram, distinct_tcbs = distinct,
    })

    Dev.check(run, armed == 1, "hook armed")
    Dev.check(run, total > 0, "TRAP #4 fired at all")
    Dev.finish(run)
  end
end)
