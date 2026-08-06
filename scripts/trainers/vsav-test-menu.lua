--[[
  The operator TEST MENU's settings, driven from the training-mode menu.

  HOW TO SEE IT WORK
    Load the trainer, open the training menu, and go to the "Test Menu"
    category. Every item's first choice is "Game Default", which writes
    nothing -- so a fresh install behaves exactly as before. Pick anything
    else and the byte is asserted while the game is in a match or on
    character select.

    The one to try first is Damage Level: it is read at the moment damage is
    computed (see below), so a change shows up on the very next hit.

  OFFLINE CHECK
    lua scripts/tests/run.lua          # vsav_test_menu_spec, 100% must pass

  LIVE CHECK (do not skip -- the offline spec cannot see RAM)
    scripts/probes/engine/verify_test_menu_settings.lua carries its own
    lemalta command and pass condition.

  ---------------------------------------------------------------------
  WHAT THE BLOCKER ACTUALLY WAS

  This file used to carry a TODO: "find and hook function that updates test
  menu config, then overwrite what's in globals.config.options with what is
  selected". Eleven offsets sat behind a `luacheck: ignore` line waiting on it.

  The function exists and the annotations already named it. It is 0x009050,
  `SPEED_SETTING_TO_GAME_SPEED`, and Ghidra even carries the per-instruction
  commentary ("load the game speed setting from the test menu into D0" /
  "move speed_table[game_speed] into A5+0x116"). Found with:

      python3 tools/re_search.py --addr FF80A3        # the wiki_* data label
      # then, for the code that touches it, a scan of the decrypted image for
      # every (d16,An) whose displacement is one of the offsets -- 0x009050
      # is a verified instruction boundary because 0x00902E branches to it.

  BUT IT IS NOT ONE FUNCTION AND NOT ONE BLOCKER. That is the thing the TODO
  got wrong, and it is why "eleven, one hook away" was optimistic. The eleven
  reach the game three different ways -- see MemoryMap.TestMenuDerived for the
  disassembly of each:

    * read at the point of use     -> a write lands immediately
    * copied at match init         -> a write lands NEXT match
    * consulted on character select-> a write lands at the NEXT CSS

  and one of them (coin mode) has no fixed legal range at all, because its
  clamp depends on the game region. So `applies` below is per setting, and it
  is what the menu descriptions promise the user.

  WHY WE DO NOT WRITE THE WORKING COPY TO FORCE IT SOONER. Difficulty, bats
  and continues each get copied into a second byte at match init (0xFF80BE,
  0xFF8108, 0xFF811F). Writing THOSE every frame would pin values the match
  itself counts down, which is a stuck match rather than a faster setting.
  Frameskip is the single exception, and only because 0xFF8116 is a pure
  input to the frameskip pattern that nothing counts with.

  WHY THE PHASE GATE. The other half of the old TODO -- "so that making a new
  selection in the actual game test menu isn't overridden by this
  functionality literally all the time" -- is real: registerAfter runs on
  every frame, including inside the cabinet's own test menu, where asserting
  a byte every frame would make the operator's cursor unusable. The gate is
  GamePhase: assert only while positively in a match or on character select,
  and stay silent everywhere else (title, attract, service mode, the test
  menu). Both of those phases are characterised in game-phase.lua; the rest
  is explicitly not, so silence is the conservative direction.
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'

local SYS = MemoryMap.SYSTEM_BASE
local TM  = MemoryMap.TestMenu

local TestMenu = {}

local function seq(lo, hi)
	local t = {}
	for v = lo, hi do t[#t + 1] = v end
	return t
end

-- Every setting the cabinet's test menu can hold, with the EXACT bytes a
-- human at that menu can select. `values` is not a range check invented
-- here -- each list is the menu's own clamp instruction, cited per entry in
-- MemoryMap.TestMenu. Y_FLIP is the one that shows why it has to be a list
-- rather than a min/max: it toggles bit 7, so its two legal bytes are 0x00
-- and 0x80 and there is nothing in between.
--
-- `applies` is when a write reaches the game, and nothing here may claim
-- more than the disassembly shows:
--   "immediately" -- the byte is read at the point of use            [ROM]
--   "next_match"  -- copied into a working byte at match init        [ROM]
--   "next_css"    -- consulted while characters are being selected   [ROM]
--   "unknown"     -- the apply path is not decoded                   [OPEN]
--
-- COIN MODE IS DELIBERATELY ABSENT. Its clamp at 0x00F684 tests the game
-- region word (0xFF8090) and event mode overwrites it outright at 0x010678,
-- so "what a human could select" is not a constant -- and writing a byte the
-- menu could not produce is exactly what this table exists to prevent. It
-- stays named in MemoryMap.TestMenu and unwritable here until measured.
TestMenu.SETTINGS = {
	difficulty        = { offset = TM.DIFFICULTY,        values = seq(0, 7),      applies = "next_match" },
	damage_level      = { offset = TM.DAMAGE_LEVEL,      values = seq(0, 3),      applies = "immediately" },
	timer_speed       = { offset = TM.TIMER_SPEED,       values = seq(0, 3),      applies = "unknown" },
	game_speed        = { offset = TM.GAME_SPEED,        values = seq(0, 6),      applies = "immediately" },
	bats_per_game     = { offset = TM.BATS_PER_GAME,     values = seq(0, 3),      applies = "next_match" },
	event_mode        = { offset = TM.EVENT_MODE,        values = { 0, 1 },       applies = "immediately" },
	auto_guard_select = { offset = TM.AUTO_GUARD_SELECT, values = { 0, 1 },       applies = "next_css" },
	y_flip            = { offset = TM.Y_FLIP,            values = { 0x00, 0x80 }, applies = "immediately" },
	continues         = { offset = TM.CONTINUES,         values = { 0, 1 },       applies = "next_match" },
	demo_sound        = { offset = TM.DEMO_SOUND,        values = { 0, 1 },       applies = "unknown" },
	stereo_mono       = { offset = TM.STEREO_MONO,       values = { 0, 1 },       applies = "unknown" },
}

-- ---------------------------------------------------------------------
-- Pure. Everything below this line up to the RAM section is decidable
-- without a machine, which is the whole reason it is separated: a wrong
-- byte for a menu choice is catchable in scripts/tests/, offline, before
-- anything is written to a running game.
-- ---------------------------------------------------------------------

-- Menu choices are 1-based, and CHOICE 1 IS ALWAYS "GAME DEFAULT" -- it maps
-- to no byte at all, so the shipped defaults change nothing about anyone's
-- cabinet config until they ask for it. Choices 2..n are the selectable
-- bytes in order.
TestMenu.DEFAULT_CHOICE = 1

function TestMenu.byte_for_choice(name, choice)
	local s = TestMenu.SETTINGS[name]
	if not s then return nil end
	if type(choice) ~= "number" or choice ~= math.floor(choice) then return nil end
	if choice <= TestMenu.DEFAULT_CHOICE then return nil end
	return s.values[choice - TestMenu.DEFAULT_CHOICE]
end

function TestMenu.choice_for_byte(name, byte)
	local s = TestMenu.SETTINGS[name]
	if not s then return nil end
	for i = 1, #s.values do
		if s.values[i] == byte then return i + TestMenu.DEFAULT_CHOICE end
	end
	return nil
end

function TestMenu.is_selectable(name, byte)
	return TestMenu.choice_for_byte(name, byte) ~= nil
end

function TestMenu.choice_count(name)
	local s = TestMenu.SETTINGS[name]
	if not s then return 0 end
	return #s.values + TestMenu.DEFAULT_CHOICE
end

-- game_speed (0..6) -> the frameskip byte at 0xFF8116, straight off the ROM
-- table the game itself indexes at 0x009050. This replaced a hand-written
-- if-chain that covered only speeds 0..3 and returned 0 for everything else:
-- that was right for speed 4 by luck and wrong for 5 and 6, which the ROM
-- maps to 0x06 and 0x07.
function TestMenu.frameskip_for_speed(game_speed)
	if type(game_speed) ~= "number" then return nil end
	return MemoryMap.GAME_SPEED_TABLE[game_speed + 1]
end

function TestMenu.address(name)
	local s = TestMenu.SETTINGS[name]
	if not s then return nil end
	return SYS + s.offset
end

-- ---------------------------------------------------------------------
-- RAM
-- ---------------------------------------------------------------------

-- COMPARE AGAINST RAM, NOT AGAINST A LUA CACHE.
--
-- This kept the last value it wrote in a module-level `current_speed` and
-- skipped the write whenever the config still matched it. A Lua variable
-- cannot see the machine being moved in time: a savestate load restores
-- 0xFF8116 from the state, the cache still says "already at the configured
-- speed", and the write that would put it back never happens. RAM and the
-- module then disagree, silently, with the module believing itself right.
--
-- That matters well beyond the menu. Frameskip decides how many logic ticks
-- a frame computes, so a macro replayed after a savestate load can run at a
-- speed nobody chose -- and macro playback advances per emulated FRAME, so
-- a speed change is a timing change. It is the kind of desync that looks
-- like an inconsistent game rather than like a bug here.
--
-- Reading the byte back is one memory read per frame against a hook that
-- already runs every frame, and it cannot go stale by construction.
--
-- Returns true when it wrote, false when RAM already agreed, and nil plus a
-- reason when it refused -- an unselectable byte is refused rather than
-- written, because a config the cabinet menu cannot produce is out of scope
-- however it got requested.
function TestMenu.enforce(name, byte)
	local addr = TestMenu.address(name)
	if not addr then return nil, "unknown setting" end
	if not TestMenu.is_selectable(name, byte) then return nil, "not selectable" end
	if memory.readbyte(addr) == byte then return false end
	memory.writebyte(addr, byte)
	return true
end

local function set_game_speed(game_speed)
	local frameskip_addr = SYS + MemoryMap.TestMenuDerived.FRAMESKIP
	memory.writebyte(frameskip_addr, TestMenu.frameskip_for_speed(game_speed))
	memory.writebyte(TestMenu.address("game_speed"), game_speed)
end

-- Game speed only, and it stays on the emu.registerbefore pipeline rather
-- than moving in with the others below. Two reasons, both about ordering:
-- register-before runs it immediately before macro-timing publishes its key,
-- so the key describes the regime the coming frame will actually run under;
-- and it is the one setting that must be re-asserted after a savestate load,
-- which is what the comment above is about.
function TestMenu.registerBefore(game_speed)
	local want = TestMenu.frameskip_for_speed(game_speed)
	if want == nil then return end
	local frameskip_addr = SYS + MemoryMap.TestMenuDerived.FRAMESKIP
	if memory.readbyte(frameskip_addr) ~= want
	   or memory.readbyte(TestMenu.address("game_speed")) ~= game_speed then
		set_game_speed(game_speed)
	end
end

-- The settings the training menu exposes, and the config key each reads.
-- Kept here rather than in tree.lua so the menu cannot drift from the table
-- that knows the legal bytes.
TestMenu.MENU_ITEMS = {
	{ setting = "difficulty",        option = "test_difficulty" },
	{ setting = "damage_level",      option = "test_damage_level" },
	{ setting = "bats_per_game",     option = "test_bats_per_game" },
	{ setting = "auto_guard_select", option = "test_auto_guard_select" },
	{ setting = "y_flip",            option = "test_y_flip" },
}

-- Runs from emu.registerafter, BEFORE that hook's match_begun gate, because
-- the phases where these bytes are consumed are exactly the ones the
-- register-before pipeline never sees: match init happens on the way out of
-- character select, and auto-guard free-select is read during it.
--
-- Silent unless the game is positively in a match or on CSS -- see the
-- header for why that is the gate rather than a "test menu is open" byte.
-- Returns the number of writes made, so a probe can prove it is not a no-op;
-- 0 is what "wrote nothing" and "pressed nothing" both look like, which is
-- the failure this repo keeps paying for.
function TestMenu.registerAfter(options)
	if type(options) ~= "table" then return 0 end
	if not (GamePhase.in_match(1) or GamePhase.on_css()) then return 0 end
	local wrote = 0
	for i = 1, #TestMenu.MENU_ITEMS do
		local item = TestMenu.MENU_ITEMS[i]
		local byte = TestMenu.byte_for_choice(item.setting, options[item.option])
		if byte ~= nil and TestMenu.enforce(item.setting, byte) then
			wrote = wrote + 1
		end
	end
	return wrote
end

return TestMenu
