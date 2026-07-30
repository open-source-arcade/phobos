--[[
  Situation: reach a known state, and verify it HELD.

  scripts/dev/timeline.lua answers "in what order did things happen?". Nothing
  answered "was the game actually in the state I think it was?" -- and that is
  where this repo's failures overwhelmingly lived. Four real ones, none of them
  measurement bugs:

    1. A savestate that silently didn't load. An entire session's
       cross-character work measured Demitri while believing it was Morrigan.
       Harness.character_in_state (derive the character from the filename) is
       the seed of this module; this generalises it from "which character" to
       "the whole situation".
    2. Whiffs. investigate_move_advantage_sweep.lua carries an explicit WHIFFED
       abort because the attack sometimes doesn't connect -- i.e. the situation
       it needed was never established, discovered only when the measurement
       failed downstream.
    3. Spacing was a hidden variable that silently changed the data. The
       `|dx| <= 36` gate parks the players at minimum pushbox distance so the
       EARLIEST active frame connects; that is why +0x08/+0x09 read +/-1 against
       the wiki for some moves. Diagnosed only after it looked like a data
       discrepancy. Had spacing been a DECLARED, VERIFIED parameter instead of
       an incidental constant inside a gate, it would have been obvious.
    4. Morrigan's 5HP anomaly (hitstun=2, advantage=-40, still open) is
       plausibly the same class.

  VERIFICATION IS THE MORE VALUABLE HALF. Even if reaching a state stays
  hand-written, asserting it would have caught 1, 2 and probably 4. So
  `verify` names the clause that failed -- "p2 is blocking, expected neutral",
  never a bare false, because a bare false is what made the savestate bug take
  a session to find.

  AND IT MUST HOLD, NOT MERELY START TRUE. `Situation.hold(spec)` re-checks
  every tick during the measurement and latches once broken: a measurement
  taken across a situation change currently looks identical to a clean one.
  Latched rather than momentary on purpose -- a situation that breaks and
  recovers has still invalidated whatever was being counted through it.

  USE

    local Situation = require 'scripts.dev.situation'

    Timeline.run{
      phases = Situation.reach{
        p1 = { character = "Demitri", grounded = true, idle = true },
        p2 = { character = "Morrigan", neutral = true },
        spacing = 36,                 -- EXPLICIT; was incidental
        facing = "toward",
      },
      -- ... then the measurement phases
    }

  READS GO THROUGH `Situation.reader`. One table holding every game read this
  module makes, so a spec can substitute a fake world and the whole clause
  catalogue runs off-emulator. Addresses come from scripts/state/memory-map.lua
  and phase from scripts/state/game-phase.lua -- this module restates neither
  (CLAUDE.md: "Don't restate authoritative data"; a hand-copied char_id table
  once armed one character's breakpoints while driving another's inputs).
]]

local MemoryMap = require 'scripts.state.memory-map'
local Dev       = require 'scripts.dev.harness'

local Situation = {}

local P = MemoryMap.Player

-- ---------------------------------------------------------------------
-- The reader -- every game read, in one replaceable table
-- ---------------------------------------------------------------------

local function byte_at(player, offset)
  local ok, v = pcall(memory.readbyte, MemoryMap.addr(player, offset))
  return ok and v or nil
end

local function word_at(player, offset)
  local ok, v = pcall(memory.readword, MemoryMap.addr(player, offset))
  return ok and v or nil
end

