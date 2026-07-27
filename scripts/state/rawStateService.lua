-- Provides:
-- * input logging in console
-- * handles updates for globals.modules.dummy_state_service
-- * exposes p1_state/p2_state, tables of state delta observables
--     * p1_state["dash"] is an observable you can follow
--     * or use p1_state["dash"]:getValue() for immediate result
--       * returned object has keys "current", "previous",
--         "cycle", "frame", "tick"
--     * this can be refactored but it works
local Reactive = require 'scripts.core.reactive'
local S = require 'scripts.i18n.strings'

local exposed_deltas = {}
local exposed_deltas_p2 = {}

-- ticker:getValue() is like emu.framecount() for logical frames (ticks)
local ticker = Reactive.Signal.new(0)
-- framer updates at same time as ticker
-- but on skipped ticks, framer will send a duplicate frame value
-- ex: 1,2,3,3,4 ...
local framer = Reactive.Signal.new(0)
-- cycler updates at the same time as ticker
-- it gives turbo cycle: 0,1,2 are drawn ticks, 3 is skipped tick
local cycler = Reactive.Signal.new(nil)

local pluckDeltaSubject = Reactive.delta


-- given a tick, what frame did it occur on?
-- target_tick: the tick you wanna know the frame of
-- known_tick, known_frame, known_cycle: tick/frame/cycle from same tick
--   these can be obtained from ticker, framer, cycler
-- output the frame associated to target_tick
local function get_frame_from_tick(target_tick, known_tick, known_frame,
    known_cycle)
    local tick_delta = known_tick - target_tick
    -- WLOG known_tick >= target_tick.
    if tick_delta < 0 then
        local base_tick = known_tick + 4 * (math.ceil(tick_delta / 4))
        local base_frame = known_frame + 3 * (math.ceil(tick_delta / 4))
        return get_frame_from_tick(target_tick,
            base_tick, base_frame, known_cycle)
    end
    -- first get frame of greatest tick <= target tick
    -- (with cycle same as starting cycle)
    -- want smallest multiple of 4 greater than tick delta
    local base_tick = known_tick - 4 * (math.ceil(tick_delta / 4))
    local base_cycle = known_cycle
    local base_frame = known_frame - 3 * (math.ceil(tick_delta / 4))
    while base_tick < target_tick do
        base_tick = base_tick + 1
        base_cycle = math.fmod(base_cycle + 1,4)
        -- don't increment frame when going from cycle 1 to 2
        base_frame = base_frame + ((base_cycle ~= 2) and 1 or 0)
    end
    return base_frame
end

local function print_player_deltas(player_label, deltas)
    for k,v in pairs(deltas) do
	    local state = v:getValue()
        local cycle, frame, tick = state.cycle, state.frame, state.tick
	    if state.previous ~= state.current then
		local state_description = S.raw_state_service.STATE_END
		if state.current then
			state_description = S.raw_state_service.STATE_BEGIN
		end

        local timestamp = string.format(S.raw_state_service.TIMESTAMP_FORMAT,
            cycle, frame, tick)
		print(timestamp, player_label, k, state_description)
	    end
    end
end

local function print_deltas()
    print_player_deltas("p1", exposed_deltas)
    print_player_deltas("p2", exposed_deltas_p2)
end

-- input logging util:
-- accept list of 6 bools representing presses
-- [LP, MP, HP, LK, MK, HK], provided by inputHistory.lua
-- return string of pressed buttons
local button_names = S.raw_state_service.BUTTON_NAMES
local function format_btns(buttons)
  local pressed_names = ""
  for i = 1,6 do
    local nextString = "   "
    if buttons[i]==true then
      nextString = button_names[i]
    end
    pressed_names = pressed_names .. nextString
  end
  return pressed_names
end

local rawStateServiceModule = {
  ["registerStart"] = function()
	  -- log inputs to console
    globals.modules.history_service_p1:subscribe(function(input_data)
	local cycle, frame, tick = cycler:getValue(), framer:getValue(), ticker:getValue()
	-- cycler starts nil until the first counted tick (see its declaration
	-- above); input pushes arrive before that (e.g. on the character
	-- select screen), and a nil cycle made string.format throw on every
	-- push. An input log with no timing anchor is meaningless -- skip it.
	if cycle == nil then return end
	local dir = input_data.direction
	local btns = format_btns(input_data.buttons)
	print(string.format(S.raw_state_service.INPUT_LOG_FORMAT,
		cycle, frame, tick, dir, btns))
      end)

    exposed_deltas["dash"] = pluckDeltaSubject(
    	globals.modules.dummy_state_service, 'p1_is_dashing')
    exposed_deltas["attack"] = pluckDeltaSubject(
    	globals.modules.dummy_state_service, 'p1_is_attacking')
    exposed_deltas["crouch"] = pluckDeltaSubject(
    	globals.modules.dummy_state_service, 'p1_is_crouching')
    exposed_deltas["air"] = pluckDeltaSubject(
    	globals.modules.dummy_state_service, 'p1_in_air')

    -- p2 mirrors p1 above -- same tick-precise delta tracking, just not
    -- consumed by anything yet. Kept separate from the frame-cadence diffing
    -- in state-events.lua / scripts/trackers/* (which powers the
    -- dash/jump-in/pursuit/pushblock trainers) rather than migrating that
    -- onto this system, since the two have different precision guarantees
    -- and unifying them wasn't asked for.
    exposed_deltas_p2["dash"] = pluckDeltaSubject(
    	globals.modules.dummy_state_service, 'p2_is_dashing')
    exposed_deltas_p2["attack"] = pluckDeltaSubject(
    	globals.modules.dummy_state_service, 'p2_is_attacking')
    exposed_deltas_p2["crouch"] = pluckDeltaSubject(
    	globals.modules.dummy_state_service, 'p2_is_crouching')
    exposed_deltas_p2["air"] = pluckDeltaSubject(
    	globals.modules.dummy_state_service, 'p2_in_air')

    -- ticker updates whenever we read the tick mid-frame
    -- dummy_state_service also updates at this time
    globals.modules.frameskipService.get_current_frame_frameskip_data():
    	subscribe(function(foo)
            print_deltas() -- view info about last frame
            -- before we overwrite last frame's timers

            local tick = ticker:getValue()+1
            local cycle = math.fmod(foo.calculated_frameskip_index, 4)
            local frame = framer:getValue()
            if cycle ~= 2 then
                frame = frame+1
            end
            -- ^ The cycle numbers correspond to the frameskip flags
            --   exposed by the frameskip service in the following way:
            -- 0 false false
            -- 1 true false
            -- 2 false true
            -- 3 false false

            globals.modules.dummy_state_service_updater(cycle, frame, tick)

            -- Clocks must update last
            -- Clock consumers will assume that state data is fresh
            cycler(cycle)
            framer(frame)
            ticker(tick)
        end)
  end,
  ["p1_state"] = exposed_deltas,
  ["p2_state"] = exposed_deltas_p2,
  -- counts logical frames (ticks)
  ["ticker"] = ticker,
  -- counts animation frames, updates on same ticks as emu.framecount
  -- will repeat last value on the skipped tick
  ["framer"] = framer,
  -- counts mod 4 turbo cycle (intended for use on turbo 3)
  ["cycler"] = cycler,
  -- compute past frame a tick landed on, given a reference triple:
  -- tick+frame+cycle from the same tick
  ["get_frame_from_tick"] = get_frame_from_tick,
}
return rawStateServiceModule
