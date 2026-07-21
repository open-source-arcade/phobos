--[[
  Shared by rawStateService.lua and state-events.lua -- extracted rather
  than duplicated when state-events.lua needed the same delta-subject
  primitive on a different cadence (frame-based, not frameskip-tick-based).
]]

local RxDelta = {}

-- Given a buffered stream of tables (ReplaySubject),
-- and a key for those tables, return a stream of delta events for given key
-- Returns a BehaviorSubject, last event can be read with :getValue()
-- Inherits the k:v pairs for "cycle", "frame", "tick", if they exist.
-- @arg {Rx.ReplaySubject} table_producer - a buffered channel of tables
-- @arg {string} key - a key for the ReplaySubject table stream
-- @returns {Rx.BehaviorSubject} - has delta info for given key
-- @returns {Rx.Subscription} - cancelfunc
function RxDelta.pluckDeltaSubject(table_producer, key)
	if tostring(table_producer) ~= 'ReplaySubject' then
		error('Expected Rx.ReplaySubject')
	end
	if not key or type(key) ~= 'string' then
		error('Expected string key')
	end

	local function get_delta()
		local buffer_size = #table_producer.buffer
        local initial = {}
		if buffer_size < 1 then
			return initial
		end
		local current = table_producer.buffer[buffer_size][1]
        initial["cycle"]   = current["cycle"]
        initial["frame"]   = current["frame"]
        initial["tick"]    = current["tick"]
        initial["current"] = current[key]
		if buffer_size < 2 then
			return initial
		end
        local previous = table_producer.buffer[buffer_size - 1][1]
		initial["previous"] = previous[key]
		return initial
	end

	local initial_value = get_delta()
	local delta_subject = Rx.BehaviorSubject.create(initial_value)

	-- don't see a way to make the behaviorsubject subscribe to something
	-- directly; so make an observer that sends on behaviorsubject
	-- (following rx.Observable:takeLast, which hates ReplaySubjects)
	-- this subscription ignores sent values and just uses enclosed buffer
	local subscription = table_producer:subscribe(function()
		delta_subject(get_delta())
	end)

	return delta_subject, subscription
end

return RxDelta
