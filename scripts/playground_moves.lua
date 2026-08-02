--[[
  PLAYGROUND: the move-data findings, live, while playing.

      lemalta --lua playground_moves training

  Walk toward the opponent and the proximity rows flip NEAR one at a time,
  in threshold order. That is the whole point: docs/character-move-data.md
  §3 is a table of numbers, and this is the same table happening to you.

  Sampled on the TICK cadence via frameskip-service's exec hook, so it also
  sees the ticks that are computed but never drawn -- which for a one-frame
  startup window is the difference between catching the record and not.

  THRESHOLDS COME FROM scripts/state/move-data.lua, NOT FROM A LIVE READ,
  and that is a measured decision rather than a preference.

  Reading them live would have been better -- same bytes the dispatch uses,
  nothing to keep in sync -- so it was tried first. It does not work: those
  tables live below 0x100000, where a runtime memory.read* returns the
  OPCODE view. scripts/probes/engine/verify_threshold_rom_read.lua reads Demitri's table
  at 0x02FB40 in a running game and gets 23475/44916/384 where the data view
  holds 28/32/36. Garbage, and plausible-looking garbage at that.

  Re-run that probe before ever trusting a live read of this region again.
  Everything the panel CAN read live -- the +0x8C pointer, the record bytes
  it points at, distance, the renda fields -- still is.

  What to expect, from docs/character-move-data.md (Demitri, the only
  character with independently published numbers):

      5MP flips at 32px    5HP at 36px    5MK at 52px

  If those three do not reproduce, this panel is wrong, not the wiki.
]]

local MemoryMap  = require 'scripts.state.memory-map'
local MovesPanel = require 'scripts.dev.moves-panel'
local MovesState = require 'scripts.dev.moves-state'
local GameMemory = require 'scripts.utilities.game_memory'

local P = MemoryMap.Player

local mem = {
  byte = memory.readbyte,
  word = memory.readword,
  dword = memory.readdword,
  wordsigned = memory.readwordsigned,
}

-- GENERATED: tools/box_tables_from_rom.py --lua
local MoveData = require 'scripts.state.move-data'

-- Six thresholds for a character, punches then kicks, keyed by button name.
-- Returns nil where a character genuinely has no proximity normals -- an
-- absence that was decoded, not a lookup that failed.
local function thresholds_for(char_id)
  local row = MoveData.thresholds[char_id]
  if not row then return nil end
  local out = {}
  for i, name in ipairs(MovesPanel.BUTTONS) do out[name] = row[i] end
  return out
end

-- Moved to scripts/dev/moves-state.lua so a harness can exercise the SAME
-- read path this panel uses. It could not before: this file is an entry point
-- ending in app.run(), so a local here is unreachable from a test, and the
-- read path was the untested half of the panel.
local read_side = MovesState.read_side

local ui = { show_p2 = false }
local st, tally = nil, {}
local prev_attacking, latched = false, nil

