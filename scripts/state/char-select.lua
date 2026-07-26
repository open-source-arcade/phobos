--[[
  Drive the character-select screen to a requested matchup, from training
  mode. The module stage-select.lua's header wished for ("might be
  appropriate to move functionality related to char select to a dedicated
  char select module someday").

  API:
    CharSelect.request(p1_id, p2_id)  -- start; ignored while already busy
    CharSelect.tick()                 -- call once per frame, every frame
    CharSelect.active()               -- a request is in progress
    CharSelect.status()               -- one-line human state, for the HUD

  tick() must run on frames where no match is live (that is the whole
  point), so it is called from hooks/register-after.lua BEFORE the
  match_begun gate -- the same reasoning as hotkeyEvents.push().

  How each step works (all proven in dev-scripts/css_* harnesses):
  - RETURN_TO_CSS_TRIGGER (0x0C) forces a live match back to CSS.
  - Readiness = GamePhase.on_css() + restriction timer (0xFF8439) expired
    + 20 steady frames of P1's cursor. css_transient.lua: on_css() only
    turns true once cursors already hold final slots. No cursor~=0 clause:
    0x00 is Bulleta's slot, a legitimate starting position.
  - Navigation: BFS over the ROM's own movement table
    (scripts/state/css-grid-map.lua, extracted from 0x0211E4). Tap 3
    frames, settle 12. A GRID CHANGED print here means the game moved the
    cursor somewhere the ROM table says it shouldn't -- report it.
  - Any single attack button confirms (LP; each button is just a costume
    -- CHAR-SEL_Input-Analysis 0x020B38). Both pads are confirmed; the
    match starting is the success signal.

  Inputs go through joypad.set only while no match is live, so this never
  fights the dummy/recording systems, which act mid-match.
]]

local MemoryMap  = require 'scripts.state.memory-map'
local GamePhase  = require 'scripts.state.game-phase'
local Grid       = require 'scripts.state.css-grid'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local CharSelect = {}

local TAP, SETTLE = 3, 12
local CYCLE = TAP + SETTLE
local MAX_TAPS = 120
local DIRECTIONS = Grid.DIRECTIONS

local grid = Grid.load_default()

local state = "idle"   -- idle | to_css | navigate | confirm | verify
local sframe = 0
local players, keys
local steady, last_seen = 0, -1
local confirm_frames = 0
local status_line = ""

local function say(msg)
  status_line = msg
  print("[char-select] " .. msg)
end

function CharSelect.active() return state ~= "idle" end
function CharSelect.status() return status_line end

function CharSelect.request(p1_id, p2_id)
  if state ~= "idle" then
    say("busy -- ignoring a second request")
    return false
  end
  for _, id in ipairs({p1_id, p2_id}) do
    if id == MemoryMap.CharSelect.RANDOM_SLOT or grid.edges[id] == nil then
      say(("refused: 0x%02X is not a selectable slot"):format(id))
      return false
    end
  end
  keys = keys or { [1] = joypadKeys.discover(print, 1),
                   [2] = joypadKeys.discover(print, 2) }
  players = {}
  for p = 1, 2 do
    players[p] = {
      want = (p == 1) and p1_id or p2_id,
      addr = MemoryMap.addr(p, MemoryMap.Player.CHAR_SEL_CURSOR),
      rotor = {}, taps = 0, arrived = false,
      step_start = nil, step_dir = nil,
    }
  end
  state, sframe = "to_css", 0
  steady, last_seen, confirm_frames = 0, -1, 0
  say(("selecting 0x%02X vs 0x%02X"):format(p1_id, p2_id))
  return true
end

local function abort(why)
  say("aborted: " .. why)
  pcall(joypad.set, {})
  state = "idle"
end

local function cursor(p) return memory.readbyte(players[p].addr) end

function CharSelect.tick()
  if state == "idle" then return end
  sframe = sframe + 1

  if state == "to_css" then
    if sframe == 1 then
      -- Already sitting on CSS (e.g. the user paused there)? Skip the
      -- trigger write -- it only means something during a match.
      if not GamePhase.on_css() then
        memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
      end
    end
    pcall(joypad.set, {})
    if GamePhase.on_css()
        and memory.readbyte(MemoryMap.CharSelect.P1_RESTRICTION_TIMER) == 0 then
      steady = (cursor(1) == last_seen) and (steady + 1) or 0
      last_seen = cursor(1)
      if steady >= 20 then
        state, sframe = "navigate", 0
      end
    elseif sframe > 600 then
      abort("never reached character select")
    end
    return
  end

  if state == "navigate" then
    local set = {}
    local all_arrived = true
    for p = 1, 2 do
      local pl = players[p]
      local here = cursor(p)
      if here == pl.want then
        pl.step_start, pl.step_dir = here, nil
        pl.arrived = true
      else
        pl.arrived = false
        all_arrived = false
        if pl.taps >= MAX_TAPS then
          abort(("P%d could not reach slot 0x%02X"):format(p, pl.want))
          return
        end
        local step = sframe % CYCLE
        if step == 1 then
          pl.step_start = here
          local route = grid:route(here, pl.want)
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
          -- arrival boundary this cycle; nothing to press
        elseif step >= 1 and step <= TAP then
          local key = keys[p][pl.step_dir]
          if key then set[key] = true end
        elseif step == 0 then
          pl.taps = pl.taps + 1
          if here ~= pl.step_start then
            if grid:learn(pl.step_start, pl.step_dir, here) == "changed" then
              say(("GRID CHANGED: 0x%02X+%s landed on 0x%02X -- the ROM table "
                   .. "says otherwise, report this"):format(pl.step_start, pl.step_dir, here))
            end
          else
            grid:note_miss(pl.step_start, pl.step_dir)
          end
        end
      end
    end
    pcall(joypad.set, set)
    if all_arrived then
      state, sframe = "confirm", 0
      pcall(joypad.set, {})
    end
    return
  end

  if state == "confirm" then
    confirm_frames = confirm_frames + 1
    local pressing = (confirm_frames % 30) < 2
    local set = {}
    if pressing then
      for p = 1, 2 do
        if keys[p].lp then set[keys[p].lp] = true end
      end
    end
    pcall(joypad.set, set)
    if GamePhase.in_match(1) then
      pcall(joypad.set, {})
      state, sframe = "verify", 0
    elseif confirm_frames > 900 then
      abort("confirmed repeatedly but no match started")
    end
    return
  end

  if state == "verify" then
    -- A short settle, then report what actually loaded -- through the
    -- same authoritative table the request was made in.
    if sframe >= 60 then
      local gameMemory = require 'scripts.utilities.game_memory'
      local p1 = gameMemory.get_character(MemoryMap.P1_BASE)
      local p2 = gameMemory.get_character(MemoryMap.P2_BASE)
      say(("matchup loaded: %s vs %s"):format(tostring(p1), tostring(p2)))
      state = "idle"
    end
    return
  end
end

return CharSelect
