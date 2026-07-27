--[[
  Lua allocation profiler: which module is producing the garbage?

  The heap sawtooth is an allocation RATE problem, and the only way to
  find the source was to hand-build a stub harness per module and measure
  it off-emulator. That found dummyState's 5 KB/frame snapshot, but it
  does not scale and it cannot see the live game. This does the same
  measurement in-process, attributed per call site.

  HOW IT WORKS, and why the GC is stopped:
  collectgarbage("count") deltas around a call are only meaningful if the
  collector does not run in between -- otherwise a delta comes back
  negative and the attribution is garbage. So a profiling window stops
  the GC outright, measures pure allocation, then restarts it. The heap
  therefore GROWS for the length of the window; that is expected and
  temporary, and it is why windows are short (a few hundred frames) and
  explicitly started rather than always-on.

  Overhead when disabled is one boolean test per wrapped call, so the
  wrapping can stay in the hot path permanently.

  USE (from the ImGui Lua console):
      alloc_profile()        -- profile 300 frames, then print the report
      alloc_profile(600)     -- longer window

  The report attributes KB/frame per name, sorted, plus an
  "unattributed" line: total heap growth minus the sum of the parts. If
  unattributed dominates, the allocation is happening somewhere that is
  not wrapped yet -- which is itself the finding.
]]

local AllocProfiler = {}

local enabled = false
local stats = {}        -- name -> { kb = number, calls = number }
local order = {}        -- names in first-seen order (stable reports)
local frames = 0
local window = 0
local heap_at_start = 0
local on_finish = nil
-- Pending window (see AllocProfiler.arm).
local armed_delay, armed_window, armed_cb = nil, nil, nil

function AllocProfiler.is_enabled() return enabled end

-- Begin a measurement window. Returns false if one is already running.
function AllocProfiler.start(frame_count, finish_cb)
  if enabled then return false, "a profiling window is already running" end
  stats, order, frames = {}, {}, 0
  window = math.max(1, math.floor(tonumber(frame_count) or 300))
  on_finish = finish_cb
  collectgarbage("collect")
  heap_at_start = collectgarbage("count")
  -- Pure-allocation measurement: see the header for why.
  collectgarbage("stop")
  enabled = true
  return true
end

local function finish()
  local total_growth = collectgarbage("count") - heap_at_start
  enabled = false
  collectgarbage("restart")
  local report = AllocProfiler.report(total_growth)
  if on_finish then on_finish(report) end
  on_finish = nil
  return report
end

function AllocProfiler.stop()
  if not enabled then return nil end
  return finish()
end

-- Measure one call. Passes through up to three return values -- capturing
-- them as `local a, b, c` costs no allocation, whereas {fn(...)} would
-- allocate a table and pollute the very number being measured. No hook
-- call site in this repo returns more than one value.
function AllocProfiler.measure(name, fn, ...)
  if not enabled then return fn(...) end
  local before = collectgarbage("count")
  local a, b, c = fn(...)
  local after = collectgarbage("count")
  local s = stats[name]
  if not s then
    s = { kb = 0, calls = 0 }
    stats[name] = s
    order[#order + 1] = name
  end
  s.kb = s.kb + (after - before)
  s.calls = s.calls + 1
  return a, b, c
end

-- Wrap a function permanently; the returned closure profiles itself when
-- a window is running and is a straight pass-through otherwise.
function AllocProfiler.wrap(name, fn)
  return function(...) return AllocProfiler.measure(name, fn, ...) end
end

-- Arm a window to open in `delay_frames` frames' time.
--
-- Needed because vsav_training_master_script.lua ends in an infinite main
-- loop, so `require`ing it never returns: a caller cannot load the stack
-- and *then* wait N frames and start profiling, because there is no
-- "then". Arming first and letting the stack's own per-frame hook open
-- the window is the only ordering that works. The delay matters because
-- the snapshot ring allocates its tables lazily over its first DEPTH
-- frames (snapshot-history.lua), so profiling immediately measures
-- warmup rather than steady state.
function AllocProfiler.arm(delay_frames, window_frames, finish_cb)
  if enabled then return false, "a profiling window is already running" end
  armed_delay = math.max(0, math.floor(tonumber(delay_frames) or 0))
  armed_window = window_frames
  armed_cb = finish_cb
  return true
end

function AllocProfiler.is_armed() return armed_delay ~= nil end

-- Call once per frame. Ends the window automatically when it is full, so
-- the GC can never be left stopped by a caller that forgot to finish.
function AllocProfiler.frame()
  if armed_delay then
    if armed_delay > 0 then
      armed_delay = armed_delay - 1
      return
    end
    local w, cb = armed_window, armed_cb
    armed_delay, armed_window, armed_cb = nil, nil, nil
    AllocProfiler.start(w, cb)
    return
  end
  if not enabled then return end
  frames = frames + 1
  if frames >= window then finish() end
end

-- Sorted rows plus totals. Safe to call after a window has ended.
--
-- CAVEAT ON NESTING: measure() calls nest (hooks/register-after.lua wraps
-- "after.systems", which internally books "cps2-hitbox:after"), and a
-- parent's delta INCLUDES its children's. So `attributed_kb` double-counts
-- wherever wrapping is nested, and `unattributed_kb` can go negative --
-- which is a signal that wrappers nest, NOT that allocation vanished.
-- Per-site rows are individually correct; only the sum is affected.
-- Read a nested parent as "this subtree", not "this site alone".
function AllocProfiler.report(total_growth)
  local rows = {}
  local attributed = 0
  local n = math.max(1, frames)
  for _, name in ipairs(order) do
    local s = stats[name]
    attributed = attributed + s.kb
    rows[#rows + 1] = {
      name = name,
      kb = s.kb,
      kb_per_frame = s.kb / n,
      calls = s.calls,
      calls_per_frame = s.calls / n,
    }
  end
  table.sort(rows, function(x, y) return x.kb > y.kb end)
  return {
    frames = n,
    rows = rows,
    attributed_kb = attributed,
    total_kb = total_growth,
    unattributed_kb = total_growth and (total_growth - attributed) or nil,
  }
end

-- Human-readable report, one line per call site. Printed to the console
-- (which is where the ImGui Console tab shows it).
function AllocProfiler.print_report(report)
  report = report or AllocProfiler.report()
  print(("[alloc] %d frames profiled -- KB/frame, worst first"):format(report.frames))
  print(("[alloc] %-28s %10s %10s %8s"):format("call site", "KB/frame", "KB/s", "calls/f"))
  for _, r in ipairs(report.rows) do
    -- Everything below ~0.01 KB/frame is noise at this resolution.
    if r.kb_per_frame >= 0.01 then
      print(("[alloc] %-28s %10.3f %10.0f %8.2f")
        :format(r.name, r.kb_per_frame, r.kb_per_frame * 60, r.calls_per_frame))
    end
  end
  if report.total_kb then
    local per = report.total_kb / report.frames
    print(("[alloc] %-28s %10.3f %10.0f"):format("TOTAL (measured heap)", per, per * 60))
    local un = report.unattributed_kb / report.frames
    print(("[alloc] %-28s %10.3f %10.0f  <- not inside any wrapped call")
      :format("unattributed", un, un * 60))
  end
end

return AllocProfiler
