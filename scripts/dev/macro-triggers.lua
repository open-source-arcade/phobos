--[[
  Macro triggers: "record until state X", "play when state Y".

  Build step 6. This is policy over mechanism -- macro.record_frames(),
  macro.play(), macro.stop() and the per-TICK stream all already exist. What
  was missing is the thing that watches the game and decides WHEN, which is
  small enough that putting it in C++ would only make it harder to change.

  FOUR THINGS THIS GETS RIGHT ON PURPOSE, each because the obvious version is
  wrong in a way that produces confident, meaningless output:

  1. EDGE-TRIGGERED, NOT LEVEL. "Play when the opponent is knocked down" must
     fire on the tick the state BECOMES true. A level test re-arms every tick
     the state persists, so a 28-tick knockdown starts playback 28 times and
     the take you get is the last one.

  2. THE BOUND IS REQUIRED. A predicate that never becomes true would
     otherwise wait forever and the run would time out with no output and no
     reason -- "settle and hope" wearing a different hat. `max` is mandatory
     and hitting it is a REPORTED OUTCOME (reason = "bound"), not a silent
     nothing. A trigger that did not fire is data.

  3. DEFERRED vs IMMEDIATE IS NOT UNIFORM, and it changes what you capture.
     macro.record()/record_frames()/play() take effect on the NEXT frame
     boundary; macro.stop() flips a flag and is immediate (LUA_API.md). So a
     "record until X" take starts about a frame late and stops promptly. Do
     not read the first row as the tick the arming call was made on.

  4. PREDICATES RUN INSIDE AN EXEC HOOK. The tick stream is a
     memory.registerexec callback, which runs from inside the M68K core. A
     predicate must not advance frames or start a rollout from there -- it can
     read memory and return, nothing more. Attempting a rollout is refused
     with a named error rather than left to deadlock.

    local T = require 'scripts.dev.macro-triggers'
    T.install()
    T.record_until{ when = function() return rb(P2 + 0x140) == 10 end,
                    max = 300, on_end = function(res) ... end }
]]
local frameskip = require 'scripts.core.frameskip-service'

local Triggers = {}

local armed = {}          -- [id] = trigger
local next_id = 1
local installed = false
local ticks = 0

-- Subscribe once. Idempotent so a harness can call it next to any other
-- registerStart without worrying about ordering.
function Triggers.install()
  if installed then return end
  installed = true
  if frameskip.registerStart then frameskip.registerStart() end
  frameskip.get_current_frame_frameskip_data():subscribe(function()
    ticks = ticks + 1
    Triggers.step()
  end)
end

local function finish(t, reason)
  armed[t.id] = nil
  local res = {
    name = t.name, reason = reason, ticks = t.elapsed,
    rows = (type(macro) == "table" and macro.row_count) and macro.row_count() or -1,
  }
  if t.on_end then t.on_end(res) end
  return res
end

-- One tick of evaluation. Exposed so a probe can drive it deterministically
-- rather than depending on the stream having fired.
function Triggers.step()
  for id, t in pairs(armed) do
    t.elapsed = t.elapsed + 1

    -- Bound first: a predicate that errors or never fires must still end.
    if t.elapsed >= t.max then
      if t.kind == "record" then macro.stop() end
      finish(t, "bound")
    else
      local now = t.when() and true or false
      -- Rising edge only. `t.prev` starts as the value at arm time, so a
      -- condition ALREADY true when armed does not fire immediately -- that
      -- would capture the tail of whatever was already happening rather than
      -- the next occurrence, which is almost never what was meant.
      if now and not t.prev then
        if t.kind == "record" then
          macro.stop()
          finish(t, "condition")
        elseif t.kind == "play" then
          macro.play(t.loop and true or false)
          finish(t, "condition")
        end
      end
      t.prev = now
    end
  end
end

local function arm(kind, opts)
  assert(type(opts.when) == "function", "trigger needs a `when` predicate")
  assert(type(opts.max) == "number" and opts.max > 0,
         "trigger needs a `max` tick bound -- a predicate that never fires "
         .. "must end the run with a reason, not hang it")
  Triggers.install()
  local t = {
    id = next_id, kind = kind, name = opts.name or kind,
    when = opts.when, max = opts.max, on_end = opts.on_end,
    loop = opts.loop, elapsed = 0,
    -- Sample the predicate NOW so an already-true condition is not an edge.
    prev = opts.when() and true or false,
  }
  armed[next_id] = t
  next_id = next_id + 1
  return t.id
end

-- Start recording immediately, stop when `when` first becomes true (or at
-- `max` ticks). `on_end(res)` gets {name, reason, ticks, rows}; reason is
-- "condition" or "bound" and the difference is the whole point.
function Triggers.record_until(opts)
  local id = arm("record", opts)
  -- Bounded arm, so the engine ends the take even if this module is somehow
  -- never stepped again. macro.record_frames counts ROWS, not frames -- see
  -- LUA_API; it is n rows even under run-ahead.
  macro.record_frames(opts.max)
  return id
end

-- Play the open timeline the first tick `when` becomes true.
function Triggers.play_when(opts)
  return arm("play", opts)
end

function Triggers.cancel(id) armed[id] = nil end

function Triggers.pending()
  local n = 0
  for _ in pairs(armed) do n = n + 1 end
  return n
end

function Triggers.ticks() return ticks end

return Triggers
