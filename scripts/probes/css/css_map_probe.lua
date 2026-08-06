--[[
  Map the character-select grid: which character does each direction take you to?

  Everything this needs is already proven: RETURN_TO_CSS_TRIGGER puts the game on
  CSS, GamePhase.on_css() confirms it, and CHAR_SEL_CURSOR reads the highlighted
  slot. What is NOT known is how the cursor moves -- whether it wraps, whether up
  and down do anything, and what the slot indices actually mean.

  So this presses one direction at a time from a known slot and records where it
  lands, building the adjacency out of observation rather than assuming the
  roster order on screen matches the char_id order in memory. (There is good
  reason to doubt that: char_id 0x0B is "Random Select" sitting inside the
  fighter range.)

  Method per probe: release everything, note the slot, tap one direction, let it
  settle, note the slot again. A tap rather than a hold, because a held direction
  on a menu usually auto-repeats and would skip several slots.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_map_probe.lua \
      --log css_map_probe.log --marker CSS_MAP_DONE --timeout 260

  Log lands at scripts/probes/css/css_map_probe.log.

  TWO Dev.checks at the end. The first is the NON-VACUITY check: "the cursor
  moved to more than one slot". A probe whose joypad.set landed nothing would
  record 80 self-loops from the starting slot, reach `done`, and pass every
  other reading -- #list == 1 is what catches that.

  THE SUMMARY IS NOT THE RESULT. The evidence is the `slot 0xXX + dir -> 0xYY`
  lines, and there are far fewer of them than MAX_PROBES: record() keeps only
  the FIRST landing per (slot, direction) pair, so 80 taps collapse to a
  handful of distinct edges. Seeing 11 lines after 80 probes is expected, not
  a stall.

  EXPECT: SUMMARY: 2 passed, 0 failed, starting slot 0x01, and edges that
  agree with the ROM-extracted map in scripts/state/css-grid-map.lua.

  [MEASURED] dev-scripts/css_map_probe.log, 2026-07-26, P1=Demitri
  P2=Morrigan. That log predates the move of these probes out of dev-scripts/
  and is gitignored, so it may not be on your disk. It recorded 11 edges and
  6 slots reached (0x00, 0x01, 0x03, 0x06, 0x08, 0x0C):

    0x01+right->0x03   0x03+left->0x01   0x01+down->0x06   0x06+up->0x03
    0x03+right->0x00   0x00+left->0x06   0x06+down->0x08   0x08+up->0x00
    0x00+right->0x0C   0x0C+left->0x00   0x00+down->0x08

  ALL ELEVEN MATCH scripts/state/css-grid-map.lua (extracted from ROM
  0x0211E4 character_select_neighbors; 64 edges). Re-checked 2026-08-06 with:

    lua -e 'package.path="./?.lua;"..package.path
            local m=require "scripts.state.css-grid-map"
            print(m[0x01].down, m[0x06].up)'   -- 6  3

  THE HEADLINE FINDING IS THAT DIRECTIONS ARE NOT INVERSES: 0x01+down lands on
  0x06 but 0x06+up lands on 0x03, not back on 0x01. Every direction also wraps
  -- there are no walls. That pair is quoted in scripts/state/css-grid.lua's
  own header as the reason routing is done over a learned/extracted table
  instead of an assumed topology, and it is why "the roster order on screen"
  is not a usable model of this grid.

  SUPERSEDED AS A SOURCE, still useful as a cross-check: css-grid-map.lua is
  now the authority. A disagreement here is the interesting result.

  FAIL LOOKS LIKE: `#list == 1` -- nothing moved, i.e. the taps pressed
  nothing (check the discovered key names before blaming the grid); every
  recorded line carrying the "(no movement)" suffix, same thing; or any edge
  that disagrees with css-grid-map.lua, which is a GRID CHANGED-class finding
  about the ROM table and must be reported, not smoothed over.
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "character-select grid: direction -> slot",
  log = "css_map_probe.log",
  marker = "CSS_MAP_DONE",
  require = { in_match = true, inputs = true },
}
if not run then return end
local log, KEYS = run.log, run.keys

local P1 = MemoryMap.P1_BASE
local CURSOR = MemoryMap.Player.CHAR_SEL_CURSOR

local function cursor() return memory.readbyte(P1 + CURSOR) end
local function char_at_cursor()
  -- The roster slot the cursor sits on, named via the authoritative table.
  return Dev.CHARACTER_FOR and Dev.CHARACTER_FOR[cursor()] or nil
end

-- Phases of the run, in frames.
local FORCE_CSS_AT = 60
local CSS_READY_AT = 420

-- One probe = tap a direction, settle, record. Directions are retried from
-- several starting slots so wrap-around behaviour is visible.
local DIRECTIONS = {"right", "left", "down", "up"}
local TAP_FRAMES, SETTLE_FRAMES = 3, 14

local state = "waiting"
local dir_index, probe_count = 1, 0
local phase_frame = 0
local before_slot = nil
local transitions = {}      -- "fromSlot dir" -> toSlot
local slots_seen = {}

local MAX_PROBES = 80       -- enough to walk the roster several times over

local function record(from, dir, to)
  local key = string.format("%02X %s", from, dir)
  if transitions[key] == nil then
    transitions[key] = to
    log(string.format("#   slot 0x%02X + %-5s -> 0x%02X%s", from, dir, to,
        from == to and "   (no movement)" or ""))
  end
  slots_seen[to] = true
end

emu.registerafter(function()
  run.frame = run.frame + 1

  if run.frame == FORCE_CSS_AT then
    log("# forcing return to character select")
    memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
    Dev.release_all()
    return
  end

  if run.frame < CSS_READY_AT then
    Dev.release_all()
    return
  end

  if state == "waiting" then
    if not GamePhase.on_css() then
      Dev.release_all()
      return
    end
    log(string.format("# on CSS. starting slot = 0x%02X", cursor()))
    slots_seen[cursor()] = true
    state, phase_frame = "tap", 0
    before_slot = cursor()
  end

  phase_frame = phase_frame + 1

  if state == "tap" then
    local dir = DIRECTIONS[dir_index]
    if phase_frame == 1 then before_slot = cursor() end
    if phase_frame <= TAP_FRAMES then
      local set = {}
      if KEYS[dir] then set[KEYS[dir]] = true end
      pcall(joypad.set, set)
    else
      Dev.release_all()
      state, phase_frame = "settle", 0
    end

  elseif state == "settle" then
    if phase_frame >= SETTLE_FRAMES then
      record(before_slot, DIRECTIONS[dir_index], cursor())
      probe_count = probe_count + 1
      -- Cycle the direction so each slot gets tried several ways.
      dir_index = dir_index % #DIRECTIONS + 1
      state, phase_frame = "tap", 0
      if probe_count >= MAX_PROBES then state = "done" end
    end

  elseif state == "done" then
    log("# --- slots reached ---")
    local list = {}
    for s in pairs(slots_seen) do list[#list + 1] = s end
    table.sort(list)
    for _, s in ipairs(list) do
      log(string.format("#   0x%02X", s))
    end
    Dev.check(run, #list > 1, "the cursor moved to more than one slot")
    Dev.check(run, GamePhase.on_css(), "still on CSS at the end")
    Dev.finish(run)
    emu.registerafter(nil)
  end
end)
