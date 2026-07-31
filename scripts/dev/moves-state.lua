--[[
  The moves panel's live READ path, as a module.

  WHY THIS IS NOT STILL INSIDE playground_moves.lua: that file is an ENTRY
  POINT -- it ends in `app.run()` and never returns -- so nothing a harness
  does can reach a local function defined in it. The panel's projection logic
  (MovesPanel.project) has 20-odd specs against synthetic tables, and the
  READ path underneath it had none at all. Every address, every sentinel
  comparison and every field name in here was unexercised by any test: the
  specs proved that project() transforms a table correctly, not that this
  function builds the right table from RAM.

  That gap is the whole reason a live end-to-end check was impossible. A
  harness cannot load the panel and drive inputs at the same time either --
  the training stack's controller overwrites joypad.set later in the frame
  (see CLAUDE.md) -- so the only way to test the real read path against a real
  hit is to call THIS module from a harness that does not load the stack.

  Keep it dependency-light and side-effect free: reads only, no imgui, no
  app, no requires beyond the maps. Anything that needs the emulator lives in
  the caller.
]]

local MemoryMap = require 'scripts.state.memory-map'
local MoveData  = require 'scripts.state.move-data'
local MovesPanel = require 'scripts.dev.moves-panel'

local P = MemoryMap.Player

local MovesState = {}

-- Per-player state for the projected timeline. Both players are read every
-- tick regardless of which one the rest of the panel is focused on -- the
-- timeline's whole value is seeing them side by side, since frame advantage
-- is the difference between the two.
--
-- CAUTION on `hurt` and `waking`. Both compare a DWORD read at
-- player+0x004, and that read spans 0x004..0x007 on a big-endian 68000 --
-- i.e. [0x004][Status 1][Status 2][LANDED_STATE]. They are compound tests
-- over four bytes, not values of one field, and BOTH sentinels have been
-- observed during ordinary BLOCKED hits (Phase 28, verified 7/7):
--
--   0x02020400 "hit"    = st1=2, st2=0x04 (Walk),                    landed=0
--   0x02020200 "waking" = st1=2, st2=0x02 (Stand/Crouch Transition), landed=0
--
-- They are kept AS THEY WERE here deliberately: changing them would need the
-- real hit and wakeup byte combinations measured first, and picking new dword
-- constants would repeat the original mistake. See memory-map.lua's
-- ACTION_STATE note. [OPEN]
function MovesState.read_side(base)
  local strength = memory.readbyte(base + P.MOVE_STRENGTH_RECEIVED)
  -- BLOCKING_OR_HIT_FLAG is 2 for BOTH blocking and being hit; the ambiguity
  -- is documented in memory-map.lua and has to be resolved elsewhere.
  local stunned = memory.readbyte(base + P.BLOCKING_OR_HIT_FLAG) == 2
  local hurt = stunned and memory.readdword(base + P.ACTION_STATE) == 0x02020400
  return {
    stunned = stunned,
    hurt = hurt,
    waking = memory.readdword(base + P.ACTION_STATE) == 0x02020200,
    wakeup_timer = memory.readbyte(base + P.WAKEUP_TIMER),
    -- The automatic guard, as its own Status 2 value rather than inferred.
    proximity = memory.readbyte(base + P.ACTION_SUB_STATE)
                == MovesPanel.PROXIMITY_BLOCK,
    proxy_trigger = memory.readbyte(base + P.PROXY_BLOCK_TRIGGER) ~= 0,
    blockstun = memory.readbyte(base + 0x158),
    hitfreeze = memory.readbyte(base + P.HITFREEZE_TIMER),
    invuln = memory.readbyte(base + P.INVULN_TIMER),
    throw_invuln = memory.readbyte(base + P.THROW_INVULN_TIMER),
    -- The ATTACKER's half of frame advantage. Not projectable -- attack
    -- recovery has no known encoding -- but its cancel windows are live.
    attacking = memory.readbyte(base + P.IS_ATTACKING) ~= 0,
    chain = memory.readbyte(base + P.CHAIN_FLAG) ~= 0,
    cancel = memory.readbyte(base + P.CANCEL_TIMER) ~= 0,
    -- Pushblock uses its OWN pushback timer, so the normal curve does not
    -- describe what is happening while this is running.
    pushblock = memory.readword(base + P.PUSH_BLOCK_PUSHBACK_TIMER),
    pushback_index = memory.readword(base + P.PUSHBACK_TIMER),
    strength = strength,
    curve = MoveData.pushback_curves[strength],
  }
end

-- The raw discriminators the timeline's labels are DERIVED from, read as the
-- separate bytes they actually are. Not used by the panel yet -- it exists so
-- a harness can record what `hurt`/`waking` were inferred from alongside what
-- was really in RAM, which is what settles the Phase 28 [OPEN].
function MovesState.read_status_bytes(base)
  return {
    status1 = memory.readbyte(base + P.BLOCKING_OR_HIT_FLAG),
    status2 = memory.readbyte(base + P.ACTION_SUB_STATE),
    landed  = memory.readbyte(base + P.LANDED_STATE),
    action_state_dword = memory.readdword(base + P.ACTION_STATE),
  }
end

return MovesState
