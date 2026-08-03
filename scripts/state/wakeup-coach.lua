--[[
  The live loop: watch a knockdown, judge the input, say what happened.

  This is what turns the decoded wakeup chain into a trainer. The model already
  says which tick you become actionable and the strip already draws it; nothing
  yet noticed whether you pressed at the right moment. That is the whole point
  of the exercise, and it needed no scenario, no macro and no recording -- it
  works on ordinary play.

  A STATE MACHINE OVER TICKS, kept pure so it can be tested with literals. The
  live wrapper (`attach`) reads memory and the pad; every decision is here.

    idle    -> nothing is happening
    armed   -> the player is in the downed machine; watching for a press
    verdict -> the machine ended; a judgement is being held on screen

  WHY THE ACTIONABLE TICK IS PINNED WHEN FIRST KNOWN. The model withholds its
  figure early in a knockdown -- before a roll is chosen there are two chains
  twenty ticks apart and no honest answer. It starts answering partway through.
  Recomputing `now + remaining` every tick would give the same absolute tick each
  time, so pinning changes no arithmetic; it changes what happens when the model
  DISAGREES with itself, which is a bug worth surfacing rather than averaging
  away. `drift` counts it.

  WHY A PRESS IS AN EDGE. A player holding a button from before the knockdown
  would otherwise register on the window's first tick and score a perfect
  reversal for mashing -- the exact habit this is meant to expose. The caller
  passes `pressed` meaning "went down this tick", and Verdict.first_press
  applies the same rule to a recording.
]]

local Verdict = require 'scripts.state.verdict'

local WakeupCoach = {}

-- How long a judgement stays on screen after the machine ends. Long enough to
-- read, short enough that the next knockdown is not competing with it.
WakeupCoach.HOLD_TICKS = 150

function WakeupCoach.new()
  return {
    phase = "idle",
    tick = 0,
    actionable_tick = nil,   -- absolute, pinned when first known
    input_tick = nil,        -- absolute, first NEW press while armed
    drift = 0,               -- times the model moved its own answer
    verdict = nil,
    hold = 0,
  }
end

-- One tick. `ev` is what the caller observed:
--   downed     : is the player in the downed/get-up machine
--   actionable : ticks REMAINING until actionable, or nil when withheld
--   pressed    : did an attack button go down THIS tick
--   policy     : optional name of whatever filled an open region
--
-- Returns the state; mutates it in place so a caller can keep one table.
function WakeupCoach.step(s, ev)
  ev = ev or {}
  s.tick = s.tick + 1

  if s.phase == "verdict" then
    s.hold = s.hold - 1
    -- A new knockdown outranks an old judgement: the player has moved on, and
    -- holding a stale verdict over a live one is worse than dropping it early.
    --
    -- Spelled out rather than as `ev.downed and nil or s.verdict`, which is the
    -- Lua trap that always yields the RIGHT operand: `true and nil` is nil, and
    -- `nil or x` is x -- so the "clear it" branch kept the stale verdict.
    if ev.downed then
      s.phase, s.verdict, s.hold = "idle", nil, 0
    elseif s.hold <= 0 then
      s.phase, s.hold = "idle", 0
      return s
    else
      return s
    end
  end

  if s.phase == "idle" then
    if not ev.downed then return s end
    s.phase = "armed"
    s.actionable_tick, s.input_tick, s.drift = nil, nil, 0
  end

  -- armed
  if ev.downed then
    if type(ev.actionable) == "number" then
      local absolute = s.tick + ev.actionable
      if s.actionable_tick == nil then
        s.actionable_tick = absolute
      elseif s.actionable_tick ~= absolute then
        -- The model moved its own answer. Keep the FIRST: it is the one the
        -- player was shown, and judging against a figure they never saw would
        -- be scoring them on a countdown that changed underneath them.
        s.drift = s.drift + 1
      end
    end
    -- Only the first press. A mashing player presses many times; the question
    -- is when they COMMITTED.
    if ev.pressed and s.input_tick == nil then s.input_tick = s.tick end
    return s
  end

  -- The machine ended: judge.
  s.phase   = "verdict"
  s.hold    = WakeupCoach.HOLD_TICKS
  s.verdict = Verdict.judge(s.actionable_tick, s.input_tick,
                            { policy = ev.policy })
  return s
