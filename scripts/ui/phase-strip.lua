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
-- The scrub adapter. Returns nil on a build with no rewind surface, which the
-- strip renders as "no marks" rather than as "everything is landable".
local ScrubLive   = require 'scripts.state.scrub-live'
-- The body ribbons' vocabulary and the ring -> row walker. Pure; the two bytes
-- it derives from are sampled once per logic tick by phase-feed's `observe`.
local BodyLane    = require 'scripts.state.body-lane'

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

-- WHICH TICKS ARE MARKED -- a set of tick offsets, pushed in by
-- scripts/state/tape-marks-live.lua, read on the next draw. Empty by default,
-- which is the honest state on a build where nothing publishes marks.
--
-- *** IT IS NOT A NEW COLOUR, AND IT MUST NEVER BECOME ONE. ***
--
-- A mark is drawn as a TREATMENT ON THE EVENT ALREADY THERE -- a short tick
-- above the cell, in that event's OWN hue (see draw_one) -- and it therefore
-- needs no legend row of its own. That is a hard constraint rather than a
-- preference: `build_entries` below measures the cost of a chip at 25px, the
-- shipped legend ALREADY drops 13 chips at the 104px grant, and a mark whose
-- key is in the `+N` overflow is an undecodable colour, which is the exact
-- defect the legend exists to prevent. A highlight nobody can look up is worse
-- than no highlight.
--
-- PUSHED RATHER THAN PULLED so this file requires nothing new; see the require
-- note at the top of tape-marks-live.lua for why the other direction is a cycle.
PhaseStrip.marked = {}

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

-- IS THIS LABEL SWITCHED OFF? The `hide`/`only` half of the filter, split out
-- because it is the half that applies to EVERYTHING the tape carries -- lanes,
-- past segments and events alike -- while `hide_empty` below is about a LANE
-- with no length and means nothing for the other two. Applying `visible` whole
-- to the past dropped every segment of it, because a past segment has `from`
-- and `to` rather than `frames`.
local function shown_label(label, f)
  if f.hide and f.hide[label] then return false end
  if f.only and next(f.only) ~= nil and not f.only[label] then return false end
  return true
end

PhaseStrip.shown_label = shown_label

local function visible(l, f)
  if not shown_label(l.label, f) then return false end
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
-- THE TAPE. Not an axis, and the difference is the whole design.
--
--   x = centre + (tick - now) * PX_PER_TICK
--
-- The centre line IS the current frame. Time moves past it: every tick the
-- whole tape shifts left by exactly one cell, ticks enter at the right and
-- leave at the left, at constant velocity, always. Left of centre is what the
-- machine DID; right of centre is what the model CLAIMS will happen.
--
-- WHAT THIS DELETED, and it deserves naming because it was two rounds of work:
-- a normalised axis with a `total`, then a fixed 200-tick horizon to stop that
-- total moving. Both were approximations of a tape. With position computed from
-- distance-to-now there is no denominator to move, so a cell cannot shift
-- except by time passing -- the anti-jumping property, exactly, rather than an
-- arrangement that achieves it.
--
-- IT IS NOT A COUNTDOWN. The earlier design's "P1 45" shrinking toward zero was
-- the wrong metaphor: a countdown redraws the same span at a new scale every
-- tick, a tape moves it one cell left and leaves it alone.
--
-- WHOLE PIXELS, AND THIS MATTERS MORE THAN IT DID STATIC. A fractional cell
-- rounds differently at different offsets, so on a scrolling tape the cells
-- would visibly shimmer as they slide -- a defect that a still photograph
-- cannot show and motion makes obvious.
--
-- HOW MUCH TAPE IS VISIBLE is a CONSEQUENCE of this and the surface width, not
-- a number anyone chooses: `visible_ticks(w)`. On the 1136px training window
-- the strip gets ~1000px after margins, so 5px per tick shows 200 ticks -- 100
-- of history and 100 of claim. On the 380px offscreen fixture it shows ~67.
PhaseStrip.PX_PER_TICK = 5

