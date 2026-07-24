--[[
  Guards scripts/trackers/combo-tracker.lua (peon2-port branch).

  ComboTracker.update() is pure (explicit state/inputs, no globals/memory
  touched), so the combo-accumulation logic itself is tested directly, no
  fixture required. A second block exercises the thin
  registerBefore()/get_state() wrapper against a stubbed `memory` global,
  the same stubbing style hotkey_events_spec.lua uses for `joypad`.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local ComboTracker = require("./scripts/trackers/combo-tracker")

H.test("combo-tracker: is_hurt on a virgin slot establishes a baseline, not yet a counted hit", function()
	-- No prior frame to diff against (cold start / just loaded a savestate
	-- mid-hitstun) -- same "first frame is baseline only" behavior as
	-- healthAndMeter.lua's own last_red/last_white pattern. In real
	-- per-frame polling this is a one-frame edge case: registerBefore()
	-- runs every frame regardless of is_hurt, so last_red/last_white
	-- already hold the real pre-hit value by the time is_hurt actually
	-- flips true.
	local state = ComboTracker.new_state()
	ComboTracker.update(state, 1, 280, 288, true)
	local slot = state[1]
	eq(slot.active, true)
	eq(slot.hits, 0)
end)

H.test("combo-tracker: a real red-life drop the following frame counts as hit 1", function()
	local state = ComboTracker.new_state()
	ComboTracker.update(state, 1, 280, 288, true) -- baseline frame
	ComboTracker.update(state, 1, 250, 288, true) -- red -30
	eq(state[1].hits, 1)
	eq(state[1].damage, 30)
end)

H.test("combo-tracker: no damage this frame does not add a hit", function()
	local state = ComboTracker.new_state()
	ComboTracker.update(state, 1, 280, 288, true) -- baseline frame
	ComboTracker.update(state, 1, 250, 288, true) -- hit 1
	ComboTracker.update(state, 1, 250, 288, true) -- same values, no new damage
	eq(state[1].hits, 1)
end)

H.test("combo-tracker: successive damage within hitstun increments hits and sums damage", function()
	local state = ComboTracker.new_state()
	ComboTracker.update(state, 1, 288, 288, true) -- baseline, no damage yet
	ComboTracker.update(state, 1, 278, 288, true) -- red -10
	ComboTracker.update(state, 1, 278, 268, true) -- white -20
	local slot = state[1]
	eq(slot.hits, 2)
	eq(slot.damage, 30)
end)

H.test("combo-tracker: combo ends (is_hurt false) freezes last_hits/last_damage", function()
	local state = ComboTracker.new_state()
	ComboTracker.update(state, 1, 288, 288, true)
	ComboTracker.update(state, 1, 258, 288, true) -- one hit, 30 damage
	ComboTracker.update(state, 1, 258, 288, false) -- combo ends
	local slot = state[1]
	eq(slot.active, false)
	eq(slot.last_hits, 1)
	eq(slot.last_damage, 30)
	eq(slot.hits, 1) -- hits/damage themselves are left as-is, last_* is the frozen readout
end)

H.test("combo-tracker: a new combo after a gap resets hits/damage to 0 before counting", function()
	local state = ComboTracker.new_state()
	ComboTracker.update(state, 1, 288, 288, true)
	ComboTracker.update(state, 1, 258, 288, true) -- combo #1: 1 hit, 30 dmg
	ComboTracker.update(state, 1, 258, 288, false) -- combo #1 ends
	ComboTracker.update(state, 1, 258, 288, true) -- combo #2 starts, baseline frame (no delta yet)
	ComboTracker.update(state, 1, 208, 288, true) -- combo #2: 1 hit, 50 dmg
	local slot = state[1]
	eq(slot.hits, 1)
	eq(slot.damage, 50)
end)

H.test("combo-tracker: P1 and P2 slots are independent", function()
	local state = ComboTracker.new_state()
	ComboTracker.update(state, 1, 288, 288, true)
	ComboTracker.update(state, 1, 258, 288, true)
	ComboTracker.update(state, 2, 288, 288, false)
	eq(state[1].hits, 1)
	eq(state[2].active, false)
	eq(state[2].hits, 0)
end)

-- registerBefore()/get_state() wrapper, with a stubbed `memory` global.
--
-- IMPORTANT: `memory` is installed freshly INSIDE each test body, not once
-- at file-load time. Every spec file in this suite is `require`d (running
-- all its top-level code, including any `memory = {...}` assignment) before
-- H.run() actually executes any test bodies -- so a load-time assignment
-- here would win the last-write race against every other spec that also
-- stubs `memory` (utilities_character_spec.lua, meter_lock_spec.lua,
-- round_timer_spec.lua) regardless of which one's tests run when. Installing
-- inside the test body instead means this spec only touches the global for
-- the duration of its own test.
local mem
local function install_memory_stub()
	mem = { [1] = { red = 288, white = 288 }, [2] = { red = 288, white = 288 } }
	memory = {
		readword = function(addr)
			-- P1_BASE = 0xFF8400, P2_BASE = 0xFF8800 (memory-map.lua)
			local player = (addr >= 0xFF8800) and 2 or 1
			local offset = addr - (player == 1 and 0xFF8400 or 0xFF8800)
			if offset == 0x052 then return mem[player].red end -- RED_LIFE
			if offset == 0x050 then return mem[player].white end -- WHITE_LIFE
			error("unexpected read offset " .. tostring(offset))
		end,
	}
end

H.test("combo-tracker: registerBefore reads both players via MemoryMap and get_state reflects it", function()
	install_memory_stub()
	ComboTracker.reset()
	mem[1].red = 288
	ComboTracker.registerBefore({ p1_is_blocking_or_hit = true, p2_is_blocking_or_hit = false })
	mem[1].red = 258
	ComboTracker.registerBefore({ p1_is_blocking_or_hit = true, p2_is_blocking_or_hit = false })
	local state = ComboTracker.get_state()
	ok(state[1].active)
	eq(state[1].hits, 1)
	eq(state[1].damage, 30)
end)

H.test("combo-tracker: registerBefore treats a missing dummy_state as not-hurt", function()
	install_memory_stub()
	ComboTracker.reset()
	ComboTracker.registerBefore(nil)
	local state = ComboTracker.get_state()
	eq(state[1].active, false)
	eq(state[2].active, false)
end)
