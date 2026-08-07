--[[
  The slim in-game strip: what the panel shows, on the game screen.

  WAS `wakeup-strip.lua`, renamed with the feed. Nothing in here was ever
  wakeup-specific -- it renders whatever segments arrive -- so the rename cost
  one line of behaviour and removed a name that claimed a scope the module does
  not have. It now draws the attacker's startup / active / recovery and the
  defender's reaction / pushback / block-stun as readily as a knockdown, and it
  needed no new code to do it, which is the argument for having split geometry
  from meaning in the first place.

  The ImGui panel lives in a second window, which is the wrong place to read
  during play -- you are looking at the game. This draws the same segments over
  the game itself, on the hires "overlay" layer so a wide strip is not clamped
  to the 384px game width.

  THE SAME SEGMENT STREAM, deliberately. It reads `vsav.publishedlanes` -- what
  the model already published for the panel -- rather than calling the model
  again. Two surfaces computing the same thing separately is how they come to
  disagree, and a disagreement between the strip and the panel would be a bug
  nobody could see was a bug.

  GEOMETRY IS PURE AND SEPARATE FROM DRAWING. `layout()` takes a published model
  and returns rectangles in 0..1; `draw()` scales them and calls gui.hires*.
  That is the only reason any of this is testable: the C++ lane rules were wrong
  four times because they could only be checked by looking at them.
]]

local WakeupCoach = require 'scripts.state.wakeup-coach'
local PhaseFeed   = require 'scripts.state.phase-feed'
-- The legend does not live on the game any more, and it is no longer derived
-- from what happens to be on screen: it is the PERMANENT full key, handed to
-- the margin band. `legend_entries()` is all that is left of it here. See "the
-- legend" below.
local Margin      = require 'scripts.ui.margin'
-- For `advantage_for` only -- the seat-change rule. The strip still computes no
-- figure of its own; it re-reads one the model already produced.
local PhaseModel  = require 'scripts.state.phase-model'

local PhaseStrip = {}

-- WHAT TO SHOW. Filters are by LABEL, not by the panel's kind enum -- kind is
-- about colour (four bands) and several unrelated segments share one. The label
-- is the thing a person means when they say "hide the recovery".
--
-- An empty `only` means "everything"; `hide` wins over `only`.
PhaseStrip.filters = {
  only       = nil,     -- e.g. { ["roll slide"] = true }
  hide       = {},      -- e.g. { ["reversal"] = true }
  hide_empty = true,    -- drop lanes with nothing to say
}

-- How many draws `P1 FREE` stays up after the strip empties. See `free_hold`.
PhaseStrip.FREE_HOLD = 14

-- THE STRIP DISAPPEARS AT THE EXACT MOMENT IT MATTERS, so something replaces it.
--
-- `PhaseModel.role` is `attacking` only while `IS_ATTACKING` is non-zero, and
-- the settled finding is that IS_ATTACKING's run IS `block_end` -- the
-- actionable tick. So the instant you become free the role drops to `none`,
-- `lanes()` returns empty, and the whole strip vanishes. Correct by the model,
-- and useless in play: the one moment you want confirmation -- "I am free NOW"
-- -- is the moment the answer leaves the screen.
--
-- WHAT THIS DOES *NOT* DO IS HOLD THE LANES. A held projection is a stale
-- projection, and `phase-feed.lua` expires publications precisely because "a
-- frozen projection looks exactly like a live one". Dimming stale bars would
-- contradict that for a cosmetic gain. So the bars go, and a verdict takes
-- their place -- the same shape `wakeup-coach.lua`'s verdict already uses, and
-- it yields to the coach when the coach has something to say.
--
-- PURE, so the transition is checkable without a camera. `prev` is the previous
-- return value; `present` is whether a layout exists this draw.
--
--   -1  the strip is up right now
--   n>0 the strip just went away, n draws of FREE left
--   0   nothing to say
--
-- The -1 sentinel is what makes it fire on the EDGE rather than on absence: a
-- player who has simply been neutral all round has never been -1, so they never
-- get a FREE they did not earn.
function PhaseStrip.free_hold(prev, present)
  if present then return -1 end
  if prev == -1 then return PhaseStrip.FREE_HOLD end
  if prev and prev > 0 then return prev - 1 end
  return 0
end

local function visible(l, f)
  if f.hide and f.hide[l.label] then return false end
  if f.only and next(f.only) ~= nil and not f.only[l.label] then return false end
  -- NOTHING TO SAY means no length AND no claim that a length is coming. A
  -- pending lane HAS something to say -- "this is ahead of you, length unknown"
  -- -- so hiding it would be hiding the model's own hedge.
  if f.hide_empty and not l.frames and not l.pending then return false end
  return true
end

-- HOW FAR AHEAD THE AXIS LOOKS, IN TICKS. The whole geometry hangs off this.
--
-- THE AXIS IS A CONSTANT, AND IT USED TO BE THE SPAN. That is the entire cause
-- of "the phase strip jumps around a lot": every rectangle was normalised
-- against `span`, `span` shrinks by one every tick, so every segment slid every
-- tick even when the state under it had not changed. Nothing was moving in the
-- game; the coordinate system was moving. A 46-tick projection filled 100% of
-- the strip, and so did the 45-tick one after it.
--
-- TICKS, NOT FRAMES, and that is not pedantry -- it is the repo's most
-- expensive recurring error. VSAV computes one to two logic ticks per emulated
-- frame (scripts/state/frameskip.lua, [ROM] from 0x008E4C), so "200 frames"
-- is 200 ticks at game_speed 0 and up to ~400 at speed 14/15. A horizon stored
-- as a frame count is a horizon that silently changes length when the player
-- changes speed mid-session. docs/predictive-rerecord-sdd.md §4 settles this
-- and this constant obeys it: the store is ticks, the frame count is derived.
--
-- AND A FIXED TICK WIDTH IS WHAT MAKES THE TWO CLOCKS VISIBLE rather than
-- baked in. When one emulated frame computes two ticks, that is two cells of
-- the same width -- you can see it. On a rescaling axis the same two ticks are
-- whatever width the current projection makes them, so a duration cannot be
-- read off the picture at all. → docs/measurement.md, docs/game-loop.md.
--
-- NOW SITS AT THE CENTRE, AND THE AXIS IS TWO HALVES OF IT.
--
--   [-100 .. 0)   HISTORY -- what the machine DID. Fact.
--   0             the playhead.
--   (0 .. +100]   HORIZON -- what the model SAYS WILL HAPPEN. Claim.
--
-- LEFT IS FACT, RIGHT IS CLAIM, and nothing about this feature matters more.
-- They are different kinds of thing: a past tick was observed, a future tick is
-- a projection, and the projection has been WRONG today -- the airborne
-- `actionable` claimed 45 against a true ~117. A strip that renders the two
-- alike at the moment of crossing is the most dangerous version of this
-- feature, so the playhead is drawn on top of everything (COL.now), every bar
-- carries `side`, and the two empty regions have different names in the reason
-- vocabulary because they are different facts:
--
--   right  `unclaimed`  -- we did not project this far
--   left   `nohistory`  -- we have not been running long enough to have this
--   left   `unrecorded` -- history exists but does not lead to now (a savestate
--                          load or a rollout moved the machine under us)
--
-- WHY 100 EACH RATHER THAN 200 EACH. The axis must stay a CONSTANT -- that was
-- the whole fix for the jumping, and a past half that grew as history
-- accumulated would reintroduce it on the other side. So the total is pinned at
-- 200 cells, which keeps the pixel geometry exactly as it was (1136px / 200 =
-- 5px per tick, whole pixels, same as before this change). Centring costs
-- future reach: the horizon halves from 200 ticks to 100. That still holds the
-- longest thing the model publishes -- a knockdown in the fifties -- with about
-- 2x headroom, and anything longer is reported through `clipped` rather than
-- cut silently. Two constants, retune either; `axis_ticks()` is the only thing
-- that reads both, so they cannot drift.
--
-- TICKS, NOT FRAMES, on both sides. At `game_speed` 0 the 100-tick horizon is
-- exactly 100 displayed frames; at speed 8 it is ~75; at 14/15 ~50. A
-- frame-denominated axis silently changes length when the player changes speed
-- (docs/predictive-rerecord-sdd.md §4).
PhaseStrip.HORIZON_TICKS = 100
PhaseStrip.HISTORY_TICKS = 100

-- The whole axis. Read this rather than adding the two, so a retune of either
-- constant reaches every consumer.
function PhaseStrip.axis_ticks()
  return PhaseStrip.HISTORY_TICKS + PhaseStrip.HORIZON_TICKS
end

-- Where `now` falls, in 0..1. Exactly 0.5 while the halves are equal, and
-- correct if they are not -- so an asymmetric retune moves the playhead rather
-- than silently mispositioning every bar against it.
function PhaseStrip.now_x()
  return PhaseStrip.HISTORY_TICKS / PhaseStrip.axis_ticks()
end

-- ---------------------------------------------------------------------
-- THE PAST HALF -- what the machine actually did
-- ---------------------------------------------------------------------

