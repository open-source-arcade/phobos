-- input.registerhotkey registrations, moved out of
-- vsav_training_master_script.lua (since extended with the state-capture
-- toggle on hotkey 2).

local MemoryMap = require 'scripts.state.memory-map'
local stateCapture = require 'scripts.core.state-capture'
local wakeupScenario = require 'scripts.state.wakeup-scenario'
local marksLive = require 'scripts.state.tape-marks-live'

local Hotkeys = {}

-- SLOT 5 IS THE MARKS JUMP, as of 2026-08-09. It was FREE, and free on purpose
-- rather than by omission: until 2026-08-08 it was registered to a handler
-- whose entire body was `print("=======RESETTING======")` -- it reset nothing.
-- A registered hotkey that prints is worse than an unregistered one:
-- `input.gethotkey(5)` reports it as `registered`, so
-- scripts/core/hotkey-bindings.lua would have offered it on a help screen as a
-- thing you can press, and Alt+5 would have appeared to work while doing
-- nothing at all.
--
-- NO EIGHTH HOTKEY WAS ADDED, and that is the point of using this slot.
-- scripts/state/scrub-live.lua's header refuses a new binding outright ("NO NEW
-- HOTKEY, deliberately -- docs/settings-inventory.md 6.3 already catalogues
-- seven Lua hotkeys plus Alt+L, and an eighth undocumented one is the thing
-- CLAUDE.md names"), and this obeys it by spending the documented dead slot
-- rather than reaching for slot 8.
--
-- IT IS DISCOVERABLE, WHICH THE OTHER SEVEN ARE NOT. The marks list carries a
-- row naming this key, and that row is DERIVED from `input.gethotkey(5)`
-- through `HotkeyBindings.describe` rather than hand-written -- so a slot
-- nothing reaches says so instead of instructing the user to press a key that
-- does not exist. See scripts/state/tape-marks-live.lua's `key_text`.
--
-- (1-4, 6 and 7 are taken below; input.registerhotkey accepts 1..9 --
-- fbneo-rr/src/burner/lua/lua_input.cpp:27.)
function Hotkeys.registerAll()
	-- WALK ONE TRANSITION BACK. Every refusal is worded and lands in the "VSAV
	-- Readout" tab's `Tape marks` group, so a press that does nothing says why
	-- rather than looking like a dead key -- the rule slots 6 and 7 already
	-- follow below.
	input.registerhotkey(5, function()
		local r = marksLive.jump_back()
		marksLive.last_jump = r
	end)

	input.registerhotkey(4, function()
		-- Return to char select
		globals.ui.show_menu = false
		memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
		globals.stats.airdash_heights = {}
		globals.stats.time_between_dashes = {}
		globals.stats.dash_length_frames = {}
		globals.stats.short_hop_counter = {}
		globals.stats.time_between_dash_start_attack_start = {}
		globals.stats.time_between_attack_end_dash_start = {}
		globals.stats.frames_between_attacks = {}
		globals.stats.jump_in_frames = {}
		globals.stats.total_pb_attempt_counter = {}
		globals.stats.successful_pb_counter = {}
		globals.ui.last_fd = ""
	end)

	input.registerhotkey(3, function()
		globals.ui.macroLua.toggleloop()
	end)

	input.registerhotkey(1, function()
		globals.modules.menuModule.togglemenu()
	end)

	input.registerhotkey(2, function()
		stateCapture.toggle() -- record globals.state.dummy to a test fixture
	end)

	-- THE SCENARIO FEATURE. Slots 6 and 7 were the first free ones (1-5 are
	-- taken above; input.registerhotkey accepts 1..9 --
	-- fbneo-rr/src/burner/lua/lua_input.cpp:27).
	--
	-- A HOTKEY RATHER THAN A MENU ITEM, for now and on purpose: this is reachable
	-- today without a menu entry, and a menu entry can be added beside it later
	-- without moving anything. Both would call the same two functions.
	--
	-- Everything either one does is published to the "VSAV Readout" tab under
	-- the group "Scenario" -- including every refusal -- so a press that does
	-- nothing says why rather than looking like a dead key.
	input.registerhotkey(6, function()
		wakeupScenario.arm()
	end)

	-- ASK THE ORACLE: which input would have changed the outcome, answered
	-- bit-exactly by re-simulating the take. NOT a per-frame surface -- a rollout
	-- is capped at ~200 steps, has no closed-loop control, and is only well-posed
	-- from the take's own anchor, which macro.seek(0) restores at a frame
	-- boundary. So it is requested here and performed by the frame hook at the
	-- next rest point, which visibly moves the machine back to the situation.
	input.registerhotkey(7, function()
		wakeupScenario.ask_oracle()
	end)
end

return Hotkeys
