--[[
  Does the PANEL receive the roll lanes during a real knockdown?

  THE LAST UNTESTED LINK. verify_panel_feed.lua checks the transport with
  literals and proves a publication expires; wakeup_model_spec.lua checks the
  knockdown rules with literals; record_animation_roll.lua drives a real roll and
  checks the slide against ROM. Nothing yet joins them: no run drives a sweep and
  asserts that what the panel ends up holding is the roll.

  That gap matters because it is exactly where a silent failure lives. If
  phase-feed's observe() read one wrong offset -- a stale field name, a byte
  that moved -- every unit test above still passes and the panel just quietly
  shows nothing during a knockdown. "The panel draws" and "the panel draws the
  right thing" are different claims.

  WHAT IT DOES. Drives the same sweep record_animation_roll.lua uses, and
  subscribes a second callback to the tick service alongside the recorder's --
  the service is a subscribe model, so this does not displace the recording.
  Each tick it publishes through the real feed and reads back what the panel
  would draw, then compares the two afterwards.

  THE CONTROL IS THE NEUTRAL STRETCH. "The panel had lanes during the
  knockdown" is worth nothing on its own: a feed that published a fixed lane
  every tick would pass it. The first sixty ticks of this scenario are neutral
  approach, and the panel must hold NOTHING through them. Lanes appearing is
  only evidence if their absence was also observed.

  PUBLISHING INSIDE A ROLLOUT is fine here and is not what a live session does.
  The Lua tier is forced to OBSERVER for the rollout's duration, which refuses
  memory WRITES; publishing reads memory and calls into C++, so it is allowed.
  A real session publishes from live play instead.

    VSAV_ROLL_CHAR=zabel lemalta test --alongside \
      --lua scripts/probes/engine/verify_panel_knockdown.lua \
      --log panel_knockdown-zabel.log --marker PANEL_KD_DONE --timeout 300

  EXPECT: `SUMMARY: 12 passed, 0 failed` on a current run, from a REAL driven
  knockdown. The lines that carry it:

    # neutral: 89 tick(s), 0 of them published lanes
    # downed: 32 tick(s), 32 published lanes, max 2 lane(s) at once
    #   lanes 'roll slide+roll recovery' on 27 tick(s)
    # this character's roll is kind=physics

  THE NEUTRAL CONTROL IS THE LOAD-BEARING LINE. `0 of them published lanes` is
  what makes everything below it mean something: a feed that published
  unconditionally would satisfy "the panel received lanes while P1 was DOWN"
  perfectly. Read the neutral count first, then the downed one.

  A `roll slide` lane must appear by name -- that is what says the ROLL is
  being drawn rather than some other model that happens to produce lanes.

  THE EXACT-COUNTDOWN CHECK IS PER ROLL KIND, so it is character-dependent by
  design: `kind=physics` and `kind=animation` give the panel an exact figure,
  and the assertion is worded for whichever kind the loaded character has.

  [MEASURED 2026-08-02/03] three logs beside this file, one per roll kind,
  which is the right shape for a per-character rule:

    zabel     kind=animation   12 passed, 0 failed   36 exact tick(s)
    morrigan  kind=timer       12 passed, 0 failed   45 exact tick(s)
    bulleta   kind=physics     11 passed, 0 failed   24 exact tick(s)

  Bulleta's 11 is not a failure -- that log predates the segment-stagger check
  and ran one assertion fewer.

  ==========================================================================
  DO NOT READ `panel_knockdown.log` (THE UN-SUFFIXED ONE). It carries
  `SUMMARY: 9 passed, 1 failed` and it is neither current nor reproducible:
  this probe's log name is `"panel_knockdown-" .. slug .. ".log"` with `slug`
  forced non-empty, so NO code path can emit the bare name any more. Its lone
  FAIL tests an assertion that has since been INVERTED -- its message string no
  longer exists in this file. It is a 2026-08-02 Zabel run superseded the same
  day by `panel_knockdown-zabel.log` at 12/12. `tools/probe_headers.py
  --stale-logs` lists it for exactly this reason.
  ==========================================================================

  FAIL LOOKS LIKE: `the feed ran during the rollout (0 ticks)` -- the
  subscription never fired and every count below is vacuous. `P1 was knocked
  down (MOVE_SUBSTATE 4)` failing -- the sweep missed, so nobody got hit and
  the lane checks would have passed on an empty run. `a neutral player
  publishes NO lanes (82 did)` -- the control is gone. And the quiet one:
  `a 'roll slide' lane reached the panel` failing while the panel DID receive
  lanes means it is drawing a model, just not the roll.

]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'
local Scenario  = require 'scripts.dev.scenario'
local Feed      = require 'scripts.state.phase-feed'
local WakeupModel = require 'scripts.state.wakeup-model'

-- Parameterised the same way record_animation_roll.lua is, and for the same
-- reason: which character is loaded decides which branch of the assertions
-- below applies, so it must be chosen rather than assumed. Default zabel
-- (ANIMATION kind); pass morrigan for the TIMER kind.
local want = (os.getenv("VSAV_ROLL_CHAR") or "zabel"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "the panel receives the roll lanes during a real knockdown",
  log = "panel_knockdown-" .. slug .. ".log", marker = "PANEL_KD_DONE",
  savestate = want,
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs observable-rollout support"); Dev.finish(run); return
end
if type(vsav) ~= "table" or not vsav.publishlanes or not vsav.publishedlanes then
  Dev.check(run, false, "this build exposes vsav.publishlanes / publishedlanes")
  Dev.finish(run); return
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

-- A SECOND subscriber on the same tick service the recorder uses. Publish, then
-- read back what the panel would draw, and keep both next to the state that
-- produced them so a disagreement can be pointed at a tick.
local seen = {}
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end
local unsub = frameskip.get_current_frame_frameskip_data():subscribe(function()
  Feed.publish()
  local got = vsav.publishedlanes(0, 4)
  local labels = {}
  if got then
    for _, l in ipairs(got.lanes) do labels[#labels + 1] = l.label end
  end
  seen[#seen + 1] = {
    substate  = memory.readbyte(P1 + P.MOVE_SUBSTATE),
    landed    = memory.readbyte(P1 + P.LANDED_STATE),
    n         = got and #got.lanes or 0,
    labels    = table.concat(labels, "+"),
    actionable = got and got.actionable and got.actionable.frames or nil,
    -- The segment geometry as the panel receives it, so a chain drawn from a
    -- common origin is visible in the data rather than only on screen.
    starts = (function()
      local t = {}
      if got then for _, l in ipairs(got.lanes) do t[#t + 1] = l.start or 0 end end
      return table.concat(t, ",")
    end)(),
    -- The same thing as READABLE GEOMETRY: "down 0..9 | slide 11..35". This is
    -- the check a person can make without pixels -- whether the chain lines up
    -- end to end and whether its far edge is the actionable moment. A bug that
    -- puts every segment at 0 is obvious here in a way a count is not.
    geom = (function()
      local t = {}
      if got then
        for _, l in ipairs(got.lanes) do
          local st = l.start or 0
          if l.frames then
            t[#t + 1] = ("%s %d..%d"):format(l.label, st, st + l.frames)
          else
            -- No length means the model is withholding, and the segment has no
            -- far edge to draw. Say so rather than inventing one.
            t[#t + 1] = ("%s %d..? pending"):format(l.label, st)
          end
        end
      end
      return table.concat(t, " | ")
    end)(),
    span = got and got.span or 0,
  }
end)

rec:start()
local r = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()
if unsub then unsub() end

Dev.check(run, r and r.restored, "the rollout restored the machine")
Dev.check(run, #seen > 0, ("the feed ran during the rollout (%d ticks)"):format(#seen))
if #seen == 0 then Dev.finish(run); return end

-- Did the knockdown happen at all? Without this the lane checks below could
-- pass vacuously on a run where nobody got hit.
local kd, downed = false, false
for _, s in ipairs(seen) do
  if s.substate == 4  then kd = true end
  if s.substate == 10 then downed = true end
end
Dev.check(run, kd, "P1 was knocked down (MOVE_SUBSTATE 4)")
Dev.check(run, downed, "P1 reached the downed/get-up machine (MOVE_SUBSTATE 10)")

-- THE CONTROL. Neutral must publish nothing, or "lanes during the knockdown"
-- is not evidence of anything.
local neutral_ticks, neutral_with_lanes = 0, 0
for _, s in ipairs(seen) do
  if s.substate == 0 then
    neutral_ticks = neutral_ticks + 1
    if s.n > 0 then neutral_with_lanes = neutral_with_lanes + 1 end
  end
end
log(("# neutral: %d tick(s), %d of them published lanes")
  :format(neutral_ticks, neutral_with_lanes))
Dev.check(run, neutral_ticks > 10,
  ("there was a neutral stretch to act as the control (%d ticks)"):format(neutral_ticks))
Dev.check(run, neutral_with_lanes == 0,
  ("a neutral player publishes NO lanes (%d did)"):format(neutral_with_lanes))

-- The measurement: what did the panel hold while P1 was down?
local downed_ticks, downed_with_lanes, max_lanes = 0, 0, 0
local label_set, exact_claims = {}, 0
for _, s in ipairs(seen) do
  if s.substate == 10 then
    downed_ticks = downed_ticks + 1
    if s.n > 0 then
      downed_with_lanes = downed_with_lanes + 1
      if s.n > max_lanes then max_lanes = s.n end
      label_set[s.labels] = (label_set[s.labels] or 0) + 1
    end
    if s.actionable then exact_claims = exact_claims + 1 end
  end
end

log(("# downed: %d tick(s), %d published lanes, max %d lane(s) at once")
  :format(downed_ticks, downed_with_lanes, max_lanes))
for combo, n in pairs(label_set) do
  log(("#   lanes '%s' on %d tick(s)"):format(combo, n))
end
log(("# the panel carried an exact actionable figure on %d downed tick(s)")
  :format(exact_claims))

Dev.check(run, downed_with_lanes > 0,
  "the panel received lanes while P1 was DOWN -- the model reaches the panel")
Dev.check(run, downed_with_lanes >= math.floor(downed_ticks / 2),
  ("lanes were held for most of the knockdown (%d of %d)")
    :format(downed_with_lanes, downed_ticks))

-- The roll specifically, not just "something". The model labels the slide
-- "roll slide"; seeing it is the difference between the panel showing A model
-- and showing THIS one.
local saw_slide = false
for combo in pairs(label_set) do
  if combo:find("roll slide", 1, true) then saw_slide = true end
end
Dev.check(run, saw_slide,
  "a 'roll slide' lane reached the panel -- it is the ROLL being drawn")

-- THE CHAIN ARRIVES AS A CHAIN. Every lane starting at 0 is exactly what the
-- old shape produced, and it drew a sequence as three simultaneous windows.
-- At least one downed tick must show a segment that has NOT started yet.
local staggered, widest = 0, 0
for _, s0 in ipairs(seen) do
  if s0.substate == 10 and s0.n > 1 then
    if s0.starts and s0.starts:find("[1-9]") then staggered = staggered + 1 end
    if s0.span > widest then widest = s0.span end
  end
end
log(("# ticks whose segments were staggered: %d ; widest span %d")
  :format(staggered, widest))

-- THE GEOMETRY, one line per phase of the downed machine.
--
-- Printed at the FIRST tick of each LANDED_STATE run rather than every tick:
-- inside a phase the numbers just count down, so every tick would bury the one
-- thing worth reading -- the shape of the chain at each stage. Read it as
-- "label start..end", offsets in ticks from that moment.
--
-- What correct looks like: each segment starting where the previous ends, and
-- the far edge of the last one equal to the actionable claim. All segments
-- starting at 0 is the bug this batch fixed.
log("# segment geometry, at the first tick of each phase:")
local prev_landed = nil
for _, s0 in ipairs(seen) do
  if s0.substate == 10 and s0.landed ~= prev_landed then
    prev_landed = s0.landed
    log(("#   LANDED_STATE %-2d  %s%s")
      :format(s0.landed,
              s0.geom ~= "" and s0.geom or "(no segments)",
              s0.actionable and ("   -> actionable in " .. s0.actionable) or ""))
  end
end
Dev.check(run, staggered > 0,
  ("segments arrive with STAGGERED starts, not all from one edge (%d tick(s))")
    :format(staggered))

-- EVERY mechanism now gives the panel an exact countdown.
--
-- This check used to assert the opposite for the animation and physics kinds,
-- and it was right at the time: the model's only remainder was +0x26 counting
-- down, which only the timer kind arms. That is no longer the boundary. The
-- animation kind's remainder comes from the frame cursor (+0x1C/+0x20) plus the
-- rest of the block, and the physics kind's from running the integrator forward
-- -- both the game's own arithmetic on bytes already on screen, and both
-- verified tick by tick for all fifteen characters
-- (scripts/probes/wakeup/verify_wakeup_countdown.lua).
--
-- So the assertion inverts: a figure is expected, whoever is loaded.
local dec = WakeupModel.decoded_for(memory.readbyte(P1 + P.CHAR_ID))
Dev.check(run, dec ~= nil, "the ROM decode covers the loaded character")
if dec then
  log(("# this character's roll is kind=%s"):format(dec.kind))
  Dev.check(run, exact_claims > 0,
    ("a %s-kind roll gives the panel an exact countdown (%d tick(s))")
      :format(dec.kind, exact_claims))
end

Dev.finish(run)
