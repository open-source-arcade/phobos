--[[
  WHEN DOES A MOVE ACTUALLY INITIATE? Verifying the move-breakpoint library,
  one character at a time, with the negative control that makes it mean
  something.

      VSAV_BP_CHAR=demitri lemalta test --alongside \
        --lua scripts/probes/moves/verify_move_breakpoints.lua \
        --log verify_move_breakpoints-demitri.log \
        --marker MOVE_BP_DONE --timeout 240

      VSAV_BP_CHAR=morrigan lemalta test --alongside \
        --lua scripts/probes/moves/verify_move_breakpoints.lua \
        --log verify_move_breakpoints-morrigan.log \
        --marker MOVE_BP_DONE --timeout 240

  (`VSAV_BP_CHAR` also names the savestate: dev-scripts/savestates/vsavj_p1_<char>.fs.
  Defaults to morrigan. Log lands beside this file, in scripts/probes/moves/.)

  ------------------------------------------------------------------------
  THE THING THIS PROBE EXISTS TO CORRECT, WHICH IS NOT THE ADDRESSES
  ------------------------------------------------------------------------

  scripts/state/breakpoint-catalog.lua holds 585 addresses and `grep -c
  "verified = true"` returns 0 -- every one is inferred from a Ghidra label.
  The obvious way to fix that is "arm an `_Attempt` breakpoint, do the move,
  watch it fire". THAT CANNOT WORK, and the reason is structural rather than
  a matter of getting the inputs right. [ROM]

  A `<XX>_<Move>_Attempt` address is not an event. It is one entry in the
  character's straight-line special-attempt block (tools/attempt_tables_from_rom.py):

      lea.l   0xNNN(a6), a4        ; this move's motion-tracker slot
      jsr     INPUT_236+P_Check    ; did that motion just complete?
      bne.w   0x030026             ; matched -> the move comes out HERE

  The block is walked top to bottom on every actionable tick, so the recogniser
  entries execute CONSTANTLY -- whether or not any move is coming out. That is
  what `bp_isolate.lua` measured when it found MO_SoulFist_Attempt firing 2.55
  times per frame idle and 2.56 driving qcf+P: not a defect, and not a dead
  input. It is what a poll looks like. scripts/state/input-checks.lua's header
  says the same thing from the ROM side: "hooking one does not tell you what
  matched".

  THE INITIATION EVENT IS THE BRANCH TARGET -- the `bne.w`'s destination, the
  move's handler. Those are catalogued too (kind = "handler"), and
  scripts/state/input-checks.lua's MOVE_MOTION carries the address per
  character per move id. Those are what this probe verifies.

  ------------------------------------------------------------------------
  WHAT IS MEASURED
  ------------------------------------------------------------------------

  ONLY THE HANDLERS THIS RUN DRIVES ARE ARMED, plus LoadAttackAnimation and one
  recogniser as a liveness witness -- five addresses for Morrigan, whose 236+P
  row has both a ground and an air handler. `VSAV_BP_ARM_ALL=1` arms every
  handler instead; handlers left unarmed are reported `unarmed`, which is not a
  pass and not the same as `unreached`.

  THE FRAME PUMP IS `emu.registerafter`, NOT `emu.frameadvance()`, and that is
  load-bearing rather than stylistic: two earlier versions of this probe drove
  their legs with a `frameadvance` loop and BOTH stalled before completing a
  single tick. See the schedule block below for the measurement, including the
  hook-count theory it refutes.

  Then four legs run back to back:

      IDLE      90 ticks pressing nothing        the NEGATIVE CONTROL
      236+P    120 ticks, Dev.qcf_program("lp")
      623+P    120 ticks, Dev.dp_program("lp")
      NORMAL    90 ticks pressing lp alone, no motion at all

  An address is called VERIFIED only if it fired during the leg that drives its
  own motion AND fired in NO other leg -- including idle. Both halves are
  required and neither is sufficient: an address that fires on everything is as
  wrong as one that never fires, and only the idle leg tells them apart.
  Addresses no leg drives are reported `unreached`, which is a denominator, not
  a pass.

  TWO WITNESSES, ON PURPOSE. The hook is one. The other is +0x106
  (INCOMING_MOVE_VALUE), which the game writes itself and which MOVE_MOTION
  keys its rows on -- so "the Chaos Flare handler ran" and "the game says the
  move that started was Chaos Flare" are independent statements, and a probe
  that had merely hooked a busy address could not produce the second.

  THE NORMAL LEG answers the other half of the question the library is for.
  Normals do not go through the attempt block at all; the shared entry point is
  LoadAttackAnimation (0x027EB8), reached from LoadCancelableAttackAnimation
  (0x027E86) for the cancelable ones. Pressing lp with NO motion must fire that
  and must fire no special handler.

  ------------------------------------------------------------------------
  EXPECTATIONS -- a wrong result is recognisable as one
  ------------------------------------------------------------------------

  `[MEASURED 2026-08-06]` -- BOTH characters ran clean at `VSAV_BP_HOOKS=min`,
  `SUMMARY: 12 passed, 0 failed` each, and Morrigan reproduced identically on
  three consecutive runs (same per-leg hit counts every time). Add
  `VSAV_BP_HOOKS=min` to the commands at the top to reproduce those exact
  numbers; the default `std` set has never completed a run -- see below.

      morrigan  2/9 verified, 1 ambiguous, 6 unarmed
                MO_SPCL_SoulFist    0x039920  idle=0 236+P=3 623+P=0
                MO_SPCL_ShadowBlade 0x0398EE  idle=0 236+P=0 623+P=2
                MO_SoulFist_Air     0x039944  idle=0 236+P=3 623+P=0  ambiguous
      demitri   2/8 verified, 0 ambiguous, 6 unarmed
                DE_SPCL_ChaosFlare  0x030026  idle=0 236+P=3 623+P=0
                DE_SPCL_DemonCradle 0x02FFE2  idle=0 236+P=0 623+P=3

  `[OPEN]` -- THE DEFAULT `std` HOOK SET STALLS. Every completing run so far
  used `VSAV_BP_HOOKS=min` (3 armed). `std` (5 armed -- adding
  LoadAttackAnimation and the liveness recogniser) reached
  `# armed: 5 address(es)` and then completed ZERO ticks, twice, under both
  frame pumps. So **the normals half of this probe has never been measured**,
  and which of the two extra addresses causes it is not yet isolated. Do not
  read a `min` run as covering normals.

  The pass shape below is what `std` would print if it ran. A `min` run prints
  12 checks, not 13: the LoadAttackAnimation check is skipped rather than failed
  (asserting on an unarmed address manufactures a FAIL that says nothing), and
  the liveness check is replaced by "some armed hook fired at all".

  A PASS, for morrigan, is exactly this shape (Demitri's differs only in the
  two handler names -- DE_SPCL_ChaosFlare 0x030026 and DE_SPCL_DemonCradle
  0x02FFE2):

      # ok   MOVE_MOTION has rows for the live character (>= 5)
      # ok   the attempt block is being walked (idle recogniser hits >= 100)
      # ok   NEGATIVE CONTROL: no special handler fired in 90 idle ticks
      # ok   the driven legs actually produced specials
      # ok   the idle leg produced NO special
      # ok   236+P: MO_SPCL_SoulFist (0x039920) fired
      # ok   236+P: the game published a move id whose motion is 236+P
      # ok   236+P: the 623+P handler stayed silent
      # ok   623+P: MO_SPCL_ShadowBlade (0x0398EE) fired
      # ok   623+P: the game published a move id whose motion is 623+P
      # ok   623+P: the 236+P handler stayed silent
      # ok   NORMAL: LoadAttackAnimation fired on a bare lp
      # ok   NORMAL: no special handler fired on a bare lp
      SUMMARY: 13 passed, 0 failed
      MOVE_BP_DONE

  and the per-address table above it carries one BPVERIFY line per handler,
  which tools/bp_verify_ingest.py merges into breakpoint-verified.json.

  READING A FAILURE -- the four shapes, which mean different things:

  * "the attempt block is being walked" FAILS -> the hooks are not firing at
    all, or the character is not actionable. Nothing below it means anything;
    the idle silence in particular would be silence about nothing. This is the
    check that stops a dead rig from reading as a clean negative control.

  * "236+P: ... fired" FAILS while the attempt-block check PASSED -> the input
    did not land, or the branch target is not this address. Read the
    `# leg 236+P: +0x106 ...` line: if +0x106 never changed, no move came out
    and the driving is the suspect (roles that do not resolve press NOTHING and
    look exactly like a refused motion -- which is why `require.inputs` is set,
    so an empty key table stops the run in Dev.begin instead of here). If
    +0x106 DID change to a 236+P move and the hook still did not fire, that is
    the interesting one: the catalogued handler address is wrong.

  * NEGATIVE CONTROL FAILS -> a "handler" address executes while the player is
    doing nothing. It is then not an initiation breakpoint whatever its label
    says, and its BPVERIFY line reports `disproved`. Worth chasing rather than
    dismissing: handler bodies are adjacent in ROM, so one plausible cause is
    a preceding handler falling through into this address.

  * a discrimination check FAILS (the 623 handler fires during the 236 leg, or
    vice versa) -> either the recognisers are more lenient than the motion
    names suggest, or one handler's body runs into the next. Both are real
    findings; the per-address table says which addresses were involved.

  RUN IT TWICE AND EXPECT THE SAME PER-ADDRESS COUNTS. Two runs of identical
  code disagreeing is the cheapest check there is, and this probe drives a
  fixed input program against a fixed savestate, so they should match exactly.
]]

