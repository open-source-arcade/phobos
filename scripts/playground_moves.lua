--[[
  PLAYGROUND: the move-data findings, live, while playing.

      lemalta --lua playground_moves training

  Walk toward the opponent and the proximity rows flip NEAR one at a time,
  in threshold order. That is the whole point: docs/character-move-data.md
  §3 is a table of numbers, and this is the same table happening to you.

  Sampled on the TICK cadence via frameskip-service's exec hook, so it also
  sees the ticks that are computed but never drawn -- which for a one-frame
  startup window is the difference between catching the record and not.

  THRESHOLDS ARE READ FROM THE ROM AT RUNTIME, from the same addresses the
  dispatch itself indexes (MemoryMap.ProximityDispatch[..].tables). Nothing
  is duplicated and nothing can drift.

  That read is also the open question this playground answers on sight.
  Those tables live below 0x100000, where the opcode and data views of the
  ROM differ in 1,044,428 of 1,048,576 bytes, and it was never established
  which view a runtime memory.read* returns there. The header line prints
  what it read: for Demitri the punch row must be 28/32/36. If it is not,
  the fallback is a generated table -- do not paper over it.

  What to expect, from docs/character-move-data.md (Demitri, the only
  character with independently published numbers):

      5MP flips at 32px    5HP at 36px    5MK at 52px

  If those three do not reproduce, this panel is wrong, not the wiki.
]]

local MemoryMap  = require 'scripts.state.memory-map'
local MovesPanel = require 'scripts.dev.moves-panel'
local GameMemory = require 'scripts.utilities.game_memory'

local P = MemoryMap.Player

local mem = {
  byte = memory.readbyte,
  word = memory.readword,
  dword = memory.readdword,
  wordsigned = memory.readwordsigned,
}

-- Verified attack-table extents, so the bounds guard has something to guard
-- against. Regenerate with: tools/box_tables_from_rom.py --bounds
local EXTENT = {
  [0x00] = 58,  [0x01] = 83,  [0x02] = 72,  [0x03] = 120,
  [0x04] = 94,  [0x05] = 100, [0x06] = 69,  [0x07] = 113,
  [0x08] = 104, [0x09] = 67,  [0x0A] = 86,  [0x0B] = 24,
  [0x0C] = 65,  [0x0D] = 72,  [0x0E] = 118, [0x0F] = 70,
}

-- Two-letter code per char id, matching MemoryMap.ProximityDispatch's keys.
local CODE = {
  [0x00] = "BU", [0x01] = "DE", [0x02] = "GA", [0x03] = "VI",
  [0x04] = "ZA", [0x05] = "MO", [0x06] = "AN", [0x07] = "FE",
  [0x08] = "BI", [0x09] = "AU", [0x0A] = "SA", [0x0B] = "HZ",
  [0x0C] = "QB", [0x0D] = "LE", [0x0E] = "LI", [0x0F] = "JE",
}

-- Read one character's six thresholds out of the ROM, punches then kicks.
-- Returns nil for the three characters that genuinely have no proximity
-- normals -- an absence, not a failure.
local function read_thresholds(char_id)
  local entry = MemoryMap.ProximityDispatch[CODE[char_id] or ""]
  if not entry or not entry.tables then return nil end
  local out = {}
  for i, tbl in ipairs(entry.tables) do
    local base = (i == 1) and 0 or 3
    for j = 1, 3 do
      local ok, v = pcall(memory.readword, tbl + (j - 1) * 2)
      if ok then out[MovesPanel.BUTTONS[base + j]] = v end
    end
  end
  return out
end

local ui = { show_p2 = false }
local st, tally = nil, {}
local prev_attacking, latched = false, nil

local function sample()
  local base = ui.show_p2 and MemoryMap.P2_BASE or MemoryMap.P1_BASE
  local char_id = memory.readbyte(base + 0x382)
  local extent = EXTENT[char_id]

  local s = {
    char_id = char_id,
    character = select(2, pcall(GameMemory.get_character, base)) or CODE[char_id],
    distance = memory.readword(base + P.DISTANCE_TO_OPPONENT),
    thresholds = read_thresholds(char_id),
    extent = extent,
    renda_window = memory.readbyte(base + P.RENDA_WINDOW),
    renda_counter = memory.readbyte(base + P.RENDA_COUNTER),
    tally = tally,
    projectiles = {},
  }

  local ok, rec = pcall(MovesPanel.read_record, mem, base, extent)
  if ok then
    s.record = rec
    s.table_ptr = rec.table_ptr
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

print("[moves] playground loaded -- walk in and watch the proximity rows flip")
app.run()
