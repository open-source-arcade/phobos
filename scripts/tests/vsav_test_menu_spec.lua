--[[
  Spec for scripts/trainers/vsav-test-menu.lua -- the one place that writes
  the game's speed.

  ONE BUG, AND IT IS THE KIND THAT NEVER LOOKS LIKE A BUG. The module used to
  remember the last value it wrote in a Lua variable and skip the write while
  the config still matched it. A Lua variable cannot see the machine being
  MOVED IN TIME: a savestate load restores 0xFF8116 out of the state, the cache
  still says "already at the configured speed", and the correcting write never
  happens. RAM and the module disagree from then on, with the module believing
  itself right.

  WHY IT MATTERS BEYOND A MENU. Frameskip decides how many logic ticks an
  emulated frame computes, and macro playback advances per emulated FRAME -- so
  a speed the user did not choose is a timing change, and a replay that should
  be frame-exact quietly is not. It presents as an inconsistent game rather than
  as a fault here, which is why it wants a test rather than care.

  These stub `memory` per test and restore it before asserting: the assert
  helpers raise, so a stub restored afterwards leaks into every later spec.
  -> docs/harness.md section 7
]]

local H = require("harness")

local FRAMESKIP_ADDR = 0xFF8116
local MENU_ADDR      = 0xFF80A3

-- A fake machine: a byte store plus a log of what was written to it, so a test
-- can assert on the WRITES and not only on the resting state. "It ended up
-- right" and "it corrected it" are different claims, and only the second one
-- says the stale cache is gone.
local function machine(initial)
  local m = { ram = {}, writes = 0 }
  for addr, v in pairs(initial or {}) do m.ram[addr] = v end
  m.memory = {
    readbyte = function(a) return m.ram[a] or 0 end,
    writebyte = function(a, v) m.ram[a] = v; m.writes = m.writes + 1 end,
    -- Present because game-phase.lua reads the animation pointer as a
    -- dword, and the test-menu module now asks it what phase the game is
    -- in. An absent reader is not a neutral default: it throws, which
    -- reads as a broken module rather than as an incomplete fixture.
    readdword = function(a) return m.ram[a] or 0 end,
  }
  return m
end

-- Load the module against a given machine, and hand back a stepper. The module
-- is re-required each time so no state can survive between tests -- which is
-- the whole subject here.
local function withMachine(m, fn)
  local saved = rawget(_G, "memory")
  rawset(_G, "memory", m.memory)
  package.loaded["scripts.trainers.vsav-test-menu"] = nil
  local ok, err = pcall(function()
    local mod = require("scripts.trainers.vsav-test-menu")
    fn(mod)
  end)
  rawset(_G, "memory", saved)
  package.loaded["scripts.trainers.vsav-test-menu"] = nil
  if not ok then error(err, 0) end
end

H.test("test-menu: the configured speed is written when RAM disagrees", function()
  local m = machine{}
  local frameskip, menu, writes
  withMachine(m, function(mod)
    mod.registerBefore(3)
    frameskip, menu, writes = m.ram[FRAMESKIP_ADDR], m.ram[MENU_ADDR], m.writes
  end)
  H.assert.eq(frameskip, 0x08, "game speed 3 sets frameskip 0x08")
  H.assert.eq(menu, 3, "and the menu byte the game reads back")
  H.assert.ok(writes > 0, "it actually wrote")
end)

H.test("test-menu: a settled speed is not rewritten every frame", function()
  -- The cache existed for a reason and dropping it must not turn this into two
  -- writes per frame forever. Reading the bytes back gets the same saving
  -- without being able to go stale.
  local m = machine{ [FRAMESKIP_ADDR] = 0x08, [MENU_ADDR] = 3 }
  local writes
  withMachine(m, function(mod)
    for _ = 1, 10 do mod.registerBefore(3) end
    writes = m.writes
  end)
  H.assert.eq(writes, 0, "ten frames at a speed already set write nothing")
end)

