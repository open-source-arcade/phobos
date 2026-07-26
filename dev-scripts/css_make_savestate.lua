--[[
  Drive the character-select screen to a chosen fighter and save a savestate of
  the resulting match.

  Every piece is already proven: RETURN_TO_CSS_TRIGGER reaches CSS,
  GamePhase.on_css() confirms it, CHAR_SEL_CURSOR reads the highlighted slot,
  and css_map_probe.lua showed the cursor genuinely moves under tapped
  directions.

  Navigation is a bounded WALK rather than a precomputed route. css_map_probe
  showed the grid is not a ring -- 0x03+right lands on 0x00 while 0x00+left
  lands on 0x06, so directions are not inverses and a static route would be
  brittle. Tapping a direction and re-reading the cursor is self-correcting:
  it cannot drift, and it stops the moment the target is under the cursor.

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
}
if not run then return end
local log, KEYS = run.log, run.keys

local P1 = MemoryMap.P1_BASE
local function cursor() return memory.readbyte(P1 + MemoryMap.Player.CHAR_SEL_CURSOR) end

local DIRECTIONS = {"right", "down", "left", "up"}
local TAP, SETTLE = 3, 12
local MAX_TAPS = 120

local phase, pframe = "to_css", 0
local dir_i, taps = 1, 0
local visited, path = {}, {}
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
    if pframe > 30 and GamePhase.on_css() then
      log(string.format("# on CSS, cursor starts on slot 0x%02X", cursor()))
      phase, pframe = "navigate", 0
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
    if here == TARGET_SLOT then
      log(string.format("# reached slot 0x%02X after %d taps: %s",
          here, taps, table.concat(path, " ")))
      phase, pframe = "confirm", 0
      Dev.release_all()
      return
    end
    if taps >= MAX_TAPS then
      log(string.format("# gave up after %d taps, stuck around slot 0x%02X", taps, here))
      Dev.check(run, false, "navigated to the target slot")
      Dev.finish(run); emu.registerafter(nil)
      return
    end

    local step = pframe % (TAP + SETTLE)
    if step == 1 then
      visited[here] = true
    end
    if step <= TAP then
      tap(DIRECTIONS[dir_i], true)
    elseif step == TAP + 1 then
      tap(DIRECTIONS[dir_i], false)
    elseif step == 0 then
      local now = cursor()
      taps = taps + 1
      if now ~= here then
        path[#path + 1] = string.format("%s->%02X", DIRECTIONS[dir_i], now)
      else
        -- That direction is a wall here; try the next one.
        dir_i = dir_i % #DIRECTIONS + 1
      end
    end
    return
  end

  -- 3. Confirm the selection. Both sides must lock in before the match starts,
  --    so P2 is confirmed too rather than assuming the CPU does it.
  if phase == "confirm" then
    confirm_frames = confirm_frames + 1
    local pressing = (confirm_frames % 24) < 4
    local set = {}
    if pressing then
      if KEYS.lp then set[KEYS.lp] = true end
      local p2 = Dev.discover_keys(nil, 2)
      if p2.lp then set[p2.lp] = true end
    end
    pcall(joypad.set, set)

    if GamePhase.in_match(1) then
      Dev.release_all()
      log("# match started")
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