-- WHEN A CLAIM AND ITS OUTCOME DISAGREE, and this is the point of retaining
-- predictions at all.
--
-- `phase-feed.lua` records, per tick, the exact time-to-actionable the model
-- claimed. This walks the ring and asks the only question that can falsify it:
-- the player actually became free at some later tick, so did the claim match?
--
-- IT IS A MEASURED MODEL ERROR, SURFACED BY THE TOOL ITSELF. The airborne
-- `actionable` said 45 against a true ~117 and it took an offline replay of a
-- committed recording to catch. On a centre-origin axis that same claim is
-- drawn at x > 0.5, then slides left and resolves -- so the disagreement is
-- visible at the crossing, live, without anyone running a probe.
--
-- VACUITY IS THE HAZARD, as always. A claim whose outcome is not in the ring
-- cannot be judged, and scoring it as "agreed" would make an empty ring look
-- like a perfect model. Only entries with a LATER free entry are judged; the
-- rest are absent from the result rather than counted right.
--
-- Returns { [seq] = { claimed = n, actual = n } } for disagreements only, plus
-- `judged` and `wrong` counts so a probe can assert non-vacuity.
-- ONE BACKWARD PASS, NOT A SEARCH PER CLAIM. This was written as a nested loop
-- -- for each claim, scan forward for the tick the player went free -- which is
-- O(n^2) over a 100-entry ring, twice per player, on every drawn frame: about
-- 1.2 million Lua iterations a second to answer a question that does not change
-- between draws. It measurably slowed the emulator: `playground_hold_knockdown`
-- had passed 6/6 twice and then blew its 300s timeout without reaching the
-- knockdown at all, while still drawing a correct strip -- a stall that looks
-- exactly like a probe bug and is not one.
--
-- Walking newest-to-oldest makes it linear. The tick a player went free is the
-- most recent `free` PASSED on the way back, so it is carried rather than
-- searched for, and a discontinuity simply clears it -- ticks across a break
-- are not this claim's future.
function PhaseStrip.prediction_errors(history)
  local out, judged, wrong = {}, 0, 0
  local n = #history
  local next_free = nil
  for i = n, 1, -1 do
    local e = history[i]
    if i < n then
      local later = history[i + 1]
      if not (e.seq and later.seq and later.seq == e.seq + 1) then
        next_free = nil          -- the later ticks are not this tick's future
      end
    end
    local claim = e.actionable
    if type(claim) == "number" and e.seq and next_free then
      judged = judged + 1
      local actual = next_free - e.seq
      if actual ~= claim then
        wrong = wrong + 1
        out[e.seq] = { claimed = claim, actual = actual }
      end
    end
    -- AFTER judging, so a free tick is not its own outcome: "free in 0" would
    -- otherwise be scored against itself and always agree.
    if e.reason == "free" then next_free = e.seq end
  end
  return out, judged, wrong
end

-- History as SEGMENTS on the axis, oldest first, in tick offsets from now.
--
-- RUN-LENGTH ENCODED, and not only to save rectangles: a 100-cell past drawn as
-- 100 one-tick boxes reads as noise, while "24 ticks of roll slide" reads as
-- the thing that happened. Adjacent ticks merge when they carry the same label.
--
-- A RUN IS BROKEN BY A DISCONTINUITY, which is the whole reason `seq` exists.
-- Two entries whose seq differs by more than one are not adjacent ticks, and
-- drawing them as one run would invent a duration. Same for a backwards jump in
-- the game's own frame counter: a savestate load or a rollout moved the machine,
-- so everything older is no longer the history that led to now.
--
-- Newest entry occupies [-1, 0) -- the cell immediately left of the playhead.
-- Returns segments, and `oldest` (the furthest offset any segment reaches),
-- and `cut` (the offset at which a discontinuity was found, or nil).
function PhaseStrip.past_segments(history, limit)
  limit = limit or PhaseStrip.HISTORY_TICKS
  local n = #history
  local segs, cut = {}, nil
  if n == 0 then return segs, 0, nil end

  local errors = PhaseStrip.prediction_errors(history)

  -- Walk NEWEST first, so the cell nearest the playhead is exact and a
  -- discontinuity simply stops the walk rather than shifting everything.
  local off = 0
  local i = n
  while i >= 1 and -off < limit do
    local e = history[i]
    local from = off - 1
    local disagreed = errors[e.seq] ~= nil
    -- Extend backwards while the label matches AND the ticks are contiguous.
    local j = i - 1
    while j >= 1 and -(from - 1) <= limit do
      local p = history[j]
      if not (p.seq and e.seq and p.seq == history[j + 1].seq - 1) then
        cut = from
        break
      end
      if p.frame and history[j + 1].frame and p.frame > history[j + 1].frame
         and (history[j + 1].frame or 0) + 8 < (p.frame or 0) then
        -- Backwards jump in the GAME's counter, beyond what its 0..255 wrap
        -- explains. The machine was moved; older ticks are not our history.
        cut = from
        break
      end
      if p.label ~= e.label or errors[p.seq] ~= nil then break end
      from = from - 1
      j = j - 1
    end
    segs[#segs + 1] = { label = e.label, kind = e.kind, reason = e.reason,
                        from = from, to = off, side = "past",
                        disagreed = disagreed }
    -- `off` advances BEFORE the cut check, or a run ended by a discontinuity
    -- would not count towards `oldest` -- which reported reach 0 for history
    -- that plainly reached -2, and drew the `unrecorded` band straight over the
    -- segment it had just emitted.
    off = from
    if cut then break end
    i = j
  end
  return segs, -off, cut
end

