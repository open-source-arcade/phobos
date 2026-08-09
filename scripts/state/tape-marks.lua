--[[
  THE INTERESTING POINTS IN THE HISTORY -- a list of the transitions on the
  phase tape, what the filter left of it, and which of them the machine can
  actually be put back on.

      lua scripts/tests/run.lua        # register as "tape_marks_spec"

  PASS: the whole suite green including the `tape-marks:` cases. Four are named
  "THE CHECK CAN FAIL" and assert a plausible wrong rule is caught -- see the
  spec's header for what each one breaks.

  The user's ask, verbatim: *"is there a way we can make our timeline make a
  list of 'interesting points' in the history to jump to. but from the
  perspective of us, we really just want a list of state transitions to toggle
  and highlight."*

  ---------------------------------------------------------------------------
  WHAT COUNTS AS A TRANSITION -- the five EVENTS, not every label edge.
  ---------------------------------------------------------------------------

  `scripts/state/phase-feed.lua`'s `detect_events` already decides this, on the
  tick clock, with a measured justification per kind (IS_ATTACKING's run IS the
  commitment; +0x005 entering 0x02 is the reaction machine; the block sentinel
  0xFF at +0x054 is the only firm hit/block discriminator; substates 4 and 10
  are the two knockdown machines by their own dispatch value). This module
  reads that ring and builds nothing of its own, for the reason the repo keeps
  paying for elsewhere: a second edge detector drifts from the first and only
  one of them is the measured one.

  THE ALTERNATIVE WAS CONSIDERED AND IS WORSE, and it is worth writing down
  because "every state change" is the obvious reading of the request:

    * A LABEL EDGE IS NOT AN EVENT. One normal produces startup -> active ->
      recovery -> neutral: four label edges for one thing that happened. Three
      of them are the INTERIOR of a move, and a list whose rows are mostly
      interior is a list nobody scans.
    * THE TAPE ALREADY DRAWS THE LABEL RUNS. `PhaseStrip.past_segments` is
      run-length encoded precisely so a 100-cell past reads as "24 ticks of roll
      slide" rather than as 100 boxes. A list restating those runs would be a
      second rendering of the thing already on screen; the events are the thing
      the tape draws as a distinct mark, and a row here points at a mark there.
    * THE FILTER VOCABULARY ALREADY MATCHES. `PhaseStrip.layout` filters events
      on `kind`, and an event's kind IS a legend key -- so "toggle which kinds
      you care about" is a switch that already exists (below), rather than a new
      vocabulary that would have to be kept in agreement with the tape's.

  `[OPEN]` The five are what `detect_events` currently pushes. A throw, a
  parry-equivalent, a super flash and a round boundary are all edges somebody
  will eventually want in this list, and each one belongs in `detect_events`
  with its own measured justification -- NOT here. The spec asserts this module
  ranks exactly `PhaseFeed.EVENT_KINDS`, so adding one there and forgetting
  here fails a check rather than silently sorting the new kind last.

  ---------------------------------------------------------------------------
  A MARK IS A TICK, NOT AN EVENT. Merged across both seats.
  ---------------------------------------------------------------------------

  PER-PLAYER WAS THE OTHER OPTION and it loses the thing you are looking for.
  An exchange is a PAIR -- P1 attacks, P2 blocks -- and two lists side by side
  make you read two columns to see one interaction. So the marks are merged.

  THE ORDERING RULE THAT MERGING NEEDS, and it is the question the merge exists
  to answer: what happens when both seats transition on the same tick?

  They are SIMULTANEOUS. `detect_events` runs both seats inside one `pass()` on
  one logic tick, so there is no observable order between them -- and a list
  that put one above the other would be asserting one. So a tick that carries
  several events is ONE ROW carrying all of them, and this dissolves the
  ordering question rather than answering it: there is nothing to order, because
  a jump target is a TICK and two events on one tick are one place to go.

  Within a row the kinds are listed in `KIND_ORDER` -- initiation, then contact,
  then consequence. THAT IS A READING ORDER AND NOT A CAUSAL CLAIM, and the
  distinction matters: `attack` before `hit` on the same tick does NOT mean that
  attack caused that hit, and on a trade it is demonstrably not the case.

  ORDER BETWEEN ROWS is `at`, the tick offset, oldest first. Both seats' offsets
  are comparable because `recent_events` computes `at = e.seq - h.seq` against
  each player's own history ring, and both rings are advanced by the same
  `pass()` -- so one tick of game time is one step of `at` on either side, and
  a per-seat `forget` resets `count` and `cursor` but never `seq`.

  ---------------------------------------------------------------------------
  *** REACHABILITY IS THE WHOLE POINT, AND THE LIMIT IS NOT THE REWIND RING. ***
  ---------------------------------------------------------------------------

  `[MEASURED 2026-08-09, offline]` -- and it inverts the assumption this module
  was commissioned under, which was "the tape is about five minutes and the ring
  is about fifteen seconds, so most entries are visible but unreachable".

  Both halves are about a different store from the one the tape draws:

    * "~5 minutes" is THE RECORDING (`docs/margins.md:1151`,
      `docs/unified-state-store.md:360` -- ~50 B/tick). The phase tape does not
      read it.
    * "~15 seconds" is the rewind ring, ~900 per-frame states
      (`scripts/state/scrub.lua`'s header, `run.cpp:266`).

  What the tape's past actually is: `PhaseFeed.recent(player)`, bounded by
  `PhaseFeed.HISTORY_TICKS = 100`. **One hundred ticks is about 1.6 seconds at
  game_speed 0** -- roughly a TENTH of the rewind ring, not twenty times it. So
  the ring is not the binding constraint on this feature and never was.

  THE BINDING CONSTRAINT IS THAT THE TWO RINGS ARE COUNTED IN DIFFERENT UNITS.
  `HISTORY_TICKS = 100` is 100 TICKS; `EVENT_TICKS = 100` is 100 EVENTS. Events
  are far rarer than ticks, so the event ring reaches much further back in time
  than the history ring does -- and the history ring is the only thing carrying
  a `cframe` stamp. An event older than 100 ticks is therefore REAL and
  UNSTAMPED: we know it happened and we cannot say which frame it was on.

  That is `unknown`, and it is why this module classifies rather than guessing:

    landable   the ring holds the frame and this is its first tick. Go.
    near       the ring holds the frame, this is a later tick of it, so a seek
               lands `behind` ticks early -- known, and said out loud.
    gone       we know the frame and the ring no longer holds it.
    unknown    no frame stamp: the mark is older than the tape's history ring
               (or the tick was never stamped). NOT `gone` -- the ring may well
               still hold that moment, we simply cannot name it.

  THE VOCABULARY IS `Scrub.STATE`'s, unchanged, and the verdicts come from
  `Scrub.classify` rather than from a second rule here. The one thing this adds
  is the off-tape case, which `Scrub.classify` reports as `gone` because
  `cell_for` returns nil for "before the tape" and for "after now" alike. Those
  are different facts and only one of them is a refusal we can justify, so the
  off-tape test happens HERE, before the call, and `Scrub` is left alone.

  ---------------------------------------------------------------------------
  WHERE THE TOGGLE STATE LIVES: NOWHERE NEW.
  ---------------------------------------------------------------------------

  The shell's Input Viewer already has a checkbox per legend key, read back by
  `Margin.hidden_kinds()` and turned into `PhaseStrip.filters.hide` by
  `Margin.hide_filter`. An event's kind IS a legend key, so those checkboxes
  ALREADY filter the marks on the tape -- `PhaseStrip.layout` applies
  `shown_label(e.kind, f)` to events today.

  So this module takes a `shown` PREDICATE and the caller passes
  `PhaseStrip.shown_label`, bound to the same filter table the tape is drawn
  from. One switch, two surfaces. It is not a setting, it needs no default, it
  cannot be miswired against `training_settings.json`, and it cannot disagree
  with the tape -- which it would within a week if it had its own checkbox.
  (`docs/settings-inventory.md` §3.1: `0` is truthy in Lua and that reset 26
  checkboxes to ON. The cheapest way not to add that bug is not to add the row.)

  WHAT IS HIDDEN IS COUNTED, never silently dropped -- the same rule the tape's
  own `hidden` obeys. A list that quietly shows four of thirty-one rows is
  indistinguishable from a quiet match.

  ---------------------------------------------------------------------------
  PURE. Every rule above is decided from plain tables.
  ---------------------------------------------------------------------------

  `scripts/state/tape-marks-live.lua` is the adapter that reads the feed, the
  ring and the machine. Nothing here calls `memory`, `rewind`, `emu` or `vsav`,
  so the whole of it is swept offline by the spec -- which is the `scrub.lua` /
  `scrub-live.lua` split, for the reason that file gives: a rule that can only
  be checked by running the emulator is a rule that will not be checked.
]]

local Scrub = require 'scripts.state.scrub'

local TapeMarks = {}

-- ---------------------------------------------------------------------
-- Vocabulary
-- ---------------------------------------------------------------------

-- READING ORDER WITHIN ONE TICK. Initiation, contact, consequence. See the
-- header: this is how a row is written out, NOT a claim that the earlier kind
-- caused the later one.
--
-- The spec asserts this covers exactly `PhaseFeed.EVENT_KINDS`, so a sixth kind
-- added to the detector fails a check here instead of sorting last by accident.
TapeMarks.KIND_ORDER = { "attack", "blocked", "hit", "knockdown", "downed" }

TapeMarks.RANK = {}
for i, k in ipairs(TapeMarks.KIND_ORDER) do TapeMarks.RANK[k] = i end

-- A kind the detector pushes and this table has not met sorts LAST, in a stable
-- position, rather than raising or comparing nil. It is still a real event and
-- must still be listed -- an unranked kind is this module's bug, not a reason
-- to drop the user's history.
TapeMarks.RANK_UNKNOWN = #TapeMarks.KIND_ORDER + 1

local function rank(kind) return TapeMarks.RANK[kind] or TapeMarks.RANK_UNKNOWN end

TapeMarks.rank = rank

-- ---------------------------------------------------------------------
-- Merging both seats into marks
-- ---------------------------------------------------------------------

--[[
  merge(per_player) -> marks, oldest first

  `per_player` is `{ [0] = PhaseFeed.recent_events(0), [1] = ... }`. Either may
  be absent, which is a real state (a player with no history yet).

  Each mark is { at = tick offset <= 0, events = { { kind, player }, ... } }.

  STABLE AND TOTAL. Rows sort by `at`; events inside a row sort by `rank` then
  by player. Every comparison is on a number, so two marks can never compare
  equal-but-different and leave the order down to the sort implementation --
  which is the shape of bug that makes a list reorder itself between draws while
  nothing has changed.
]]
function TapeMarks.merge(per_player)
  per_player = per_player or {}
  local by_tick, order = {}, {}

  for player = 0, 1 do
    for _, e in ipairs(per_player[player] or {}) do
      local at = tonumber(e.at)
      -- A FUTURE OFFSET IS NOT A TRANSITION THAT HAPPENED. `recent_events`
      -- documents its offsets as <= 0; anything else is a caller's bug or a
      -- ring read mid-write, and listing it would put a row on the tape's
      -- claim half where nothing can be seeked to anyway.
      if at and at <= 0 and e.kind then
        local m = by_tick[at]
        if not m then
          m = { at = at, events = {} }
          by_tick[at] = m
          order[#order + 1] = m
        end
        m.events[#m.events + 1] = { kind = e.kind, player = player,
                                    label = e.label }
      end
    end
  end

  for _, m in ipairs(order) do
    table.sort(m.events, function(a, b)
      local ra, rb = rank(a.kind), rank(b.kind)
      if ra ~= rb then return ra < rb end
      if a.player ~= b.player then return a.player < b.player end
      -- Two identical (kind, player) pairs on one tick cannot be told apart and
      -- must not swap: returning false for every remaining case is what makes
      -- this a strict weak ordering rather than a crash waiting for a duplicate.
      return false
    end)
  end

  table.sort(order, function(a, b) return a.at < b.at end)
  return order
end

-- ---------------------------------------------------------------------
-- The toggle
-- ---------------------------------------------------------------------

--[[
  filter(marks, shown) -> kept, hidden_events, hidden_marks

  `shown` is a predicate on a KIND -- pass `function(k) return
  PhaseStrip.shown_label(k, PhaseStrip.filters) end` and the list obeys the same
  Input Viewer checkboxes the tape does. Absent, everything is shown.

  A mark survives while it has at least one event left. A mark whose every kind
  was switched off is GONE FROM THE LIST, not shown empty: an empty row would
  claim a transition happened here and decline to say what.

  BOTH LOSSES ARE COUNTED, and separately, because they answer different
  questions -- "how much of this exchange am I not seeing" (events) and "how
  many places to jump did I hide" (marks).
]]
function TapeMarks.filter(marks, shown)
  local kept, hidden_events, hidden_marks = {}, 0, 0
  for _, m in ipairs(marks or {}) do
    local evs = {}
    for _, e in ipairs(m.events or {}) do
      if type(shown) ~= "function" or shown(e.kind) then
        evs[#evs + 1] = e
      else
        hidden_events = hidden_events + 1
      end
    end
    if #evs > 0 then
      kept[#kept + 1] = { at = m.at, events = evs }
    else
      hidden_marks = hidden_marks + 1
    end
  end
  return kept, hidden_events, hidden_marks
end

-- ---------------------------------------------------------------------
-- Can the machine go there
-- ---------------------------------------------------------------------

--[[
  reach(cells, off, ring) -> { state, frame, behind }

  `Scrub.classify` with the one case it cannot express separated out first.

  `Scrub.cell_for` returns nil both for "ahead of now" and for "older than the
  recorded tape", and `Scrub.classify` calls both of those `gone`. For the
  future that is right -- it has not happened. For the past it is a REFUSAL WE
  CANNOT JUSTIFY: the mark is real, the rewind ring is about ten times deeper
  than the tape's history ring (see the header), and the only thing we are
  actually missing is the frame stamp. `unknown` is `Scrub.STATE`'s own word for
  exactly that -- "the cell carries no frame stamp at all" -- so this reports it
  and invents no fifth verdict.

  The split is here rather than in `scripts/state/scrub.lua` because that module
  is the shared one and answers a per-CELL question; this is a question about a
  mark that may have no cell.
]]
function TapeMarks.reach(cells, off, ring)
  cells = cells or {}
  if type(off) ~= "number" then
    return { state = Scrub.STATE.unknown, frame = nil, behind = nil }
  end
  if off > 0 then
    -- Has not happened. `merge` already drops these; kept as a total function
    -- so a caller with its own offsets cannot get a wrong answer here.
    return { state = Scrub.STATE.gone, frame = nil, behind = nil }
  end
  if Scrub.cell_for(cells, off) == nil then
    return { state = Scrub.STATE.unknown, frame = nil, behind = nil,
             offtape = true }
  end
  return Scrub.classify(cells, off, ring)
end

-- Is this a verdict a jump can act on? `near` counts: it works and lands early
-- by a KNOWN amount, and `Scrub.plan` is what says so out loud.
--
-- A FUNCTION RATHER THAN A SET, so a caller cannot half-answer by testing one
-- state and forgetting the other -- which is the subset-predicate defect this
-- repo paid for when `airborne` was tested before `launched`.
function TapeMarks.jumpable(state)
  return state == Scrub.STATE.landable or state == Scrub.STATE.near
end

-- Every mark's verdict, in place on a copy. Returns the marks plus a tally, so
-- a caller can say "12 of 31 reachable" without walking the list again.
function TapeMarks.classify(marks, cells, ring)
  local out = {}
  local tally = { landable = 0, near = 0, gone = 0, unknown = 0, jumpable = 0 }
  for i, m in ipairs(marks or {}) do
    local r = TapeMarks.reach(cells, m.at, ring)
    out[i] = { at = m.at, events = m.events,
               state = r.state, frame = r.frame, behind = r.behind }
    tally[r.state] = (tally[r.state] or 0) + 1
    if TapeMarks.jumpable(r.state) then tally.jumpable = tally.jumpable + 1 end
  end
  return out, tally
end

-- ---------------------------------------------------------------------
-- Where the machine is standing, and which mark that is
-- ---------------------------------------------------------------------

--[[
  playhead_off(cells, current) -> tick offset, or nil

  WHICH CELL THE MACHINE IS ON, as a tick offset from the newest recorded tick.

  IT IS NOT 0, AND THAT IS THE WHOLE REASON THIS EXISTS. `scrub-live.lua` pauses
  the machine on the frame a seek landed on, so no tick runs and the tape's
  newest entry stops advancing -- offset 0 stays the tick the tape last
  recorded, while the machine is somewhere to the left of it. A cursor placed at
  0 would sit on the playhead line and never move, which reads as a list that
  does not follow the scrub.

  THE FRAME'S FIRST TICK, and only that one. VSAV computes one to two ticks per
  frame and the ring captures before the first of them, so a frame's later ticks
  have no state -- `first` is `PhaseFeed.record`'s own flag for this and the
  same one `Scrub.classify` reads. Matching any tick with the frame's number
  would report the machine standing on a tick it cannot be on.

  nil when the machine is not on the recorded tape at all, which is a real
  answer: the ring reaches about ten times further back than this history does.
]]
function TapeMarks.playhead_off(cells, current)
  cells = cells or {}
  if type(current) ~= "number" then return nil end
  local n = #cells
  for i = n, 1, -1 do
    local c = cells[i]
    if c and c.cframe == current and c.first then return i - n end
  end
  return nil
end

--[[
  cursor(marks, ph) -> { index = n|nil, why = string }

  THE MARK THE MACHINE IS AT OR HAS LAST PASSED. `marks` must be classified or
  not -- only `at` is read.

  AT-OR-BEFORE, NOT NEAREST. "Nearest either side" flips as you scrub across the
  midpoint between two marks, so the highlight would jump forwards while your
  hand moves backwards. At-or-before is monotonic in the direction you drag, and
  it answers the question a person actually has: which transition am I standing
  in the aftermath of.

  nil WITH A REASON in every case it cannot say, which is
  `TransportRows.cursor`'s three-way rule and it is here for the same argument:
  a cursor that falls back to row 0 is claiming a position it does not have.
]]
function TapeMarks.cursor(marks, ph)
  marks = marks or {}
  if #marks == 0 then
    return { why = "no transitions on the tape yet" }
  end
  if type(ph) ~= "number" then
    return { why = "the machine is not standing on the recorded tape" }
  end
  local found = nil
  for i, m in ipairs(marks) do        -- oldest first, so the last hit wins
    if m.at <= ph then found = i else break end
  end
  if not found then
    return { why = "the machine is before every transition on this tape" }
  end
  return { index = found,
           why = (marks[found].at == ph) and "the machine is on this transition"
                 or "the last transition the machine passed" }
end

--[[
  previous(marks, ph) -> index, skipped

  THE JUMP TARGET: the newest mark strictly OLDER than where the machine is,
  that a seek can actually act on. `skipped` is how many jumpable-less marks
  were passed over on the way, so the caller can say so rather than appearing to
  ignore rows.

  STRICTLY OLDER, so pressing it twice walks back two transitions instead of
  re-seeking to the one you are already standing on -- which is `Scrub.drag`'s
  "one seek per changed cell" rule arriving at the keyboard.

  UNREACHABLE MARKS ARE SKIPPED, NOT REFUSED. The alternative -- stop at the
  first mark whatever its verdict -- makes the key do nothing at the exact
  moment the list is longest, because the far end of the list is where the
  unstamped marks are. They stay ON the list (they are real history) and are
  simply not jump targets.
]]
function TapeMarks.previous(marks, ph)
  marks = marks or {}
  local from = type(ph) == "number" and ph or 1   -- 1 is right of every mark
  local skipped = 0
  for i = #marks, 1, -1 do
    local m = marks[i]
    if m.at < from then
      if TapeMarks.jumpable(m.state) then return i, skipped end
      skipped = skipped + 1
    end
  end
  return nil, skipped
end

-- ---------------------------------------------------------------------
-- The text -- pure, so a width bug is catchable with no emulator
-- ---------------------------------------------------------------------

-- MIRRORED FROM `vsav.publishreadout`'s own luadoc (fbneo-rr
-- `src/burner/lua/lua_vsav.cpp:346`): at most 64 rows, and label / value /
-- group capped at 48 / 64 / 32 bytes, with a cut string ending in "...".
--
-- HELD BELOW THE CAP RATHER THAN AT IT. The exact cut rule is `>=` on the
-- margin side (`Margin.CHIP_TEXT_MAX` is 39 for a cap of 40) and this one's
-- was not read out of the source, so a string built to exactly 48 might come
-- back cut. The spec asserts every string this module can emit against these
-- numbers, which is `PhaseStrip.advantage_text`'s discipline -- that one caught
-- `ADV P2 ~-99` at 121px on a 117px surface before anything was drawn.
TapeMarks.LABEL_MAX = 40
TapeMarks.VALUE_MAX = 60

-- HOW MANY MARK ROWS THIS FEATURE SPENDS of the tab's 64. The rest of the tab
-- is `scripts/state/video/readout.lua`'s rows plus the scenario's, so this
-- cannot take the lot. A mark past the cap is COUNTED IN THE HEADING, never
-- silently dropped -- the tab's own banner reports rows the PANEL dropped, and
-- a row this module never sent would not appear in it.
TapeMarks.MAX_ROWS = 12

TapeMarks.GROUP = "Tape marks"

-- Newest first in the readout, oldest first in the data. Deliberate: the list
-- is read from the top and the thing you just did is the thing you want.
local function reverse(t)
  local out = {}
  for i = #t, 1, -1 do out[#out + 1] = t[i] end
  return out
end

-- "t-0042", right-aligned to four digits so the column does not move while it
-- is being read -- the deck's fixed-width counter rule.
function TapeMarks.at_text(at)
  local n = math.floor(math.abs(tonumber(at) or 0))
  if n > 9999 then n = 9999 end          -- the tape cannot reach here; clamp
  return ("t-%04d"):format(n)            -- rather than widen the column
end

-- "P1 attack" / "P2 blocked". Seats are 1-based on screen and 0-based in the
-- feed, and this is the one place that conversion happens.
function TapeMarks.event_text(e)
  return ("P%d %s"):format((tonumber(e.player) or 0) + 1, tostring(e.kind))
end

-- WHAT A VERDICT SAYS, in the fewest words that keep it distinguishable.
--
-- `near` NAMES THE COST. `Scrub.plan`'s rule three is that a seek which did not
-- land where you pointed must say so and by how much, and a list that offered
-- `near` as plain "go" would break it one layer up.
function TapeMarks.reach_text(state, behind)
  if state == Scrub.STATE.landable then return "landable" end
  if state == Scrub.STATE.near then
    local b = tonumber(behind) or 0
    return ("near -%dt"):format(b)
  end
  if state == Scrub.STATE.gone then return "not held" end
  return "no stamp"
end

-- info / good / warn / bad -- the four `vsav.publishreadout` accepts, and four
-- is exactly enough for the four verdicts. `unknown` is `info` and not `bad`:
-- it is the tape's memory running out, not a fault.
TapeMarks.KIND_FOR_STATE = {
  [Scrub.STATE.landable] = "good",
  [Scrub.STATE.near]     = "warn",
  [Scrub.STATE.gone]     = "bad",
  [Scrub.STATE.unknown]  = "info",
}

--[[
  mark_value(mark) -> string within VALUE_MAX

  "P1 attack, P2 blocked -- landable"

  BUDGETED, NOT HOPED. Ten events can land on one tick (five kinds, two seats)
  and the naive join runs past 140 characters, so the events are dropped from
  the END with a "+N" -- the count is what stops a truncated row reading as a
  complete one. The verdict is appended LAST and is never dropped: it is the
  half of the row that says whether the row is actionable.
]]
function TapeMarks.mark_value(m)
  m = m or {}
  local tail = " -- " .. TapeMarks.reach_text(m.state, m.behind)
  local room = TapeMarks.VALUE_MAX - #tail
  local parts, dropped = {}, 0
  for _, e in ipairs(m.events or {}) do
    local piece = TapeMarks.event_text(e)
    local sep = (#parts > 0) and ", " or ""
    -- Leave room for a "+N" that may still be needed after this one fits.
    if #table.concat(parts, ", ") + #sep + #piece + 4 <= room then
      parts[#parts + 1] = piece
    else
      dropped = dropped + 1
    end
  end
  local body = table.concat(parts, ", ")
  if dropped > 0 then
    body = (#body > 0) and (body .. " +" .. dropped) or ("+" .. dropped)
  end
  return body .. tail
end

--[[
  rows(state) -> array of { label, value, group, kind }

  THE WHOLE LIST, in `vsav.publishreadout`'s shape. Pure.

  `state` is what `build` below returns. The HEADING ROW IS THE NON-VACUITY
  LINE and it is never omitted: it names how many marks exist, how many are
  shown, how many the filter hid and how many are jumpable. A list quietly
  showing four rows is indistinguishable from a quiet match without it, and
  "the filter is hiding everything" is indistinguishable from "nothing has
  happened" -- which is exactly the confusion a toggle invites.
]]
function TapeMarks.rows(st)
  st = st or {}
  local G = TapeMarks.GROUP
  local rows = {}
  local function add(label, value, kind)
    rows[#rows + 1] = { label = label, value = value, group = G,
                        kind = kind or "info" }
  end

  local marks = st.marks or {}
  local tally = st.tally or {}
  local total = (st.total or #marks)

  -- THE HEADING. Four numbers, and each one is a different way the list can be
  -- misread when it is absent.
  add("MARKS", ("%d shown of %d -- %d hidden, %d jumpable")
               :format(#marks, total, st.hidden_marks or 0, tally.jumpable or 0),
      (#marks == 0 and total > 0) and "warn" or "info")

  if #marks == 0 then
    -- TWO DIFFERENT EMPTIES, and collapsing them sends the reader to the wrong
    -- fix. One is answered by unchecking a box, the other by playing.
    add("", (total > 0)
            and "every transition is hidden by the lane filter"
            or "no transitions recorded yet", "info")
    return rows
  end

  local list = reverse(marks)          -- newest first on screen
  local cur = st.cursor and st.cursor.index or nil
  local shown = 0
  for i, m in ipairs(list) do
    if shown >= TapeMarks.MAX_ROWS then break end
    -- `cursor.index` is into the OLDEST-FIRST array; this loop walks the
    -- reversed one. Converting here rather than storing a second index keeps
    -- one authority for the cursor.
    local is_cursor = (cur ~= nil) and (#list - i + 1) == cur
    add((is_cursor and "> " or "  ") .. TapeMarks.at_text(m.at),
        TapeMarks.mark_value(m),
        TapeMarks.KIND_FOR_STATE[m.state] or "info")
    shown = shown + 1
  end

  local more = #list - shown
  if more > 0 then
    add("", ("+%d older transition%s not shown"):format(more, more == 1 and "" or "s"),
        "info")
  end

  -- WHERE THE MACHINE IS, and why we think so. Always present, including when
  -- there is no cursor -- "I cannot place the machine" is the answer that stops
  -- a reader assuming the top row is where they are.
  local c = st.cursor or {}
  add("AT", c.index and (TapeMarks.at_text(marks[c.index].at) .. " -- " .. (c.why or ""))
            or ("none -- " .. (c.why or "no reason given")),
      c.index and "good" or "info")

  -- HOW TO USE IT. `st.key` is what the emulator says reaches the jump slot,
  -- resolved by the caller through `input.gethotkey` -- NOT a literal here.
  -- The whole reason the seven existing hotkeys are undiscoverable is that a
  -- script could not ask what key reached it, so the only possible
  -- documentation was a hand-written string nothing could check
  -- (docs/settings-inventory.md §6.3). A hardcoded "Alt+5" in this file would
  -- be that same string again.
  --
  -- nil IS A REAL ANSWER and says so: a slot nothing reaches must not be
  -- advertised as a key you can press.
  add("JUMP", st.key and (st.key .. " -- back one reachable transition")
              or "no key reaches the jump slot on this build",
      st.key and "info" or "warn")

  -- WHAT THE LAST PRESS DID, including when it did nothing. A refusal that is
  -- computed and not shown is the defect scrub-readout.lua exists to fix one
  -- surface over.
  if type(st.last_jump) == "table" then
    local j = st.last_jump
    add("LAST", tostring(j.message or (j.ok and "seeked" or "refused")),
        j.ok and "good" or "warn")
  end

  return rows
end

-- ---------------------------------------------------------------------
-- The whole thing, in one pure call
-- ---------------------------------------------------------------------

--[[
  build(opts) -> state

  opts = { events = { [0] = ..., [1] = ... },   PhaseFeed.recent_events
           cells  = ...,                        PhaseFeed.recent(player)
           ring   = ...,                        ScrubLive.ring()
           shown  = function(kind) -> boolean,  the tape's own filter
           current = number }                   rewind.current()

  ORDER MATTERS AND IS ASSERTED. Merge, then FILTER, then classify: classifying
  first would spend a `Scrub.classify` per mark on rows nobody asked to see, and
  -- the part that would actually be wrong -- `tally.jumpable` would count marks
  the filter had removed, so the heading would advertise jumps that are not in
  the list. The spec fails if the two are swapped.

  The cursor is computed against the FILTERED list, for the same reason: a
  highlight on a row that is not shown is a highlight nobody can see.
]]
function TapeMarks.build(opts)
  opts = opts or {}
  local all = TapeMarks.merge(opts.events)
  local kept, hidden_events, hidden_marks = TapeMarks.filter(all, opts.shown)
  local marks, tally = TapeMarks.classify(kept, opts.cells, opts.ring)
  local ph = TapeMarks.playhead_off(opts.cells, opts.current)
  local cursor = TapeMarks.cursor(marks, ph)
  return { marks = marks, total = #all, tally = tally,
           hidden_events = hidden_events, hidden_marks = hidden_marks,
           playhead = ph, cursor = cursor }
end

--[[
  highlight(state) -> { [tick offset] = true }

  WHICH TICKS THE TAPE SHOULD MARK -- the set `PhaseStrip.layout` takes as its
  sixth argument.

  ONE ENTRY, THE CURSOR'S, AND NOT "EVERY SURVIVING MARK". The surviving marks
  are ALREADY drawn: `PhaseStrip.layout` filters events through the same
  predicate, so switching a kind off removes its tick mark from the tape today.
  Painting the survivors again would be a treatment applied to every mark, which
  is a treatment applied to none.

  IT IS A SET RATHER THAN A NUMBER because the tape's consumer indexes by tick
  offset, and because a future "highlight the last exchange" is then a bigger
  set through the same seam rather than a second argument.
]]
function TapeMarks.highlight(st)
  st = st or {}
  local out = {}
  local i = st.cursor and st.cursor.index or nil
  local m = i and st.marks and st.marks[i] or nil
  if m then out[m.at] = true end
  return out
end

return TapeMarks
