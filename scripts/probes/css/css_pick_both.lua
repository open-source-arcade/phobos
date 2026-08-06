--[[
  Select a matchup (or several, in rounds) on the character-select screen.

  The matchup comes from the CSS_MATCHUP environment variable, which lemalta
  passes straight through to the emulator:

    CSS_MATCHUP="Gallon vs Q-Bee" \
      lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_pick_both.lua \
        --log css_pick_both.log --marker CSS_PICK_BOTH_DONE --timeout 300 --follow css

    # several rounds: each match holds a few seconds, then the run forces a
    # return to CSS and selects the next pair
    CSS_MATCHUP="Gallon vs Q-Bee; Victor vs Anakaris" lemalta test ...

  Names resolve through the authoritative id table (game_memory
  character_names), case-insensitive, punctuation ignored ("qbee", "Q-Bee",
  "lei lei" all work). Slot == char_id on this screen; who actually loaded
  is verified through the same table after each match starts.

  Navigation routes over the ROM's own movement table
  (dev-scripts/css_grid_map.lua, extracted from 0x0211E4
  character_select_neighbors): BFS shortest route, exploration only if the
  map were ever incomplete, LP to confirm (any attack button confirms --
  CHAR-SEL_Input-Analysis 0x020B38). Every tap outcome still goes on the
  observation stream and is learned/audited against the map: a GRID CHANGED
  here is a real finding now, not exploration.

  Defaults to "Lei-Lei vs Jedah" when CSS_MATCHUP is unset.

  CSS_MATCHUP format, exactly as parse_matchups reads it:
    * rounds are separated by ";"  -- "A vs B; C vs D"
    * a round is "X vs Y" (also "X VS. Y") or "X / Y"
    * names are lowercased with every non-alphanumeric character stripped, so
      "qbee", "Q-Bee", "lei lei" and "Lei-Lei" all resolve
    * Random Select (0x0B) is REFUSED by name -- it would load an arbitrary
      fighter behind a specific label
    * an unparseable round or an unknown name aborts the whole run on the
      "CSS_MATCHUP parsed" check, and the log prints every valid name first

  Log lands at scripts/probes/css/css_pick_both.log, the stream beside it as
  css_pick_both.ndjson.

  THREE Dev.checks PER ROUND, all in the `inspect` phase at pframe 180: P1 is
  the requested fighter, P2 is the requested fighter, in a live match. Every
  other Dev.check in this file is a fail_out -- an early exit that ends the
  run. So the expected total is 3 x the number of rounds, and the COUNT is the
  result: a SUMMARY that is not a multiple of 3, or is a smaller multiple than
  the rounds you asked for, means a round aborted.

  THE NON-VACUITY CHECK IS THE PAIR OF NAME ASSERTIONS. They are resolved
  after the match starts, through the authoritative table (Dev.character ->
  game_memory.character_names), never from the cursor value the navigation
  itself produced -- so a run that pressed nothing, or navigated by luck,
  cannot pass by agreeing with itself.

  EXPECT for the two-round example above: SUMMARY: 6 passed, 0 failed.

  [MEASURED] dev-scripts/css_pick_both.log, 2026-07-26, with
  CSS_MATCHUP="Gallon vs Q-Bee; Victor vs Anakaris", starting from P1=Demitri
  P2=Morrigan. That log predates the move of these probes out of dev-scripts/
  and is gitignored, so it may not be on your disk. What it recorded:

    # grid map: 64 known edges
    round 1  on CSS and settled: P1cur=0x01 P2cur=0x05
             P1 -> 0x02 (Gallon) in 2 taps, P2 -> 0x0C (Q-Bee) in 2 taps
             match started after 220 confirm frames
    round 2  on CSS and settled: P1cur=0x01 P2cur=0x05
             P1 -> 0x03 (Victor) in 0 full taps, P2 -> 0x06 (Anakaris) in 1
             match started after 221 confirm frames
    9 records emitted to css_pick_both.ndjson

  TWO THINGS IN THAT LOG ARE WORTH KNOWING BEFORE READING A NEW ONE:

    * THE CURSORS RESET TO 0x01 / 0x05 EVERY ROUND. Round 2 settled on the
      same pair after a Gallon-vs-Q-Bee match, so CSS restores a fixed default
      rather than leaving the cursors on the fighters that were just loaded.
      Do not use "the cursor is where I left it" as a routing assumption.
    * "after 0 full taps" WITH AN EMPTY PATH DOES NOT MEAN "already there".
      Round 2's P1 sat on 0x01 at settle and reached 0x03 two navigate frames
      later -- 0x01+right->0x03, which is what css_map_probe recorded and what
      scripts/state/css-grid-map.lua holds. The cursor moved on the first HELD
      frame, before the tap cycle closed and incremented pl.taps.

  A CORRECTION TO THE PROSE ABOVE, which the log settles: the navigation map
  is NOT read from dev-scripts/css_grid_map.lua -- no such file exists. The
  code calls Grid.load_default(), which requires the committed module
  scripts/state/css-grid-map.lua (64 edges, extracted from ROM 0x0211E4). That
  grid is opened with NO path, so Grid:save() is a permanent no-op and the
  "# grid map saved" lines this file logs can never appear. Their absence is
  correct, not a symptom. Runtime learning still happens in memory, which is
  what makes a GRID CHANGED line meaningful.

  HIDDEN CHARACTERS ARE NOT SELECTABLE HERE and the parser does not stop you
  asking. BY_NAME is built from the whole of game_memory.character_names, so
  CSS_MATCHUP="Dark Gallon vs Oboro" parses cleanly -- and then the router
  hunts for cursor slots 0x12 and 0x18, which are not on this screen, until
  MAX_TAPS (120) trips fail_out. Shadow is reached by START inputs on the
  Random Select slot (annotations: 0xFF8842, "Start inputs at Random-Select
  Counter"; the wiki puts P1's counter at 0xFF8444 and records five presses),
  which this probe does not drive at all.

  FAIL LOOKS LIKE: "round N: P1 navigated to slot 0xXX (name)" -- 120 taps and
  the router never arrived, which is a routing or input failure, not a grid
  finding; "round N: P1 is Y (wanted X)" -- both cursors reported on target
  and the wrong fighter loaded, which would mean slot does NOT equal char_id
  on this screen and is the most serious result this probe can produce; "round
  N: match started after confirming" after 900 confirm frames, with the
  cursors on target -- confirm not taking (compare css_confirm_probe.lua); or
  a "# GRID CHANGED" line, which says the machine disagrees with the
  ROM-extracted map and must be reported rather than re-learned away.
]]

local MemoryMap  = require 'scripts.state.memory-map'
local GamePhase  = require 'scripts.state.game-phase'
local Dev        = require 'scripts.dev.harness'
local Grid       = require 'scripts.state.css-grid'
local gameMemory = require 'scripts.utilities.game_memory'

local HOLD_BETWEEN = 300  -- ~5s of each match before moving to the next round
local HOLD_FINAL   = 600  -- ~10s on the last one

-- ---------------------------------------------------------------------
-- Resolve the requested matchup(s) BEFORE spending any emulator time.
-- ---------------------------------------------------------------------

local function canon(s) return s:lower():gsub("[^%w]", "") end

local BY_NAME = {}
for id, name in pairs(gameMemory.character_names) do
  BY_NAME[canon(name)] = { id = id, name = name }
end

local function parse_matchups(spec)
  local rounds, errs = {}, {}
  for pair in spec:gmatch("[^;]+") do
    local a, b = pair:match("^%s*(.-)%s+[vV][sS]%.?%s+(.-)%s*$")
    if not a then a, b = pair:match("^%s*(.-)%s*/%s*(.-)%s*$") end
    if not a then
      errs[#errs + 1] = ("cannot parse %q (want 'X vs Y')"):format(pair)
    else
      local p1, p2 = BY_NAME[canon(a)], BY_NAME[canon(b)]
      for txt, hit in pairs({[a] = p1, [b] = p2}) do
        if not hit then errs[#errs + 1] = ("unknown character %q"):format(txt)
        elseif hit.id == MemoryMap.CharSelect.RANDOM_SLOT then
          errs[#errs + 1] = "Random Select is not a matchup target -- it would "
            .. "load an arbitrary fighter behind a specific name"
        end
      end
      if p1 and p2 then rounds[#rounds + 1] = { p1 = p1, p2 = p2 } end
    end
  end
  return rounds, errs
end

local spec = os.getenv("CSS_MATCHUP") or "Lei-Lei vs Jedah"
local rounds, errs = parse_matchups(spec)

local run = Dev.begin{
  title = ("select matchup(s): %s"):format(spec),
  log = "css_pick_both.log",
  marker = "CSS_PICK_BOTH_DONE",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log = run.log

if #errs > 0 or #rounds == 0 then
  for _, e in ipairs(errs) do log("#   - " .. e) end
  local names = {}
  for _, v in pairs(BY_NAME) do names[#names + 1] = v.name end
  table.sort(names)
  log("# valid names: " .. table.concat(names, ", "))
  Dev.check(run, false, "CSS_MATCHUP parsed")
  Dev.finish(run)
  return
end

local function emit_move(rnd, p, from, dir, to)
  if run.streams then
    run.streams:emit("css.move", {round = rnd, p = p, from = from, dir = dir,
                                  to = to, moved = to ~= nil})
  end
end

local DIRECTIONS = Grid.DIRECTIONS
local TAP, SETTLE = 3, 12
local CYCLE = TAP + SETTLE
local MAX_TAPS = 120

local grid = Grid.load_default()
log(string.format("# grid map: %d known edges", grid:edge_count()))

local P2KEYS = Dev.discover_keys(log, 2)

local round_i = 0
local players
local phase, pframe = "next_round", 0
local steady, last_seen = 0, -1
local confirm_frames = 0

local function start_round()
  round_i = round_i + 1
  local r = rounds[round_i]
  log(string.format("# round %d/%d: %s vs %s",
      round_i, #rounds, r.p1.name, r.p2.name))
  players = {}
  for p = 1, 2 do
    local want = (p == 1) and r.p1 or r.p2
    players[p] = {
      keys = (p == 1) and run.keys or P2KEYS,
      want = want,
      addr = MemoryMap.addr(p, MemoryMap.Player.CHAR_SEL_CURSOR),
      rotor = {}, taps = 0, path = {}, arrived = false,
    }
  end
  phase, pframe = "to_css", 0
  steady, last_seen, confirm_frames = 0, -1, 0
end

local function cursor(p) return memory.readbyte(players[p].addr) end

local function fail_out(description)
  if grid:save() then log("# grid map saved (partial)") end
  Dev.check(run, false, description)
  Dev.finish(run)
  emu.registerafter(nil)
end

emu.registerafter(function()
  run.frame = run.frame + 1
  pframe = pframe + 1

  if phase == "next_round" then
    start_round()
    return
  end

  -- 1. Leave the current match for character select.
  if phase == "to_css" then
    if pframe == 1 then
      log("# forcing return to character select")
      memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
    end
    Dev.release_all()
    -- css_transient.lua: on_css() only turns true once the cursors already
    -- hold their final slots, so "on CSS + restriction timer expired + a
    -- steady cursor" is the whole readiness story. Deliberately NO
    -- cursor~=0 clause: 0x00 is Bulleta's slot, a legitimate place for the
    -- cursor to start a later round on.
    if GamePhase.on_css()
        and memory.readbyte(MemoryMap.CharSelect.P1_RESTRICTION_TIMER) == 0 then
      steady = (cursor(1) == last_seen) and (steady + 1) or 0
      last_seen = cursor(1)
      if steady >= 20 then
        log(string.format("# on CSS and settled: P1cur=0x%02X P2cur=0x%02X",
            cursor(1), cursor(2)))
        phase, pframe = "navigate", 0
      end
    elseif pframe > 600 then
      fail_out(string.format("round %d reached character select", round_i))
    end
    return
  end

  -- 2. Both pads walk to their targets over the ROM's movement table.
  if phase == "navigate" then
    local set = {}
    local all_arrived = true
    for p = 1, 2 do
      local pl = players[p]
      local here = cursor(p)
      if here == pl.want.id then
        if pl.step_dir and pl.step_start and here ~= pl.step_start then
          grid:learn(pl.step_start, pl.step_dir, here)
          emit_move(round_i, p, pl.step_start, pl.step_dir, here)
          pl.step_start, pl.step_dir = here, nil  -- spent; no phantom miss
        end
        if not pl.arrived then
          pl.arrived = true
          log(string.format("# P%d on slot 0x%02X (%s) after %d full taps (%d navigate frames): %s",
              p, here, pl.want.name, pl.taps, pframe, table.concat(pl.path, " ")))
        end
      else
        pl.arrived = false
        all_arrived = false
        if pl.taps >= MAX_TAPS then
          fail_out(string.format("round %d: P%d navigated to slot 0x%02X (%s)",
              round_i, p, pl.want.id, pl.want.name))
          return
        end
        local step = pframe % CYCLE
        if step == 1 then
          pl.step_start = here
          local route = grid:route(here, pl.want.id)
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
        if not pl.step_dir then
          -- cleared at an arrival boundary; nothing pressed this cycle
        elseif step >= 1 and step <= TAP then
          local key = pl.keys[pl.step_dir]
          if key then set[key] = true end
        elseif step == 0 then
          pl.taps = pl.taps + 1
          if here ~= pl.step_start then
            pl.path[#pl.path + 1] = string.format("%s->%02X", pl.step_dir, here)
            local learned = grid:learn(pl.step_start, pl.step_dir, here)
            emit_move(round_i, p, pl.step_start, pl.step_dir, here)
            if learned == "changed" then
              log(string.format("# GRID CHANGED: 0x%02X+%s used to land elsewhere, now 0x%02X",
                  pl.step_start, pl.step_dir, here))
            end
          else
            emit_move(round_i, p, pl.step_start, pl.step_dir, nil)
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
      fail_out(string.format("round %d: match started after confirming", round_i))
    end
    return
  end

  -- 4. Verify who loaded, hold the match on screen, then next round / done.
  if phase == "inspect" then
    Dev.release_all()
    local last = round_i == #rounds
    if pframe == 180 then
      local r = rounds[round_i]
      log("# players now: " .. Dev.describe_players())
      Dev.check(run, Dev.character(1) == r.p1.name,
        string.format("round %d: P1 is %s (wanted %s)",
            round_i, tostring(Dev.character(1)), r.p1.name))
      Dev.check(run, Dev.character(2) == r.p2.name,
        string.format("round %d: P2 is %s (wanted %s)",
            round_i, tostring(Dev.character(2)), r.p2.name))
      Dev.check(run, GamePhase.in_match(1),
        string.format("round %d: in a live match", round_i))
    elseif pframe >= 180 + (last and HOLD_FINAL or HOLD_BETWEEN) then
      if last then
        Dev.finish(run)
        emu.registerafter(nil)
      else
        phase, pframe = "next_round", 0
      end
    end
  end
end)