-- Rectangles in 0..1 along the strip.
--
-- `total` is ALWAYS the horizon. Callers still read `g.total` for the tick
-- count of the axis; it simply no longer depends on what is being drawn.
--
-- Extra fields, all in ticks unless named x0/x1:
--   reach      where the model's claim ENDS -- max(span, actionable)
--   unclaimed  {x0, x1} of the axis past `reach`. NOT free time: time the model
--              says nothing about. See the note at the draw site.
--   clipped    ticks of claim that fall past the horizon, 0 when none
--
-- `history` is scripts/state/phase-feed.lua's ring, oldest first. Omit it and
-- the past half is simply empty -- which is what an offline caller correctly
-- gets, and what the first seconds of a match genuinely look like.
function PhaseStrip.layout(pub, filters, history)
  if not pub or not pub.lanes then return nil end
  local f = filters or PhaseStrip.filters

  local bars = {}
  for _, l in ipairs(pub.lanes) do
    if visible(l, f) then bars[#bars + 1] = l end
  end
  local past, past_reach, past_cut = PhaseStrip.past_segments(history or {})
  -- NOTHING AT ALL means nothing at all: no committed phase AND no history.
  -- Note this is deliberately NOT "no future bars" -- see the `committed` note
  -- at the draw site. `bars` stays the MODEL's lanes so every existing probe
  -- and its neutral control keep measuring what they were written to measure.
  if #bars == 0 and #past == 0 then return nil end

  -- THE `+1` INCLUSIVE-TICK CORRECTION IS GONE, and it is worth saying why
  -- rather than leaving the reader to wonder where it went.
  --
  -- It existed because the axis WAS the span: sized to N exactly, an actionable
  -- marker at tick N landed at N/N = 1.0, flush with the right edge, which is
  -- where a marker goes to be invisible -- and it is the one thing the player
  -- is looking for. With a fixed horizon the marker lands at N/200, which is
  -- nowhere near the edge for anything the model publishes (the longest is a
  -- knockdown in the fifties). The correction was compensating for the moving
  -- denominator, so removing the denominator removes the need for it.
  --
  -- The one case it still described -- a claim reaching the axis end -- is now
  -- reported as `clipped` instead of being papered over with a spare tick.
  --
  -- A FLOOR ON `total` WAS ALSO TRIED HERE, BEFORE ALL THIS, AND WAS WRONG for
  -- a reason that no longer applies but is worth keeping: at the tail (span 1,
  -- actionable 2) a floor of 12 made the bar one twelfth of the strip and the
  -- dead space eleven. A floor is a fixed axis with the honesty left out -- it
  -- does not say the rest is unclaimed. `unclaimed` does.
  local act = pub.actionable and pub.actionable.frames or nil
  local total = PhaseStrip.axis_ticks()
  if total < 1 then total = 1 end
  local H = PhaseStrip.HISTORY_TICKS
  local F = PhaseStrip.HORIZON_TICKS

  local reach = pub.span or 0
  if act and act > reach then reach = act end

  -- `now` is a POSITION on the axis, not a bar. Everything future is measured
  -- rightward from it and everything past leftward, so a tick offset t maps to
  -- (H + t) / total and t = 0 lands on the playhead.
  local out = { total = total, bars = {}, actionable = nil, skips = {},
                reach = reach, clipped = 0,
                now = PhaseStrip.now_x(),
                history_ticks = H, horizon_ticks = F }
  for i, l in ipairs(bars) do
    local s = l.start or 0
    -- A lane with no length still occupies the axis from where it starts: it is
    -- drawn as a marker rather than a bar, so a caller can show "something
    -- begins here, we cannot say how long" instead of nothing at all.
    local e = l.frames and (s + l.frames) or s
    -- CLAMPED TO THE HORIZON, with the overflow counted above rather than
    -- dropped. A bar drawn past 1.0 is drawn off the strip, which looks exactly
    -- like a segment that was never there.
    local cs = s < F and s or F
    local ce = e < F and e or F
    out.bars[i] = {
      x0      = (H + cs) / total,
      x1      = (H + ce) / total,
      -- FACT OR CLAIM. Every bar the model publishes is a claim: it describes
      -- ticks from now forwards. History bars are added below with
      -- side = "past", and the spec asserts the two never mix sides.
      side    = "future",
      label   = l.label,
      pending = l.pending and true or false,
      -- Anything that has not started is a prediction, not a description. The
      -- panel ghosts these; so does this, for the same reason.
      future  = s > 0,
      known   = l.frames ~= nil,
      -- THE SAME NUMBERS IN TICKS, carried alongside the 0..1 geometry.
      --
      -- The caller needs both and they answer different questions: 0..1 is
      -- where to draw, ticks are what to SAY. Recomputing ticks from x0 * total
      -- would reintroduce rounding into a figure that is exact, and a label is
      -- the one place a rounded tick count is indistinguishable from a wrong
      -- one.
      frames  = l.frames,
      start   = s,
      -- Filled in by the row packing below. A bar always has one.
      row     = 0,
    }
  end

  -- ONE ROW PER CONCURRENT SEGMENT.
  --
  -- Everything used to share a single row, which is right for a CHAIN and wrong
  -- for the shape the defender actually has: `reaction`, `pushback` and
  -- `blockstun` all start at tick 0 and run together, so on one row they drew
  -- straight over each other and the last one won. Whatever you saw was
  -- whichever lane the model happened to emit last.
  --
  -- Greedy interval packing, in the model's own lane order: a bar goes on the
  -- first row whose last bar has already ENDED by the time it starts. So a
  -- sequence (startup -> active -> recovery) still collapses onto one row and
  -- costs nothing, and only genuine overlap spends vertical space.
  --
  -- IN TICKS, NOT IN 0..1. Two segments a tick apart are distinct in the model
  -- and can round to the same pixel; packing on the rounded value would merge
  -- lanes that do not overlap, which is a wrong picture rather than a coarse
  -- one.
  local row_end = {}
  for _, b in ipairs(out.bars) do
    local s = b.start
    -- A length-less lane draws as a mark and occupies a single tick, so it can
    -- share a row with anything that ended before it.
    local e = b.known and (s + (b.frames or 0)) or (s + 1)
    local placed = false
    for r = 1, #row_end do
      if row_end[r] <= s then
        b.row = r - 1
        row_end[r] = e
        placed = true
        break
      end
    end
    if not placed then
      row_end[#row_end + 1] = e
      b.row = #row_end - 1
    end
  end
  out.rows = #row_end > 0 and #row_end or 1

  if act and act <= F then out.actionable = (H + act) / total end

  -- WHAT THE MODEL SAYS NOTHING ABOUT, drawn rather than left blank.
  --
  -- On a fixed axis most of the strip is usually past the end of the claim, and
  -- an undrawn region reads as "free from here" -- which is a claim, and not one
  -- the model made. It is the same failure the reason vocabulary exists to end,
  -- one axis over: three different facts (free / committed / no idea) sharing
  -- one absence of pixels.
  --
  -- So it gets its own region, its own hue and its own legend entry. The NAME
  -- is `PhaseModel.REASON.unclaimed` rather than a word invented here, so it is
  -- swept by the spec that fails when two reasons render alike -- one
  -- vocabulary covering both "why is there nothing to draw for this player" and
  -- "what is this stretch of axis".
  if reach < F then
    out.unclaimed = { x0 = (H + reach) / total, x1 = 1 }
  end

  -- LONGER THAN THE HORIZON: say so, never clip silently.
  --
  -- A truncated projection that looks complete is the failure mode this repo
  -- keeps paying for. The bars above are already clamped to 1.0, so without
  -- this the picture would show a claim ending neatly at the right edge when it
  -- actually runs past it.
  if reach > F then out.clipped = reach - F end

  -- ---- the past half ------------------------------------------------------
  out.past = {}
  for i, sg in ipairs(past) do
    out.past[i] = {
      x0    = (H + sg.from) / total,
      x1    = (H + sg.to) / total,
      label = sg.label, kind = sg.kind, reason = sg.reason,
      side  = "past",
      from  = sg.from, to = sg.to,
      -- THE CLAIM AND THE OUTCOME DISAGREED over these ticks. Drawn as a mark
      -- on top rather than a different hue: the phase's identity must survive,
      -- and what is being reported is a property OF those ticks.
      disagreed = sg.disagreed or false,
    }
  end

  -- WHAT THE LEFT-HAND EMPTINESS MEANS, and it is two different things.
  --
  --   nohistory   we have not been running long enough to have these ticks.
  --               The first seconds of a match, and it must not read as
  --               "nothing happened" -- that is `free`, which is a fact.
  --   unrecorded  history exists but does not lead to NOW: a savestate load or
  --               a rollout moved the machine under us, so the older ticks are
  --               somebody else's timeline.
  --
  -- Same shape as `unclaimed` on the right and deliberately NOT the same word,
  -- because "we did not project this far" and "we did not record this" are
  -- different facts. The distinctness sweep in phase_reason_spec covers all
  -- three.
  if past_reach < H then
    local edge = (H - past_reach) / total
    if past_cut then
      out.unrecorded = { x0 = 0, x1 = edge }
    else
      out.nohistory = { x0 = 0, x1 = edge }
    end
  end

  -- THE BLACK BETWEEN THE LAST BAR AND THE MARKER IS REAL TIME, so draw it.
  --
  -- `span` is where the last lane ends; `actionable` is later. The lanes sum to
  -- 35 while the actionable tick is 36 -- Demitri's 5HP far ends on a 0x40
  -- loop-back, so the cursor spends a tick on the terminator that no phase
  -- duration accounts for. You are still committed for it. The model publishes
  -- both numbers and the strip simply left the space between them empty, so it
  -- rendered as a hole, and the first question anyone asked of this strip was
  -- "why is there a black space before the green line".
  --
  -- THIS IS NOT AN INVENTED LANE. It is the interval between two figures the
  -- model already published, the same way `skips` is geometry rather than a
  -- lane. The strip is not computing a duration of its own -- if it were, that
  -- would be the two-surfaces-disagreeing bug this file opens by warning about.
  --
  -- It gets its own dim hue and its own legend row, because an unexplained
  -- coloured region is only marginally better than an unexplained black one.
  if act and act > (pub.span or 0) then
    out.tail = { x0 = (pub.span or 0) / total, x1 = act / total }
  end

  -- Ticks the game will compute but never draw. Only within what was claimed:
  -- skip_span 0 means nobody looked, which is not the same as none.
  for _, off in ipairs(pub.skips or {}) do
    if off < (pub.skip_span or 0) and off < F then
      out.skips[#out.skips + 1] = { x0 = (H + off) / total,
                                    x1 = (H + off + 1) / total }
    end
  end
  return out
end

-- --------------------------------------------------------------- drawing --

-- DECLARED BEFORE THE FIRST USER, which draw_one is.
--
-- These sat below draw_one, so `LINE_H` inside it resolved to a nil GLOBAL and
-- the label line threw on arithmetic. Lua gives no warning for that, the file
-- compiles, and the failure only shows up as a run that never reaches its
-- marker -- 280 seconds to learn what `luac -p` cannot tell you and an offline
-- call can, in about a second. Hence the smoke test in the spec.
-- ------------------------------------------------------------ font metrics --
--
-- THE OVERLAY FONT DOES NOT SCALE WITH THE SURFACE. Assuming it did is the
-- whole of the legend-overlap bug, and it is why the numbers below are named
-- and sourced rather than left as two 11s that happened to be equal.
--
-- `gui.hirestext` rasterises through GDI at a FIXED pixel height and blits the
-- resulting texture 1:1 into the window: see fbneo-rr
-- `src/intf/video/win32/vid_luaoverlay.cpp`, `RasterizeTextToTexture` (w =
-- extent + 4, h = tmHeight + 2) and `VidLuaOverlayDrawText` (the quad is
-- `x1 + tw, y1 + th` -- there is no scale factor anywhere in that path). So a
-- line of text is the SAME number of pixels tall on a 131px surface and on a
-- 1136px one, while every other number in this file is proportional to H.
--
-- MEASURED off ~/Documents/screencaps4claude/2026-08-06_08-45.png, a 1297x899
-- window whose game viewport -- and therefore `gui.hiresresolution()` -- is
-- 1136x662:
--
--     convert <shot> -crop 400x60+70+20 +repage -threshold 60% txt:- \
--       | grep white | awk -F'[,:]' '{print $1}' | sort -n | uniq -c
--
--   * "Controlling: P1" starts a glyph every 11 columns (12, 23, 34, 45, 56,
--     67, ...) -- so CHAR_W = 11 was already RIGHT;
--   * its ink spans rows 28..49 -- 22px from cap top to the 'g' descender --
--     inside a ~26px line box (tmHeight 24, plus the rasteriser's 2px slack).
--
-- 11 against 26 is the defect: six legend rows stepped 11px apart, each
-- carrying 22px of ink, drew straight through one another.
--
-- ONE FACE, PROCESS-WIDE. `gui.font` and `gui.hiresfont` are the same setting
-- (lua_gui.cpp: "one shared setting - one pipeline") and NOTHING in this stack
-- calls either -- `grep -rn 'gui\.font\|hiresfont' --include='*.lua' .` finds
-- only the test fake. `scripts/ui/menu/render.lua` draws through `gui.text`,
-- which scales COORDINATES only and then calls the identical
-- `VidLuaOverlayDrawText`. So the strip is ALREADY drawing in the training
-- menu's font, at the training menu's size: the bundled default "jp"
-- (PixelMplus12, GDI height 24). There is no face to carry over.
PhaseStrip.FONT = {
  char_w = 11,   -- glyph advance, measured
  line_h = 26,   -- the height the texture actually occupies
  ink_h  = 22,   -- cap top to descender, for centring a swatch against text
  -- Where that ink band starts inside the line box. A 24px cell carrying 22px
  -- of ink leaves two, and GDI puts the leading at the top. Approximate on
  -- purpose -- it only ever decides where a 12px swatch sits against the
  -- letters, and being a pixel out there is invisible.
  ink_top = 2,
  pad_w  = 4,    -- the rasteriser's own horizontal slack, part of the width
}

local CHAR_W = PhaseStrip.FONT.char_w
local TEXT_H = PhaseStrip.FONT.line_h
-- Clearance between a text line and whatever is under it. Small, because
-- TEXT_H already contains the font's own leading.
local TEXT_GAP = 3

-- HOW WIDE A STRING REALLY IS, including the 4px the rasteriser adds. Pure, and
-- the single answer every width check in this file uses -- the advantage line
-- has overflowed twice by measuring the same thing two ways.
function PhaseStrip.text_w(s)
  if type(s) ~= "string" then return 0 end
  return #s * CHAR_W + PhaseStrip.FONT.pad_w
end


-- COLOUR BY LABEL, NOT BY THE PANEL'S KIND ENUM.
--
-- The same argument the filters at the top of this file make: `kind` has four
-- bands and several unrelated segments share one, so it cannot tell `active`
-- from `airborne`. The label is what a person means, it round-trips through
-- the publication unchanged, and it needs no enum plumbing.
--
-- ONE SOLID HUE PER PHASE. Everything used to be the same amber, separated only
-- by opacity, and a photograph showed the result: a single flat band in which
-- "my hitbox is out RIGHT NOW" and "24 ticks of recovery" looked the same.
-- Opacity is a bad carrier for identity -- it competes with the stage art
-- underneath, which changes every match.
--
-- Grouped so the three roles read differently at a glance:
--   attacker   cool before the hit, hot during it, violet while committed
--   defender   reds and teals
--   downed     blues and greens
local COL = {
  -- The segments sit ON this, so it is near-opaque. A translucent bar over a
  -- translucent track over bright stage art was the muddy grey a photograph
  -- showed before this.
  track   = 0x0A0D12E0,

  -- attacker
  startup  = 0x3C7FD0FF,   -- committed, nothing out yet
  active   = 0xFF3B1FFF,   -- the box is out. The one segment that must never
                           -- be confusable with anything else.
  recovery = 0xA855D8FF,   -- still committed, nothing out

  -- defender
  hurt      = 0xE04A5FFF,
  pushback  = 0x1FB9A0FF,
  blockstun = 0x5C8AA8FF,
  gap       = 0x8A8F98FF,  -- length UNKNOWN -- deliberately the dullest thing
                           -- on the strip, because it is the least certain

  -- downed (the wakeup model's own labels)
  airborne = 0x2FB4D8FF,
  downtime = 0x3F6FD8FF,
  slide    = 0x2FC15EFF,
  getup    = 0x25BE8AFF,
  reversal = 0xE855A8FF,

  fallback = 0x9AA0ADFF,   -- a label this table has not met

  -- The interval between the last lane ending and the actionable tick. Dim and
  -- desaturated on purpose: it IS committed time, but it is the model's own
  -- accounting remainder rather than a phase anyone named, and it should not
  -- compete with the phases around it.
  tail    = 0x5A4E6EFF,

  -- AXIS TIME THE MODEL SAYS NOTHING ABOUT. Darker than `track` and barely
  -- above it, because it must read as "outside the picture" rather than as a
  -- phase -- but it must read as SOMETHING, or it is the blank it replaces.
  --
  -- Deliberately NOT `tail`'s hue: the tail is committed time the model
  -- accounts for, this is time it does not speak about, and confusing the two
  -- would turn a hedge into a claim.
  unclaimed = 0x161A24E0,

  -- LEFT OF THE PLAYHEAD, and deliberately not `unclaimed`'s hue: the two mean
  -- different things (see PhaseModel.REASON) and sharing a colour would undo
  -- the naming.
  nohistory  = 0x101828E0,   -- we have not been running long enough
  unrecorded = 0x2A1420E0,   -- history exists but does not lead to now

  -- THE PLAYHEAD. The single most important pixel column on this surface: it is
  -- what separates fact from claim, and everything else is drawn under it.
  -- Bright, neutral and used for nothing else on the strip.
  now = 0xFFFFFFFF,

  -- HISTORY that has already happened, drawn from the same per-phase hues as
  -- the future so a phase is recognisable on both sides -- what changes is
  -- WHICH SIDE OF THE PLAYHEAD it sits on, which is unambiguous. Fading the
  -- past was tried in principle and rejected for the reason `mark_predicted`
  -- was: opacity competes with the stage art underneath, which changes every
  -- match, so it is a bad carrier for a distinction that must never be missed.
  --
  -- WHERE A CLAIM AND ITS OUTCOME DISAGREED. Drawn ON TOP of the phase rather
  -- than instead of it, because it is a property OF those ticks and the phase's
  -- identity must survive. Same argument `skip` shading already makes.
  disagreed = 0xFF2D95FF,

  -- THE CLAIM RUNS PAST THE RIGHT EDGE. A thin bright bar ON the edge, in the
  -- same warning family as `skip` but at full alpha and only ever 2px wide, so
  -- it cannot be mistaken for a phase. It says "there is more" and its width
  -- says nothing about how much -- the number goes in the label.
  clipped = 0xF0B429FF,

  pending = 0x9AA0ADD0,
  act     = 0x64E68CFF,

  -- BEHIND TEXT, and behind the legend. White glyphs land on whatever the
  -- stage happens to be doing, which changes every match -- the same argument
  -- `track` already makes for the bars. This is a box, not a shadow or a
  -- double-draw: the contrast is a fill you can point at rather than a trick
  -- that has to be photographed to be believed.
  --
  -- `gui.hirestext` has no outline argument (gui.text's 1px halo is four extra
  -- draw calls in gui_text(), not a font feature), so a plate is the only
  -- contrast this call can be given.
  plate   = 0x0A0D12C8,
  -- RED, and DELIBERATELY A DARK ONE. Was a dark olive (0x785A1E70), which read
  -- as dirt on the bar rather than as information.
  --
  -- The constraint this has to respect: `active` (0xFF3B1FFF) is the one hue on
  -- this strip that must never be confusable with anything else -- it is "my
  -- hitbox is out RIGHT NOW". That is a BRIGHT, orange-leaning red at full
  -- alpha. So this is a deep, unlit red instead: same family, obviously not the
  -- same thing, and it never appears as a bar in its own right -- it is always
  -- an overlay across the full block height, which is a shape `active` never
  -- has.
  --
  -- ALPHA STAYS AT 0x70 so the phase underneath still shows through. These
  -- ticks are not a phase; they are a property OF the ticks a phase occupies,
  -- and painting over the phase would say the wrong thing.
  skip    = 0xC8141470,
  text    = 0xFFFFFFFF,
}

-- PREFIX MATCHES, longest first, because the model's labels are phrases:
-- `active 3/7` for a multi-hit window, `roll slide` and `roll recovery` for the
-- downed machine. Matching on the whole string would drop every one of them to
-- the fallback, and a multi-hit move's numbered windows would come out grey --
-- less visible for being better described, which is the wrong way round.
local LABEL_COL = {
  { "active",        "active"    },
  { "startup",       "startup"   },
  { "roll slide",    "slide"     },
  { "roll recovery", "recovery"  },
  { "recovery",      "recovery"  },
  { "reaction",      "hurt"      },
  { "pushback",      "pushback"  },
  { "blockstun",     "blockstun" },
  { "then a gap",    "gap"       },
  { "airborne",      "airborne"  },
  { "down",          "downtime"  },
  { "getup",         "getup"     },
  { "get-up",        "getup"     },
  { "reversal",      "reversal"  },
}

-- MARKING PREDICTED SEGMENTS IS A DEVELOPMENT FEATURE, AND IT IS OFF.
--
-- Every segment at `start > 0` has not happened yet, and this module used to
-- fade those. That is the right instinct for someone auditing the model and the
-- wrong information for someone playing: a player cares whether the number is
-- RIGHT, not whether it was derived before or after the fact. Fading half the
-- strip to say "this part is a projection" spends contrast on a distinction
-- they cannot act on.
--
-- It is kept because it is genuinely useful while checking the model by eye --
-- a faded segment that turns out wrong is a different bug from a solid one --
-- and it costs one flag.
--
-- HOW ACCURATE THE PREDICTIONS ARE, and what can still make them wrong, is
-- documented in docs/attack-phases-decoded.md ("What must be predicted").
-- Short version: a phase ahead in the SAME animation block is ROM arithmetic
-- and was measured exact on every tick of 358 attacking ticks across ten
-- characters. What is not covered is interruption -- a cancel, a hit landing,
-- or a move that chains into a second block -- and the model already withholds
-- rather than guessing wherever the branch is genuinely unknown.
PhaseStrip.mark_predicted = false

local PREDICTED_ALPHA = 0xC8

-- The COLOUR KEY a model label maps to -- "reaction" -> "hurt", "active 3/7" ->
-- "active". Same prefix table the colours come from, so a hue and its legend
-- entry cannot drift apart: there is one mapping, read two ways.
local function key_for(label)
  if type(label) == "string" then
    for _, row in ipairs(LABEL_COL) do
      if label:sub(1, #row[1]) == row[1] then return row[2] end
    end
  end
  return "fallback"
end

local function solid_for(label)
  return COL[key_for(label)] or COL.fallback
end

-- Returns {running, predicted} for a label. With the dev flag off these are the
-- SAME colour, which is the point: the phase's identity is the hue, and whether
-- it has started yet is already legible from where it sits on the axis.
--
-- Predicted is the same hue with the low byte replaced -- computed rather than
-- tabled, so a colour cannot be changed in one form and forgotten in the other.
local function colours_for(label)
  local c = solid_for(label)
  if not PhaseStrip.mark_predicted then return c, c end
  return c, (c - (c % 256)) + PREDICTED_ALPHA
end

PhaseStrip.colours_for = colours_for

local function box(x1, y1, x2, y2, fill)
  if x2 < x1 + 1 then x2 = x1 + 1 end
  pcall(gui.hiresbox, x1, y1, x2, y2, fill, fill)
end

-- A line of text with a dark plate under it. `y` is the TOP of the line box,
-- the same convention gui.hirestext uses, so a caller can reserve TEXT_H and
-- know exactly what it got. Declines rather than drawing off the top edge.
local function plate_text(x, y, s, colour)
  if not s or y < 0 then return false end
  box(x - 2, y, x + PhaseStrip.text_w(s), y + TEXT_H, COL.plate)
  pcall(gui.hirestext, x, y, s, colour or "white")
  return true
end

-- HOW TALL ONE PLAYER'S BLOCK IS, given how many rows it needs.
--
-- PURE, so the vertical budget is checkable without a screenshot. The surface
-- is whatever the window is -- 131x76 and 380x222 on the headless rig, 1136x662
-- in the training window this was last photographed in -- and two players'
-- blocks plus their labels have to fit above the game's own HUD. A per-row
-- height that is fine at 222 puts the second player off the bottom at 76.
--
-- THE CAP IS PROPORTIONAL NOW, and it used to be the flat `BAR_H = 9`. Nine
-- pixels is a readable bar on the 222px-tall surface it was photographed on and
-- a hairline on a 662px one -- which is the "P1 35 and its colour bar are a few
-- pixels tall" half of the screenshot this was fixed from. The floor stays
-- absolute, because below ~4px a phase has a colour but no shape.
local ROW_GAP = 1

-- FULL HEIGHT BY DEFAULT. The strip used to take about a fifth of the surface
-- between two players; asked for full height, it now spends everything the
-- vertical stack is not already using for text.
--
-- IT IS A SETTING, NOT A REWRITE. `false` restores the old ninth-of-the-surface
-- budget exactly, because that is the right shape when the strip is sharing the
-- screen with the game and the wrong one when it has a surface to itself.
PhaseStrip.full_height = true

-- What one player's block may occupy, derived from the surface rather than from
-- a height anyone saw once. The stack is, bottom-up: baseline, P2 block, P2
-- label, P1 block, P1 label, advantage line -- so the two blocks share whatever
-- is left after three text lines and their gaps.
local function full_block_budget(H)
  local baseline = (H or 0) - math.floor((H or 0) * 0.14)
  local text = 3 * (TEXT_H + TEXT_GAP)
  local budget = math.floor((baseline - text) / 2) - TEXT_GAP
  if budget < 4 then budget = 4 end
  return budget
end

function PhaseStrip.row_height(H, rows, full)
  rows = (rows and rows > 0) and rows or 1
  if full == nil then full = PhaseStrip.full_height end
  if full then
    -- Share the block between its rows. No cap: the point of full height is
    -- that a single-row block is TALL, and a cap would quietly undo it.
    local rh = math.floor(full_block_budget(H) / rows) - ROW_GAP
    if rh < 2 then rh = 2 end
    return rh
  end
  -- The whole strip area gets about a fifth of the surface, shared by two
  -- players and their label lines.
  local budget = math.floor((H or 0) * 0.09)
  local rh = math.floor(budget / rows) - ROW_GAP
  local cap = math.floor((H or 0) * 0.032)
  if cap < 6 then cap = 6 end
  if rh > cap then rh = cap end
  if rh < 2 then rh = 2 end          -- below this it is not a bar, it is a line
  return rh
end

function PhaseStrip.block_height(H, rows, full)
  rows = (rows and rows > 0) and rows or 1
  return rows * (PhaseStrip.row_height(H, rows, full) + ROW_GAP)
end

-- A TICK IS A FIXED NUMBER OF PIXELS. Configurable.
--
-- The axis is normalised 0..1, so scaling it to the full available width made a
-- tick's PIXEL width a function of how long the projection happened to be: the
-- same 3-tick active window was fat at the end of a move and thin at the start,
-- and the whole strip visibly breathed as `total` shrank. Two segments of equal
-- duration looked different, which is the one thing a timeline must not do.
--
-- Fixed pixels-per-tick moves the variation to where it belongs -- the strip
-- gets LONGER for a longer projection and shorter as it runs down, and a tick
-- is always the same size. That also makes the bar a real countdown: it drains
-- rightward at a constant rate.
PhaseStrip.TICK_PX = 6

-- SIX PIXELS IS NOT THE SAME STRIP ON EVERY WINDOW, though, and the constant
-- above quietly assumed it was. On the 380px surface it was chosen against, a
-- 56-tick knockdown at 6px wants 336 of the 336 available -- the whole width.
-- On the 1136px window this was last photographed in it wants 336 of 1000, so
-- the strip occupied a fifth of the screen and the same phases were a third the
-- size for no reason a player could see.
--
-- The invariant that matters is "a tick is the same width as every other tick",
-- not "6 forever". THE RULE IS NOW THE HORIZON: fit HORIZON_TICKS across the
-- drawable width. It used to be "about 90 ticks", a number chosen so a
-- knockdown in the fifties would fit -- which was the right instinct aimed at
-- the wrong quantity, because the AXIS was still the span and so the tick width
-- was fixed while the thing it measured was not.
--
-- INTEGER PIXELS, DELIBERATELY. A fractional tick width rounds differently
-- along the strip, so two segments of equal duration come out different sizes --
-- the one thing a timeline must never do. Flooring costs a few pixels of unused
-- width at the right (1136px / 200 = 5.68 -> 5, so 1000 of 1136 are used) and
-- buys exact equality between every pair of ticks.
--
-- PURE, and clamped both ways: 2px is the point below which adjacent ticks stop
-- being distinguishable -- below it the honest move is to show fewer ticks and
-- report the truncation, which `axis_px` does -- and 14 the point past which a
-- short move sprawls.
function PhaseStrip.tick_px(W, horizon)
  horizon = horizon or PhaseStrip.HORIZON_TICKS
  if horizon < 1 then horizon = 1 end
  local px = math.floor((W or 0) / horizon)
  if px < 2 then px = 2 end
  if px > 14 then px = 14 end
  return px
end

-- Set false to pin the tick at PhaseStrip.TICK_PX instead -- for a probe that
-- wants the same pixel geometry on two differently sized windows.
PhaseStrip.tick_px_auto = true

-- How wide the strip WANTS to be, and how many of its ticks actually fit.
--
-- PURE, because the truncation matters: at TICK_PX 6 a 56-tick knockdown wants
-- 336px, which is most of a 380px surface and more than all of a 131px one. A
-- strip that silently compressed to fit would be back to a variable tick; one
-- that silently cut would look complete. So the caller gets both numbers and
-- reports the difference.
function PhaseStrip.axis_px(total, avail, tick_px)
  tick_px = tick_px or PhaseStrip.TICK_PX
  if tick_px < 1 then tick_px = 1 end
  total = total or 0
  local want    = total * tick_px
  local visible = math.floor((avail or 0) / tick_px)
  if visible > total then visible = total end
  if visible < 0 then visible = 0 end
  return want, visible
end

-- One player's strip at (x, y), with `h` the height of ONE ROW.
--
-- `w` is the SCALING width -- what the whole axis would occupy at the current
-- tick size -- and `clip_w` is how much room there actually is. They differ
-- when the projection is longer than the surface, and keeping them separate is
-- what makes the far end get CUT rather than squeezed.
--
-- `label_y` is the TOP of the label's line box. The caller owns it because the
-- caller owns the whole vertical stack (`PhaseStrip.stack`); computing it here
-- from `y` was how a 26px-tall line came to be placed 13px above the bar and
-- drawn straight through it.
function PhaseStrip.draw_one(g, x, y, w, h, label, clip_w, label_y)
  if not g then return end
  local rows = g.rows or 1
  local blockh = rows * (h + ROW_GAP)
  clip_w = clip_w or w
  local edge = x + math.min(w, clip_w)
  -- Clamp to the visible edge rather than the scaled one, so a bar running past
  -- the surface stops at it instead of being drawn off-screen.
  local function cbox(x1, y1, x2, y2, fill)
    if x1 >= edge then return end
    if x2 > edge then x2 = edge end
    box(x1, y1, x2, y2, fill)
  end
  box(x, y, edge, y + blockh, COL.track)

  -- BEFORE the bars: backdrops for the parts of the axis nothing occupies, and
  -- any bar reaching into them must sit on top.
  if g.unclaimed then
    cbox(x + w * g.unclaimed.x0, y, x + w * g.unclaimed.x1, y + blockh,
         COL.unclaimed)
  end
  if g.nohistory then
    cbox(x + w * g.nohistory.x0, y, x + w * g.nohistory.x1, y + blockh,
         COL.nohistory)
  end
  if g.unrecorded then
    cbox(x + w * g.unrecorded.x0, y, x + w * g.unrecorded.x1, y + blockh,
         COL.unrecorded)
  end

  -- THE PAST, full block height and on every row. History is one sequence, not
  -- a set of concurrent lanes -- the player was in one phase per tick -- so it
  -- does not participate in the row packing the future half needs.
  for _, b in ipairs(g.past or {}) do
    local px0, px1 = x + w * b.x0, x + w * b.x1
    cbox(px0, y, px1, y + blockh, solid_for(b.label))
    if b.disagreed then
      -- A claim made over these ticks did not match what happened. Two pixels
      -- along the top edge, on top of the phase: the phase is still what it
      -- was, and this is a note about it.
      cbox(px0, y, px1, y + 2, COL.disagreed)
    end
  end

  for _, b in ipairs(g.bars) do
    local bx0 = x + w * b.x0
    local bx1 = x + w * b.x1
    local ry  = y + (b.row or 0) * (h + ROW_GAP)
    if not b.known then
      -- No length: a tick mark where it begins, never a bar of invented width.
      cbox(bx0, ry, bx0 + 2, ry + h, COL.pending)
    else
      local solid, predicted = colours_for(b.label)
      cbox(bx0, ry, bx1, ry + h, b.future and predicted or solid)
    end
  end

  -- BEFORE the skips and after the bars: it is committed time like a lane, so
  -- frameskip shading belongs on top of it exactly as it does on a phase.
  if g.tail then
    cbox(x + w * g.tail.x0, y, x + w * g.tail.x1, y + blockh, COL.tail)
  end

  -- Skips span every row: a tick the game never draws is not drawn for one
  -- phase and shown for another.
  for _, s in ipairs(g.skips) do
    cbox(x + w * s.x0, y, x + w * s.x1, y + blockh, COL.skip)
  end

  -- NOW. Drawn after every bar and every shading, because it is the line that
  -- says which half of this picture is fact -- and a separator something else
  -- can paint over is not a separator. Full block height plus a little, so it
  -- reads as an axis feature rather than as a segment boundary.
  if g.now then
    local nx = x + w * g.now
    if nx <= edge then
      pcall(gui.hiresline, nx, y - 2, nx, y + blockh + 2, "white", 2)
    end
  end

  -- LAST, ON TOP OF EVERYTHING: the claim does not end where the strip does.
  -- Two pixels on the right edge, above the skip shading and the bars, because
  -- an "incomplete" marker that something else can paint over is not a marker.
  if (g.clipped or 0) > 0 then
    box(edge - 2, y, edge, y + blockh, COL.clipped)
  end

  -- The marker is DROPPED rather than clamped when it falls past the visible
  -- edge. Clamping would park "you are free HERE" on the right-hand edge at a
  -- tick that is not the actionable one -- a confident wrong answer, where an
  -- absent marker is merely an incomplete one.
  if g.actionable then
    local ax = x + w * g.actionable
    if ax <= edge then
      pcall(gui.hiresline, ax, y - 2, ax, y + blockh + 2, "green", 2)
    end
  end

  -- ABOVE the bar with a full line of clearance. At `y - 11 - 2` the glyphs
  -- landed ON the bar -- the line box is 26px, not 11 -- which is the "P1 35
  -- sits in its own colour bar" half of the 2026-08-06 screenshot.
  if label then
    plate_text(x, label_y or (y - TEXT_H - TEXT_GAP), label, "white")
  end
end

-- Read the published stream for both players and draw. Safe to call every
-- frame; draws nothing when nothing is published, which is what a neutral
-- player should look like.
-- THE OVERLAY SURFACE VARIES BY AN ORDER OF MAGNITUDE, and BOTH ends of that
-- range have cost a bug in this file.
--
-- On the headless rig `gui.hiresresolution()` returns 131 x 76, and the hires
-- font is 11px per character there, so "P1  free in 23" wanted ~153px on a
-- 131px surface -- it overflowed by 32 and nothing in the numeric checks could
-- see it, because the geometry was all in 0..1 and perfectly correct. It took
-- a photograph.
--
-- The correction, made 2026-08-06 from a second photograph: the surface is the
-- game VIEWPORT in window pixels (vid_luaoverlay.cpp `VidLuaOverlayGetResolution`
-- returns `s_dest`), so a real training window reports 1136 x 662, not 131 x 76.
-- Every comment in this file that reasoned from "the overlay surface is 131px
-- wide and 76 tall, one row is 11px" was half right: the WIDTH varies, and the
-- 11px was never a row height at all -- it is the character advance. See the
-- font-metrics block above.
--
-- So the label is short, the clearance is real, and both are checked against
-- the surface actually reported rather than a default.
local function fits(text, w)
  return PhaseStrip.text_w(text) <= w
end

-- ------------------------------------------------------------- the stack --
--
-- WHERE EVERY LINE AND BLOCK GOES, in one pure function.
--
-- This did not exist, and the pieces disagreed. The strip's own label was
-- placed at `y - LINE_H - 2` inside draw_one; the FREE line and the coach
-- verdict were placed at `baseline - block_height(H, 1) * (2 - player)`, which
-- is a DIFFERENT y from the block they replace as soon as either player needs
-- more than one row; and the legend's ceiling was `tops[0] - (LINE_H + 2) * 2`,
-- a third arithmetic for the same two lines. Three formulas for one column is
-- how a 26px line came to be given 13px of space.
--
-- Bottom-up, because the baseline is the fixed thing -- it clears the game's
-- own life and meter bars:
--
--     adv line          TEXT_H
--     P1 label          TEXT_H
--     P1 block          rows * (row_h + ROW_GAP)
--     P2 label          TEXT_H
--     P2 block          rows * (row_h + ROW_GAP)
--     ------------------ baseline
--
-- A player with nothing published still gets a single-row block, so the stack
-- does not jump every time an exchange ends -- and so FREE and the coach's
-- verdict land exactly where the strip they replace was.
--
-- `rows` is { [0] = n or nil, [1] = n or nil }. Returns absolute y for every
-- element plus `overflow`, true when the whole column does not fit on the
-- surface at all
-- (the 131x76 rig: three 26px text lines is more than a third of 76px, and
-- pretending otherwise is what draws off the top edge).
function PhaseStrip.stack(H, rows, full)
  H = H or 0
  if full == nil then full = PhaseStrip.full_height end
  local baseline = H - math.floor(H * 0.14)
  local out = { H = H, baseline = baseline, text_h = TEXT_H, blocks = {} }

  for p = 0, 1 do
    local n = (rows and rows[p]) or 1
    if n < 1 then n = 1 end
    out.blocks[p] = { rows = n,
                      row_h = PhaseStrip.row_height(H, n, full),
                      h     = PhaseStrip.block_height(H, n, full),
                      live  = (rows and rows[p]) ~= nil }
  end

  local b1 = out.blocks[1]
  b1.y       = baseline - b1.h
  b1.label_y = b1.y - TEXT_H - TEXT_GAP

  local b0 = out.blocks[0]
  b0.y       = b1.label_y - TEXT_GAP - b0.h
  b0.label_y = b0.y - TEXT_H - TEXT_GAP

  out.adv_y         = b0.label_y - TEXT_H - TEXT_GAP
  out.top           = out.adv_y
  out.overflow      = out.top < 0
  return out
end

-- Per-player FREE countdown state. Module-level because `draw` is called once
-- per rendered frame with no memory of its own, and the transition this tracks
-- is an EDGE -- "the strip was up last frame and is not now" -- which cannot be
-- read from the current frame alone.
local FREE = { [0] = 0, [1] = 0 }

-- WHAT TO SAY, from facts that are exact.
--
-- PURE, and separate from drawing, for the same reason `layout` is: this is
-- where a wrong number would be believed, and the only way to check a string
-- built inside a gui call is to photograph it.
--
-- The free-at figure is unavailable for an attacker -- `phase-feed.lua` passes
-- only EXACT figures into `actionable` and whether the block's end IS the
-- actionable tick is still [OPEN]. That left the label reading just "P1" while
-- the most useful number on screen went unsaid, because it was attached to the
-- wrong question.
--
-- The ACTIVE WINDOW is exact, it is what an attacker is actually asking about,
-- and the strip already has it:
--
--    P1 hit 3   the box is out NOW, three ticks of it left
--    P1 in 5    it opens in five
--    P1 46      an exact free-at claim (a knockdown) -- unchanged
--    P1         nothing exact to say
--
-- Free-at wins when it exists: on a knockdown it IS the question, and two
-- numbers in eleven characters is one too many.
function PhaseStrip.label_for(pub, g, player)
  local txt = (player == 0 and "P1" or "P2")
  if not pub then return txt end

  if pub.actionable and pub.actionable.frames then
    return ("%s %d"):format(txt, pub.actionable.frames)
  end

  -- Nearest active window, which is the first one in lane order: `layout`
  -- preserves the model's ordering and the model emits windows in time order.
  for _, b in ipairs((g and g.bars) or {}) do
    if b.known and b.frames and b.label and b.label:sub(1, 6) == "active" then
      if b.start == 0 then return ("%s hit %d"):format(txt, b.frames) end
      return ("%s in %d"):format(txt, b.start)
    end
  end
  return txt
end

-- WHY THERE IS NOTHING TO DRAW -- the line that replaces an empty strip.
--
-- THIS IS THE WHOLE POINT OF THE VIEWER BEING AN ALL-STATE VIEWER. A blank
-- strip used to mean eight different things and one of them was good news. A
-- player who has just guarded is locked in, exactly as a knocked-down player
-- is, and drawing nothing for them says "you are free" -- which is the single
-- most dangerous thing this surface can say, because it is the thing they act
-- on.
--
-- PURE, and separate from drawing, for the reason `advantage_text` is: it is a
-- string a player would act on and a string built inside a gui call can only be
-- checked with a camera. The vocabulary and both its renderings live in
-- `PhaseModel` -- one table, read here -- so a token cannot be changed in one
-- place and stay stale in the other.
--
-- IT YIELDS TO EVERYTHING THAT SAYS MORE. Bars win, the coach's verdict wins,
-- and FREE wins -- this is what is left when none of them has anything, and it
-- is shown on the same label line so the eye does not move.
--
-- Returns nil when there is nothing honest to say: no publication at all, or a
-- reason the vocabulary does not know. nil means draw nothing, never a blank
-- token, because an empty plate reads as a rendering bug rather than as a
-- state.
function PhaseStrip.state_text(reason, player)
  local tok = PhaseModel.reason_short(reason)
  if not tok then return nil end
  -- `free` has its own line already (FREE, in green, on an edge) and it is
  -- earned rather than asserted -- see `free_hold`. Printing a second, duller
  -- one every neutral frame would drown it.
  if tok == "FREE" then return nil end
  return ("P%d %s"):format((player or 0) + 1, tok)
end

-- FRAME ADVANTAGE, as a line: whose it is, how much, and whether it is exact.
--
-- PURE, for the reason `label_for` is: this is a number a player would act on,
-- and a string built inside a gui call can only be checked with a camera.
--
--    ADV P1+2      P1 recovers two ticks first, and both terms are exact
--    ADV P2~-5     P2 is five ticks punishable, from at least one estimate
--
-- NO SPACE BEFORE THE SIGN, and that is a measurement, not a style choice. With
-- one, `ADV P2 ~-99` is 11 characters -- 121px against the 117px of usable
-- width on the 131px surface the headless rig reports. It overflowed, the spec
-- caught it, and closing the space brings the widest two-digit form to 110px.
-- Past two digits the draw path declines to draw rather than truncating; a
-- half-drawn "+1" reads as "+1" when the figure was "+12".
--
-- THE TILDE IS NOT DECORATION. `PhaseModel.advantage` marks the difference
-- exact only when BOTH sides are, and the defender's figure is `freeze + curve`
-- and NOT exact while hit-freeze counts. Dropping the mark would turn an
-- estimate into a claim, which is the specific thing `moves-panel.lua` refused
-- to do for years by calling its number "stun difference" instead.
--
-- Returns nil when there is nothing honest to say -- no exchange, a trade, or a
-- missing term -- and nil means draw nothing, never "0".
function PhaseStrip.advantage_text(adv)
  if not (adv and adv.frames and adv.attacker) then return nil end
  return ("ADV P%d%s%+d"):format(adv.attacker, adv.exact and "" or "~",
                                 adv.frames)
end

-- THE PERSISTING FIELD, read from one player's seat.
--
-- Two problems with the line above, as a thing to actually play with. It is
-- oriented to whoever ATTACKED, so its sign flips depending on who swung and it
-- cannot be glanced at. And it is gone the instant the exchange ends -- which
-- is precisely when you have the attention to read it.
--
-- This is the fix for both: always P1's seat (or whoever `player` names), and
-- it falls back to the last interaction rather than blanking.
--
--   ADV P1+5      live, and P1 is five ticks ahead
--   ADV P1~-5     live, five behind, one term estimated
--   WAS P1-5      nothing live -- this is what the previous exchange came to
--
-- WIDTH IS WHY IT IS `WAS` AND NOT `LAST`, and why there is no space before the
-- sign. Both were written the readable way first and both overflowed: `LAST P1
-- +99` is 11 characters = 121px against 117px of usable width, and closing the
-- space still leaves `LAST P1~+99` at 11. `WAS` brings the worst case to 10.
--
-- This is the SECOND time this exact overflow has been introduced in this file
-- -- `advantage_text` carries the same note two hundred lines up. The width
-- spec caught it both times, which is the argument for sweeping every form
-- rather than checking one string.
--
-- THE PREFIX IS THE WHOLE POINT OF SEPARATING THEM. A remembered figure shown
-- as though it were live is the same hazard `phase-feed.lua` expires
-- publications to avoid -- a frozen projection looks exactly like a live one.
-- `LAST` is that expiry made visible instead of silent.
--
-- PURE. `live` and `last` are `PhaseModel.exchange` results (either may be
-- nil); `player` is 1 or 2. Returns text, is_stale -- or nil when there is
-- nothing to say at all, which is a round that has not had an exchange yet.
function PhaseStrip.advantage_field(live, last, player)
  player = player or 1
  local ex, stale = live, false
  if not ex then ex, stale = last, true end
  local a = PhaseModel.advantage_for(ex, player)
  if not a then return nil end
  return ("%s P%d%s%+d"):format(stale and "WAS" or "ADV", player,
                                a.exact and "" or "~", a.frames), stale
end

-- ------------------------------------------------------------------ legend --

-- THE WHOLE KEY, ALWAYS. Not "what is on screen right now".
--
-- WHAT THIS USED TO BE, and why the argument for it was wrong. The legend was
-- derived from the layouts actually being drawn, on this reasoning: "a full
-- legend does not fit -- the overlay surface the headless rig reports is 131px
-- wide and 76 tall, one row is 11px, and fourteen rows is more than twice the
-- height of the whole strip area."
--
-- BOTH NUMBERS IN THAT SENTENCE WERE WRONG, and the surface it describes is
-- gone anyway:
--
--   * 131x76 is the HEADLESS rig. A real training window reports ~1136x662 --
--     `gui.hiresresolution()` returns the game viewport in window pixels, and
--     the 131 was only ever the offscreen fixture.
--   * 11 was the character ADVANCE, not a row height. The real line box is 26.
--     (See the font-metrics block above: assuming those were the same number
--     is the whole of the legend-overlap bug.)
--   * and the legend is not on the overlay at all now. It is a wrapping row of
--     chips in a margin band, which has its own room and covers no play area.
--
-- So the reason to derive it is gone, and deriving it cost a mechanism: a
-- derived key BLINKS as phases come and go, which is why it needed a 240-draw
-- hold to stop rows popping in and out. A permanent key cannot blink, so the
-- hold, its expiry bookkeeping and `legend_held_rows` were all deleted with it.
--
-- IT IS SMALL, MEASURED RATHER THAN HOPED. All 16 chips at the shell's pinned
-- 18px need 1138px on one line, so a band wider than that is one row (22px) and
-- a narrower one wraps to two (47px). The band's own floor is
-- MarginLayout.DEFAULT_BAND_PX (52px) and the publisher no longer asks for a
-- title line, so BOTH cases fit inside the height the band already had -- the
-- permanent key does not grow the band, and the band's height is the game's
-- space. margin.lua's `tick` carries that arithmetic.
--
-- CONSTANT, so it is built once at load rather than rebuilt per draw. Nothing
-- about it depends on the frame.
--
-- Switching it off is the MENU's job (`margin_legend` = "off"), which removes
-- the band and gives the room back. `legend_on` below is the module-level kill
-- switch behind that, not a second user-facing setting.
PhaseStrip.legend_on = true

local LEGEND_ORDER = {
  "startup", "active", "recovery",             -- attacker
  "hurt", "pushback", "blockstun", "gap",      -- defender
  "airborne", "downtime", "slide", "getup", "reversal",  -- downed
  "fallback",
}

-- The key, in one canonical order. The three non-lane entries come LAST and in
-- this order: `committed`, `free` and `skipped` are properties OF the timeline
-- rather than phases on it, so they read as a separate group without needing a
-- rule to say so.
--
-- Every colour is read from the same `COL` table the bars are drawn from, so a
-- hue and its key entry cannot drift apart -- there is one palette, read twice.
local function build_entries()
  local rows = {}
  for _, k in ipairs(LEGEND_ORDER) do
    rows[#rows + 1] = { key = k, col = COL[k] }
  end
  rows[#rows + 1] = { key = "committed", col = COL.tail }
  rows[#rows + 1] = { key = "free",      col = COL.act  }
  rows[#rows + 1] = { key = "skipped",   col = COL.skip }
  -- The two axis-level entries, last: they describe the STRIP rather than the
  -- player, and an unexplained coloured region is only marginally better than
  -- an unexplained blank one -- which is the argument `tail` already won.
  rows[#rows + 1] = { key = "unclaimed", col = COL.unclaimed }
  rows[#rows + 1] = { key = "clipped",   col = COL.clipped   }
  return rows
end

local LEGEND_ENTRIES = build_entries()

-- The permanent key. Returns the SAME table every call -- it is constant, and
-- copying it per draw would be allocating once a frame to hand back something
-- that never changes. Treat it as read-only.
function PhaseStrip.legend_entries()
  return LEGEND_ENTRIES
end

-- THE LEGEND'S GEOMETRY IS NOT HERE ANY MORE. `legend_layout` and
-- `PhaseStrip.LEGEND` were the overlay renderer's chip rectangles; they were
-- flagged dead when the legend moved to the margin band and are now deleted
-- along with their specs. The band computes its own chip geometry through
-- MarginLayout.chips(), mirrored by margin_panels.cpp's DrawBand.

function PhaseStrip.draw()
  if type(vsav) ~= "table" or not vsav.publishedlanes then return false end
  if type(gui) ~= "table" or not gui.hiresbox then return false end

  local W, H = 384, 224
  if gui.hiresresolution then
    local ok, w, h = pcall(gui.hiresresolution)
    if ok and w and h and w > 0 then W, H = w, h end
  end

  local margin = math.floor(W * 0.06)
  if margin < 2 then margin = 2 end
  local w = W - margin * 2
  if w < 16 then return false end          -- nowhere to draw; say so by not drawing

  -- STACKED FROM THE BOTTOM UP, and each player's block is now a DIFFERENT
  -- HEIGHT, so the two cannot be placed with one fixed stride any more.
  --
  -- A player's block is as many rows as they have concurrent segments: an
  -- attacker's chain is one row, a defender's reaction / pushback / blockstun
  -- are three. Laying them out with the old `row * (2 - player)` put P1's block
  -- through P2's the moment either needed more than one.
  --
  -- So: resolve both first, then place P2 against the baseline and P1 above
  -- whatever P2 actually occupies.
  local drew = false
  local pubs, gs, nrows = {}, {}, {}
  for player = 0, 1 do
    pubs[player] = vsav.publishedlanes(player, 8)
    -- THE PAST COMES FROM THE FEED, NOT FROM THE PUBLICATION. `publishlanes` is
    -- a per-player projection binding with no history field, and the same
    -- argument that keeps `advantage` and `reason` Lua-side applies: inventing a
    -- C++ change to carry a ring is the wrong trade. The strip still reads the
    -- FUTURE back through the publication so it and the panel cannot disagree.
    gs[player] = PhaseStrip.layout(pubs[player], PhaseStrip.filters,
                                   PhaseFeed.recent(player))
    nrows[player] = gs[player] and gs[player].rows or nil
  end

  -- CLEAR OF THE GAME'S OWN HUD, and every y in one place. A 4px gap put the
  -- second strip straight through the life and meter bars along the bottom --
  -- legible in the numbers, unreadable on screen. See PhaseStrip.stack.
  local st = PhaseStrip.stack(H, nrows)
  local tick = PhaseStrip.tick_px_auto and PhaseStrip.tick_px(W)
               or PhaseStrip.TICK_PX

  for player = 0, 1 do
    local pub, g = pubs[player], gs[player]

    -- COMMITTED, NOT "SOMETHING IS DRAWN". These stopped being the same thing
    -- when the past half arrived: a free player with history still produces a
    -- layout, and keying FREE on "a layout exists" would mean the FREE line
    -- never fired again. `bars` is the MODEL's lanes -- what the player is
    -- committed to now -- which is what FREE has always been about, and it is
    -- also what every existing probe's neutral control counts.
    local committed = g ~= nil and #g.bars > 0

    -- Advanced exactly once per player per draw, before anything reads it.
    FREE[player] = PhaseStrip.free_hold(FREE[player], committed)

    -- THE VERDICT, once the knockdown is over and the strip has nothing left to
    -- draw. This is the half that makes it a trainer rather than a readout: the
    -- countdown tells you when you WILL be free, and this tells you what you
    -- did about it. Shown where the strip was, so the eye does not move.
    local v = WakeupCoach.showing and WakeupCoach.showing(player) or nil
    if v and not committed then
      -- EXACTLY WHERE THE STRIP WAS. `stack` reserves a single-row block for a
      -- player with nothing published, so this is the same label line the bar
      -- had -- the old `baseline - block_height(H, 1) * (2 - player)` was a
      -- second formula and put it somewhere else whenever a block was taller
      -- than one row.
      local txt = ("P%d  %s"):format(player + 1, v.text)
      if v.policy then txt = ("%s  [%s]"):format(txt, v.policy) end
      if fits(txt, w) and plate_text(margin, st.blocks[player].label_y, txt,
                                     v.outcome == "exact" and "green" or "white") then
        drew = true
      end
    end

    if g then
      local y  = st.blocks[player].y
      local rh = st.blocks[player].row_h

      -- SHORT. "P1 23" is five characters; the long form did not fit and there
      -- is no width to spend on prose over a game.
      --
      -- THE NUMBER ONLY APPEARS FOR AN EXACT CLAIM, and for the attacker and
      -- the defender that means it usually does not appear at all. That is
      -- correct rather than a gap:
      --
      --   * a DEFENDER has no time-to-actionable claim, because the gap after
      --     the pushback curve is unencoded (phase-model.lua's rule 4);
      --   * an ATTACKER has a figure but it is flagged not-exact, because
      --     whether the block ending IS the actionable tick is [OPEN], and
      --     phase-feed.lua passes only exact figures through to `frames`.
      --
      -- The lanes still carry every phase length exactly. What is withheld is
      -- the one number that would read as "you are free HERE", which is the
      -- claim that cannot yet be made -- so the label says what IS exact
      -- instead of nothing. See PhaseStrip.label_for.
      local txt = PhaseStrip.label_for(pub, g, player)
      if (pub.dropped or 0) > 0 then txt = txt .. ("+%d"):format(pub.dropped) end
      -- The claim runs past the right edge. One character, because the coloured
      -- edge bar is the primary signal and this only has to stop the NUMBER
      -- beside it reading as complete.
      if (g.clipped or 0) > 0 then txt = txt .. ">" end
      -- Rather than run off the edge, say less. A truncated label is a wrong
      -- label, and a number half off the screen is worse than no number.
      if not fits(txt, w) then txt = (player == 0 and "P1" or "P2") end
      if not fits(txt, w) then txt = nil end

      -- FIXED PIXELS PER TICK: the axis is scaled to what it WANTS at the
      -- current tick size, and clipped to what there is. Passing `w` for both
      -- is what made a tick's width depend on the projection's length.
      local want_px, vis = PhaseStrip.axis_px(g.total, w, tick)
      PhaseStrip.draw_one(g, margin, y, want_px, rh, txt, w,
                          st.blocks[player].label_y)
      -- What the last draw actually decided, for a probe to read back. The
      -- geometry is checkable offline; WHERE it was put on a surface of a size
      -- only the running emulator knows is not, and that is where the label
      -- ended up through the bar and off the edge.
      --
      -- `h` is the BLOCK height now, not one row's -- the probes assert the
      -- block is inside the surface, and a per-row figure would let a
      -- three-row block hang off the bottom while the check passed.
      PhaseStrip.last = { W = W, H = H, x = margin, y = y, w = w,
                           h = st.blocks[player].h, rows = g.rows, row_h = rh,
                           label = txt, player = player,
                           text_y = txt and st.blocks[player].label_y or nil,
                           -- The line box the label really occupies, so a probe
                           -- can assert clearance against the font instead of
                           -- against a literal that was 11 and should have been
                           -- 26.
                           text_h = TEXT_H,
                           -- What the fixed tick size wanted, and what fit. A
                           -- strip cut off at the surface edge looks exactly
                           -- like a complete one, so the difference is recorded
                           -- rather than left for a photograph to reveal.
                           tick_px = tick,
                           axis_px = want_px, ticks_total = g.total,
                           ticks_visible = vis,
                           truncated = math.max(0, (g.total or 0) - vis),
                           -- TWO DIFFERENT TRUNCATIONS, and keeping them apart
                           -- is the point. `truncated` is the SURFACE being too
                           -- narrow for the horizon; `clipped` is the CLAIM
                           -- being longer than the horizon. One is a window
                           -- size, the other is a fact about the game, and a
                           -- probe that conflated them would report a resize as
                           -- a model error.
                           reach = g.reach, clipped = g.clipped,
                           unclaimed = g.unclaimed and
                             (g.total - (g.reach or 0)) or 0 }
      drew = true

    elseif not v and (FREE[player] or 0) > 0 and not g then
      -- FREE, where the strip just was. Only when the coach has no verdict of
      -- its own for this player -- it owns this line and says something more
      -- specific when it speaks.
      local fy = st.blocks[player].label_y
      local ftxt = ("P%d FREE"):format(player + 1)
      if fits(ftxt, w) and plate_text(margin, fy, ftxt, "green") then
        -- MONOTONIC, for a probe to assert against. FREE is up for FREE_HOLD
        -- draws -- about a fifth of a second -- so a `sleep N; screenshot`
        -- catches it by luck and not otherwise. A counter turns "did this ever
        -- reach the screen" from a photograph into a check.
        PhaseStrip.free_count = (PhaseStrip.free_count or 0) + 1
        PhaseStrip.last_free  = { player = player, text = ftxt, y = fy }
        drew = true
      end

    elseif not v then
      -- NOTHING TO DRAW, AND A REASON FOR IT. Last in the chain on purpose:
      -- bars, the coach's verdict and the FREE edge all say more, and each has
      -- already had its turn above.
      local stxt = PhaseStrip.state_text(PhaseFeed.reason
                                         and PhaseFeed.reason[player], player)
      if stxt and fits(stxt, w)
         and plate_text(margin, st.blocks[player].label_y, stxt, "white") then
        PhaseStrip.last_state = { player = player, text = stxt,
                                  y = st.blocks[player].label_y }
        drew = true
      else
        PhaseStrip.last_state = nil
      end
    end
  end

  -- THE LEGEND IS NOT DRAWN HERE ANY MORE. It is HANDED OVER.
  --
  -- It used to sit on the game: first at 22% down the surface, then
  -- bottom-aligned just above the ADV line. Both placements were arguments
  -- about where on the play area a key does the least damage, and the answer
  -- to that argument is "nowhere". The shell composites the game inside a dock
  -- node, so there is room AROUND it, and the bottom margin band is a place a
  -- key costs the play area nothing at all.
  --
  -- AND IT IS THE WHOLE KEY, NOT A DERIVED ONE. The set is constant, so this
  -- hands over the same table every draw; there is no live scan, no hold and
  -- no expiry, because a permanent key cannot blink.
  --
  -- THE CONSTRAINT ALSO CHANGED, and that is the point of the move. On the
  -- overlay the key had to be small because it was covering the thing it
  -- explained, and it was still too big. In a band it is not covering
  -- anything, so the band renderer (margin_panels.cpp's DrawBand, via
  -- MarginLayout.chips) can lay it out to be READ -- real proportional text at
  -- the shell's own font size, wrapping into as many rows as the band has,
  -- with the overflow counted rather than silently dropped.
  --
  -- Nothing is gated on the band existing. If the margins are off, or a build
  -- has no margin seam, `Margin.set_legend` is pure bookkeeping and the rows
  -- simply go unpublished -- which is the same as today's "the legend did not
  -- fit", minus the guessing.
  if PhaseStrip.legend_on then
    -- The whole key, every draw. No hold, no live set, no bookkeeping: with a
    -- permanent legend there is nothing that could blink, so there is nothing
    -- to damp.
    Margin.set_legend(PhaseStrip.legend_entries())
    -- `last_legend` no longer reports how many chips were DRAWN, and with a
    -- fixed set there is nothing left to observe -- the content is known in
    -- advance, so a count would only restate LEGEND_ENTRIES. The band's own
    -- overflow is counted by the renderer and readable through
    -- margin.published().
    PhaseStrip.last_legend = { rows = #LEGEND_ENTRIES, published = true }
  else
    -- Explicitly empty, not "never called": an empty band and an absent
    -- publisher are different facts and the band draws them differently.
    Margin.set_legend({})
    PhaseStrip.last_legend = nil
  end

  -- P1'S ADVANTAGE FIELD, above both blocks.
  --
  -- Read from the feed rather than recomputed, for the reason at the top of
  -- this file: the strip and the panel disagreeing would be a bug nobody could
  -- see was a bug. Only the SEAT changes here, through
  -- `PhaseModel.advantage_for`, and that is a model rule rather than a display
  -- one.
  --
  -- PERSISTS, so it is NOT gated on both publications being fresh any more.
  -- That gate was right for a live-only line -- no publication, no exchange to
  -- report -- but this field's whole job is to survive the exchange ending, and
  -- the exchange ending is exactly when the publications go away.
  --
  -- Staleness is carried in the TEXT (`LAST`) rather than by withholding it,
  -- which is the honest version of the same caution.
  local adv_txt, adv_stale =
    PhaseStrip.advantage_field(PhaseFeed.advantage, PhaseFeed.last_exchange, 1)
  if adv_txt then
    -- Above P1's own label line, and only if the surface actually has the room
    -- above it -- on the 131x76 headless rig three 26px text lines plus two
    -- blocks is more height than exists, and `stack` says so via `overflow`.
    local ay = st.adv_y
    if ay >= 0 and fits(adv_txt, w) then
      -- THE SIGN IS P1'S, so the colour has to be too. Colouring from the
      -- attacker-oriented figure would paint "P1 -5" green whenever P2 was the
      -- one plus, which is the single most misleading thing this line could do.
      local mine = PhaseModel.advantage_for(
        PhaseFeed.advantage or PhaseFeed.last_exchange, 1)
      -- Live is green/red; a remembered one is white. Two channels saying the
      -- same thing as the LAST prefix, because a stale number read as live is
      -- the hazard this whole field is built around.
      local col = adv_stale and "white"
                  or (((mine and mine.frames) or 0) >= 0 and "green" or "red")
      plate_text(margin, ay, adv_txt, col)
      PhaseStrip.last_advantage = { text = adv_txt, x = margin, y = ay,
                                    stale = adv_stale }
      drew = true
    else
      -- Say nothing rather than truncate. A half-drawn "+1" reads as "+1" when
      -- the figure was "+12", and this is the number a player acts on.
      PhaseStrip.last_advantage = nil
    end
  else
    PhaseStrip.last_advantage = nil
  end
  return drew
end

-- Attach to the hires overlay layer. Returns the previous callback, or nil when
-- there is nothing to attach to.
function PhaseStrip.attach()
  if type(gui) ~= "table" or not gui.registerlayer then return nil end
  return gui.registerlayer("overlay", function() PhaseStrip.draw() end)
end

return PhaseStrip
