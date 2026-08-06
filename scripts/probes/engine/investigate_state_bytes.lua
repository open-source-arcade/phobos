--[[
  What ARE the Status 1 / Status 2 / LANDED_STATE combinations, for a block, a
  hit, and a knockdown?

  TWO OPEN ITEMS, ONE CAPTURE.

  (1) ACTION_STATE is not a field. Read as a dword at player+0x004 it spans
      0x004..0x007, i.e. [0x004][Status 1][Status 2][LANDED_STATE], verified
      7/7 in Phase 28. So the codebase's two sentinels are compound tests:

        0x02020400 "currently hit"  = st1=2, st2=0x04, landed=0
        0x02020200 "waking up"      = st1=2, st2=0x02, landed=0

      and BOTH were observed during ordinary BLOCKED hits, in a run containing
      no knockdown and no hitstun at all. The panel's labels ride on them. The
      fix is to test the three bytes separately -- which needs the real hit and
      wakeup combinations, and this run has never contained either.

  (2) +0x140 is a SUB-STATE INDEX into a 28-entry jump table at 0x0247FE
      (Phase 29), not a timer and not a guard flag. Only three of the 28 have
      ever been seen live: 2 while blocking, 4 and 10 while hit. The wakeup
      batch at 0x0249BA writes 0x30, which IS a real entry (case_24), so the
      down/wakeup handlers are in there unobserved.

  THE HARD PART IS PRODUCING A KNOCKDOWN, and the last attempt failed silently:
  Morrigan's crouching HK just traded as a normal hit, ACTION_STATE never
  reached waking, and the run would have read as a clean disproof if the probe
  had not gated on it. Demitri's 2HK is the known knockdown (Phase 25), and P1
  is Demitri in this savestate -- so for the knockdown scenario the DEFENDER is
  P2 and both sides are recorded every tick.

  Reports DISTINCT byte triples per scenario. No inference: the table is the
  finding.

    lemalta test --alongside --lua scripts/probes/engine/investigate_state_bytes.lua \
      --log investigate_state_bytes.log --marker STATE_BYTES_DONE --timeout 150

  EXPECT, in the log body -- `SUMMARY: 4 passed, 0 failed` says the sweeps
  landed, not what they found. The answer is the summary table:

    #   situation      MO attacking      DE attacking      agree
    #   block          2                 2                 YES
    #   hit            (none/0)          (none/0)          YES
    #   knockdown      4,10              4,10              YES

  THE `agree` COLUMN IS THE QUESTION. All YES means the `+0x140` sub-state
  values are ENGINE behaviour -- the same whichever character is attacking. A
  single NO is not a bug, it is the other answer: those values would then be
  one character's arrangement, and every conclusion drawn from a Demitri-only
  capture would be a local rule published as a global one.

  THE KNOCKDOWN GATE IS `LANDED_STATE >= 6`, DELIBERATELY NOT `ACTION_STATE ==
  0x02020200` -- that sentinel is the thing this run discredits, so gating on
  it would assume the answer. And it is paired with a negative control, `a
  plain hit does NOT reach knockdown depth`, without which the gate could be
  satisfied by anything at all.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE.
  `investigate_state_bytes.log` does not exist in `scripts/probes/engine/`. A
  healthy 2026-07-31 run survives at the PRE-MOVE path
  `scripts/investigate_state_bytes.log` -- 4 passed, 0 failed, the table above
  with three YES, and `deepest LANDED_STATE: hit 4/4, knockdown 8/8`. It
  predates the move into `probes/engine/`, so it is a run of a relocated copy
  rather than evidence about this file today.

  FAIL LOOKS LIKE: `deepest LANDED_STATE: ... knockdown 4/4` -- the sweep
  traded as a normal hit and never knocked down, which is the silent failure a
  previous attempt hit with Morrigan's crouching HK. A hit reaching >= 6 --
  then `LANDED_STATE` is not the ladder assumed and the gate proves nothing.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "status1/status2/landed byte combinations for block, hit, knockdown",
  log = "investigate_state_bytes.log",
  marker = "STATE_BYTES_DONE",
  savestate = SAVESTATE,
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE

local function rb(base, off) return memory.readbyte(base + off) end
local function x_of(b) return memory.readword(b + P.X_POS) end
local function facing(base) return memory.readbyte(base + P.FACING) end

-- BOTH ROLE ASSIGNMENTS, because one attacker proves nothing about the game.
-- Every retraction in docs/move-record-notes.md is the same shape: one
-- character's arrangement published as a property of VSAV. The first run of
-- this probe had Morrigan attacking in every scenario; swapping the roles
-- gives Demitri attacking and Morrigan defending, from the same savestate.
--
-- If +0x140's values (0 hit / 2 block / 4,10 knockdown) are engine behaviour
-- they hold in both directions. If they are Demitri's arrangement, they will
-- not, and that is the finding.
local function scenarios_for(atk, def, label)
  return {
    { name = label .. ":block",     attacker = atk, defender = def,
      button = "hp", crouch = false, hold_away = true },
    { name = label .. ":hit",       attacker = atk, defender = def,
      button = "hp", crouch = false, hold_away = false },
    -- The sweep. 2HK knocks down for the roster generally, and Demitri's is
    -- the one confirmed in Phase 25.
    { name = label .. ":knockdown", attacker = atk, defender = def,
      button = "hk", crouch = true,  hold_away = false },
  }
end

local SCENARIOS = {}
for _, s in ipairs(scenarios_for(2, P1, "MOatk")) do SCENARIOS[#SCENARIOS+1] = s end
for _, s in ipairs(scenarios_for(1, P2, "DEatk")) do SCENARIOS[#SCENARIOS+1] = s end

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local si, phase, reload_wait, atk_left = 1, "settling", 3, 0
local tick, rel, done = 0, 0, false
local MAX = 220
local seen = {}      -- scenario -> key -> {count, first_tick}
local w140 = {}      -- scenario -> value -> count
local waking_ticks = {}
local max_landed = {}   -- deepest LANDED_STATE reached, per scenario

local function start_rep()
  Dev.load_state(SAVESTATE)
  reload_wait, phase, rel = 3, "settling", tick
  local s = SCENARIOS[si]
  seen[s.name] = {}
  w140[s.name] = {}
  waking_ticks[s.name] = 0
  max_landed[s.name] = 0
  log(("# --- %s (defender = %s) ---"):format(
    s.name, s.defender == P1 and "P1" or "P2"))
end

local function report(s)
  local keys = {}
  for k in pairs(seen[s.name]) do keys[#keys + 1] = k end
  table.sort(keys)
  log("#   st1  st2  landed   +0x140   dword       ticks   first")
  for _, k in ipairs(keys) do
    local e = seen[s.name][k]
    log(("#   %3d  %3d  %6d   %6d   0x%08X  %5d   %5d")
      :format(e.st1, e.st2, e.landed, e.w140, e.dword, e.count, e.first))
  end
  local vals = {}
  for v, n in pairs(w140[s.name]) do vals[#vals + 1] = ("%d(x%d)"):format(v, n) end
  table.sort(vals)
  log(("#   %s: +0x140 values seen: %s"):format(s.name,
    #vals > 0 and table.concat(vals, " ") or "(none)"))
  log(("#   %s: ACTION_STATE==0x02020200 on %d ticks"):format(
    s.name, waking_ticks[s.name]))
end

start_rep()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  tick = tick + 1
  local s = SCENARIOS[si]
  local d = s.defender

  local st1    = rb(d, P.BLOCKING_OR_HIT_FLAG)
  local st2    = rb(d, P.ACTION_SUB_STATE)
  local landed = rb(d, P.LANDED_STATE)
  local v140   = rb(d, 0x140)
  local dword  = memory.readdword(d + P.ACTION_STATE)

  -- Only record while something is happening; neutral would swamp the table.
  if st1 ~= 0 or st2 ~= 0 or v140 ~= 0 then
    local key = string.format("%02X-%02X-%02X-%02X", st1, st2, landed, v140)
    local e = seen[s.name][key]
    if not e then
      seen[s.name][key] = { st1 = st1, st2 = st2, landed = landed,
                            w140 = v140, dword = dword, count = 1,
                            first = tick - rel }
    else e.count = e.count + 1 end
    if v140 ~= 0 then w140[s.name][v140] = (w140[s.name][v140] or 0) + 1 end
  end
  if dword == 0x02020200 then waking_ticks[s.name] = waking_ticks[s.name] + 1 end
  if landed > max_landed[s.name] then max_landed[s.name] = landed end

  if (tick - rel) > MAX then
    report(s)
    si = si + 1
    if si > #SCENARIOS then
      done = true
      log("# --- summary ---")
      -- The instrument must prove it could have failed: a knockdown scenario
      -- that never knocked anyone down looks exactly like a disproof.
      -- Compare the +0x140 sets across the two attackers. This is the actual
      -- question: engine behaviour, or Demitri's arrangement?
      local function setstr(name)
        local vals = {}
        for v in pairs(w140[name] or {}) do vals[#vals+1] = v end
        table.sort(vals)
        return table.concat(vals, ",")
      end
      log("#   situation      MO attacking      DE attacking      agree")
      local agree = 0
      for _, kind in ipairs({ "block", "hit", "knockdown" }) do
        local a, b = setstr("MOatk:" .. kind), setstr("DEatk:" .. kind)
        local ok = (a == b)
        if ok then agree = agree + 1 end
        log(("#   %-12s   %-16s  %-16s  %s")
          :format(kind, a == "" and "(none/0)" or a,
                  b == "" and "(none/0)" or b, ok and "YES" or "NO"))
      end

      -- DID A KNOCKDOWN REALLY HAPPEN? Gate on LANDED_STATE's depth, not on
      -- ACTION_STATE == 0x02020200. That sentinel is the one this run
      -- discredits, and it earned that: it fired ZERO times on a genuine
      -- Morrigan knockdown while firing during ordinary blocks. Using it as
      -- the gate reported a real knockdown as a failure.
      --
      -- LANDED_STATE is a different byte and a different ladder: it reaches 4
      -- on a hit and 6-8 on a knockdown, so "deeper than a hit" is evidence
      -- independent of the +0x140 values under test.
      log(("#   deepest LANDED_STATE: hit %d/%d, knockdown %d/%d (MO/DE attacking)")
        :format(max_landed["MOatk:hit"] or 0, max_landed["DEatk:hit"] or 0,
                max_landed["MOatk:knockdown"] or 0, max_landed["DEatk:knockdown"] or 0))
      Dev.check(run, (max_landed["MOatk:knockdown"] or 0) >= 6,
        "Morrigan-attacking sweep really knocked down (LANDED_STATE >= 6)")
      Dev.check(run, (max_landed["DEatk:knockdown"] or 0) >= 6,
        "Demitri-attacking sweep really knocked down (LANDED_STATE >= 6)")
      -- ...and a plain hit must NOT reach that depth, or the check above is
      -- satisfied by anything at all.
      Dev.check(run, (max_landed["MOatk:hit"] or 9) < 6 and (max_landed["DEatk:hit"] or 9) < 6,
        "a plain hit does NOT reach knockdown depth")
      Dev.check(run, agree == 3,
        ("+0x140 sets agree across BOTH attackers in all 3 situations (%d/3)")
          :format(agree))
      Dev.finish(run)
    else start_rep() end
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close" end
  elseif phase == "close" then
    set[keys1.right] = true; set[keys2.left] = true
    local dx = x_of(P1) - x_of(P2)
    if dx < 0 then dx = -dx end
    if dx <= 34 then phase = "engage"; atk_left = 4 end
  elseif phase == "engage" then
    if s.hold_away then
      -- Away is relative to the DEFENDER's own facing, not P1's - the whole
      -- point of this run is that the defender is not always P1.
      local dk = (s.defender == P1) and keys1 or keys2
      local away = (facing(s.defender) == 1) and dk.left or dk.right
      if away then set[away] = true end
    end
    if atk_left <= 0 and ((tick - rel) % 26) == 0 then atk_left = 4 end
    if atk_left > 0 then
      local k = (s.attacker == 1) and keys1 or keys2
      if s.crouch then set[k.down] = true end
      set[k[s.button]] = true
      atk_left = atk_left - 1
    end
  end
  joypad.set(set)
end)
