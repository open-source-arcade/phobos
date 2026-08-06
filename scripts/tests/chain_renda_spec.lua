--[[
  Guards scripts/state/chain-renda.lua and the ROM data it consumes.

  THE BEHAVIOUR THAT MATTERS MOST is that chain and renda stay separate. Every
  written source that got this wrong got it wrong in the same direction --
  treating "mashing a light" and "chaining up the series" as one mechanic --
  so the first block below asserts the discriminators directly:

    * renda returns the SAME button; chain never can (no successor mask
      contains the button that produced it, and no mask contains LP at all)
    * renda is decided BEFORE the connected/disabled gates, so it fires on a
      whiff where a chain cannot
    * a chain drops when two buttons are down; renda does not care

  The magic series itself is six numbers read from ROM by
  tools/chain_tables_from_rom.py. Asserting them here means a regenerate that
  silently changes them fails a test rather than publishing quietly.

  Run: lua scripts/tests/run.lua
  Pass: this file's tests appear under "== chain_renda_spec ==" with no FAILs;
        the whole suite stays 100%.

  PERTURBATIONS CONFIRMED TO FAIL (2026-08-06), each reverted afterwards:
    1. ChainRom.CHAIN_SUCCESSOR_MASK[0].punch 0x7600 -> 0x7700 (i.e. let LP
       chain into LP) -> 3 FAILs incl. "LP cannot chain into itself". Catches
       the exact confusion this module exists to prevent.
    2. chain-renda.lua button_bit(): drop the KICK_BIT_OFFSET term -> 1 FAIL,
       "renda on a kick looks for the same kick". Catches renda re-cancelling
       into the wrong button group.
    3. chain-renda.lua decide(): run chain_check before renda_check -> 1 FAIL,
       "when BOTH could fire, renda wins".
    4. ChainRom.CHAIN_BUTTON_COUNT 1 -> 2 -> 9 FAILs. Catches losing the
       one-button rule.

  PERTURBATION 3 IS WHY THIS BLOCK IS WORTH READING. The first version of this
  spec had no test that could see the order of the two checks: every case had
  one mechanic refusing on its own gates, so swapping them changed nothing and
  the perturbation PASSED. The fix was a state where both are genuinely live
  (a stale latch plus a same-button press). A perturbation that does not fail
  is a finding about the test, not about the code.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local CR = require("scripts.state.chain-renda")
local ChainRom = require("scripts.state.chain-rom")

local B = ChainRom.BUTTON_BITS
local PUNCH, KICK = CR.PUNCH, CR.KICK

local function press(...)
  local w = 0
  for _, bit in ipairs({ ... }) do w = w + 2 ^ bit end
  return w
end

-- A state where BOTH mechanics could fire, so each test turns exactly one
-- thing off. Defaults: grounded, renda window open, attack connected, chain
-- timer running, currently in a light punch.
local function state(over)
  local s = {
    match_gate = 0, input_locked = 0,
    air_state = 0, dark_force_a = 0, dark_force_b = 0,
    anim_flag = 1,                 -- RENDA.ANIM_FLAG_BIT set
    connected = 1, disabled = 0,
    latch = 0, chain_timer = 1,
    strength = 0, group = PUNCH,
    pressed = 0,
  }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end

-- ---------------------------------------------------------------------------
-- The discriminators
-- ---------------------------------------------------------------------------

H.test("renda re-cancels a light punch into itself", function()
  local m = CR.decide(state({ pressed = press(B.LP) }))
  ok(m ~= nil, "a move was chosen")
  eq(m.kind, "renda", "kind")
  eq(m.strength, 0, "same strength")
  eq(m.group, PUNCH, "same group")
  eq(m.bit, B.LP, "same button")
end)

H.test("renda on a kick looks for the same kick, not the same punch", function()
  eq(CR.button_bit(0, KICK), B.LK, "light kick -> LK")
  eq(CR.button_bit(2, KICK), B.MK, "medium kick -> MK")
  eq(CR.button_bit(4, KICK), B.HK, "heavy kick -> HK")
  eq(CR.button_bit(0, PUNCH), B.LP, "light punch -> LP")
  eq(CR.button_bit(4, PUNCH), B.HP, "heavy punch -> HP")
  local m = CR.decide(state({ group = KICK, pressed = press(B.LK) }))
  eq(m.kind, "renda", "LK into LK is renda")
  eq(m.bit, B.LK, "and it is LK, not LP")
end)

H.test("pressing a DIFFERENT button is a chain, not a renda", function()
  local m = CR.decide(state({ pressed = press(B.MP) }))
  eq(m.kind, "chain", "kind")
  eq(m.strength, 2, "medium")
  eq(m.group, PUNCH, "punch")
end)

H.test("LP cannot chain into itself", function()
  -- The whole reason renda exists as a separate mechanic. No successor mask
  -- contains LP, so the chain path can never produce one.
  for _, strength in ipairs({ 0, 2, 4 }) do
    for _, group in ipairs({ PUNCH, KICK }) do
      local mask = CR.successor_mask(strength, group)
      local d = 2 ^ B.LP
      eq(math.floor(mask / d) % 2, 0,
         "strength " .. strength .. " group " .. group .. " must not offer LP")
    end
  end
  local m, why = CR.chain_check(state({ pressed = press(B.LP) }))
  eq(m, nil, "LP is not a chain successor of LP")
  eq(why, "not_in_series", "and the reason says so")
end)

H.test("renda wins on a whiff, where a chain cannot", function()
  -- connected = 0 is the +0x39 gate. Renda is tested before it.
  local s = state({ connected = 0, pressed = press(B.LP) })
  local m = CR.decide(s)
  eq(m.kind, "renda", "renda still fires with nothing connected")

  local chain, why = CR.chain_check(state({ connected = 0,
                                            pressed = press(B.MP) }))
  eq(chain, nil, "the chain path refuses")
  eq(why, "not_connected", "on the connected gate")
end)

H.test("when BOTH could fire, renda wins -- it is tested first", function()
  -- This is the only state that discriminates the ORDER of the two checks, and
  -- the first version of this spec did not have it: every other case has one
  -- mechanic refusing for its own reasons, so swapping the order changed
  -- nothing and the perturbation passed. Here both are genuinely live.
  --
  -- Currently in LP. A DIFFERENT button (MP) was latched into +0x12E on an
  -- earlier tick and the chain timer has since run out, so the chain path sees
  -- exactly MP -- a legal successor. This tick LP is pressed again, so
  -- Renda_Check sees its own button. The ROM calls Renda_Check at 0x028E5E,
  -- before the chain path at 0x028E66, and a renda return jumps clean past it.
  local s = state({ chain_timer = 0, latch = press(B.MP),
                    pressed = press(B.LP) })
  ok(CR.renda_check(s) ~= nil, "renda would fire on its own")
  ok(CR.chain_check(s) ~= nil, "and so would the chain")
  local m = CR.decide(s)
  eq(m.kind, "renda", "renda is the one that wins")
  eq(m.bit, B.LP, "and the move is LP again, not MP")
end)

H.test("renda ignores the chain lockout at +0x1B2", function()
  local m = CR.decide(state({ disabled = 1, pressed = press(B.LP) }))
  eq(m.kind, "renda", "renda unaffected")
  local chain, why = CR.chain_check(state({ disabled = 1,
                                            pressed = press(B.MP) }))
  eq(chain, nil, "chain refused")
  eq(why, "chains_disabled", "reason")
end)

H.test("two buttons drop the chain but not the renda", function()
  local both = press(B.MP, B.HP)
  local chain, why = CR.chain_check(state({ pressed = both }))
  eq(chain, nil, "chain drops")
  eq(why, "multiple_buttons", "reason")
  eq(CR.button_count(both), 2, "the popcount saw both")

  local m = CR.decide(state({ pressed = press(B.LP, B.HP) }))
  eq(m.kind, "renda", "renda only needs its own bit set")
end)

-- ---------------------------------------------------------------------------
-- Renda's own gates
-- ---------------------------------------------------------------------------

H.test("renda is ground-only", function()
  local m, why = CR.renda_check(state({ air_state = 1, pressed = press(B.LP) }))
  eq(m, nil, "refused in the air")
  eq(why, "air_state", "reason")
end)

H.test("a frame with no renda window refuses, and falls through to chain", function()
  local m, why = CR.renda_check(state({ anim_flag = 0, pressed = press(B.LP) }))
  eq(m, nil, "refused")
  eq(why, "anim_flag", "reason")
  -- With the window shut, the same LP press produces nothing at all: LP is
  -- not a chain successor of LP either.
  local d, dwhy = CR.decide(state({ anim_flag = 0, pressed = press(B.LP) }))
  eq(d, nil, "no move")
  eq(dwhy, "not_in_series", "the chain path is what refused last")
end)

H.test("the dark-force pair must agree", function()
  local m, why = CR.renda_check(state({ dark_force_a = 1, dark_force_b = 0,
                                        pressed = press(B.LP) }))
  eq(m, nil, "refused")
  eq(why, "dark_force", "reason")
end)

-- ---------------------------------------------------------------------------
-- The magic series, as read from ROM
-- ---------------------------------------------------------------------------

H.test("the six successor masks are the magic series", function()
  eq(CR.successor_mask(0, PUNCH), 0x7600, "LP -> LK MP HP MK HK")
  eq(CR.successor_mask(0, KICK), 0x6600, "LK -> MP HP MK HK")
  eq(CR.successor_mask(2, PUNCH), 0x6400, "MP -> HP MK HK")
  eq(CR.successor_mask(2, KICK), 0x4400, "MK -> HP HK")
  eq(CR.successor_mask(4, PUNCH), 0x4000, "HP -> HK")
  eq(CR.successor_mask(4, KICK), 0x0000, "HK -> nothing")
end)

H.test("every chain steps strictly up the series", function()
  -- LP < LK < MP < MK < HP < HK, as a rank. A chain must strictly increase it.
  local rank = { [B.LP] = 1, [B.LK] = 2, [B.MP] = 3,
                 [B.MK] = 4, [B.HP] = 5, [B.HK] = 6 }
  local starts = {
    { 0, PUNCH, B.LP }, { 0, KICK, B.LK }, { 2, PUNCH, B.MP },
    { 2, KICK, B.MK }, { 4, PUNCH, B.HP }, { 4, KICK, B.HK },
  }
  local seen = 0
  for _, from in ipairs(starts) do
    local strength, group, from_bit = from[1], from[2], from[3]
    for _, to_bit in ipairs(ChainRom.CHAIN_COUNTED_BITS) do
      local m = CR.chain_check(state({ strength = strength, group = group,
                                       pressed = press(to_bit) }))
      if m then
        ok(rank[m.bit] > rank[from_bit],
           "chain from bit " .. from_bit .. " to " .. m.bit .. " must step up")
        seen = seen + 1
      end
    end
  end
  -- Non-vacuity: 5+4+3+2+1+0 = 15 legal chain edges. A model that refused
  -- everything would pass every assertion above by saying nothing.
  eq(seen, 15, "exactly 15 legal chain edges exist")
end)

H.test("HK is terminal and LP is only ever a start", function()
  local m, why = CR.chain_check(state({ strength = 4, group = KICK,
                                        pressed = press(B.HK) }))
  eq(m, nil, "HK chains into nothing")
  eq(why, "not_in_series", "reason")
end)

H.test("chain skipping is allowed -- LP straight to HK", function()
  local m = CR.chain_check(state({ pressed = press(B.HK) }))
  eq(m.kind, "chain", "kind")
  eq(m.strength, 4, "heavy")
  eq(m.group, KICK, "kick")
end)

-- ---------------------------------------------------------------------------
-- The latch
-- ---------------------------------------------------------------------------

H.test("a button latched earlier still chains once the timer expires", function()
  -- 0x027E80 ORs presses into +0x12E while +0x169 runs; 0x028E76 reads the
  -- latch whether or not the timer is still up.
  local m = CR.chain_check(state({ chain_timer = 0, pressed = 0,
                                   latch = press(B.MK) }))
  eq(m.kind, "chain", "the latch alone is enough")
  eq(m.strength, 2, "medium")
  eq(m.group, KICK, "kick")
end)

H.test("with the timer down, this tick's press is ignored", function()
  local m, why = CR.chain_check(state({ chain_timer = 0, latch = 0,
                                        pressed = press(B.MK) }))
  eq(m, nil, "refused")
  eq(why, "no_button", "the pressed word never reached d0")
end)

-- ---------------------------------------------------------------------------
-- Whole-routine gates
-- ---------------------------------------------------------------------------

H.test("the match gate and the input lock stop both mechanics", function()
  local m, why = CR.decide(state({ match_gate = 1, pressed = press(B.LP) }))
  eq(m, nil, "nothing during time-over / disarmament")
  eq(why, "match_gate", "reason")
  local n, nwhy = CR.decide(state({ input_locked = 1, pressed = press(B.LP) }))
  eq(n, nil, "nothing while inputs are locked")
  eq(nwhy, "input_locked", "reason")
end)

H.test("button_name round-trips the ROM's bit list", function()
  for name, bit in pairs(B) do
    eq(CR.button_name(bit), name, "bit " .. bit)
  end
end)
