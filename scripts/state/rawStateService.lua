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
-- framer counts DRAWN frames. It repeats its last value on the tick AFTER a
-- skipped one -- ex: 1,2,3,3,4 -- which is `emu.framecount`'s own cadence,
-- because a skipped tick and its successor share one emulated video frame.
--
-- IT IS DRIVEN BY THE GAME'S OWN DRAWN-FRAME COUNTER (0xFF80B4), not by a rule
-- of ours. See the subscription below for why that matters.
local framer = Reactive.Signal.new(0)
-- cycler is `LOGICAL_FRAME_COUNTER % 4`: a POSITION in the 32-tick frameskip
-- cycle, nothing more.
--
-- IT DOES NOT SAY WHICH TICK IS SKIPPED, and it used to claim it did -- the
-- comment here read "0,1,2 are drawn ticks, 3 is skipped", which is wrong at
-- every one of the 16 speeds: the ROM's pattern for speed 8 (0x22222222) skips
-- residue **1**, and residue 3 is drawn always. Ask
-- `scripts/state/frameskip.lua` (decoded from ROM, ROM-audited, specced) if you
-- want to know whether a tick is drawn; ask this only where you are in the
-- cycle. Only meaningful at all when the period happens to be 4.
local cycler = Reactive.Signal.new(nil)

-- Last seen 0xFF80B4. nil until the first emission, which is why the advance
-- test below treats nil as "advance": the first tick we see is a frame.
local last_afc = nil

local pluckDeltaSubject = Reactive.delta


-- given a tick, what frame did it occur on?
-- target_tick: the tick you wanna know the frame of
-- known_tick, known_frame, known_cycle: tick/frame/cycle from same tick
--   these can be obtained from ticker, framer, cycler
-- output the frame associated to target_tick
--
-- [OPEN] EXACT ONLY AT game_speed 8, AND IT CANNOT BE FIXED IN PLACE.
--
-- It hardcodes 4 ticks : 3 frames and "hold when entering cycle 2", which is
-- speed 8's pattern (0x22222222 -- one skip per 4) and no other's. At speed 0
-- nothing is skipped and this still drops a frame every cycle; at 14/15 half
-- the ticks are skipped and this models a quarter.
--
-- THE SIGNATURE IS WHY IT CANNOT SIMPLY CONSULT scripts/state/frameskip.lua:
-- that needs `counter % 32` and a game_speed, and `known_cycle` is `counter %
-- 4` -- lossy, and the speed is not passed at all. Making this correct means
-- changing what the event records store (a logical-frame counter instead of a
-- mod-4 cycle), which is a wider change than the clock fix this comment
-- accompanies.
--
-- Its one caller (playerStateService's dash-attack-cancel HUD) takes a
-- DIFFERENCE between two ticks a few apart from one reference, so the error
-- partly cancels and the surface is a training readout rather than a published
-- figure. That is why this is documented rather than urgent -- but it is wrong,
-- and it should not be reused anywhere new until the signature changes.
local function get_frame_from_tick(target_tick, known_tick, known_frame,
    known_cycle)
    local tick_delta = known_tick - target_tick
    -- WLOG known_tick >= target_tick.
    if tick_delta < 0 then
        -- The target is AHEAD of the reference, so step the reference FORWARD
        -- in whole 4-tick cycles (which preserves `known_cycle`) until it is at
        -- or past the target; the normal path below then walks back to it.
        --
        -- THIS BRANCH USED TO RECURSE FOREVER. It read
        -- `known_tick + 4 * math.ceil(tick_delta / 4)` with tick_delta already
        -- NEGATIVE, so it moved the reference further from a future target and
        -- recursed with a larger-magnitude negative delta. Unreachable today --
        -- playerStateService only ever asks about past ticks -- but it is a
        -- hang, not a wrong answer, so it is worth not leaving armed.
        local steps = math.ceil(-tick_delta / 4)
        return get_frame_from_tick(target_tick,
            known_tick + 4 * steps, known_frame + 3 * steps, known_cycle)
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
-- [LP, MP, HP, LK, MK, HK], provided by scripts/state/input-stream.lua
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

            -- ADVANCE ON THE GAME'S OWN DRAWN-FRAME COUNTER, not on a rule.
            --
            -- This used to be `if cycle ~= 2 then frame = frame+1 end`. That is
            -- right for ONE speed and wrong for the other fifteen, because it
            -- hardcodes a period-4 cycle with exactly one skip in it:
            --
            --   * speed 0 skips NOTHING (PATTERNS[0] = 0x00000000) and the rule
            --     still dropped every 4th frame -- 25% of them, inventing a
            --     frameskip that does not exist;
            --   * speeds 14/15 skip 16 of 32 and the rule modelled 8;
            --   * skipping is gated on "in active battle" (0xFF812D), so on the
            --     character-select screen -- where this stream still runs --
            --     nothing is ever skipped and it dropped frames anyway.
            --
            -- The tabulated flags below were CORRECT and simply unused; the
            -- residue was standing in for `last_frame_was_skipped`:
            --   cycle | next_frame_will_be_skipped | last_frame_was_skipped
            --     0   | false                      | false
            --     1   | TRUE  (i.e. THIS tick is)  | false
            --     2   | false                      | TRUE
            --     3   | false                      | false
            --
            -- Rather than swap in that flag, take the counter it derives from.
            -- `animation_frame_counter` IS 0xFF80B4, the byte the game itself
            -- increments only on a drawn frame, and it was already in this
            -- emission and never read. Watching it change cannot drift from the
            -- game, needs no pattern decode, is correct at all 16 speeds and
            -- outside battle, and is wrap-safe -- an inequality test does not
            -- care that the byte rolls over at 255.
            local afc = foo.animation_frame_counter
            if last_afc == nil or afc ~= last_afc then
                frame = frame+1
            end
            last_afc = afc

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
  -- counts DRAWN frames, on the same cadence as emu.framecount. Repeats its
  -- last value on the tick AFTER a skipped one -- not on the skipped tick
  -- itself, which is what this comment used to say. Driven by 0xFF80B4.
  ["framer"] = framer,
  -- POSITION in the frameskip cycle (LOGICAL_FRAME_COUNTER % 4). Says nothing
  -- about which tick is drawn -- use scripts/state/frameskip.lua for that.
  -- Only meaningful when the period is actually 4.
  ["cycler"] = cycler,
  -- compute past frame a tick landed on, given a reference triple:
  -- tick+frame+cycle from the same tick
  ["get_frame_from_tick"] = get_frame_from_tick,
}
return rawStateServiceModule
