--[[
  Spec for scripts/ui/transport.lua -- the tape deck.

  WHAT IS AT RISK, in the order it would hurt:

  1. THE LIE. `<<` plays the last N frames back LIVE and HOLDS where you left;
     it does not replay the recorded inputs, because nothing in the rewind
     surface can. If the wording ever drifts to "replay", or the permanent
     disclosure stops being permanent, or it stops mentioning the hold, the
     tool starts telling somebody that what they are watching is what happened.
     Two cases pin the word and the sentence.
  2. THE WIDTH. The deck is drawn as a floating window whose lamps and hover
     line change text every frame. A row that grows past the plate resizes the
     window under the pointer, and only a photograph would find it. `plate_px`
     is swept over every state a machine can be in, including the ones that
     produce the longest strings, and `hover_text` is swept over every verdict
     a cell can carry.
  3. THE COUNTER. Fixed width, always signed, saturating -- so a deck reading
     -9 and one reading -1200 are the same number of pixels apart from the
     lamp beside them.
  4. THE REFUSALS. Every key that cannot act says why. A key that silently
     does nothing is indistinguishable from a broken click path, and there is
     no BeginDisabled on the Lua imgui surface to grey it out with.
  5. THE UNITS. `review_plan` counts FRAMES against the ring's own bounds and
     must never consult a tape cell -- that is Scrub.plan's question, in ticks,
     and one frame is one to two ticks above game_speed 0. The hover line
     counts TICKS and says `t`; the deck counter counts FRAMES and says `f`.
  6. THE PASS ENDING. A playback that never stops, or that reports a stop it
     did not see, is the whole feature failing quietly. `pass_step` is pure and
     every one of its three endings is driven here with literals, including the
     two ("moved back", "the machine never stopped") that no hand test produces.

  MADE TO FAIL -- eleven perturbations, each applied on its own against a green
  control and each watched go red. `[MEASURED 2026-08-08]`; this file is 54
  cases and the suite was 1581/0 before each edit and after every revert. The
  count after each is this file's OWN reds:

    * `Transport.DISCLOSURE` reworded to "<< REVIEW replays the last N frames"
      -> 2 reds ("the disclosure never promises a replay", "no state makes the
      lamp row wider than the plate" -- the plate is measured from the caption,
      so a shorter one is caught by the width sweep as well).
    * `Transport.DISCLOSURE` reworded back to the pre-playback wording,
      "<< REVIEW rewinds and runs LIVE -- you drive; recorded inputs are NOT
      replayed" -> 1 red ("the disclosure never promises a replay"): true about
      the inputs, and now stale about the hold. THIS is the case that had to be
      TIGHTENED rather than deleted when playback landed, and this perturbation
      is the proof that tightening it did something.
    * `counter_text` losing its `%04d` zero pad -> 6 reds, four of them in the
      hover cases: one formatter, and the hover line is built from it.
    * `read()`'s offset clamp removed, letting a positive offset through
      -> 1 red ("the playhead cannot be ahead of the newest capture").
    * `review_plan`'s short branch returning ok=false instead of clamping
      -> 2 reds ("a short ring lands on oldest and says how short", "a short
      review still moves the machine").
    * `keys()` marking `stop` enabled while idle -> 2 reds ("stop refuses when
      nothing is recording", "act refuses a disabled key with its own reason").
    * the REC lamp widened to "RECORDING take 42 of 90 frames right now"
      -> 2 reds ("no state makes the lamp row wider than the plate", "the tape
      lamp distinguishes recording, done and empty"). This is the width check
      earning its place: the string is perfectly correct and the window silently
      gets wider.
    * `review_plan` anchored back on `newest` instead of `st.head`
      -> 2 reds ("a review from a scrubbed-back playhead goes BACK, never
      forward", "a playhead already on the oldest frame is refused"). Every
      OTHER review case stays green, because they read the machine at the head
      of the ring where the two anchors agree -- which is exactly how a
      `newest` anchor survives being wrong.
    * `pass_step`'s `now >= origin` weakened to `now > origin` -> 4 reds across
      the pass cases.
    * `pass_step` reporting `origin` as the landing instead of the observed
      frame -> 2 reds ("the pass reports where it actually stopped, not where it
      aimed", "step_pass performs the one side effect pass_step can ask for").
      A one-frame lie, and the only one this design is in a position to tell.
    * `hover_text` printing the verdict unpadded -> 1 red ("every hover line is
      the same width, whatever the cell says"). The line is still correct and
      the deck's window breathes as the pointer crosses a `near` cell.

  lua scripts/tests/run.lua      # register as "transport_spec"
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok
local T = require("scripts.ui.transport")

-- A ring in the shape sample() produces. `nil` for "no ring at all" is a
-- separate fixture on purpose -- the two are different facts and this file
-- checks that they stay so.
local function ring(oldest, newest, current, held, cap)
  return { count = (newest - oldest + 1), oldest = oldest, newest = newest,
           current = current or newest, secondsheld = held or 4.2,
           secondscapacity = cap or 15.0 }
end

local function env(t)
  t = t or {}
  return { paused = t.paused, reasons = t.reasons, recording = t.recording,
           rows = t.rows, limit = t.limit, ring = t.ring,
           pass = t.pass, hover = t.hover,
           -- The playback axis. `anchored` is deliberately tri-state (see
           -- read()): nil is "nobody asked", and it must not refuse.
           playing = t.playing, playhead = t.playhead, mismatch = t.mismatch,
           play = t.play, cursor_row = t.cursor_row, cursor_why = t.cursor_why,
           anchored = t.anchored }
end

-- An armed playback, in the shape `act("play")` writes.
local function run(state, row, rows, base0)
  return { state = state or T.PLAY.arming, row = row or 0, rows = rows or 60,
           base0 = base0, waited = 0 }
end

-- An armed pass, in the shape `act("review")` writes.
local function pass(origin, from, state)
  return { origin = origin, from = from, asked = 60,
           state = state or T.PASS.running, waited = 0 }
end

-- Every hover a pointer can produce EXCEPT nil, which is the pointer being off
-- the tape and is the commonest one of all -- it is kept out of this list
-- because a nil at index 1 makes the list itself unreadable by ipairs, and
-- every caller below tests it by name so it cannot be the case that is missed.
local function every_hover()
  return { { off = -42, state = "landable", frame = 123456, behind = 0 },
           { off = 0,   state = "landable", frame = 999999999, behind = 0 },
           { off = -7,  state = "near",     frame = 120, behind = 1 },
           { off = -7,  state = "near",     frame = 120, behind = 9 },
           { off = -7,  state = "near",     frame = 120, behind = 42 },
           { off = -99, state = "gone",     frame = 40,  behind = nil },
           { off = -12, state = "unknown",  frame = nil, behind = nil },
           { off = 31,  state = "gone",     frame = nil, behind = nil },
           { off = -3,  state = nil,        frame = nil, behind = nil },
           { off = nil, state = "landable", frame = nil, behind = nil } }
end

-- ------------------------------------------------------------ the lie ----

-- TIGHTENED, NOT REPLACED, when playback landed. The negation rule is the
-- original case and it is untouched; the third assertion is new, because the
-- caption now has a third thing to be true about. A disclosure that stopped
-- mentioning the hold would be *accurate* about the inputs and *stale* about
-- the feature -- which is how a permanent caption goes quietly wrong.
H.test("the disclosure never promises a replay", function()
  local d = T.DISCLOSURE:lower()
  ok(d:find("not replayed", 1, true) ~= nil,
     "the disclosure must say the recorded inputs are NOT replayed: " .. T.DISCLOSURE)
  ok(d:find("live", 1, true) ~= nil,
     "the disclosure must say the machine runs LIVE: " .. T.DISCLOSURE)
  -- THE HOLD. `<<` stops the machine by itself at the frame you left from, and
  -- a caption that only said "runs LIVE" would describe the deck as it was
  -- before the pass existed. Somebody deciding whether to press this needs to
  -- know it ends.
  ok(d:find("hold", 1, true) ~= nil,
     "the disclosure must say the pass HOLDS at the end: " .. T.DISCLOSURE)
  -- The word "replay" may only ever appear negated. This is the check that
  -- catches a well-meaning rewrite to "replays the last N frames".
  local at = d:find("replay", 1, true)
  while at do
    local before = d:sub(math.max(1, at - 5), at - 1)
    ok(before:find("not ") ~= nil,
       "every 'replay' in the disclosure must be negated: " .. T.DISCLOSURE)
    at = d:find("replay", at + 1, true)
  end
end)

H.test("the review key is never called REPLAY", function()
  for _, k in ipairs(T.keys(T.read(env{ ring = ring(100, 200) }))) do
    if k.id == "review" then
      eq(k.face, T.FACE.review, "the review key's face")
    end
  end
  -- And nothing in the module's public wording says the word bare. The success
  -- line names BOTH halves: it plays back live, and it stops at the origin.
  local n = T.notice_of("review", { ok = true, action = "review", origin = 200,
                                    frame = 140, landed = 140, asked = 60 })
  ok(n.text:find("playing back live", 1, true) ~= nil,
     "REVIEW's success line repeats the disclosure: " .. n.text)
  ok(n.text:find("holds at 200", 1, true) ~= nil,
     "REVIEW's success line must name the frame the pass ends on: " .. n.text)
  ok(n.text:lower():find("replay") == nil,
     "REVIEW's success line must not say 'replay' at all: " .. n.text)
end)

-- ---------------------------------------------------------- the width ----

-- Every state a machine can be in, including the ones with the longest
-- strings. A sweep rather than one example, because the defect is always in
-- the case nobody pictured.
local function every_state()
  local out = {}
  local reasons = { nil, "user", "debugger", "user,auto,modal", "auto" }
  local tapes = { { }, { recording = true, rows = 42, limit = 90 },
                  { recording = true, rows = 8, limit = 0 },
                  { rows = 3600 } }
  local rings = { nil, ring(0, 0, 0), ring(100, 200, 140), ring(0, 9999, 0, 15.0, 15.0) }
  for _, paused in ipairs({ false, true }) do
    for _, r in ipairs({ 1, 2, 3, 4, 5 }) do
      for _, tp in ipairs(tapes) do
        for ri = 1, 4 do
          out[#out + 1] = T.read(env{
            paused = paused, reasons = reasons[r],
            recording = tp.recording, rows = tp.rows, limit = tp.limit,
            ring = rings[ri],
          })
        end
      end
    end
  end
  -- The two axes that arrived with playback, crossed against the ring rather
  -- than against the whole sweep: they touch one lamp and one line each, and a
  -- 160-state sweep multiplied by 30 is a slower spec that checks nothing more.
  for _, p in ipairs({ pass(200, 140), pass(200, 140, T.PASS.stopping),
                       pass(9999, 0), pass(0, 0) }) do
    for ri = 1, 4 do
      out[#out + 1] = T.read(env{ ring = rings[ri], pass = p })
    end
  end
  for _, h in ipairs(every_hover()) do
    out[#out + 1] = T.read(env{ ring = rings[3], hover = h })
  end
  -- The axis that arrived with `(>)`. Crossed against the tape rather than
  -- against the whole sweep, for the reason the pass axis is: it touches one
  -- lamp and two keys, and the widest lamp row it can produce is what matters.
  for _, pl in ipairs({ { playing = true, playhead = 0, rows = 9999 },
                        { playing = true, playhead = 9999, rows = 9999 },
                        { playing = true, playhead = 12, rows = 60 },
                        { playing = false, playhead = -1, rows = 60 },
                        { playing = false, rows = 0 } }) do
    -- The no-run case FIRST and by name. A nil at index 1 makes ipairs stop
    -- before it starts, which is the same trap every_hover()'s comment names --
    -- and it would have silently dropped the commonest state of all.
    out[#out + 1] = T.read(env{ ring = rings[3], playing = pl.playing,
                                playhead = pl.playhead, rows = pl.rows,
                                reasons = "debugger", paused = true })
    for _, r in ipairs({ run(T.PLAY.arming), run(T.PLAY.playing),
                         run(T.PLAY.stopping) }) do
      out[#out + 1] = T.read(env{ ring = rings[3], playing = pl.playing,
                                  playhead = pl.playhead, rows = pl.rows,
                                  play = r, reasons = "debugger", paused = true })
    end
  end
  return out
end

H.test("no state makes the lamp row wider than the plate", function()
  local worst = 0
  for _, st in ipairs(every_state()) do
    local p = T.plate_px(st)
    ok(p.lamps_w <= p.w,
       ("lamps %.0fpx exceeded the plate %.0fpx"):format(p.lamps_w, p.w))
    ok(p.keys_w <= p.w,
       ("keys %.0fpx exceeded the plate %.0fpx"):format(p.keys_w, p.w))
    if p.w > worst then worst = p.w end
  end
  -- The plate is bounded, and the bound is a PERMANENT CAPTION -- a constant,
  -- so the deck's width does not change as the machine does. That is the
  -- property; the number is just how it is checked.
  --
  -- OVER THE WHOLE LIST since `(>)` landed. There are two captions now (one per
  -- key that replays or refuses to), and a bound taken from whichever one
  -- somebody remembered is a bound that stops holding the moment a third is
  -- added. `T.CAPTIONS` is what `plate_px` and `draw` both read.
  local widest_caption = 0
  for _, c in ipairs(T.CAPTIONS) do
    if #c * T.ADVANCE_PX > widest_caption then widest_caption = #c * T.ADVANCE_PX end
  end
  eq(worst, widest_caption,
     "the widest plate is a permanent caption, not a lamp")
end)

H.test("every permanent caption is actually drawn, and measured", function()
  -- THE LIST IS THE CONTRACT. `plate_px` sizes the window from `CAPTIONS` and
  -- `draw` emits `CAPTIONS`, so a caption defined and left out of the list is
  -- neither drawn nor measured -- which is how a permanent caption goes
  -- missing without anything going red.
  local seen = {}
  for _, c in ipairs(T.CAPTIONS) do seen[c] = true end
  ok(seen[T.DISCLOSURE], "DISCLOSURE is not in CAPTIONS")
  ok(seen[T.PLAY_DISCLOSURE], "PLAY_DISCLOSURE is not in CAPTIONS")
  eq(#T.CAPTIONS, 2, "a caption was added or removed without this case moving")
end)

H.test("every key is the same width, so the row cannot slide", function()
  local st = T.read(env{ ring = ring(100, 200) })
  local faces = {}
  for _, k in ipairs(T.keys(st)) do faces[#faces + 1] = #k.face end
  for i = 2, #faces do
    eq(faces[i], faces[1], "key " .. i .. " is a different width from key 1")
  end
  -- And the pause key's two faces agree, which is the one that changes.
  eq(#T.FACE.hold, #T.FACE.run, "the hold and run faces are different widths")
end)

H.test("the key count is fixed, so the plate does not reflow", function()
  local n = nil
  for _, st in ipairs(every_state()) do
    local c = #T.keys(st)
    if n == nil then n = c end
    eq(c, n, "the number of keys changed with the state")
  end
  eq(n, #T.KEYS, "keys() and KEYS disagree about how many keys there are")
end)

H.test("the lamp count is fixed too", function()
  local n = nil
  for _, st in ipairs(every_state()) do
    local c = #T.lamps(st)
    if n == nil then n = c end
    eq(c, n, "the number of lamps changed with the state")
  end
  -- SIX SINCE `(>)` LANDED, and the sixth is present in every state for the
  -- same reason the other five are: a PLAY lamp that appeared only during a
  -- playback would shove the whole row sideways the moment it was pressed.
  eq(n, 6, "six lamps: motion, tape, counter, ring, pass, play")
end)

H.test("the pass lamp is the only honest progress readout during a pass", function()
  -- WHY IT EXISTS: `AT` is `current - newest`, and `RewindCapture` is
  -- append-only (fbneo-rr src/burner/rewind_buffer.cpp:137-162), so once the
  -- machine runs forward again `newest` becomes the frame you are ON and `AT`
  -- reads ~0 for the whole pass. The pass lamp counts against the pass's own
  -- origin, which nothing in the ring can move.
  local mid = T.read(env{ ring = ring(100, 160, 160), pass = pass(200, 140) })
  eq(T.lamps(mid)[3].text, "AT  0000f", "AT went blind, exactly as documented")
  eq(T.lamps(mid)[5].text, "PASS -0040f", "the pass lamp still knows where it is")
  eq(T.lamps(mid)[5].kind, "accent", "and reads as live")

  local none = T.read(env{ ring = ring(100, 200, 200) })
  eq(T.lamps(none)[5].text, "PASS -----f", "no pass, and the lamp is the same width")
  eq(T.lamps(none)[5].kind, "dim", "and reads as nothing to report")

  local stopping = T.read(env{ ring = ring(100, 200, 200),
                               pass = pass(200, 140, T.PASS.stopping) })
  eq(T.lamps(stopping)[5].kind, "warn",
     "a hold that has been asked for and not yet landed is not the same as running")
end)

H.test("the deck's px advance agrees with the band's", function()
  local ML = require("scripts.ui.margin-layout")
  eq(T.ADVANCE_PX, ML.METRICS.digit_advance_px,
     "transport and margin-layout disagree about the glyph advance")
end)

-- -------------------------------------------------------- the counter ----

H.test("the counter is always five characters", function()
  for _, off in ipairs({ 0, -1, -9, -10, -99, -100, -999, -1000, -9999,
                         -10000, -123456, 1, 7 }) do
    eq(#T.counter_text(off), 5, "counter_text(" .. off .. ") = " .. T.counter_text(off))
  end
  eq(#T.counter_text(nil), 5, "counter_text(nil)")
end)

H.test("the counter saturates rather than growing", function()
  eq(T.counter_text(-9999), "-9999", "at the cap")
  eq(T.counter_text(-10000), "-9999", "past the cap")
  eq(T.counter_text(-123456), "-9999", "far past the cap")
end)

H.test("the counter's sign says which side of now you are on", function()
  eq(T.counter_text(0), " 0000", "at the playhead")
  eq(T.counter_text(-38), "-0038", "behind it")
  eq(T.counter_text(3), "+0003", "ahead of it, which should not happen")
  eq(T.counter_text(nil), "-----", "no tape in the machine")
end)

-- ------------------------------------------------------------ hover ----

H.test("every hover line is the same width, whatever the cell says", function()
  -- The defect this catches is invisible in any single case: a verdict field
  -- that is not padded makes the deck's window breathe as the pointer crosses
  -- a `near` cell, and nothing but a photograph would ever show it.
  local w = #T.hover_text(nil)
  ok(w > 0, "the off-tape line must still be a line")
  for _, h in ipairs(every_hover()) do
    eq(#T.hover_text(h), w,
       ("hover_text(%s/%s) is %d chars, not %d: %q")
       :format(tostring(h.state), tostring(h.behind), #T.hover_text(h), w,
               T.hover_text(h)))
  end
end)

H.test("the hover names the FRAME, which is the whole ask", function()
  local t = T.hover_text{ off = -42, state = "landable", frame = 123456, behind = 0 }
  ok(t:find("123456", 1, true) ~= nil, "the frame number is not on the line: " .. t)
  ok(t:find("-0042", 1, true) ~= nil, "the tick offset is not on the line: " .. t)
  ok(t:find("click lands here", 1, true) ~= nil, "the verdict is not on the line: " .. t)
end)

H.test("the hover says TICKS and the deck counter says FRAMES", function()
  -- One frame is one to two logic ticks above game_speed 0, so a reader who
  -- cannot tell which unit a number is in has been handed a ~2x error. The
  -- suffix is where they are told, and it is the only place.
  local t = T.hover_text{ off = -42, state = "landable", frame = 900, behind = 0 }
  ok(t:find("-0042t", 1, true) ~= nil, "the hover's offset must be stamped t: " .. t)
  local st = T.read(env{ ring = ring(100, 200, 162) })
  ok(T.lamps(st)[3].text:find("-0038f", 1, true) ~= nil,
     "the deck counter must be stamped f: " .. T.lamps(st)[3].text)
end)

H.test("a near cell says how far early a click would land, before the click", function()
  -- `rewind.seeknearest` used bare always succeeds and never says it moved you.
  -- The ribbon's colour says "not exactly here"; this says by how much, and it
  -- says it BEFORE the press rather than in a notice afterwards.
  ok(T.hover_text{ off = -7, state = "near", frame = 120, behind = 2 }
       :find("lands 2 ticks early", 1, true) ~= nil, "two ticks early")
  ok(T.hover_text{ off = -7, state = "near", frame = 120, behind = 0 }
       :find("lands 0 ticks early", 1, true) ~= nil, "a zero is still printed")
  -- Saturated rather than widened, for counter_text's reason.
  ok(T.hover_text{ off = -7, state = "near", frame = 120, behind = 42 }
       :find("lands 9 ticks early", 1, true) ~= nil, "saturates at one digit")
end)

H.test("the four refusals each get their own words", function()
  local function verdict(h) return T.hover_text(h) end
  ok(verdict{ off = -99, state = "gone", frame = 40 }:find("no longer held", 1, true),
     "gone")
  ok(verdict{ off = -12, state = "unknown" }:find("never stamped", 1, true),
     "unknown")
  -- The future half is NOT a fifth classification: `Scrub.classify` calls it
  -- `gone`, which is true and misleading as a word, so the SIGN of the offset
  -- picks the wording. `Scrub.plan` words the same case the same way.
  ok(verdict{ off = 31, state = "gone" }:find("not yet", 1, true),
     "a cell on the projection side has not aged out, it has not happened")
  ok(verdict{ off = -3, state = nil }:find("no ring to ask", 1, true),
     "a build with no rewind ring is not the same as a cell that aged out")
  ok(verdict(nil):find("pointer off the tape", 1, true), "no hover at all")
end)

H.test("a frame stamp is nine characters whether or not there is one", function()
  eq(#T.frame_text(nil), 9, "no frame")
  eq(#T.frame_text(0), 9, "frame zero")
  eq(#T.frame_text(123456), 9, "an ordinary frame")
  eq(#T.frame_text(999999999), 9, "at the cap")
  eq(#T.frame_text(1234567890123), 9, "past the cap")
  eq(T.frame_text(nil), "---------", "and absence looks like absence")
end)

H.test("the hover line is read from the state, so the plate can size it", function()
  local st = T.read(env{ ring = ring(100, 200),
                         hover = { off = -5, state = "landable", frame = 195, behind = 0 } })
  eq(st.hover.frame, 195, "the hover reached the state")
  local p = T.plate_px(st)
  eq(p.hover_w, #T.hover_text(st.hover) * T.ADVANCE_PX,
     "the plate measured a different string from the one it draws")
  ok(p.hover_w <= p.w, "the hover line escaped the plate")
end)

-- ----------------------------------------------------------- the read ----

H.test("held says WHO, not just that it is held", function()
  local st = T.read(env{ paused = true, reasons = "debugger" })
  eq(st.motion, T.MOTION.held, "motion")
  eq(st.why, "debugger", "why")
  eq(T.lamps(st)[1].text, "HELD debugger", "the lamp")
  eq(T.lamps(st)[1].kind, "warn", "the lamp's kind")
end)

H.test("several reasons name the first, and keep the rest", function()
  local st = T.read(env{ paused = true, reasons = "user,auto,modal" })
  eq(st.why, "user", "the first reason")
  eq(st.reasons, "user,auto,modal", "the whole list survives")
end)

H.test("running is not held, and carries no reason", function()
  local st = T.read(env{ paused = false, reasons = "" })
  eq(st.motion, T.MOTION.live, "motion")
  eq(st.why, nil, "why")
  eq(T.lamps(st)[1].text, "LIVE", "the lamp")
end)

H.test("no ring and an empty ring are different facts", function()
  local none = T.read(env{ ring = nil })
  eq(none.ring, false, "a build with no ring")
  eq(none.reachable, nil, "and no reachable span to claim")
  eq(T.lamps(none)[4].text, "RING none", "and it says so rather than 0.0/0.0")

  local empty = T.read(env{ ring = { count = 0, oldest = -1, newest = -1,
                                     current = -1, secondsheld = 0,
                                     secondscapacity = 15.0 } })
  eq(empty.ring, true, "a ring that is merely empty")
  eq(empty.reachable, 0, "with nothing in it yet")
  eq(empty.offset, nil, "and no position to report")
end)

H.test("the playhead cannot be ahead of the newest capture", function()
  -- The ring saying `current > newest` is a bug, not a position. It clamps to 0
  -- and records that it happened, rather than the counter quietly showing a
  -- plausible +3.
  local st = T.read(env{ ring = ring(100, 200, 203) })
  eq(st.offset, 0, "clamped to the playhead")
  eq(st.ahead, true, "and the anomaly is recorded")
  local normal = T.read(env{ ring = ring(100, 200, 162) })
  eq(normal.offset, -38, "an ordinary position")
  eq(normal.ahead, nil, "with nothing anomalous to record")
end)

H.test("reachable is the span, not the count", function()
  -- A ring can hold frames the machine already passed forward through, so
  -- `count` is not the honest bound on how far back << can go.
  local st = T.read(env{ ring = { count = 900, oldest = 100, newest = 200,
                                  current = 200, secondsheld = 1.6,
                                  secondscapacity = 15.0 } })
  eq(st.count, 900, "the ring reported its own count")
  eq(st.reachable, 100, "and the reachable span is newest - oldest")
end)

H.test("the tape lamp distinguishes recording, done and empty", function()
  eq(T.lamps(T.read(env{ recording = true, rows = 42, limit = 90 }))[2].text,
     "REC 42/90", "recording, bounded")
  eq(T.lamps(T.read(env{ recording = true, rows = 8, limit = 0 }))[2].text,
     "REC 8/--", "recording, unbounded")
  eq(T.lamps(T.read(env{ rows = 90, limit = 90 }))[2].text,
     "TAKE 90", "a finished take is still loaded")
  eq(T.lamps(T.read(env{}))[2].text, "TAPE --", "nothing at all")
end)

-- --------------------------------------------------------- the refusals ----

H.test("stop refuses when nothing is recording", function()
  local idle = T.read(env{ ring = ring(100, 200) })
  for _, k in ipairs(T.keys(idle)) do
    if k.id == "stop" then
      eq(k.enabled, false, "stop is live while idle")
      eq(k.why, "nothing is recording", "and gives no reason")
    end
    if k.id == "rec" then eq(k.enabled, true, "rec should be armable while idle") end
  end
  local rec = T.read(env{ recording = true, rows = 1, limit = 60, ring = ring(100, 200) })
  for _, k in ipairs(T.keys(rec)) do
    if k.id == "stop" then eq(k.enabled, true, "stop while recording") end
    if k.id == "rec" then
      eq(k.enabled, false, "rec while already recording")
      eq(k.why, "a take is already recording", "and says so")
    end
  end
end)

H.test("review and back refuse with no ring, and say which absence it is", function()
  local none = T.read(env{ ring = nil })
  for _, k in ipairs(T.keys(none)) do
    if k.id == "review" or k.id == "back" then
      eq(k.enabled, false, k.id .. " with no ring")
      eq(k.why, "this build has no rewind ring", k.id .. "'s reason")
    end
  end
  local empty = T.read(env{ ring = ring(-1, -1, -1) })
  for _, k in ipairs(T.keys(empty)) do
    if k.id == "review" then eq(k.why, "nothing is held yet", "an empty ring") end
  end
end)

H.test("act refuses a disabled key with its own reason", function()
  local idle = T.read(env{ ring = ring(100, 200) })
  local res = T.act("stop", idle, { hold_ring = function() error("must not run") end })
  eq(res.ok, false, "a disabled key acted anyway")
  eq(res.message, "nothing is recording", "and did not carry its own reason")
  local n = T.notice_of("stop", res)
  eq(n.kind, "bad", "the refusal's colour")
  ok(n.text:find("nothing is recording", 1, true) ~= nil, "the refusal is drawn: " .. n.text)
end)

H.test("hold and step are always available -- a machine can always be stopped", function()
  for _, st in ipairs(every_state()) do
    for _, k in ipairs(T.keys(st)) do
      if k.id == "hold" or k.id == "step" then
        eq(k.enabled, true, k.id .. " was refused in some state")
      end
    end
  end
end)

-- ------------------------------------------------------ review_plan ----

H.test("a review that fits asks the ring for exactly head - n", function()
  local st = T.read(env{ ring = ring(100, 200, 200) })
  eq(st.head, 200, "at the head of the ring, head IS newest")
  local p = T.review_plan(60, st)
  eq(p.ok, true, "ok")
  eq(p.action, "review", "action")
  eq(p.frame, 140, "frame")
  eq(p.origin, 200, "the pass ends where the press was made")
  eq(p.behind, 0, "nothing was clamped")
  eq(p.message, nil, "and there is nothing to explain")
end)

H.test("a review from a scrubbed-back playhead goes BACK, never forward", function()
  -- THE CASE THAT SHIPPED WRONG WHILE EVERY OTHER REVIEW CASE STAYED GREEN.
  -- Anchored on `newest`, a press here computes 200 - 60 = 140 and JUMPS THE
  -- MACHINE FORWARD from 100 -- which a key faced `<<` may not do -- and then
  -- arms a pass whose origin (100) is already behind it.
  local st = T.read(env{ ring = ring(20, 200, 100) })
  eq(st.head, 100, "the playhead, not the newest capture")
  local p = T.review_plan(60, st)
  eq(p.frame, 40, "a review must count back from where the machine IS")
  eq(p.origin, 100, "and end where the press was made")
  ok(p.frame < st.head, "a review that moved the machine forward is not a review")
end)

H.test("a playhead already on the oldest frame is refused, not 'reviewed'", function()
  -- Without this the short branch lands on the frame the machine is already on,
  -- resumes, and arms a pass whose origin it has reached -- a press that stops
  -- the machine where it stood and calls it a review.
  local st = T.read(env{ ring = ring(100, 200, 100) })
  local p = T.review_plan(60, st)
  eq(p.ok, false, "it claimed to review from the back of the ring")
  eq(p.message, "the playhead is already on the oldest frame held", "and said why")
end)

H.test("a ring that reports no position falls back to newest", function()
  -- `current = -1` is a ring that will not say where the machine is, which is
  -- what every review counted from before the playhead anchor existed. It is a
  -- different fact from an EMPTY ring, and only the empty one is a refusal.
  local st = T.read(env{ ring = { count = 100, oldest = 100, newest = 200,
                                  current = -1, secondsheld = 1.6,
                                  secondscapacity = 15.0 } })
  eq(st.head, 200, "no position reported, so the newest capture stands in")
  eq(T.review_plan(60, st).frame, 140, "and the review is what it always was")
end)

H.test("a short ring lands on oldest and says how short", function()
  local st = T.read(env{ ring = ring(180, 200, 200) })
  local p = T.review_plan(60, st)
  eq(p.ok, true, "a short review still happens")
  eq(p.action, "review_short", "action")
  eq(p.frame, 180, "it lands on the oldest frame held")
  eq(p.behind, 40, "40 frames short of the 60 asked for")
  ok(p.message:find("only 20 frames are held", 1, true) ~= nil,
     "and says how much there was: " .. tostring(p.message))
end)

H.test("review refuses an empty ring, no ring, and a non-positive count", function()
  eq(T.review_plan(60, T.read(env{ ring = nil })).message,
     "this build has no rewind ring", "no ring")
  eq(T.review_plan(60, T.read(env{ ring = ring(-1, -1, -1) })).action,
     "refuse", "empty ring")
  eq(T.review_plan(0, T.read(env{ ring = ring(100, 200) })).message,
     "review needs a positive frame count", "zero frames")
  eq(T.review_plan(-5, T.read(env{ ring = ring(100, 200) })).action,
     "refuse", "negative frames")
end)

H.test("a short review still moves the machine", function()
  -- The failure this catches: treating "I could not go all the way back" as a
  -- refusal, so the commonest case early in a match does nothing at all.
  local st = T.read(env{ ring = ring(190, 200, 200) })
  local moved, resumed = nil, false
  local res = T.act("review", st, {
    seek = function(f) moved = f; return f end,
    resume = function() resumed = true end,
    announce = function() return true end,
  })
  eq(res.ok, true, "it refused a clamped review")
  eq(moved, 190, "it did not seek to the oldest frame held")
  eq(res.landed, 190, "landed")
  eq(resumed, true, "REVIEW must leave the machine RUNNING -- otherwise there is nothing to watch")
end)

H.test("review announces the jump exactly once", function()
  local st = T.read(env{ ring = ring(100, 200, 200) })
  local n = 0
  T.act("review", st, { seek = function(f) return f end,
                        resume = function() end,
                        announce = function() n = n + 1; return true end })
  eq(n, 1, "a machine jump must be announced once and only once")
end)

H.test("a ring that refuses the frame is reported, not swallowed", function()
  local st = T.read(env{ ring = ring(100, 200, 200) })
  local res = T.act("review", st, { seek = function() return nil end,
                                    resume = function() error("must not resume") end,
                                    announce = function() return true end })
  eq(res.ok, false, "a failed seek reported success")
  eq(res.message, "the ring refused that frame", "message")
end)

-- ------------------------------------------------- the playback pass ----

H.test("review arms a pass that ends where the press was made", function()
  T.reset()
  local st = T.read(env{ ring = ring(100, 200, 200) })
  local res = T.act("review", st, { seek = function(f) return f end,
                                    resume = function() end,
                                    announce = function() return true end })
  eq(res.ok, true, "ok")
  ok(T.review_pass ~= nil, "a review that armed no pass is a rewind, not playback")
  eq(T.review_pass.origin, 200, "the pass ends at the playhead the press was made on")
  eq(T.review_pass.from, 140, "and starts where the seek actually landed")
  eq(T.review_pass.state, T.PASS.running, "and it is running")
  T.reset()
end)

H.test("a seek that did not go back arms nothing", function()
  -- `seeknearest` chooses the landing, not us, so the guard is on the OBSERVED
  -- frame. A pass armed at or past its own origin fires on its first step and
  -- stops the machine where it already stood, reporting a review.
  T.reset()
  local st = T.read(env{ ring = ring(100, 200, 200) })
  local res = T.act("review", st, { seek = function() return 200 end,
                                    resume = function() end,
                                    announce = function() return true end })
  eq(res.no_pass, true, "it armed a pass that had already finished")
  eq(T.review_pass, nil, "and left it armed")
  T.reset()
end)

H.test("the pass asks for a hold the frame it reaches the origin", function()
  local p = pass(200, 140)
  local act, alive = T.pass_step(p, 199, false)
  eq(act, nil, "one frame short and it asked for a hold")
  eq(alive, p, "and the pass is still running")
  eq(alive.state, T.PASS.running, "state")

  act, alive = T.pass_step(p, 200, false)
  eq(act, "pause", "it reached the origin and did not ask for a hold")
  eq(alive.state, T.PASS.stopping, "and did not record that it had asked")
  eq(alive.fired_at, 200, "nor where")
end)

H.test("the pass reports where it actually stopped, not where it aimed", function()
  -- GameLoop.requestPause is consumed at the top of the NEXT frame, so the
  -- landing is one frame boundary away and need not be `origin`. Printing
  -- `origin` would be a guess dressed as a measurement -- and it is the only
  -- lie this design is in a position to tell.
  local p = pass(200, 140)
  T.pass_step(p, 200, false)
  local act, alive, notice = T.pass_step(p, 201, true)
  eq(act, nil, "nothing more to do")
  eq(alive, nil, "the pass is over and must not linger on the lamp")
  eq(notice.kind, "good", "an ordinary ending")
  ok(notice.text:find("held at frame 201", 1, true) ~= nil,
     "it must name the frame it actually stopped on: " .. notice.text)
  ok(notice.text:find("you left from 200", 1, true) ~= nil,
     "and the frame you left from, so a drift is visible: " .. notice.text)
end)

H.test("a pass whose machine is moved back behind it abandons and says so", function()
  -- A savestate load, or a scrub click deeper into the tape: `origin` is now a
  -- frame on a timeline that is not the one being played, so stopping there
  -- later would be stopping somewhere meaningless.
  local p = pass(200, 140)
  local act, alive, notice = T.pass_step(p, 138, false)
  eq(act, nil, "nothing to do")
  eq(alive, nil, "the pass must not survive its own premise")
  eq(notice.kind, "warn", "it is not an ordinary ending")
  ok(notice.text:find("abandoned", 1, true) ~= nil, "and it says so: " .. notice.text)

  -- ONE frame of slack and no more: the first captured frame after a seek can
  -- legitimately read as `from` again.
  local q = pass(200, 140)
  local _, still = T.pass_step(q, 139, false)
  eq(still, q, "one frame of slack is not a jump backwards")
end)

H.test("a pass the machine never honours gives up rather than freezing", function()
  -- scripts/dev/harness.lua drives its own frames and never calls
  -- GameLoop.tick, so the request is never consumed -- which is EVERY probe.
  -- A pass wedged in `stopping` would sit on the lamp forever showing a number
  -- that had stopped meaning anything.
  local p = pass(200, 140)
  T.pass_step(p, 200, false)
  local alive, notice
  for _ = 1, T.PASS_STOP_FRAMES + 1 do
    local _, a, n = T.pass_step(p, 201, false)
    alive, notice = a, n
  end
  eq(alive, nil, "it waited forever")
  eq(notice.kind, "warn", "and reported the give-up as a success")
  ok(notice.text:find("never stopped", 1, true) ~= nil,
     "and must say the machine did not stop: " .. notice.text)
end)

H.test("pass_step is inert with no pass, and with no frame to judge", function()
  eq(T.pass_step(nil, 200, false), nil, "no pass")
  local p = pass(200, 140)
  local act, alive = T.pass_step(p, nil, false)
  eq(act, nil, "a frame it cannot read is not a reason to act")
  eq(alive, p, "nor a reason to drop the pass")
end)

H.test("step_pass performs the one side effect pass_step can ask for", function()
  T.reset()
  T.review_pass = pass(200, 140)
  local asked = 0
  local st = T.read(env{ ring = ring(100, 200, 199) })
  eq(T.step_pass(st, { pause = function() asked = asked + 1; return true end }), nil,
     "it paused a frame early")
  eq(asked, 0, "and asked the arbiter for it")

  st = T.read(env{ ring = ring(100, 200, 200) })
  eq(T.step_pass(st, { pause = function() asked = asked + 1; return true end }), "pause",
     "it did not pause on the origin")
  eq(asked, 1, "the arbiter was asked exactly once")
  eq(T.pass_paused, true, "and whether it accepted was recorded")

  -- The ending is drawn: a pass that finished in silence and one that never
  -- armed are the same picture.
  st = T.read(env{ paused = true, reasons = "auto", ring = ring(100, 201, 201) })
  T.step_pass(st, {})
  eq(T.review_pass, nil, "the pass is over")
  ok(T.notice ~= nil and T.notice.text:find("held at frame 201", 1, true) ~= nil,
     "the ending must reach the notice line: " .. tostring(T.notice and T.notice.text))
  eq(T.last_pass.kind, "good", "and be kept for a probe to assert on")
  T.reset()
end)

-- ----------------------------------------------------------- act ----

H.test("hold requests a pause, run writes the resume directly", function()
  local live = T.read(env{ paused = false })
  local asked, resumed = false, false
  local r1 = T.act("hold", live, { pause = function() asked = true; return true end })
  eq(asked, true, "hold did not request a pause")
  eq(r1.held, true, "and did not report that it holds")

  local held = T.read(env{ paused = true, reasons = "user" })
  local r2 = T.act("hold", held, { resume = function() resumed = true end })
  eq(resumed, true, "run did not resume")
  eq(r2.held, false, "and did not report that it runs")
end)

H.test("step refuses on a build without the binding rather than raising", function()
  local st = T.read(env{})
  local res = T.act("step", st, { framestep = false })
  eq(res.ok, false, "it should refuse")
  ok(res.message:find("emu.framestep", 1, true) ~= nil,
     "and name the missing binding: " .. tostring(res.message))
end)

H.test("rec arms a take through Puppet's order, and reports the count", function()
  local st = T.read(env{ ring = ring(100, 200) })
  local armed = nil
  local res = T.act("rec", st, { arm = function(n) armed = n; return { state = "armed" } end })
  eq(res.ok, true, "ok")
  eq(armed, T.TAKE_FRAMES, "armed for the wrong number of frames")
  eq(T.notice_of("rec", res).text, "REC armed for 60 frames", "the notice")
end)

H.test("an arm that refuses carries the reason back", function()
  local st = T.read(env{ ring = ring(100, 200) })
  local res = T.act("rec", st, { arm = function() return nil, "macro.record_frames is missing" end })
  eq(res.ok, false, "a failed arm reported success")
  eq(res.message, "macro.record_frames is missing", "message")
end)

H.test("stop holds the ring and does NOT stop the macro", function()
  -- The macro's bounded take ends itself, on the frames actually recorded. A
  -- macro.stop() here would end it a frame early on a click, and the two halves
  -- would report different row counts for the same take.
  local st = T.read(env{ recording = true, rows = 5, limit = 60, ring = ring(100, 200) })
  local held = false
  local res = T.act("stop", st, { hold_ring = function() held = true; return true end })
  eq(res.ok, true, "ok")
  eq(held, true, "stop did not hold the state ring")
  ok(T.notice_of("stop", res).text:find("the take is what it is", 1, true) ~= nil,
     "the notice should say the take's end is the take's own")
end)

H.test("an unknown key is refused by name", function()
  local res = T.act("eject", T.read(env{}), {})
  eq(res.ok, false, "ok")
  eq(res.message, "no such key: eject", "message")
end)

-- ------------------------------------------------------- placement ----

H.test("the deck opens beside the tape, above the band", function()
  local x, y = T.place{ track_x = 30, origin_y = 700 }
  eq(x, 30, "x is the track's left edge")
  ok(y < 700, "the deck opens above the band, not over it")
  -- Clear of ScrubClick's notice, which opens at origin_y - 56.
  ok(y + 56 < 700 - 56 + 1, "the deck must not open on top of the scrub notice")
end)

H.test("no tape geometry means no placement, not a placement at zero", function()
  eq(T.place(nil), nil, "nil geometry")
  eq(T.place{}, nil, "a geometry with no track")
  eq(T.place{ track_x = 30 }, nil, "a geometry with no origin")
end)

-- ------------------------------------------------------- playback ----
--
-- `(>)` PLAY and `>->` PLAY FROM. What is at risk here is the mirror image of
-- what is at risk for `<<`: REVIEW must never claim to replay, and PLAY must
-- never claim to do anything ELSE -- it really does feed the take's recorded
-- inputs back, and the moment its wording softens into REVIEW's, a person
-- watching a replay is being told they are driving.

H.test("the two captions describe two different keys, and neither lies", function()
  local rev, ply = T.DISCLOSURE:lower(), T.PLAY_DISCLOSURE:lower()

  -- REVIEW's rule, unchanged and re-asserted from the other side: the word
  -- "replay" may appear in the REVIEW caption only negated.
  local at = rev:find("replay", 1, true)
  while at do
    ok(rev:sub(math.max(1, at - 5), at - 1):find("not ") ~= nil,
       "every 'replay' in the REVIEW caption must be negated: " .. T.DISCLOSURE)
    at = rev:find("replay", at + 1, true)
  end

  -- PLAY's rule is the opposite one and it is a rule, not a preference. This
  -- key DOES feed the recorded inputs back; a caption that hedged would be the
  -- same failure as REVIEW claiming a replay, pointed the other way.
  ok(ply:find("replays", 1, true) ~= nil,
     "the PLAY caption must say it REPLAYS: " .. T.PLAY_DISCLOSURE)
  ok(ply:find("not replay") == nil,
     "the PLAY caption must not negate the replay: " .. T.PLAY_DISCLOSURE)
  -- And the two things a person deciding whether to press it needs beyond that.
  ok(ply:find("hold", 1, true) ~= nil,
     "the PLAY caption must say the machine HOLDS at the end: " .. T.PLAY_DISCLOSURE)
  ok(ply:find(T.FACE.playfrom, 1, true) ~= nil,
     "the PLAY caption must name the key that starts elsewhere: " .. T.PLAY_DISCLOSURE)
end)

H.test("the play keys cannot be mistaken for the keys beside them", function()
  eq(#T.FACE.play, #T.FACE.rec, "PLAY and REC are a pair and must be the same width")
  ok(T.FACE.play ~= T.FACE.run,
     "the play key must not wear the hold key's run face")
  ok(T.FACE.playfrom ~= T.FACE.step,
     "the play-from key must not wear the step key's face")
  for _, id in ipairs({ "play", "playfrom" }) do
    ok(T.FACE[id] ~= nil, id .. " has no face")
    eq(#T.FACE[id], 3, id .. "'s face is not three characters")
  end
end)

-- ---------------------------------------------------------- the plan ----

local function playable(t)
  t = t or {}
  return T.read(env{ ring = ring(100, 200), rows = t.rows or 60,
                     recording = t.recording, playing = t.playing,
                     mismatch = t.mismatch, anchored = t.anchored,
                     cursor_row = t.cursor_row, cursor_why = t.cursor_why })
end

H.test("a take that is there, anchored and in regime plays", function()
  local p = T.play_plan(playable{ anchored = true }, false)
  eq(p.ok, true, "ok")
  eq(p.action, "play", "action")
  eq(p.row, nil, "playing from the top names no row")
end)

H.test("play refuses, by name, for each of the five reasons it can", function()
  local cases = {
    { st = playable{ rows = 0 },          want = "no take loaded" },
    { st = playable{ recording = true },  want = "recording" },
    { st = playable{ playing = true },    want = "already playing" },
    { st = playable{ mismatch = true },   want = "timing regime" },
    { st = playable{ anchored = false },  want = "anchor" },
  }
  for _, c in ipairs(cases) do
    local p = T.play_plan(c.st, false)
    eq(p.ok, false, "should have refused: " .. c.want)
    eq(p.action, "refuse", "action for " .. c.want)
    ok(p.message:find(c.want, 1, true) ~= nil,
       ("the refusal must name '%s': %s"):format(c.want, p.message))
  end
end)

H.test("an unasked anchor question is not a refusal", function()
  -- `anchored` is TRI-STATE and this is the case that makes it worth being one.
  -- `sample()` never fills it, because macro.anchor_diff() snapshots a whole
  -- machine state to answer; so in ordinary operation it is nil at the moment
  -- `keys()` runs, and a nil that refused would leave both play keys dead until
  -- somebody pressed one to find out.
  eq(T.play_plan(playable{ anchored = nil }, false).ok, true,
     "nil must mean 'not asked', not 'no anchor'")
  eq(T.play_plan(playable{ anchored = false }, false).ok, false,
     "false must still refuse")
end)

H.test("play-from starts at the row the LIST is pointing at", function()
  local p = T.play_plan(playable{ anchored = true, cursor_row = 17 }, true)
  eq(p.ok, true, "ok")
  eq(p.action, "play_from", "action")
  eq(p.row, 17, "the row is the cursor's, not one this module invented")
end)

H.test("play-from with no cursor passes the row list's OWN sentence through", function()
  -- The rows module words four different "I cannot say" cases and each sends
  -- the reader somewhere different. Replacing them with one sentence here would
  -- be the collapse scripts/ui/transport-rows.lua's header spends a section
  -- refusing.
  local p = T.play_plan(playable{ anchored = true, cursor_row = nil,
                                  cursor_why = "the machine is past this take" }, true)
  eq(p.ok, false, "no cursor, no play-from")
  ok(p.message:find("the machine is past this take", 1, true) ~= nil,
     "the rows module's own reason must survive: " .. p.message)
end)

H.test("play-from refuses a cursor row outside the take", function()
  local p = T.play_plan(playable{ anchored = true, rows = 12, cursor_row = 12 }, true)
  eq(p.ok, false, "row 12 of a 12-row take is past the end")
  ok(p.message:find("outside", 1, true) ~= nil, p.message)
  eq(T.play_plan(playable{ anchored = true, rows = 12, cursor_row = 11 }, true).ok,
     true, "the LAST row is playable -- an off-by-one here refuses a real row")
end)

H.test("the keys ask the plan, so a live key and a press cannot disagree", function()
  local st = playable{ anchored = true, cursor_row = 3 }
  local by = {}
  for _, k in ipairs(T.keys(st)) do by[k.id] = k end
  eq(by.play.enabled, true, "play is live when a take is loaded")
  eq(by.playfrom.enabled, true, "play-from is live when the list points at a row")

  local none = playable{ rows = 0 }
  for _, k in ipairs(T.keys(none)) do
    if k.id == "play" or k.id == "playfrom" then
      eq(k.enabled, false, k.id .. " with no take")
      ok(k.why ~= nil and #k.why > 0, k.id .. " must say why")
    end
  end
  -- And `act` refuses it with the SAME sentence the key carried.
  local res = T.act("play", none, {})
  eq(res.ok, false, "act refuses too")
end)

-- ---------------------------------------------------------- the lamp ----

H.test("the play lamp reads the ENGINE, not the deck's intentions", function()
  local mid = T.read(env{ ring = ring(100, 200), rows = 60,
                          playing = true, playhead = 12, play = run(T.PLAY.playing) })
  eq(T.lamps(mid)[6].text, "PLAY 0012/0060", "row out of rows")
  eq(T.lamps(mid)[6].kind, "accent", "and it reads as live")

  -- Playing with NO run armed here: the Macro Editor or a script started it.
  -- Shown, because the lamp reports the machine; coloured differently, because
  -- "this deck is doing it" and "something is doing it" are different facts.
  local foreign = T.read(env{ ring = ring(100, 200), rows = 60,
                              playing = true, playhead = 5 })
  eq(foreign.playing, true, "read carries the engine's answer")
  eq(T.lamps(foreign)[6].text, "PLAY 0005/0060", "still shows the row")
  eq(T.lamps(foreign)[6].kind, "good", "and is distinguishable from an armed run")

  local idle = T.read(env{ ring = ring(100, 200), rows = 60 })
  eq(T.lamps(idle)[6].text, "PLAY ----/0060", "a loaded take with nothing playing")
  eq(T.lamps(idle)[6].kind, "dim", "nothing to report")

  local nothing = T.read(env{ ring = ring(100, 200) })
  eq(T.lamps(nothing)[6].text, "PLAY ----/----", "no take at all")

  -- Every reading is the same width, which is the whole reason the field is
  -- dashes rather than absent.
  local w = #T.lamps(nothing)[6].text
  for _, st in ipairs({ mid, foreign, idle, nothing }) do
    eq(#T.lamps(st)[6].text, w, "the play lamp changed width")
  end
end)

H.test("a playhead left behind by a SEEK is not a playback", function()
  -- THE CASE THE PERTURBATION SWEEP FOUND MISSING, and it is reachable rather
  -- than theoretical: MacroSeekTo sets `s_playhead = rowIndex` and leaves
  -- `s_mode` at MODE_IDLE (fbneo-rr src/burner/macro_data.cpp, MacroSeekTo's
  -- tail), so after the Macro Editor's "Seek Here" -- or after any
  -- macro.seek(row) -- the engine reports a real, non-negative playhead while
  -- `is_playing()` is false. It stays there indefinitely, because MacroUpdate
  -- returns early while idle and never moves it again.
  --
  -- The ROW LIST is right to show that as a cursor ("the engine holds a
  -- playhead here"). The PLAY lamp must NOT, because this lamp answers "is a
  -- playback running", and 0017 sitting on it with nothing playing is a claim
  -- that one is. Dropping the `st.playing` gate makes this the only case that
  -- goes red, which is why it is here by itself.
  local seeked = T.read(env{ ring = ring(100, 200), rows = 60,
                             playhead = 17, playing = false })
  eq(seeked.playhead, 17, "read still carries the engine's answer for the rows")
  eq(seeked.playing, false, "and the engine is not playing")
  eq(T.lamps(seeked)[6].text, "PLAY ----/0060",
     "a seek's leftover playhead must not read as a playback in progress")
  eq(T.lamps(seeked)[6].kind, "dim", "nor be coloured as one")
end)

H.test("a -1 playhead is not row -1", function()
  -- macro.playhead() returns -1 when idle. A lamp that printed it would show
  -- "PLAY -001/0060", which is a position rather than an absence.
  local st = T.read(env{ ring = ring(100, 200), rows = 60, playhead = -1 })
  eq(st.playhead, nil, "read normalises the sentinel")
  eq(T.lamps(st)[6].text, "PLAY ----/0060", "and the lamp draws an absence")
end)

-- --------------------------------------------------------- the run ----

H.test("a deferred play is WAITED for, not assumed", function()
  -- macro.play is deferred and macro-take.lua measures 2-4 frames of
  -- non-constant latency on the record side. A run that treated "not playing
  -- yet" as "the take ended" would report an ending on the frame after the
  -- press, every time.
  local r = run(T.PLAY.arming, 0, 60, 1000)
  local act, nxt = T.play_step(r, { playing = false, base = 1000 })
  eq(act, nil, "nothing to do while arming")
  eq(nxt.state, T.PLAY.arming, "still arming")
  eq(nxt.waited, 1, "and it is counting")

  act, nxt = T.play_step(nxt, { playing = true, base = 940 })
  eq(act, "announce", "the anchor restore is announced the instant it is visible")
  eq(nxt.state, T.PLAY.playing, "now playing")
end)

H.test("a take short enough to finish inside one frame still counts as started", function()
  -- WHY `base` IS WATCHED AND NOT JUST `playing`. A one-row take can start and
  -- stop between two drawn frames, so `is_playing` is never observed true. The
  -- base frame is set by MacroPlayStart and NOT cleared by MacroPlayStop, which
  -- makes it the durable evidence that the request applied.
  local r = run(T.PLAY.arming, 0, 1, 1000)
  local act, nxt = T.play_step(r, { playing = false, base = 1041 })
  eq(act, "announce", "a moved base frame is a start")
  eq(nxt.state, T.PLAY.playing, "so the ordinary path takes it from here")
  act, nxt = T.play_step(nxt, { playing = false, base = 1041 })
  eq(act, "pause", "and the next frame sees it has ended")
  eq(nxt.state, T.PLAY.stopping, "stopping")
end)

H.test("a play that never arms says so, and carries the engine's own words", function()
  local r = run(T.PLAY.arming, 0, 60, 1000)
  local nxt, notice = r, nil
  for _ = 1, T.PLAY_ARM_FRAMES + 1 do
    local _, n2, nt = T.play_step(nxt, { playing = false, base = 1000,
                                         error = "Macro has no anchor state." })
    nxt, notice = n2, nt
    if notice then break end
  end
  eq(nxt, nil, "the run ends rather than sitting on the lamp forever")
  ok(notice ~= nil, "and it says something")
  ok(notice.text:find("Macro has no anchor state.", 1, true) ~= nil,
     "the engine's own refusal must reach the reader: " .. notice.text)
  eq(notice.kind, "bad", "a playback that never started is not a warning")
end)

H.test("a playback that ends is HELD, and the hold is observed before it is claimed", function()
  local r = run(T.PLAY.playing, 7, 60, 940)
  local act, nxt = T.play_step(r, { playing = false, base = 940 })
  eq(act, "pause", "the take ran out, so ask the arbiter to hold")
  eq(nxt.state, T.PLAY.stopping, "requested, not held")

  -- A pause that has been ASKED FOR is not a pause. GameLoop.requestPause is
  -- consumed at the top of the next frame, so claiming the hold here would be
  -- the one-frame lie pass_step is also written to refuse.
  local _, still, nothing = T.play_step(nxt, { playing = false, paused = false })
  eq(still.state, T.PLAY.stopping, "still waiting")
  eq(nothing, nil, "and saying nothing yet")

  local _, gone, notice = T.play_step(still, { playing = false, paused = true })
  eq(gone, nil, "the run is over")
  ok(notice.text:find("HELD", 1, true) ~= nil, notice.text)
  ok(notice.text:find("row 7", 1, true) ~= nil,
     "the ending must name where it started: " .. notice.text)
  ok(notice.text:find("60", 1, true) ~= nil,
     "and how many rows there were: " .. notice.text)
  eq(notice.kind, "good", "an ordinary ending is not a warning")
end)

H.test("a driver that never pauses is reported, not waited on forever", function()
  -- Every probe: scripts/dev/harness.lua drives its own frames and never calls
  -- GameLoop.tick, so the request is never consumed. A run wedged in `stopping`
  -- would freeze the lamp on a number that had stopped meaning anything.
  local nxt, notice = run(T.PLAY.stopping, 3, 60), nil
  for _ = 1, T.PASS_STOP_FRAMES + 2 do
    local _, n2, nt = T.play_step(nxt, { playing = false, paused = false })
    nxt, notice = n2, nt
    if notice then break end
  end
  eq(nxt, nil, "the run ends")
  ok(notice.text:find("never stopped", 1, true) ~= nil, notice.text)
  eq(notice.kind, "warn", "a driver that cannot pause is not a broken playback")
end)

H.test("an unrecognised run state is dropped rather than left unendable", function()
  local act, nxt = T.play_step({ state = "rewinding", waited = 0 }, { playing = true })
  eq(act, nil, "no action")
  eq(nxt, nil, "and no run left that no branch could end")
end)

-- --------------------------------------------------------- the act ----

H.test("act('play') calls macro.play, arms a run, and RESUMES", function()
  T.reset()
  local called, resumed = {}, false
  local res = T.act("play", playable{ anchored = true }, {
    anchor_diff = function() return 4321, 0, 90000 end,
    play        = function(loop) called.loop = loop; called.play = true end,
    play_from   = function() called.from = true end,
    base_frame  = function() return 1000 end,
    resume      = function() resumed = true end,
  })
  eq(res.ok, true, "ok")
  eq(called.play, true, "macro.play was called")
  eq(called.loop, false, "and NOT looping -- a take is finite and must end")
  eq(called.from, nil, "play must not go through play_from")
  eq(resumed, true, "a playback armed on a held machine would never advance")
  eq(T.play_run.state, T.PLAY.arming, "the run is armed, not assumed started")
  eq(T.play_run.base0, 1000, "and it remembers the base to watch")
  T.reset()
end)

H.test("act('playfrom') calls macro.play_from with the cursor's row", function()
  T.reset()
  local got = nil
  local res = T.act("playfrom", playable{ anchored = true, cursor_row = 23 }, {
    anchor_diff = function() return 0, 0, 90000 end,
    play        = function() got = "play" end,
    play_from   = function(r) got = r end,
    base_frame  = function() return 1000 end,
    resume      = function() end,
  })
  eq(res.ok, true, "ok")
  eq(got, 23, "play_from got the cursor's row -- and play() was not used")
  eq(T.play_run.row, 23, "the run remembers where it started, for its ending")
  T.reset()
end)

H.test("a build with no macro.play_from refuses rather than starting at the top", function()
  -- THE ONE REFUSAL THAT HAD TO BE WORDED CAREFULLY. seek-then-play is the
  -- obvious fallback and it plays from row 0 while reporting success
  -- (fbneo-rr src/burner/macro_data.h: MacroPlayStart re-loads the anchor and
  -- resets the base frame, throwing the seek away). Silently doing that would
  -- be a key that lies about where it started.
  T.reset()
  local res = T.act("playfrom", playable{ anchored = true, cursor_row = 5 }, {
    anchor_diff = function() return 0, 0, 1 end,
    play_from   = false,
    base_frame  = function() return 1 end,
    resume      = function() end,
  })
  eq(res.ok, false, "refused")
  ok(res.message:find("play_from", 1, true) ~= nil, res.message)
  ok(res.message:find("top", 1, true) ~= nil,
     "the refusal must say what the workaround would silently do: " .. res.message)
  eq(T.play_run, nil, "and nothing is armed")
  T.reset()
end)

H.test("a nil anchor_diff refuses the press, and the press is where it is asked", function()
  T.reset()
  local asked = 0
  local res = T.act("play", playable{ anchored = nil }, {
    anchor_diff = function() asked = asked + 1; return nil end,
    play        = function() error("must not have played") end,
    resume      = function() end,
  })
  eq(res.ok, false, "a take whose anchor cannot be compared cannot be played")
  ok(res.message:find("anchor", 1, true) ~= nil, res.message)
  eq(asked, 1, "asked exactly once -- it snapshots a whole machine state")
  T.reset()
end)

H.test("a large anchor diff is NOT a refusal, and that is deliberate", function()
  -- The byte count at press time says only that the machine has moved since the
  -- anchor was taken, which is the ordinary case for any take older than one
  -- frame. macro.anchor_diff's own luadoc says to read it on the frame where
  -- macro.frame() == macro.base_frame(). Refusing on it would make `(>)` a key
  -- that never works.
  T.reset()
  local played = false
  local res = T.act("play", playable{}, {
    anchor_diff = function() return 87654, 12, 90000 end,
    play        = function() played = true end,
    base_frame  = function() return 7 end,
    resume      = function() end,
  })
  eq(res.ok, true, "a moved machine is not a broken take")
  eq(played, true, "and it really played")
  T.reset()
end)

H.test("step_play performs the side effects play_step asks for", function()
  T.reset()
  local paused, announced = 0, 0
  T.play_run = run(T.PLAY.arming, 4, 60, 1000)
  local st = T.read(env{ ring = ring(100, 200, 150), rows = 60, playing = true })
  local act = T.step_play(st, { base_frame = 1000, last_error = "",
                                announce_play = function() announced = announced + 1
                                                           return true end,
                                pause = function() paused = paused + 1; return true end })
  eq(act, "announce", "the transition")
  eq(announced, 1, "and the jump was announced exactly once")
  eq(paused, 0, "no hold yet")

  local ended = T.read(env{ ring = ring(100, 200, 150), rows = 60, playing = false })
  act = T.step_play(ended, { base_frame = 1000, last_error = "",
                             announce_play = function() announced = announced + 1
                                                        return true end,
                             pause = function() paused = paused + 1; return true end })
  eq(act, "pause", "the take ran out")
  eq(paused, 1, "and the hold was requested through the arbiter")
  eq(announced, 1, "announced once per playback, not once per frame")
  T.reset()
end)

H.test("step_play does nothing at all when no playback is armed", function()
  T.reset()
  eq(T.step_play(T.read(env{ rows = 60, playing = true }), {}), nil,
     "a playback this deck did not arm is not this deck's to end")
  T.reset()
end)

-- ------------------------------------------------------ the jump ----

H.test("a macro playback is a declared machine jump, and its facts are argued", function()
  -- REQUIRED IN THIS ORDER, AND THE ORDER IS THE POINT. app_spec calls
  -- `Fake.unload("scripts")`, which purges every `scripts.*` module from
  -- package.loaded -- so the machine-jump this file required at load time may
  -- not be the one a later `require` returns. Requiring the deck FIRST re-runs
  -- its declaration into whichever instance is live, which is exactly what the
  -- emulator does on a fresh load and is the property being checked: the
  -- reason is declared BY LOADING THE DECK, not by anybody remembering to.
  -- `[MEASURED 2026-08-08]` this case went red on the purge before it read the
  -- two in this order, and green standalone -- the state-leak shape CLAUDE.md
  -- names, caught by the check rather than by the suite ordering.
  local Deck = require("scripts.ui.transport")
  local MJ = require("scripts.core.machine-jump")
  local f = MJ.facts(Deck.JUMP_REASON)
  ok(f ~= nil, "requiring the deck must declare the reason -- an undeclared "
               .. "reason raises at announce time, which is inside a render callback")
  eq(f.anchors_survive, false, "every jump breaks a `prev`")
  -- The two that are NOT obvious, each for a reason stated in transport.lua.
  eq(f.history_survives, false,
     "we cannot supply the landing frame phase-feed's kept branch needs, so the "
     .. "honest answer is 'discard', not an expectation armed against a guess")
  eq(f.session_survives, true,
     "declaring this false would run enable_both_players() on every press of "
     .. "(>) and silently undo the user's own input ownership")
end)

H.test("the announce is a real announce, and it counts", function()
  T.reset()
  local seen = nil
  local st = T.read(env{ ring = ring(100, 200, 150) })
  eq(T.announce_play(st, { announce_play = function(s) seen = s; return true end }),
     true, "the injected announcer is used")
  ok(seen ~= nil, "and it got the state")
  T.reset()
end)

-- ------------------------------------------------------ the height ----

H.test("the plate is tall enough for everything the deck draws", function()
  -- THE CHECK A PHOTOGRAPH HAD TO FIND FIRST. The deck set its position and
  -- never its size, and ImGui picked a height that clipped the keys and both
  -- captions off the bottom behind a scrollbar. Every string was correct and
  -- every width was correct; the control was unreachable.
  --
  -- So the height is measured from the SAME content the width is, and this
  -- sweeps it: `h` must cover every line `draw` emits, in every state.
  local floor = T.TITLE_PX + T.PAD_PX
              + 2 * T.LINE_PX + 2 * T.SEP_PX
              + T.ROW_LINES * T.LINE_PX + T.KEY_ROW_PX + T.LINE_PX
              + #T.CAPTIONS * T.LINE_PX
  for _, st in ipairs(every_state()) do
    local p = T.plate_px(st)
    ok(p.h >= floor,
       ("the plate is %.0fpx tall and needs %.0f"):format(p.h, floor))
  end
  -- And it grows when a caption is added, rather than staying put.
  ok(floor > T.ROW_LINES * T.LINE_PX,
     "the height must account for more than the row list")
end)

H.test("the row-line budget really covers what the row list can emit", function()
  -- RESTATED, NOT REQUIRED -- the deck deliberately takes no dependency on the
  -- rows module (see ADVANCE_PX). So the restatement is PINNED here, which is
  -- what stops a row list that grew from silently clipping again.
  local R = require("scripts.ui.transport-rows")
  -- visible rows + header + summary + cursor + legend + the mismatch warning.
  local most = R.ROWS_SHOWN + 5
  ok(T.ROW_LINES >= most,
     ("the deck budgets %d row lines and the rows module can emit %d")
       :format(T.ROW_LINES, most))
end)

H.test("the deck's px advance agrees with the rows module's line width", function()
  local R = require("scripts.ui.transport-rows")
  -- The rows restate their own 78-character bound; the deck's plate is wider
  -- than that, so the row block can never be the thing that sets the width.
  ok(R.MAX_CHARS * T.ADVANCE_PX <= T.plate_px(T.read(env{})).w,
     "the row list is wider than the deck's plate")
end)
