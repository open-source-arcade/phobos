--[[
  Confirm the crouch decode live: IS_CROUCHING (+0x121) is the stance byte,
  it is 0/1/2, and the rule is the same for every character.

  scripts/state/stance.lua is a pure ROM decode. It claims four things this
  probe re-measures against the running game, on as much of the cast as the
  savestate library holds:

    1. grounded and neutral      -> +0x121 == 0
    2. holding DOWN              -> +0x121 == 1, and LANDED_STATE goes to 4
    3. releasing DOWN            -> +0x121 returns to 0, LANDED_STATE to 2
    4. airborne                  -> +0x121 == 0 on EVERY airborne tick

  and one more that is the reason `== 1` is not the predicate:

    5. a crouching NORMAL        -> +0x121 == 2, and CROUCH_ATTACK_INDICATOR
                                    (+0x100) is 2 on the SAME tick, because
                                    0x027502/0x027506 write one register to
                                    both fields in adjacent instructions.

  WHY THIS IS WORTH A LIVE RUN. The decode says the crouch gate (0x0270DC) has
  no CHAR_ID test and that Anakaris reaches the same Enter_Crouch (0x0270FC)
  from his own state machine. That is a claim about all fifteen characters made
  by reading one routine, and prejump is the standing example of exactly that
  reasoning being wrong in the other direction. Check 4 is the Q-Bee half: the
  ROM clears +0x121 on takeoff at 0x022A44 and 0x0267C8, and if any character's
  takeoff path does not, this is what finds it.

  SAMPLING. spec.rollout collects once per FRAME, and a frame is one to two
  logic ticks (docs/harness.md §4). That is fine HERE and would not be
  elsewhere: every assertion below is about which VALUES a byte takes, not
  about how many ticks it holds one. No duration is claimed anywhere in this
  probe, deliberately.

    lemalta test --alongside \
      --lua scripts/probes/physics/verify_crouch_state.lua \
      --log verify_crouch_state.log --marker CROUCH_STATE_DONE --timeout 400

  Output lands beside the script: scripts/probes/physics/verify_crouch_state.log

  NOT YET RUN. [PREDICTED FROM ROM 2026-08-07] -- every expectation below is
  derived from the image, not from a run. The first person to run it should
  replace this paragraph with what actually happened, and if the log disagrees
  with stance.lua, THE LOG WINS and the decode is what gets corrected.

  PASS looks like, exactly:

    * one line per character per check, of the form
      `# 0x06 Anakaris   neutral=0 down=1 release=0 air=0  OK`
    * `# crouch-attack: 0x02 on +0x121 and 0x02 on +0x100, same tick, N chars`
    * `# N of N characters follow the shared crouch rule`
    * `# crouching observed on <n> ticks across <m> characters` -- the
      non-vacuity line, and it must be well above zero
    * `SUMMARY: <n> passed, 0 failed`

  A WRONG result is recognisable as one:

    * `down=0` for any character means holding DOWN did not set the flag --
      either that character does not run the shared machine (a real finding,
      and the most interesting outcome this probe has) or the rollout input
      never landed. The two are told apart by the non-vacuity line: if NO
      character reports down=1, it is the apparatus.
    * `down=2` would mean the crouch stance and the crouch attack share a
      value after all, and stance.lua's two constants are wrong.
    * `air=1` for any character is the Q-Bee-shaped failure: a takeoff path
      that leaves the crouch flag set. `Stance.contradiction` exists so this
      is a FAIL line and not a silently-swallowed disagreement.
    * `crouch-attack: NOT OBSERVED` is INCONCLUSIVE, not a pass and not a
      failure -- see the note on it below. It does not count toward the checks.
    * fewer than 8 characters measured fails the non-vacuity check outright. A
      probe whose input never reaches the machine reports zero of everything
      and passes every per-character check by never running one.

  THE CROUCH-ATTACK LANE IS DELIBERATELY NOT A HARD FAIL. It is the only check
  here that presses a BUTTON, and a probe that presses nothing looks exactly
  like a probe whose claim is false (CLAUDE.md's `"hp P2"` case: 180 frames,
  zero exchanges, joypad pressed nothing). So a character whose crouching
  normal never comes out is reported as NOT OBSERVED and excluded, rather than
  being scored as evidence against the decode. If it is never observed on ANY
  character, that is a statement about the input path and the header says so.

  Characters with no savestate are skipped with a reason. Hidden slots
  (0x0B Random Select, 0x12 Dark Gallon, 0x18 Oboro) are skipped and must
  never block the sweep.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Stance    = require 'scripts.state.stance'
local CHARS     = require 'scripts.utilities.game_memory'

local run = Dev.begin{
  title = "IS_CROUCHING is the stance byte, 0/1/2, and the rule is shared",
  log = "verify_crouch_state.log", marker = "CROUCH_STATE_DONE",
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
  { addr = P1 + P.IS_CROUCHING,           size = 1 },  -- [1]
  { addr = P1 + P.AIR_STATE,              size = 1 },  -- [2]
  { addr = P1 + P.LANDED_STATE,           size = 1 },  -- [3]
  { addr = P1 + P.CROUCH_ATTACK_INDICATOR, size = 1 }, -- [4]
}

local IS_CROUCHING, AIR_STATE, LANDED_STATE, CROUCH_ATTACK = 1, 2, 3, 4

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

-- The last value a watched byte settles on, and the set of values it took.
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
local crouch_ticks, attack_seen, attack_chars = 0, 0, 0

for _, e in ipairs(lib) do
  if e.p1 and e.p1 ~= "" then
    local ok, why = savestate.library_load(e.file)
    if not ok then
      log(("# %-24s SKIP: %s"):format(e.file, tostring(why)))
    else
      for _ = 1, 4 do emu.frameadvance() end

      local id   = memory.readbyte(P1 + P.CHAR_ID)
      local name = CHARS.character_names[id] or e.p1

      -- 1. NEUTRAL --------------------------------------------------------
      local rn, err = roll(24, function() return 5 end)
      if not rn then
        log(("# 0x%02X %-11s NO RESULT: %s"):format(id, name, tostring(err)))
      else
        local neutral = select(1, values(rn, IS_CROUCHING))

        -- 2. HOLD DOWN ----------------------------------------------------
        local rd = roll(24, function() return 2 end)
        local down, down_seen = nil, {}
        local landed_down = nil
        if rd then
          down, down_seen = values(rd, IS_CROUCHING, 8)
          landed_down = select(1, values(rd, LANDED_STATE, 8))
          for v, n in pairs(down_seen) do
            if v ~= 0 then crouch_ticks = crouch_ticks + n end
          end
        end

        -- 3. DOWN THEN RELEASE --------------------------------------------
        local rr = roll(40, function(i) return i <= 16 and 2 or 5 end)
        local release = rr and select(1, values(rr, IS_CROUCHING, 34)) or nil
        local landed_rel = rr and select(1, values(rr, LANDED_STATE, 34)) or nil

        -- 4. JUMP: the flag must be 0 on every AIRBORNE tick ---------------
        local ra = roll(40, function() return 8 end)
        local air_worst, airborne_ticks = 0, 0
        if ra then
          for i = 1, #ra.rows do
            if ra.rows[i][AIR_STATE] ~= 0 then
              airborne_ticks = airborne_ticks + 1
              local c = ra.rows[i][IS_CROUCHING]
              if c ~= 0 and c > air_worst then air_worst = c end
            end
          end
        end

        -- 5. CROUCHING NORMAL: down + LP ----------------------------------
        -- Positional buttons, slot 1. If it never lands this stays nil and
        -- is reported as inconclusive rather than counted against the decode.
        local rk = roll(30, function()
          return 2, { true, false, false, false, false, false }
        end)
        local atk_tick = nil
        if rk then
          for i = 1, #rk.rows do
            if rk.rows[i][IS_CROUCHING] == Stance.CROUCH_ATTACK then
              atk_tick = i break
            end
          end
        end

        measured = measured + 1

        local all_ok = (neutral == 0)
          and (down == Stance.CROUCH_STANCE)
          and (release == 0)
          and (air_worst == 0)
        if all_ok then conforming = conforming + 1 end

        log(("# 0x%02X %-11s neutral=%s down=%s release=%s air=%s  landed(down)=%s landed(rel)=%s  %s")
          :format(id, name, tostring(neutral), tostring(down), tostring(release),
                  tostring(air_worst), tostring(landed_down), tostring(landed_rel),
                  all_ok and "OK" or "DEVIATES"))

        Dev.check(run, neutral == 0,
          ("%s (0x%02X): grounded and neutral leaves IS_CROUCHING at 0")
            :format(name, id))
        Dev.check(run, down == Stance.CROUCH_STANCE,
          ("%s (0x%02X): holding DOWN sets IS_CROUCHING to 1, the crouch stance")
            :format(name, id))
        Dev.check(run, release == 0,
          ("%s (0x%02X): releasing DOWN returns IS_CROUCHING to 0")
            :format(name, id))

        -- The Q-Bee-shaped check. Gated on actually having got airborne, so
        -- a character who never left the ground cannot pass it by saying
        -- nothing.
        if airborne_ticks > 0 then
          Dev.check(run, air_worst == 0,
            ("%s (0x%02X): IS_CROUCHING is 0 on all %d airborne ticks -- no "
             .. "takeoff path leaves the stance flag set")
              :format(name, id, airborne_ticks))
        else
          log(("# 0x%02X %-11s   airborne check SKIPPED: never left the ground")
            :format(id, name))
        end

        -- Stance.of must agree with the bytes it was handed.
        if rd and down then
          Dev.check(run, Stance.of(0, down) == Stance.KIND.crouching,
            ("%s (0x%02X): Stance.of agrees with the measured bytes")
              :format(name, id))
        end

        if atk_tick then
          attack_chars = attack_chars + 1
          local paired = rk.rows[atk_tick][CROUCH_ATTACK] == Stance.CROUCH_ATTACK
          if paired then attack_seen = attack_seen + 1 end
          log(("# 0x%02X %-11s   crouch-attack at tick %d: +0x121=%d +0x100=%d %s")
            :format(id, name, atk_tick, rk.rows[atk_tick][IS_CROUCHING],
                    rk.rows[atk_tick][CROUCH_ATTACK],
                    paired and "PAIRED" or "NOT PAIRED"))
          Dev.check(run, paired,
            ("%s (0x%02X): a crouching normal writes 2 to BOTH +0x121 and "
             .. "+0x100 on the same tick"):format(name, id))
        else
          log(("# 0x%02X %-11s   crouch-attack NOT OBSERVED (inconclusive)")
            :format(id, name))
        end
      end
    end
  end
end

log(("# %d of %d characters follow the shared crouch rule")
  :format(conforming, measured))
log(("# crouch-attack: paired on %d of %d characters where it came out")
  :format(attack_seen, attack_chars))

-- NON-VACUITY. Zero measurements passes every per-character check above by
-- never running one, and that is exactly what a rollout whose input never
-- reaches the machine looks like.
log(("# crouching observed on %d ticks across %d characters")
  :format(crouch_ticks, measured))
Dev.check(run, measured >= 8,
  ("measured enough of the cast for the per-character checks to mean anything "
   .. "(%d characters)"):format(measured))
Dev.check(run, crouch_ticks >= 40,
  ("IS_CROUCHING was actually non-zero on enough ticks to be measuring "
   .. "something (%d ticks)"):format(crouch_ticks))

if attack_chars == 0 then
  log("# crouch-attack was never observed on ANY character. That is a")
  log("#   statement about the button path in this rollout, NOT evidence")
  log("#   against the 0x027502/0x027506 paired write. Do not read it as one.")
end

if conforming < measured then
  log("# THE LOG WINS. A DEVIATES line means scripts/state/stance.lua claims a")
  log("#   shared rule the game does not have -- correct the decode from these")
  log("#   measurements, not these measurements from the decode.")
end

Dev.finish(run)
