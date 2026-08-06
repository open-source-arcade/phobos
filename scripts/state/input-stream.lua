--[[
  PER-PLAYER INPUT CAPTURE, deduped, as a stream.

  WHAT THIS IS, AND WHAT IT USED TO BE. This is the surviving half of
  `scripts/ui/inputHistory.lua`, which was deleted on 2026-08-06. That file did
  two unrelated jobs: it CAPTURED each player's inputs once per frame, and it
  DREW a scrolling input display along the bottom of the game. The drawing is
  gone -- the margin input columns replaced it, and they are better at it (see
  docs/margins.md) -- but the capture had a live consumer that has nothing to
  do with any display, so it moved here rather than dying with the renderer.

  THE CONSUMER IS THE CONSOLE INPUT LOG. `scripts/state/rawStateService.lua`
  subscribes to the P1 stream and prints a timestamped line per recorded input.
  That is why this is in `state/` and not `ui/`: nothing here draws, and the
  thing that reads it is a log.

  WHY NOT READ THE EMULATOR'S NATIVE RING INSTEAD. The shell has its own
  per-frame capture (`input_history_data.cpp`) and the margin columns draw
  straight from it. It would be the better source -- same data, no Lua work --
  but it publishes no Lua-visible stream, only an indexed query. Subscribing is
  the shape rawStateService wants, so until there is a binding that pushes,
  this stays. `[OPEN]` Replacing this with a native push would delete the file.

  DEDUPED, NOT A PER-FRAME LOG. An entry is recorded only when the (direction,
  buttons) pair genuinely differs from the last one recorded for that player.
  Holding a button for two seconds is one entry, not 120.

  FRAMESKIP DOES NOT COST PRECISION HERE. VSAV's own frameskip
  (training_settings.game_speed, see scripts/trainers/vsav-test-menu.lua) runs
  the game's logic twice per displayed frame but FREEZES controller input
  across the skipped tick, so a once-per-displayed-frame read -- this file's
  cadence -- already sees the true value. The one place a skip genuinely does
  cost precision is game-internal timers, which decrement once per internal
  tick and so can jump by 2 between reads; that is not fixable from Lua at this
  cadence and is tracked in fbneo's docs/windowing-gui-layers-notes.md.

  NOTHING IS ALLOCATED ON AN IDLE FRAME, and that is load-bearing rather than
  tidy. Almost every frame records nothing, so allocating a throwaway entry
  table plus a nested buttons table per player per frame was pure garbage:
  measured at 205 KB per 600 completely idle frames, i.e. ~20 KB/s of GC churn
  with nobody touching the controls. The scratch entry below is reused for the
  "did it actually change?" test and only a genuine change allocates a keeper.
  The spec asserts the allocation stays flat, so this cannot quietly regress.
]]

local Reactive = require 'scripts.core.reactive'

local InputStream = {}

-- One stream per player. Pushed once per RECORDED (deduped) input change.
local p1_producer = Reactive.Stream.new(100)
local p2_producer = Reactive.Stream.new(100)

local frame_number = 0

-- The last entry recorded per player -- what a new read is compared against.
--
-- THIS USED TO BE AN 80-ENTRY RING (`globals.ui.input_history`), because the
-- deleted display scrolled through it. Nothing reads history now; the dedup
-- only ever looked at the newest entry, so keeping eighty of them was keeping
-- seventy-nine for a renderer that no longer exists.
local last = { [1] = nil, [2] = nil }

-- Scratch entry reused for the once-per-frame "did the input actually change?"
-- test. See the allocation note in the header.
local scratch = { buttons = {} }

local function fill(out, prefix, input)
  local up    = input[prefix .. " Up"]
  local down  = input[prefix .. " Down"]
  local left  = input[prefix .. " Left"]
  local right = input[prefix .. " Right"]
  local direction = 5
  if down then
    if left then direction = 1
    elseif right then direction = 3
    else direction = 2 end
  elseif up then
    if left then direction = 7
    elseif right then direction = 9
    else direction = 8 end
  else
    if left then direction = 4
    elseif right then direction = 6
    else direction = 5 end
  end

  out.frame = frame_number
  out.direction = direction
  local b = out.buttons
  b[1] = input[prefix .. " Weak Punch"]
  b[2] = input[prefix .. " Medium Punch"]
  b[3] = input[prefix .. " Strong Punch"]
  b[4] = input[prefix .. " Weak Kick"]
  b[5] = input[prefix .. " Medium Kick"]
  b[6] = input[prefix .. " Strong Kick"]
  out.gc_event = globals.ui.gc_event
  return out
end

-- The scratch is overwritten next frame, so anything that outlives this frame
-- -- whatever a subscriber does with the push, and `last` itself -- must get
-- its own table.
local function copy(e)
  local b = e.buttons
  return {
    frame = e.frame,
    direction = e.direction,
    buttons = { b[1], b[2], b[3], b[4], b[5], b[6] },
    gc_event = e.gc_event,
  }
end

local function same(a, b)
  if a.direction ~= b.direction then return false end
  for i = 1, 6 do
    if a.buttons[i] ~= b.buttons[i] then return false end
  end
  -- The guard-cancel marker is part of the identity only while the GC trainer
  -- is on: with it off, a GC transition is not something anyone is looking at
  -- and it should not force an otherwise-identical entry to be recorded.
  if globals.config.options and globals.config.options.show_gc_trainer == true then
    if a.gc_event ~= b.gc_event then return false end
  end
  return true
end

local function push(player, prefix, producer, input)
  local entry = fill(scratch, prefix, input)
  local prev = last[player]
  if prev == nil or (prev.frame ~= frame_number and not same(entry, prev)) then
    local keep = copy(entry)
    last[player] = keep
    producer(keep)
  end
end

--[[
  reset()

  Forget what was last recorded, so the next read records unconditionally.

  Called on savestate load: a load jumps the frame counter and restores an
  input state that has nothing to do with the one before it, so comparing
  against the pre-load entry would suppress the first genuine input after a
  load -- which reads as the log missing exactly the input you just made.
]]
function InputStream.reset()
  last[1], last[2] = nil, nil
end

-- Call once per displayed frame, from hooks/register-before.lua, with the
-- input table the frame is about to commit.
function InputStream.registerBefore(input)
  frame_number = emu.framecount()
  -- Not while the training menu is open: the menu takes the pad, so those are
  -- menu presses rather than game inputs, and logging them would put the
  -- navigation you used to reach a setting into the input log.
  if globals.ui.show_menu == true then return end
  push(1, "P1", p1_producer, input)
  push(2, "P2", p2_producer, input)
end

function InputStream.get_history_p1() return p1_producer end
function InputStream.get_history_p2() return p2_producer end

return InputStream
