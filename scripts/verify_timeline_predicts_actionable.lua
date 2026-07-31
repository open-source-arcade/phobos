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
      --lua scripts/verify_timeline_predicts_actionable.lua \
      --log verify_timeline_predicts_actionable.log \
      --marker TIMELINE_ORACLE_DONE --timeout 120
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

  local worst, worst_at, checked = 0, nil, 0
  log("#   tick  predicted  actual-remaining  err   segments")
  for i = began, actionable - 1 do
    local r = rows[i]
    local actual = actionable - i
    local err = r.total - actual
    if math.abs(err) > math.abs(worst) then worst, worst_at = err, r.t end
    checked = checked + 1
    if checked <= 24 then
      log(("#   %4d  %9d  %16d  %+4d   %s")
        :format(r.t, r.total, actual, err, r.kinds))
    end
  end
  local ok = math.abs(worst) <= 1
  log(("#   %s: %d ticks checked, worst error %+d%s -> %s")
    :format(STRENGTHS[si], checked, worst,
            worst_at and (" at tick " .. worst_at) or "",
            ok and "AGREES" or "DISAGREES"))
  verdicts[#verdicts + 1] = { s = STRENGTHS[si], ok = ok, worst = worst, n = checked }
end

start_rep()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  tick = tick + 1

  -- The panel's OWN read path and the panel's OWN projection. Reimplementing
  -- either here would test a copy rather than the thing that ships.
  local st = MovesState.read_side(P1)
  local segs, total = MovesPanel.project(st)
  -- Log each segment's VALUE, not just its name. The totals alone cannot
  -- distinguish "these windows are sequential" from "these windows overlap by
  -- N" -- deriving a composition rule from totals would be arithmetic dressed
  -- up as measurement.
  local kinds = {}
  for _, sg in ipairs(segs) do
    kinds[#kinds + 1] = ("%s=%d%s"):format(sg.kind, sg.frames,
      sg.counts_as and ("(+%d)"):format(sg.counts_as) or "")
  end
  rows[#rows + 1] = {
    t = tick - rel, st1 = status1(), total = total or 0,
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
          v.worst and (" (worst %+d over %d ticks)"):format(v.worst, v.n) or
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
