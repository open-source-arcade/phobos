--[[
  Drive the character-select screen to a chosen fighter and save a savestate of
  the resulting match.

  Every piece is already proven: RETURN_TO_CSS_TRIGGER reaches CSS,
  GamePhase.on_css() confirms it, CHAR_SEL_CURSOR reads the highlighted slot,
  and css_map_probe.lua showed the cursor genuinely moves under tapped
  directions.

  Navigation is a bounded ROTOR WALK rather than a precomputed route.
  css_map_probe showed the grid is not a ring -- 0x03+right lands on 0x00
  while 0x00+left lands on 0x06, so directions are not inverses and a static
  route would be brittle. Each slot remembers which direction to try next,
  advanced on every visit, so revisits leave a slot a different way each
  time and every edge eventually gets walked. The earlier rule -- rotate
  only when a tap doesn't move -- orbited forever when the target sat on
  the other row, because the grid has no walls: EVERY direction wraps,
  up and down included (css_pick_both's measured paths), so "right" always
  moves and nothing else was ever tried (css_pick_both watched 120
  right-taps circle row 1 hunting 0x0D).

  Slot index appears to equal char_id (in css_probe P1 sat on slot 0x01 with
  char_id 0x01, P2 on 0x05 with 0x05), so the target is named through the same
  authoritative table everything else uses rather than a second mapping. The run
  VERIFIES that after selection instead of trusting it -- if slot and char_id
  ever diverge, this fails loudly rather than writing a mislabelled savestate.

  RUN:
    lemalta test --lua /home/nbee/dev/anita/phobos/dev-scripts/css_make_savestate.lua \
      --log css_make_savestate.log --marker CSS_SAVE_DONE --timeout 300
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'
local Grid      = require 'scripts.state.css-grid'

-- The fighter to select, and where the savestate goes. Kept at the top so a
-- sweep over the roster only changes these two lines.
local TARGET_NAME = "Morrigan"
local TARGET_SLOT = 0x05
local OUT_PATH    = "savestates/vsavj_p1_morrigan.fs"

local run = Dev.begin{
  title = "make a P1 " .. TARGET_NAME .. " savestate via character select",
  log = "css_make_savestate.log",
  marker = "CSS_SAVE_DONE",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys

-- Tap outcomes go on the stream for the reducer to audit the map against
-- (tools/css_grid_from_streams.py); moves and non-moves alike.
local function emit_move(from, dir, to)
  if run.streams then
    run.streams:emit("css.move", {p = 1, from = from, dir = dir, to = to,
                                  moved = to ~= nil})
  end
end

-- Targeting the Random Select slot would write an arbitrary fighter behind
-- this file's name, and the post-selection verify only catches that when the
-- random pick misses. Refuse up front.
if TARGET_SLOT == MemoryMap.CharSelect.RANDOM_SLOT then
  Dev.check(run, false, "TARGET_SLOT is the Random Select slot -- refusing to label a random pick")
  Dev.finish(run)
  return
end

local P1 = MemoryMap.P1_BASE
local function cursor() return memory.readbyte(P1 + MemoryMap.Player.CHAR_SEL_CURSOR) end

local DIRECTIONS = Grid.DIRECTIONS
local TAP, SETTLE = 3, 12
local MAX_TAPS = 120

-- Learned grid persisted beside this script; route over known edges,
-- explore only blanks (see scripts/state/css-grid.lua).
local grid = Grid.load("css_grid_map.lua")

local phase, pframe = "to_css", 0
local steady, last_seen = 0, -1
local p2keys = Dev.discover_keys(nil, 2)
local rotor, taps = {}, 0
local step_start, step_dir
local path = {}
local confirm_frames = 0

local function tap(dir, on)
  local set = {}
  if on and KEYS[dir] then set[KEYS[dir]] = true end
  pcall(joypad.set, set)
end

emu.registerafter(function()
  run.frame = run.frame + 1
  pframe = pframe + 1

  -- 1. Leave the match for character select.
  if phase == "to_css" then
    if pframe == 1 then
      log("# forcing return to character select")
      memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
    end
    Dev.release_all()
    -- on_css() alone is NOT enough to start reading slots. css_transient.lua
    -- showed the cursor holds 0x00 for ~100 frames while the match tears down
    -- and CSS loads -- a not-ready value, not a slot. Beyond that, CSS opens
    -- with a restriction timer (0x1E -> 0 over 30 frames) during which inputs
    -- are ignored, so wait for BOTH a steady non-zero cursor and the timer
    -- hitting zero before navigating.
    if GamePhase.on_css() and cursor() ~= 0x00
        and memory.readbyte(MemoryMap.CharSelect.P1_RESTRICTION_TIMER) == 0 then
      steady = (cursor() == last_seen) and (steady + 1) or 0
      last_seen = cursor()
      if steady >= 20 then
        log(string.format("# on CSS and settled: cursor 0x%02X", cursor()))
        phase, pframe = "navigate", 0
      end
    elseif pframe > 600 then
      log("# never reached CSS")
      Dev.check(run, false, "reached character select")
      Dev.finish(run); emu.registerafter(nil)
    end
    return
  end

  -- 2. Walk the grid until the target slot is highlighted.
  if phase == "navigate" then
    local here = cursor()
    -- Nothing has been pressed yet on pframe 1, so a first read that differs
    -- from the settled value would be a genuine transient -- re-settle rather
    -- than navigate on it. (It has never fired: the "reached after 0 taps"
    -- that looked like this was the cursor legitimately moving under the
    -- FIRST right-tap, before the tap counter's first evaluation at pframe 15.)
    if pframe == 1 and here ~= last_seen then
      log(string.format("# TRANSIENT: settled on 0x%02X but navigate read 0x%02X; re-settling",
          last_seen, here))
      steady, phase, pframe = 0, "to_css", 2   -- pframe>1 so the trigger isn't re-written
      return
    end
    if here == TARGET_SLOT then
      -- Arrivals usually land mid-cycle, before the step==0 learning point;
      -- record the final edge too or the map stays one short per target.
      if step_dir and step_start and here ~= step_start then
        grid:learn(step_start, step_dir, here)
        emit_move(step_start, step_dir, here)
      end
      -- taps counts completed tap+settle cycles; the cursor often lands
      -- mid-cycle, so also say how many frames navigation actually took.
      log(string.format("# reached slot 0x%02X after %d full taps (%d navigate frames): %s",
          here, taps, pframe, table.concat(path, " ")))
      if grid:save() then
        log(string.format("# grid map saved: %d known edges", grid:edge_count()))
      end
      phase, pframe = "confirm", 0
      Dev.release_all()
      return
    end
    if taps >= MAX_TAPS then
      log(string.format("# gave up after %d taps, stuck around slot 0x%02X", taps, here))
      if grid:save() then log("# grid map saved (partial -- keep what was learned)") end
      Dev.check(run, false, "navigated to the target slot")
      Dev.finish(run); emu.registerafter(nil)
      return
    end

    local step = pframe % (TAP + SETTLE)
    if step == 1 then
      step_start = here
      -- Route over the learned map when it connects here to the target;
      -- explore an unknown direction otherwise; rotor as a last resort so
      -- the walk can never wedge.
      local route = grid:route(here, TARGET_SLOT)
      if route and #route > 0 then
        step_dir = route[1]
      else
        step_dir = grid:unexplored(here)
        if not step_dir then
          local r = rotor[here] or 1
          rotor[here] = r % #DIRECTIONS + 1
          step_dir = DIRECTIONS[r]
        end
      end
    end
    if step >= 1 and step <= TAP then
      tap(step_dir, true)
    elseif step == TAP + 1 then
      tap(step_dir, false)
    elseif step == 0 then
      taps = taps + 1
      if here ~= step_start then
        path[#path + 1] = string.format("%s->%02X", step_dir, here)
        local learned = grid:learn(step_start, step_dir, here)
        emit_move(step_start, step_dir, here)
        if learned == "changed" then
          log(string.format("# GRID CHANGED: 0x%02X+%s used to land elsewhere, now 0x%02X",
              step_start, step_dir, here))
        end
      else
        -- Genuine non-edge (0x0B+down) or dropped input; stop offering it
        -- for exploration after MISS_LIMIT. Session-only, never persisted.
        emit_move(step_start, step_dir, nil)
        if grid:note_miss(step_start, step_dir) == Grid.MISS_LIMIT then
          log(string.format("# 0x%02X+%s does not move; skipping it this session",
              step_start, step_dir))
        end
      end
    end
    return
  end

  -- 3. Confirm the selection. Both sides must lock in before the match starts,
  --    so P2 is confirmed too rather than assuming the CPU does it.
  if phase == "confirm" then
    confirm_frames = confirm_frames + 1
    -- ANY single attack button confirms; each one just picks a costume
    -- (annotations: CHAR-SEL_Input-Analysis 0x020B38, LP costume at 0x020B50).
    -- The earlier 900-frame failure was never about the button: discover_keys
    -- was handing P2 a P1 key, so P2 never confirmed. css_confirm_probe
    -- proved LP edges on both real pads start the match in ~220 frames.
    local pressing = (confirm_frames % 30) < 2
    local set = {}
    if pressing then
      if KEYS.lp then set[KEYS.lp] = true end
      if p2keys.lp then set[p2keys.lp] = true end
    end
    pcall(joypad.set, set)

    if GamePhase.in_match(1) then
      Dev.release_all()
      log(string.format("# match started after %d confirm frames", confirm_frames))
      phase, pframe = "settle_match", 0
    elseif confirm_frames > 900 then
      log("# confirmed repeatedly but no match started")
      Dev.check(run, false, "match started after confirming")
      Dev.finish(run); emu.registerafter(nil)
    end
    return
  end

  -- 4. Let the match settle, verify who actually loaded, then save.
  if phase == "settle_match" then
    Dev.release_all()
    if pframe < 180 then return end

    local who = Dev.character(1)
    log("# players now: " .. Dev.describe_players())
    local right = Dev.check(run, who == TARGET_NAME,
      string.format("P1 is %s (wanted %s)", tostring(who), TARGET_NAME))
    Dev.check(run, GamePhase.in_match(1), "in a live match before saving")

    if right then
      local okSave = pcall(savestate.save, OUT_PATH)
      Dev.check(run, okSave, "savestate.save wrote " .. OUT_PATH)
    else
      log("# NOT saving -- a savestate named for the wrong fighter is worse "
          .. "than none, since everything downstream would trust the name.")
    end
    Dev.finish(run)
    emu.registerafter(nil)
  end
end)
