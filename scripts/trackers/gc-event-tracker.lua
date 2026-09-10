--[[
  Guard-cancel event state machine for whichever player is currently the
  dummy, split out of the deleted ui/inputHistory.lua's handle_gc_event --
  that function
  polled memory.readbyte(MemoryMap.PlayerAbsolute.P1_BLOCK_STUN_TIMER)
  directly every frame, hardcoded to P1; this reacts to state-events.lua's
  p1_block_stun_timer/p2_block_stun_timer deltas instead (confirmed the
  same addresses dummyState.lua's own fields read -- a precision-
  preserving move, not just a relocation), gated by PlayerRoles.dummy_num()
  so it follows whichever physical player is the dummy.

  State strings are role-neutral ("gc_begin"/"gc_in_progress"/"gc_ended"/
  "gc_none", not "p1_gc_*") since they now describe "the current dummy's"
  GC state, not literally P1's.
]]

local StateEvents = require 'scripts.core.state-events'
local PlayerRoles = require 'scripts.state.player-roles'

local GcEventTracker = {}

local function handle_gc_timer(gc_timer)
  -- gc_timer is nil on the immediate synchronous fire Signal:subscribe()
  -- does at registration time, before any frame has run -- guard against
  -- it the same way guardCancel.lua's p1/p2_block_stun_timer
  -- subscriptions do, since `nil > 0` would otherwise error.
  if gc_timer == nil then return end

  if gc_timer == 0 and globals.ui.gc_event == "gc_in_progress" then
    globals.ui.gc_event = "gc_ended"
  elseif globals.ui.gc_event == "gc_none" and gc_timer > 0 then
    globals.ui.gc_event = "gc_begin"
  elseif gc_timer > 0 then
    globals.ui.gc_event = "gc_in_progress"
  elseif globals.ui.gc_event == "gc_ended" then
    globals.ui.gc_event = "gc_none"
  end
end

function GcEventTracker.registerStart()
  StateEvents.deltas["p1_block_stun_timer"]:subscribe(function(delta)
    if PlayerRoles.dummy_num() == 1 then handle_gc_timer(delta.current) end
  end)

  StateEvents.deltas["p2_block_stun_timer"]:subscribe(function(delta)
    if PlayerRoles.dummy_num() == 2 then handle_gc_timer(delta.current) end
  end)
end

return GcEventTracker
