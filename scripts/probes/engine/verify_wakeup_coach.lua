--[[
  Does the coach judge a REAL knockdown?

  The state machine is specced with literals (scripts/tests/wakeup_coach_spec.lua).
  What that cannot check is whether the live half feeds it anything true: whether
  `downed` tracks the actual sub-states, whether the actionable figure arrives at
  all, and whether a button press is seen on the tick it happens.

  So this drives a knockdown, presses on a KNOWN tick relative to the moment the
  model says the player becomes actionable, and asserts the verdict says what
  that press was.

  THE CONTROL is a second knockdown where nothing is pressed. "It produced a
  verdict" is worth nothing on its own -- a machine that always answered "exact"
  would pass a single-case check. The two runs must disagree, and disagree in the
  direction the inputs did.

    VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
      --lua scripts/probes/engine/verify_wakeup_coach.lua \
      --log wakeup_coach.log --marker COACH_DONE --timeout 250

  EXPECT: `SUMMARY: 9 passed, 0 failed`, from TWO knockdowns that must be
  judged differently:

    # early run: pressed at tick 146, countdown then 3, verdict 3 ticks early
    # silent run: verdict nothing was pressed

  THE SECOND RUN IS THE CONTROL AND IT IS THE LOAD-BEARING ONE. A coach that
  returned "early" for everything would pass every check about the first run;
  what stops that is `the two knockdowns are judged differently, so the input
  is what decided it`. Read that line first.

  `drift 0` is the other claim: the model kept ONE answer for the whole
  knockdown rather than recomputing a different actionable tick as the
  countdown ran down.

  [MEASURED 2026-08-03] `wakeup_coach.log` beside this file (Morrigan): 9
  passed, 0 failed; pressed at tick 146 with the countdown reading 3, verdict
  `3 ticks early`, `delta -3`, `drift 0`; the silent run returned `none` and
  carried no number.

  FAIL LOOKS LIKE: `pressed at tick nil, countdown then nil, verdict none` --
  the knockdown never happened or the actionable figure never arrived, so
  there was nothing to judge. `the speed stayed pinned at 0 ... (byte 6)` is
  the documented regression where a frame is two ticks. A nonzero drift with
  `#   drift: tick N: ... remaining 26 -> 149 (was 148)` lines above it is the
  model changing its answer mid-knockdown. And the control failing -- the
  silent run reporting early or late, or both runs agreeing -- means the input
  is not what decided the verdict, which voids the run rather than failing it.

]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Feed      = require 'scripts.state.phase-feed'
local Coach     = require 'scripts.state.wakeup-coach'

local run = Dev.begin{
  title = "the coach judges a real knockdown",
  log = "wakeup_coach.log", marker = "COACH_DONE",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6
local p2dir = key("P2 " .. (p2_toward == 4 and "Left" or "Right"))
local SPEED_ADDR = MemoryMap.SYSTEM_BASE + 0x116

-- Drive one knockdown. `press_at` is how many ticks BEFORE the model's actionable
-- moment to press -- 0 means on it, 3 means three ticks early, nil means never.
--
-- Gated on the model's own countdown rather than on a tick count, because the
-- chain length is per-character and depends on whether the defender rolled.
local function knockdown(press_at)
  local s = Coach.new()
  local pressed_tick, actionable_at = nil, nil
  local lastAbs, drifts = nil, {}

  -- PUBLISH FROM THE SERVICE, not from the frame boundary.
  --
  -- This used to call Feed.publish() inline below, which COMPUTES the model at
  -- the boundary -- a different point in the tick from the hook the live stack
  -- uses (0x008E26, post-dispatch). The countdown read there moved 26, 24, 22,
  -- 20, 20, 18 while the tick counter advanced by one each time, so the implied
  -- actionable tick alternated: drift 12.
  --
  -- It is not the clock. verify_tick_sampling measured one frameadvance to be
  -- exactly one logic tick (205 of 205 at speed 0) and the service to fire
  -- exactly once per tick (206 seen once, none twice). What differs is WHERE in
  -- the tick the projection is computed.
  local frameskip = require 'scripts.core.frameskip-service'
  if frameskip.registerStart then frameskip.registerStart() end
  local unsubPub = frameskip.get_current_frame_frameskip_data():subscribe(function()
    Feed.publish()
  end)

  local function tick(keys)
    -- RE-ASSERT THE SPEED EVERY TICK. Dev.begin pins it once and says so:
    -- "the game rewrites this byte on round start and menu transitions", and
    -- re-asserting is left to callers that care. This one cares, and did not --
    -- so the run was at speed 6, where a frame computes TWO logic ticks.
    --
    -- The symptom was the drift counter: `remaining` fell 26, 24, 22, 20 while
    -- the step counter advanced by one, so the absolute actionable tick
    -- alternated 149/148 and the verdict was measured in frames against a model
    -- answering in ticks. The live coach is unaffected -- it steps off the
    -- frameskip service, which fires per TICK -- but a probe that drives frames
    -- itself has to pin the two together.
    pcall(memory.writebyte, SPEED_ADDR, 0)
    pcall(joypad.set, keys or {})
    local ev = Coach.observe(0)
    -- WHERE the model moves its own answer, not just how often. `tick + remaining`
    -- is an ABSOLUTE tick and must not change while one knockdown runs.
    if ev.downed and type(ev.actionable) == "number" then
      local abs = s.tick + 1 + ev.actionable
      if lastAbs and abs ~= lastAbs and #drifts < 8 then
        drifts[#drifts + 1] = ("tick %d: landed %d, remaining %d -> %d (was %d)")
          :format(s.tick + 1, memory.readbyte(P1 + P.LANDED_STATE),
                  ev.actionable, abs, lastAbs)
      end
      lastAbs = abs
    end
    -- The probe presses, so it also knows when: joypad.getdown reads the pad,
    -- which a scripted press does not go through.
    if keys and keys.__pressed then ev.pressed = true end
    Coach.step(s, ev)
    emu.frameadvance()
    return ev
  end

  for _ = 1, 40 do tick{ [p2dir] = true } end
  for _ = 1, 6  do tick{ [key("P2 Down")] = true, [key("P2 Strong Kick")] = true } end

  for _ = 1, 300 do
    local ev = Coach.observe(0)
    local keys = {}
    -- Press when the countdown reaches the chosen offset.
    if press_at and pressed_tick == nil and type(ev.actionable) == "number"
       and ev.actionable <= press_at then
      keys[key("P1 Weak Punch")] = true
      keys.__pressed = true
      pressed_tick = s.tick + 1
      actionable_at = ev.actionable
    end
    tick(keys)
    if s.phase == "verdict" then break end
  end
  if unsubPub then unsubPub() end
  return s, pressed_tick, actionable_at, drifts
end

-- 1. PRESSED THREE TICKS EARLY.
local early, pt, at, drifts = knockdown(3)
for _, d in ipairs(drifts) do log("#   drift: " .. d) end
log(("# early run: pressed at tick %s, countdown then %s, verdict %s")
  :format(tostring(pt), tostring(at), early.verdict and early.verdict.text or "none"))
Dev.check(run, memory.readbyte(SPEED_ADDR) == 0,
  ("the speed stayed pinned at 0, so a frame is one tick (byte %d)")
    :format(memory.readbyte(SPEED_ADDR)))
Dev.check(run, early.verdict ~= nil, "the coach produced a verdict")
if early.verdict then
  Dev.check(run, early.verdict.outcome == "early",
    ("pressing while the countdown still read %s is EARLY (got %s: %s)")
      :format(tostring(at), early.verdict.outcome, early.verdict.text))
  -- The magnitude, not just the direction: it should be about the offset asked
  -- for. Exactness is not asserted -- the press lands on the tick AFTER the one
  -- observed, which is the same one-frame lead a fill policy needs.
  Dev.check(run, early.verdict.delta ~= nil and early.verdict.delta < 0
                 and early.verdict.delta >= -6,
    ("and by roughly the offset asked for (delta %s)")
      :format(tostring(early.verdict.delta)))
  -- DRIFT IS ZERO, AND IT IS ASSERTED. This was `[OPEN]` at 12, logged rather
  -- than asserted while the cause was unknown; it is now known and fixed above,
  -- so a return of it is a regression and should say so.
  --
  -- The cause was not the clock -- one frameadvance IS one logic tick at speed
  -- 0, and the service fires exactly once per tick, both measured in
  -- verify_tick_sampling. It was WHERE the projection is computed: at the frame
  -- boundary the countdown read 26, 24, 22, 20, 20, 18 while the tick advanced
  -- by one each time.
  Dev.check(run, early.drift == 0,
    ("the model kept one answer for the whole knockdown (drift %d)")
      :format(early.drift))
end

-- 2. THE CONTROL: the same knockdown with nothing pressed. Without this, a coach
-- that always answered "early" would pass everything above.
local silent = knockdown(nil)
log(("# silent run: verdict %s")
  :format(silent.verdict and silent.verdict.text or "none"))
Dev.check(run, silent.verdict ~= nil, "the silent run produced a verdict too")
if silent.verdict then
  Dev.check(run, silent.verdict.outcome == "none",
    ("pressing nothing is reported as such, not as a late press (got %s)")
      :format(silent.verdict.outcome))
  Dev.check(run, silent.verdict.delta == nil,
    "and carries no number, because there is nothing to measure")
end

-- The two runs must actually disagree -- the whole point of the control.
if early.verdict and silent.verdict then
  Dev.check(run, early.verdict.outcome ~= silent.verdict.outcome,
    "the two knockdowns are judged differently, so the input is what decided it")
end

Dev.finish(run)
