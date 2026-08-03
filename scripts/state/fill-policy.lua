--[[
  Who supplies the input where a macro deliberately does not.

  An OPEN row is one the macro declines to answer for (MacroRow::open). Something
  has to, and that something is a policy: given the row and where we are in the
  take, it either produces an input for that frame or declines.

  THE INTERFACE IS ONE FUNCTION.

      policy(ctx) -> intent | nil

      ctx    = { player = 0|1, index = <row index>, row = <the recorded row> }
      intent = { dir = 1..9, buttons = { lp, mp, hp, lk, mk, hk } }

  NIL AND NEUTRAL ARE DIFFERENT, and conflating them is the mistake this whole
  module is arranged to prevent. `nil` means the policy declines -- nothing is
  written, so LIVE input flows through, which is the pass-through the C++ side
  already gives an open row for free. An explicit neutral intent means "hold
  nothing", which actively suppresses whatever the human is doing. One hands the
  region over; the other takes it away. Same shape as nil-versus-empty in the
  frameskip and skip-list rules.

  WHY THE INTENT IS NOT A JOYPAD TABLE. joypad.set wants driver key names
  ("P1 Weak Punch"), which differ per harness and per player. Policies deal in
  what the player is DOING; `to_joypad` translates once, at the edge.

  OBSERVABLE IS A REQUIREMENT, not a nicety: the viewer has to be able to say
  which region was open and what filled it, per repetition. So every policy has
  a `name` and it travels with the verdict (scripts/state/verdict.lua).
]]

local FillPolicy = {}

FillPolicy.BUTTONS = { "lp", "mp", "hp", "lk", "mk", "hk" }

-- --------------------------------------------------------------- policies --

-- LIVE: decline, every time. The macro already skips open players in injectRow,
-- so declining IS the pass-through -- there is nothing to write, and writing
-- anything would be worse than doing nothing.
function FillPolicy.live()
  return { name = "live", fill = function() return nil end }
end

-- NEUTRAL: hold nothing, deliberately. Not the same as live: this SUPPRESSES
-- whatever is being held, so the open region is a hole rather than a handover.
function FillPolicy.neutral()
  return {
    name = "neutral",
    fill = function() return { dir = 5, buttons = {} } end,
  }
end

