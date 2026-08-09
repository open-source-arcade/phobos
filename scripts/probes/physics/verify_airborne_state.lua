--[[
  Confirm the airborne decode live: AIR_STATE (+0x038) is the airborne byte,
  `~= 0` is the predicate, and the rule is the same for every character --
  including the two the ROM says are special for different reasons.

  scripts/state/airborne.lua is a pure ROM decode. It claims six things this
  probe re-measures against the running game, on as much of the cast as the
  savestate library holds:

    1. grounded and neutral   -> +0x038 == 0 on every tick
    2. a jump                 -> +0x038 becomes 1 (NOT 2, NOT 0xFF) and
                                 returns to 0 by the end of the rollout
    3. Anakaris               -> the same 1, from his OWN machine (0x0267CC),
                                 because 0x022A0E vectors CHAR_ID 6 away from
                                 the shared one at 0x022A48
    4. Q-Bee's Float          -> on every tick where LANDED_STATE (+0x007) is
                                 0x10, +0x038 is still NON-ZERO. This is the
                                 headline check: `LANDED_STATE == 2` reports
                                 FALSE on exactly those ticks and +0x038 does
                                 not, because the Float arm (0x022DDA) never
                                 writes it
    5. the invariant          -> never +0x038 ~= 0 while ACTION_SUB_STATE
                                 (+0x006) is 0, i.e. while the NEUTRAL GROUND
                                 machine (0x02260C) is the one running. The
                                 sub-state dispatch is `move.b $06(A6),d0` at
                                 0x0225C4 into the table at 0x0225EE, arm 0
                                 ground and arm 6 air
    6. the value census       -> every value observed anywhere is one of
                                 {0, 1, 2, 0xFF}. A fifth value is a REAL
                                 FINDING, not a failure of the apparatus:
                                 44 per-character writers are register-fed or
                                 table-fed and were never read (0x03EB68 copies
                                 ANIM_FRAME_MARK into this byte; 0x044648
                                 writes it from a ROM table)

  WHY THIS IS WORTH A LIVE RUN. The decode argues GLOBALITY by construction --
  Anakaris's separate machine re-implements the same convention, and the Float
  arm provably never touches the byte. That is a claim about fifteen
  characters made by reading two routines. Check 4 is the one that would have
  caught the trap this whole module exists to avoid, and check 5 is the one
  that would catch a landing path that forgets to clear the byte.

  THE LAUNCH LANE (0xFF) IS DELIBERATELY NOT A HARD FAIL. Observing 0xFF needs
  a player to be HIT into the air, which needs an attack to land -- and a probe
  whose input never reaches the machine reports zero of everything and passes
  every check by never running one (CLAUDE.md's `"hp P2"` case: 180 frames,
  zero exchanges, joypad pressed nothing). So 0xFF is reported as OBSERVED or
  NOT OBSERVED and does not count toward the pass. If you want it asserted,
  drive it from a probe that demonstrably lands its hits
  (scripts/probes/*/verify_defender_lanes.lua) rather than loosening this one.

  SAMPLING. spec.rollout collects once per FRAME, and a frame is one to two
  logic ticks (docs/harness.md §4). That is fine HERE and would not be
  elsewhere: every assertion below is about which VALUES a byte takes and
  which values CO-OCCUR on one row, not about how many ticks it holds one. No
  duration is claimed anywhere in this probe, deliberately -- in particular
  "airborne ticks" is a non-vacuity COUNT, never a jump length.

    lemalta test vsavj --alongside \
      --lua scripts/probes/physics/verify_airborne_state.lua \
      --log verify_airborne_state.log --marker AIRBORNE_STATE_DONE --timeout 500

  Output lands beside the script:
  scripts/probes/physics/verify_airborne_state.log

  RUN 2026-08-07: `SUMMARY: 6 passed, 1 failed`, and the decode came through
  clean -- 784 airborne ticks across 15 characters, every observed value had a
  decoded writer, the ground-machine invariant had zero violations, and the
  Q-Bee Float claim held 20 of 20. THE ONE FAILURE WAS THIS PROBE, NOT THE
  GAME, and how it was misread is worth more than the fix:

    `land=1` for 14 characters, `land=0` for one. The obvious reading is "the
    take ended before they landed" -- and it is WRONG, because the single
    character that DID report a landing was Q-BEE, who stays airborne the
    LONGEST. That inversion is the tell.

    The arithmetic settles it. Under "the window was too short" everyone flies
    from the end of prejump to the last row, so airborne would be 60 - 4 = 56
    for all of them. Measured was 51-53 for thirteen. Under "up is held for all
    60 steps, so they jump AGAIN the tick they land" the trace is prejump 4 ->
    airborne ~42 -> land -> prejump 4 -> airborne ~9, i.e. ~8-9 grounded rows
    in TWO runs and ~51 airborne. That is what was measured, and it makes
    Q-Bee's `land=0` the one case whose Float-extended jump filled the window
    so no second takeoff completed.

    So every character landed. `land` read the LAST ROW of a REPEATING cycle
    and reported its phase, not an end state -- an instrument answering a
    different question from the one it was named for. The check has been
    replaced with a walk for a full 0 -> airborne -> 0 ROUND TRIP anywhere in
    the trace, which is the rule the ROM actually states (set at 0x022A48,
    cleared at 0x022A7C), and `rises`/`falls` are now logged so the repeating
    cycle is visible instead of having to be inferred from a total.

    The input was deliberately NOT changed, so this run is a controlled
    reproduction of the failing one. `rises` is the discriminator: 2 for a
    character who re-jumped, 1 for one who did not. If every character comes
    back `rises=1` then the re-jump reading is wrong too, the window really is
    short, and the honest fix is a longer rollout -- not this check.

  WHAT IS [MEASURED] AND WHAT IS STILL ONLY [ROM]. The 2026-08-07 run observed
  values 0 and 1 ONLY. So:

    [MEASURED] `~= 0` as the predicate, over 784 airborne ticks, whole cast
    [MEASURED] Q-Bee's Float leaving AIR_STATE non-zero (20/20, and the
               three-direction lane below widens that sample)
    [MEASURED] the ground-machine invariant, 0 violations
    [ROM only] 0xFF and `Airborne.is_launched()` -- the launch lane needs a
               landed hit and has NEVER been observed. The 39 `move.b #0xFF`
               sites and the `bpl` at 0x029210 rest on the image alone.
    [ROM only] Lilith's 2 -- also never observed; it needs whichever of her
               moves enters air via 0x04EB42, which is still [OPEN].

  Do not let the confirmed lanes lend their confidence to those two.

  PASS looks like, exactly:

    * `# 20 catalogued savestates` FIRST. If it says 0, stop reading: the
      savestate library did not resolve and every per-character number below
      is absent rather than wrong. That was a real failure on 2026-08-08 --
      the library resolved relative to the process cwd, which FBNeo had
      already moved to this script's own folder, so a headless run catalogued
      nothing. Fixed in fbneo-rr savestate_panel.cpp autoResolveDir(), which
      now anchors to fbnCWD; `savestate.library_dir()` prints where it looked.
    * one line per character, of the form
      `# 0x01 Demitri    ground=0 jump=1 trip=yes rises=2 falls=1 air_ticks=51  OK`
      -- `jump=1` is the decoded takeoff mark and the only value expected, and
      `trip=yes` is the round trip. `rises=2` is EXPECTED, not a problem: up is
      held, so they take off again on the landing tick
    * ANAKARIS IS THE ONE EXCEPTION AND HIS LINE LOOKS DIFFERENT:
      `# 0x06 Anakaris    ground=0 jump=1 trip=yes rises=2 falls=1 air_ticks=146 OK`
      -- ~146, not ~51, because his rollout is 150 rows and everyone else's is
      60. Holding up is not a jump for him: 0x022A0E vectors CHAR_ID 6 to
      0x0267CC, whose phase 0 arms a Float timer of 0x77 = 119 ticks
      (0x0267D8). At 60 rows he reported `trip=NO rises=1 falls=0
      air_ticks=58`, and at 100 rows `air_ticks=98` -- airborne tracking the
      window exactly, which is a state outlasting its window rather than a
      long jump, so widening on a hunch would never have terminated. 150 is
      119 plus margin, taken from the ROM. His MISMATCH at 60 was never
      evidence against the AIR_STATE decode: he WAS airborne on all 58 rows
      and the byte said so.
    * `# qbee: dir 8  float_run=24  float_ticks=24  air_nonzero=24/24` for each
      of dirs 7/8/9, then `# qbee: 3 of 3 directions entered Float, N Float
      ticks total`. The run lengths should fall in {16, 24, 32}; they are
      REPORTED, not asserted, because which direction yields which variant
      depends on facing and X velocity
    * `# float: LANDED_STATE 0x10 seen on <n> ticks, AIR_STATE non-zero on
      <n> of them` with the two numbers EQUAL, or `float: NOT OBSERVED`
    * `# launch: 0xFF observed on <n> ticks` or `launch: NOT OBSERVED`
      (informational either way -- see above)
    * `# census: values observed = 0, 1` (plus 2 and/or 0xFF if those lanes
      fired) and nothing else
    * `# invariant: 0 rows with AIR_STATE ~= 0 while ACTION_SUB_STATE == 0`
    * `# airborne observed on <n> ticks across <m> characters` -- the
      non-vacuity line, and both numbers must be well above zero
    * `# 15 of 15 characters follow the shared airborne rule`, then
      `SUMMARY: 9 passed, 0 failed` -- measured twice, identically, 2026-08-08

  A WRONG result is recognisable as one:

    * `jump=0` for any character means the jump input never reached the
      machine. Told apart from a real finding by the non-vacuity line: if NO
      character reports jump=1, it is the apparatus, not the game.
    * `jump=0xFF` or `jump=2` for a character other than Lilith would mean the
      takeoff mark is not 1 there -- a real finding, and the most interesting
      outcome this probe has. Lilith reaching 2 on some move is EXPECTED
      (0x04EB42) but not on a plain vertical jump.
    * `trip=NO` with `rises=1, falls=0` means the byte went up and never came
      down inside the window -- either the rollout is too short for that
      character's jump or 0x022A7C was not reached. `trip=NO` with `falls>=1`
      would be stranger still: a fall with no preceding airborne row, which
      means the savestate started mid-air and `roll` should have refused it.
    * `rises=0` for a character means the jump input never reached the machine
      for them specifically -- apparatus, not game, and told apart from a real
      finding by whether OTHER characters report rises>=1.
    * `qbee: air_nonzero` less than `float_ticks` is the Q-Bee trap firing for
      real, on a wider sample than the first run's single variant.
    * the two float numbers DIFFERING is the Q-Bee trap firing for real:
      LANDED_STATE reached 0x10 while AIR_STATE was 0, which would mean Float
      is NOT covered by this predicate and the lane design has to change.
    * a non-zero invariant count names the rows; each is a landing path that
      leaves +0x038 set, and THAT path is the finding.
    * `census` containing anything outside {0, 1, 2, 0xFF} is a new value.
      Report the character and the tick; do not widen airborne.lua's MARK
      table until a writer has been found in the ROM for it.
    * fewer than 6 characters measured fails the non-vacuity check outright.

  Characters with no savestate are skipped with a reason. Hidden slots
  (0x0B Random Select, 0x12 Dark Gallon, 0x18 Oboro) are skipped and must
  never block the sweep.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Airborne  = require 'scripts.state.airborne'
local QBeeFloat = require 'scripts.state.qbee-float'
local CHARS     = require 'scripts.utilities.game_memory'

local run = Dev.begin{
  title = "AIR_STATE is the airborne byte, ~= 0, and survives Q-Bee's Float",
  log = "verify_airborne_state.log", marker = "AIRBORNE_STATE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

if type(spec) ~= "table" or type(spec.rollout) ~= "function"
   or type(savestate.library_load) ~= "function" then
  Dev.check(run, false, "spec.rollout and savestate.library_load are both present")
  Dev.finish(run) return
end

local P  = MemoryMap.Player
local P1 = MemoryMap.P1_BASE

-- Watch order is referenced by index below; keep the two in step.
local WATCH = {
  { addr = P1 + P.AIR_STATE,        size = 1 },  -- [1]
  { addr = P1 + P.LANDED_STATE,     size = 1 },  -- [2]
  { addr = P1 + P.ACTION_SUB_STATE, size = 1 },  -- [3]
}
local AIR, LANDED, SUBSTATE = 1, 2, 3

-- A plan MUST be exactly `steps` rows: past the end nothing is staged and
-- LIVE input applies for the rest of the rollout (docs/harness.md §4), which
-- is a rollout that completes and reports numbers that mean nothing.
local function plan(steps, fn)
  local rows = {}
  for i = 1, steps do
    local dir, buttons = fn(i)
    rows[i] = { p1 = { dir = dir, buttons = buttons or {} } }
  end
  return rows
end

local function roll(steps, fn)
  if memory.readbyte(P1 + P.AIR_STATE) ~= 0 then
    return nil, "not grounded at the start (airborne savestate)"
  end
  local r = spec.rollout{ steps = steps, watch = WATCH, inputs = plan(steps, fn) }
  if not r.restored then return nil, "rollout did not restore" end
  return r
end

-- Totals that make the run non-vacuous. A probe that pressed nothing reports
-- zero here and every per-character check would otherwise still "pass".
local census        = {}   -- value -> count, across every row of every rollout
local air_ticks     = 0
local chars_airborne = 0
local float_ticks   = 0    -- rows with LANDED_STATE == 0x10 (Float)
local float_covered = 0    -- ...of which AIR_STATE was non-zero
local launch_ticks  = 0    -- rows with AIR_STATE negative (a hit launch)
local invariant_bad = {}   -- rows with AIR_STATE ~= 0 while sub-state is 0
local rejumped      = 0    -- characters whose trace shows a SECOND takeoff
local qbee_float    = {}   -- Q-Bee only: Float ticks per jump direction

local function absorb(r, id, name)
  if not r then return 0 end
  local n = 0
  for i = 1, #r.rows do
    local a, l, s = r.rows[i][AIR], r.rows[i][LANDED], r.rows[i][SUBSTATE]
    census[a] = (census[a] or 0) + 1
    if Airborne.is_airborne(a) then n = n + 1 end
    if Airborne.is_launched(a) then launch_ticks = launch_ticks + 1 end
    if l == QBeeFloat.LANDED_STATE_FLOAT then
      float_ticks = float_ticks + 1
      if Airborne.is_airborne(a) then float_covered = float_covered + 1 end
    end
    if Airborne.contradiction(a, s) then
      invariant_bad[#invariant_bad + 1] =
        ("0x%02X %s row %d: AIR_STATE=%#04x while ACTION_SUB_STATE=0"):format(
          id, name, i, a)
    end
  end
  return n
end

-- The set of values a watched byte took, and the value it settles on.
local function values(r, idx, from)
  local seen, last = {}, nil
  for i = (from or 1), #r.rows do
    local v = r.rows[i][idx]
    seen[v] = (seen[v] or 0) + 1
    last = v
  end
  return last, seen
end

local lib = savestate.library()
log(("# %d catalogued savestates"):format(#lib))

local measured, conforming = 0, 0

for _, e in ipairs(lib) do
  if e.p1 and e.p1 ~= "" then
    local ok, why = savestate.library_load(e.file)
    if not ok then
      log(("# %-24s SKIP: %s"):format(e.file, tostring(why)))
    else
      for _ = 1, 4 do emu.frameadvance() end

      local id   = memory.readbyte(P1 + P.CHAR_ID)
      local name = CHARS.character_names[id] or e.p1

      -- 1. GROUNDED AND NEUTRAL -------------------------------------------
      local rn, err = roll(20, function() return 5 end)
      if not rn then
        log(("# 0x%02X %-11s NO RESULT: %s"):format(id, name, tostring(err)))
      else
        local _, ground_seen = values(rn, AIR)
        absorb(rn, id, name)
        local ground_ok = (ground_seen[0] ~= nil)
        for v in pairs(ground_seen) do
          if v ~= 0 then ground_ok = false end
        end

        -- 2/3/4. JUMP, HOLDING UP so Q-Bee's Float can be entered ---------
        -- Up is held for the whole rollout: Float is entered on the single
        -- tick a jump crosses its apex with up held (qbee-float.lua), so a
        -- tap would miss it on the one character it matters for.
        --
        -- HOLDING UP ALSO MEANS THEY JUMP AGAIN THE TICK THEY LAND, which is
        -- the whole reason this block counts TRANSITIONS instead of reading
        -- the last row. See the header's note on the 2026-08-07 failure.
        -- ANAKARIS NEEDS A LONGER WINDOW, AND THE LENGTH COMES FROM THE ROM.
        --
        -- At 60 rows he alone reported `trip=NO rises=1 falls=0
        -- air_ticks=58`; widening to 100 gave `air_ticks=98`, still no
        -- landing. Airborne tracking the window exactly (58/60, 98/100) is
        -- not a long jump -- it is a state that outlasts whatever window it
        -- is given, so widening on a hunch would never have terminated.
        --
        -- The reason is that holding up does not MEAN "jump" for him.
        -- docs/qbee-float-decoded.md: 0x022A0E vectors CHAR_ID 6 out of the
        -- shared airborne machine to 0x0267CC, and "Anakaris does not have a
        -- Neutral Jump, and pressing Up will place him in a Float". His
        -- phase 0 at 0x0267D8 arms the Float timer:
        --
        --   0267D8  move.b  #$77,$152(A6)   ; Anakaris Float-State Timer
        --
        -- 0x77 = 119 ticks. The rollout holds up for its whole length (Q-Bee's
        -- Float needs that), so for Anakaris the window has to outlast 119
        -- ticks or the round trip is unobservable BY CONSTRUCTION. 150 rows is
        -- that number plus margin, taken from the ROM rather than tuned until
        -- the check went green.
        --
        -- His MISMATCH was never evidence against the AIR_STATE decode. He was
        -- airborne on every one of those rows and the byte said so; the probe
        -- was asking a character with no neutral jump to complete one.
        local steps = (id == 0x06) and 150 or 60
        local ra = roll(steps, function() return 8 end)
        local peak, air_n = nil, 0
        local rises, falls, round_trip = 0, 0, false
        if ra then
          air_n = absorb(ra, id, name)
          -- the takeoff mark is the first non-zero value in the rollout
          for i = 1, #ra.rows do
            local a = ra.rows[i][AIR]
            if Airborne.is_airborne(a) then peak = a break end
          end
          -- The RULE is a full round trip: grounded, then airborne, then
          -- grounded again -- set at takeoff (0x022A48) and cleared by the
          -- ground test (0x022A7C). Walk the trace for it rather than
          -- sampling one row, because with up held the cycle REPEATS and any
          -- single row is a phase sample of a repeating signal.
          local seen_air, prev = false, nil
          for i = 1, #ra.rows do
            local air = Airborne.is_airborne(ra.rows[i][AIR])
            if prev ~= nil and air ~= prev then
              if air then rises = rises + 1
              else falls = falls + 1; if seen_air then round_trip = true end end
            end
            if air then seen_air = true end
            prev = air
          end
          air_ticks = air_ticks + air_n
          if air_n > 0 then chars_airborne = chars_airborne + 1 end
          if rises >= 2 then rejumped = rejumped + 1 end
        end

        measured = measured + 1
        local jump_ok = (peak == Airborne.MARK.JUMPED)
        local all_ok  = ground_ok and jump_ok and round_trip
        if all_ok then conforming = conforming + 1 end

        log(("# 0x%02X %-11s ground=%s jump=%s trip=%s rises=%d falls=%d air_ticks=%-3d %s"):format(
          id, name,
          ground_ok and "0" or "NOT-0",
          peak and ("%d"):format(peak) or "none",
          round_trip and "yes" or "NO",
          rises, falls, air_n,
          all_ok and "OK" or "MISMATCH"))

        -- 4b. Q-BEE, HARDER. The user's caution is that she "genuinely has
        -- strange mechanics", and one plain up-jump exercised ONE of her
        -- three Float variants for 20 ticks. There are three, with decoded
        -- durations 24 neutral / 32 forward / 16 back (qbee-float.lua's
        -- DURATION_TICKS, the 3-byte table at 0x027498), selected by X
        -- VELOCITY and FACING rather than by the direction held -- so this
        -- drives all three jump directions and reports the run LENGTHS it
        -- sees without asserting which direction maps to which variant.
        -- That mapping is qbee-float.lua's business and depends on facing;
        -- claiming it here from three samples would be inventing a fact.
        if id == QBeeFloat.CHAR_ID then
          for _, dir in ipairs({ 7, 8, 9 }) do
            local rq = roll(70, function() return dir end)
            if not rq then
              qbee_float[#qbee_float + 1] = { dir = dir, err = true }
            else
              absorb(rq, id, name)
              -- longest contiguous run of LANDED_STATE == 0x10, and whether
              -- AIR_STATE was non-zero on every one of those rows
              local best, cur, ticks, covered = 0, 0, 0, 0
              for i = 1, #rq.rows do
                if rq.rows[i][LANDED] == QBeeFloat.LANDED_STATE_FLOAT then
                  cur = cur + 1; ticks = ticks + 1
                  if best < cur then best = cur end
                  if Airborne.is_airborne(rq.rows[i][AIR]) then
                    covered = covered + 1
                  end
                else
                  cur = 0
                end
              end
              qbee_float[#qbee_float + 1] =
                { dir = dir, run = best, ticks = ticks, covered = covered }
            end
          end
        end
      end
    end
  end
end

-- ---------------------------------------------------------------------
-- Non-vacuity FIRST. Zero airborne ticks passes every check above by
-- saying nothing, and that is exactly what a probe pressing nothing looks
-- like -- so this gates the interpretation of everything below it.
-- ---------------------------------------------------------------------
log(("# airborne observed on %d ticks across %d characters"):format(
  air_ticks, chars_airborne))
Dev.check(run, air_ticks > 0,
  "non-vacuity: at least one airborne tick was observed anywhere")
Dev.check(run, chars_airborne >= 6,
  ("non-vacuity: at least 6 characters got airborne (got %d)"):format(chars_airborne))
Dev.check(run, measured >= 6,
  ("non-vacuity: at least 6 characters measured (got %d)"):format(measured))

-- The value census, and any value the decode has no writer for.
local seen_list, unknown = {}, {}
for v in pairs(census) do seen_list[#seen_list + 1] = v end
table.sort(seen_list)
for _, v in ipairs(seen_list) do
  if Airborne.kind(v) == Airborne.KIND.unknown then unknown[#unknown + 1] = v end
end
local pretty = {}
for _, v in ipairs(seen_list) do
  pretty[#pretty + 1] = ("%#04x(%s x%d)"):format(v, Airborne.kind(v), census[v])
end
log("# census: values observed = " .. table.concat(pretty, ", "))
Dev.check(run, #unknown == 0,
  ("census: every observed value has a decoded writer (%d undecoded)"):format(#unknown))

-- Q-Bee, exercised across all three jump directions.
if #qbee_float > 0 then
  local dirs_with_float, qb_ticks, qb_covered = 0, 0, 0
  for _, e in ipairs(qbee_float) do
    if e.err then
      log(("# qbee: dir %d NO RESULT (rollout refused)"):format(e.dir))
    else
      log(("# qbee: dir %d  float_run=%-3d float_ticks=%-3d air_nonzero=%d/%d")
        :format(e.dir, e.run, e.ticks, e.covered, e.ticks))
      if e.ticks > 0 then dirs_with_float = dirs_with_float + 1 end
      qb_ticks, qb_covered = qb_ticks + e.ticks, qb_covered + e.covered
    end
  end
  log(("# qbee: %d of 3 directions entered Float, %d Float ticks total"):format(
    dirs_with_float, qb_ticks))
  log("#   decoded variant durations are 24 neutral / 32 forward / 16 back "
      .. "(qbee-float.lua DURATION_TICKS, ROM table 0x027498)")
  Dev.check(run, dirs_with_float >= 2,
    ("qbee non-vacuity: Float entered from at least 2 of 3 directions (got %d)")
      :format(dirs_with_float))
  Dev.check(run, qb_ticks > 0 and qb_covered == qb_ticks,
    "qbee: AIR_STATE non-zero on EVERY Float tick, all three directions")
end

-- The Q-Bee Float lane -- the reason this byte is preferred to LANDED_STATE.
if float_ticks == 0 then
  log("# float: NOT OBSERVED (no rollout reached LANDED_STATE 0x10)")
else
  log(("# float: LANDED_STATE 0x10 seen on %d ticks, AIR_STATE non-zero on %d of them")
    :format(float_ticks, float_covered))
  Dev.check(run, float_covered == float_ticks,
    "float: AIR_STATE is non-zero on EVERY Float tick (LANDED_STATE == 2 is not)")
end

-- The launch lane. Informational: see the header on why it cannot be a fail.
if launch_ticks == 0 then
  log("# launch: NOT OBSERVED (no player was hit into the air in this run)")
else
  log(("# launch: 0xFF observed on %d ticks"):format(launch_ticks))
end

-- The invariant.
log(("# invariant: %d rows with AIR_STATE ~= 0 while ACTION_SUB_STATE == 0")
  :format(#invariant_bad))
for i = 1, math.min(#invariant_bad, 8) do log("#   " .. invariant_bad[i]) end
Dev.check(run, #invariant_bad == 0,
  "invariant: never airborne while the neutral GROUND machine is running")

log(("# re-jumped inside the window (2+ takeoffs): %d of %d characters"):format(
  rejumped, measured))
log(("# %d of %d characters follow the shared airborne rule"):format(
  conforming, measured))
Dev.check(run, measured > 0 and conforming == measured,
  "every measured character completes a 0 -> airborne -> 0 ROUND TRIP")

Dev.finish(run)