H.test("test-menu: a savestate load does NOT desync the speed", function()
  -- THE REGRESSION, and the one this file exists for.
  --
  -- Run a while at the configured speed, then have the machine come back at a
  -- different one -- which is exactly what loading a savestate recorded at
  -- another speed does. The module must notice and put it back.
  --
  -- With the old Lua cache this test fails: `current_speed` still reads 3, the
  -- write is skipped, and RAM keeps the savestate's 0x00 while the config says
  -- 3. Nothing anywhere reports a problem.
  local m = machine{}
  local frameskip, menu
  withMachine(m, function(mod)
    for _ = 1, 5 do mod.registerBefore(3) end        -- settled at speed 3
    m.ram[FRAMESKIP_ADDR] = 0x00                     -- <- the savestate load
    m.ram[MENU_ADDR]      = 0
    mod.registerBefore(3)                            -- the very next frame
    frameskip, menu = m.ram[FRAMESKIP_ADDR], m.ram[MENU_ADDR]
  end)
  H.assert.eq(frameskip, 0x08,
    "the frame after a savestate load restores the configured frameskip")
  H.assert.eq(menu, 3, "and the menu byte with it")
end)

H.test("test-menu: HALF a match is still a disagreement", function()
  -- The two bytes are written together and can be restored apart -- a state
  -- saved mid-write, or anything else touching one of them. Checking only the
  -- frameskip byte would leave the menu byte the game reads permanently wrong
  -- while everything looked settled.
  local m = machine{ [FRAMESKIP_ADDR] = 0x08, [MENU_ADDR] = 0 }
  local menu, writes
  withMachine(m, function(mod)
    mod.registerBefore(3)
    menu, writes = m.ram[MENU_ADDR], m.writes
  end)
  H.assert.eq(menu, 3, "the menu byte is corrected even though frameskip matched")
  H.assert.ok(writes > 0, "and the disagreement was acted on")
end)

H.test("test-menu: speed 0 is a real setting, not an absence", function()
  -- 0x00 is the frameskip value for "draw every tick" and also the value an
  -- untouched byte has. A check written as `if not ram[addr]` would treat the
  -- correct resting state as unset and write every frame forever.
  local m = machine{ [FRAMESKIP_ADDR] = 0x00, [MENU_ADDR] = 0 }
  local writes
  withMachine(m, function(mod)
    for _ = 1, 5 do mod.registerBefore(0) end
    writes = m.writes
  end)
  H.assert.eq(writes, 0, "speed 0 already set writes nothing")
end)

--[[
  ---------------------------------------------------------------------
  The other eleven test-menu settings.

  These are the ones that sat behind a `luacheck: ignore` line as bare
  offsets. What makes them landable is not the offsets -- those were always
  there -- but the RANGES, read out of the cabinet menu's own edit handlers,
  and the whole point of testing them offline is that a wrong byte is
  catchable here rather than by writing a config to a running game that the
  real menu could never produce.

  The value that proves it is Y-flip. It toggles BIT 7 (EORI.B #$80 at
  0x00FC78), so its two legal bytes are 0x00 and 0x80. Every "0 or 1"
  assumption about a boolean setting is wrong for that one, and a min/max
  range check would have accepted 0x40 as happily as 0x80.
]]

local TM_ADDR = {
  difficulty        = 0xFF80A0,
  damage_level      = 0xFF80A1,
  game_speed        = 0xFF80A3,
  bats_per_game     = 0xFF80A4,
  auto_guard_select = 0xFF80BB,
  y_flip            = 0xFF8096,
}

H.test("test-menu: a menu choice maps to the byte the cabinet menu would set", function()
  local got = {}
  withMachine(machine{}, function(mod)
    -- Choice 1 is "Game Default" everywhere and must map to NO byte, or the
    -- shipped defaults would rewrite an operator's config on first load.
    got.default_diff = mod.byte_for_choice("difficulty", 1)
    got.default_flip = mod.byte_for_choice("y_flip", 1)
    -- Choice 2 is the first real value, choice n the last.
    got.diff_first = mod.byte_for_choice("difficulty", 2)
    got.diff_last  = mod.byte_for_choice("difficulty", 9)   -- 8 levels, 0..7
    got.dmg_last   = mod.byte_for_choice("damage_level", 5) -- 4 levels, 0..3
    got.flip_off   = mod.byte_for_choice("y_flip", 2)
    got.flip_on    = mod.byte_for_choice("y_flip", 3)
    -- Past the end is nil, not a wrapped or clamped value.
    got.diff_over  = mod.byte_for_choice("difficulty", 10)
    got.dmg_over   = mod.byte_for_choice("damage_level", 6)
    got.unknown    = mod.byte_for_choice("no_such_setting", 2)
  end)
  H.assert.eq(got.default_diff, nil, "choice 1 writes nothing (difficulty)")
  H.assert.eq(got.default_flip, nil, "choice 1 writes nothing (y_flip)")
  H.assert.eq(got.diff_first, 0, "difficulty choice 2 -> byte 0")
  H.assert.eq(got.diff_last, 7, "difficulty choice 9 -> byte 7 (ANDI.B #$07)")
  H.assert.eq(got.dmg_last, 3, "damage choice 5 -> byte 3 (ANDI.B #$03)")
  H.assert.eq(got.flip_off, 0x00, "y_flip Off is 0x00")
  H.assert.eq(got.flip_on, 0x80, "y_flip On is 0x80, NOT 1 -- EORI.B #$80")
  H.assert.eq(got.diff_over, nil, "one past difficulty's last choice is nil")
  H.assert.eq(got.dmg_over, nil, "one past damage's last choice is nil")
  H.assert.eq(got.unknown, nil, "an unknown setting has no bytes at all")
end)

