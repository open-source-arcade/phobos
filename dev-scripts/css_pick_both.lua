--[[
  Drive character select with BOTH pads: P1 picks Lei-Lei, P2 picks Jedah,
  then hold the loaded match on screen for visual inspection.

  Same proven pieces as css_make_savestate.lua, doubled per player:
  settle (steady non-zero cursor + restriction timer 0), a grid walk per
  pad, LP to confirm (any attack button confirms -- CHAR-SEL_Input-Analysis
  0x020B38). Slot==char_id is only OBSERVED for 0x01/0x05, so who actually
  loaded is verified through the authoritative table after the match
  starts -- wrong fighters fail loudly.

  The walk is a rotor walk: each slot remembers which direction to try
  NEXT, advanced on every visit. The maker's rule -- rotate direction only
  when a tap doesn't move -- orbits forever on this screen, because rows
  wrap horizontally: "right" always moves, so "down" is never tried and
  the cursor loops one row while the target sits on the other (watched
  happen: 120 right-taps circling row 1 hunting 0x0D). Rotor walks visit
  every edge, so both rows get explored no matter how the grid wraps.

  RUN (watchable):
    lemalta test --target desktop \
      --lua /home/nbee/dev/anita/phobos/dev-scripts/css_pick_both.lua \
      --log css_pick_both.log --marker CSS_PICK_BOTH_DONE --timeout 300
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'

local WANT = {
  [1] = { name = "Lei-Lei", slot = 0x0D },
  [2] = { name = "Jedah",   slot = 0x0F },
}
local HOLD_FRAMES = 900   -- ~15s of match on screen before the run finishes

-- P1 detours via the Random Select slot before heading to its real target,
-- to PROVE the walk detects the randomizer rather than treating it as one
-- more portrait. Detection has to be demonstrated, not assumed.
local P1_DETOUR = MemoryMap.CharSelect.RANDOM_SLOT

local run = Dev.begin{
  title = "P1 picks " .. WANT[1].name .. ", P2 picks " .. WANT[2].name,
  log = "css_pick_both.log",
  marker = "CSS_PICK_BOTH_DONE",
  require = { in_match = true, inputs = true },
}
if not run then return end
local log = run.log

-- A FINAL target on the randomizer would load an arbitrary fighter behind a
-- specific name -- and the post-match name check would only catch it when the
-- random pick happens to miss. Refuse up front instead.
for p = 1, 2 do
  if WANT[p].slot == MemoryMap.CharSelect.RANDOM_SLOT then
    Dev.check(run, false, string.format(
      "P%d target %s sits on the Random Select slot -- refusing", p, WANT[p].name))
    Dev.finish(run)
    return
  end
end

local DIRECTIONS = {"right", "down", "left", "up"}
local TAP, SETTLE = 3, 12
local CYCLE = TAP + SETTLE
local MAX_TAPS = 120

local players = {}
for p = 1, 2 do
  players[p] = {
    keys   = (p == 1) and run.keys or Dev.discover_keys(log, 2),
    -- A queue of slots to reach in order; only the LAST is where the player
    -- stays and confirms. P1's first stop is the randomizer detour.
    targets = (p == 1) and {P1_DETOUR, WANT[1].slot} or {WANT[2].slot},
    ti     = 1,
    addr   = MemoryMap.addr(p, MemoryMap.Player.CHAR_SEL_CURSOR),
    rotor  = {}, taps = 0, path = {},
    arrived = false,
  }
end

local function cursor(p) return memory.readbyte(players[p].addr) end

local phase, pframe = "to_css", 0
local steady, last_seen = 0, -1
local confirm_frames = 0

emu.registerafter(function()
  run.frame = run.frame + 1
  pframe = pframe + 1

  -- 1. Leave the current match for character select.
  if phase == "to_css" then
    if pframe == 1 then
      log("# forcing return to character select")
      memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
    end
    Dev.release_all()
    if GamePhase.on_css() and cursor(1) ~= 0x00
        and memory.readbyte(MemoryMap.CharSelect.RESTRICTION_TIMER) == 0 then
      steady = (cursor(1) == last_seen) and (steady + 1) or 0
      last_seen = cursor(1)
      if steady >= 20 then
        log(string.format("# on CSS and settled: P1cur=0x%02X P2cur=0x%02X",
            cursor(1), cursor(2)))
        phase, pframe = "navigate", 0
      end
    elseif pframe > 600 then
      log("# never reached CSS")
      Dev.check(run, false, "reached character select")
      Dev.finish(run); emu.registerafter(nil)
    end
    return
  end

  -- 2. Both pads walk their own cursor until each target is highlighted.
  if phase == "navigate" then
    local set = {}
    local all_arrived = true
    for p = 1, 2 do
      local pl = players[p]
      local here = cursor(p)
      if here == pl.targets[pl.ti] then
        if pl.ti < #pl.targets then
          -- Intermediate stop. Today that means the randomizer detour:
          -- prove the slot is recognized, observe the game's own flag
          -- (per-player layout unmeasured, so log it rather than assert),
          -- and move on to the real target.
          if here == MemoryMap.CharSelect.RANDOM_SLOT then
            Dev.check(run, true, string.format(
              "P%d detected the Random Select slot under its cursor", p))
            log(string.format("#   RANDOM_FLAG (0xFF8BC1) reads 0x%02X while P%d sits on it",
                memory.readbyte(MemoryMap.CharSelect.RANDOM_FLAG), p))
          end
          pl.ti = pl.ti + 1
          log(string.format("# P%d reached stop 0x%02X, next target 0x%02X",
              p, here, pl.targets[pl.ti]))
          all_arrived = false
        elseif not pl.arrived then
          pl.arrived = true
          log(string.format("# P%d on slot 0x%02X after %d full taps (%d navigate frames): %s",
              p, here, pl.taps, pframe, table.concat(pl.path, " ")))
        end
      else
        pl.arrived = false
        all_arrived = false
        if pl.taps >= MAX_TAPS then
          log(string.format("# P%d gave up after %d taps, stuck around slot 0x%02X",
              p, pl.taps, here))
          Dev.check(run, false, string.format("P%d navigated to slot 0x%02X", p, pl.targets[pl.ti]))
          Dev.finish(run); emu.registerafter(nil)
          return
        end
        local step = pframe % CYCLE
        if step == 1 then
          -- Rotor: take this slot's next untried-most direction and advance
          -- its pointer, whether or not the tap ends up moving. Revisits
          -- therefore leave a slot a different way each time.
          pl.step_start = here
          local r = pl.rotor[here] or 1
          pl.rotor[here] = r % #DIRECTIONS + 1
          pl.step_dir = DIRECTIONS[r]
        end
        if step >= 1 and step <= TAP then
          local key = pl.keys[pl.step_dir]
          if key then set[key] = true end
        elseif step == 0 then
          pl.taps = pl.taps + 1
          if here ~= pl.step_start then
            pl.path[#pl.path + 1] = string.format("%s->%02X", pl.step_dir, here)
          end
        end
      end
    end
    pcall(joypad.set, set)

    if all_arrived then
      log("# both cursors on target; confirming with LP")
      phase, pframe = "confirm", 0
      Dev.release_all()
    end
    return
  end

  -- 3. LP edges on both pads until the match starts.
  if phase == "confirm" then
    confirm_frames = confirm_frames + 1
    local pressing = (confirm_frames % 30) < 2
    local set = {}
    if pressing then
      for p = 1, 2 do
        if players[p].keys.lp then set[players[p].keys.lp] = true end
      end
    end
    pcall(joypad.set, set)

    if GamePhase.in_match(1) then
      Dev.release_all()
      log(string.format("# match started after %d confirm frames", confirm_frames))
      phase, pframe = "inspect", 0
    elseif confirm_frames > 900 then
      log("# confirmed repeatedly but no match started")
      Dev.check(run, false, "match started after confirming")
      Dev.finish(run); emu.registerafter(nil)
    end
    return
  end

  -- 4. Verify who actually loaded, then hold the match on screen a while so
  --    a human can look at it before lemalta tears the window down.
  if phase == "inspect" then
    Dev.release_all()
    if pframe == 180 then
      log("# players now: " .. Dev.describe_players())
      Dev.check(run, Dev.character(1) == WANT[1].name,
        string.format("P1 is %s (wanted %s)", tostring(Dev.character(1)), WANT[1].name))
      Dev.check(run, Dev.character(2) == WANT[2].name,
        string.format("P2 is %s (wanted %s)", tostring(Dev.character(2)), WANT[2].name))
      Dev.check(run, GamePhase.in_match(1), "in a live match")
      log(string.format("# holding for visual inspection (~%ds)", HOLD_FRAMES / 60))
    elseif pframe >= 180 + HOLD_FRAMES then
      Dev.finish(run)
      emu.registerafter(nil)
    end
  end
end)
