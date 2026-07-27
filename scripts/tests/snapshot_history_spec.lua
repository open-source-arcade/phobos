--[[
  Spec for scripts/state/snapshot-history.lua -- the frame-indexed
  snapshot ring that replaced the raw `last_dummy_dict` global.

  The properties that matter are the ones that would silently break a
  trainer rather than throw: that a slot is REUSED (the whole point --
  no per-frame allocation), that consecutive frames are nonetheless
  DISTINCT tables (alias them and Reactive.delta's current/previous
  collapse, and every state-delta trainer quietly stops firing), and
  that a frame outside the window or across a counter gap returns nil
  instead of a confidently wrong neighbour.

  Pure module: no emulator globals, nothing to stub.
]]

local H = require("harness")
local History = require("scripts.state.snapshot-history")

-- Every test starts from a known window; configure() also resets.
local function fresh(depth)
  History.configure(depth or 100)
  return History
end

H.test("snapshot history: records and queries by absolute frame", function()
  fresh(10)
  for f = 1, 5 do
    local slot = History.slot(f)
    slot.value = f * 10
  end
  H.assert.eq(History.current_frame(), 5, "current_frame is the newest recorded")
  H.assert.eq(History.at(5).value, 50, "newest frame reads back")
  H.assert.eq(History.at(3).value, 30, "an older in-window frame reads back")
  H.assert.eq(History.back(0).value, 50, "back(0) is the newest")
  H.assert.eq(History.back(2).value, 30, "back(2) is two frames older")
end)

H.test("snapshot history: frames outside the window return nil", function()
  fresh(10)
  for f = 1, 10 do History.slot(f).value = f end
  H.assert.eq(History.at(11), nil, "a future frame is nil")
  H.assert.eq(History.at(0), nil, "a frame before anything recorded is nil")
  History.slot(11).value = 11
  -- frame 1 has now been pushed out of a 10-deep window
  H.assert.eq(History.at(1), nil, "an evicted frame is nil, not a recycled neighbour")
  H.assert.eq(History.at(11).value, 11, "the new frame is present")
end)

H.test("snapshot history: reuses slot tables instead of allocating", function()
  fresh(4)
  local first = History.slot(1)
  for f = 2, 5 do History.slot(f) end   -- 4 more advances wraps the ring
  local wrapped = History.slot(6)
  -- With DEPTH=4, frame 6 lands on the same ring position frame 2 used;
  -- what matters is that SOME earlier table came back rather than a new
  -- one being built every call.
  local seen = {}
  for f = 7, 20 do seen[History.slot(f)] = true end
  local distinct = 0
  for _ in pairs(seen) do distinct = distinct + 1 end
  H.assert.eq(distinct, 4, "a 4-deep ring cycles exactly 4 tables, not 14")
  H.assert.ok(first ~= nil and wrapped ~= nil, "slots are real tables")
end)

H.test("snapshot history: consecutive frames are distinct tables", function()
  fresh(100)
  -- The aliasing failure mode: if these were the same table, a
  -- current-vs-previous diff would see no change, ever.
  local a = History.slot(1)
  local b = History.slot(2)
  local c = History.slot(3)
  H.assert.ok(a ~= b, "frame 1 and 2 must not be the same table")
  H.assert.ok(b ~= c, "frame 2 and 3 must not be the same table")
  a.mark, b.mark, c.mark = "a", "b", "c"
  H.assert.eq(History.at(1).mark, "a", "frame 1 kept its own value")
  H.assert.eq(History.at(2).mark, "b", "frame 2 kept its own value")
  H.assert.eq(History.at(3).mark, "c", "frame 3 kept its own value")
end)

H.test("snapshot history: a frame gap does not return a wrong neighbour", function()
  fresh(100)
  History.slot(100).value = 100
  History.slot(101).value = 101
  -- A savestate load jumps the counter. The stamp check must refuse the
  -- frames that were never recorded rather than hand back whatever table
  -- happens to sit at that ring offset.
  History.slot(500).value = 500
  H.assert.eq(History.at(500).value, 500, "the post-jump frame is present")
  H.assert.eq(History.at(499), nil, "a frame in the gap is nil")
  H.assert.eq(History.at(101), nil, "a pre-jump frame outside the span is nil")
end)

H.test("snapshot history: has() gates on every frame being present", function()
  fresh(100)
  History.slot(10)
  History.slot(11)
  H.assert.eq(History.has(11, 10), true, "both present")
  H.assert.eq(History.has(11, 10, 9), false, "one missing fails the whole gate")
  H.assert.eq(History.has(), false, "no arguments is not a pass")
end)

H.test("snapshot history: reset clears the window", function()
  fresh(100)
  History.slot(1)
  History.slot(2)
  History.reset()
  H.assert.eq(History.current_frame(), nil, "nothing recorded after reset")
  H.assert.eq(History.at(2), nil, "old frames are gone after reset")
  H.assert.eq(History.count(), 0, "count is zero after reset")
end)

H.test("snapshot history: refuses a depth shallower than the deepest read", function()
  -- guardCancel reads current, -1 and -2, so 3 is the floor. A silent
  -- accept here would make that trainer intermittently see nil.
  local ok = History.configure(2)
  H.assert.eq(ok, nil, "depth 2 is refused")
  local ok2 = History.configure(50)
  H.assert.eq(ok2, 50, "a valid depth is accepted and returned")
  H.assert.eq(History.depth(), 50, "depth is applied")
  fresh(100)
end)