local function sample()
  local base = ui.show_p2 and MemoryMap.P2_BASE or MemoryMap.P1_BASE
  local char_id = memory.readbyte(base + 0x382)
  local extent = MoveData.extents[char_id]

  local s = {
    char_id = char_id,
    character = select(2, pcall(GameMemory.get_character, base)),
    distance = memory.readword(base + P.DISTANCE_TO_OPPONENT),
    thresholds = thresholds_for(char_id),
    extent = extent,
    renda_window = memory.readbyte(base + P.RENDA_WINDOW),
    renda_counter = memory.readbyte(base + P.RENDA_COUNTER),
    tally = tally,
    projectiles = {},
    p1 = read_side(MemoryMap.P1_BASE),
    p2 = read_side(MemoryMap.P2_BASE),
  }

  -- NOT frame advantage. project() models a DEFENDER; an attacker who is not
  -- in stun projects to zero, so this difference is "how much longer one side
  -- is stuck than the other", which equals advantage only when the attacker
  -- is already free. Real advantage needs attack recovery, and that has no
  -- known encoding -- docs/move-record-notes.md, still [OPEN]. Labelled for
  -- what it is rather than what it would be nice to be.
  local _, t1 = MovesPanel.project(s.p1)
  local _, t2 = MovesPanel.project(s.p2)
  if (t1 or 0) > 0 or (t2 or 0) > 0 then s.stun_delta = (t2 or 0) - (t1 or 0) end

  local ok, rec = pcall(MovesPanel.read_record, mem, base, extent)
  if ok then
    s.record = rec
    s.table_ptr = rec.table_ptr
    -- Eight characters have their records individually named in the
    -- annotations; show it when we have one.
    local names = MoveData.names[char_id]
    if names and rec.slot then s.slot_name = names[rec.slot] end
  end

  -- Projectile objects: 32 slots, stride 0x100, per cps2-hitboxes.lua's
  -- profile. Each carries its OWN attack table, keyed on the owner's char
  -- id -- which is the "two boxes, two objects" finding.
  for i = 0, 31 do
    local obase = 0xFF9400 + i * 0x100
    local anim = memory.readdword(obase + P.ANIM_FRAME_PTR)
    if anim and anim ~= 0 and anim ~= 0xFFFFFFFF then
      local slot = memory.readbyte(anim + 0x0A)
      if slot and slot ~= 0 then
        s.projectiles[#s.projectiles + 1] = {
          base = obase,
          owner = memory.readbyte(obase + MemoryMap.Projectile.OWNER_CHAR_ID),
          table_ptr = memory.readdword(obase + P.MOVE_DATA_TABLE),
          slot = slot,
        }
      end
    end
  end
  s.two_boxes = (#s.projectiles > 0) and s.record and s.record.slot
                and s.record.slot ~= 0 or false

  -- HARVEST. Latch on the rising edge of IS_ATTACKING: at that moment the
  -- distance is the one the dispatch actually compared, and the slot is the
  -- variant it chose. Sampling later would read a distance already changed
  -- by the attack's own pushback.
  local attacking = memory.readbyte(base + P.IS_ATTACKING) ~= 0
  if attacking and not prev_attacking then
    -- Rising edge: the distance here is the one the dispatch compared, and
    -- the pressed-input bits identify WHICH attack. Keyed on the raw bits
    -- rather than a button name -- the bit layout's facing remap is
    -- undecoded, and the harvest's invariant does not need a label.
    latched = {
      distance = s.distance,
      key = memory.readword(base + P.INPUT_PRESSED),
    }
  elseif attacking and latched and not latched.slot then
    -- The slot appears a tick or two after IS_ATTACKING rises (startup),
    -- so take the first non-zero one rather than the value at the edge.
    local slot = s.record and s.record.slot
    if slot and slot ~= 0 then latched.slot = slot end
  elseif not attacking and prev_attacking then
    if latched and latched.slot then
      MovesPanel.observe(tally, latched.key, latched.distance, latched.slot)
    end
    latched = nil
  end
  prev_attacking = attacking

  st = s
end

local frameskip = require 'scripts.core.frameskip-service'
local app = require 'scripts.app'
frameskip.get_current_frame_frameskip_data():subscribe(function() sample() end)

imgui.register(function()
  ui = MovesPanel.draw(st, ui)
  if ui.reset_requested then
    ui.reset_requested = false
    tally = {}
  end
end)

-- The timeline lives in the ImGui panel above, NOT on a game overlay.
--
-- It was tried as a hires-canvas overlay first (scripts/dev/timeline-canvas.lua,
-- removed -- see git history). Two rounds of screenshots killed it: the game's
-- own HUD occupies the space it needs, VSAV's backgrounds are busy enough that
-- text needs its own backdrop everywhere, and gui.hirestext gave no control
-- over alignment, so labels ran into the track and a header collided with its
-- own first row. Each fix made it slightly less bad rather than good.
--
-- The ImGui panel already solves all of that: a docked, scrollable, dockable
-- tab with a fixed-width font, no collision with the game's own drawing, and
-- alignment guaranteed by MovesPanel.lane_row() rather than by pixel arithmetic
-- nobody can test. The overlay's one advantage -- visible without opening a
-- panel -- was not worth an unreadable readout.

print("[moves] playground loaded -- walk in and watch the proximity rows flip")
app.run()