-- Ticks the tape can show at a given drawable width, and how many sit each side
-- of the playhead. Pure, so "did it fit" is answerable without a screenshot.
function PhaseStrip.visible_ticks(w)
  local px = PhaseStrip.PX_PER_TICK
  if px < 1 then px = 1 end
  local n = math.floor((w or 0) / px)
  if n < 1 then n = 1 end
  return n, math.floor(n / 2)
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
  -- Bounds the WALK, not the picture: draw_one clips whatever runs off the
  -- left edge, so this only has to be at least as long as any tape can show.
  limit = limit or 400
  local n = #history
  local segs, cut = {}, nil
  if n == 0 then return segs, 0, nil end

  local errors = PhaseStrip.prediction_errors(history)

  -- Walk NEWEST first, so the cell nearest the playhead is exact and a
  -- discontinuity simply stops the walk rather than shifting everything.
  local off = 0
  -- THE HIGHEST FRAME THIS HISTORY HAS EVER SEEN, which is what tells a WRAP of
  -- the game's counter from the machine being moved. See the wrap note in the
  -- walk below; `PhaseFeed.record` calibrates the same way off its own `r.hi`.
  local hi = nil
  for k = 1, n do
    local fr = history[k].frame
    if fr and (hi == nil or fr > hi) then hi = fr end
  end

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
      -- A BACKWARDS JUMP IN THE GAME'S COUNTER. The machine was moved -- a
      -- savestate load or a rollout -- so older ticks are not the history that
      -- led to now.
      --
      -- ...UNLESS IT IS THE COUNTER WRAPPING, and reading a wrap as a load cost
      -- the whole past half of this tape. The rule here was "backwards by more
      -- than 8 means the machine moved", which is the exact rule
      -- `PhaseFeed.record` removed from the ring (phase-feed.lua:129-145) and
      -- for the same reason: the counter is MASKED TO 0-31
      -- (scripts/state/frameskip.lua, COUNTER_ADDR), so 31 -> 0 satisfies it and
      -- the walk stopped at every wrap. `[MEASURED 2026-08-07, offline]` 100
      -- contiguous ticks of one phase, `frame = i % 32`, came back as ONE
      -- segment reaching 5 ticks -- so the visible past was never more than the
      -- ticks since the last multiple of 32, cycling 31 -> 0 -> 31. The symptom
      -- is a tape that looks like it works and simply never remembers much,
      -- periodically.
      --
      -- SELF-CALIBRATING, exactly as `record` does it, because the modulus is a
      -- property of the game rather than something to hardcode twice: a jump is
      -- a WRAP when it goes from near the highest value this history has ever
      -- held to near zero. Anything else is the machine being moved.
      local newer = history[j + 1].frame
      if p.frame and newer and p.frame > newer then
        local wrap = (hi ~= nil) and (p.frame >= hi - 3) and (newer <= 3)
        if not wrap then
          cut = from
          break
        end
      end
      if p.label ~= e.label or errors[p.seq] ~= nil then break end
      -- A PHASE-LESS RUN ALSO BREAKS ON ITS REASON, and only a phase-less one.
      --
      -- A tick with no running lane carries `label = nil` (phase-feed.lua:175),
      -- so `p.label ~= e.label` cannot separate "I was free" from "the model
      -- could not say" -- eight different states with the same nil. Merging
      -- them takes the NEWEST entry's reason for the whole run, which is how a
      -- single unmapped tick would repaint two hundred free ones as an
      -- admission (and, before the drop in `layout` below, as a grey wash).
      -- Labelled runs are left alone: `recovery` is `recovery` whether the
      -- model called it committed or projected, and splitting on that would
      -- shatter every span the tape draws.
      if e.label == nil and p.reason ~= e.reason then break end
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
--   clipped    ticks of claim that fall past the horizon, 0 when none
--
-- `history` is scripts/state/phase-feed.lua's ring, oldest first. Omit it and
-- the past half is simply empty -- which is what an offline caller correctly
-- gets, and what the first seconds of a match genuinely look like.
--
-- `pub` IS OPTIONAL, AND THAT IS THE FIX FOR "WHENEVER SCROBBLING BACKWARD,
-- THE TIMELINE DISAPPEARS". `[MEASURED 2026-08-08]`
-- scripts/probes/engine/investigate_scrub_blanks_the_tape.lua.
--
-- This used to open `if not pub or not pub.lanes then return nil end`, so a
-- missing PROJECTION suppressed the PAST as well -- and the past is not the
-- projection's to withhold. It comes from phase-feed's ring, which the same
-- run proves is fully intact across a seek (recent 100 -> 100, seq 130 -> 130).
--
-- WHY THE PROJECTION GOES MISSING ON A SCRUB, which is the part that is not
-- obvious: fbneo-rr stamps every publication with the GAME's own tick counter
-- (0xFF8081) and rejects it when `((now - stamp) + 256) % 256 > 8`
-- (src/burner/vsav_timeline_record.cpp:416). A rewind seek moves that byte
-- BACKWARDS -- measured 218 -> 187 on a 31-tick scrub -- which the modular age
-- test reads as 225 ticks old. So `vsav.publishedlanes(player, 8)` returns nil
-- for EVERY backwards seek of 1..247 ticks, the strip returned nil, and the
-- whole tape went with it. `ScrubLive.pause_after_seek` then stops the machine,
-- so no tick runs, so nothing republishes, and it STAYS gone until the user
-- resumes. That is the reported symptom exactly.
--
-- The claim is still withheld when there is nothing to claim -- `bars` is
-- simply empty, `reach` 0 -- and a caller with no past, no events and no lanes
-- still gets nil from the check below. "Nothing at all" and "no claim yet" stay
-- different answers; only the second one now draws.
-- `marked` is a set of TICK OFFSETS to treat -- scripts/state/tape-marks.lua's
-- `highlight`. Optional and additive: absent, every event is unmarked and this
-- function behaves exactly as it did, which is what lets the four probes and
-- the offline callers pass five arguments unchanged.
--
-- A SET RATHER THAN AN INDEX, so "mark the whole of the last exchange" is the
-- same seam with more entries rather than a second argument.
function PhaseStrip.layout(pub, filters, history, events, scrub, marked)
  local f = filters or PhaseStrip.filters

  local bars = {}
  local hidden_lanes = 0
  for _, l in ipairs((pub and pub.lanes) or {}) do
    if visible(l, f) then bars[#bars + 1] = l
    elseif not shown_label(l.label, f) then
      -- Only a HIDDEN lane counts. `hide_empty` also drops lanes, and counting
      -- those would report the user hiding things they never switched off.
      hidden_lanes = hidden_lanes + 1
    end
  end
  -- THE PAST AND THE EVENTS GO THROUGH THE FILTER TOO.
  --
  -- THEY DID NOT, AND THAT WAS A REAL DEFECT. `visible()` was applied to
  -- `pub.lanes` alone, so hiding a kind removed it from the CLAIM and left it
  -- on the HISTORY -- measured by verify_margin_tape as `slide` present on 42
  -- ticks and removed on 14. On screen that is a phase you switched off still
  -- covering half the tape, which reads as a broken checkbox rather than as a
  -- half-applied one. It was compensated at the publisher; the fix belongs
  -- here, because every consumer of `layout` inherits it.
  --
  -- EVENTS FILTER ON `kind`, NOT ON `label`. An event's kind IS a legend key
  -- and it carries no phase label at all, so the same filter is asked the same
  -- question in the vocabulary the event actually has -- see `key_for`, which
  -- is total over both.
  -- COUNTED WHERE IT IS FILTERED, which is the only place the number exists.
  --
  -- Moving the filter here silenced the count that used to be taken at the
  -- publisher: `Margin.tape_from_layouts` drops nothing now, so its `dropped`
  -- is 0, and a count taken from the survivors is always 0 by construction.
  -- `verify_margin_tape` caught it immediately -- "the tape SAID what it hid on
  -- every such tick (38/63)" -- which is the right shape of check: it asserts
  -- the tape ANNOUNCES its omissions, not merely that it makes them.
  --
  -- So `hidden` is the whole loss across all three collections, and the
  -- publisher adds only what IT drops on top.
  local hidden_n = 0
  -- A FREE TICK IS NOT A PHASE, AND IT MUST NOT BE PAINTED AS ONE.
  --
  -- This is the whole "grey wash". A tick where the player has no running lane
  -- is recorded with `label = nil` (phase-feed.lua:175); `key_for` answers
  -- `fallback` for a non-string, so every neutral tick resolved to the one
  -- colour that means "a label this table has not met" -- and `past_segments`
  -- merges the entire neutral run into ONE segment, so the tape drew a single
  -- grey block over everything left of the playhead. A player is neutral most
  -- of the time, which is why it read as periodic: colour during a move, wash
  -- the rest of the time.
  --
  -- DROPPED RATHER THAN RECOLOURED. The tape's own rule, in draw_one below:
  -- "THE TAPE IS OPAQUE AND OTHERWISE BLANK ... nothing else painted where
  -- nothing happened", which is the argument that retired the `unclaimed`,
  -- `nohistory` and `unrecorded` bands. A free tick is exactly "nothing
  -- happened" -- the model published no lane for it. Painting it in the
  -- legend's `free` hue instead is a one-line change here if the blank ever
  -- turns out to read as "no record"; it would still be a wash, in green.
  --
  -- ONLY `free`. The other seven reasons are the model ADMITTING it cannot
  -- say (`unmapped`, `no_handler`, `no_block`, ...), and an admission has to
  -- stay visible -- those keep resolving to `fallback` grey, which is what
  -- that colour is for. NOT counted into `hidden`: that number is what the
  -- user's filter removed, and reporting a free stretch there would say a
  -- checkbox hid something it never showed.
  local past = {}
  for _, p in ipairs(PhaseStrip.past_segments(history or {})) do
    if p.label == nil and p.reason == PhaseModel.REASON.free then -- nothing happened
    elseif shown_label(p.label, f) then past[#past + 1] = p
    else hidden_n = hidden_n + 1 end
  end
  local evs = {}
  for _, e in ipairs(events or {}) do
    if shown_label(e.kind, f) then evs[#evs + 1] = e
    else hidden_n = hidden_n + 1 end
  end
  if #bars == 0 and #past == 0 and #evs == 0 then return nil end

  -- EVERYTHING BELOW IS IN TICKS RELATIVE TO NOW. 0 is the playhead, negative is
  -- the past, positive is the claim. There is no denominator and no width here:
  -- `draw_one` turns a tick offset into a pixel with
  --
  --     x = centre + off * PX_PER_TICK
  --
  -- and that single rule is what makes the tape a tape. A cell's position
  -- depends only on its distance from now, so a cell CANNOT MOVE except by time
  -- passing -- which is the strongest form of the anti-jumping property, and the
  -- reason the normalised axis is gone rather than having scroll layered on it.
  local out = { bars = {}, past = {}, events = {}, skips = {},
                actionable = nil, rows = 1,
                -- What the FILTER removed, across lanes, past and events. The
                -- tape puts this on its own face; see the note above.
                hidden = hidden_n + hidden_lanes }

  local act = pub and pub.actionable and pub.actionable.frames or nil
  out.reach = (pub and pub.span) or 0
  if act and act > out.reach then out.reach = act end
  out.actionable = act

  for i, l in ipairs(bars) do
    local st = l.start or 0
    out.bars[i] = {
      label = l.label, kind = l.kind,
      -- FACT OR CLAIM, structural rather than decorative. Every lane the model
      -- publishes describes ticks from now forwards.
      side  = "future",
      from  = st,
      to    = l.frames and (st + l.frames) or st,
      frames = l.frames, start = st,
      pending = l.pending and true or false,
      known   = l.frames ~= nil,
      row     = 0,
    }
  end

  -- ONE ROW PER CONCURRENT SEGMENT, packed greedily in the model's lane order:
  -- a bar goes on the first row whose last bar has already ENDED by the time it
  -- starts. A sequence (startup -> active -> recovery) collapses onto one row
  -- and costs nothing; only genuine overlap spends a row.
  --
  -- IN TICKS, which is now the only unit there is -- it used to say "not in
  -- 0..1, because two segments a tick apart can round to the same pixel". That
  -- hazard is gone with the normalisation, and the rule it produced was right
  -- anyway.
  local row_end = {}
  for _, b in ipairs(out.bars) do
    local e = b.known and b.to or (b.from + 1)
    local placed = false
    for r = 1, #row_end do
      if row_end[r] <= b.from then
        b.row = r - 1; row_end[r] = e; placed = true; break
      end
    end
    if not placed then row_end[#row_end + 1] = e; b.row = #row_end - 1 end
  end
  out.rows_wanted = #row_end > 0 and #row_end or 1
  out.rows_dropped = out.rows_wanted > PhaseStrip.MAX_ROWS
                     and (out.rows_wanted - PhaseStrip.MAX_ROWS) or 0
  if out.rows_dropped > 0 then
    for _, b in ipairs(out.bars) do
      if b.row > PhaseStrip.MAX_ROWS - 1 then b.row = PhaseStrip.MAX_ROWS - 1 end
    end
  end
  out.rows = out.rows_wanted < PhaseStrip.MAX_ROWS and out.rows_wanted
             or PhaseStrip.MAX_ROWS

  -- ---- the past ----------------------------------------------------------
  for i, sg in ipairs(past) do
    out.past[i] = { label = sg.label, kind = sg.kind, reason = sg.reason,
                    side = "past", from = sg.from, to = sg.to,
                    disagreed = sg.disagreed or false, row = 0 }
  end

  -- ---- events ------------------------------------------------------------
  --
  -- AN EVENT IS A THING THAT HAPPENED AT A TICK, not a span: a hit landing, a
  -- block, a knockdown starting, a move initiating. It is placed by the SAME
  -- rule as a span -- `centre + (its tick - now) * PX_PER_TICK` -- so it
  -- scrolls into the past with everything else and there is no special case.
  --
  -- HOW THEY ARE TOLD APART VISUALLY, and it is structural so a spec can see it:
  -- a span is a filled bar across its own row; an event is a full-height
  -- TICK MARK, one tick wide, drawn across every row on top of the spans. A
  -- span answers "what am I committed to", an event answers "what just
  -- happened", and a tall thin mark cannot be read as a duration.
  for i, e in ipairs(evs) do
    out.events[i] = { kind = e.kind, label = e.label, at = e.at,
                      side = (e.at or 0) <= 0 and "past" or "future",
                      -- AFTER the filter, so a mark on a kind the user switched
                      -- off is not carried on an event that is no longer here.
                      -- The list computes its cursor over the same filtered
                      -- set, so the two agree by construction rather than by
                      -- both getting it right.
                      marked = (marked ~= nil and marked[e.at]) and true or false }
  end

  -- ---- what the machine can be put back on ------------------------------
  --
  -- SHOWN BEFORE THE CLICK, NOT AFTER, and that is a precondition of shipping
  -- the scrub rather than a decoration on it. The rewind ring is FRAME
  -- granular and this tape is TICK granular, so at `game_speed` 8 about one
  -- cell in four has no state behind it and at 14/15 about one in two. A
  -- scrubber that lands three ticks from where the user pointed, silently, is
  -- worse than one that refuses.
  --
  -- Carried per cell rather than as one flag: the answer differs cell by cell,
  -- and a single "scrubbing available" light would be true and useless.
  out.scrub = {}
  if scrub then
    for off, c in pairs(scrub) do out.scrub[off] = c.state end
  end

  for _, off in ipairs((pub and pub.skips) or {}) do
    if off < ((pub and pub.skip_span) or 0) then
      out.skips[#out.skips + 1] = { from = off, to = off + 1 }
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
  --
  -- NAMED FOR THE LEGEND KEY, not for the region it was invented for. It was
  -- `tail`, and the legend row built itself as `{ key = "committed", col =
  -- COL.tail }` -- which broke the "one palette, read twice" claim two comments
  -- below in the only way that matters: `key_for` asks `COL[label] ~= nil` to
  -- decide whether a label is already a legend key, so `committed` was not one
  -- and resolved to `fallback`. Same for `free` and `skipped`. The three keys
  -- the legend advertises as a group were the three the resolver could not
  -- name. See the note on `key_for`.
  committed = 0x5A4E6EFF,

  -- EVENTS -- things that HAPPENED at a tick, as against spans, which are
  -- things a player is committed to FOR a while. Bright and saturated, because
  -- an event is a single tick wide and has to survive being one cell.
  -- SCRUBBING. Not phases and not events -- a property of the CELL: whether the
  -- machine can be put back on it. Deliberately dim and at the bottom edge, so
  -- it reads as an annotation on the tape rather than as something that
  -- happened in the match.
  scrub_near = 0xC8A02EC0,   -- the frame is held, but this tick is inside it
  scrub_gone = 0x60303CC0,   -- aged out of the ring, or never happened

  -- THE BODY RIBBON -- what the player's own body was doing, per tick, from
  -- scripts/state/body-lane.lua. Like the scrub marks these are ANNOTATIONS on
  -- the tape rather than phases on it: they are drawn in the padding beneath a
  -- player's block, never as a bar inside one, so they are desaturated on
  -- purpose and must not compete with `active` or `hurt` for attention.
  --
  -- `guard` is the brighter of the two because it is the fact a player acts on
  -- ("why did that not hit me"); `crouch` is the detail. Both are deliberately
  -- outside the saturated red/green/blue families every phase already uses --
  -- bone and ochre are not colours this palette spends anywhere else, which is
  -- what lets a 3px ribbon be identified at a glance without a shape.
  guard   = 0xD8D0C0E6,
  crouch  = 0xB0862AC0,

  -- THE TWO AIRBORNE HUES, and they are COOL on purpose. `guard` and `crouch`
  -- are bone and ochre -- both warm -- so temperature alone separates "on the
  -- ground doing something" from "off the ground", before any hue is read.
  -- Still desaturated, still outside the saturated red/green/blue families the
  -- phases use, because these are annotations in the padding and must not
  -- compete with `active` or `hurt`.
  --
  -- `launched` is the warmer, redder of the pair. That is the one thing the
  -- ribbon says that the picture does not: you did not choose to be up there.
  -- It must NOT be mistaken for `hit` (0xFF2D2DFF) or `knockdown`
  -- (0xFFD02DFF), which are saturated event marks -- hence the muted mauve
  -- rather than anything nearer red.
  jumped   = 0x7C9CB8D2,
  launched = 0xB0789CD2,

  hit       = 0xFF2D2DFF,   -- a hit landed on this player
  blocked   = 0x2D9BFFFF,   -- ...and this one blocked it
  knockdown = 0xFFD02DFF,
  downed    = 0xB86BFFFF,
  attack    = 0x5CFF8AFF,   -- a move came out
  reversal  = 0xE855A8FF,
  event     = 0xE8E8E8FF,   -- an event kind this table has not met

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
  -- The player is actionable. Named `act` when it was only the FREE text line's
  -- ink; it is a legend key, so it carries the legend key's name -- see the
  -- `committed` note above.
  free    = 0x64E68CFF,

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

-- `skipped` is the legend's name for `skip`. Both are kept because `skip` is
-- what the drawing calls it (draw_one paints `COL.skip` across the block) while
-- `skipped` is what the tape's cells and the Input Viewer's checkbox call it --
-- and `key_for` resolves a legend key by asking this table, so the key has to
-- BE in it. One value, so the two names cannot come to disagree.
COL.skipped = COL.skip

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
  -- Felicia's second roll hop (wakeup-model.lua:837). It is still the roll --
  -- `KIND.roll_slide` -- and WHICH segment is running is the [OPEN] part, not
  -- whether she is rolling. Listed in full rather than as a `roll ` catch-all:
  -- a prefix that swallows every future roll label is exactly how the next
  -- unnamed one would reach the tape without failing a test.
  { "roll (multi-segment)", "slide" },
  { "recovery",      "recovery"  },
  -- Attacking with the animation block unreadable (phase-model.lua:457). The
  -- model knows the player is committed and cannot name the phase, which is
  -- what `committed` means -- as against `fallback`, which means "nobody has
  -- classified this label" and should stay a defect signal.
  { "attacking",     "committed" },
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

-- DRAW THE TAPE OVER THE GAME? Off, since the margin band renders it.
-- See the note at the draw site; `PhaseStrip.full_height` is the other lever
-- and is now moot while this is false.
PhaseStrip.draw_on_game = false

local PREDICTED_ALPHA = 0xC8

-- The COLOUR KEY a model label maps to -- "reaction" -> "hurt", "active 3/7" ->
-- "active". Same prefix table the colours come from, so a hue and its legend
-- entry cannot drift apart: there is one mapping, read two ways.
-- TOTAL OVER EVERYTHING THE TAPE CARRIES, which now means two vocabularies,
-- not one. Phase labels are PHRASES and resolve by prefix ("active 3/7" ->
-- "active"); EVENT kinds are already legend keys ("hit", "blocked") and resolve
-- to themselves. Without the second half an event could not be filtered at all:
-- `Margin.hide_filter` resolves whatever it is indexed with through this
-- function, so "hit" fell through the prefix table to `fallback` and the
-- checkbox for hits hid nothing.
--
-- ORDER MATTERS AND THE PREFIX PASS GOES FIRST. A phase label must never be
-- captured by an identically-named key, and the two sets are close enough to
-- collide by accident -- `blocked` (an event) against `blockstun` (a phase) is
-- one character apart at position six.
local function key_for(label)
  if type(label) ~= "string" then return "fallback" end
  for _, row in ipairs(LABEL_COL) do
    if label:sub(1, #row[1]) == row[1] then return row[2] end
  end
  -- Already a legend key? Then it is its own answer. Checked against the
  -- PALETTE rather than a second list, so a key cannot exist here without a
  -- colour or drift out of the legend.
  --
  -- THAT ONLY HOLDS WHILE THE PALETTE SPELLS THE KEY THE WAY THE LEGEND DOES,
  -- and for three keys it did not: `committed`, `free` and `skipped` were
  -- `COL.tail`, `COL.act` and `COL.skip`, so this test said no and all three
  -- resolved to `fallback` -- the Input Viewer's checkboxes for them hid
  -- nothing, exactly as the events one did before the second half was added.
  -- `phase_strip_spec` now sweeps every legend key through here.
  if COL[label] ~= nil then return label end
  return "fallback"
end

-- EXPORTED, because the margin band needs the same mapping and a second copy
-- of it is exactly the drift this file keeps warning about. It also retires
-- `Margin.key_resolver`, a palette-INVERSION bridge that existed only because
-- this function was private: that resolver went label -> colour -> key, which
-- guesses whenever two keys share a hue, and it had to carry an `ambiguous`
-- list for the cases where it could not. Going straight to the key needs no
-- such hedge.
PhaseStrip.key_for = key_for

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

-- HOW TALL THE MARK TICK IS, above the block. Three pixels, absolute, and NOT
-- proportional to H like the row height is -- for `TEXT_H`'s reason one section
-- up: this sits in the gap between the block and its label line, and that gap
-- is a text line, which does not scale with the surface. A proportional mark
-- would be a hairline on the 131px rig and would run into the label on a
-- 1136px one.
--
-- IT DOES NOT CHANGE THE STACK. `PhaseStrip.stack` reserves TEXT_H (~26px) for
-- the label above every block, so 3px plus the 2px standoff is spent inside
-- room that already exists -- adding a mark costs the layout nothing and moves
-- nothing else, which is what keeps this a treatment rather than a feature with
-- a footprint.
local MARK_H = 3

-- ---------------------------------------------------------------------
-- THE VERTICAL RESERVE -- the fixed axis, one dimension over
-- ---------------------------------------------------------------------
--
-- A LANE IS A BAR, NOT A WALL. Nothing here scales up to fill the surface.
-- What is constant is the CONTAINER: it reserves room for the most lanes it
-- could ever need, so a second or third lane appearing changes nothing about
-- where anything else sits.
--
-- THIS IS EXACTLY THE ARGUMENT THE FIXED AXIS MAKES, ROTATED 90 DEGREES.
-- The axis is a constant so segments do not slide HORIZONTALLY when the span
-- shrinks; the reserve is a constant so lanes do not shift VERTICALLY when the
-- lane count changes. A viewer whose geometry moves for reasons unrelated to
-- the data is unreadable in both directions -- "the phase strip jumps around a
-- lot" was the horizontal complaint and this is its vertical twin.
--
-- WHAT THIS REPLACED, and it was my mistake rather than a design that aged:
-- "full height" was read as EXPAND TO FILL and implemented as one -- two blocks
-- that grew to consume the surface and covered the fighters. It was asked for
-- as RESERVE. The expansion is deleted rather than left behind a flag, because
-- a flag that restores a wrong idea is an invitation to restore it.

-- HOW MANY LANES THE CONTAINER HOLDS.
--
-- MEASURED, not guessed -- the model was asked. Replaying `PhaseModel.lanes`
-- over the committed per-tick recordings and packing each tick through
-- `layout` gives a maximum of THREE concurrent rows, and both shapes that reach
-- it are genuinely three things happening at once:
--
--   downed     down | roll slide | roll recovery      (wakeup_detail-morrigan,
--                                                      panel_knockdown-bulleta)
--   reacting   reaction | pushback | blockstun        (all three start at 0 --
--                                                      phase-model.lua's own
--                                                      note on why they cannot
--                                                      share a row)
--   attacking  1 row: startup/active/recovery is a CHAIN, and a chain packs
--              onto one row by construction.
--
-- The theoretical ceiling is higher -- `vsav.publishedlanes(player, 8)` caps the
-- publication at 8, and a 5-window multi-hit could in principle need more rows
-- if every window reported start 0. It does not, because anim-block gives real
-- offsets. So this reserves the measured maximum and CLAMPS beyond it, counting
-- the overflow into `rows_dropped` rather than drawing outside the container or
-- growing it. Same discipline as `clipped` and `windows_dropped`: a bounded view
-- that does not say it is bounded reads as complete coverage.
PhaseStrip.MAX_ROWS = 3

-- ONE LANE'S BAR. Modest, and the same height whatever else is on screen.
--
-- PROPORTIONAL TO THE SURFACE, which is a fix worth keeping: the flat `BAR_H =
-- 9` was chosen against a 222px-tall surface and was a hairline on a 662px one
-- ("P1 35 and its colour bar are a few pixels tall"). A cap that does not move
-- with the surface is wrong on every surface but one.
--
-- IT NO LONGER DIVIDES BY THE ROW COUNT, and that is the whole change. Dividing
-- is what made a bar thinner the moment a second lane appeared -- the data
-- changing the size of its own container, which is the shift being complained
-- about. Bounded both ways: below 6 a phase has a colour but no shape, above 16
-- two players plus three text lines stop fitting over the game.
function PhaseStrip.row_height(H)
  local rh = math.floor((H or 0) * 0.028)
  if rh < 6 then rh = 6 end
  if rh > 16 then rh = 16 end
  return rh
end

-- THE RESERVE: constant per surface, and INDEPENDENT OF HOW MANY LANES ARE
-- ACTUALLY SHOWN. That independence is the property being asked for, and
-- phase_strip_spec asserts it directly rather than asserting this arithmetic.
function PhaseStrip.block_height(H)
  return PhaseStrip.MAX_ROWS * (PhaseStrip.row_height(H) + ROW_GAP)
end

-- `TICK_PX`, `tick_px` AND `axis_px` ARE GONE, and the deletion is the design.
--
-- They existed to fit a chosen number of ticks into the available width by
-- resizing the tick. A tape does the opposite: the tick is a fixed whole number
-- of pixels (PhaseStrip.PX_PER_TICK) and the WIDTH decides how many are
-- visible. `PhaseStrip.visible_ticks(w)` is the replacement and it answers the
-- only question those three were really being asked -- how much of the tape can
-- be seen. The reasoning they carried is preserved at PX_PER_TICK, because the
-- whole-pixel argument got STRONGER on a tape: a fractional cell rounds
-- differently at different offsets, so the cells shimmer as they slide.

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
  clip_w = clip_w or w
  local width = w < clip_w and w or clip_w
  local blockh = PhaseStrip.MAX_ROWS * (h + ROW_GAP)
  local px = PhaseStrip.PX_PER_TICK
  -- THE CENTRE IS NOW, and it is a whole pixel. A half-pixel centre would make
  -- the two halves round differently and the tape would shimmer as it scrolls --
  -- far more visible in motion than any static misalignment.
  local centre = x + math.floor(width / 2)
  local edge = x + width

  -- One rule, used by every span, every event and the playhead alike.
  local function px_at(off) return centre + off * px end
  local function cbox(x1, y1, x2, y2, fill)
    if x2 <= x or x1 >= edge then return end
    if x1 < x then x1 = x end
    if x2 > edge then x2 = edge end
    if x2 < x1 + 1 then x2 = x1 + 1 end
    box(x1, y1, x2, y2, fill)
  end

  -- THE TAPE IS OPAQUE AND OTHERWISE BLANK. One backdrop, drawn once, and
  -- nothing else painted where nothing happened.
  --
  -- THIS REPLACED THREE DRAWN "EMPTY" REGIONS -- `unclaimed`, `nohistory` and
  -- `unrecorded` -- and their removal is the point rather than a tidy-up. They
  -- existed because on a NORMALISED axis an undrawn remainder really did read
  -- as "free from here", a claim nobody had made. On a tape it does not: blank
  -- means "no event here", which is itself a fact. The distinction those three
  -- carried was an artefact of the coordinate system, and it left with it.
  box(x, y, edge, y + blockh, COL.track)

  -- ---- the past: what the machine did ----
  for _, b in ipairs(g.past or {}) do
    local bx0, bx1 = px_at(b.from), px_at(b.to)
    cbox(bx0, y, bx1, y + blockh, solid_for(b.label))
    if b.disagreed then cbox(bx0, y, bx1, y + 2, COL.disagreed) end
  end

  -- WHERE THE MACHINE CANNOT GO, marked per cell along the bottom edge.
  --
  -- THE EXCEPTIONS ARE MARKED, NOT THE RULE. At speed 0 every cell is landable,
  -- so marking those would paint a solid band that says nothing; marking the
  -- ones that are not is silent when everything works and loud exactly when it
  -- matters. Two pixels at the BOTTOM because `disagreed` already owns the top,
  -- and they are different facts about the same cell that must stay separable.
  local sc = g.scrub or {}
  for off, state in pairs(sc) do
    if state ~= "landable" then
      local cx = px_at(off)
      cbox(cx, y + blockh - 2, cx + px, y + blockh,
           state == "near" and COL.scrub_near or COL.scrub_gone)
    end
  end

  -- ---- the future: what the model claims ----
  for _, b in ipairs(g.bars) do
    local ry = y + (b.row or 0) * (h + ROW_GAP)
    if not b.known then
      cbox(px_at(b.from), ry, px_at(b.from) + 2, ry + h, COL.pending)
    else
      local solid, predicted = colours_for(b.label)
      cbox(px_at(b.from), ry, px_at(b.to), ry + h,
           b.from > 0 and predicted or solid)
    end
  end

  -- Ticks the game will compute but never draw, across every row.
  for _, sk in ipairs(g.skips or {}) do
    cbox(px_at(sk.from), y, px_at(sk.to), y + blockh, COL.skip)
  end

  -- ---- events: what just happened ----
  -- Full height and one tick wide, over the spans. A tall thin mark cannot be
  -- read as a duration, which is exactly the confusion to avoid.
  for _, e in ipairs(g.events or {}) do
    local ex = px_at(e.at or 0)
    local ew = (px < 3 and 2 or px)
    local col = COL[e.kind] or COL.event
    cbox(ex, y - 1, ex + ew, y + blockh + 1, col)
    -- MARKED: the transition the marks list has its cursor on.
    --
    -- A TREATMENT, NOT A COLOUR. The tick sits ABOVE the cell, clear of the
    -- block, and it is painted in THE EVENT'S OWN HUE -- so it adds no ink the
    -- legend does not already name, and it cannot be mistaken for a sixth kind
    -- of event. See PhaseStrip.marked for why a new legend chip was not an
    -- option: at the 104px grant the band already drops 13 keys, and a mark
    -- whose key is in the `+N` overflow is an undecodable colour.
    --
    -- ABOVE rather than below or wider. Below is the scrub ribbon's two pixels
    -- and the top two are `disagreed`'s, both on the block itself; widening the
    -- cell would make a one-tick event look like a two-tick one, which is the
    -- one thing the full-height-thin-mark rule exists to prevent.
    if e.marked then
      cbox(ex, y - MARK_H - 2, ex + ew, y - 2, col)
    end
  end

  -- NOW, last and over everything: the line that says which half of this
  -- picture is fact. A separator something else can paint over is not one.
  if centre >= x and centre <= edge then
    pcall(gui.hiresline, centre, y - 2, centre, y + blockh + 2, "white", 2)
  end

  -- The actionable moment, when it is on the visible tape. DROPPED rather than
  -- clamped when it is not: clamping parks "you are free HERE" on the edge at a
  -- tick that is not the actionable one.
  if g.actionable then
    local ax = px_at(g.actionable)
    if ax <= edge and ax >= x then
      pcall(gui.hiresline, ax, y - 2, ax, y + blockh + 2, "green", 2)
    end
  end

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
function PhaseStrip.stack(H, rows)
  H = H or 0
  local baseline = H - math.floor(H * 0.14)
  local out = { H = H, baseline = baseline, text_h = TEXT_H, blocks = {} }

  for p = 0, 1 do
    local n = (rows and rows[p]) or 1
    if n < 1 then n = 1 end
    -- `rows` decides only whether this player is LIVE. It must not reach the
    -- height, or the stack moves when a lane appears -- which is the bug.
    out.blocks[p] = { rows = n,
                      row_h = PhaseStrip.row_height(H),
                      h     = PhaseStrip.block_height(H),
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
  -- READ BY THEIR OWN NAMES, like every row above. They used to be read as
  -- `COL.tail` / `COL.act` / `COL.skip`, which is what stopped `key_for`
  -- recognising them as legend keys at all.
  rows[#rows + 1] = { key = "committed", col = COL.committed }
  rows[#rows + 1] = { key = "free",      col = COL.free      }
  rows[#rows + 1] = { key = "skipped",   col = COL.skipped   }
  -- The two axis-level entries, last: they describe the STRIP rather than the
  -- player, and an unexplained coloured region is only marginally better than
  -- an unexplained blank one -- which is the argument `tail` already won.
  -- EVENTS get key entries too: they are the other half of what the tape
  -- carries, and an unexplained bright mark is worse than an unexplained bar.
  rows[#rows + 1] = { key = "hit",       col = COL.hit       }
  rows[#rows + 1] = { key = "blocked",   col = COL.blocked   }
  rows[#rows + 1] = { key = "knockdown", col = COL.knockdown }
  rows[#rows + 1] = { key = "attack",    col = COL.attack    }
  -- THE BODY RIBBON'S FOUR KEYS, AND THE FOURTH COSTS A CHIP LINE. Said
  -- plainly because the previous version of this comment was the argument for
  -- stopping at two, and it was RIGHT about the arithmetic and is now
  -- overruled on the value, not refuted on the numbers.
  --
  -- `[MEASURED 2026-08-09, offline, re-derived]` at the rig's 1041px band:
  --
  --     shipped (guard+crouch)          27 chips, ask 129px, 2 chip lines
  --     +jumped +launched               29 chips, ask 154px, 3 chip lines
  --
  -- and ANY added chip costs the same 25px -- one `air`, one two-tone
  -- `air jump/launch`, or two -- swept over `jumped/launched`, `jump/launch`,
  -- `air/hurled` and `in air/launched`, all four identical. So there is no
  -- cheaper naming to find, and the choice was two honest chips rather than
  -- one chip standing for two colours, which is the same undecodable-swatch
  -- defect wearing a different hat. Re-derive with
  -- `MarginLayout.band_overflow(1041, h, chips, true)`.
  --
  -- WHETHER THEY ARE VISIBLE IS A SETTING, NOT A PROPERTY, and that is what
  -- makes this affordable. Re-measured `[MEASURED 2026-08-09]` at three granted
  -- heights, band_w 1041, via MarginLayout.band_overflow:
  --
  --     granted 104px  shipped ALREADY drops 13 chips, including guard and
  --                    crouch themselves; with these two it drops 15
  --     granted 129px  shipped drops 0; with these two it drops 1
  --     granted 154px  drops 0, all 29 chips shown, on 3 chip lines
  --
  -- THE DECISION IS THE THIRD CHIP LINE, taken deliberately and recorded here
  -- because the alternative was to ship a mark whose key is in the `+N`
  -- overflow, which is an undecodable colour and the defect the legend exists
  -- to prevent. The band's own ask is computed from the chips
  -- (`chips_height_for`), so adding these two moves `want.bottom` 129 -> 154 by
  -- itself and nothing else has to be told. What that costs is 25px of game
  -- height when the shell grants it; what it buys is that every colour the
  -- ribbon can paint is named somewhere on the band.
  --
  -- THE 104px ROW IS NOT THE USER'S CASE ANY MORE, and the previous version of
  -- this comment said it was. It read "granted 104px (margin_shrink_game =
  -- Never, the user's current value)" and cited a 3 in
  -- scripts/training_settings.json; that file now carries
  -- `"margin_shrink_game":2` -- SHRINK_ALLOW, not SHRINK_NEVER -- so the band
  -- is no longer capped at whatever letterbox the locked game left. The 104px
  -- row is kept because it is still what a Never user sees, but it is a
  -- SETTING's consequence and not this legend's defect: at 104px the shipped
  -- legend was already dropping 13 chips before either of these existed.
  -- Re-derive rather than trusting any of these numbers:
  -- `MarginLayout.band_overflow(1041, h, Margin.legend_chips(rows), true)`.
  --
  -- LAST BUT ONE, ahead only of Margin.SCRUB_KEY_CHIPS. DrawBand's overflow
  -- drops from the END, so the order here IS the sacrifice order, and the
  -- ribbons are the things on this band that are neither a phase nor an
  -- event -- they go with the scrub key, not among the lanes. Within the four,
  -- the two AIRBORNE keys go last: a bar under a player who is visibly in the
  -- air is the most guessable of the four, so it is the one to sacrifice
  -- first.
  rows[#rows + 1] = { key = "guard",     col = COL.guard     }
  rows[#rows + 1] = { key = "crouch",    col = COL.crouch    }
  -- THE SHELL CAN PAINT THESE NOW. They were held back because fbneo-rr's wire
  -- enum stopped at MARGIN_BODY_GUARD = 2 and the ingest clamped codes 3 and 4
  -- to "nothing to say" -- a chip for a mark that never appears is a key
  -- pointing at a colour that does not exist, which is the undecodable-colour
  -- defect inverted. That is fixed: MARGIN_BODY_JUMPED / MARGIN_BODY_LAUNCHED
  -- are on the wire and `body_col[]` is sized off MARGIN_BODY_COUNT.
  --
  -- LAUNCHED BEFORE JUMPED, which is NOT the wire order (3 then 4) and is not
  -- meant to be: this list is a SACRIFICE ORDER, because DrawBand's overflow
  -- drops from the END. So the key that survives longest goes first, and of the
  -- two that is `launched` -- a bar under a player who is off the ground is
  -- guessable as a jump, and "you did not choose to be up there" is the one
  -- thing on this ribbon a viewer cannot get from the picture. Putting
  -- `launched` last would have sacrificed exactly the chip worth keeping.
  rows[#rows + 1] = { key = "launched",  col = COL.launched  }
  rows[#rows + 1] = { key = "jumped",    col = COL.jumped    }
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
  -- WHICH LANES THE USER SWITCHED OFF, read back from the shell's own
  -- checkboxes ("Phase tape lanes", in the Input Viewer). It drives the filter
  -- that already exists rather than adding a second one: `Margin.hide_filter`
  -- returns a table whose `__index` resolves a LABEL through `key_for`, so it
  -- drops straight into `filters.hide` and `shown_label` does the work
  -- unchanged -- on the claim, on the past and on the events alike.
  --
  -- Rebuilt each draw because the checkbox can move between them, and it is a
  -- metatable with no storage, so this costs one table.
  local hidden_set = Margin.hidden_kinds()
  PhaseStrip.filters.hide = Margin.hide_filter(hidden_set, PhaseStrip.key_for)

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
                                   PhaseFeed.recent(player),
                                   PhaseFeed.recent_events(player),
                                   ScrubLive.classify(player, 120),
                                   -- BOTH SEATS GET THE SAME SET, and that is
                                   -- correct rather than lazy: a mark is a
                                   -- TICK, merged across the two seats
                                   -- (scripts/state/tape-marks.lua), so it
                                   -- belongs on both lanes at the same offset
                                   -- exactly as the scrub verdicts do.
                                   PhaseStrip.marked)
    nrows[player] = gs[player] and gs[player].rows or nil
  end

  -- CLEAR OF THE GAME'S OWN HUD, and every y in one place. A 4px gap put the
  -- second strip straight through the life and meter bars along the bottom --
  -- legible in the numbers, unreadable on screen. See PhaseStrip.stack.
  local st = PhaseStrip.stack(H, nrows)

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
      -- `pub` may be nil here now: a layout exists whenever there is a PAST,
      -- and a scrub expires the projection without touching the history. See
      -- PhaseStrip.layout's header.
      if pub and (pub.dropped or 0) > 0 then
        txt = txt .. ("+%d"):format(pub.dropped)
      end
      -- The claim runs past the right edge. One character, because the coloured
      -- edge bar is the primary signal and this only has to stop the NUMBER
      -- beside it reading as complete.
      if (g.clipped or 0) > 0 then txt = txt .. ">" end
      -- Rather than run off the edge, say less. A truncated label is a wrong
      -- label, and a number half off the screen is worse than no number.
      if not fits(txt, w) then txt = (player == 0 and "P1" or "P2") end
      if not fits(txt, w) then txt = nil end

      -- ONE WIDTH NOW. The tape is not scaled to anything: the tick is a fixed
      -- whole number of pixels and `w` decides how much of it is visible, so
      -- there is no "wanted" width distinct from the drawable one.
      local vis, half = PhaseStrip.visible_ticks(w)
      -- THE TAPE ITSELF NO LONGER GOES OVER THE GAME, and that is the whole
      -- point of the band existing. Two full-height blocks covered the fighters
      -- and the user's word for it was "unusable"; the band costs the play area
      -- ZERO pixels, because the game is width-limited in the training window
      -- and the band spends letterbox slack.
      --
      -- KEPT AS A FLAG RATHER THAN DELETED, because the overlay is still the
      -- only renderer on a build with no margin seam, and because the two
      -- photograph playgrounds exist to look at it. What is NOT kept is it
      -- being on by default while the band draws the same thing -- two copies
      -- of one tape is worse than either alone.
      --
      -- The one-line readouts stay on the game regardless: the advantage line,
      -- FREE and the coach's verdict are text, they cost almost no area, and
      -- they are what you glance at mid-round without looking away.
      if PhaseStrip.draw_on_game then
        PhaseStrip.draw_one(g, margin, y, w, rh, txt, w,
                            st.blocks[player].label_y)
      end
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
                           -- THE TAPE, as it was actually drawn. `ticks_visible`
                           -- is a consequence of the width rather than a choice,
                           -- and `half` is how far the tape reaches each side of
                           -- now -- which is what a probe needs to know whether
                           -- an event it drove was even on screen.
                           px_per_tick = PhaseStrip.PX_PER_TICK,
                           ticks_visible = vis, ticks_each_side = half,
                           reach = g.reach,
                           -- Off the visible tape to the right. Not a model
                           -- error and not a window-size error either: simply
                           -- more claim than there is room for.
                           beyond = math.max(0, (g.reach or 0) - half),
                           events = #(g.events or {}),
                           past_segments = #(g.past or {}),
                           rows_dropped = g.rows_dropped or 0 }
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
    -- AND THE TAPE ITSELF. The band is where this actually gets used: over the
    -- game it covered the fighters and the user's word for that was
    -- "unusable". The cells carry SIGNED TICK OFFSETS from the playhead --
    -- no total, no width, no division on either side of the seam -- so the
    -- anti-jitter property survives the trip rather than being re-derived in
    -- C++ where it could drift.
    --
    -- `hidden` is what the filter above removed BEFORE this saw it, counted
    -- from the publication rather than from the drawing: after the fact the
    -- cells are gone and the count is always zero.
    Margin.set_tape(Margin.tape_from_layouts{
      layouts    = gs,
      entries    = PhaseStrip.legend_entries(),
      key_of     = PhaseStrip.key_for,
      hidden_set = hidden_set,
      labels     = { [0] = "P1", [1] = "P2" },
      -- FROM THE LAYOUTS, which is where the filtering now happens. Counting
      -- it here from the publication would count only LANES and report 0 on a
      -- tick where the filter removed only past segments or events -- a silent
      -- omission, which is the one thing this number exists to prevent.
      hidden     = ((gs[0] and gs[0].hidden) or 0)
                   + ((gs[1] and gs[1].hidden) or 0),
      -- ONE LANE'S, DELIBERATELY, and either will do: reachability is a fact
      -- about the machine at a tick, not about a player, so gs[0] and gs[1]
      -- carry the same answers over the same offsets. Passing both and merging
      -- would invent a case where they can differ. Falls back to P2's only
      -- because P1's layout can be absent, not because they disagree.
      scrub      = (gs[0] and gs[0].scrub) or (gs[1] and gs[1].scrub),
      -- BOTH PLAYERS', unlike `scrub` directly above, and the contrast is the
      -- point: reachability is a fact about the MACHINE at a tick, so one row
      -- serves both seats; a body state is a fact about a PLAYER, so P1's and
      -- P2's genuinely differ and taking either one for both would draw one
      -- player's guard under the other's block.
      --
      -- Straight off the same history ring the past segments come from, so a
      -- ribbon tick and the cell above it are the same recorded tick rather
      -- than two samples that agree most of the time.
      body       = { [0] = BodyLane.row_from(PhaseFeed.recent(0), 200),
                     [1] = BodyLane.row_from(PhaseFeed.recent(1), 200) },
    })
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
