--[[
  P1 guard-cancel event state machine, split out of inputHistory.lua's
  handle_gc_event -- that function polled memory.readbyte(MemoryMap.
  PlayerAbsolute.P1_BLOCK_STUN_TIMER) directly every frame; this reacts to
  state-events.lua's p1_block_stun_timer delta instead, which reads the
  exact same address (confirmed against dummyState.lua's own
  p1_block_stun_timer field) -- a precision-preserving move, not just a
  relocation. P1-only, matching the original (P2's guard-cancel state was
  never tracked here).
]]

local StateEvents = require './scripts/core/state-events'

local GcEventTracker = {}

function GcEventTracker.registerStart()
  StateEvents.deltas["p1_block_stun_timer"]:subscribe(function(delta)
    -- delta.current is nil (not 0) on the immediate synchronous fire
    -- Signal:subscribe() does at registration time, before any frame has
    -- run -- guard against it the same way guardCancel.lua's
    -- p1/p2_block_stun_timer subscriptions do, since `nil > 0` would
    -- otherwise error.
    local p1_gc_timer = delta.current
    if p1_gc_timer == nil then return end

    if p1_gc_timer == 0 and globals.ui.gc_event == "p1_gc_in_progress" then
      globals.ui.gc_event = "p1_gc_ended"
    elseif globals.ui.gc_event == "p1_gc_none" and p1_gc_timer > 0 then
      globals.ui.gc_event = "p1_gc_begin"
    elseif p1_gc_timer > 0 then
      globals.ui.gc_event = "p1_gc_in_progress"
    elseif globals.ui.gc_event == "p1_gc_ended" then
      globals.ui.gc_event = "p1_gc_none"
    end
  end)
end

return GcEventTracker
