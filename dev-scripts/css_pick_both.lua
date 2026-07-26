--[[
  Drive character select with BOTH pads: P1 picks Lei-Lei, P2 picks Jedah,
  then hold the loaded match on screen for visual inspection.

  Same proven pieces as css_make_savestate.lua, doubled per player:
  settle (steady non-zero cursor + restriction timer 0), a grid walk per
  pad, LP to confirm (any attack button confirms -- CHAR-SEL_Input-Analysis
  0x020B38). Slot==char_id is only OBSERVED for 0x01/0x05, so who actually
  loaded is verified through the authoritative table after the match
  starts -- wrong fighters fail loudly.

  Navigation routes over the LEARNED grid map (scripts/state/css-grid.lua,
  persisted beside this script as css_grid_map.lua): BFS over known edges
  when the map already connects cursor to target, exploring unknown
  directions otherwise, learning every observed move either way. First run
  explores; later runs walk shortest known routes. The exploration
  fallback is a rotor walk: each slot remembers which direction to try
  NEXT, advanced on every visit. The maker's old rule -- rotate direction
  only when a tap doesn't move -- orbits forever on this screen, because
  the grid has NO WALLS: every direction wraps, vertically included in
  BOTH directions (measured from this script's own path logs: 0x08+up->0x00
  and 0x00+up->0x07 cross rows going up, and the unbroken chain
  0x05+down->0x0A+down->0x09+down->0x0B only fits down wrapping as well;
  also watched live). So a
  direction that "keeps working" keeps getting used, and the cursor loops
  one row while the target sits on the other (watched happen: 120
  right-taps circling row 1 hunting 0x0D). Movements are not inverses
  either -- 0x01+down->0x06 but 0x06+up->0x03, the staggered-arc layout --
  so route-planning from assumed symmetry would misstep too. Rotor walks
  visit every edge, wrapping or not.

  RUN (watchable):
    lemalta test --target desktop \
      --lua /home/nbee/dev/anita/phobos/dev-scripts/css_pick_both.lua \
      --log css_pick_both.log --marker CSS_PICK_BOTH_DONE --timeout 300
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'
local Grid      = require 'scripts.state.css-grid'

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
  streams = true,
}
if not run then return end
local log = run.log

-- Every observed tap outcome goes on the stream, moves and non-moves
-- alike -- the reducer (tools/css_grid_from_streams.py) rebuilds/audits
-- the committed map from these accumulated records.
local function emit_move(p, from, dir, to)
  if run.streams then
    run.streams:emit("css.move", {p = p, from = from, dir = dir, to = to,
                                  moved = to ~= nil})
  end
end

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

local DIRECTIONS = Grid.DIRECTIONS
local TAP, SETTLE = 3, 12
local CYCLE = TAP + SETTLE
local MAX_TAPS = 120

-- The learned grid persists BESIDE this script (FBNeo chdirs here), so
-- every walker run routes over what previous runs discovered and only
-- explores where the map is still blank.
local grid = Grid.load("css_grid_map.lua")
log(string.format("# grid map: %d known edges", grid:edge_count()))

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
        and memory.readbyte(MemoryMap.CharSelect.P1_RESTRICTION_TIMER) == 0 then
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
        -- Arrivals usually land mid-cycle, before the step==0 learning
        -- point -- record the final edge too or the map stays one edge
        -- short of every target it has ever reached.
        if pl.step_dir and pl.step_start and here ~= pl.step_start then
          grid:learn(pl.step_start, pl.step_dir, here)
          emit_move(p, pl.step_start, pl.step_dir, here)
          -- The tap that landed here is spent: clear the step state or the
          -- cycle's tail records a phantom "didn't move" miss at the new
          -- slot for a direction that was never pressed there.
          pl.step_start, pl.step_dir = here, nil
        end
        if pl.ti < #pl.targets then
          -- Intermediate stop. Today that means the randomizer detour:
          -- prove the slot is recognized, observe the game's own per-player
          -- flag (vsav-knowledge RE wiki: player block +0x3C1), and move on
          -- to the real target.
          if here == MemoryMap.CharSelect.RANDOM_SLOT then
            Dev.check(run, true, string.format(
              "P%d detected the Random Select slot under its cursor", p))
            local flag_addr = (p == 2) and MemoryMap.CharSelect.P2_RANDOM_FLAG
                              or MemoryMap.CharSelect.P1_RANDOM_FLAG
            local flag = memory.readbyte(flag_addr)
            log(string.format("#   P%d RANDOM_FLAG (0x%06X) reads 0x%02X while P%d sits on it",
                p, flag_addr, flag, p))
            if run.streams then
              run.streams:emit("css.random_slot", {p = p, hover = true, flag = flag})
            end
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
          if grid:save() then log("# grid map saved (partial -- keep what was learned)") end
          Dev.check(run, false, string.format("P%d navigated to slot 0x%02X", p, pl.targets[pl.ti]))
          Dev.finish(run); emu.registerafter(nil)
          return
        end
        local step = pframe % CYCLE
        if step == 1 then
          pl.step_start = here
          -- Route over the learned map when it already connects here to
          -- the target; otherwise explore an unknown direction from this
          -- slot; otherwise (all four known but target unconnected) fall
          -- back to the rotor so the walk can never wedge.
          local route = grid:route(here, pl.targets[pl.ti])
          if route and #route > 0 then
            pl.step_dir = route[1]
          else
            pl.step_dir = grid:unexplored(here)
            if not pl.step_dir then
              local r = pl.rotor[here] or 1
              pl.rotor[here] = r % #DIRECTIONS + 1
              pl.step_dir = DIRECTIONS[r]
            end
          end
        end
        if step >= 1 and step <= TAP then
          local key = pl.keys[pl.step_dir]
          if key then set[key] = true end
        elseif step == 0 then
          pl.taps = pl.taps + 1
          if not pl.step_dir then
            -- Cleared at an arrival boundary: nothing was pressed for the
            -- rest of this cycle, so there is no outcome to record.
          elseif here ~= pl.step_start then
            pl.path[#pl.path + 1] = string.format("%s->%02X", pl.step_dir, here)
            local learned = grid:learn(pl.step_start, pl.step_dir, here)
            emit_move(p, pl.step_start, pl.step_dir, here)
            if learned == "changed" then
              log(string.format("# GRID CHANGED: 0x%02X+%s used to land elsewhere, now 0x%02X",
                  pl.step_start, pl.step_dir, here))
            end
          else
            -- No movement: genuine non-edge (0x0B+down) or a dropped
            -- input. Report it so exploration stops retrying after
            -- MISS_LIMIT; never persisted either way.
            emit_move(p, pl.step_start, pl.step_dir, nil)
            if grid:note_miss(pl.step_start, pl.step_dir) == Grid.MISS_LIMIT then
              log(string.format("# P%d: 0x%02X+%s does not move; skipping it this session",
                  p, pl.step_start, pl.step_dir))
            end
          end
        end
      end
    end
    pcall(joypad.set, set)

    if all_arrived then
      if grid:save() then
        log(string.format("# grid map saved: %d known edges", grid:edge_count()))
      end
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
