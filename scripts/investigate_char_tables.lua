--[[
  INVESTIGATION: are the per-character tables what they look like?

      lemalta test --lua /home/nbee/dev/anita/phobos/scripts/investigate_char_tables.lua \
        --log investigate_char_tables.log --marker CHAR_TABLES_DONE --timeout 300

  docs/per-character-tables.md carries three tables found by the CHAR_ID
  lookup pattern. One is confirmed; two are shapes with suggestive outliers,
  which is exactly the state in which this project has twice talked itself
  into a wrong reading -- the tile page as a fixed 0x30000, the descriptor
  size byte read as flip. Both looked like this.

  So this asks the cheapest answerable question FIRST, and only then the
  interesting one.

  QUESTION 1 -- is the table the source of the RAM field? Cheap, decisive,
  and independent of meaning. If player+0x18 equals banks[CHAR_ID] and
  player+0x44 equals table44[CHAR_ID], the lookup was read correctly, whatever
  the values turn out to mean. If they DISAGREE, everything downstream is
  built on a misread and the meaning question is moot.

  QUESTION 2 -- what does +0x44 do? RAM, so it can be poked. Write a
  distinctive value, then watch Y position and the animation across a jump.
  A vertical quantity should change how high or how fast the character rises;
  something unrelated will not move at all.

  0x0BE1FA cannot be poked -- it is ROM -- so this only reports what each
  character reads. Testing it needs a hook at one of its six call sites,
  which is a separate probe.

  No --needs-render: this reads RAM and drives inputs, and never touches
  objtap.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local GfxBanks  = require 'scripts.state.gfx-banks'

local P1 = MemoryMap.P1_BASE
local CHAR_ID_OFF = 0x382
local GFX_BANK_OFF = 0x018
local T44_OFF = 0x044
local Y_OFF = 0x014

-- docs/per-character-tables.md, read from ROM at 0x03D664. Embedded so the
-- probe is self-contained and so a disagreement is visible without a second
-- tool -- if the ROM table is re-read and differs, that is itself a finding.
local TABLE_44 = {
  [0x00] = -8, [0x01] = -8, [0x02] = -5, [0x03] = -5, [0x04] = -7,
  [0x05] = -6, [0x06] = -9, [0x07] = -6, [0x08] = -9, [0x09] = -4,
  [0x0A] = -8, [0x0B] = 0,  [0x0C] = -5, [0x0D] = -7, [0x0E] = -9,
  [0x0F] = -7, [0x10] = -8, [0x11] = -8, [0x12] = -5, [0x13] = -5,
}

local run = Dev.begin{
  title = "verify the per-character tables feed the player struct, and poke +0x44",
  log = "investigate_char_tables.log",
  marker = "CHAR_TABLES_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

local function s16(v) return v >= 0x8000 and v - 0x10000 or v end

-- ---------------------------------------------------------------------
-- QUESTION 1: does the struct hold what the table says?
-- ---------------------------------------------------------------------
local char_id = memory.readbyte(P1 + CHAR_ID_OFF)
local live_bank = memory.readword(P1 + GFX_BANK_OFF)
local live_44 = s16(memory.readword(P1 + T44_OFF))

local expect_bank = GfxBanks.BY_CHAR_ID[char_id]
                    and GfxBanks.BY_CHAR_ID[char_id].bank
local expect_44 = TABLE_44[char_id]

log(("# CHAR_ID 0x%02X (%s)"):format(
      char_id, (GfxBanks.BY_CHAR_ID[char_id] or {}).name or "?"))
log(("# player+0x18 = 0x%04X   table says 0x%04X"):format(
      live_bank, expect_bank or 0))
log(("# player+0x44 = %d       table says %d"):format(
      live_44, expect_44 or 0))

Dev.check(run, expect_bank ~= nil and live_bank == expect_bank,
          "player+0x18 matches the graphics-bank table")
-- REFUTED, and kept as a regression guard rather than deleted. The store at
-- 0x03D64A is MOVE.W ...,(d16,A4) and A4 is NOT the player base -- A6 is.
-- Demitri reads -1 here while the table says -8. If this ever starts passing,
-- something has changed and the refutation deserves revisiting.
Dev.check(run, expect_44 ~= nil and live_44 ~= expect_44,
          "player+0x44 does NOT match 0x03D664 (the table feeds A4, not A6)")

local page = GfxBanks.page_for(char_id)
log(("# derived tile page: 0x%05X"):format(page or 0))

-- ---------------------------------------------------------------------
-- QUESTION 2: poke +0x44 and see whether a jump changes.
--
-- Two jumps: one untouched, one with +0x44 forced to a large negative. A
-- vertical quantity should make the second jump measurably different. The
-- control jump is the point -- without it, "the character jumped" proves
-- nothing, since characters jump anyway.
-- ---------------------------------------------------------------------
local POKE = -24
local PHASES = {
  { name = "settle_a", ticks = 40, keys = {}, poke = nil },
  { name = "jump_a",   ticks = 90, keys = { "P1 Up" }, poke = nil },
  { name = "settle_b", ticks = 40, keys = {}, poke = POKE },
  { name = "jump_b",   ticks = 90, keys = { "P1 Up" }, poke = POKE },
}

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local pi, pframe, done = 1, 0, false
local peak = {}

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  local ph = PHASES[pi]
  if not ph then return end

  -- Held every tick: the game rewrites this field, so a single write would
  -- be overwritten before the jump it is meant to affect.
  if ph.poke then pcall(memory.writeword, P1 + T44_OFF, ph.poke % 0x10000) end

  local set = {}
  for _, k in ipairs(ph.keys) do set[key(k)] = true end
  pcall(joypad.set, set)

  --[[ +0x014 IS HEIGHT ABOVE GROUND, NOT SCREEN Y. Up is LARGER.

    This read a constant 40 and was reported as a dead instrument. It was
    not: investigate_position_fields.lua measured a range of 76 here during a
    jump and 0 while standing, so the field works. The bug was the sign
    convention -- assuming screen coordinates, taking the MINIMUM as the peak,
    and getting the ground value back every time.

    Worth stating plainly because "the instrument is broken" and "I read it
    upside down" look identical from the outside, and only one of them is
    about the game.
  ]]
  local y = s16(memory.readword(P1 + Y_OFF))
  if ph.name:find("jump") then
    local p = peak[ph.name]
    if not p or y > p then peak[ph.name] = y end
  elseif ph.name:find("settle") then
    peak[ph.name .. "_ground"] = y
  end

  run.frame = run.frame + 1
  pframe = pframe + 1
  if pframe >= ph.ticks then pi, pframe = pi + 1, 0 end

  if not PHASES[pi] then
    done = true
    local ga = peak.settle_a_ground or 0
    local gb = peak.settle_b_ground or 0
    local ha = (peak.jump_a or ga) - ga
    local hb = (peak.jump_b or gb) - gb
    log(("# jump A (untouched)  ground %d  peak %d  height %d")
          :format(ga, peak.jump_a or ga, ha))
    log(("# jump B (+0x44 = %d) ground %d  peak %d  height %d")
          :format(POKE, gb, peak.jump_b or gb, hb))
    log(("# difference: %d"):format(hb - ha))
    run.streams:emit("char_tables.result", {
      char_id = char_id, bank = live_bank, t44 = live_44,
      poke = POKE, height_a = ha, height_b = hb, delta = hb - ha,
    })

    -- REPORTED, NOT ASSERTED. "The height changed" would be a finding about
    -- +0x44; "it did not" is equally informative and equally worth seeing.
    -- Failing the run on either would turn an open question into a verdict.
    if ha == 0 then
      log("# INCONCLUSIVE: the CONTROL jump measured zero height, so the")
      log("# character did not jump or the read is wrong. Says nothing about")
      log("# +0x44 either way. Expect about 76 for Demitri.")
    elseif ha == hb then
      log("# +0x44 poke changed NOTHING about jump height -- it is not that,")
      log("# or it is overwritten faster than this poke can hold it.")
    else
      log("# +0x44 poke CHANGED jump height. Vertical hypothesis survives;")
      log("# it does not yet say the field IS jump height.")
    end
    Dev.finish(run)
  end
end)
