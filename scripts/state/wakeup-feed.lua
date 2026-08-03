--[[
  Publish the wakeup model to the C++ timeline panel, once per logic tick.

  WHY THE PANEL DOES NOT COMPUTE THIS. fbneo-rr's vsav_timeline_model.h models
  the BLOCK machine -- hit-freeze, block-stun, the pushback curve -- and has no
  concept of a knockdown, a down timer, a roll or a get-up. Those are exactly
  what scripts/state/wakeup-model.lua models, with a spec behind every rule and
  one rule the panel has no equivalent of: a character whose handler is not
  decoded projects NOTHING rather than borrowing a neighbour's numbers.

  Porting those rules into C++ would leave two copies to keep in agreement, and
  both repos have written down why that goes wrong. So the rules stay here and
  the panel renders what it is handed (vsav.publishlanes).

  THE PUBLICATION EXPIRES. It is stamped with the game's logic tick and the
  panel ignores anything older than 8 ticks, so a script that stops running
  stops being drawn instead of freezing a stale projection on screen. That is
  the half of the contract worth testing, because a frozen projection looks
  exactly like a live one.

  This module is a pure translator: model lanes in, vsav.publishlanes out. It
  decides nothing, so there is nothing here to disagree with the model about.
]]
local WakeupModel = require 'scripts.state.wakeup-model'
local MemoryMap   = require 'scripts.state.memory-map'
local Frameskip   = require 'scripts.state.frameskip'

local WakeupFeed = {}

-- The panel's lane-kind enum is about COLOUR, not meaning: the wakeup model's
-- kinds are richer than the four the panel draws, so this maps intent onto the
-- nearest available band rather than inventing a fifth. `envelope` is the
-- panel's "a window that is running down" band, which is what every wakeup
-- phase is.
local function lane_kind(kinds, k)
  if k == WakeupModel.KIND.reversal then return kinds.invuln end
  if k == WakeupModel.KIND.airborne then return kinds.freeze end
  return kinds.envelope
end

-- One player's observed tick, in the shape wakeup-model.lanes expects. Reads
-- only fields memory-map.lua owns; no address is written out here.
local function observe(base)
  local P = MemoryMap.Player
  return {
    char      = memory.readbyte(base + P.CHAR_ID),
    substate  = memory.readbyte(base + P.MOVE_SUBSTATE),
    landed    = memory.readbyte(base + P.LANDED_STATE),
    air       = memory.readbyte(base + P.AIR_STATE),
    hit_type  = memory.readbyte(base + P.GET_HIT_TYPE),
    kd_type   = memory.readbyte(base + P.KNOCKDOWN_TYPE),
    roll_dir  = memory.readbyte(base + P.ROLL_DIRECTION),
    roll_norm = memory.readbyte(base + P.ROLL_FACING_NORM),
    timer     = memory.readbyte(base + P.DOWN_TIMER),
    freeze    = memory.readbyte(base + P.HITFREEZE_TIMER),
    -- The animation cursor and the integrator's inputs, so the model can say
    -- how much of the slide is LEFT rather than only how long it was. Which of
    -- these matters depends on the character's roll mechanism.
    anim      = memory.readdword(base + P.ANIM_FRAME_PTR),
    anim_t    = memory.readbyte(base + P.ANIM_TIMER),
    y_full    = memory.readdword(base + P.Y_POS),
    y_vel     = memory.readdword(base + P.Y_VELOCITY),
    y_acc     = memory.readdword(base + P.Y_ACCELERATION),
    floor     = memory.readword(base + P.FLOOR_Y),
  }
end

-- WHICH OF THE TICKS AHEAD WILL NEVER BE DRAWN.
--
-- Read here rather than in the panel for the same reason the lane rules are:
-- it is a rule about the GAME (a 32-bit pattern indexed by the tick counter),
-- and it already exists, specced, in scripts/state/frameskip.lua. The panel
-- gets an answer, not a second implementation to keep in agreement.
--
-- Bounded at 32 because that is the pattern's period AND the width the panel
-- stores; past it the honest answer is "no claim", which `skip_span` carries.
local SKIP_HORIZON = 32

local function skips_ahead(extent)
  if not (extent and extent > 0) then return nil, 0 end
  local speed = memory.readbyte(Frameskip.SPEED_ADDR)
  local tick  = memory.readbyte(Frameskip.COUNTER_ADDR)
  local n = extent < SKIP_HORIZON and extent or SKIP_HORIZON
  local list = Frameskip.upcoming_skips(speed, tick, n)
  -- nil means the speed has no known pattern. Publishing an empty list there
  -- would claim every one of those ticks is drawn, which is a stronger
  -- statement than "I do not know".
  if not list then return nil, 0 end
  return list, n
end

-- Publish both players. Call once per logic tick.
function WakeupFeed.publish()
  if type(vsav) ~= "table" or not vsav.publishlanes then return false end
  local kinds = vsav.lanekinds()

  for player, base in ipairs({ MemoryMap.P1_BASE, MemoryMap.P2_BASE }) do
    local m = WakeupModel.lanes(observe(base))
    local lanes = {}
    for i, l in ipairs(m.lanes) do
      lanes[i] = {
        label   = l.label,
        -- nil, NOT 0, when the model has no figure. The binding renders a
        -- missing count as pending; a zero would read as "free next tick",
        -- which is the opposite of what the model is saying.
        frames  = l.frames,
        -- WHERE THE SEGMENT STARTS. Rebuilding the lane by naming its fields
        -- means a field left out is silently dropped, and this one was: the
        -- model chained its offsets, `span` (passed separately) still showed
        -- the full 35-tick extent, and every lane arrived at the panel with
        -- start 0 -- drawn from a common edge, which is the exact bug the
        -- offsets exist to fix. The same shape of mistake dropped
        -- own_ground_test out of decoded_for earlier.
        start   = l.start,
        kind    = lane_kind(kinds, l.kind),
        pending = l.pending,
      }
    end
    -- Over the projection's own extent: shading ticks beyond what is being
    -- claimed would decorate time the model says nothing about.
    local skips, skip_span = skips_ahead(m.span)

    vsav.publishlanes{
      player = player - 1,           -- ipairs is 1-based, the panel is 0-based
      lanes  = lanes,
      span   = m.span,
      skips      = skips,
      skip_span  = skip_span,
      actionable = m.actionable and {
        frames = m.actionable.exact and m.actionable.frames or nil,
        exact  = m.actionable.exact,
      } or nil,
    }
  end
  return true
end

-- Attach to the tick clock, THROUGH THE FRAMESKIP SERVICE.
--
-- NOT memory.registerexec, which stores ONE function per address and would
-- silently replace the frameskip service's hook on MAIN_LOOP_POST_DISPATCH --
-- the app's entire tick clock. (fbneo-rr now also ships memory.hookexec, which
-- shares an address properly and returns an unsubscribe; either would be safe.
-- This rides the service because that is where the frameskip data comes from
-- and because scripts/dev/recorder.lua already does.)
--
-- The service hooks 0x008E26, which is POST-dispatch: the tick's logic has
-- already run, so a sample taken here is this tick's state rather than the
-- previous one's.
--
-- Returns an unsubscribe function, or nil when there is nothing to attach to.
function WakeupFeed.attach()
  if type(vsav) ~= "table" or not vsav.publishlanes then return nil end
  local frameskip = require 'scripts.core.frameskip-service'
  if not (frameskip and frameskip.get_current_frame_frameskip_data) then return nil end
  return frameskip.get_current_frame_frameskip_data():subscribe(function()
    WakeupFeed.publish()
  end)
end

return WakeupFeed
