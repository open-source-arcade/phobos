-- module provides bussy logic
-- listen to queues from rawStateService
-- populate tables, do processing, whatever
-- prepare stuff for gui components
local RingBuffer = require './scripts/ringbuffer'
local Reactive = require './scripts/reactive'
local BUFFER_LEN = 5

-- Reactive flags, kept current by subscribing directly to
-- globals.modules.truth.p1_state.dash/.attack (rawStateService.lua's
-- existing delta subjects) instead of re-deriving the same
-- current/previous comparison via :getValue() every tick. Both
-- subscriptions do plain idempotent boolean assignment, so
-- combineLatest firing twice per tick (once per source -- dash and
-- attack update from the same underlying dummy_state_producer push,
-- but as separate delta subjects) is harmless: by the time the
-- ticker-driven scribe below reads these flags, both have already
-- settled to the current tick's value (ticker fires last in
-- rawStateService.lua's own update sequence, strictly after dash/attack
-- have both updated).
local dash_started_now = false
local dash_attack_started_now = false

local p1_events = {
    dash = {},
    dash_attack = {},
--    jump = {},
--    jump_attack = {},
}

-- state checking functions associated to keys of p1_events
local p1_event_checkers = {
    dash = function() return dash_started_now end,
    dash_attack = function() return dash_attack_started_now end,
}

-- information to send to gui
-- (not atomic game state information)
local derived_events = {
    dash_attack_lengths = {},
}

-- after all the event information is written to p1_events,
-- run all these.
local p1_event_postprocessors = {}


-- if dash attack occurred, write its length
local function write_dash_attack_length()
    if dash_attack_started_now then
        local dash = p1_events["dash"][#p1_events["dash"]]
        local atk = p1_events["dash_attack"][#p1_events["dash_attack"]]
        -- inputs are 2 ticks earlier than the state change
        -- (with this timing setup)
        local dash_input_tick = dash.tick - 2
        local atk_input_tick = atk.tick - 2
        local dash_input_frame = globals.modules.truth.get_frame_from_tick(
            dash_input_tick, atk.tick, atk.frame, atk.cycle)
        local atk_input_frame = globals.modules.truth.get_frame_from_tick(
            atk_input_tick, atk.tick, atk.frame, atk.cycle)
        local record = {}
        record["frame_diff"] = atk_input_frame - dash_input_frame
        record["tick_diff"] = atk_input_tick - dash_input_tick
        RingBuffer.push(derived_events.dash_attack_lengths, BUFFER_LEN, record)
        --print("DA DEBUG:", record, atk_input_frame, dash_input_frame,
        --    atk_input_tick, dash_input_tick)
    end
end
table.insert(p1_event_postprocessors, write_dash_attack_length)


-- get_event_scribe returns a func to be passed to queue:subscribe
-- pass a bool function of state, table, and max table size
-- the bool function will be tested every tick
-- if true, the timing info (tick/frame/cycle) is appended to the table
--
-- state_test: function that returns a bool based on state
--   ex: p1_event_checkers.dash, p1_event_checkers.dash_attack
-- ledger: a table to update
-- max_ledger_size: max table length before earliest entry is deleted
local function get_event_scribe(state_test, ledger, max_ledger_size)
    local function subscribe_func(tick)
        if state_test() then
            local timings = {}
            timings["tick"] = tick
            timings["frame"] = globals.modules.truth.framer:getValue()
            timings["cycle"] = globals.modules.truth.cycler:getValue()
            RingBuffer.push(ledger, max_ledger_size, timings)
        end
    end
    return subscribe_func
end

local playerStateServiceModule = {
    -- initialize after globals.modules.truth and globals.modules.dummy_state_service
    ["registerStart"] = function()
        globals.modules.truth.p1_state.dash:subscribe(function(delta)
            dash_started_now = delta.current == true and delta.previous == false
        end)

        Reactive.combineLatest(
            globals.modules.truth.p1_state.dash,
            globals.modules.truth.p1_state.attack,
            function(dash_delta, attack_delta)
                return dash_delta.current == true and attack_delta.current == true and attack_delta.previous == false
            end
        ):subscribe(function(is_dash_attack_start)
            dash_attack_started_now = is_dash_attack_start
        end)

        -- scribes will handle recording state data in a global table
        local scribes = {}
        for event,ledger in pairs(p1_events) do
            table.insert(scribes, get_event_scribe(
                p1_event_checkers[event], ledger, BUFFER_LEN))
        end

        globals.modules.truth.ticker:subscribe(function(tick)
            -- record all event data
            for _, scribe in ipairs(scribes) do
                scribe(tick)
            end
            for _, postprocessor in ipairs(p1_event_postprocessors) do
                postprocessor()
            end
        end)
    end,
    ["p1_events"] = p1_events,
    ["p1_derived_events"] = derived_events,
}
return playerStateServiceModule
