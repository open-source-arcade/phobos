--[[
  Lean reactive core -- a small replacement for the slice of RxLua
  (scripts/rx-lua/rx.lua) that phobos actually uses:

    Signal          <- BehaviorSubject   (current value + fire-on-subscribe)
    Stream          <- ReplaySubject(N)   (ring-buffered pushable channel)
    delta(s, key)   <- rx-delta.pluckDeltaSubject (current/previous per key)
    combineLatest   <- combineLatest      (N-ary)
    map / filter    <- map / filter

  Two things baked in that the RxLua usage lacked:
    * subscriber error isolation -- a throwing subscriber is caught (routed
      to Reactive.on_error) so it can't abort the frame hook or starve the
      sibling subscribers on the same signal.
    * real teardown -- subscribe() returns an unsubscribe function, and every
      DERIVED signal (combineLatest/map/filter) owns its upstream
      subscriptions so :dispose() actually releases them. Before that,
      combineLatest discarded both teardowns and could never be disposed --
      fine for the three process-lifetime signals that existed then, a leak
      the moment an ImGui panel creates one per open and closes it.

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

local function is_signal(x)
  return type(x) == "table" and getmetatable(x) == Signal
end
Reactive.is_signal = is_signal

-- Default equality for the distinct gate. `==` plus one deliberate
-- divergence from Rx's distinctUntilChanged: NaN counts as equal to itself.
--
-- Rx compares with ===, under which NaN ~= NaN, so a signal parked on NaN
-- re-fires every single tick -- which is precisely the redundant-work
-- problem the gate exists to stop, arriving through the one value that
-- silently defeats it. VSAV division-derived figures (a ratio with a zero
-- denominator) reach NaN without anything looking wrong. Treating NaN as
-- unchanged is the behaviour the gate was asked for; the divergence is
-- named here rather than discovered later from a profiler trace.
local function same_value(a, b)
  return a == b or (a ~= a and b ~= b) -- a ~= a is true only for NaN
end
Reactive.same_value = same_value

-- `opts` is optional: {distinct = true} enables the gate with same_value,
-- {equals = fn} enables it with a custom comparator. Absent -> no gate.
--
-- THE GATE IS OFF BY DEFAULT, and that is a measured decision, not caution.
-- Reactive.delta REUSES one output table across pushes (see its comment) --
-- every delta Signal therefore carries the same table identity forever, so
-- an `==` gate on set() suppresses not the redundant emissions but ALL of
-- them. Measured on a 3-push stream: 4 emissions, one identity, 3 of 3
-- post-seed emissions suppressed. Every tracker under scripts/trackers/,
-- both trainers, and playerStateService read those deltas; a distinct-by-
-- default set() would have stopped all of them dead while every spec here
-- still passed. rawStateService's `framer` is a second, independent case:
-- it is documented to repeat a value on a skipped tick (1,2,3,3,4) and that
-- repeat is the signal, not noise.
--
-- So: opt in per signal, where the value is a scalar or a fresh table and
-- the consumer is a panel that would otherwise rebuild per frame.
function Signal.new(value, opts)
  local s = setmetatable({ _value = value, _subs = {} }, Signal)
  if opts then
    if opts.equals then s._eq = opts.equals
    elseif opts.distinct then s._eq = same_value end
  end
  return s
end

-- Enable the gate on an existing Signal. Chainable.
function Signal:distinct(equals)
  self._eq = equals or same_value
  return self
end

function Signal:subscribe(fn)
  self._subs[#self._subs + 1] = fn
  local ok, err = call_guarded(fn, self._value) -- fire immediately with current
  if not ok then Reactive.on_error(err) end
  local subs = self._subs
  return function() detach(subs, fn) end
end

function Signal:set(value)
  -- Gated: keep the OLD value rather than storing the equal-but-distinct
  -- new one. The invariant worth holding is that get() never returns a
  -- value no subscriber was ever told about -- with a custom `equals` that
  -- calls two different tables equal, storing the newcomer would make
  -- get() and the last emission disagree, which is unfalsifiable from
  -- inside a subscriber.
  if self._eq and self._eq(self._value, value) then return end
  self._value = value
  emit(self._subs, value)
end

function Signal:get() return self._value end

-- Teardowns this Signal owns -- upstream subscriptions for a derived
-- signal, and anything a caller hands it via :owns().
function Signal:owns(x)
  local t
  if type(x) == "function" then
    t = x
  elseif is_signal(x) then
    t = function() x:dispose() end
  else
    error("Signal:owns: expected a teardown function or a Signal")
  end
  self._teardowns = self._teardowns or {}
  self._teardowns[#self._teardowns + 1] = t
  return self
end

-- Release upstream subscriptions and drop every subscriber. Idempotent.
--
-- Only what this signal OWNS is torn down -- disposing a map does not
-- dispose its source, because the source usually outlives it. For a chain
-- built inline, hand the intermediate to the tail with :owns() so one
-- dispose collects the lot.
function Signal:dispose()
  local ts = self._teardowns
  if ts then
    for i = #ts, 1, -1 do
      local t = ts[i]
      ts[i] = nil
      local ok, err = pcall(t)
      if not ok then Reactive.on_error(err) end
    end
  end
  -- cleared IN PLACE: the closures subscribe() handed out captured this
  -- exact table, and a replacement would leave them detaching from a
  -- table nobody emits on -- harmless, but it hides a double-free.
  local subs = self._subs
  for i = #subs, 1, -1 do subs[i] = nil end
end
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
  -- Owned as well as returned, so delta is disposable the same way
  -- map/filter/combineLatest are. The second return is unchanged for the
  -- callers that keep it; the ones that don't (state-events.lua stores only
  -- the Signal) can now reach the teardown through sig:dispose() instead of
  -- having no way to release the stream subscription at all.
  sig:owns(unsub)
  return sig, unsub
end

-- ── combineLatest ── fire when ANY input Signal updates ─────────────────
local unpack = unpack or table.unpack -- 5.1 global; table.unpack on 5.2+

-- Accepts both
--     combineLatest(a, b, ..., combiner)   -- varargs, trailing combiner
--     combineLatest({a, b, ...}, combiner) -- array of sources
-- The 2-ary form callers already use is the varargs form with two sources,
-- and is unchanged: same argument order, same default combiner shape.
--
-- Returns (signal, dispose). The second return matches Reactive.delta's
-- existing (sig, unsub) idiom; dispose is also reachable as out:dispose().
local function collect_sources(...)
  local n = select("#", ...)
  local first = select(1, ...)
  if type(first) == "table" and not is_signal(first) then
    return first, (select(2, ...))
  end
  local sources, combiner = {}, nil
  for i = 1, n do
    local v = select(i, ...)
    if i == n and type(v) == "function" then
      combiner = v
    else
      sources[#sources + 1] = v
    end
  end
  return sources, combiner
end

function Reactive.combineLatest(...)
  local sources, combiner = collect_sources(...)
  local count = #sources
  if count == 0 then error("Reactive.combineLatest: no source Signals") end
  for i = 1, count do
    if not is_signal(sources[i]) then
      error(("Reactive.combineLatest: source %d is not a Signal"):format(i))
    end
  end

  -- Default combiner packs the values positionally. `n` is carried
  -- explicitly because a nil source value leaves a hole and `#t` cannot be
  -- trusted across one -- the 2-ary default returned {x, y} and had the
  -- same hazard silently.
  combiner = combiner or function(...)
    local t = { ... }
    t.n = count
    return t
  end

  -- Reused across recomputes -- it is unpacked immediately and never
  -- escapes, so there is no per-emit allocation in the hot path (the same
  -- reasoning delta() uses for its output table).
  local args = {}
  local function latest()
    for i = 1, count do args[i] = sources[i]:get() end
    return unpack(args, 1, count)
  end

  local out = Signal.new(combiner(latest()))
  local seeding = true -- Signal:subscribe fires immediately, and the seed
  local function recompute()   -- above already consumed that same value;
    if seeding then return end -- without this the combiner runs count+1
    out:set(combiner(latest())) -- times just to construct the signal.
  end
  for i = 1, count do out:owns(sources[i]:subscribe(recompute)) end
  seeding = false

  return out, function() out:dispose() end
end

-- ── map / filter ── derived Signals ─────────────────────────────────────
-- Both return (signal, dispose) and own their upstream subscription, so
-- they compose: map(filter(...)) is disposable at each link, and :owns()
-- collapses a chain onto its tail.
--
-- None of the three derived constructors takes a distinct option: the gate
-- is reached the one way, out:distinct(), which is equivalent here because
-- a freshly built derived signal has no subscribers to have missed a seed
-- emission. combineLatest could not take one positionally anyway (its
-- trailing arguments are already overloaded), and one way beats two.

-- Reactive.delta is effectively a special-cased map over a Stream; this is
-- the general case over a Signal.
function Reactive.map(source, fn)
  if not is_signal(source) then error("Reactive.map: expected a Signal") end
  if type(fn) ~= "function" then error("Reactive.map: expected a function") end

  local out = Signal.new(fn(source:get()))
  local seeding = true
  out:owns(source:subscribe(function(v)
    if seeding then return end
    out:set(fn(v))
  end))
  seeding = false
  return out, function() out:dispose() end
end

-- A filtered Signal holds the last value that PASSED, and nil until one
-- does -- it never reports a value the predicate rejected. (Explicit
-- if/else, not `pred(v) and v or nil`: these carry booleans constantly and
-- and/or would collapse a real `false` to nil, the trap delta() names.)
function Reactive.filter(source, pred)
  if not is_signal(source) then error("Reactive.filter: expected a Signal") end
  if type(pred) ~= "function" then error("Reactive.filter: expected a function") end

  local seed = source:get()
  local initial = nil
  if pred(seed) then initial = seed end

  local out = Signal.new(initial)
  local seeding = true
  out:owns(source:subscribe(function(v)
    if seeding then return end
    if pred(v) then out:set(v) end
  end))
  seeding = false
  return out, function() out:dispose() end
end

return Reactive