local Dev         = require 'scripts.dev.harness'
local MemoryMap   = require 'scripts.state.memory-map'
local InputChecks = require 'scripts.state.input-checks'
local BP          = require 'scripts.core.breakpoints'

-- MORRIGAN IS THE DEFAULT because she is the one character whose driving is
-- already demonstrated: scripts/probes/engine/bp_variant.log, same savestate
-- and the same Dev.PROGRAMS.qcf_punch this probe uses, reports
-- `input phase: specials=9 (474 frames) meter=0..135` against `idle phase:
-- specials=0`. Starting anywhere else would mean a failure here could be the
-- driving rather than the breakpoints.
local want = (os.getenv("VSAV_BP_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "special/normal initiation breakpoints, with the idle negative control",
  log = "verify_move_breakpoints-" .. slug .. ".log",
  marker = "MOVE_BP_DONE",
  savestate = want,
  require = { in_match = true, inputs = true },
}
if not run then return end
local log, KEYS = run.log, run.keys

local P, P1 = MemoryMap.Player, MemoryMap.P1_BASE
local MOVE_ID = P1 + P.INCOMING_MOVE_VALUE

-- LoadAttackAnimation: the shared entry point every NORMAL passes through.
-- Ghidra 0x027EB8, reached by fall-through from LoadCancelableAttackAnimation
-- (0x027E86). Not character-scoped, so it carries no prefix and is absent from
-- the catalogue -- hooked by address, which is what Breakpoints.at/on(number)
-- was added for.
local LOAD_ATTACK_ANIM = 0x027EB8

local char_id = memory.readbyte(P1 + P.CHAR_ID)
log(("# VSAV_BP_CHAR=%s  CHAR_ID 0x%02X  +0x106 @ 0x%06X")
    :format(slug, char_id, MOVE_ID))

-- ---------------------------------------------------------------------
-- 1. Non-vacuity, before anything is armed
-- ---------------------------------------------------------------------
-- 0 rows would pass every check below by saying nothing, and is exactly what a
-- wrong CHAR_ID or an empty regeneration looks like.

local rows = InputChecks.MOVE_MOTION[char_id] or {}
local row_count = 0
for _ in pairs(rows) do row_count = row_count + 1 end
log(("# MOVE_MOTION[0x%02X] has %d rows"):format(char_id, row_count))
Dev.check(run, row_count >= 5,
  ("MOVE_MOTION has rows for the live character (%d, need >= 5)"):format(row_count))
if row_count == 0 then Dev.finish(run); return end

-- ---------------------------------------------------------------------
-- 2. Group the rows by HANDLER ADDRESS
-- ---------------------------------------------------------------------
-- Several move ids can share one handler -- Demitri's 0x00 (ground Chaos
-- Flare) and 0x02 (air Chaos Flare) both branch to 0x030026 -- so the handler,
-- not the move id, is the unit being verified.

