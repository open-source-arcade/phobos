--[[
  EVERY VOCABULARY THIS TAPE MAPS, SWEPT FROM ITS OWN SOURCE.

  HOW TO RUN IT

      lua scripts/tests/run.lua

  WHAT A PASS LOOKS LIKE: every case `ok`, and each sweep reporting it found a
  non-trivial number of terms -- "the scan really found N" is the line that
  separates a complete vocabulary from a scan that read nothing.

  WHY IT EXISTS (G2)

  The grey wash. `PhaseStrip.key_for` answers `fallback` for a label it has not
  met, `fallback` is a colour, and a colour on a tape reads as a meaning. Two
  model labels resolved to it for months -- "attacking" and
  "roll (multi-segment)" -- painting the tape's "unclassified" grey for the
  whole of those states, and nothing was red.

  `phase_strip_spec.lua`'s "key_for is TOTAL over every label the models
  actually emit" fixed that for ONE vocabulary, and it is the pattern to copy
  because of how it gets its input: it reads the `lane(KIND, "...")` literals
  OUT OF THE MODEL SOURCES. A list typed into a spec agrees with whatever was
  true the day it was typed; a list read from the source fails the day a model
  gains a term, which is the only day it matters.

  This file applies that pattern to the three vocabularies that had no sweep:

    1. EVENT KINDS      phase-feed.lua's `push_event(player, seq, "kind")`
    2. SCRUB STATES     scrub.lua's `Scrub.STATE` -> Margin.SCRUB_CODE
    3. BODY STATES      body-lane.lua's `BodyLane.STATE` -> BodyLane.CODE

  None is broken today. That is the point of adding them now rather than after
  the next one breaks: a vocabulary with no sweep is not "fine", it is unwatched,
  and the phase-label sweep was written the day after two terms had already been
  grey for months.

  WHAT THIS FILE DELIBERATELY DOES NOT ASSERT: that every legend KEY is emitted
  by something. That is the inverse sweep and it was proposed on the strength of
  `airborne` being an orphan. `[MEASURED 2026-08-08]` IT IS NOT --
  scripts/state/wakeup-model.lua:656 and :659 emit
  `lane(WakeupModel.KIND.airborne, "airborne", ...)`, it carries a LABEL_COL row
  and a colour, and the existing model-label sweep already resolves it. The
  claim confused two vocabularies that share a word: `airborne` is a live PHASE
  LANE, and it is separately and deliberately NOT a BODY RIBBON state --
  `BodyLane.AIRBORNE_OPEN` records exactly why, including that no third chip
  fits at the rig's band width and that its provenance is [ROM] where crouch and
  guard are [MEASURED]. Both are true at once.

  An inverse sweep is still worth having; it needs a rule for the keys that are
  structural rather than emitted (`fallback`, `committed`, `free`, `skipped`,
  `gap`), and inventing one here would be inventing a vocabulary to check a
  vocabulary. Left [OPEN] rather than half-written.
]]

local H        = require("harness")
local S        = require("scripts.ui.phase-strip")
local Scrub    = require("scripts.state.scrub")
local Margin   = require("scripts.ui.margin")
local BodyLane = require("scripts.state.body-lane")
local eq, ok   = H.assert.eq, H.assert.ok

-- Read a source file, or fail. NOT a skip: a sweep whose input is missing must
-- fail, because otherwise it reports "nothing to check" and reads exactly like
-- a pass. Same rule `selftest_check.py` enforces on a missing log.
local function source(path)
  local fh = io.open(path, "r")
  ok(fh ~= nil, "cannot read " .. path .. " (run specs from the repo root)")
  local src = fh:read("*a")
  fh:close()
  return src
end

-- The set of legend keys, for the "is this mark explained" half.
local function legend_keys()
  local set = {}
  for _, e in ipairs(S.legend_entries()) do set[e.key] = true end
  return set
end