H.test("test-menu: a byte the cabinet menu cannot produce is refused", function()
  -- The rule this enforces: dummy/emulated behaviour stays inside what a
  -- human at the machine could input. 0x01 for y_flip and 0x08 for difficulty
  -- are both plausible-looking and both unreachable from the real menu.
  local sel = {}
  withMachine(machine{}, function(mod)
    sel.flip_1    = mod.is_selectable("y_flip", 0x01)
    sel.flip_40   = mod.is_selectable("y_flip", 0x40)
    sel.flip_80   = mod.is_selectable("y_flip", 0x80)
    sel.diff_8    = mod.is_selectable("difficulty", 8)
    sel.diff_7    = mod.is_selectable("difficulty", 7)
    sel.speed_7   = mod.is_selectable("game_speed", 7)
    sel.speed_6   = mod.is_selectable("game_speed", 6)
    sel.dmg_neg   = mod.is_selectable("damage_level", -1)
  end)
  H.assert.eq(sel.flip_1, false, "y_flip 0x01 is not a byte the menu can set")
  H.assert.eq(sel.flip_40, false, "nor is 0x40 -- a min/max range would allow it")
  H.assert.eq(sel.flip_80, true, "0x80 is")
  H.assert.eq(sel.diff_8, false, "difficulty stops at 7")
  H.assert.eq(sel.diff_7, true, "and 7 is reachable")
  H.assert.eq(sel.speed_7, false, "game speed wraps at 6, so 7 is unreachable")
  H.assert.eq(sel.speed_6, true, "and 6 is")
  H.assert.eq(sel.dmg_neg, false, "a negative byte is refused")
end)

H.test("test-menu: enforce writes the byte, once, and refuses the rest", function()
  local m = machine{}
  local first, second, refused, reason, ram, writes
  withMachine(m, function(mod)
    first  = mod.enforce("damage_level", 3)
    second = mod.enforce("damage_level", 3)
    refused, reason = mod.enforce("y_flip", 0x01)
    ram, writes = m.ram[TM_ADDR.damage_level], m.writes
  end)
  H.assert.eq(first, true, "the first call wrote")
  H.assert.eq(second, false, "the second saw RAM already agreeing")
  H.assert.eq(refused, nil, "an unselectable byte is refused")
  H.assert.eq(reason, "not selectable", "and says why")
  H.assert.eq(ram, 3, "0xFF80A1 holds the damage level")
  H.assert.eq(writes, 1, "exactly one write, and none for the refusal")
end)

H.test("test-menu: frameskip comes from the ROM table, across the whole range", function()
  -- The old hand-written if-chain covered speeds 0..3 and returned 0 for
  -- everything else. That is right for 4 by luck and WRONG for 5 and 6,
  -- which speed_table @0x00A7F0 maps to 0x06 and 0x07.
  local got = {}
  withMachine(machine{}, function(mod)
    for s = 0, 6 do got[s] = mod.frameskip_for_speed(s) end
    got.over  = mod.frameskip_for_speed(7)
    got.under = mod.frameskip_for_speed(-1)
    got.junk  = mod.frameskip_for_speed("3")
  end)
  H.assert.eq(got[0], 0x00, "speed 0 -> 0x00")
  H.assert.eq(got[1], 0x06, "speed 1 -> 0x06")
  H.assert.eq(got[2], 0x07, "speed 2 -> 0x07")
  H.assert.eq(got[3], 0x08, "speed 3 -> 0x08")
  H.assert.eq(got[4], 0x00, "speed 4 -> 0x00 (the table repeats)")
  H.assert.eq(got[5], 0x06, "speed 5 -> 0x06, which the old if-chain got wrong")
  H.assert.eq(got[6], 0x07, "speed 6 -> 0x07, likewise")
  H.assert.eq(got.over, nil, "speed 7 is off the end of the table")
  H.assert.eq(got.under, nil, "and so is -1")
  H.assert.eq(got.junk, nil, "a string is not a speed")
end)

