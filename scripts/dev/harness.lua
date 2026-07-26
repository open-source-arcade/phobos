--[[
  Shared scaffolding for dev-script harnesses.

  Seven harness scripts (three written today, four already in fbneo-rr's
  dev-scripts/) each hand-rolled the same three things: joypad-key discovery, a
  quarter-circle input program, and a log helper. That duplication was the small
  problem.

  The expensive one was the absence of PRECONDITIONS. Three runs today reported
  confident conclusions from a rig where the assumed character wasn't loaded and
  no input ever landed:

    * A hand-written char_id table said P1 was Morrigan. The authoritative
      mapping in scripts/utilities/game_memory.lua says 0x01 is Demitri and 0x05
      is Morrigan -- the run had Demitri, so Morrigan's handlers were armed while
      Demitri's inputs were driven.
    * The driven quarter-circle produced no special at all: ACTION_SUB_STATE
      never reached 0x0E and meter never moved. The comparison it fed was
      therefore meaningless, but it still printed a verdict.

  So this module leads with assertions that abort loudly, and reuses
  game_memory.get_character rather than restating the id table. A harness that
  cannot verify its own preconditions should stop, not produce numbers.
]]

local MemoryMap  = require 'scripts.state.memory-map'
local gameMemory = require 'scripts.utilities.game_memory'

local Harness = {}

-- Character name -> the two-letter code used by the breakpoint catalogue and
-- the annotation labels (MO_ShadowBlade_Attempt). Names come from
-- game_memory's CHARACTER_NAMES, so this maps between the two vocabularies
-- rather than introducing a third.
Harness.CODE_FOR = {
  ["Bulleta"] = "BU", ["Demitri"] = "DE", ["Gallon"] = "GA", ["Victor"] = "VI",
  ["Zabel"] = "ZA",   ["Morrigan"] = "MO", ["Anakaris"] = "AN", ["Felicia"] = "FE",
  ["Bishamon"] = "BI", ["Aulbath"] = "AU", ["Sasquatch"] = "SA", ["Q-Bee"] = "QB",
  ["Lei-Lei"] = "LE", ["Lilith"] = "LI",  ["Jedah"] = "JE",   ["Oboro"] = "OB",
}

-- ---------------------------------------------------------------------
-- Logging
-- ---------------------------------------------------------------------

-- Returns log(msg). FBNeo chdir()s to the script's own directory, so a relative
-- name lands beside the harness -- which is where lemalta's --log resolves it.
function Harness.logger(filename)
  local fh = io.open(filename, "w")
  return function(s)
    if fh then fh:write(s .. "\n"); fh:flush() end
    print(s)
  end
end

-- ---------------------------------------------------------------------
-- Preconditions -- assert before measuring
-- ---------------------------------------------------------------------

function Harness.base_for(player)
  return player == 2 and MemoryMap.P2_BASE or MemoryMap.P1_BASE
end

function Harness.character(player)
  return gameMemory.get_character(Harness.base_for(player))
end

function Harness.code(player)
  return Harness.CODE_FOR[Harness.character(player) or ""]
end

-- Both sides at once, for the log header. Knowing WHO is loaded turned out to
-- matter more than anything else a harness prints.
function Harness.describe_players()
  return string.format("P1=%s (%s)  P2=%s (%s)",
    tostring(Harness.character(1)), tostring(Harness.code(1)),
    tostring(Harness.character(2)), tostring(Harness.code(2)))
end

-- True only when `player` is the named character. `want` accepts either the
-- full name ("Morrigan") or the two-letter code ("MO").
function Harness.is_character(player, want)
  local name = Harness.character(player)
  if not name then return false end
  return name == want or Harness.CODE_FOR[name] == want
end

-- Abort the harness rather than measure the wrong thing. Returns false (never
-- throws) so a caller can also handle it, but the message is the point.
function Harness.require_character(log, player, want)
  if Harness.is_character(player, want) then return true end
  log(string.format(
    "# PRECONDITION FAILED: P%d is %s, expected %s. %s",
    player, tostring(Harness.character(player)), tostring(want),
    Harness.describe_players()))
  log("# Refusing to continue -- results against the wrong character are noise.")
  return false
end

