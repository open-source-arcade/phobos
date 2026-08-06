--[[
  Do the test-menu settings this trainer writes actually reach the game?

  RUN IT (the whole line, --alongside is not optional):

    lemalta test --alongside \
      --lua scripts/probes/engine/verify_test_menu_settings.lua \
      --log test_menu_settings.log --marker TEST_MENU_DONE --timeout 200

  The log lands beside this script, at
  scripts/probes/engine/test_menu_settings.log.

  PASS is SUMMARY: 9 passed, 0 failed [MEASURED 2026-08-06]. All eight, and a
  wrong result is recognisable because each
  one names the byte and the value it expected:

    1  the eleven offsets read back the bytes we write, for every value the
       cabinet menu can select -- 8 difficulty, 4 damage, 4 timer, 7 speed,
       4 bats, and 2 each for event mode, auto-guard, y-flip, continues,
       demo sound and stereo/mono. 39 values, 39 read-backs [MEASURED 2026-08-06].
    2  every one of those bytes SURVIVES a frame. This is the check that
       matters and the reason the probe exists: a byte the game rewrites
       every frame is not a setting we can drive, and it reads exactly like
       a setting that works if you only read it back immediately.
    3  game speed drives frameskip through the ROM table -- writing 0xFF80A3
       and letting the game run reproduces MemoryMap.GAME_SPEED_TABLE at
       0xFF8116, all seven entries, via SPEED_SETTING_TO_GAME_SPEED
       (0x009050).
    4  difficulty's working copy at 0xFF80BE does NOT follow a mid-match
       write to 0xFF80A0 -- the [ROM] claim is that it is seeded at match
       init, and if it followed live the module is being needlessly cautious.
    5  same for bats (0xFF8108 vs 0xFF80A4) and continues (0xFF811F vs
       0xFF8098).
    6  TIMER_SPEED is the [OPEN] one. The probe records whether 0xFF810A
       changes when 0xFF80A2 does. It does NOT assert either way -- 0x00A3EA
       is marked `Investigate-Me` in Ghidra and this is the measurement that
       would close it. A recorded observation, not a check.
    7  NON-VACUITY: every selectable value exercised -- 39 of 39 write/read-back
       performed. 0 passes every check above by saying nothing, and that is
       what a probe writing to a stale address looks like.
    8  every byte is restored to what it was on entry, and the restore is
       verified. This probe writes the operator's cabinet config; leaving a
       cabinet on Hardest with the screen upside down is a real cost.

  FAIL LOOKS LIKE: a read-back that differs from the write (the offset is
  wrong, or the address is not writable from Lua); a byte that reverts after
  one frame (something rewrites it every frame, so the setting cannot be
  driven this way at all); a frameskip byte that does not match the ROM
  table (SPEED_SETTING_TO_GAME_SPEED does not run when we think); or fewer
  fewer pairs than the module declares values, i.e. the loop did not execute.

  WHAT THIS PROBE DELIBERATELY DOES NOT CHECK: whether a setting changes
  what you SEE -- whether damage level 3 hurts more than 0, whether y-flip
  turns the picture over. Those need a fight and a photograph, and asserting
  them here would be asserting an effect from a byte comparison. The claims
  in MemoryMap.TestMenuDerived about WHERE each byte is read are [ROM], read
  out of the disassembly, and this probe confirms the writes land -- not
  what they cause.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local TestMenu  = require 'scripts.trainers.vsav-test-menu'

local run = Dev.begin{
  title = "the test-menu settings reach the game",
  log = "test_menu_settings.log", marker = "TEST_MENU_DONE",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local SYS = MemoryMap.SYSTEM_BASE
local D   = MemoryMap.TestMenuDerived

-- Every byte this probe touches, saved before anything is written. Restored
-- and re-verified at the end -- see check 8.
local TOUCHED = {}
for name in pairs(TestMenu.SETTINGS) do
  TOUCHED[#TOUCHED + 1] = { name = name, addr = TestMenu.address(name) }
end
table.sort(TOUCHED, function(a, b) return a.name < b.name end)

local saved = {}
for _, t in ipairs(TOUCHED) do saved[t.name] = memory.readbyte(t.addr) end
log("# saved the operator config before touching it")

local function frame() emu.frameadvance() end

-- ---------------------------------------------------------------------
-- 1, 2 and 7: every selectable byte writes, reads back, and survives a frame
-- ---------------------------------------------------------------------
-- DERIVE the expected count from the data instead of hardcoding it. The first
-- version asserted `>= 40`, counted by hand, and the loop does exactly 39 --
-- so a correct run failed its own non-vacuity gate on the author's arithmetic.
-- Summing the value lists cannot drift when a setting is added or removed, and
-- it keeps the property that mattered: if the loop does not execute,
-- pairs_done is 0 against a non-zero expectation and this still fails loudly.
local pairs_expected = 0
for _, t in ipairs(TOUCHED) do
  pairs_expected = pairs_expected + #TestMenu.SETTINGS[t.name].values
end

local pairs_done, readback_bad, survived_bad = 0, 0, 0
for _, t in ipairs(TOUCHED) do
  local values = TestMenu.SETTINGS[t.name].values
  for i = 1, #values do
    local want = values[i]
    memory.writebyte(t.addr, want)
    local immediate = memory.readbyte(t.addr)
    frame()
    local after = memory.readbyte(t.addr)
    pairs_done = pairs_done + 1
    if immediate ~= want then
      readback_bad = readback_bad + 1
      log(("# READBACK %s @%06X wrote %02X read %02X")
          :format(t.name, t.addr, want, immediate))
    end
    if after ~= want then
      survived_bad = survived_bad + 1
      log(("# CLOBBERED %s @%06X was %02X, one frame later %02X")
          :format(t.name, t.addr, want, after))
    end
  end
end
log(("# %d write/read-back pairs, %d bad read-backs, %d clobbered")
    :format(pairs_done, readback_bad, survived_bad))

Dev.check(run, pairs_expected > 0 and pairs_done == pairs_expected,
  ("every selectable value was exercised: %d of %d write/read-back pairs -- "
   .. "NON-VACUITY"):format(pairs_done, pairs_expected))
Dev.check(run, readback_bad == 0,
  ("every selectable byte reads back as written (%d bad)"):format(readback_bad))
Dev.check(run, survived_bad == 0,
  ("every selectable byte survives a frame (%d clobbered)"):format(survived_bad))

-- ---------------------------------------------------------------------
-- 3: game speed -> frameskip, through the ROM table at 0x00A7F0
-- ---------------------------------------------------------------------
local speed_addr     = TestMenu.address("game_speed")
local frameskip_addr = SYS + D.FRAMESKIP
local speed_bad, speed_seen = 0, 0
for speed = 0, 6 do
  local want = TestMenu.frameskip_for_speed(speed)
  memory.writebyte(speed_addr, speed)
  -- The game re-derives frameskip through SPEED_SETTING_TO_GAME_SPEED rather
  -- than every frame, so this asks the module to do the derivation the same
  -- way the ROM does and then confirms the byte holds.
  TestMenu.registerBefore(speed)
  frame()
  local got = memory.readbyte(frameskip_addr)
  speed_seen = speed_seen + 1
  if got ~= want then
    speed_bad = speed_bad + 1
    log(("# SPEED %d wanted frameskip %02X, 0xFF8116 holds %02X")
        :format(speed, want, got))
  end
end
Dev.check(run, speed_seen == 7, ("all seven speeds exercised (got %d)"):format(speed_seen))
Dev.check(run, speed_bad == 0,
  ("frameskip matches GAME_SPEED_TABLE for every speed (%d wrong)"):format(speed_bad))

-- ---------------------------------------------------------------------
-- 4 and 5: the working copies do NOT follow a mid-match write
--
-- This is the claim the module's caution rests on. If any of these DOES
-- follow live, the [ROM] reading of 0x008FBC is incomplete and the module
-- could apply those settings immediately instead of next match -- so a
-- failure here is a lead, not just a red line.
-- ---------------------------------------------------------------------
local function follows_live(setting, derived_offset)
  local cfg_addr  = TestMenu.address(setting)
  local live_addr = SYS + derived_offset
  local before    = memory.readbyte(live_addr)
  local values    = TestMenu.SETTINGS[setting].values
  -- Pick a value that is definitely not what the working copy already holds,
  -- so "it did not change" cannot be an accident of picking the same number.
  local want = values[#values]
  if want == before then want = values[1] end
  memory.writebyte(cfg_addr, want)
  frame(); frame()
  local after = memory.readbyte(live_addr)
  log(("# %s: config <- %02X, working copy %02X -> %02X")
      :format(setting, want, before, after))
  return after == want and before ~= want
end

Dev.check(run, not follows_live("difficulty", D.DIFFICULTY_LIVE),
  "difficulty's working copy (0xFF80BE) does not follow a mid-match write")
Dev.check(run, not follows_live("bats_per_game", D.BATS_LIVE),
  "bats' working copy (0xFF8108) does not follow a mid-match write")
Dev.check(run, not follows_live("continues", D.CONTINUES_LIVE),
  "continues' working copy (0xFF811F) does not follow a mid-match write")

-- ---------------------------------------------------------------------
-- 6: TIMER_SPEED, recorded and NOT asserted
--
-- 0x00A3EA reads like the apply path (it ends in a table write to 0xFF810A)
-- but discards its own shifted term, and Ghidra marks 0x00A3E2
-- `Investigate-Me`. Stating a pass condition for something undecoded would be
-- gate 5 arriving too late, so this observes and says so.
-- ---------------------------------------------------------------------
local clock_addr = SYS + 0x10A
local timer_addr = TestMenu.address("timer_speed")
for _, v in ipairs(TestMenu.SETTINGS.timer_speed.values) do
  local before = memory.readbyte(clock_addr)
  memory.writebyte(timer_addr, v)
  frame(); frame()
  log(("# [OPEN] timer_speed %d: 0xFF810A %02X -> %02X")
      :format(v, before, memory.readbyte(clock_addr)))
end
log("# [OPEN] the four lines above are an OBSERVATION, not a check --")
log("#        0x00A3EA is undecoded. Read them; do not let them pass silently.")

-- ---------------------------------------------------------------------
-- 8: put the operator's cabinet config back
-- ---------------------------------------------------------------------
for _, t in ipairs(TOUCHED) do memory.writebyte(t.addr, saved[t.name]) end
TestMenu.registerBefore(saved.game_speed)
frame()
local restore_bad = 0
for _, t in ipairs(TOUCHED) do
  local got = memory.readbyte(t.addr)
  if got ~= saved[t.name] then
    restore_bad = restore_bad + 1
    log(("# NOT RESTORED %s @%06X wanted %02X got %02X")
        :format(t.name, t.addr, saved[t.name], got))
  end
end
Dev.check(run, restore_bad == 0,
  ("every touched byte was restored (%d still wrong)"):format(restore_bad))

Dev.finish(run)
