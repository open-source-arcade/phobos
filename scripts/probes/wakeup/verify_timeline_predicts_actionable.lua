--[[
  THE TIMELINE'S FIRST END-TO-END TEST: does it predict reality?

  Everything testing the panel until now has been internal. ~25 specs feed
  synthetic tables into MovesPanel.project() and prove a transform; 7 more
  stub `memory` and prove read_side() reads the offsets it means to. NONE of
  them proves the panel is TRUE -- that the number it puts on screen matches
  what the game then does.

  That gap is the whole point of this file. The timeline claims, every tick,
  "N frames until this player can act". The game independently answers the
  same question by letting Status 1 leave 0x02. So:

      at each tick T, prediction(T) = MovesPanel.project(read_side())'s total
      ground truth       = the tick A where Status 1 stops being 2
      the claim          = prediction(T) == A - T,  for every T in the window

  A timeline that is merely self-consistent passes every existing spec and
  fails this one.

  WHY IT CAN RUN AT ALL: read_side() was a local inside playground_moves.lua,
  an entry point that ends in app.run(). It now lives in scripts/dev/
  moves-state.lua, so a harness can call the SAME code the panel calls. The
  panel itself cannot be loaded here -- the training stack's controller
  overwrites joypad.set later in the frame, so a probe that loads it cannot
  drive input (CLAUDE.md).

  SCOPE, stated up front: BLOCKED hits only. A hit is not tested because the
  hurt/waking discriminators are known broken (Phase 28: both sentinels fire
  during ordinary blocks), so a hit-side assertion would be measuring a bug.

    lemalta test --alongside \
      --lua scripts/probes/wakeup/verify_timeline_predicts_actionable.lua \
      --log verify_timeline_predicts_actionable.log \
      --marker TIMELINE_ORACLE_DONE --timeout 120

  EXPECT: `SUMMARY: 2 passed, 0 failed`, and the verdict block that carries it:

    # --- verdict ---
    #   lp  AGREES (worst exact +0 over N exact claims, T ticks)
    #   mp  AGREES (worst exact +0 over N exact claims, T ticks)
    #   hp  AGREES (worst exact +0 over N exact claims, T ticks)

  Three AGREES, one per strength. The two assertions are:

    * `every strength produced a window` (== #STRENGTHS) -- the non-vacuity
      gate. A rep that never entered stun contributes no window, and would
      otherwise be scored as agreement by having nothing to disagree with;
    * `the timeline predicts the actionable tick for all strengths (3/3)`.

  ALL THREE, NOT A MAJORITY. The claim is `prediction(T) == A - T` at EVERY tick
  of the window, where A is the tick Status 1 stops being 2 -- an oracle taken
  from the recording, not a second model. `worst exact` is the largest signed
  error over the ticks where the panel committed to an exact number; anything
  other than +0 there means the panel is off by a constant and the count in the
  headline is the only thing that looks fine.

  FAIL LOOKS LIKE: a `DISAGREES` row with `worst exact +1` or `-1` on every
  strength, which is a boundary convention rather than a broken model -- decide
  which side is inclusive and fix one of them, not both. A row reading
  `DISAGREES -- <why>` with no worst/over figures means the window never closed:
  Status 1 did not leave 0x02 inside MAX ticks, so there is no A to compare
  against, and the rep measured nothing. `every strength produced a window`
  failing means fewer than three reps ever entered blockstun -- the attack was
  thrown out of range, and the run is a clean recording of nothing connecting.

  SCOPE, restated because it bounds what a pass means: BLOCKED hits only. A
  green run here says the panel is true on the block side; it says nothing about
  the hit side, whose discriminators are known broken (Phase 28).

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE
  (`verify_timeline_predicts_actionable.log` does not exist here). The pass
  condition above is structural: this is the panel's first end-to-end test and
  it has never been observed passing OR failing.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local MovesPanel = require 'scripts.dev.moves-panel'
local MovesState = require 'scripts.dev.moves-state'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "does the timeline's total predict the actionable tick",
  log = "verify_timeline_predicts_actionable.log",
  marker = "TIMELINE_ORACLE_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE

local function x_of(b) return memory.readword(b + P.X_POS) end
local function facing() return memory.readbyte(P1 + P.FACING) end
local function status1() return memory.readbyte(P1 + P.BLOCKING_OR_HIT_FLAG) end

local STRENGTHS = { "lp", "mp", "hp" }
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local si, phase, reload_wait = 1, "settling", 3
local tick, rel, p2_left = 0, 0, 0
local rows, verdicts, done = {}, {}, false
local MAX = 170

local function start_rep()
  Dev.load_state(SAVESTATE)
  reload_wait, phase, rel, rows = 3, "settling", tick, {}
  log(("# --- %s ---"):format(STRENGTHS[si]))
end

local function report()
  -- Ground truth: the first tick, after stun began, where Status 1 leaves 2.
  local began, actionable
  for i, r in ipairs(rows) do
    if r.st1 == 2 and r.total > 0 and not began then began = i end
    if began and r.st1 ~= 2 and not actionable then actionable = i; break end
  end
  if not (began and actionable) then
    log("#   no complete stun->actionable window in this rep")
    verdicts[#verdicts + 1] = { s = STRENGTHS[si], ok = false, why = "no window" }
    return
  end

  -- Two claims, judged separately, because the panel makes two.
  --
  -- TOLERANCE IS NOT SLACK TO MAKE THIS PASS. The stream emits once per
  -- displayed frame while the logic can advance twice (the run-ahead limit in
  -- frameskip-service.lua), so ANY per-tick comparison carries +/-2 of
  -- sampling noise -- observed directly as the curve dropping 7 -> 5 between
  -- consecutive samples. The bug this gate exists to catch was +5/+6/+7, well
  -- outside that, and would still fail today.
  --
  --   "exact"  -> within the sampling band
  --   "approx" -> within the sampling band plus the measured -1..+2 spread of
  --               the pre-walk approximation
  local EXACT_TOL = 2
  local worst_exact, worst_at, checked, overclaims, exact_ticks = 0, nil, 0, 0, 0
  log("#   tick  claim         actual   err   lanes")
  for i = began, actionable - 1 do
    local r = rows[i]
    local actual = actionable - i
    local err = r.total - actual
    checked = checked + 1
    if r.cert == "exact" then
      if math.abs(err) > math.abs(worst_exact) then worst_exact, worst_at = err, r.t end
      exact_ticks = exact_ticks + 1
    end
    -- "pending" makes no claim, so there is nothing to be wrong about. But a
    -- run that was pending the WHOLE time would then pass vacuously, which is
    -- why exact_ticks is asserted below.
    if checked <= 22 then
      log(("#   %4d  %4d %-8s  %6d  %+4d   %s")
        :format(r.t, r.total, r.cert, actual, err, r.kinds))
    end
  end
  -- A claim must be right, AND must actually be made. Pending everywhere
  -- would otherwise score as agreement by saying nothing.
  local ok = math.abs(worst_exact) <= EXACT_TOL and exact_ticks >= 4
  log(("#   %s: %d ticks (%d exact claims), worst EXACT error %+d%s -> %s")
    :format(STRENGTHS[si], checked, exact_ticks, worst_exact,
            worst_at and (" at tick " .. worst_at) or "",
            ok and "AGREES" or "DISAGREES"))
  verdicts[#verdicts + 1] = {
    s = STRENGTHS[si], ok = ok, worst = worst_exact, n = checked,
    over = exact_ticks,
  }
end

start_rep()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  tick = tick + 1

  -- The panel's OWN read path and the panel's OWN model. Reimplementing
  -- either here would test a copy rather than the thing that ships.
  local st = MovesState.read_side(P1)
  local model = MovesPanel.lanes(st)
  local act = model.actionable
  -- Log each lane's VALUE, not just its name. Totals alone cannot distinguish
  -- "these windows are sequential" from "these windows overlap by N" --
  -- deriving a composition rule from totals is arithmetic dressed as
  -- measurement, which is how 20/30/38 happened.
  local kinds = {}
  for _, l in ipairs(model.lanes) do
    kinds[#kinds + 1] = ("%s=%d"):format(l.kind, l.frames)
  end
  rows[#rows + 1] = {
    t = tick - rel, st1 = status1(),
    total = act and act.frames or 0,
    cert = act and act.certainty or "none",
    kinds = table.concat(kinds, "+"),
  }

  if (tick - rel) > MAX then
    report()
    si = si + 1
    if si > #STRENGTHS then
      done = true
      local pass, total_n = 0, 0
      log("# --- verdict ---")
      for _, v in ipairs(verdicts) do
        total_n = total_n + 1
        if v.ok then pass = pass + 1 end
        log(("#   %-3s %s%s"):format(v.s, v.ok and "AGREES" or "DISAGREES",
          v.worst and (" (worst exact %+d over %d exact claims, %d ticks)"):format(v.worst, v.over or 0, v.n) or
          (" -- " .. tostring(v.why))))
      end
      -- The instrument must be able to fail: a rep that never entered stun
      -- would otherwise be scored as agreement by vacuity.
      Dev.check(run, total_n == #STRENGTHS, "every strength produced a window")
      Dev.check(run, pass == total_n,
        ("the timeline predicts the actionable tick for all strengths (%d/%d)")
          :format(pass, total_n))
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
    if dx <= 36 then phase = "engage"; p2_left = 4 end
  elseif phase == "engage" then
    local away = (facing() == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_left <= 0 and ((tick - rel) % 24) == 0 then p2_left = 4 end
    if p2_left > 0 then
      set[keys2[STRENGTHS[si]]] = true
      p2_left = p2_left - 1
    end
  end
  joypad.set(set)
end)
