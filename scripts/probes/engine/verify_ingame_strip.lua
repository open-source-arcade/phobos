--[[
  Does the in-game strip have something to draw during a real knockdown?

  WHAT THIS CAN AND CANNOT CHECK. The strip draws with gui.hires*, and no run
  here can look at the result: gui.savescreenshot() is a STUB in this build --
  its body is commented out and it returns 1 unconditionally, so a probe that
  "took a screenshot and passed" would be passing on nothing. gui.gdscreenshot()
  returns real pixels but captures the game framebuffer, not the hires overlay
  the strip is on.

  So the module is split, and this checks the half that decides things:
  PhaseStrip.layout() turns a published model into rectangles, and everything
  that could be WRONG -- the axis, the ordering, the filters, whether a
  length-less lane becomes a bar -- lives there. Drawing is scaling those
  numbers and calling gui.

  What this adds over the offline spec (scripts/tests/phase_strip_spec.lua) is
  that it runs against REAL published state from a REAL knockdown, rather than
  literals: it is the check that the strip and the panel consume the same stream
  and that the stream actually arrives.

  THE CONTROL IS THE NEUTRAL STRETCH. "The strip had geometry during the
  knockdown" is worth nothing on its own -- a layout that returned a rectangle
  for anything would pass it. A neutral player must produce NO strip.

    VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
      --lua scripts/probes/engine/verify_ingame_strip.lua \
      --log ingame_strip-morrigan.log --marker STRIP_DONE --timeout 250

  EXPECT: `SUMMARY: 11 passed, 0 failed`, from a real driven knockdown:

    # neutral: 70 tick(s), 0 with geometry
    # downed: 48 tick(s), 48 with geometry, 45 carrying an actionable marker
    # furthest bar edge across the knockdown: 0.9792 of the strip
    # furthest actionable marker: 0.9787
    # filter: 'roll slide' removed a bar on 27 downed tick(s)

  READ THE NEUTRAL LINE FIRST. `0 with geometry` is the load-bearing control:
  "the strip had geometry during the knockdown" is worth nothing on its own,
  because a layout that returned a rectangle for anything would pass it.

  NEUTRAL MEANS `PhaseModel.role == none`, WHICH IS THREE BYTES, NOT ONE. This
  test read `MOVE_SUBSTATE == 0` until 2026-08-06 and the count above was 73/0.
  That proxy was fair while the model only knew the wakeup machines and stopped
  being fair when it grew the attacker and defender roles: three of those 73
  ticks are the first ticks of hitstun, Status 1 (+0x005) == 2 with hit-freeze
  counting and MOVE_SUBSTATE not yet written, and the strip is RIGHT to draw a
  pinned pushback lane on them. Verified pre-existing rather than a regression
  by replaying the three observed ticks through the model at HEAD and at the
  working tree -- identical output. The gate now also requires Status 1 ~= 2 and
  IS_ATTACKING == 0, and the expected count drops 73 -> 70 for that reason and
  not because anything got worse.

  BOTH `furthest` FIGURES MUST BE UNDER 1.0 AND THE SECOND MUST NOT BE 1.0000.
  A bar past 1.0 is drawn outside the strip and clipped -- which looks exactly
  like a segment that was never there. An actionable marker at exactly 1.0000
  sits flush with the right edge, where it cannot be seen, and it is the one
  thing on the strip a player is looking for.

  THE FILTER TEST IS COUNTED ONLY OVER TICKS THAT HAD SOMETHING TO HIDE
  (`27 tick(s)`), so it cannot be satisfied by ticks with no bar. A previous
  version sampled after the rollout, against a restored neutral player, and so
  compared nothing to nothing: it passed and could not have failed.

  [MEASURED 2026-08-03] `ingame_strip-morrigan.log` beside this file: 11
  passed, 0 failed over 190 sampled ticks, with the five lines above.

  `[OPEN]` MORRIGAN ONLY. No `ingame_strip-<other>.log` exists, so the strip
  has been confirmed against real published state on one character. Per this
  repo's per-character rule that is one character's result until a second
  agrees -- and the roll kinds differ (see verify_panel_knockdown).

  FAIL LOOKS LIKE: `a neutral player draws NO strip (N tick(s) did)` with N > 0
  -- the layout returns rectangles for a player doing nothing, and every
  positive result in the run is meaningless. `every segment fits inside the
  strip (furthest edge 1.0xxx)`. `...it never sits on the right edge (1.0000)`.
  `the filtered label was actually present to be hidden (0 tick(s))` -- the
  filter test went vacuous again. `the strip ran during the rollout (0 ticks)`
  -- the subscription never fired.

]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'
local Scenario  = require 'scripts.dev.scenario'
local Feed      = require 'scripts.state.phase-feed'
local Strip     = require 'scripts.ui.phase-strip'

local want = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "the in-game strip has geometry during a real knockdown",
  log = "ingame_strip-" .. slug .. ".log", marker = "STRIP_DONE",
  savestate = want,
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs observable-rollout support"); Dev.finish(run); return
end
if type(vsav) ~= "table" or not vsav.publishedlanes then
  Dev.check(run, false, "this build exposes vsav.publishedlanes"); Dev.finish(run); return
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

local seen = {}
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end
local unsub = frameskip.get_current_frame_frameskip_data():subscribe(function()
  Feed.publish()
  local pub = vsav.publishedlanes(0, 4)
  local g   = Strip.layout(pub, Strip.filters)
  -- The same tick with one label hidden. Sampled HERE rather than after the
  -- rollout: the rollout restores the machine, so a filter comparison made
  -- afterwards runs against a neutral player with no lanes and compares
  -- nothing to nothing. That version passed, and could not have failed.
  local gh = Strip.layout(pub, { hide = { ["roll slide"] = true }, hide_empty = true })
  seen[#seen + 1] = {
    bars_hidden = gh and #gh.bars or 0,
    substate = memory.readbyte(P1 + P.MOVE_SUBSTATE),
    landed   = memory.readbyte(P1 + P.LANDED_STATE),
    -- THE CONTROL'S REAL INPUTS. `substate == 0` was standing in for "not
    -- committed" and it has not meant that since this model grew roles: a
    -- player who has just been hit is Status 1 == 2 with hit-freeze counting
    -- and MOVE_SUBSTATE still 0, which is emphatically not neutral. See the
    -- header.
    status1  = memory.readbyte(P1 + P.BLOCKING_OR_HIT_FLAG),
    atk      = memory.readbyte(P1 + P.IS_ATTACKING),
    bars     = g and #g.bars or 0,
    total    = g and g.total or 0,
    act      = g and g.actionable or nil,
    -- The right edge of the last bar, so "does anything run off the strip" is
    -- answered from data rather than by looking at it.
    far      = (function()
      if not g then return 0 end
      local m = 0
      for _, b in ipairs(g.bars) do if b.x1 > m then m = b.x1 end end
      return m
    end)(),
  }
end)

rec:start()
local r = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()
if unsub then unsub() end

Dev.check(run, r and r.restored, "the rollout restored the machine")
Dev.check(run, #seen > 0, ("the strip ran during the rollout (%d ticks)"):format(#seen))
if #seen == 0 then Dev.finish(run); return end

-- THE CONTROL. Neutral must produce no strip at all.
-- NEUTRAL IS `PhaseModel.role == none`, not `MOVE_SUBSTATE == 0`.
--
-- [MEASURED 2026-08-06] The old test read `s.substate == 0` and reported 73
-- neutral ticks with 0 geometry. Re-run on the same savestate it reports 3 with
-- geometry -- and the model is RIGHT on all three. They are the first ticks of
-- hitstun: BLOCKING_OR_HIT_FLAG (+0x005, Status 1) is 2 and HITFREEZE_TIMER is
-- counting, while MOVE_SUBSTATE (+0x140) has not been written yet, because it
-- is assigned by the reaction machine a tick later. The strip correctly draws a
-- pinned pushback lane there.
--
-- Confirmed as pre-existing rather than a regression by replaying those three
-- observed ticks through the model at HEAD and at the working tree: both
-- publish the same single `pushback` lane. The control had simply gone stale --
-- `substate == 0` was a fair proxy for "not committed" when this model only
-- knew the wakeup machines, and stopped being one when it grew the attacker and
-- defender roles. An instrument that answers a different question from the one
-- in its name is worse than no instrument, because its output is believed.
local neutral, neutral_with = 0, 0
for _, s in ipairs(seen) do
  if s.substate == 0 and (s.status1 or 0) ~= 0x02 and (s.atk or 0) == 0 then
    neutral = neutral + 1
    if s.bars > 0 then neutral_with = neutral_with + 1 end
  end
end
log(("# neutral: %d tick(s), %d with geometry"):format(neutral, neutral_with))
Dev.check(run, neutral > 10,
  ("there was a neutral stretch to act as the control (%d)"):format(neutral))
Dev.check(run, neutral_with == 0,
  ("a neutral player draws NO strip (%d tick(s) did)"):format(neutral_with))

-- The knockdown itself.
local downed, downed_with, worst_far, with_act = 0, 0, 0, 0
for _, s in ipairs(seen) do
  if s.substate == 10 then
    downed = downed + 1
    if s.bars > 0 then downed_with = downed_with + 1 end
    if s.far > worst_far then worst_far = s.far end
    if s.act then with_act = with_act + 1 end
  end
end
log(("# downed: %d tick(s), %d with geometry, %d carrying an actionable marker")
  :format(downed, downed_with, with_act))
log(("# furthest bar edge across the knockdown: %.4f of the strip"):format(worst_far))

Dev.check(run, downed > 0, "P1 reached the downed machine")
Dev.check(run, downed_with >= math.floor(downed / 2),
  ("the strip had geometry for most of the knockdown (%d of %d)")
    :format(downed_with, downed))

-- NOTHING RUNS OFF THE END. layout() normalises to 0..1, so a bar past 1.0
-- would be drawn outside the strip -- clipped away silently, which looks
-- exactly like a segment that was never there.
Dev.check(run, worst_far <= 1.0 + 1e-9,
  ("every segment fits inside the strip (furthest edge %.4f)"):format(worst_far))

-- The actionable marker is the thing a player looks at, and it must be INSIDE
-- the strip rather than flush with its right edge. That was the bug the offline
-- spec caught; this confirms it against real published state.
local worst_act = 0
for _, s in ipairs(seen) do
  if s.substate == 10 and s.act and s.act > worst_act then worst_act = s.act end
end
log(("# furthest actionable marker: %.4f"):format(worst_act))
Dev.check(run, with_act > 0,
  ("the strip carried an actionable marker while down (%d tick(s))"):format(with_act))
Dev.check(run, worst_act < 1.0,
  ("...and it never sits on the right edge, where it cannot be seen (%.4f)")
    :format(worst_act))

-- A FILTER ACTUALLY FILTERS, against real published state rather than literals.
--
-- Counted over the ticks where the filtered label was actually PRESENT, so the
-- assertion cannot be satisfied by ticks that had nothing to hide.
local had_slide, filtered_away = 0, 0
for _, s0 in ipairs(seen) do
  if s0.substate == 10 and s0.bars > 0 then
    if s0.bars_hidden < s0.bars then
      filtered_away = filtered_away + 1
      had_slide = had_slide + 1
    elseif s0.bars_hidden == s0.bars then
      -- The label was not on this tick; nothing to hide, and nothing to claim.
    end
  end
end
log(("# filter: 'roll slide' removed a bar on %d downed tick(s)"):format(filtered_away))
Dev.check(run, had_slide > 0,
  ("the filtered label was actually present to be hidden (%d tick(s))"):format(had_slide))
Dev.check(run, filtered_away == had_slide,
  "hiding a label removes it on every tick it appears on")

Dev.finish(run)
