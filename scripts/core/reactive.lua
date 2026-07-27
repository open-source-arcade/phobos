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

  Stream is a fixed-size O(1) ring (wrapping head index -- no per-push
  table.remove shift or unbounded growth). delta() reuses one output table
  per key, so there's no per-frame allocation in the hot path.
]]

local Reactive = {}

-- Where caught subscriber errors go. Overridable (e.g. wire to the game's
-- logger / the ImGui console). Default keeps the process alive and visible.
--
-- DEDUPED: a subscriber that throws every frame used to print a fresh
-- line (and allocate a fresh error string) 60 times a second -- console
-- spam that also reads as a Lua-heap leak on the profiler. Identical
-- errors now print once, then only at growing intervals with a count.
Reactive.error_counts = {}
Reactive.on_error = function(err)
  local text = tostring(err)
  local head = text:match("^[^\n]*")
  local n = (Reactive.error_counts[head] or 0) + 1
  Reactive.error_counts[head] = n
  if n == 1 then
    print("reactive: subscriber error: " .. text)
    if not Reactive.capture_tracebacks then
      print("reactive: (set Reactive.capture_tracebacks=true for a stack trace)")
    end
  elseif n == 10 or n % 600 == 0 then
    print(("reactive: subscriber error x%d: %s"):format(n, head))
  end
end

-- Off by default: the traceback path wraps each call in a closure, which
-- allocates in the hot path. Flip it on when hunting a specific error;
-- leave it off in normal play.
Reactive.capture_tracebacks = false

local function call_guarded(fn, value)
  if Reactive.capture_tracebacks then
    return xpcall(function() return fn(value) end, debug.traceback)
  end
  return pcall(fn, value)
end

local function emit(subs, value)
  -- high->low so a subscriber that removes itself mid-emit is safe.
  for i = #subs, 1, -1 do
    local ok, err = call_guarded(subs[i], value)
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
  local ok, err = call_guarded(fn, self._value) -- fire immediately with current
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

-- ── Stream ── fixed-size O(1) ring channel (ReplaySubject) ──────────────
-- Up to _cap most-recent values with a wrapping head index, so push is O(1)
-- (no table.remove(,1) shift). Only the last two entries are ever read (by
-- delta), via :at(back): back=0 latest, 1 previous, ...
local Stream = {}
Stream.__index = Stream
Reactive.Stream = Stream

function Stream.new(capacity)
  return setmetatable({
    _cap = capacity or 100,
    _buf = {}, -- ring storage (1.._cap)
    _head = 0, -- index of the most-recent value; wraps
    _count = 0, -- entries stored so far (<= _cap)
    _subs = {},
  }, Stream)
end

function Stream:push(value)
  self._head = (self._head % self._cap) + 1
  self._buf[self._head] = value
  if self._count < self._cap then self._count = self._count + 1 end
  emit(self._subs, value)
end
Stream.__call = function(self, value) self:push(value) end

-- back=0 -> most recent, 1 -> previous, ...; nil once past what's stored.
function Stream:at(back)
  if back >= self._count then return nil end
  return self._buf[(self._head - 1 - back) % self._cap + 1]
end

-- Note: unlike RxLua's ReplaySubject, subscribe() does NOT replay history --
-- delta() seeds from :at() at creation and recomputes on each push, which is
-- all any consumer relied on.
function Stream:subscribe(fn)
  self._subs[#self._subs + 1] = fn
  local subs = self._subs
  return function() detach(subs, fn) end
end

-- ── delta ── current/previous of a Stream's values, by key ──────────────
local function is_stream(x)
  return type(x) == "table" and getmetatable(x) == Stream
end

-- Returns a Signal carrying {current, previous, cycle, frame, tick} for
-- `key`, plus an unsubscribe function. Mirrors pluckDeltaSubject.
--
-- The output table is REUSED across pushes (mutated in place) -- no per-frame
-- allocation. Safe because every consumer reads the delta synchronously in
-- its own subscribe callback and never stashes it across frames. (Note the
-- explicit if/else for previous: values are often `false`, so `a and b or c`
-- would wrongly collapse a real `false` to nil.)
function Reactive.delta(stream, key)
  if not is_stream(stream) then error("Reactive.delta: expected a Stream") end
  if type(key) ~= "string" then error("Reactive.delta: expected string key") end

  local out = {}
  local function recompute()
    local current = stream:at(0)
    if current == nil then
      out.current, out.previous = nil, nil
      out.cycle, out.frame, out.tick = nil, nil, nil
      return out
    end
    out.cycle, out.frame, out.tick = current.cycle, current.frame, current.tick
    out.current = current[key]
    local previous = stream:at(1)
    if previous ~= nil then out.previous = previous[key] else out.previous = nil end
    return out
  end

  local sig = Signal.new(recompute())
  local unsub = stream:subscribe(function() sig:set(recompute()) end)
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
