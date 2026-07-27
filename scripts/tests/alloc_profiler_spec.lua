--[[
  Spec for scripts/dev/alloc-profiler.lua.

  The dangerous property here is not accuracy, it's the GC: a window
  stops the collector to make its deltas meaningful, so a window that
  fails to close would leave the collector stopped for the rest of the
  session and turn a profiling aid into an unbounded memory climb. That
  is what most of these tests are about.

  Pure module -- no emulator globals.
]]

local H = require("harness")
local AP = require("scripts.dev.alloc-profiler")

-- Never leave a window (and therefore the GC) open between tests.
local function cleanup()
  if AP.is_enabled() then AP.stop() end
  collectgarbage("restart")
end

H.test("alloc profiler: disabled by default and passes calls through", function()
  cleanup()
  H.assert.eq(AP.is_enabled(), false, "not profiling until started")
  local got = AP.measure("x", function(a, b) return a + b end, 2, 3)
  H.assert.eq(got, 5, "return value passes through when disabled")
end)

H.test("alloc profiler: attributes allocation to the named call site", function()
  cleanup()
  AP.start(1000)
  local function allocates()
    local t = {}
    for i = 1, 200 do t[i] = { i } end
    return t
  end
  local function cheap() return 1 end
  for _ = 1, 20 do
    AP.measure("hungry", allocates)
    AP.measure("cheap", cheap)
  end
  local report = AP.report()
  cleanup()

  local by = {}
  for _, r in ipairs(report.rows) do by[r.name] = r end
  H.assert.ok(by.hungry ~= nil and by.cheap ~= nil, "both call sites recorded")
  H.assert.eq(by.hungry.calls, 20, "call count is tracked")
  H.assert.ok(by.hungry.kb > by.cheap.kb,
    ("the allocating site must outrank the cheap one (%.2f vs %.2f KB)")
      :format(by.hungry.kb, by.cheap.kb))
  -- Rows are sorted worst-first, which is the whole point of the report.
  H.assert.eq(report.rows[1].name, "hungry", "worst offender sorts first")
end)

H.test("alloc profiler: a window closes itself after its frame budget", function()
  cleanup()
  AP.start(3)
  H.assert.eq(AP.is_enabled(), true, "window is open")
  AP.frame(); AP.frame()
  H.assert.eq(AP.is_enabled(), true, "still open before the budget is spent")
  AP.frame()
  H.assert.eq(AP.is_enabled(), false, "window auto-closed on the last frame")
  cleanup()
end)

H.test("alloc profiler: closing a window restarts the collector", function()
  cleanup()
  -- The failure this guards: a window that ends without restarting the GC
  -- would silently turn every later frame into unbounded growth.
  AP.start(2)
  AP.frame(); AP.frame()
  H.assert.eq(AP.is_enabled(), false, "window closed")
  -- If the collector were still stopped, a collect+count would not shrink
  -- a heap we just filled with garbage.
  local junk = {}
  for i = 1, 5000 do junk[i] = { i } end
  local high = collectgarbage("count")
  junk = nil
  collectgarbage("collect")
  H.assert.ok(collectgarbage("count") < high,
    "the collector runs again after the window (it was restarted)")
  cleanup()
end)

H.test("alloc profiler: refuses to start a second overlapping window", function()
  cleanup()
  AP.start(100)
  local ok, err = AP.start(100)
  H.assert.eq(ok, false, "a second start is refused")
  H.assert.ok(err ~= nil, "and says why")
  cleanup()
end)

H.test("alloc profiler: reports unattributed allocation", function()
  cleanup()
  AP.start(1000)
  AP.measure("tracked", function()
    local t = {}
    for i = 1, 50 do t[i] = { i } end
    return t
  end)
  -- Allocated OUTSIDE any measure() call: this is what tells you the
  -- wrapping has a hole, rather than silently reporting a clean bill.
  local outside = {}
  for i = 1, 2000 do outside[i] = { i } end
  local report = AP.stop()
  cleanup()

  H.assert.ok(report.total_kb ~= nil, "total heap growth is reported")
  H.assert.ok(report.unattributed_kb > 0,
    ("allocation outside a wrapped call shows as unattributed (%.1f KB)")
      :format(report.unattributed_kb or -1))
  H.assert.ok(report.unattributed_kb > report.attributed_kb,
    "the untracked bulk dominates, as it should here")
  H.assert.ok(#outside == 2000, "keep the fixture alive until measured")
end)

H.test("alloc profiler: wrap() produces a self-profiling function", function()
  cleanup()
  local calls = 0
  local wrapped = AP.wrap("wrapped_site", function(x) calls = calls + 1; return x * 2 end)
  H.assert.eq(wrapped(4), 8, "wrapped function still returns correctly when disabled")
  AP.start(1000)
  H.assert.eq(wrapped(5), 10, "and while profiling")
  local report = AP.report()
  cleanup()
  local found = false
  for _, r in ipairs(report.rows) do if r.name == "wrapped_site" then found = true end end
  H.assert.ok(found, "the wrapped site appears in the report")
  H.assert.eq(calls, 2, "the underlying function ran both times")
end)
