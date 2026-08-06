--[[
  Does the wakeup model actually reach the C++ panel, and does it EXPIRE?

  WHAT THIS COVERS. fbneo-rr's timeline panel now prefers a model published from
  Lua (vsav.publishlanes) over its own, which describes the block machine and
  knows nothing about knockdowns. scripts/state/phase-feed.lua does the
  publishing. This checks the whole path end to end, without a screenshot:
  publish, read back with vsav.publishedlanes, compare.

  THE EXPIRY IS THE PART WORTH TESTING. A frozen projection on screen looks
  exactly like a live one, so "the panel shows something" is not evidence the
  feed is running. The publication is stamped with the game's logic tick and
  ignored once it is more than a few ticks old; this drives the game forward
  WITHOUT publishing and asserts the read-back goes nil. A staleness window that
  never closes is the failure mode that would otherwise ship silently.

  IT ALSO CHECKS THAT A PENDING LANE STAYS PENDING. The model says "I cannot
  say" by carrying no frame count, and the C++ side stores that as a zero. If
  the round trip returned 0 instead of nil, "not knowable" would render as
  "free next tick" -- the opposite claim, and a plausible-looking one.

    lemalta test --alongside --lua scripts/probes/engine/verify_panel_feed.lua \
      --log panel_feed.log --marker PANEL_FEED_DONE --timeout 200

  EXPECT: `SUMMARY: 17 passed, 0 failed`, ending with the live line:

    # live publication: 0 lane(s), span 0, actionable none

  TWO CLAIMS CARRY THIS FILE and neither is the count. First, EXPIRY:
  `STALE after 12 unpublished frames -- the panel stops drawing it`. A
  publication that never goes stale is a frozen projection that looks exactly
  like a live one on screen, which is the single most misleading thing this
  transport could do. Second, the NEUTRAL control: `a neutral player publishes
  no lanes (0)` -- a transport that published one fixed lane every tick would
  satisfy every round-trip check above it.

  The round-trip checks are about not silently improving the data: a PENDING
  lane must come back with NO frame count rather than zero ("not knowable" is
  not "free next tick"), publishing no skips must read back as NO CLAIM rather
  than "none are skipped", and `actionable.exact = true` with no figure must be
  downgraded rather than believed.

  [MEASURED 2026-08-03] `panel_feed.log` beside this file: 17 passed, 0 failed.
  Note the log predates a rename -- it reads `wakeup-feed.publish() restores a
  fresh publication` where this file now says `phase-feed.publish()`. Same
  check, older module name; the counts still match.

  FAIL LOOKS LIKE: `a PENDING lane reads back with no frame count, not zero`
  failing -- the transport invented a number. `a future segment keeps its
  offset (got 0)` -- the chain collapsed to a common origin, so every bar draws
  from the same edge and the move reads as simultaneous. `STALE after 12
  unpublished frames` failing -- nothing expires. `a neutral player publishes
  no lanes (1)` -- the phantom lane on an idle panel.

]]
local Dev  = require 'scripts.dev.harness'
local Feed = require 'scripts.state.phase-feed'

local run = Dev.begin{
  title = "the wakeup model reaches the panel, and expires when it stops",
  log = "panel_feed.log", marker = "PANEL_FEED_DONE",
  savestate = "zabel",
  require = { in_match = true },
}
if not run then return end
local log = run.log

if type(vsav) ~= "table" or not vsav.publishlanes or not vsav.publishedlanes then
  Dev.check(run, false, "this build exposes vsav.publishlanes / publishedlanes")
  Dev.finish(run); return
end

local kinds = vsav.lanekinds()