end

-- ------------------------------------------------------------------ live --

local MemoryMap = nil    -- required lazily; the pure half must load anywhere

-- Did any attack button go down this tick, for this player?
--
-- joypad.getdown() is the EDGE the rules above want -- keys that went down this
-- frame rather than keys being held. Directions are excluded: holding back to
-- block is not a reversal attempt, and counting it would call every wakeup a
-- perfectly timed input.
local BUTTONS = { "Weak Punch", "Medium Punch", "Strong Punch",
                  "Weak Kick",  "Medium Kick",  "Strong Kick" }

function WakeupCoach.pressed_now(player)
  if type(joypad) ~= "table" or not joypad.getdown then return false end
  local ok, down = pcall(joypad.getdown)
  if not ok or type(down) ~= "table" then return false end
  local prefix = ("P%d "):format(player + 1)
  for _, b in ipairs(BUTTONS) do
    if down[prefix .. b] then return true end
  end
  return false
end

-- Observe one tick from the live machine. `player` is 0 or 1.
function WakeupCoach.observe(player)
  MemoryMap = MemoryMap or require 'scripts.state.memory-map'
  local base = (player == 0) and MemoryMap.P1_BASE or MemoryMap.P2_BASE
  local P = MemoryMap.Player

  local substate = memory.readbyte(base + P.MOVE_SUBSTATE)
  local pub = (type(vsav) == "table" and vsav.publishedlanes)
              and vsav.publishedlanes(player, 8) or nil

  return {
    -- SUB-STATE 10 ONLY -- the downed/get-up machine. Not 4.
    --
    -- 4 is the knockdown REACTION, and it spans the airborne launch and the
    -- bounce before the body is on the floor. The model's actionable figure
    -- there covers that flight, which does not decrement one per tick, so
    -- `now + remaining` is not constant across it: pinning the boundary during
    -- 4 fixed it ~50 ticks too early and every later answer disagreed. Measured
    -- as drift 42 on one knockdown, by the counter that exists for exactly this.
    --
    -- 10 is also the window a wakeup trainer is about: the roll, the get-up, and
    -- the reversal the player is trying to time.
    downed     = (substate == 10),
    actionable = pub and pub.actionable and pub.actionable.frames or nil,
    pressed    = WakeupCoach.pressed_now(player),
  }
end

-- THE LIVE STATE, one per player, so a renderer can read the current judgement
-- without owning the loop. Nil until attached.
WakeupCoach.live = { [0] = nil, [1] = nil }

-- Step both players once per LOGIC TICK, through the frameskip service.
--
-- The tick clock, not the frame clock: the verdict is in ticks, and at turbo a
-- frame is one or two of them. Stepping per frame would under-count the wait and
-- flatter the player -- exactly the error the whole chain was re-measured to
-- remove.
--
-- Returns an unsubscribe function, or nil when there is nothing to attach to.
function WakeupCoach.attach()
  local frameskip = require 'scripts.core.frameskip-service'
  if not (frameskip and frameskip.get_current_frame_frameskip_data) then return nil end
  WakeupCoach.live[0] = WakeupCoach.new()
  WakeupCoach.live[1] = WakeupCoach.new()
  return frameskip.get_current_frame_frameskip_data():subscribe(function()
    for player = 0, 1 do
      local ok, ev = pcall(WakeupCoach.observe, player)
      if ok then WakeupCoach.step(WakeupCoach.live[player], ev) end
    end
  end)
end

-- What to show for this player right now, or nil. A held judgement only.
function WakeupCoach.showing(player)
  local s = WakeupCoach.live[player]
  if not (s and s.phase == "verdict" and s.verdict) then return nil end
  return s.verdict
end

return WakeupCoach