-- ------------------------------------------------------------------ 1 ------
-- EVENT KINDS. An event is the other half of what the tape carries -- "you got
-- swept 40 ticks ago" against "you are in 24 ticks of roll slide" -- and it is
-- drawn as a bright mark rather than a bar. An unexplained bright mark is worse
-- than an unexplained bar, which is why the four have legend chips at all.
--
-- Read from `push_event(player, seq, "kind"` in the feed, so a fifth event kind
-- fails this instead of painting grey.
local function event_kinds()
  local src = source("scripts/state/phase-feed.lua")
  local out, seen = {}, {}
  -- Two call shapes: a bare literal, and the ternary that discriminates
  -- blocked from hit on one byte. Both are `push_event(p, seq, <expr>` so the
  -- scan takes every quoted string on a push_event line rather than assuming
  -- the third argument is a literal -- which it is not, for two of the five.
  for line in src:gmatch("[^\n]+") do
    if line:find("push_event%s*%(") or
       (line:find('"') and line:find("BLOCK_SENTINEL")) then
      for kind in line:gmatch('"([%w_]+)"') do
        if not seen[kind] then seen[kind] = true; out[#out + 1] = kind end
      end
    end
  end
  table.sort(out)
  return out
end

H.test("vocab: the event-kind scan really reads the feed", function()
  local kinds = event_kinds()
  -- NON-VACUITY. A scan that returns nothing satisfies every loop below by
  -- saying nothing, which is precisely the shape this file exists to stop.
  ok(#kinds >= 5,
    ("the scan found %d event kinds, expected the five phase-feed pushes "
     .. "(attack, hit, blocked, knockdown, downed): %s")
    :format(#kinds, table.concat(kinds, ", ")))
  -- And the scan is reading the SOURCE, not a list in this file: every kind it
  -- returns must appear in the feed's text.
  local src = source("scripts/state/phase-feed.lua")
  for _, k in ipairs(kinds) do
    ok(src:find('"' .. k .. '"', 1, true) ~= nil,
      ("%q is not actually in phase-feed.lua"):format(k))
  end
end)

H.test("vocab: every event kind resolves to a key, never the grey wash",
function()
  for _, k in ipairs(event_kinds()) do
    ok(S.key_for(k) ~= "fallback",
      ("event kind %q falls through to fallback -- it would draw in the "
       .. "\"a label this table has not met\" grey"):format(k))
  end
end)

H.test("vocab: every event kind's mark is explained by a legend chip",
function()
  -- `key_for` resolving is not the whole contract. A mark can have a colour and
  -- still be unexplained, and the legend is what makes it readable -- so the
  -- key it resolves TO must be in the legend, not merely non-fallback.
  --
  -- `downed` is the case that shows why this is a second assertion rather than
  -- the same one: it resolves through the LABEL_COL prefix "down" to the
  -- `downtime` key, which IS in the legend. The mark is explained under a
  -- different name, and only a check on the resolved key can see that.
  local keys = legend_keys()
  for _, k in ipairs(event_kinds()) do
    local resolved = S.key_for(k)
    ok(keys[resolved],
      ("event kind %q resolves to %q, which has no legend chip -- the mark "
       .. "would be drawn and never explained"):format(k, resolved))
  end
end)


-- ------------------------------------------------------------------ 2 ------
-- SCRUB STATES. `Scrub.STATE` is the model's answer to "can the machine be put
-- back on this tick", and `Margin.SCRUB_CODE` is how that answer crosses into
-- C++. A state with no code silently becomes `unknown` -- which paints NOTHING,
-- and blank is the refusal "not reachable" rather than a state.

H.test("vocab: every scrub state has its own wire code", function()
  local n, seen_codes = 0, {}
  for name, value in pairs(Scrub.STATE) do
    eq(value, name, ("Scrub.STATE.%s must be its own name"):format(name))
    local code = Margin.SCRUB_CODE[name]
    ok(code ~= nil,
      ("scrub state %q has no SCRUB_CODE, so Margin.scrub_row collapses it to "
       .. "`unknown` -- which draws NOTHING, and a state silently becoming a "
       .. "blank is the one thing this ribbon must not do"):format(name))
    ok(seen_codes[code] == nil,
      ("scrub states %q and %q share code %s")
      :format(name, tostring(seen_codes[code]), tostring(code)))
    seen_codes[code] = name
    n = n + 1
  end
  eq(n, 4, "four states: landable, near, gone, unknown")
end)

H.test("vocab: the scrub codes round-trip back to their names", function()
  -- `Margin.scrub_at` is what a probe reads the ribbon back with, so the
  -- packing and the unpacking are two halves of one claim. Sweeping the whole
  -- vocabulary through both is what stops them drifting -- a code added to one
  -- side only is invisible in a diff.
  local n = 0
  for name in pairs(Scrub.STATE) do
    local row = { from = 0, states = { Margin.SCRUB_CODE[name] } }
    eq(Margin.scrub_at(row, 0), name,
      ("%q does not survive the round trip through the wire"):format(name))
    n = n + 1
  end
  eq(n, 4)
end)


-- ------------------------------------------------------------------ 3 ------
-- BODY STATES. FOUR, and the count changed for a measured reason on
-- 2026-08-09: guard, crouch, jumped, launched.
--
-- It was two, and the argument for two was the chip budget -- a third chip of
-- any name wraps the band to a third line and takes its ask from 129px to
-- 154px. That arithmetic is unchanged and was re-derived, so this is a
-- decision to SPEND the line rather than a discovery that it was free. What
-- changed is the value on the other side: `[MEASURED 2026-08-08]` AIR_STATE's
-- launch value 0xFF is real and observed (1464 ticks, all 15 characters), so
-- "you were put in the air" is a fact the ribbon can now state.
--
-- The state that is NOT here is `airborne` as a single word. Crouch and
-- airborne are not exclusive -- a swept crouching player keeps IS_CROUCHING
-- set -- so the row is not one three-valued posture property. See
-- `BodyLane.AIRBORNE_OPEN` and BodyLane.of()'s precedence note.

-- THE TWO STATES THE SHELL CANNOT DRAW YET, named here so the exception is a
-- list rather than a silence.
--
-- `[MEASURED 2026-08-09]` fbneo-rr's wire enum stops at
-- `MARGIN_BODY_GUARD = 2` (src/burner/margin_publish.h:264), `body_col[]` is
-- sized `MARGIN_BODY_GUARD + 1`, and the ingest at
-- src/burner/lua/lua_margin.cpp:333 CLAMPS any code outside 0..2 to
-- `MARGIN_BODY_NONE`. So publishing code 3 or 4 today is not a crash and not
-- an error -- it silently becomes "nothing to say" and paints nothing.
--
-- The Lua half is finished and specced regardless: the codes are allocated
-- (append-only), the feed passes AIR_STATE, and `BodyLane.of()` returns the
-- states for every consumer that is not the ribbon. Delete these two entries
-- the day the shell's enum grows.
local PENDING_SHELL = { jumped = true, launched = true }

H.test("vocab: every body state has a code, a name and a legend chip",
function()
  local keys = legend_keys()
  local n = 0
  for name, value in pairs(BodyLane.STATE) do
    eq(value, name, ("BodyLane.STATE.%s must be its own name"):format(name))
    local code = BodyLane.code_of(name)
    ok(code ~= BodyLane.CODE.none,
      ("body state %q maps to `none`, so the ribbon draws nothing for it -- "
       .. "and nothing is also what an unreadable byte draws"):format(name))
    eq(BodyLane.NAME[code], name, "the code round-trips back to the name")
    if PENDING_SHELL[name] then
      -- DELIBERATELY CHIPLESS, AND ASSERTED IN THE OTHER DIRECTION so the
      -- exception cannot quietly become permanent: a chip for a mark the
      -- shell cannot paint is a key pointing at a colour that never appears,
      -- which is the "undecodable colour" defect inverted and just as bad.
      ok(not keys[name],
        ("body state %q has a legend chip, but the shell still cannot draw "
         .. "it -- either the shell grew (remove it from PENDING_SHELL and "
         .. "keep the chip) or the chip is naming nothing"):format(name))
    else
      ok(keys[name],
        ("body state %q has no legend chip"):format(name))
    end
    n = n + 1
  end
  eq(n, 4, "four states: guard, crouch, and the airborne PAIR. `jumped` and "
    .. "`launched` are one byte read at two thresholds, and they are two "
    .. "states rather than one because the difference -- did you choose to be "
    .. "up there -- is the only thing about being airborne a viewer cannot "
    .. "already see. If this becomes 5, the new one needs a chip too, and "
    .. "`ok(keys[name])` above is what will say so.")
end)

H.test("vocab: an unknown body state becomes `none`, not a state", function()
  -- The refusal, in the direction that matters. An unrecognised name must never
  -- become a state the far side would paint: it is the same rule the scrub row
  -- keeps, and getting it backwards paints a claim over an absence of data.
  eq(BodyLane.code_of("airborne"), BodyLane.CODE.none,
    "airborne is decoded and deliberately not a ribbon state; it must not "
    .. "leak onto the wire as one")
  eq(BodyLane.code_of("nonsense"), BodyLane.CODE.none)
  eq(BodyLane.code_of(nil), BodyLane.CODE.none)
end)


-- ---------------------------------------------------------------------------
-- GATE 5, INLINE. Each sweep above is a loop over a vocabulary, and a loop over
-- a vocabulary that happens to be complete is indistinguishable from a loop
-- over nothing. So each is shown to reject a term that should be rejected.
H.test("vocab: the sweeps can fail -- an unmet term is caught in each",
function()
  eq(S.key_for("an event kind nobody has named"), "fallback",
    "the event sweep's own predicate must reject an unmet kind")
  ok(legend_keys()["a key nobody has added"] == nil,
    "the legend-chip predicate must reject an unmet key")
  eq(Margin.SCRUB_CODE["a scrub state nobody has named"], nil,
    "the scrub-code predicate must reject an unmet state")
  eq(BodyLane.code_of("a body state nobody has named"), BodyLane.CODE.none,
    "the body-code predicate must reject an unmet state")
end)