-- A live match, not a menu or attract mode. Checked via the animation pointer
-- advancing, which is the same signal the animation-pipeline RE relies on.
function Harness.in_match(player)
  local base = Harness.base_for(player or 1)
  local ptr = memory.readdword(base + MemoryMap.Player.ANIM_FRAME_PTR)
  return ptr >= 0x100000 and ptr < 0x400000
end

-- ---------------------------------------------------------------------
-- Did a move actually come out?
-- ---------------------------------------------------------------------

-- ACTION_SUB_STATE == 0x0E is a special move (memory-map.lua). Watching this is
-- what finally proved the driven inputs were dead -- a breakpoint hit count
-- cannot tell you that, because it counts the check, not the move.
Harness.SPECIAL = 0x0E

function Harness.new_move_watch(player)
  local base = Harness.base_for(player or 1)
  return {
    base = base, prev = nil, entries = 0, frames = 0,
    meter_lo = nil, meter_hi = nil,
  }
end

function Harness.move_watch_tick(w)
  local sub = memory.readbyte(w.base + MemoryMap.Player.ACTION_SUB_STATE)
  local meter = memory.readword(w.base + MemoryMap.Player.METER)
  if sub == Harness.SPECIAL then
    w.frames = w.frames + 1
    if w.prev ~= Harness.SPECIAL then w.entries = w.entries + 1 end
  end
  if not w.meter_lo or meter < w.meter_lo then w.meter_lo = meter end
  if not w.meter_hi or meter > w.meter_hi then w.meter_hi = meter end
  w.prev = sub
  return w
end

function Harness.move_watch_summary(w)
  return string.format("specials=%d (%d frames)  meter=%d..%d",
    w.entries, w.frames, w.meter_lo or -1, w.meter_hi or -1)
end

-- ---------------------------------------------------------------------
-- Input
-- ---------------------------------------------------------------------

-- Discover the real joypad key names instead of guessing them: a mismatch would
-- otherwise press nothing at all, which looks exactly like "the move doesn't
-- trigger this address". Returns a role->keyname table, empty if unavailable.
function Harness.discover_keys(log, player)
  local keys = {}
  local ok, t = pcall(joypad.get, player or 1)
  if not ok or type(t) ~= "table" then
    if log then log("# WARNING joypad.get unavailable: " .. tostring(t)) end
    return keys
  end
  local names = {}
  for k in pairs(t) do names[#names + 1] = k end
  table.sort(names)
  local want = {
    up = "Up", down = "Down", left = "Left", right = "Right",
    lp = "Weak Punch", mp = "Medium Punch", hp = "Strong Punch",
    lk = "Weak Kick",  mk = "Medium Kick",  hk = "Strong Kick",
  }
  local tag = "p" .. tostring(player or 1)
  for role, suffix in pairs(want) do
    for _, n in ipairs(names) do
      if n:sub(-#suffix) == suffix and n:find(tag) then keys[role] = n; break end
    end
    if not keys[role] then
      for _, n in ipairs(names) do
        if n:sub(-#suffix) == suffix then keys[role] = n; break end
      end
    end
  end
  return keys
end

-- An input program is a list of {frames, {roles...}} steps, looped.
Harness.PROGRAMS = {
  -- quarter-circle-forward + punch, with a gap so each repetition is a fresh
  -- motion rather than one long held input.
  qcf_punch = {
    {4, {"down"}}, {4, {"down", "right"}}, {4, {"right"}}, {4, {"right", "lp"}},
    {30, {}},
  },
  idle = { {60, {}} },
}

function Harness.new_driver(keys, program)
  return {keys = keys, program = program, step = 1, step_frame = 0}
end

-- Call once per frame. Presses nothing (explicitly) when the program is idle,
-- so an "idle baseline" phase really is idle rather than merely unattended.
function Harness.drive(d)
  local s = d.program[d.step]
  if not s then d.step, d.step_frame = 1, 0; s = d.program[1] end
  local set = {}
  for _, role in ipairs(s[2]) do
    if d.keys[role] then set[d.keys[role]] = true end
  end
  pcall(joypad.set, set)
  d.step_frame = d.step_frame + 1
  if d.step_frame >= s[1] then d.step, d.step_frame = d.step + 1, 0 end
end

function Harness.release_all()
  pcall(joypad.set, {})
end

return Harness
