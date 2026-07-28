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
local GamePhase  = require 'scripts.state.game-phase'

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
-- The run: declare preconditions, then measure
-- ---------------------------------------------------------------------
--
-- A precondition that only logs is half a verb. lemalta polls the harness log
-- for a completion marker and, when it finds one, parses
-- "SUMMARY: <n> passed, <n> failed" to decide pass/fail. So a failed
-- precondition should emit BOTH and stop -- otherwise the harness runs on
-- against a rig it already knows is wrong, and lemalta sits through the whole
-- timeout before reporting nothing useful.
--
--   local run = Harness.begin{
--     log = "bp_variant.log", marker = "BP_VARIANT_DONE",
--     require = { character = {[1] = "MO"}, in_match = true, inputs = true },
--   }
--   if not run then return end          -- aborted; marker + SUMMARY already written
--
-- Returns a run table on success, or nil having already written the failure.

local function emit_summary(log, marker, passed, failed)
  log(string.format("SUMMARY: %d passed, %d failed", passed, failed))
  log(marker)
end

function Harness.begin(opts)
  local log = Harness.logger(opts.log)
  local marker = opts.marker or "HARNESS_DONE"
  local req = opts.require or {}
  local failures = {}

  log("# " .. (opts.title or "harness"))

  -- Savestate FIRST, before any precondition is judged: a harness that can put
  -- the game into the state it needs beats one that can only complain. The
  -- character/phase checks below then verify the load actually did what was
  -- expected, rather than trusting it.
  if opts.savestate then
    log("# loading savestate: " .. opts.savestate)
    local loaded = pcall(savestate.load, opts.savestate)
    if not loaded then
      failures[#failures + 1] = "savestate.load failed for " .. opts.savestate
    else
      -- Let the load settle; reads taken on the same frame can still show the
      -- pre-load state.
      for _ = 1, (opts.savestate_settle or 2) do emu.frameadvance() end
    end
  end

  log("# players: " .. Harness.describe_players())
  log("# phase: " .. Harness.phase())

  if req.character then
    for player, want in pairs(req.character) do
      if not Harness.is_character(player, want) then
        failures[#failures + 1] = string.format(
          "P%d is %s, expected %s", player,
          tostring(Harness.character(player)), tostring(want))
      end
    end
  end

  if req.in_match and not Harness.in_match(req.in_match_player or 1) then
    failures[#failures + 1] = string.format(
      "not in a live match (phase is '%s') -- wrong savestate, or the game is "
      .. "on a menu", Harness.phase())
  end

  if req.on_css and not Harness.on_css() then
    failures[#failures + 1] = string.format(
      "not on the character-select screen (phase is '%s')", Harness.phase())
  end

  local keys
  if req.inputs then
    keys = Harness.discover_keys(log, req.input_player or 1)
    if next(keys) == nil then
      failures[#failures + 1] =
        "no joypad keys resolved -- the run would press nothing, which looks " ..
        "exactly like 'the move never triggers'"
    end
  end

  if #failures > 0 then
    log("# PRECONDITIONS FAILED:")
    for _, f in ipairs(failures) do log("#   - " .. f) end
    log("# Stopping. Measuring against a rig known to be wrong produces " ..
        "confident nonsense, which is worse than no result.")
    emit_summary(log, marker, 0, #failures)
    return nil
  end

  --[[ EVERY HARNESS RUNS AT NORMAL SPEED unless it opts out.

    The game skips drawing on a schedule set by the speed byte at 0xFF8116
    (frameskip.lua: skip = bit (counter % 32) of PATTERNS[speed % 16]; speed 0
    is the all-zero pattern, never skip). A measurement taken while frames are
    being skipped is measuring a different thing from one taken at full speed,
    and nothing in the log would say so.

    That is not hypothetical here. The frame-order probe reported
    Get_CPS2_Inputs firing 0.81 times per DRAWN frame -- less than once, which
    nothing explained -- and it ran without pinning the speed. Rates counted
    per drawn frame are meaningless if drawn frames are a varying subset of
    ticks.

    Held once at start and re-asserted by callers that care; the game rewrites
    this byte on round start and menu transitions. Pass normal_speed = false
    to opt out, and the log says which applied so a reader never has to guess
    which regime a number came from.
  ]]
  local SPEED_ADDR = MemoryMap.SYSTEM_BASE + 0x116
  local prior_speed = nil
  if opts.normal_speed ~= false then
    local okr, v = pcall(memory.readbyte, SPEED_ADDR)
    if okr then
      prior_speed = v
      if v ~= 0 then pcall(memory.writebyte, SPEED_ADDR, 0) end
      log(("# speed: forced to 0 (was %d) -- every tick is drawn"):format(v))
    else
      log("# speed: could not read 0xFF8116; frameskip regime UNKNOWN")
    end
  else
    local okr, v = pcall(memory.readbyte, SPEED_ADDR)
    log(("# speed: NOT pinned (currently %s) -- rates may reflect frameskip")
          :format(okr and tostring(v) or "?"))
  end

  log("# preconditions ok")
  local run = {
    log = log, marker = marker, keys = keys,
    frame = 0, passed = 0, failed = 0,
    speed_addr = SPEED_ADDR, prior_speed = prior_speed,
  }

  -- Optional structured observation channel (scripts/dev/streams.lua):
  -- streams = true derives <log>.ndjson beside the log; a string names the
  -- path explicitly. Records are frame-stamped from run.frame and tagged
  -- with a run id, so streams correlate within a run and across runs.
  if opts.streams then
    local Streams = require 'scripts.dev.streams'
    local spath = (type(opts.streams) == "string") and opts.streams
                  or (opts.log:gsub("%.log$", "") .. ".ndjson")
    local run_id = opts.run_id
                   or (opts.log:gsub("%.log$", "") .. "-" .. os.date("%Y%m%d-%H%M%S"))
    run.streams = Streams.open{
      path = spath, run_id = run_id,
      frame_fn = function() return run.frame end,
    }
    log("# streams: " .. spath .. " (run " .. run_id .. ")")
  end

  return run
end

-- Record a check inside the run, so the final SUMMARY reflects real assertions
-- rather than just "it reached the end".
function Harness.check(run, condition, description)
  if condition then
    run.passed = run.passed + 1
    run.log("# ok   " .. description)
  else
    run.failed = run.failed + 1
    run.log("# FAIL " .. description)
  end
  return condition
end

function Harness.finish(run)
  -- Put the speed back. A harness that leaves the game in a state nobody
  -- chose is a harness that quietly changes the next run's results.
  if run.prior_speed ~= nil and run.speed_addr then
    pcall(memory.writebyte, run.speed_addr, run.prior_speed)
  end
  if run.streams then
    run.log(string.format("# streams: %d record(s) emitted", run.streams.emitted))
    run.streams:close()
  end
  emit_summary(run.log, run.marker, run.passed, run.failed)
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

-- Phase predicates delegate to scripts/state/game-phase.lua, which the live
-- trainer uses too -- these are facts about the game, not about testing, and
-- having two copies is how they drift.
function Harness.in_match(player) return GamePhase.in_match(player) end
function Harness.on_css()         return GamePhase.on_css() end
function Harness.phase()          return GamePhase.name() end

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
-- Body extracted to scripts/utilities/joypad-keys.lua so the char-select
-- driver can use it without requiring the dev harness; this wrapper keeps
-- every existing call site and spec working unchanged.
local joypadKeys = require 'scripts.utilities.joypad-keys'
function Harness.discover_keys(log, player)
  return joypadKeys.discover(log, player)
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
