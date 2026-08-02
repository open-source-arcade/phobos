--[[
  Is the mid-slide countdown right on EVERY tick, for all three mechanisms?

  WHAT THIS GATES. The model can now say how much of the roll slide is left for
  every character, not just the three whose handler arms +0x26. The other two
  mechanisms are read from the game's own state:

    animation  the cursor says which frame record is current (+0x1C) and how
               many ticks remain of it (+0x20); the rest of the block is ROM
    physics    run the integrator forward from the CURRENT Y velocity and
               position -- the same four adds and a compare the game runs

  Both are derivations, not estimates, so they are checkable to the tick.

  THE CHECK IS THE ONLY ONE WORTH MAKING. A countdown that is merely plausible
  -- starts near the right number, ends near zero -- is exactly what this
  project has shipped wrong before. So this asserts the STRONGEST form: at every
  tick of the slide, the model's claim must equal the ticks actually remaining,
  which is known afterwards because the recording says when the phase ended.

      claimed(tick i)  ==  last_slide_tick - i + 1

  Off by a constant anywhere and it fails; off by one only at the boundary and
  it fails. There is no tolerance and no fitting.

  IT ALSO CHECKS THE COUNTDOWN IS MONOTONE. A remainder that jumps around while
  averaging out would satisfy a start-and-end check and be useless to read.

    VSAV_ROLL_CHAR=bulleta lemalta test --alongside \
      --lua scripts/probes/wakeup/verify_slide_countdown.lua \
      --log slide_countdown-bulleta.log --marker COUNTDOWN_DONE --timeout 300
]]
local Dev         = require 'scripts.dev.harness'
local MemoryMap   = require 'scripts.state.memory-map'
local Observers   = require 'scripts.state.observers'
local Recorder    = require 'scripts.dev.recorder'
local Scenario    = require 'scripts.dev.scenario'
local WakeupModel = require 'scripts.state.wakeup-model'

local want = (os.getenv("VSAV_ROLL_CHAR") or "zabel"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "the mid-slide countdown, checked on every tick",
  log = "slide_countdown-" .. slug .. ".log", marker = "COUNTDOWN_DONE",
  savestate = want,
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs observable-rollout support"); Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6
local APPROACH, HORIZON = 60, 130
local plan = {}
for i = 1, APPROACH do plan[i] = Scenario.row{ p2 = { dir = p2_toward } } end
for i = 1, HORIZON do
  local p1 = (i > 12) and { dir = p2_toward, lp = (i % 2 == 0) } or nil
  plan[APPROACH + i] = Scenario.row{
    p1 = p1, p2 = { dir = i < 4 and 2 or 5, hk = i < 4 },
  }
end

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.WAKEUP, name = slug }
rec:start()
local r = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()

Dev.check(run, r and r.restored, "the rollout restored the machine")

local defender = memory.readbyte(P1 + P.CHAR_ID)
local dec = WakeupModel.decoded_for(defender)
Dev.check(run, dec ~= nil, "the ROM decode covers this character")
if not dec then Dev.finish(run); return end
log(("# %s: kind=%s, slide=%s ticks, in LANDED_STATE %d")
  :format(slug, dec.kind, tostring(dec.slide), dec.slide_state))

-- The slide's real extent, from the recording. This is the oracle the model's
-- per-tick claims are measured against, and it is observed rather than
-- predicted.
local first, last = nil, nil
for i, row in ipairs(rec.rows) do
  if row.substate == 10 and (row.landed or 0) == dec.slide_state then
    if not first then first = i end
    last = i
  end
end
Dev.check(run, first ~= nil,
  ("the slide phase (LANDED_STATE %d) was entered"):format(dec.slide_state))
if not first then Dev.finish(run); return end
log(("# slide ran rows %d..%d (%d ticks)"):format(first, last, last - first + 1))

-- Replay each tick through the model and compare its claim with the truth.
local checked, wrong, first_wrong = 0, 0, nil
local prev, monotone = nil, true
for i = first, last do
  local m = WakeupModel.lanes(rec.rows[i])
  local claim = nil
  for _, l in ipairs(m.lanes) do
    if l.kind == WakeupModel.KIND.roll_slide and l.exact then claim = l.frames end
  end
  local truth = last - i + 1
  checked = checked + 1
  if claim ~= truth then
    wrong = wrong + 1
    if not first_wrong then
      first_wrong = ("row %d: claimed %s, actually %d left")
        :format(i, tostring(claim), truth)
    end
  end
  if prev and claim and claim >= prev then monotone = false end
  prev = claim
end

log(("# %d slide tick(s) checked, %d wrong"):format(checked, wrong))
if first_wrong then log("#   first disagreement: " .. first_wrong) end

Dev.check(run, checked > 3,
  ("there were enough slide ticks to be worth checking (%d)"):format(checked))
Dev.check(run, wrong == 0,
  ("the countdown is exact on EVERY slide tick (%d of %d wrong)")
    :format(wrong, checked))
Dev.check(run, monotone,
  "the countdown decreases every tick -- it reads as a countdown, not as noise")

Dev.finish(run)