Situation.reader = {
  -- Delegated, not reimplemented: Harness.character goes through
  -- game_memory.get_character, which owns the char_id table.
  character     = function(player) return Dev.character(player) end,
  in_match      = function(player) return Dev.in_match(player or 1) end,

  x             = function(player) return word_at(player, P.X_POS) end,
  -- Height above ground; UP IS LARGER, and 0 is on the floor. Getting that
  -- backwards costs an experiment quietly (see memory-map.lua's Y_POS note).
  y             = function(player) return word_at(player, P.Y_POS) end,
  facing_right  = function(player) return byte_at(player, P.FACING) == 1 end,

  attacking     = function(player) return (byte_at(player, P.IS_ATTACKING) or 0) ~= 0 end,
  hurt          = function(player) return byte_at(player, P.BLOCKING_OR_HIT_FLAG) == 0x02 end,
  thrown        = function(player) return byte_at(player, P.BLOCKING_OR_HIT_FLAG) == 0x06 end,
  airborne      = function(player) return (byte_at(player, P.AIR_STATE) or 0) ~= 0 end,
  -- dummyState.lua's own definition, same address, same constant.
  blocking      = function(player) return byte_at(player, P.ACTION_SUB_STATE) == 0x0C end,
  action_sub    = function(player) return byte_at(player, P.ACTION_SUB_STATE) end,
  hitfreeze     = function(player) return (byte_at(player, P.HITFREEZE_TIMER) or 0) ~= 0 end,

  -- METER alone under-reports above one stock; stocks is the field a
  -- precondition actually means (see memory-map.lua's METER_STOCKS note).
  meter_stocks  = function(player) return byte_at(player, P.METER_STOCKS) end,
  red_life      = function(player) return word_at(player, P.RED_LIFE) end,
}

-- ---------------------------------------------------------------------
-- Derived predicates
-- ---------------------------------------------------------------------

function Situation.spacing(r, a, b)
  local xa, xb = r.x(a or 1), r.x(b or 2)
  if not xa or not xb then return nil end
  local d = xa - xb
  return d < 0 and -d or d
end

-- Does `player` face `other`? Facing is a bare direction bit, so it only means
-- anything next to the two x positions.
function Situation.faces(r, player, other)
  local xa, xb = r.x(player), r.x(other)
  if xa == nil or xb == nil then return nil end
  if xa == xb then return true end          -- perfectly overlapped: no wrong way
  return (xa < xb) == r.facing_right(player)
end

-- "neutral" is the useful compound: doing nothing that would change what a
-- measurement means. Spelled out rather than left to each probe, because every
-- probe spelled it slightly differently.
local function is_neutral(r, player)
  return not r.attacking(player) and not r.blocking(player)
     and not r.hurt(player) and not r.thrown(player)
     and not r.airborne(player)
end
Situation.is_neutral = is_neutral

-- ---------------------------------------------------------------------
-- The clause catalogue
-- ---------------------------------------------------------------------
--
-- Each entry answers one declared key. Order is fixed, so the SAME broken
-- situation always reports the same clause first -- a failure that renames
-- itself between runs is a failure you cannot search for.

local PLAYER_STATES = {
  -- key,        reader fn,    what it means when it is wrong
  { "neutral",   nil },        -- compound, handled below
  { "idle",      nil },        -- alias of neutral
  { "attacking", "attacking" },
  { "blocking",  "blocking"  },
  { "hurt",      "hurt"      },
  { "airborne",  "airborne"  },
  { "grounded",  nil },        -- inverse of airborne
}

-- What is this player actually doing? Used to build the failure message, so it
-- reads "p2 is blocking, expected neutral" rather than "p2.neutral failed".
local function describe(r, player)
  if r.hurt(player)      then return "hurt"      end
  if r.thrown(player)    then return "thrown"    end
  if r.attacking(player) then return "attacking" end
  if r.blocking(player)  then return "blocking"  end
  if r.airborne(player)  then return "airborne"  end
  return "neutral"
end
Situation.describe = describe

local function check_player(r, player, want)
  local tag = "p" .. player

  if want.character ~= nil then
    local got = r.character(player)
    -- Accepts a full name or the two-letter code, same as Dev.is_character.
    local ok = got ~= nil and (got == want.character
                               or Dev.CODE_FOR[got] == want.character)
    if not ok then
      return false, ("%s.character is %s, expected %s")
                      :format(tag, tostring(got), tostring(want.character))
    end
  end

  for _, entry in ipairs(PLAYER_STATES) do
    local key = entry[1]
    if want[key] ~= nil then
      local got
      if key == "neutral" or key == "idle" then
        got = is_neutral(r, player)
      elseif key == "grounded" then
        got = not r.airborne(player)
      else
        got = r[entry[2]](player)
      end
      if got ~= want[key] then
        -- The message names what the player IS, not merely which flag missed:
        -- "p2 is blocking, expected neutral" is actionable; "p2.neutral =
        -- false" sends you back to the memory map.
        return false, ("%s is %s, expected %s%s")
                        :format(tag, describe(r, player),
                                want[key] and "" or "not ", key)
      end
    end
  end

  if want.meter ~= nil then
    local got = r.meter_stocks(player)
    if got == nil or got < want.meter then
      -- Probing EX supers is blocked without this. char-moves/demitri.lua
      -- records min_meter_stocks = 2 for Midnight Pleasure; drive a super
      -- without the meter and the move never comes out, which looks exactly
      -- like a failed probe rather than an unmet precondition.
      return false, ("%s.meter is %s stock(s), expected at least %d")
                      :format(tag, tostring(got), want.meter)
    end
  end

  if want.min_health ~= nil then
    local got = r.red_life(player)
    if got == nil or got < want.min_health then
      -- Don't measure across a KO: the round ends and every subsequent tick
      -- describes a different game.
      return false, ("%s.health is %s, expected at least %d")
                      :format(tag, tostring(got), want.min_health)
    end
  end

  return true
end

-- Verify a situation. Returns true, or false plus the NAMED clause that failed.
function Situation.verify(spec, reader)
  local r = reader or Situation.reader
  assert(type(spec) == "table", "Situation.verify needs a spec table")

  if spec.in_match ~= false then
    if not r.in_match(spec.in_match_player or 1) then
      return false, "not in a live match -- wrong savestate, or the game is on a menu"
    end
  end

  for _, player in ipairs({1, 2}) do
    local want = spec["p" .. player]
    if want then
      local ok, why = check_player(r, player, want)
      if not ok then return false, why end
    end
  end

  if spec.spacing ~= nil then
    local want = spec.spacing
    local lo, hi
    if type(want) == "table" then lo, hi = want.min, want.max else lo, hi = nil, want end
    local got = Situation.spacing(r, 1, 2)
    if got == nil then
      return false, "spacing is unreadable (x positions returned nil)"
    end
    if hi ~= nil and got > hi then
      return false, ("spacing is %d, expected at most %d"):format(got, hi)
    end
    if lo ~= nil and got < lo then
      return false, ("spacing is %d, expected at least %d"):format(got, lo)
    end
  end

  if spec.facing == "toward" then
    for _, pair in ipairs({{1, 2}, {2, 1}}) do
      local who, other = pair[1], pair[2]
      if Situation.faces(r, who, other) == false then
        return false, ("p%d faces away from p%d, expected toward"):format(who, other)
      end
    end
  end

  return true
end

-- ---------------------------------------------------------------------
-- hold -- verify DURING the measurement, not just before it
-- ---------------------------------------------------------------------

-- Returns a checker to call once per tick. It latches: once the situation has
-- broken, every later call keeps reporting the break, because a reading taken
-- across a situation change is invalid even if the situation recovers before
-- the measurement ends.
--
-- BY DEFAULT IT HOLDS ONLY WHAT A MEASUREMENT CANNOT LEGITIMATELY CHANGE:
-- match phase, character, meter and health. Posture, spacing and facing are
-- deliberately NOT held, because the measurement itself moves them -- an attack
-- makes p1 attacking and p2 hurt, and pushback changes spacing on every hit.
-- Holding those would fail by construction on every run, and a check that
-- always fails gets ignored exactly as fast as one that never does.
--
-- `opts.also` opts a transient clause back in, for a measurement that genuinely
-- should not move it: Situation.hold(spec, reader, { also = {"spacing"} }).
local HELD_ALWAYS = { "character", "meter", "min_health" }
local TRANSIENT = { "neutral", "idle", "attacking", "blocking", "hurt",
                    "airborne", "grounded" }

function Situation.hold(spec, reader, opts)
  opts = opts or {}
  local also = {}
  for _, k in ipairs(opts.also or {}) do also[k] = true end

  local held = { in_match = spec.in_match, in_match_player = spec.in_match_player }
  if also.spacing then held.spacing = spec.spacing end
  if also.facing  then held.facing  = spec.facing  end

  for _, player in ipairs({1, 2}) do
    local want = spec["p" .. player]
    if want then
      local keep = {}
      for _, key in ipairs(HELD_ALWAYS) do
        if want[key] ~= nil then keep[key] = want[key] end
      end
      for _, key in ipairs(TRANSIENT) do
        if also[key] and want[key] ~= nil then keep[key] = want[key] end
      end
      held["p" .. player] = next(keep) and keep or nil
    end
  end

  local broken = nil
  local ticks, checked = 0, 0
  return {
    -- Call per tick. Returns true while the situation holds.
    check = function()
      ticks = ticks + 1
      if broken then return false, broken end
      checked = checked + 1
      local ok, why = Situation.verify(held, reader)
      if not ok then
        broken = ("%s (broke at tick %d)"):format(why, ticks)
        return false, broken
      end
      return true
    end,
    broken = function() return broken end,
    -- A hold that never actually ran is not evidence of anything; a caller
    -- that forgets to tick it would otherwise get a silent pass.
    ticks = function() return ticks end,
    spec = held,
  }
end

-- ---------------------------------------------------------------------
-- Post-conditions -- assert the thing you claimed to measure happened
-- ---------------------------------------------------------------------

Situation.POST = {
  connected = {
    desc = "the attack connected (not a whiff)",
    check = function(result) return result.startup ~= nil end,
  },
  box_id_captured = {
    desc = "a box_id was captured on the impact tick",
    check = function(result) return result.box_id ~= nil end,
  },
  was_special = {
    desc = "the move that came out was a special (ACTION_SUB_STATE == 0x0E)",
    check = function(_, r) return r.action_sub(1) == Dev.SPECIAL end,
  },
  not_timed_out = {
    desc = "the rep reached its measurement rather than timing out",
    check = function(result) return not result.timed_out end,
  },
}

-- Run named post-conditions through Dev.check, so they land in the SUMMARY
-- lemalta parses rather than only in prose.
function Situation.check_post(run, result, names, reader)
  local r = reader or Situation.reader
  for _, name in ipairs(names or {}) do
    local post = Situation.POST[name]
    if not post then
      Dev.check(run, false, ("unknown post-condition '%s'"):format(tostring(name)))
    else
      local ok, got = pcall(post.check, result or {}, r)
      Dev.check(run, ok and got and true or false, post.desc)
    end
  end
end

-- ---------------------------------------------------------------------
-- Named presets
-- ---------------------------------------------------------------------
--
-- Spacing changes WHICH SUB-FRAME RECORD you read -- that is a finding, not a
-- convenience. Re-running an existing measurement at mid_range_hit instead of
-- point_blank_hit is the cheapest available test of both the +/-1 damage
-- discrepancy and Morrigan's 5HP anomaly.

Situation.PRESETS = {
  point_blank_hit = { spacing = 36, facing = "toward", p2 = { neutral  = true } },
  mid_range_hit   = { spacing = 60, facing = "toward", p2 = { neutral  = true } },
  blocked         = { spacing = 36, facing = "toward", p2 = { blocking = true } },
}

-- Merge a preset with per-call overrides. Shallow per top-level key, with
-- player sub-tables merged one level deeper so `p2 = {character=...}` adds to
-- the preset's p2 rather than replacing it.
function Situation.preset(name, over)
  local base = Situation.PRESETS[name]
  assert(base, ("unknown situation preset '%s' (have: %s)")
                 :format(tostring(name), table.concat(Situation.preset_names(), ", ")))
  local out = {}
  for k, v in pairs(base) do out[k] = v end
  for k, v in pairs(over or {}) do
    if type(v) == "table" and type(out[k]) == "table" then
      local merged = {}
      for kk, vv in pairs(out[k]) do merged[kk] = vv end
      for kk, vv in pairs(v) do merged[kk] = vv end
      out[k] = merged
    else
      out[k] = v
    end
  end
  return out
end

-- Setup phases, then the measurement phases that follow them. Exists so a probe
-- reads as "establish this situation, THEN measure" in one expression, rather
-- than building the list imperatively and losing that shape.
function Situation.followed_by(setup, measurement)
  local out = {}
  for _, p in ipairs(setup or {}) do out[#out + 1] = p end
  for _, p in ipairs(measurement or {}) do out[#out + 1] = p end
  return out
end

function Situation.preset_names()
  local names = {}
  for k in pairs(Situation.PRESETS) do names[#names + 1] = k end
  table.sort(names)
  return names
end

-- ---------------------------------------------------------------------
-- reach -- Timeline-compatible phases that establish the situation
-- ---------------------------------------------------------------------

-- Emits phases, so this COMPOSES WITH timeline.lua rather than replacing it:
-- the caller concatenates them ahead of its own measurement phases and the dry
-- run renders the whole thing as one reviewable plan.
--
--   phases = Situation.reach{ spacing = 36, ... }
--   for _, p in ipairs(my_measurement_phases) do phases[#phases+1] = p end
function Situation.reach(spec, opts)
  opts = opts or {}
  local r = opts.reader or Situation.reader
  local phases = {}

  -- A savestate reload needs a few ticks before anything read from the player
  -- struct means anything. Deliberate tick count, spelled so it is greppable.
  phases[#phases + 1] = {
    name = "settle",
    until_ = Dev.after_ticks(opts.settle or 3),
    timeout = opts.settle_timeout or 60,
  }

  -- Walk together until the declared spacing is met. Facing-dependent, so it
  -- works from either side rather than assuming p1 starts on the left.
  if spec.spacing ~= nil then
    local want = type(spec.spacing) == "table" and spec.spacing.max or spec.spacing
    phases[#phases + 1] = {
      name = "close_distance",
      hold = function()
        local x1, x2 = r.x(1), r.x(2)
        if x1 == nil or x2 == nil then return {} end
        return { x1 <= x2 and "right" or "left" }
      end,
      hold_desc = "P1:toward-p2",
      desc = ("spacing <= %d"):format(want),
      observe = function() return { spacing = Situation.spacing(r, 1, 2) } end,
      gate_value = function(ctx)
        return ("spacing was %s, needed <= %d")
                 :format(tostring(ctx.cur.spacing), want)
      end,
      until_ = function(ctx)
        return (ctx.cur.spacing or math.huge) <= want
      end,
      timeout = opts.close_timeout or 300,
    }
  end

  --[[ Let go, and let the spacing stop moving.

    Walking changes x every tick, so "spacing <= 36" is true on the tick the
    gate samples and need not be true on the next one. Measured: walking P1
    into P2 from this savestate, the gate fires at 36 and the very next tick
    reads 39 -- while releasing the input settles to 33 within two ticks and
    holds there for at least 40. 36 was never a distance the players rest at;
    it was a value the walk cycle passed through.

    That is not a rounding detail. Everything downstream -- which active frame
    connects, and therefore startup, hitstun, and the box id captured on impact
    -- is a function of the distance at the moment of the attack. Gating on a
    transient means every rep attacks from a slightly different place while the
    log reports one declared number, which is exactly the "spacing was a hidden
    variable that silently changed the data" failure this module exists for.

    So this is a state gate, not a settle: no input, and the distance the same
    on two consecutive ticks. `Dev.after_ticks` would have been the wrong tool
    -- it would have picked a number and hoped.
  ]]
  if spec.spacing ~= nil then
    phases[#phases + 1] = {
      name = "settle_spacing",
      desc = "spacing unchanged for two ticks, with no input",
      observe = function() return { spacing = Situation.spacing(r, 1, 2) } end,
      gate_value = function(ctx)
        return ("spacing %s -> %s, still moving")
                 :format(tostring(ctx.prev.spacing), tostring(ctx.cur.spacing))
      end,
      until_ = function(ctx)
        return ctx.cur.spacing ~= nil and ctx.cur.spacing == ctx.prev.spacing
      end,
      timeout = opts.settle_spacing_timeout or 60,
    }
  end

  -- The whole point: assert the situation before anything is measured, and
  -- abort NAMING THE CLAUSE if it is not what was declared. Without this the
  -- measurement runs anyway and the wrongness surfaces, if at all, as a number
  -- that looks merely surprising.
  phases[#phases + 1] = {
    name = "verify_situation",
    desc = "the declared situation holds",
    -- Observe what verify is about to read. Without this the phase inherits the
    -- previous one's `cur`, and the tape prints a stale number against a fresh
    -- tick -- which is how a verify failure reading 39 came to sit beside a
    -- tape row claiming 36 for the same tick.
    observe = function() return { spacing = Situation.spacing(r, 1, 2) } end,
    until_ = function(ctx)
      local ok, why = Situation.verify(spec, r)
      if not ok then
        ctx.log("# situation NOT established: " .. tostring(why))
        ctx.abort("situation: " .. tostring(why))
        return false
      end
      -- Stamp the ACTUAL distance onto the rep's result, not the declared one.
      --
      -- A preset says `spacing = 36`, which means "at most 36"; the players
      -- actually come to rest at 33. Everything downstream -- which active
      -- frame connects, and so startup, hitstun and the box id -- is a
      -- function of the real number, and this repo's own history is what
      -- happens without it: Demitri's committed table was measured at mid
      -- range and Morrigan's at point blank, both labelled neither, and
      -- reconciling them cost two sessions. A measurement that cannot say how
      -- far apart the players were is not reproducible, so every row carries
      -- it from here on.
      if ctx.result then ctx.result.spacing = ctx.cur.spacing end
      return true
    end,
    timeout = opts.verify_timeout or 5,
  }

  return phases
end

return Situation
