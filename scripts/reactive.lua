--[[
  Lean reactive core -- a small replacement for the slice of RxLua
  (scripts/rx-lua/rx.lua) that phobos actually uses:

    Signal          <- BehaviorSubject   (current value + fire-on-subscribe)
    Stream          <- ReplaySubject(N)   (ring-buffered pushable channel)
    delta(s, key)   <- rx-delta.pluckDeltaSubject (current/previous per key)
    combineLatest   <- combineLatest

  Two things baked in that the RxLua usage lacked:
    * subscriber error isolation -- a throwing subscriber is caught (routed
      to Reactive.on_error) so it can't abort the frame hook or starve the
      sibling subscribers on the same signal.
    * real teardown -- subscribe() returns an unsubscribe function.

  Observer order matches RxLua's Subject (last-subscribed fires first): both
  iterate high->low, which also makes self-unsubscribe during emit safe.

  Stream's bounded history reuses scripts/ringbuffer.lua.
]]

local RingBuffer = require './scripts/ringbuffer'

local Reactive = {}

-- Where caught subscriber errors go. Overridable (e.g. wire to the game's
-- logger / the ImGui console). Default keeps the process alive and visible.
Reactive.on_error = function(err)
  print("reactive: subscriber error: " .. tostring(err))
end

local function emit(subs, value)
  -- high->low so a subscriber that removes itself mid-emit is safe.
  for i = #subs, 1, -1 do
    local ok, err = pcall(subs[i], value)
    if not ok then Reactive.on_error(err) end
  end
end

local function detach(subs, fn)
  for i = #subs, 1, -1 do
    if subs[i] == fn then table.remove(subs, i) end
  end
end

-- ── Signal ── value-holding observable (BehaviorSubject) ────────────────
local Signal = {}
Signal.__index = Signal
Reactive.Signal = Signal

function Signal.new(value)
  return setmetatable({ _value = value, _subs = {} }, Signal)
end

function Signal:subscribe(fn)
  self._subs[#self._subs + 1] = fn
  local ok, err = pcall(fn, self._value) -- fire immediately with current
  if not ok then Reactive.on_error(err) end
  local subs = self._subs
  return function() detach(subs, fn) end
end

function Signal:set(value)
  self._value = value
  emit(self._subs, value)
end

function Signal:get() return self._value end
Signal.getValue = Signal.get -- RxLua-compatible alias
Signal.__call = function(self, value) self:set(value) end -- callable == onNext

-- ── Stream ── ring-buffered pushable channel (ReplaySubject) ────────────
local Stream = {}
Stream.__index = Stream
Reactive.Stream = Stream

function Stream.new(capacity)
  return setmetatable({
    _cap = capacity or 100,
    buffer = {}, -- plain array, RingBuffer-managed; public for delta()
    _subs = {},
  }, Stream)
end

function Stream:push(value)
  RingBuffer.push(self.buffer, self._cap, value)
  emit(self._subs, value)
end
Stream.__call = function(self, value) self:push(value) end

-- Note: unlike RxLua's ReplaySubject, subscribe() does NOT replay the
-- buffer -- delta() seeds from the buffer at creation and recomputes on
-- each push, which is all any consumer relied on.
function Stream:subscribe(fn)
  self._subs[#self._subs + 1] = fn
  local subs = self._subs
  return function() detach(subs, fn) end
end

-- ── delta ── current/previous of a Stream's values, by key ──────────────
local function is_stream(x)
  return type(x) == "table" and getmetatable(x) == Stream
end

local function compute_delta(stream, key)
  local buf = stream.buffer
  local n = #buf
  local out = {}
  if n < 1 then return out end
  local current = buf[n]
  out.cycle = current.cycle
  out.frame = current.frame
  out.tick = current.tick
  out.current = current[key]
  if n >= 2 then out.previous = buf[n - 1][key] end
  return out
end

-- Returns a Signal carrying {current, previous, cycle, frame, tick} for
-- `key`, plus an unsubscribe function. Mirrors pluckDeltaSubject.
function Reactive.delta(stream, key)
  if not is_stream(stream) then error("Reactive.delta: expected a Stream") end
  if type(key) ~= "string" then error("Reactive.delta: expected string key") end
  local sig = Signal.new(compute_delta(stream, key))
  local unsub = stream:subscribe(function()
    sig:set(compute_delta(stream, key))
  end)
  return sig, unsub
end

-- ── combineLatest ── fire when either input Signal updates ──────────────
function Reactive.combineLatest(a, b, combiner)
  combiner = combiner or function(x, y) return { x, y } end
  local out = Signal.new(combiner(a:get(), b:get()))
  local function recompute() out:set(combiner(a:get(), b:get())) end
  a:subscribe(recompute)
  b:subscribe(recompute)
  return out
end

return Reactive