H.test("test-menu: registerAfter is silent outside a match and CSS", function()
  -- The half of the old TODO about not fighting the operator's own test
  -- menu. registerAfter runs on every frame including inside it, so the
  -- phase gate is the whole safety property -- if it ever returns a write
  -- from an unknown phase, the cabinet menu's cursor becomes unusable.
  --
  -- GamePhase reads CHAR_ACTIVE / CHARSELECT_TIMER / ANIM_FRAME_PTR, and an
  -- empty machine reads 0 for all of them: not in a match, not on CSS.
  local m = machine{}
  local wrote, writes
  withMachine(m, function(mod)
    wrote = mod.registerAfter({ test_damage_level = 5, test_y_flip = 3 })
    writes = m.writes
  end)
  H.assert.eq(wrote, 0, "nothing was asserted from an unrecognised phase")
  H.assert.eq(writes, 0, "and nothing reached RAM")
end)

H.test("test-menu: registerAfter asserts the chosen settings during a match", function()
  -- Non-vacuity, the same rule live probes get held to: a run that writes
  -- nothing passes every downstream check by saying nothing. This asserts
  -- the COUNT as well as the bytes.
  --
  -- In-match per game-phase.lua: both CHAR_ACTIVE bytes 0x01 and P1's
  -- animation pointer inside ROM.
  local m = machine{
    [0xFF8400 + 0x001] = 0x01,   -- P1 CHAR_ACTIVE
    [0xFF8800 + 0x001] = 0x01,   -- P2 CHAR_ACTIVE
  }
  m.memory.readdword = function() return 0x120000 end  -- a ROM anim pointer
  local wrote, dmg, flip, untouched
  withMachine(m, function(mod)
    wrote = mod.registerAfter({
      test_damage_level = 5,        -- choice 5 -> byte 3
      test_y_flip = 3,              -- choice 3 -> 0x80
      test_difficulty = 1,          -- Game Default -> no write
    })
    dmg  = m.ram[TM_ADDR.damage_level]
    flip = m.ram[TM_ADDR.y_flip]
    untouched = m.ram[TM_ADDR.difficulty]
  end)
  H.assert.eq(wrote, 2, "two settings were asserted, and Game Default was not")
  H.assert.eq(dmg, 3, "damage level reached 0xFF80A1")
  H.assert.eq(flip, 0x80, "y-flip reached 0xFF8096 as bit 7")
  H.assert.eq(untouched, nil, "difficulty on Game Default was never written")
end)

H.test("test-menu: every locale's choice list matches the module's byte list", function()
  -- The drift this catches: add a value to SETTINGS, forget one of the four
  -- locale catalogs. There is NO per-key fallback -- strings.lua swaps the
  -- whole table -- so a missing entry renders as the literal string "nil" in
  -- the menu, and a SHORT list silently makes the last byte unreachable.
  -- Both look like a working menu until someone scrolls to the end.
  --
  -- Every list is the module's values plus one, because choice 1 is always
  -- "Game Default".
  local LIST_FOR = {
    difficulty        = "TEST_DIFFICULTY",
    damage_level      = "TEST_DAMAGE_LEVEL",
    bats_per_game     = "TEST_BATS_PER_GAME",
    auto_guard_select = "TEST_ON_OFF",
    y_flip            = "TEST_ON_OFF",
  }
  local problems = {}
  withMachine(machine{}, function(mod)
    for _, code in ipairs({ "en", "ja", "es", "pt" }) do
      local S = require("scripts.i18n.strings_" .. code)
      for setting, key in pairs(LIST_FOR) do
        local list = S.menu.choices[key]
        local want = mod.choice_count(setting)
        if type(list) ~= "table" then
          problems[#problems + 1] = code .. "." .. key .. " missing"
        elseif #list ~= want then
          problems[#problems + 1] = ("%s.%s has %d, module offers %d")
            :format(code, key, #list, want)
        end
        if S.menu.labels["TEST_" .. setting:upper()] == nil
           and key ~= "TEST_ON_OFF" then
          problems[#problems + 1] = code .. " label TEST_" .. setting:upper() .. " missing"
        end
      end
      if S.menu.categories.TEST_MENU == nil then
        problems[#problems + 1] = code .. " has no TEST_MENU category"
      end
    end
  end)
  H.assert.eq(table.concat(problems, "; "), "",
    "every locale carries a complete, correctly sized choice list")
end)
