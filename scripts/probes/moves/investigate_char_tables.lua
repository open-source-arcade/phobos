--[[
  INVESTIGATION: are the per-character tables what they look like?

      lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/moves/investigate_char_tables.lua \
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

  QUESTION 2 -- what does +0x44 do? AMENDED after the field scan.

  The first version poked it. That was the wrong experiment:
  investigate_position_fields.lua measured +0x044 moving by 15 during a jump
  and 0 while standing, which means the GAME WRITES IT. Forcing a value the
  game overwrites every tick tests almost nothing, and a null result would
  have said more about the poke than the field.

  A field the game writes is an OUTPUT, so the question is what it is an
  output OF. This records +0x044 and Y together through a jump and reports
  the relationship: whether it leads Y, tracks it, or is unrelated. A
  velocity leads position and reverses sign at the apex; a copy tracks it
  exactly; something unrelated does neither.

  0x0BE1FA cannot be poked -- it is ROM -- so this only reports what each
  character reads. Testing it needs a hook at one of its six call sites,
  which is a separate probe.

  No --needs-render: this reads RAM and drives inputs, and never touches
  objtap.

  $CHAR_TABLES_CHAR PICKS THE SAVESTATE, and its value is spliced straight
  into "../dev-scripts/savestates/vsavj_p1_<value>.fs". So the accepted
  values are the savestate slugs that exist on disk, and nothing else:

    anakaris  aulbath  bishamon  bulleta  demitri  felicia  gallon  jedah
    leilei  lilith  morrigan  qbee  sasquatch  victor  zabel

  Unset means demitri. A cast sweep here is FIFTEEN runs, not seventeen:
  Shadow and Oboro Bishamon are reached through CSS flags rather than a
  roster slot (docs/handoff-wakeup-visualizer.md) and have no savestate.
  A misspelt value is not silent -- Dev.begin fails the run with
  "savestate '<file>' not found; tried: ..." and stops before measuring.

  THE OLD CROSS-CHARACTER RESULT FROM THIS PROBE IS VOID. Do not trust a
  sweep found in the git history. savestate.load() silently loaded NOTHING
  for any path other than the one already active: FBNeo chdir()s to the
  script's own directory, "../dev-scripts/savestates/" therefore resolved
  against fbneo-rr/, and that directory had no savestates/ subdirectory at
  all -- while the Lua binding swallowed the failure, so pcall reported
  success every time. Every character reported CHAR_ID 0x01 (Demitri) with
  identical +0x44 readings. Root-caused and fixed; the writeup is in
  docs/move-record-handoff.md under "Infrastructure: read this before
  running anything", and it names THIS probe's per-character sweep as the
  one void cross-character claim in the history. Re-verified after the fix:
  CHAR_TABLES_CHAR=morrigan reports P1=Morrigan (MO), CHAR_ID 0x05.
  [MEASURED]

  Two log lines are the guard against that ever passing quietly again, and
  they are the FIRST thing to read in any run:

    # loading savestate: <path>
    # derived precondition from filename: P1 must be <Character>

  Dev.begin derives the character precondition from the savestate filename,
  so a load that lands the wrong character now ABORTS the run rather than
  measuring Demitri under someone else's name.

  EXPECT [OPEN] -- no committed log sits beside this probe, so the pass
  condition below is structural. Three Dev.check calls, in this order, and
  no early-exit failure branch:

    1. player+0x18 matches the graphics-bank table
    2. player+0x44 at REST differs from the table
    3. the character actually jumped (height N)

  A healthy run is therefore SUMMARY: 3 passed, 0 failed.

  CHECK 3 IS THE NON-VACUITY CHECK and is the only one that carries weight.
  Without a real jump every number the analysis block prints is the standing
  value, and a standing run reads exactly like a result -- which is the
  failure this probe was rewritten to stop. `height > 10` is the whole
  control.

  CHECK 2 IS NEARLY UNFALSIFIABLE and must not be quoted as evidence. Every
  table entry lies in -9..0 while the field reads -1 at rest, so it passes
  for all fifteen characters by arithmetic. It records only that the at-rest
  comparison -- the thing that produced a premature refutation -- is not the
  test.

  THE FINDING IS IN THE LOG BODY, NOT THE SUMMARY. Nothing about +0x044 is
  asserted; it is reported. For Demitri, docs/per-character-tables.md records
  ground Y 40, peak Y 116, jump height 76, Y reversing at the apex, and
  +0x044 ranging -1..-8, where -8 is exactly Demitri's table entry.
  [MEASURED] So a Demitri run should print:

    # ground Y 40   peak Y 116   jump height 76
    # Y reversed direction at the apex: true
    # +0x044 over the jump: min -8  max -1  (table says -8)
    # +0x044 REACHES the table value during the jump.

  FAIL LOOKS LIKE: "the character actually jumped (height 0)", or a height
  in single digits -- the inputs never reached the game and every line above
  is the standing value. Also failing: "ground Y 40  peak Y 40", "apex:
  false", or "min -1  max -1" (the field never moved). And the quiet one:
  the log naming a character other than the one in $CHAR_TABLES_CHAR, which
  is the savestate bug returned and makes the run's numbers belong to
  whoever was already loaded.

  THE SWEEP IS THE POINT, AND Q-BEE DECIDES IT. One character reaching its
  own value is weak -- these are small negative numbers over a small range.
  Q-Bee's entry is 0 while every other character's is negative, so `min 0`
  on a qbee run is the single most informative result available here. Read
  it carefully, though: Q-Bee HOVERS when up is held and no other character
  does (CLAUDE.md), so holding "P1 Up" for 90 ticks is not the same
  experiment on her, and the `height > 10` control was tuned to everyone
  else's arc. Treat a qbee run as needing its own reading of the shape, not
  as one more row in the table.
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
  title = "verify the per-character tables feed the player struct, and watch +0x44 over a jump",
  log = "investigate_char_tables.log",
  marker = "CHAR_TABLES_DONE",
  -- $CHAR_TABLES_CHAR picks the savestate, so the SAME probe can be run
  -- across characters. That sweep is the decisive test: one character
  -- reaching its own table value could be coincidence -- -8 is a small
  -- number and the field ranges over small numbers -- but several characters
  -- each reaching THEIR OWN different value cannot be.
  savestate = "../dev-scripts/savestates/vsavj_p1_"
              .. (os.getenv("CHAR_TABLES_CHAR") or "demitri") .. ".fs",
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
-- The AT-REST value is not the table value, and comparing them at rest is
-- what produced a premature refutation. It is -1 here while the table says
-- -8 -- but during a jump the field reaches -8 exactly. So this assertion
-- says only what it can: the idle value differs. Whether the table feeds the
-- field is decided in the jump section below, across characters.
Dev.check(run, expect_44 ~= nil and live_44 ~= expect_44,
          "player+0x44 at REST differs from the table (it is not the idle value)")

local page = GfxBanks.page_for(char_id)
log(("# derived tile page: 0x%05X"):format(page or 0))

-- ---------------------------------------------------------------------
-- QUESTION 2: what is +0x44 an output OF?
--
-- One jump, recorded per tick. The character jumping at all is the control:
-- without it nothing below means anything, which is the check the poking
-- version lacked. Y is HEIGHT ABOVE GROUND here -- up is larger -- so the
-- peak is the maximum. Reading that backwards is what made the first attempt
-- look like a dead instrument.
-- ---------------------------------------------------------------------
local PHASES = {
  { name = "settle", ticks = 40, keys = {} },
  { name = "jump",   ticks = 90, keys = { "P1 Up" } },
}

-- Per-tick series through the jump, so the SHAPE is visible rather than just
-- a summary. A summary cannot distinguish "leads Y" from "tracks Y".
local series = {}

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local pi, pframe, done = 1, 0, false
local peak = {}

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  local ph = PHASES[pi]
  if not ph then return end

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
  local v44 = s16(memory.readword(P1 + T44_OFF))
  if ph.name == "jump" then
    local p = peak.jump
    if not p or y > p then peak.jump = y end
    series[#series + 1] = { y = y, v44 = v44 }
  elseif ph.name == "settle" then
    peak.ground = y
    peak.ground44 = v44
  end

  run.frame = run.frame + 1
  pframe = pframe + 1
  if pframe >= ph.ticks then pi, pframe = pi + 1, 0 end

  if not PHASES[pi] then
    done = true
    local ground = peak.ground or 0
    local height = (peak.jump or ground) - ground
    log(("# ground Y %d   peak Y %d   jump height %d")
          :format(ground, peak.jump or ground, height))
    log(("# +0x044 on the ground: %d"):format(peak.ground44 or 0))

    -- The control first. Without a real jump nothing below means anything,
    -- and this is the check the earlier version lacked.
    Dev.check(run, height > 10,
              ("the character actually jumped (height %d)"):format(height))

    if height > 10 and #series > 4 then
      -- Does +0x044 change when Y does? Correlate the per-tick DELTAS: a
      -- velocity moves when position moves, a constant does not, and
      -- something unrelated moves at different times.
      local both, y_only, v_only, apex_flip = 0, 0, 0, false
      local prev = series[1]
      local last_dy = 0
      for i = 2, #series do
        local dy = series[i].y - prev.y
        local dv = series[i].v44 - prev.v44
        if dy ~= 0 and dv ~= 0 then both = both + 1
        elseif dy ~= 0 then y_only = y_only + 1
        elseif dv ~= 0 then v_only = v_only + 1 end
        if last_dy > 0 and dy < 0 then apex_flip = true end
        if dy ~= 0 then last_dy = dy end
        prev = series[i]
      end
      log(("# ticks where BOTH moved: %d   only Y: %d   only +0x044: %d")
            :format(both, y_only, v_only))
      log(("# Y reversed direction at the apex: %s"):format(tostring(apex_flip)))
      -- The MINIMUM matters, not the endpoints: the table values are all
      -- negative, so if the table feeds this field the low-water mark is
      -- where it shows.
      local lo, hi = series[1].v44, series[1].v44
      for _, s in ipairs(series) do
        if s.v44 < lo then lo = s.v44 end
        if s.v44 > hi then hi = s.v44 end
      end
      log(("# +0x044 over the jump: min %d  max %d  (table says %d)")
            :format(lo, hi, expect_44 or 0))

      --[[ THE REAL TEST, and the reason the earlier refutation was wrong.

        player+0x44 reads -1 at REST, which is not the table value, and that
        is what the first run compared. But during a jump it reaches -8 --
        exactly Demitri's entry. So the table is not the idle value; it
        appears when the character jumps.

        One character hitting its own value proves little: these are small
        numbers over a small range. Run this across characters with
        $CHAR_TABLES_CHAR and the coincidence story dies quickly -- Q-Bee is
        the case that settles it, since her entry is 0 while every other
        character's is negative.
      ]]
      if expect_44 and lo == expect_44 then
        log("# +0x044 REACHES the table value during the jump.")
        log("# Sweep other characters before believing it -- Q-Bee (0) decides.")
      elseif expect_44 then
        log(("# +0x044 never reaches the table value %d during the jump.")
              :format(expect_44))
      end

      -- REPORTED, NOT ASSERTED -- the shape is the finding, and any of these
      -- outcomes is worth knowing.
      if both > 0 and y_only == 0 and v_only == 0 then
        log("# +0x044 moves EXACTLY when Y does -- derived from, or driving, it.")
      elseif both == 0 then
        log("# +0x044 never moves on the same tick as Y -- unrelated to height.")
      else
        log("# +0x044 and Y move partly together -- neither a copy nor unrelated.")
      end
      run.streams:emit("char_tables.jump", {
        char_id = char_id, height = height, ground = ground,
        both = both, y_only = y_only, v_only = v_only, series = series,
      })
    end

    Dev.finish(run)
  end
end)