-- 1. A hand-built publication round-trips. Literals, so the assertion is about
--    the transport and not about whatever the game happens to be doing.
vsav.publishlanes{
  player = 0,
  lanes = {
    { label = "down",  frames = 10, kind = kinds.envelope },
    -- starts where "down" ends: a sequence, not a companion
    { label = "slide", kind = kinds.envelope, pending = true, start = 10 },
  },
  span = 10,
  actionable = { frames = 34, exact = true },
}
local got = vsav.publishedlanes(0)
Dev.check(run, got ~= nil, "a published model reads back")
if got then
  Dev.check(run, #got.lanes == 2, ("both lanes survived (%d)"):format(#got.lanes))
  Dev.check(run, got.lanes[1].label == "down" and got.lanes[1].frames == 10,
    "a lane with a count keeps its label and its count")
  -- The one that matters: pending must NOT come back as 0.
  Dev.check(run, got.lanes[2].pending == true and got.lanes[2].frames == nil,
    "a PENDING lane reads back with no frame count, not zero")
  Dev.check(run, got.span == 10, "the span survived")
  -- SEGMENT OFFSETS survive the trip. A chain published with starts and read
  -- back with all-zero starts would render exactly like the bug this replaced:
  -- every bar from the same edge, a sequence looking simultaneous.
  Dev.check(run, got.lanes[1].start == 0, "a running segment reads back start 0")
  Dev.check(run, got.lanes[2].start == 10,
    ("a future segment keeps its offset (got %s)"):format(tostring(got.lanes[2].start)))
  Dev.check(run, got.actionable ~= nil and got.actionable.frames == 34
                 and got.actionable.exact == true,
    "the actionable claim survived, exact")
end

-- 1b. THE SKIP CLAIM round-trips, and its two "nothing" cases stay distinct.
--
-- The panel shades ticks the game computes but never draws. An empty list and
-- no claim at all look identical in the data and mean opposite things -- "all
-- of these are drawn" versus "I did not look" -- so `skip_span` carries the
-- difference and this checks it survives rather than collapsing.
vsav.publishlanes{
  player = 0,
  lanes = { { label = "roll", frames = 12, kind = kinds.envelope } },
  span = 12,
  skips = { 1, 3, 7 }, skip_span = 12,
}
local sk = vsav.publishedlanes(0)
Dev.check(run, sk ~= nil and sk.skip_span == 12,
  ("the skip horizon survived (%s)"):format(sk and tostring(sk.skip_span)))
Dev.check(run, sk and sk.skips and #sk.skips == 3
               and sk.skips[1] == 1 and sk.skips[2] == 3 and sk.skips[3] == 7,
  "the skipped offsets come back as they went in, in order")

-- NO CLAIM. Publishing without skips must not read back as "everything ahead
-- is drawn": span 0 is what says nothing was asserted.
vsav.publishlanes{
  player = 0,
  lanes = { { label = "roll", frames = 12, kind = kinds.envelope } },
  span = 12,
}
local nc = vsav.publishedlanes(0)
Dev.check(run, nc ~= nil and nc.skip_span == 0 and nc.skips and #nc.skips == 0,
  "publishing no skips reads back as NO CLAIM, not as 'none are skipped'")

-- An offset past the horizon is not stored as a bit that will be read back
-- inside a shorter span later. Out of range is dropped, not wrapped.
vsav.publishlanes{
  player = 0,
  lanes = { { label = "roll", frames = 12, kind = kinds.envelope } },
  span = 12, skips = { 0, 40, -3 }, skip_span = 8,
}
local oo = vsav.publishedlanes(0)
Dev.check(run, oo and oo.skips and #oo.skips == 1 and oo.skips[1] == 0,
  ("out-of-range offsets are dropped, not wrapped (%d kept)")
    :format(oo and oo.skips and #oo.skips or -1))

-- 2. Exactness is not taken on the caller's word. A caller claiming exact
--    while omitting the number gets "?" rather than a zero -- rule 2.
vsav.publishlanes{
  player = 1,
  lanes = { { label = "roll", kind = kinds.envelope, pending = true } },
  actionable = { exact = true },        -- no frames
}
local p2 = vsav.publishedlanes(1)
Dev.check(run, p2 ~= nil and p2.actionable ~= nil
               and p2.actionable.exact == false,
  "actionable.exact = true with no figure is downgraded, not believed")

-- 3. IT EXPIRES. Advance the game without publishing and the read-back must go
--    nil. Done with an explicit small window so the check does not depend on
--    the panel's default staying 8 forever.
local before = vsav.publishedlanes(0, 4)
for _ = 1, 12 do emu.frameadvance() end
local after = vsav.publishedlanes(0, 4)
Dev.check(run, before ~= nil, "fresh within the window before advancing")
Dev.check(run, after == nil,
  "STALE after 12 unpublished frames -- the panel stops drawing it")

-- 4. And the real feed republishes it, so a running script keeps the panel live.
Feed.publish()
Dev.check(run, vsav.publishedlanes(0, 4) ~= nil,
  "phase-feed.publish() restores a fresh publication")

local live = vsav.publishedlanes(0, 4)
log(("# live publication: %d lane(s), span %s, actionable %s")
  :format(live and #live.lanes or -1,
          tostring(live and live.span),
          live and live.actionable and tostring(live.actionable.frames) or "none"))

-- This savestate is NEUTRAL, and a neutral player must project nothing at all
-- -- rule 3, and the reason an idle panel once showed a phantom "pushback 11".
-- So zero lanes here is the assertion, not a disappointment.
Dev.check(run, live ~= nil and #live.lanes == 0,
  ("a neutral player publishes no lanes (%d)"):format(live and #live.lanes or -1))

-- WHAT THIS PROBE DOES NOT COVER, stated rather than left to be assumed: the
-- feed's observe() reading a real KNOCKDOWN. The transport is checked above with
-- literals, the model's knockdown rules have their own specs
-- (scripts/tests/wakeup_model_spec.lua), and every offset observe() uses comes
-- from memory-map.lua rather than being retyped here -- but no run yet drives a
-- sweep and watches the panel receive the roll lanes. That is the next check to
-- write, and record_animation_roll.lua already builds the situation it needs.

Dev.finish(run)