local handlers = {}   -- address -> {addr, name, motions = {}, ids = {}, hits = {}}
local order = {}
local ids_by_motion = {}  -- "236+P" -> { [move_id] = true }
for id, r in pairs(rows) do
  local a = r.handler
  if a then
    local h = handlers[a]
    if not h then
      local entry = BP.at(a)
      h = {addr = a, name = entry and entry.name or nil,
           kind = entry and entry.kind or nil,
           motions = {}, ids = {}, hits = {}}
      handlers[a] = h
      order[#order + 1] = a
    end
    h.motions[r.motion] = true
    h.ids[#h.ids + 1] = id
    ids_by_motion[r.motion] = ids_by_motion[r.motion] or {}
    ids_by_motion[r.motion][id] = true
  end
end
table.sort(order)
for _, a in ipairs(order) do table.sort(handlers[a].ids) end

local named = 0
for _, a in ipairs(order) do if handlers[a].name then named = named + 1 end end
log(("# %d distinct handler addresses; the catalogue names %d of them")
    :format(#order, named))

-- The character's own recogniser block, found by going from a handler address
-- back to its catalogue entry and taking that entry's character code. No
-- second char_id->prefix table gets written here: memory-map/game_memory own
-- that mapping and the catalogue already carries the join.
local char_code
for _, a in ipairs(order) do
  local e = BP.at(a)
  if e and e.char then char_code = e.char; break end
end
local attempt_entries = char_code and BP.find{char = char_code, kind = "attempt"} or {}
log(("# character code %s, %d catalogued attempt (recogniser) entries")
    :format(tostring(char_code), #attempt_entries))

-- ---------------------------------------------------------------------
-- 3. Arm everything
-- ---------------------------------------------------------------------

local leg = "setup"
local LEGS = {"idle", "236+P", "623+P", "normal"}

-- Which motions this run drives, and therefore which handlers are worth arming.
local LEG_FOR_MOTION = { ["236+P"] = "236+P", ["623+P"] = "623+P" }

local function bump(tbl, key)
  tbl[key] = (tbl[key] or 0) + 1
end

--[[ ARM ONLY WHAT THIS RUN DRIVES.

  The default arms the handlers whose motions this run actually drives, plus
  LoadAttackAnimation and the liveness recogniser -- five addresses for
  Morrigan, whose 236+P row has both a ground and an air handler.

  VSAV_BP_ARM_ALL=1 arms every handler instead. That buys spill detection -- a
  handler body running into the next address would show as hits on a handler no
  leg drives -- at the cost of a slower run.

  A CLAIM THAT BELONGED HERE AND WAS WRONG, recorded because it cost a run:
  when the 11-hook version of this probe stalled, the hook COUNT looked like
  the cause and was very nearly written down as a measured ceiling. It is not.
  Re-running with 5 stalled at exactly the same point -- zero ticks completed --
  so the number of armed addresses is not the variable. The cause was the
  driving style; see the schedule below.

  THE COVERAGE CONSEQUENCE IS REPORTED, NOT HIDDEN: an unarmed handler is
  reported `unarmed`, which is distinct from `unreached` (armed, but no leg
  drove its motion). Neither is a pass.
]]
-- VSAV_BP_HOOKS bisects the armed set, because which addresses are armed is
-- the one thing separating this probe from bp_variant.lua, which completes.
--   min  the handlers under test only -- no LoadAttackAnimation, no recogniser
--   std  the default: those plus LoadAttackAnimation plus the recogniser
--   all  every handler MOVE_MOTION lists (implies VSAV_BP_ARM_ALL)
local HOOKS = os.getenv("VSAV_BP_HOOKS") or "std"
local ARM_ALL = os.getenv("VSAV_BP_ARM_ALL") == "1" or HOOKS == "all"
local armed_set = {}
for _, a in ipairs(order) do
  local h = handlers[a]
  local wanted = ARM_ALL
  if not wanted then
    for motion in pairs(h.motions) do
      if LEG_FOR_MOTION[motion] then wanted = true end
    end
  end
  if wanted then
    local ok, err = BP.on(a, function() bump(h.hits, leg) end)
    if ok then armed_set[a] = true
    else log("# WARNING could not arm 0x" .. string.format("%06X", a) ..
             ": " .. tostring(err)) end
  end
end

local normal_hits = {}
if HOOKS ~= "min" then
  local ok, err = BP.on(LOAD_ATTACK_ANIM, function() bump(normal_hits, leg) end)
  if not ok then log("# WARNING could not arm LoadAttackAnimation: " .. tostring(err)) end
end

-- THE LIVENESS WITNESS. One recogniser entry, armed purely so that a silent
-- idle leg can be told apart from a rig where nothing is hooked at all. This
-- address is EXPECTED to fire constantly -- that is the finding this probe is
-- built on, not a defect.
local recog_hits = {}
if attempt_entries[1] and HOOKS ~= "min" then
  BP.on(attempt_entries[1].name, function() bump(recog_hits, leg) end)
  log("# liveness witness: " .. attempt_entries[1].name ..
      string.format(" (0x%06X) -- expected to fire on EVERY actionable tick",
                    attempt_entries[1].address))
end

log(("# armed: %d address(es) [VSAV_BP_HOOKS=%s]"):format(#BP.armed_names(), HOOKS))

-- ---------------------------------------------------------------------
-- 4. The legs
-- ---------------------------------------------------------------------

--[[ THE LEGS RUN OFF `emu.registerafter`, NOT A `emu.frameadvance()` LOOP.

  This is the single thing that decides whether this probe finishes at all, and
  it cost two runs to find. [MEASURED 2026-08-06]

  The first two versions drove each leg with `for _ = 1, ticks do Dev.drive(d);
  emu.frameadvance() end`. Both STALLED: the log reached `# armed: N address(es)`
  and then never completed a single tick, and lemalta timed out at 240s. The
  emulator was not dead -- the evidence bundle for the first
  (fbneo-rr/logs/evidence/20260806-190945-timeout) records the game alive with
  five windows -- so it hung inside the advance. Arming 11 addresses and arming
  5 stalled identically, which is what rules the hook count out as the cause.

  fbneo-rr/TODO.md already carries this defect against `verify_margin_geometry`:
  "IT STALLS INSIDE emu.frameadvance()", with the last log line always
  immediately before an advance, and wall time flat rather than growing. It is
  a property of the fork, not of this probe.

  `bp_variant.lua` is the probe that demonstrably completes -- 900+ frames per
  phase, nine specials landed -- and it never calls `emu.frameadvance()`. It
  installs an `emu.registerafter` callback and lets the emulator run itself.
  This copies that shape exactly, which is CLAUDE.md's rule about copying the
  driving from a probe that demonstrably works, applied to the frame pump
  rather than to the buttons.
]]

-- A bare lp with NO motion. Pulsed rather than held: INPUT_PRESSED (+0x126) is
-- a RISING edge, so one long hold would be one normal, not several.
local NORMAL_PROGRAM = { {3, {"lp"}}, {17, {}} }

-- A gap after each driven leg, so a move started at the end of one leg is not
-- still running -- and crediting its handler hits -- during the next.
local GAP = 30
local SCHEDULE = {
  {name = "idle",   program = Dev.PROGRAMS.idle,      ticks = 90},
  {name = "gap",    program = Dev.PROGRAMS.idle,      ticks = GAP},
  {name = "236+P",  program = Dev.qcf_program("lp"),  ticks = 120},
  {name = "gap",    program = Dev.PROGRAMS.idle,      ticks = GAP},
  {name = "623+P",  program = Dev.dp_program("lp"),   ticks = 120},
  {name = "gap",    program = Dev.PROGRAMS.idle,      ticks = GAP},
  {name = "normal", program = NORMAL_PROGRAM,         ticks = 90},
}

local watches, seen_by_leg = {}, {}
local phase_idx, phase_tick = 1, 0
local driver, watch, baseline, prev_id

local function start_phase()
  local s = SCHEDULE[phase_idx]
  leg = s.name
  driver = Dev.new_driver(KEYS, s.program)
  -- THE THIRD WITNESS, and the one that caught the dead-input bug in the first
  -- place: ACTION_SUB_STATE == 0x0E plus the meter. harness.lua says why it
  -- exists -- "a breakpoint hit count cannot tell you that, because it counts
  -- the check, not the move".
  watch = Dev.new_move_watch(1)
  watches[s.name] = watch
  seen_by_leg[s.name] = seen_by_leg[s.name] or {}
  baseline = memory.readbyte(MOVE_ID)
  prev_id = baseline
end

local function end_phase()
  local s = SCHEDULE[phase_idx]
  local list = {}
  for id in pairs(seen_by_leg[s.name]) do list[#list + 1] = id end
  table.sort(list)
  local txt = {}
  for _, id in ipairs(list) do
    local r = rows[id]
    txt[#txt + 1] = ("0x%02X(%s)"):format(id, r and r.motion or "not-a-special")
  end
  log(("# leg %-6s %3d ticks: +0x106 started 0x%02X, changed to [%s] | %s")
      :format(s.name, s.ticks, baseline, table.concat(txt, " "),
              Dev.move_watch_summary(watch)))
end

start_phase()

local finished = false
emu.registerafter(function()
  if finished then return end
  run.frame = run.frame + 1

  Dev.drive(driver)
  Dev.hold(run)

  --[[ SAMPLE +0x106 ON THE TICK A SPECIAL STARTS, not when the byte CHANGES.

    [MEASURED 2026-08-06] The change-detecting version reported Demitri's
    236+P leg as `+0x106 ... changed to []` -- nothing -- while the move watch
    on the same leg said `specials=2 (71 frames) meter=0..33`. A special
    plainly came out and the witness saw nothing, so DE_SPCL_ChaosFlare was
    scored `ambiguous` on an artefact.

    The cause: Chaos Flare's move id IS 0x00, and +0x106 was already 0x00.
    The byte keeps whatever the last move wrote, so "did it change" is
    unanswerable for any move whose id equals the resting value -- and 0x00 is
    the first id in most characters' tables, i.e. this hits a SUPER or a
    headline special on most of the cast.

    Binding the read to the ACTION_SUB_STATE 0x0E rising edge instead asks the
    question that was always meant: what id was published at the moment a
    special started. It also cannot pick up an id from an idle tick.
  ]]
  local before = watch.entries
  Dev.move_watch_tick(watch)
  local id = memory.readbyte(MOVE_ID)
  if watch.entries > before then
    seen_by_leg[SCHEDULE[phase_idx].name][id] = true
  elseif id ~= prev_id then
    -- Still recorded: a change without a 0x0E entry is worth seeing in the log
    -- (supers do not use the sub-state path -- memory-map.lua says so at +0x106).
    seen_by_leg[SCHEDULE[phase_idx].name][id] = true
  end
  prev_id = id

  phase_tick = phase_tick + 1
  if phase_tick < SCHEDULE[phase_idx].ticks then return end

  end_phase()
  phase_idx, phase_tick = phase_idx + 1, 0
  if phase_idx <= #SCHEDULE then start_phase(); return end

  -- ------------------------------------------------------------------
  -- Every leg is done. Score, then tear down.
  -- ------------------------------------------------------------------
  finished = true
  Dev.release_all()
  BP.disarm_all()
  leg = "done"
  local qcf_ids, dp_ids = seen_by_leg["236+P"], seen_by_leg["623+P"]

-- ---------------------------------------------------------------------
-- 5. The per-address table -- the artifact, printed before the verdicts
-- ---------------------------------------------------------------------

local function motions_of(h)
  local m = {}
  for k in pairs(h.motions) do m[#m + 1] = k end
  table.sort(m)
  return table.concat(m, "/")
end

log("# ---- per-handler results ----")
local verified_n, disproved_n, ambiguous_n, unreached_n, unarmed_n = 0, 0, 0, 0, 0
for _, a in ipairs(order) do
  local h = handlers[a]
  local own
  for motion in pairs(h.motions) do
    if LEG_FOR_MOTION[motion] then own = LEG_FOR_MOTION[motion] end
  end
  local total_other = 0
  for _, l in ipairs(LEGS) do
    if l ~= own then total_other = total_other + (h.hits[l] or 0) end
  end
  local result
  if not armed_set[a] then
    -- NOT the same as `unreached`: this address was never watched at all, so
    -- the run says nothing about it in either direction.
    result = "unarmed"
    unarmed_n = unarmed_n + 1
  elseif (h.hits.idle or 0) > 0 then
    result = "disproved"          -- fires while the player does nothing
    disproved_n = disproved_n + 1
  elseif own and (h.hits[own] or 0) > 0 and total_other == 0 then
    --[[ THE THIRD CONDITION, and it was added because the run without it made a
      claim that is FALSE. [MEASURED 2026-08-06]

      Morrigan's 236+P leg fired BOTH MO_SPCL_SoulFist (0x039920) and
      MO_SoulFist_Air (0x039944), 3 hits each, on a GROUNDED quarter-circle --
      the probe never jumps, so no air Soul Fist ever happened. Two handlers
      0x24 bytes apart with identical counts is the fall-through signature: the
      ground handler's body runs on into the next address. Scoring on "fired in
      its own leg and nowhere else" alone called BOTH verified, and one of those
      was wrong.

      So the hook is no longer allowed to be its own witness. The game must ALSO
      have published a move id that resolves to THIS handler through
      MOVE_MOTION (+0x106, which the game writes itself). In that leg +0x106
      became 0x04 -> 0x039920, and never 0x06 -> 0x039944, which is exactly the
      distinction the hook counts could not make.
    ]]
    local published = false
    for id in pairs(seen_by_leg[own] or {}) do
      local r = rows[id]
      if r and r.handler == a then published = true end
    end
    if published then
      result = "verified"
      verified_n = verified_n + 1
    else
      result = "ambiguous"
      ambiguous_n = ambiguous_n + 1
    end
  elseif total_other > 0 then
    result = "ambiguous"          -- fired in a leg that is not its own
    ambiguous_n = ambiguous_n + 1
  else
    result = "unreached"          -- no leg drives this motion; NOT a pass
    unreached_n = unreached_n + 1
  end
  local counts = {}
  for _, l in ipairs(LEGS) do counts[#counts + 1] = ("%s=%d"):format(l, h.hits[l] or 0) end
  local id_txt = {}
  for _, id in ipairs(h.ids) do id_txt[#id_txt + 1] = ("%02X"):format(id) end
  -- MACHINE-READABLE. tools/bp_verify_ingest.py parses exactly this line.
  log(("# BPVERIFY %-10s 0x%06X %-32s motion=%-22s ids=%s %s")
      :format(result, a, h.name or "(uncatalogued)", motions_of(h),
              table.concat(id_txt, ","), table.concat(counts, " ")))
end
log(("# BPVERIFY-TOTALS char=%s char_id=0x%02X handlers=%d verified=%d "
     .. "disproved=%d ambiguous=%d unreached=%d unarmed=%d")
    :format(slug, char_id, #order, verified_n, disproved_n, ambiguous_n,
            unreached_n, unarmed_n))
log(("# LoadAttackAnimation 0x%06X: idle=%d 236+P=%d 623+P=%d normal=%d")
    :format(LOAD_ATTACK_ANIM, normal_hits.idle or 0, normal_hits["236+P"] or 0,
            normal_hits["623+P"] or 0, normal_hits.normal or 0))
log(("# recogniser liveness: idle=%d 236+P=%d 623+P=%d normal=%d")
    :format(recog_hits.idle or 0, recog_hits["236+P"] or 0,
            recog_hits["623+P"] or 0, recog_hits.normal or 0))

-- ---------------------------------------------------------------------
-- 6. The checks
-- ---------------------------------------------------------------------

-- NON-VACUITY. Everything below rests on "the hooks fire and the block is
-- walked". Without this, an idle leg with zero handler hits is indistinguishable
-- from a run where memory.registerexec did nothing at all.
-- Under VSAV_BP_HOOKS=min the recogniser is deliberately not armed, so asserting
-- on it would manufacture a FAIL that says nothing. Liveness is then carried by
-- the handler hooks themselves: they demonstrably fired in the driven legs, which
-- is the same thing this check exists to establish.
if HOOKS ~= "min" then
  Dev.check(run, (recog_hits.idle or 0) >= 100,
    ("the attempt block is being walked -- the liveness recogniser fired %d times "
     .. "in 90 idle ticks (need >= 100; it runs on every actionable tick, so a "
     .. "low number means the hooks are dead or the player is not actionable)")
      :format(recog_hits.idle or 0))
else
  local any = 0
  for _, a in ipairs(order) do
    for _, l in ipairs(LEGS) do any = any + (handlers[a].hits[l] or 0) end
  end
  Dev.check(run, any > 0,
    ("liveness (VSAV_BP_HOOKS=min, no recogniser armed): some armed hook fired at "
     .. "all (%d hits) -- 0 would mean memory.registerexec did nothing and the "
     .. "idle silence below is silence about nothing"):format(any))
end

-- THE NEGATIVE CONTROL, and the reason any positive below means anything.
local idle_total = 0
for _, a in ipairs(order) do idle_total = idle_total + (handlers[a].hits.idle or 0) end
Dev.check(run, idle_total == 0,
  ("NEGATIVE CONTROL: no special handler fired in 90 idle ticks (%d did) -- an "
   .. "address that fires on everything is as wrong as one that never fires")
    :format(idle_total))

-- THE INPUT ACTUALLY WORKED, stated independently of every hook. This is the
-- check `bp_prove_move.lua` was written to be, folded into the rig instead of
-- living in a separate probe that could go stale: a driven leg that produces
-- no special at all makes each "handler fired" result below meaningless, and
-- 0 reads exactly like a clean negative.
local driven_specials = (watches["236+P"].entries or 0) + (watches["623+P"].entries or 0)
Dev.check(run, driven_specials > 0,
  ("the driven legs actually produced specials (%d entries; 236+P %s / 623+P %s) "
   .. "-- ACTION_SUB_STATE 0x0E and the meter, not a hook")
    :format(driven_specials, Dev.move_watch_summary(watches["236+P"]),
            Dev.move_watch_summary(watches["623+P"])))

Dev.check(run, (watches.idle.entries or 0) == 0,
  ("the idle leg produced NO special (%d entries) -- if it does, the savestate "
   .. "is not neutral and the negative control above is measuring nothing")
    :format(watches.idle.entries or 0))

-- Per-motion legs. Written as a loop so adding a third motion later adds
-- checks rather than copies.
local function leg_checks(motion, leg_name, seen_ids, other_leg)
  local target, target_name
  for _, a in ipairs(order) do
    if handlers[a].motions[motion] then target = a; target_name = handlers[a].name end
  end
  if not target then
    Dev.check(run, false,
      ("%s: this character has a handler for %s at all -- MOVE_MOTION lists none, "
       .. "so this leg cannot be scored"):format(leg_name, motion))
    return
  end
  local h = handlers[target]
  Dev.check(run, (h.hits[leg_name] or 0) > 0,
    ("%s: %s (0x%06X) fired (%d hits)")
      :format(leg_name, target_name or "(uncatalogued)", target, h.hits[leg_name] or 0))

  -- THE SECOND, INDEPENDENT WITNESS: the game's own published move id.
  local published = false
  for id in pairs(seen_ids) do
    if (ids_by_motion[motion] or {})[id] then published = true end
  end
  Dev.check(run, published,
    ("%s: the game published a move id whose motion is %s -- +0x106, which the "
     .. "game writes itself, so this is evidence independent of the hook")
      :format(leg_name, motion))

  -- DISCRIMINATION: the OTHER motion's handler must stay silent. Without this
  -- a handler that fires on any input at all would pass the check above.
  local other_addr
  for _, a in ipairs(order) do
    if handlers[a].motions[other_leg] then other_addr = a end
  end
  if other_addr then
    Dev.check(run, (handlers[other_addr].hits[leg_name] or 0) == 0,
      ("%s: the %s handler (0x%06X) stayed silent (%d hits) -- if it fires here "
       .. "too, either the recognisers are more lenient than their names or one "
       .. "handler body runs into the next")
        :format(leg_name, other_leg, other_addr,
                handlers[other_addr].hits[leg_name] or 0))
  end
end

leg_checks("236+P", "236+P", qcf_ids, "623+P")
leg_checks("623+P", "623+P", dp_ids, "236+P")

-- NORMALS. The other half of the question the library is for, and a different
-- mechanism: normals never enter the attempt block.
-- Skipped under VSAV_BP_HOOKS=min, which does not arm it: a check on an
-- unarmed address always fails and would read as a finding about normals.
if HOOKS ~= "min" then
  Dev.check(run, (normal_hits.normal or 0) > 0,
    ("NORMAL: LoadAttackAnimation (0x%06X) fired on a bare lp with no motion "
     .. "(%d hits)"):format(LOAD_ATTACK_ANIM, normal_hits.normal or 0))
else
  log("# NORMAL: LoadAttackAnimation NOT ARMED under VSAV_BP_HOOKS=min -- the "
      .. "normals half of this probe is UNMEASURED in this run, not passing")
end

local normal_specials = 0
for _, a in ipairs(order) do
  normal_specials = normal_specials + (handlers[a].hits.normal or 0)
end
Dev.check(run, normal_specials == 0,
  ("NORMAL: no special handler fired on a bare lp (%d did) -- pressing a button "
   .. "with no motion must not reach a special's handler")
    :format(normal_specials))

-- Reported, not asserted: how much of this character's library one run reaches.
log(("# COVERAGE %s: %d/%d handlers verified, %d disproved, %d ambiguous, "
     .. "%d unreached (armed, no leg drove them), %d unarmed (not watched at all)")
    :format(slug, verified_n, #order, disproved_n, ambiguous_n, unreached_n,
            unarmed_n))
Dev.finish(run)
  -- Unhook LAST. lemalta tears the run down the moment the marker appears, and
  -- Dev.finish emits it -- but leaving a callback installed while that happens
  -- is how a teardown turns into a crash.
  emu.registerafter(nil)
end)
