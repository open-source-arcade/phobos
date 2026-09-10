--[[
  Run the allocation profiler against the REAL training stack and report
  which module produces the remaining Lua garbage.

  THREE THINGS ABOUT LOADING THIS STACK, each of which cost a run:

  1. It must be required with cwd = scripts/, so this file lives HERE and
     not in dev-scripts/. FBNeo chdir()s to the directory of the script it
     runs, and the stack reads assets relatively -- e.g. legacy/vsavscriptv2.lua
     and trainers/tech-hit-inputs.lua do gd.createFromPng("images/..."), which
     only resolves from scripts/. From dev-scripts/ the require dies with
     "attempt to index a nil value". (ui/inputHistory.lua, deleted 2026-08-06,
     used to be the clearest example of this at its line 5.)

  2. The require must NOT be wrapped in pcall. Loading yields (FBNeo
     implements frame-waiting as a coroutine yield) and a yield cannot
     cross pcall's C-call boundary: "attempt to yield across C-call
     boundary", before the stack ever loads.

  3. The require NEVER RETURNS. vsav_training_master_script.lua ends in
     `while true do ... gameLoopService.tick() ... end` -- it is the
     program's entry point, not a library. Everything after the require is
     dead code. (This is what made an earlier probe look like a silent
     hang.)

  (3) is why the profiling window is ARMED beforehand and opened later by
  the stack's own per-frame hook: hooks/register-before.lua calls
  allocProfiler.frame() every frame, which counts the delay down, opens
  the window, closes it, and fires the callback below. No other ordering
  works.

  The delay clears the snapshot ring's lazy warmup (snapshot-history.lua
  allocates its DEPTH tables over the first ~100 frames), so the window
  measures steady state rather than one-time fill cost.

  Caveat on window length: the stack's own garbage-collector service
  forces a full collect above 15 MB. A profiling window pauses the GC and
  lets the heap grow, so a window long enough to cross that threshold
  would collect mid-measurement and corrupt every delta. 300 frames adds
  only a few MB, which is why it is short -- and the report checks that
  the total came out positive, which it would not have if a collection
  had landed inside the window.

  RUN:
    lemalta test --alongside \
      --lua /home/nbee/dev/anita/phobos/scripts/alloc_profile_run.lua \
      --log alloc_profile_run.log --marker ALLOC_PROF_DONE --timeout 240
]]

local Dev = require 'scripts.dev.harness'
local AllocProfiler = require 'scripts.dev.alloc-profiler'

local WARMUP = 240
local WINDOW = 300

local run = Dev.begin{
  title = "allocation profile of the live training stack",
  log = "alloc_profile_run.log",
  marker = "ALLOC_PROF_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_morrigan.fs",
  require = { in_match = true },
  streams = true,        -- emit_report writes to run.streams; nil without this
}
if not run then return end
local log = run.log

local function emit_report(report)
  log(("# ---- allocation report: %d frames ----"):format(report.frames))
  log(("# %-30s %10s %10s %8s"):format("call site", "KB/frame", "KB/s", "calls/f"))
  for _, r in ipairs(report.rows) do
    if r.kb_per_frame >= 0.005 then
      log(("# %-30s %10.3f %10.0f %8.2f")
        :format(r.name, r.kb_per_frame, r.kb_per_frame * 60, r.calls_per_frame))
      run.streams:emit("alloc.site", {
        name = r.name, kb_per_frame = r.kb_per_frame, calls = r.calls })
    end
  end
  if report.total_kb then
    local per = report.total_kb / report.frames
    local un = report.unattributed_kb / report.frames
    log(("# %-30s %10.3f %10.0f"):format("TOTAL (measured heap)", per, per * 60))
    log(("# %-30s %10.3f %10.0f   <- outside every wrapped call")
      :format("unattributed", un, un * 60))
    run.streams:emit("alloc.total",
      { total_kb_per_frame = per, unattributed_kb_per_frame = un })
    -- Report the number; don't assert a direction that isn't established.
    Dev.check(run, true,
      ("total Lua allocation %.2f KB/frame (%.0f KB/s)"):format(per, per * 60))
    -- A negative total means the GC ran inside the window (see the 15 MB
    -- caveat above) and the attribution below it is not trustworthy.
    Dev.check(run, per >= 0,
      "heap only grew during the window (no collection corrupted the deltas)")
  end
  Dev.check(run, report.frames >= WINDOW * 0.9,
    ("profiled a full window (%d frames)"):format(report.frames))
  Dev.finish(run)
end

log(("# arming: %d warmup frames, then a %d-frame window"):format(WARMUP, WINDOW))
local armed, why = AllocProfiler.arm(WARMUP, WINDOW, emit_report)
if not armed then
  Dev.check(run, false, "armed the profiler: " .. tostring(why))
  Dev.finish(run)
  return
end

-- Never returns (note 3). The stack's own frame hook drives the profiler
-- from here on, and emit_report finishes the harness.
log("# handing control to the training stack's main loop")
require 'scripts.vsav_training_master_script'