-- A SECOND RECORDED TAKE. `rows` is another macro's rows, snapshotted into Lua
-- (macro.get_row's shape) before this one was loaded -- the C++ side holds one
-- macro at a time, so the other take has to be carried here.
--
-- Aligned by INDEX: open row i is filled from take-B row i. Predictable, and it
-- keeps "the same moment in both takes" meaning the same thing.
--
-- Past the end of B it DECLINES rather than going neutral. Running out of
-- reference is not a decision to hold nothing, and silently neutralising there
-- would look like the second take telling the player to stand still.
function FillPolicy.take(rows)
  return {
    name = "take",
    fill = function(ctx)
      local r = rows and rows[ctx.index + 1]     -- rows are 0-based on the C++ side
      if not r then return nil end
      local side = r[ctx.player == 0 and "p1" or "p2"]
      if not side then return nil end
      local b = {}
      for i, name in ipairs(FillPolicy.BUTTONS) do
        b[name] = side.buttons and side.buttons[i] and true or false
      end
      return { dir = side.dir or 5, buttons = b }
    end,
  }
end

-- THE DUMMY. Holds a direction so the character tech-rolls out of a knockdown,
-- which is the behaviour a wakeup scenario most wants on the other side.
--
-- INPUT, not a memory write. scripts/trainers/rolling.lua drives the same
-- behaviour by writing ROLL_DIRECTION directly, which is right for a training
-- toggle and wrong here: a policy must fill an INPUT region, and a RAM write
-- would bypass the open row entirely -- the region would look filled while no
-- input ever went through it, which is exactly the kind of thing that reads as
-- working and is not.
--
-- THE INPUT FORM IS KNOWN EMPIRICALLY, from this project's own probes: holding
-- a direction and tapping a button through the downed state produces a roll,
-- and verify_actionable_total asserts ROLL_DIRECTION actually went non-zero
-- when it does that. So this is not a guess at a button sequence -- it is the
-- one the wakeup measurements were taken with.
--
-- `dir` is a numpad direction to hold. Which way is "toward" is the caller's
-- question: facing is live state and this module reads no memory.
function FillPolicy.hold(dir, name)
  return {
    name = name or "hold",
    fill = function() return { dir = dir or 5, buttons = {} } end,
  }
end

-- Roll out of a knockdown: hold a direction and tap, which is what the wakeup
-- probes drive. `tap` alternates so it reads as pressing rather than holding --
-- a held button is one press, and the window may open after it.
function FillPolicy.roll(dir, name)
  return {
    name = name or "dummy: roll",
    fill = function(ctx)
      return { dir = dir or 5, buttons = { lp = (ctx.index % 2 == 0) } }
    end,
  }
end

-- ------------------------------------------------------------ application --

-- Numpad direction -> the four cardinal holds.
local DIR = {
  [1] = { down = true, left = true },  [2] = { down = true },
  [3] = { down = true, right = true }, [4] = { left = true },
  [5] = {},                            [6] = { right = true },
  [7] = { up = true, left = true },    [8] = { up = true },
  [9] = { up = true, right = true },
}

local KEY = {
  up = "Up", down = "Down", left = "Left", right = "Right",
  lp = "Weak Punch",  mp = "Medium Punch", hp = "Strong Punch",
  lk = "Weak Kick",   mk = "Medium Kick",  hk = "Strong Kick",
}

-- An intent, as a joypad.set table. `keyfn` maps a driver key name to whatever
-- this harness calls it (Dev.begin hands one out); identity when absent.
--
-- EVERY BIT IS WRITTEN, pressed or not. Setting only the true ones leaves the
-- rest to whatever was held before, so a policy that "presses nothing" would
-- inherit the last frame's buttons -- which is how a scripted dummy ends up
-- mashing.
function FillPolicy.to_joypad(player, intent, keyfn)
  if not intent then return nil end
  local k = keyfn or function(n) return n end
  local prefix = ("P%d "):format(player + 1)
  local out = {}

  local held = DIR[intent.dir or 5] or {}
  for _, d in ipairs({ "up", "down", "left", "right" }) do
    out[k(prefix .. KEY[d])] = held[d] and true or false
  end
  for _, b in ipairs(FillPolicy.BUTTONS) do
    out[k(prefix .. KEY[b])] = (intent.buttons and intent.buttons[b]) and true or false
  end
  return out
end

-- Should this policy act on this row at all?
--
-- Only where the macro left the row OPEN for this player. A policy that wrote
-- on a closed row would be fighting the take it is supposed to be completing,
-- and the resulting run would be neither the recording nor the policy.
function FillPolicy.applies(row, player)
  if not row then return false end
  local side = row[player == 0 and "p1" or "p2"]
  return side ~= nil and side.open == true
end

-- MUTATE THE PIPELINE'S KEY TABLE, rather than calling joypad.set.
--
-- phobos drives input by having each trainer mutate one shared `cur_keys` table
-- (scripts/trainers/dummyNeutral.lua is the model) with a SINGLE joypad.set at
-- the end of register-before. A policy calling joypad.set itself would be a
-- second writer racing that one, and which won would depend on hook order --
-- the kind of thing that works until someone reorders two lines.
--
-- Same every-bit rule as to_joypad: releases are written, not omitted.
function FillPolicy.apply_to_keys(keys, player, intent, keyfn)
  if not (keys and intent) then return keys end
  local t = FillPolicy.to_joypad(player, intent, keyfn)
  for k, v in pairs(t) do keys[k] = v end
  return keys
end

-- How far ahead of the playhead a policy has to aim. See FillPolicy.step.
local LEAD = 1

-- ONE FRAME of a policy against the macro that is playing.
--
-- Calls `apply(player, intent)` for each player the CURRENT row leaves open and
-- the policy has something to say about. Returns how many it filled, so a
-- caller can tell "the policy declined" from "there was no open row" -- and so a
-- probe can assert the policy ran at all rather than assuming it did.
--
-- Deliberately does not apply anything itself: in the training stack the input
-- goes into the shared key table, and in a probe it goes through joypad.set.
-- Same decision, two edges.
function FillPolicy.step(policy, apply)
  if not (policy and policy.fill and apply) then return 0 end
  if type(macro) ~= "table" or not macro.is_playing then return 0 end
  if not macro.is_playing() then return 0 end

  -- THE ROW THE INPUT WILL REACH, not the one the playhead is on.
  --
  -- Two offsets compose, and both point the same way. `macro.playhead()` is the
  -- row the LAST frame applied, so at the moment a script runs it is already
  -- one behind. And a joypad.set does not affect the frame it is written in:
  -- FBA_LuaReadJoypad drains lua_joypads[] at the top of the next frame, before
  -- MacroUpdate encodes that frame's block. Both hold for the registerbefore
  -- and the frameadvance-coroutine styles.
  --
  -- Measured: filling at the playhead put every press exactly one frame late.
  -- Refilling an open region from the take's OWN rows -- which must reproduce
  -- the closed replay frame for frame -- differed on 30 of 40 frames, while the
  -- same presses issued by hand differed on 0. The policy was right about WHAT
  -- to press and wrong about WHEN.
  local head = macro.playhead and macro.playhead() or -1
  if not head or head < 0 then return 0 end
  local index = head + LEAD
  local row = macro.get_row and macro.get_row(index) or nil
  if not row then return 0 end

  local n = 0
  for player = 0, 1 do
    if FillPolicy.applies(row, player) then
      local intent = policy.fill({ player = player, index = index, row = row })
      if intent then apply(player, intent); n = n + 1 end
    end
  end
  return n
end

return FillPolicy
