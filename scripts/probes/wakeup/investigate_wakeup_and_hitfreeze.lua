--[[
  Two questions the moves panel currently guesses at, both answerable by
  watching bytes the game already publishes. One run, two scenarios.

  Q1. IS +0x140 A WAKEUP TIMER OR A GUARDING FLAG?
  The byte has TWO committed names in memory-map.lua and both are live:
    Player.WAKEUP_TIMER          -- set to 0x30 (48) by the wakeup batch at
                                    0x0249BA; never observed decrementing
    PlayerAbsolute.P1_GUARDING   -- read as a boolean by dummyState.lua:303
  They cannot both be right. The Ghidra RAM label says p1_guarding, but that
  is NOT independent evidence: many FF8xxx labels in that export were imported
  from this project's own Lua (p1_hitfreeze_timer cites framedata.lua).

  Decisive because the two names predict opposite things:
    guarding flag -> non-zero WHILE BLOCKING, zero after a knockdown
    wakeup timer  -> 0x30 counting down AFTER A KNOCKDOWN, zero while blocking
  So watch it in both situations and see which prediction survives. Either
  result kills one committed name, and one of them is steering dummy behaviour.

  Q2. DOES BLOCKSTUN TICK DOWN DURING HITFREEZE?
  Read out of the ROM (tools/m68k_english.py 0x02246E), the shared decrement
  ladder services BLOCK_STUN_TIMER (0x158) at 0x022492 -- BEFORE the hitfreeze
  gate at 0x0224C4 (`tst.b 0x5C(a6) / bne`) that skips the cancel timers. If
  that reading is right, blockstun counts down while the defender is still
  frozen, and the moves panel is wrong to draw `hitfreeze` and `blockstun` as
  consecutive segments summing into a total -- it would overstate
  time-to-actionable by roughly the hitfreeze duration on every hit.

  Both questions are answered by RECORDING, not by inferring: dump the raw
  per-tick values and let the table speak.

    lemalta test --alongside \
      --lua scripts/probes/wakeup/investigate_wakeup_and_hitfreeze.lua \
      --log investigate_wakeup_and_hitfreeze.log \
      --marker WAKEUP_HITFREEZE_DONE --timeout 200

  EXPECT: `SUMMARY: 2 passed, 0 failed`, and BOTH ASSERTIONS ARE ABOUT THE RIG,
  not about either question:

    * `both scenarios ran` -- the block scenario and the knockdown scenario
    * `hitfreeze was actually observed (Q2 is answerable)` -- the non-vacuity
      gate. With zero frozen ticks the Q2 verdict is computed over an empty
      sample and reads exactly like a clean answer

  THE ANSWERS ARE LOG LINES, AND THEY ARE THE ONLY PLACE THEY EXIST. Neither
  question is asserted, because either result is legitimate and this is an
  `investigate_` probe. Judge these:

    Q1  #   +0x140 during '<scenario>': <values seen>
        A GUARDING FLAG predicts non-zero during the BLOCK scenario and 0 in
        the knockdown one. A WAKEUP TIMER predicts 0x30 (48) counting DOWN in
        the knockdown scenario and 0 while blocking. Anything else kills both
        committed names -- and the probe already prints the sentence for the
        third outcome: "A byte that holds a small CONSTANT and never counts
        down is neither a 48-tick wakeup timer nor a plain guarding boolean."
        One of those two names is steering dummy behaviour, so whichever dies
        has to be corrected in memory-map.lua in the same change.

    Q2  #   blockstun DID tick during hitfreeze (N of M frozen ticks)
        or
        #   blockstun did NOT tick during hitfreeze (0 of M frozen ticks)
        DID is what the ROM ladder reading predicts (0x158 decremented at
        0x022492, BEFORE the hitfreeze gate at 0x0224C4), and it means the
        moves panel overstates time-to-actionable by roughly the hitfreeze
        duration on every hit. NOT means the panel's consecutive segments are
        right and the ladder reading does not tell the whole story.

  Whether the knockdown landed is reported and deliberately not asserted, so a
  run that failed to knock down is visible rather than silent -- read that line
  before believing a Q1 answer drawn from the knockdown scenario.

  FAIL LOOKS LIKE: `hitfreeze was actually observed` failing -- P2's attack
  never connected, and the Q2 verdict is being computed over nothing. `both
  scenarios ran` failing means one scenario aborted and the two situations Q1
  needs to compare are not both present, so Q1 cannot be answered at all.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE
  (`investigate_wakeup_and_hitfreeze.log` does not exist here). The ROM reading
  behind Q2 is `[ROM]` (tools/m68k_english.py 0x02246E); the live answer to
  either question has never been recorded.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "is +0x140 a wakeup timer or a guard flag; does blockstun tick in hitfreeze",
  log = "investigate_wakeup_and_hitfreeze.log",
  marker = "WAKEUP_HITFREEZE_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local P1 = MemoryMap.P1_BASE
local function rb(off) return memory.readbyte(P1 + off) end
local function x_of(base) return memory.readword(base + P.X_POS) end
local function p1_facing() return memory.readbyte(P1 + P.FACING) end

-- The two scenarios. `attack` is the button P2 mashes; `crouch` decides
-- whether it is a sweep (knockdown) or a standing normal (blocked).
local SCENARIOS = {
  { name = "blocked",   attack = "hp", crouch = false, block = true  },
  { name = "knockdown", attack = "hk", crouch = true,  block = false },
}

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local scen_i, phase, reload_wait = 1, "reload", 0
local tick, rel_start, p2_ticks_left = 0, 0, 0
local samples, findings, done = {}, {}, false
local MAX_TICKS = 700

local function start_scenario()
  pcall(savestate.load, SAVESTATE)
  reload_wait, phase = 3, "settling"
  rel_start, samples = tick, {}
  log(("# --- scenario %d/%d: %s ---"):format(scen_i, #SCENARIOS, SCENARIOS[scen_i].name))
end

-- Report what was RECORDED, then state only what the record supports.
local function report(s)
  local nz140, blockstun_in_freeze, freeze_ticks = 0, 0, 0
  local max140, first140 = 0, nil
  local shown, waking_ticks, values140 = 0, 0, {}
  log("#   tick  st1  freeze  blockstun  +0x140  invuln  throwinv  action_state")
  local prev_bs = nil
  for _, r in ipairs(samples) do
    if r.astate == 0x02020200 then waking_ticks = waking_ticks + 1 end
    if r.w140 > 0 then values140[r.w140] = (values140[r.w140] or 0) + 1 end
    if r.freeze > 0 or r.blockstun > 0 or r.w140 > 0 or r.invuln > 0 then
      if shown < 30 then
        log(("#   %4d  %3d  %6d  %9d  %6d  %6d  %8d  0x%08X")
          :format(r.t, r.st1, r.freeze, r.blockstun, r.w140, r.invuln, r.throwinv, r.astate))
        shown = shown + 1
      end
    end
    if r.w140 > 0 then
      nz140 = nz140 + 1
      if r.w140 > max140 then max140 = r.w140 end
      if not first140 then first140 = r.w140 end
    end
    if r.freeze > 0 then
      freeze_ticks = freeze_ticks + 1
      -- Did blockstun move while frozen? Compare against the previous tick.
      if prev_bs and r.blockstun > 0 and r.blockstun < prev_bs then
        blockstun_in_freeze = blockstun_in_freeze + 1
      end
    end
    prev_bs = r.blockstun
  end
  local vals = {}
  for v, n in pairs(values140) do vals[#vals + 1] = ("%d(x%d)"):format(v, n) end
  table.sort(vals)
  findings[#findings + 1] = {
    name = s.name, nz140 = nz140, max140 = max140, first140 = first140,
    freeze_ticks = freeze_ticks, blockstun_in_freeze = blockstun_in_freeze,
    waking_ticks = waking_ticks, vals = table.concat(vals, " "),
  }
  log(("#   %s: +0x140 non-zero on %d ticks, distinct values: %s")
    :format(s.name, nz140, vals[1] and table.concat(vals, " ") or "(none)"))
  log(("#   %s: hitfreeze on %d ticks; blockstun decremented during hitfreeze on %d of them; "
      .. "ACTION_STATE==waking on %d ticks")
    :format(s.name, freeze_ticks, blockstun_in_freeze, waking_ticks))
end

local function finish()
  log("# --- verdict ---")
  local blocked, knock
  for _, f in ipairs(findings) do
    if f.name == "blocked" then blocked = f else knock = f end
  end

  -- Q1 is only answerable if the knockdown scenario actually knocked someone
  -- down. A run where the sweep merely traded as a normal hit looks IDENTICAL
  -- to one that disproved the wakeup timer -- same absence of 0x30, same
  -- absence of a countdown -- which is exactly the "measured the wrong window"
  -- failure. Say so instead of concluding.
  if knock and knock.waking_ticks == 0 then
    log("#   Q1 NOT ANSWERED: ACTION_STATE never reached 0x02020200 (waking),")
    log("#   so no knockdown occurred and the wakeup-timer case was never")
    log("#   exercised. Whatever +0x140 did here, it did NOT do it on wakeup.")
  end

  -- Q1: let the two predictions compete on the record.
  if blocked and knock and knock.waking_ticks > 0 then
    local guard_like = blocked.nz140 > 0 and knock.nz140 == 0
    local timer_like = knock.nz140 > 0 and knock.max140 >= 0x20
    if timer_like and blocked.nz140 == 0 then
      log("#   +0x140: WAKEUP TIMER. Non-zero after a knockdown, zero while")
      log("#   blocking. PlayerAbsolute.P1_GUARDING/P2_GUARDING are wrong and")
      log("#   dummyState.lua is reading a wakeup countdown as 'is guarding'.")
    elseif guard_like then
      log("#   +0x140: GUARDING FLAG. Non-zero while blocking, zero after a")
      log("#   knockdown. Player.WAKEUP_TIMER is wrong -- the 0x30 written at")
      log("#   0x0249BA lands somewhere that does not persist.")
    elseif blocked.nz140 > 0 and knock.nz140 > 0 then
      log("#   +0x140: non-zero in BOTH. Dual-purpose, or neither name is right.")
      log("#   Do not pick one on this evidence.")
    else
      log("#   +0x140: never non-zero in either scenario. BOTH names unsupported.")
    end
  end

  -- Q2.
  local any_freeze, any_dec = 0, 0
  for _, f in ipairs(findings) do
    any_freeze = any_freeze + f.freeze_ticks
    any_dec = any_dec + f.blockstun_in_freeze
  end
  if any_freeze == 0 then
    log("#   hitfreeze never observed non-zero -- Q2 NOT ANSWERED by this run.")
  elseif any_dec > 0 then
    log(("#   blockstun DOES tick during hitfreeze (%d of %d frozen ticks)."):format(any_dec, any_freeze))
    log("#   The panel's hitfreeze and blockstun segments OVERLAP; drawing them")
    log("#   end to end and summing overstates time-to-actionable.")
  else
    log(("#   blockstun did NOT tick during hitfreeze (0 of %d frozen ticks)."):format(any_freeze))
    log("#   The panel's consecutive segments are right; the ROM ladder reading")
    log("#   (0x158 decremented before the 0x5C gate) does not tell the whole story.")
  end

  -- The instrument must be able to fail: with no frozen ticks and no samples,
  -- every line above would be vacuous.
  -- What +0x140 actually did, stated as an observation rather than a name.
  for _, f in ipairs(findings) do
    log(("#   +0x140 during '%s': %s"):format(f.name, f.vals ~= "" and f.vals or "always 0"))
  end
  log("#   A byte that holds a small CONSTANT and never counts down is neither")
  log("#   a 48-tick wakeup timer nor a plain guarding boolean.")

  Dev.check(run, #findings == #SCENARIOS, "both scenarios ran")
  Dev.check(run, any_freeze > 0, "hitfreeze was actually observed (Q2 is answerable)")
  -- Deliberately NOT asserted as a pass/fail: whether the knockdown landed is
  -- reported so a run that failed to knock down is visible rather than silent.
  if knock then
    log(("#   knockdown scenario reached 'waking' on %d ticks"):format(knock.waking_ticks))
  end
  Dev.finish(run)
end

start_scenario()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  tick = tick + 1
  local s = SCENARIOS[scen_i]

  samples[#samples + 1] = {
    t = tick - rel_start,
    st1      = rb(P.BLOCKING_OR_HIT_FLAG),
    freeze   = rb(P.HITFREEZE_TIMER),
    blockstun= rb(0x158),
    w140     = rb(0x140),
    invuln   = rb(P.INVULN_TIMER),
    throwinv = rb(P.THROW_INVULN_TIMER),
    -- ACTION_STATE is how the game itself says "waking" (0x02020200) vs
    -- "hit" (0x02020400). Without it the knockdown scenario cannot be
    -- distinguished from an ordinary hit, and a run that never knocked
    -- anyone down would look exactly like a run that disproved the wakeup
    -- timer. Gate on what the game publishes.
    astate   = memory.readdword(P1 + P.ACTION_STATE),
  }

  if (tick - rel_start) > MAX_TICKS then
    report(s)
    scen_i = scen_i + 1
    if scen_i > #SCENARIOS then done = true; finish() else start_scenario() end
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close" end
  elseif phase == "close" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(P1) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "engage"; p2_ticks_left = 4 end
  elseif phase == "engage" then
    -- P1 holds away to block, or does nothing so the sweep lands.
    if s.block then
      local away = (p1_facing() == 1) and keys1.left or keys1.right
      if away then set[away] = true end
    end
    if p2_ticks_left <= 0 and ((tick - rel_start) % 24) == 0 then p2_ticks_left = 4 end
    if p2_ticks_left > 0 then
      if s.crouch then set[keys2.down] = true end
      set[keys2[s.attack]] = true
      p2_ticks_left = p2_ticks_left - 1
    end
  end
  joypad.set(set)
end)
