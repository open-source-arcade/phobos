--[[
  THE TAPE DECK -- a transport for the phase tape.

  The vocabulary was already here and it was chosen deliberately: the thing is
  a TAPE, it has a PLAYHEAD, you SCRUB it, and the scrub ribbon's landable state
  draws as a RAIL. A deck transport is the coherent extension of that, not a
  metaphor invented for this file.

  Six keys, and each one is a primitive that already existed with nobody calling
  it:

      |<   step the playhead back one captured frame   rewind.step(-1)
      ||   hold / run                                  GameLoop.requestPause /
       >                                               config.emulation.paused
      >|   advance the machine one frame, land held    emu.framestep()
     (o)   arm a bounded take                          Puppet.arm(n)
      []   stop the take's capture                     Puppet.hold_ring()
      <<   REVIEW: play the last N frames             rewind.seeknearest, then
           back and HOLD where you left               GameLoop.requestPause

  ---------------------------------------------------------------------------
  WHAT PLAYBACK MEANS HERE, AND THE READING OF IT THAT IS BLOCKED.
  ---------------------------------------------------------------------------

  There is NO REPLAY in the rewind surface. Every binding on `rewind.*` is
  state: `seek` restores a machine snapshot and the game continues LIVE from
  that instant. Nothing feeds the inputs back.

  So "play the last N frames back" is two different features wearing one name:

    rewind-and-WATCH-TO-A-STOP
                        seek back N, run, and HOLD again the moment the playhead
                        reaches the frame you pressed the key on. What this deck
                        does. The outcome will NOT match what happened, because
                        live input (or the dummy) drives instead of the recorded
                        inputs -- but the STRETCH is exactly the one you asked
                        for, it ends by itself, and it leaves the machine held so
                        you can look at where it got to.
    rewind-and-REPLAY   seek back N and feed the recorded inputs until caught
                        up. NOT BUILT AND DELIBERATELY NOT BUILT --
                        scripts/hooks/register-before.lua:132 makes MacroLua
                        playback mutually exclusive with every dummy trainer by
                        if/else, and a third writer of the pad cannot be
                        expressed there. That is fbneo-rr/TODO.md's `input
                        arbitration` thread, which defers to .planning/ROADMAP.md's
                        eight evidence-first phases.

  THE BOUNDED PASS NEEDS NO ARBITER, AND THAT IS WHY IT IS THE ONE THAT GOT
  BUILT. Nothing in it writes the pad: it seeks, it resumes, it watches a frame
  counter, and it asks the pause arbiter to stop. That is the same argument
  scrub-live.lua's pause-on-scrub makes from the other end -- a design that
  STOPS the machine rather than feeding it never becomes a writer of the pad at
  all, so the whole feature stays inside the scope that was already cleared.

  A key labelled REPLAY that silently produces a DIFFERENT outcome is the worst
  lie a training tool can tell, because the tool's whole product is "you can
  trust what you just saw". So the key is `<<` and its name is REVIEW -- which
  is also, exactly, what the button is called on a cassette deck: rewind while
  playing. `Transport.DISCLOSURE` is drawn under the keys PERMANENTLY, for the
  reason the scrub ribbon's key is permanent (scripts/ui/margin.lua): a caption
  that comes and goes is a caption that is absent when it matters. IT CHANGED
  WHEN THE PASS LANDED, and it had to: the old wording ("rewinds and runs LIVE")
  stopped being the whole truth the moment the deck started stopping itself, and
  a permanent caption that is stale is worse than one that is missing. The spec
  case that guards it was tightened rather than deleted -- it still refuses any
  un-negated "replay" AND now also requires the caption to say that the pass
  holds.

  ---------------------------------------------------------------------------
  THE PASS ANCHORS ON THE PLAYHEAD, NOT ON THE RING'S NEWEST FRAME.
  ---------------------------------------------------------------------------

  `review_plan` used to compute `newest - n`, which is the same thing as long as
  the machine sits at the head of the ring -- and the wrong thing the moment it
  does not. After a scrub back to frame 100 with `newest` at 200, a
  `newest`-anchored review JUMPS THE MACHINE FORWARD to 140, which is not
  something a key faced `<<` may do. Worse, a pass that then ran to "where you
  left" would have nothing to run: you left from 100 and you are now at 140.

  So the anchor is `st.head` -- the playhead, clamped by `read` -- and the pass
  ends there. Pressing `<<` twice walks back a second at a time, which is what a
  review key on a deck does. At the head of the ring, which is the ordinary
  case, `head == newest` and the arithmetic is what it always was.

  `[MEASURED 2026-08-08, from fbneo-rr/src/burner/rewind_buffer.cpp:137-162]`
  THE `AT` COUNTER GOES BLIND DURING A PASS, and the PASS lamp exists because of
  it. `RewindCapture` is append-only and does not truncate on a seek, so once
  the machine is running forward again it writes the re-advanced frames at the
  head and `RewindNewestFrame()` becomes the frame you are ON. `AT` is
  `current - newest`, so it reads ~0 for the whole pass and says nothing about
  how far through it you are. The PASS lamp counts against the pass's own
  origin, which is a number the ring cannot invalidate.

  ---------------------------------------------------------------------------
  WHERE THE HOVER READOUT COMES FROM, AND WHY IT IS DRAWN HERE.
  ---------------------------------------------------------------------------

  `scripts/ui/scrub-click.lua` publishes `ScrubClick.hover` -- the tick offset
  under the pointer plus that cell's verdict, from the same hit-test the click
  path uses and the same `Scrub.classify` the ribbon is drawn from. This file
  turns it into a fixed-width line and puts it on the plate. ONE FACT, ONE
  WRITER: the geometry and the verdict belong to the click path, the wording and
  the width belong to the deck.

  The ordering is not luck. scripts/hooks/register-start.lua:162 passes
  `scrubClickModule.frame` to `Transport.attach`, which calls it FIRST inside the
  single `imgui.register` slot -- so the hover is written and read inside one
  drawn frame and the readout never lags the pointer.

  IT IS ON THE PLATE RATHER THAN AT THE POINTER, and that is a limit rather than
  a preference. There is no tooltip on the Lua imgui surface (fbneo-rr
  src/burner/lua/lua_imgui.cpp:482-502 registers 22 functions and neither
  `SetTooltip` nor `BeginTooltip` is among them), and no window flags either --
  so a readout that followed the pointer would be a titled, opaque, movable
  window sitting on top of the very tape it describes. The deck already floats
  beside the band, already reads facts it does not own, and covers nothing.
  `[OPEN]` a real tooltip needs `imgui.SetTooltip` bound in C++, which is a
  shared surface and a separate change.

  ---------------------------------------------------------------------------
  A PAUSED MACHINE IS THE NORMAL STATE, NOT AN ERROR.
  ---------------------------------------------------------------------------

  scripts/state/scrub-live.lua now pauses on every scrub, on the user's own
  redesign ("it should be seamless when i rewind, the player shouldn't be able
  to input new inputs at first"). Its header carries the `[OPEN]` this file
  closes:

      "A paused emulator with nothing on screen saying why reads as a hang;
       the readout belongs on the phase strip beside the playhead and is NOT
       built."

  The HELD lamp is that readout. It does not say "paused", it says WHO paused
  it -- `config.emulation.pausereasons` publishes the arbiter's own reason bits
  ("user", "auto", "modal", "step", "debugger", "gdb", fbneo-rr
  src/burner/win32/burner_win32.h:279-284), and "you paused it", "a dialog is
  up" and "the debugger stopped it" need three different responses from the
  reader. `[MEASURED 2026-08-08]` no file in phobos read either
  `config.emulation.paused` or `.pausereasons` before this one.

  ---------------------------------------------------------------------------
  ONE FACT, ONE WRITER -- WHICH IS WHY THIS DECK OWNS NO STATE.
  ---------------------------------------------------------------------------

  Every lamp is a READ of something that already has exactly one owner:

    held / why      the pause arbiter        config.emulation.paused / .pausereasons
    recording       the macro engine         macro.is_recording / row_count /
                                             record_limit / record_remaining
    playhead        the rewind ring          rewind.current / newest / oldest
    ring depth      the rewind ring          rewind.secondsheld / secondscapacity

  `read()` is the only place those are joined and it is PURE -- it takes the
  readings as a table. `sample()` is the thin part that touches the emulator.
  A deck that cached "am I recording" would be a second copy of a fact the
  engine already publishes, and the first time they disagreed the deck would be
  the liar.

  ---------------------------------------------------------------------------
  FRAMES, NOT TICKS, AND THE UNITS ARE NOT INTERCHANGEABLE.
  ---------------------------------------------------------------------------

  The tape's cells are TICK offsets and the ring is keyed by FRAMES
  (`emu.frame_confirmed()`), and above game_speed 0 one frame computes one to
  two ticks. `scripts/state/scrub.lua` answers "can the machine be put back on
  this TICK" and needs the tape's cells to do it. This deck answers "put the
  machine back N FRAMES" and asks the ring directly -- a different question in a
  different unit, which is why `review_plan` is not a second copy of
  `Scrub.plan` and must never become one. The user said frames; the deck counts
  frames; the counter is stamped `f`.

  ---------------------------------------------------------------------------
  PURE WHERE IT CAN BE.
  ---------------------------------------------------------------------------

  `read`, `lamps`, `keys`, `counter_text`, `frame_text`, `hover_text`,
  `review_plan`, `pass_step`, `plate_px` and `notice_of` take plain tables and
  return plain tables, so the wording and the width are specced offline against
  literals -- the PhaseStrip.advantage_text discipline, which caught
  `ADV P2 ~-99` at 121px on a 117px surface before a pixel was drawn.
  `sample`, `act`, `step_pass` and `frame` are the thin parts that touch the
  emulator, and each is a handful of lines wrapped around one of the above.
    -> scripts/tests/transport_spec.lua
]]

local Transport = {}

-- ---------------------------------------------------------------------
-- Vocabulary
-- ---------------------------------------------------------------------

-- The deck's two motions. NOT three: "stepping" is not a motion, it is an
-- action that ends in `held`, and a third value would be a state nothing can
-- observe -- the arbiter is already back to `held` by the time anything reads.
Transport.MOTION = { live = "live", held = "held" }

-- What the tape is doing. `done` is a take that finished and is still loaded:
-- distinguishable from `idle` because `macro.record_limit()` is retained after
-- the stop, which is the whole reason that binding keeps its value.
Transport.TAPE = { idle = "idle", rec = "rec", done = "done" }

-- Every key, in deck order, left to right. The ids are what `act` dispatches
-- on, so a face can be restyled without touching a single call site.
Transport.KEYS = { "back", "hold", "step", "rec", "stop", "review" }

-- The faces. THREE CHARACTERS EACH, and that is a constraint rather than a
-- coincidence: `plate_px` sizes every key to the same width from this table, so
-- a deck whose keys were different widths would move under the pointer as the
-- state changed. The pause key is the only one that changes face, and both of
-- its faces are three characters for exactly that reason.
--
-- ASCII, AND NOT BECAUSE ASCII IS PRETTIER. The shell draws with M+ 1p Regular
-- through ImGui's baked font atlas, and a glyph outside the baked ranges draws
-- as a blank or a box -- so a deck faced in U+25B6 / U+25A0 / U+25CF would be
-- correct in the arithmetic and invisible in pixels, which is the exact failure
-- CLAUDE.md's "anything DRAWN needs a probe AND a photograph" row exists for.
-- `[OPEN]` no photograph has confirmed the atlas either way; ASCII cannot lose.
Transport.FACE = {
  back   = "|< ",
  hold   = "|| ",      -- shown while the machine is LIVE: press to hold
  run    = " > ",      -- shown while the machine is HELD: press to run
  step   = " >|",
  rec    = "(o)",
  stop   = "[ ]",
  review = "<< ",
}

-- The permanent caption. See the header: it is the whole reason the key is
-- called REVIEW, and a caption that appeared only after a press would be absent
-- at the moment someone decided what the key meant.
--
-- IT SAYS THREE THINGS AND ALL THREE ARE LOAD-BEARING: the pass runs LIVE (you
-- drive), it HOLDS by itself at the end, and the recorded inputs are NOT
-- replayed. Drop any one and the caption starts describing a feature this deck
-- does not have.
Transport.DISCLOSURE =
  "<< REVIEW plays back LIVE and HOLDS where you left -- you drive; inputs are NOT replayed"

-- How far back `<<` goes, in FRAMES. 60 is one second of emulated time at
-- 60fps and comfortably inside the ring's ~15s, so the default press always has
-- somewhere to land; `review_plan` clamps and SAYS SO when it does not.
Transport.REVIEW_FRAMES = 60

-- THE PASS: what `<<` arms, and the three states it can be in.
--
--   running    seeked back, the machine is live, and the deck is watching the
--              playhead climb toward `origin`
--   stopping   the playhead reached `origin` and a pause has been REQUESTED.
--              Not the same as held: GameLoop.requestPause is consumed at the
--              top of the next frame, so there is a boundary to wait for, and
--              collapsing the two would report a stop that has not happened.
--   (ended)    the pass is gone. `nil`, not a fourth name -- a finished pass
--              that lingered would keep a stale origin on the lamp.
Transport.PASS = { running = "running", stopping = "stopping" }

-- How many drawn frames `stopping` waits for the machine to actually stop
-- before giving up and SAYING it could not see the stop. A driver that never
-- calls `GameLoop.tick` never consumes the request -- scripts/dev/harness.lua
-- drives its own frames, which is exactly the case a probe runs in -- and a
-- pass wedged in `stopping` forever would freeze the lamp at a plausible
-- number. 120 frames is ~2s at 60fps: far longer than one frame boundary and
-- short enough that a probe does not have to wait it out.
Transport.PASS_STOP_FRAMES = 120

-- How many frames `(o)` arms a take for. Deliberately the same number as
-- MacroTake.PRESETS' first row rather than a new one -- two defaults for "how
-- long is a take" would drift, and the take model is the owner.
Transport.TAKE_FRAMES = 60

-- The legend's own colour vocabulary, so a lamp's colour decision lives with
-- its wording rather than in the drawing. Mirrors ScrubClick.NOTICE_COLOUR's
-- three and adds the two the band's ChipColour already has, because a deck has
-- a dim state ("nothing to report") that a notice does not.
Transport.COLOUR = {
  good   = { 115, 217, 115 },
  warn   = { 255, 196,  64 },
  bad    = { 242, 115, 102 },
  accent = {  98, 184, 213 },
  dim    = { 130, 130, 138 },
}

-- ---------------------------------------------------------------------
-- Reading the machine
-- ---------------------------------------------------------------------

local function num(v, d)
  if type(v) == "number" then return v end
  return d
end

--[[
  read(env) -> state

  PURE. `env` is one instant's worth of readings, in the shape `sample()`
  produces:

    paused     boolean          config.emulation.paused
    reasons    string           config.emulation.pausereasons, comma-separated
    recording  boolean          macro.is_recording()
    rows       number           macro.row_count()
    limit      number           macro.record_limit()  -- 0 when unbounded
    ring       table or nil     { count, oldest, newest, current,
                                  secondsheld, secondscapacity }

  EVERY FIELD AT ONE INSTANT, for the reason Puppet.observe gives: these are
  joined against each other, and readings taken a frame apart manufacture
  exactly the disagreement the deck exists to report.

  `ring = nil` is "this build has no rewind ring", which is a different fact
  from an EMPTY ring and the two must not collapse: an empty ring can be filled
  by playing, and a missing one cannot. `offset` is nil for both, and
  `reachable` is nil only for the missing one.
]]
function Transport.read(env)
  env = env or {}
  local st = {}

  st.motion = env.paused and Transport.MOTION.held or Transport.MOTION.live
  -- The FIRST reason only. `pausereasons` is a comma-separated list because
  -- several bits can be set at once, and a lamp that printed all of them would
  -- change width -- but the first one is the one that answers "why is nothing
  -- happening", and `reasons` is carried through whole for anything that wants
  -- the rest.
  st.reasons = (type(env.reasons) == "string" and env.reasons ~= "") and env.reasons or nil
  st.why = st.reasons and st.reasons:match("^([^,]+)") or nil

  st.rows  = num(env.rows, 0)
  st.limit = num(env.limit, 0)
  if env.recording then
    st.tape = Transport.TAPE.rec
  elseif st.rows > 0 then
    st.tape = Transport.TAPE.done
  else
    st.tape = Transport.TAPE.idle
  end

  local r = env.ring
  if type(r) == "table" then
    st.ring     = true
    st.count    = num(r.count, 0)
    st.oldest   = num(r.oldest, -1)
    st.newest   = num(r.newest, -1)
    st.current  = num(r.current, -1)
    st.held_s   = num(r.secondsheld, 0)
    st.cap_s    = num(r.secondscapacity, 0)
    -- The playhead, in frames behind the newest thing the ring holds. `<= 0`
    -- always: you cannot rewind into now, which is the same refusal the tape's
    -- gone pixel at the playhead makes. Positive would mean the ring believes
    -- the machine is ahead of its own newest capture, and that is a bug rather
    -- than a position, so it is clamped to 0 and `ahead` records that it
    -- happened instead of the counter quietly showing a plausible number.
    if st.newest >= 0 and st.current >= 0 then
      local off = st.current - st.newest
      st.ahead = off > 0 or nil
      st.offset = (off > 0) and 0 or off
    end
    -- How many frames of past you can actually reach. NOT `count`: the ring can
    -- hold frames the machine has already passed forward through, and the
    -- honest bound on `<<` is the span between oldest and newest.
    if st.newest >= 0 and st.oldest >= 0 then
      st.reachable = st.newest - st.oldest
    else
      st.reachable = 0
    end
    -- THE PLAYHEAD, as a frame number, and it is what `<<` counts back from --
    -- see the header. `current` is the truth when the ring can give one;
    -- `newest` is the fallback for a ring that reports no position at all,
    -- which is where this always used to count from. Clamped for the same
    -- reason `offset` is: `current > newest` is a bug rather than a position,
    -- and a review anchored past the end of the ring would ask for a frame the
    -- ring cannot possibly hold.
    if st.current >= 0 then
      st.head = (st.newest >= 0 and st.current > st.newest) and st.newest or st.current
    elseif st.newest >= 0 then
      st.head = st.newest
    end
  else
    st.ring = false
  end

  -- The REVIEW pass, carried through rather than decided here: it is the deck's
  -- own state and `sample()` reads it in with everything else, so `lamps` stays
  -- a pure function of one instant. `pass_off` is how far the playhead still is
  -- from the pass's origin, and it is negative all the way to 0.
  if type(env.pass) == "table" then
    st.pass = env.pass
    local origin = num(env.pass.origin, nil)
    if origin and st.current and st.current >= 0 then
      st.pass_off = st.current - origin
    end
  end

  -- What the pointer is over, from scripts/ui/scrub-click.lua. nil is the
  -- ordinary case (the pointer is not on the tape) and it is drawn as such
  -- rather than as an empty line -- see `hover_text`.
  if type(env.hover) == "table" then st.hover = env.hover end

  return st
end

-- ---------------------------------------------------------------------
-- The display
-- ---------------------------------------------------------------------

--[[
  counter_text(off) -> string

  A DECK COUNTER: fixed width, sign always present, zero-padded. Fixed width is
  the point -- a counter that narrowed from "-0120" to "-12" would move every
  lamp to its right while you were reading them, which is the same defect the
  band's permanent legend was introduced to end.

  Five characters, always: a sign and four digits. Beyond 9999 frames (~2.8
  minutes) it saturates at "-9999" rather than growing, because the ring holds
  ~15 seconds and a five-digit reading would be a bug in the reader, not a
  position -- and a bug that widened the plate is worse than one that pins.

  nil is "the ring cannot say", and it draws as "-----": the shape of a counter
  with no tape in the machine, which is exactly true.

  THE UNIT IS THE CALLER'S. This formats a signed offset and nothing more; the
  deck counter prints `f` after it because the deck counts FRAMES, and the hover
  line prints `t` after it because the tape's cells are TICKS. Those really are
  different clocks (one frame is one to two ticks above game_speed 0 -- see the
  header), and the suffix is where a reader is told which one they are looking
  at. A second five-character formatter would have been the copy that drifted.
]]
function Transport.counter_text(off)
  if type(off) ~= "number" then return "-----" end
  local n = math.floor(math.abs(off))
  if n > 9999 then n = 9999 end
  local sign = (off > 0) and "+" or "-"
  if off == 0 then sign = " " end
  return string.format("%s%04d", sign, n)
end

--[[
  frame_text(f) -> string, always 9 characters

  A FRAME NUMBER ON A FIXED-WIDTH PLATE. `counter_text`'s argument, from the
  other end: that one is a signed offset and saturates at four digits because a
  fifth would be a bug in the reader; this one is an absolute frame stamp and
  nine digits is 192 days of emulated time at 60fps, so the saturation is
  unreachable rather than merely unlikely.

  nil is "there is no frame here", and it draws as "---------": the same shape
  as a number, so nothing moves when a `gone` cell comes under the pointer.
]]
function Transport.frame_text(f)
  if type(f) ~= "number" then return "---------" end
  local n = math.floor(f)
  if n < 0 then n = 0 end
  if n > 999999999 then n = 999999999 end
  return string.format("%9d", n)
end

-- WHAT A HOVERED CELL IS CALLED, in the reader's terms rather than the model's.
--
-- The keys are `Scrub.STATE`'s and the strings are this file's, because the
-- model's words answer "what is this cell" and a person pointing at it is
-- asking "what happens if I click". Those are the same fact and not the same
-- sentence: `near` is a true and useless thing to print at somebody.
--
-- `future` is not a `Scrub.STATE` and is not a fifth classification: it is the
-- SIGN of the offset, which `hover_text` has in hand, applied to the one
-- verdict `Scrub.classify` already gave. `Scrub.plan` words the same case the
-- same way ("that has not happened yet") from the same fact.
Transport.HOVER_WORD = {
  landable = "click lands here",
  near     = "lands %d ticks early",
  gone     = "no longer held",
  unknown  = "never stamped",
  future   = "not yet -- ahead of now",
  none     = "pointer off the tape",
  noring   = "no ring to ask",
}

-- The verdict field's width: the longest string above, so every state draws the
-- same number of pixels and the plate cannot reflow under the pointer. Computed
-- from the table rather than typed, so adding a word cannot silently widen the
-- deck -- the spec asserts the line's total length, and that is what would go
-- red instead.
Transport.HOVER_WORD_W = (function()
  local w = 0
  for _, s in pairs(Transport.HOVER_WORD) do
    local n = #(s:gsub("%%d", "9"))
    if n > w then w = n end
  end
  return w
end)()

--[[
  hover_text(h) -> string, always the same length

  WHICH FRAME IS UNDER THE POINTER -- the readout this whole hover path exists
  for. `h` is `ScrubClick.hover`: { off, state, frame, behind }, or nil when the
  pointer is not on the tape.

  Three fields, and each one answers a different question a person hovering a
  tape actually has:

      TAPE -0042t  f000123456  lands 2 ticks early
           ^^^^^^  ^^^^^^^^^^  ^^^^^^^^^^^^^^^^^^^
           where    WHICH       what a click does
           on the   FRAME       here, which is the
           tape     -- the ask  reason to hover at all

  FIXED WIDTH, for `counter_text`'s reason: this line sits on a floating window
  whose width is the widest line on it, and a readout that grew as the pointer
  moved would resize the deck while you were reading it.

  `behind` is printed rather than merely implied. `rewind.seeknearest` used bare
  always succeeds and never says it moved you; the ribbon's `near` colour says
  "not exactly here" and this says by how much, BEFORE the click rather than in
  a notice afterwards.
]]
function Transport.hover_text(h)
  local W = Transport.HOVER_WORD
  local off, frame, word

  if type(h) ~= "table" then
    off, frame, word = nil, nil, W.none
  else
    off   = tonumber(h.off)
    frame = tonumber(h.frame)
    if h.state == nil then
      word = W.noring
    elseif (off or 0) > 0 then
      word = W.future
    elseif h.state == "near" then
      local b = math.floor(num(h.behind, 0))
      if b < 0 then b = 0 end
      if b > 9 then b = 9 end
      word = W.near:format(b)
    else
      word = W[h.state] or W.unknown
    end
  end

  return ("TAPE %st  f%s  %-" .. Transport.HOVER_WORD_W .. "s")
         :format(Transport.counter_text(off), Transport.frame_text(frame), word)
end

--[[
  lamps(state) -> array of { text = string, kind = string }

  The display line, left to right. Fixed COUNT and fixed ORDER: five lamps
  always, so the plate's width does not depend on what is happening.
]]
function Transport.lamps(st)
  st = st or {}
  local out = {}

  -- 1. motion, and WHY when held. This is scrub-live.lua:175's open readout.
  if st.motion == Transport.MOTION.held then
    out[#out + 1] = { text = "HELD " .. (st.why or "?"), kind = "warn" }
  else
    out[#out + 1] = { text = "LIVE", kind = "good" }
  end

  -- 2. the tape. `REC n/N` while recording; `TAKE n` once it has stopped and
  -- the rows are still loaded; `TAPE --` when there is nothing.
  if st.tape == Transport.TAPE.rec then
    local of = (st.limit and st.limit > 0) and tostring(st.limit) or "--"
    out[#out + 1] = { text = ("REC %d/%s"):format(st.rows or 0, of), kind = "bad" }
  elseif st.tape == Transport.TAPE.done then
    out[#out + 1] = { text = ("TAKE %d"):format(st.rows or 0), kind = "accent" }
  else
    out[#out + 1] = { text = "TAPE --", kind = "dim" }
  end

  -- 3. the counter. Accent while behind the playhead, dim while at it -- the
  -- colour is the fast read and the digits are the precise one.
  local off = st.offset
  out[#out + 1] = { text = "AT " .. Transport.counter_text(off) .. "f",
                    kind = (off and off < 0) and "accent" or "dim" }

  -- 4. the ring, as SECONDS rather than frames, because the honest answer to
  -- "how far back can I go" is a duration and the ring's own bound is
  -- configured in seconds (rewind.configureseconds). A build with no ring says
  -- so rather than printing 0.0/0.0, which reads as a ring that lost everything.
  if st.ring then
    out[#out + 1] = { text = ("RING %.1f/%.1fs"):format(st.held_s or 0, st.cap_s or 0),
                      kind = "dim" }
  else
    out[#out + 1] = { text = "RING none", kind = "bad" }
  end

  -- 5. the REVIEW pass, counting UP to zero. This is the only honest progress
  -- readout during a pass: see the header -- `AT` is `current - newest` and the
  -- ring's `newest` becomes the frame you are on as soon as the machine runs
  -- forward again, so `AT` reads ~0 for the whole pass. This counts against the
  -- pass's own origin, which nothing else can move.
  --
  -- Present in every state, like the other four, and "PASS -----f" when there
  -- is no pass: a lamp that appeared only during a pass would move the whole
  -- row the moment `<<` was pressed.
  if st.pass then
    local stopping = (st.pass.state == Transport.PASS.stopping)
    out[#out + 1] = { text = "PASS " .. Transport.counter_text(st.pass_off) .. "f",
                      kind = stopping and "warn" or "accent" }
  else
    out[#out + 1] = { text = "PASS " .. Transport.counter_text(nil) .. "f",
                      kind = "dim" }
  end

  return out
end

--[[
  keys(state) -> array of { id, face, enabled, why }

  What the six keys look like right now. `enabled == false` carries a `why`, and
  every caller must draw the reason rather than a dead key: a control that does
  nothing and does not say why is the failure MacroSystemReady existed to
  prevent in the retired panel, and it is the same failure here.
]]
function Transport.keys(st)
  st = st or {}
  local held = (st.motion == Transport.MOTION.held)
  local ring = st.ring and true or false
  local out = {}

  local function key(id, face, enabled, why)
    out[#out + 1] = { id = id, face = face, enabled = enabled and true or false, why = why }
  end

  key("back", Transport.FACE.back, ring and (st.reachable or 0) > 0,
      (not ring) and "this build has no rewind ring" or "nothing is held yet")
  key("hold", held and Transport.FACE.run or Transport.FACE.hold, true)
  key("step", Transport.FACE.step, true)
  key("rec", Transport.FACE.rec, st.tape ~= Transport.TAPE.rec,
      "a take is already recording")
  key("stop", Transport.FACE.stop, st.tape == Transport.TAPE.rec,
      "nothing is recording")
  key("review", Transport.FACE.review, ring and (st.reachable or 0) > 0,
      (not ring) and "this build has no rewind ring" or "nothing is held yet")

  return out
end

-- ---------------------------------------------------------------------
-- Geometry -- so a width bug is catchable with no emulator
-- ---------------------------------------------------------------------

-- Mirrors MarginLayout.METRICS.digit_advance_px. Restated rather than required
-- for the reason MarginLayout restates PhaseStrip's PX_PER_TICK: requiring
-- margin-layout here would couple the deck to the band's layout module, and
-- the deck deliberately takes NO band height. The spec pins the two together.
Transport.ADVANCE_PX = 8.0
Transport.KEY_PAD_PX = 10.0   -- ImGui FramePadding.x * 2, the default 4+4 plus slack
Transport.KEY_GAP_PX = 4.0    -- ImGui ItemSpacing.x default
Transport.LAMP_GAP_PX = 12.0

--[[
  plate_px(state) -> { keys_w, lamps_w, w, key_w }

  The plate's width, from the SAME strings that get drawn. This is the check
  that a spec can sweep every state through: a deck whose lamp row is wider
  than its key row jumps in width as the state changes, and a window that
  resizes under the pointer is the drawn-geometry defect that only a photograph
  would otherwise find.

  Every key is `key_w` wide -- the widest face plus padding -- rather than each
  being measured, which is what keeps the keys from sliding sideways when the
  pause key changes face.
]]
function Transport.plate_px(st)
  local ks = Transport.keys(st)
  local widest = 0
  for _, k in ipairs(ks) do
    if #k.face > widest then widest = #k.face end
  end
  local key_w = widest * Transport.ADVANCE_PX + Transport.KEY_PAD_PX
  local keys_w = #ks * key_w + math.max(0, #ks - 1) * Transport.KEY_GAP_PX

  local lamps_w = 0
  local ls = Transport.lamps(st)
  for i, l in ipairs(ls) do
    lamps_w = lamps_w + #l.text * Transport.ADVANCE_PX
    if i < #ls then lamps_w = lamps_w + Transport.LAMP_GAP_PX end
  end

  local disclosure_w = #Transport.DISCLOSURE * Transport.ADVANCE_PX
  -- The hover line is FIXED WIDTH by construction (see `hover_text`), so this
  -- is one number and not a sweep -- but it is measured from the same function
  -- that draws it, because a constant typed here would be the copy that drifts.
  local hover_w = #Transport.hover_text(st and st.hover) * Transport.ADVANCE_PX
  local w = keys_w
  if lamps_w > w then w = lamps_w end
  if disclosure_w > w then w = disclosure_w end
  if hover_w > w then w = hover_w end
  return { keys_w = keys_w, lamps_w = lamps_w, disclosure_w = disclosure_w,
           hover_w = hover_w, key_w = key_w, w = w }
end

-- ---------------------------------------------------------------------
-- REVIEW -- rewind N frames and run
-- ---------------------------------------------------------------------

--[[
  review_plan(n, state) -> { ok, frame, action, behind, message }

  WORKED OUT BEFORE ANYTHING MOVES, for the reason ScrubClick.notice_of exists:
  `rewind.seeknearest` used bare always succeeds, so a caller that just calls it
  can never tell the user they were moved. Here the clamp is decided first and
  reported.

  `action`:
    "review"       the ring holds `head - n`; go there, and play back to `head`
    "review_short" it does not, so this lands on `oldest` -- and `behind` says
                   how many frames short of the ask that is
    "refuse"       there is no ring, the ring is empty, n <= 0, or the playhead
                   is already sitting on the oldest frame held

  `origin` is where the pass ENDS: the playhead the press was made at, carried
  on the plan so `act` does not have to work it out a second time.

  ANCHORED ON THE PLAYHEAD, NOT ON `newest` -- see the header. The two are the
  same number whenever the machine is at the head of the ring, which is the
  ordinary case; they part company after a scrub, and there `newest` would send
  a key faced `<<` FORWARDS.

  NOT A SECOND COPY OF Scrub.plan. That maps a TICK offset on the tape to a
  frame and asks whether that frame is the first tick of its state; this maps a
  FRAME COUNT to a frame and asks the ring's own bounds. Different question,
  different unit -- see the header. If this ever starts consulting the tape's
  cells, it has become the same question and one of the two must go.
]]
function Transport.review_plan(n, st)
  st = st or {}
  n = math.floor(num(n, Transport.REVIEW_FRAMES))
  if not st.ring then
    return { ok = false, action = "refuse",
             message = "this build has no rewind ring" }
  end
  if n <= 0 then
    return { ok = false, action = "refuse",
             message = "review needs a positive frame count" }
  end
  local oldest = num(st.oldest, -1)
  local head   = num(st.head, -1)
  if head < 0 or oldest < 0 then
    return { ok = false, action = "refuse",
             message = "the ring is empty -- there is nothing to review" }
  end
  -- ALREADY AT THE BACK OF THE RING. Without this the short branch below would
  -- "land" on the frame the machine is already on, resume, and arm a pass whose
  -- origin it has already reached -- a press that stops the machine where it
  -- stood and reports a review. A refusal that names the cause is the only
  -- honest answer, and it is the same refusal the tape's gone pixel makes.
  if head <= oldest then
    return { ok = false, action = "refuse",
             message = "the playhead is already on the oldest frame held" }
  end
  local target = head - n
  if target < oldest then
    return { ok = true, action = "review_short", frame = oldest, origin = head,
             behind = oldest - target,
             message = ("only %d frames are held -- landing %d short of %d")
                       :format(head - oldest, oldest - target, n) }
  end
  return { ok = true, action = "review", frame = target, origin = head, behind = 0 }
end

--[[
  pass_step(pass, now, paused) -> act, pass, notice

  THE PLAYBACK ITSELF, one drawn frame at a time, and it is PURE: `now` is the
  playhead's frame number and `paused` is whether the machine has actually
  stopped. Nothing here touches the emulator, so every branch below -- including
  the two nobody will produce by hand -- is specced against literals.

  `act` is what the caller must DO, never what this did:
    "pause"     ask the pause arbiter to stop. Requested once, on the frame the
                origin is reached.
    nil         nothing; the pass is either still running or already over.

  `pass` comes back nil when the pass has ENDED, in any of its three ways, and
  `notice` is the sentence for that ending. A pass that ended silently and a
  pass that never armed look identical, which is the failure both this deck and
  the click path already draw a line to prevent.

  THE THREE ENDINGS, and the middle one is the one worth arguing for:

    reached     `now >= origin`. Pause requested, and the pass waits to SEE the
                machine stop before it reports where. `GameLoop.requestPause` is
                consumed at the top of the next frame, so the landing is one
                frame boundary away and it may not be `origin` exactly -- so the
                notice prints where it ACTUALLY stopped next to where you left.
                Reporting `origin` as the landing would be a guess dressed as a
                measurement.
    moved back  `now < from - 1`. Something put the machine behind the frame the
                review started from -- a savestate load, or a scrub click deeper
                into the tape. `origin` is a frame on a timeline that is no
                longer the one being played, so the pass abandons and says so
                rather than stopping somewhere meaningless later.
    not stopped `PASS_STOP_FRAMES` frames in `stopping` with no pause observed.
                A driver that never calls `GameLoop.tick` never consumes the
                request (scripts/dev/harness.lua drives its own frames, which is
                every probe), and a pass wedged in `stopping` would sit on the
                lamp forever showing a number that had stopped meaning anything.

  `from - 1`, not `from`: the frame the seek landed on is `from`, and the first
  captured frame after it can legitimately read as `from` again. One frame of
  slack, and no more -- a bigger tolerance would swallow a real jump backwards.
]]
function Transport.pass_step(pass, now, paused)
  if type(pass) ~= "table" then return nil, nil, nil end
  if type(now) ~= "number" then return nil, pass, nil end

  local origin = num(pass.origin, nil)
  local from   = num(pass.from, nil)

  if pass.state == Transport.PASS.running then
    if from and now < from - 1 then
      return nil, nil,
        { text = ("REVIEW pass abandoned -- the machine was moved back to frame %d,"
                  .. " behind the frame this pass started from (%d)")
                 :format(now, from),
          kind = "warn" }
    end
    if origin and now >= origin then
      pass.state = Transport.PASS.stopping
      pass.fired_at = now
      pass.waited = 0
      return "pause", pass, nil
    end
    return nil, pass, nil
  end

  if pass.state == Transport.PASS.stopping then
    if paused then
      return nil, nil,
        { text = ("REVIEW pass ended -- held at frame %d, and you left from %d")
                 :format(now, num(origin, now)),
          kind = "good" }
    end
    pass.waited = num(pass.waited, 0) + 1
    if pass.waited > Transport.PASS_STOP_FRAMES then
      return nil, nil,
        { text = ("REVIEW pass -- a hold was requested at frame %d and the machine"
                  .. " never stopped; nothing here can pause this driver")
                 :format(num(pass.fired_at, now)),
          kind = "warn" }
    end
    return nil, pass, nil
  end

  -- An unrecognised state is a bug in this file rather than a position; drop
  -- the pass rather than leaving one that no branch can ever end.
  return nil, nil, nil
end

--[[
  notice_of(id, result) -> { text, kind }

  WHAT THE DECK SAYS IT DID. One line, under the keys, for the reason
  ScrubClick draws one: a control that acts in silence and a control that is
  broken look identical, and so do a refusal that was honoured and a click that
  was never read.

  REVIEW's success line carries the disclosure a second time, in the present
  tense ("playing back live to F"), because that is the moment somebody is
  deciding what they are about to watch -- and it names the frame the pass will
  END on, which is the half a permanent caption cannot carry.
]]
function Transport.notice_of(id, res)
  res = res or {}
  if res.ok == false then
    return { text = ("%s refused -- %s"):format(tostring(id):upper(),
                                                tostring(res.message or "no reason given")),
             kind = "bad" }
  end
  if id == "review" then
    -- The END of the pass, which is what makes this playback rather than a
    -- rewind: `origin` when there is one, and the word "held" either way, so a
    -- reader is never told a stretch will run without being told where it stops.
    local ends = res.origin and (" and holds at " .. tostring(res.origin))
                 or " and holds where you left"
    if res.action == "review_short" then
      return { text = ("REVIEW -- %s -- playing back live%s")
                      :format(tostring(res.message), ends), kind = "warn" }
    end
    return { text = ("REVIEW -%df -> frame %s -- playing back live%s")
                    :format(num(res.asked, Transport.REVIEW_FRAMES),
                            tostring(res.landed or res.frame), ends),
             kind = "good" }
  end
  if id == "rec" then
    return { text = ("REC armed for %d frames"):format(num(res.frames, 0)), kind = "bad" }
  end
  if id == "stop" then
    return { text = "STOP -- capture held; the take is what it is", kind = "good" }
  end
  if id == "hold" then
    return { text = res.held and "HELD -- the machine takes no input"
                              or "RUNNING", kind = "good" }
  end
  if id == "step" then
    return { text = "STEP -- one frame, then held", kind = "good" }
  end
  if id == "back" then
    return { text = ("BACK -> frame %s"):format(tostring(res.landed)), kind = "good" }
  end
  return { text = tostring(id), kind = "dim" }
end

-- ---------------------------------------------------------------------
-- The live half: reading the machine, and acting on a press
-- ---------------------------------------------------------------------

-- Observability, for a probe and for the console. Separate fields on purpose,
-- the ScrubClick discipline: `frames` rising is "the callback is running",
-- which is a DIFFERENT fact from `presses` rising, which is "a key was hit".
-- A probe that cannot tell those apart reads a deck nobody touched as a deck
-- that does not work.
Transport.frames     = 0
Transport.presses    = 0
Transport.last       = nil    -- { id, result, at }
Transport.last_error = nil
Transport.notice     = nil    -- { text, kind }
Transport.state      = nil    -- the last state read(), for a probe to assert on
Transport.placed     = false

-- THE ARMED PASS, or nil. `<<` writes it, `step_pass` clears it, and nothing
-- else may -- one fact, one writer, and the fact is "a bounded playback is
-- running". `last_pass` keeps the sentence the last one ended with, so a probe
-- can assert a pass COMPLETED rather than merely that one started.
Transport.review_pass = nil   -- { origin, from, asked, state, fired_at, waited }
Transport.last_pass   = nil   -- { text, kind } -- how the previous pass ended
Transport.pass_paused = nil   -- did the arbiter accept the hold request

-- How long the notice stays up, in DRAWN frames (this callback runs once per
-- frame, not once per tick). Same 180 as ScrubClick, and deliberately the same:
-- two lines of feedback in the same window that faded at different rates would
-- read as one of them being stuck.
Transport.NOTICE_FRAMES = 180

--[[
  sample() -> env

  ONE INSTANT'S READINGS. Every field is a plain read of something with exactly
  one owner; nothing here decides anything -- `read()` does, and it is pure.

  `config.emulation.paused` rather than `GameLoop.pausePending()`: that flag is
  "a pause was REQUESTED and not yet consumed", which its own header says is for
  an assertion and not for control flow. "Requested a pause" and "the emulator
  stopped" are different claims and a deck that showed the first while the
  machine still ran would be lying about the one thing it exists to say.
]]
function Transport.sample()
  local env = {}

  if type(config) == "table" and type(config.emulation) == "table" then
    env.paused  = config.emulation.paused and true or false
    env.reasons = config.emulation.pausereasons
  end

  if type(macro) == "table" then
    env.recording = macro.is_recording and macro.is_recording() or false
    env.rows      = macro.row_count and macro.row_count() or 0
    env.limit     = macro.record_limit and macro.record_limit() or 0
  end

  -- nil, NOT an empty table, on a build with no ring. See read(): "no ring" and
  -- "an empty ring" are different facts and only one of them can be fixed by
  -- playing for a second.
  if type(rewind) == "table" and type(rewind.newest) == "function" then
    env.ring = {
      count           = rewind.count and rewind.count() or 0,
      oldest          = rewind.oldest and rewind.oldest() or -1,
      newest          = rewind.newest(),
      current         = rewind.current and rewind.current() or -1,
      secondsheld     = rewind.secondsheld and rewind.secondsheld() or 0,
      secondscapacity = rewind.secondscapacity and rewind.secondscapacity() or 0,
    }
  end

  -- The pass is the deck's OWN state and it still comes in through `sample`,
  -- for the reason every other field does: `read` and `lamps` are pure
  -- functions of one instant, and a lamp that reached out to a module upvalue
  -- would be the one field a spec could not set.
  env.pass = Transport.review_pass

  -- WHAT THE POINTER IS OVER, read from the module that owns the hit-test.
  -- scripts/hooks/register-start.lua:162 runs `ScrubClick.frame` first inside
  -- the shared `imgui.register` slot, so this is the hover from THIS frame and
  -- not last frame's -- which matters, because a readout that lags the pointer
  -- by one frame is a readout that names the wrong cell while you are moving.
  local okc, ScrubClick = pcall(require, 'scripts.ui.scrub-click')
  if okc and type(ScrubClick) == "table" then env.hover = ScrubClick.hover end

  return env
end

--[[
  act(id, st, deps) -> result

  Perform one key press. `deps` is injectable so every branch is testable with
  no emulator; the defaults are the real thing.

  A DISABLED KEY IS STILL PRESSED, AND THAT IS DELIBERATE. There is no
  `BeginDisabled` on the Lua imgui surface (fbneo-rr src/burner/lua/lua_imgui.cpp
  registers 22 functions and that is not among them), so a greyed key cannot be
  drawn at all. The alternative to "press it and be told why" is a key that
  looks live and silently does nothing, which is indistinguishable from a broken
  click path. So the refusal is the feature: `keys()` already carries the `why`,
  and this returns it as a refusal the notice line prints.

  THE PAUSE PATH GOES THROUGH GameLoop, THE RESUME PATH DOES NOT, and that
  asymmetry is scrub-live.lua's argument rather than an oversight: a pause has
  to land on a frame boundary (`GameLoop.tick` consumes the flag before
  `emu.frameadvance`) so the machine stops on a whole frame rather than wherever
  inside a click handler the press happened. Resuming has no such hazard --
  there is no half-frame to avoid landing on -- and there is no
  `GameLoop.requestResume` to route through, so it writes
  `config.emulation.paused`, which routes through the same `SetPauseMode()` the
  emulator's own pause key uses.
]]
function Transport.act(id, st, deps)
  deps = deps or {}
  st = st or Transport.state or {}

  -- The refusal, from the same table the faces come from. One rule, one place.
  for _, k in ipairs(Transport.keys(st)) do
    if k.id == id and not k.enabled then
      return { ok = false, action = "refuse", message = k.why or "not available" }
    end
  end

  if id == "hold" then
    local held = (st.motion == Transport.MOTION.held)
    if held then
      local resume = deps.resume or function()
        if type(config) == "table" and type(config.emulation) == "table" then
          config.emulation.paused = false
        end
      end
      resume()
      return { ok = true, action = "run", held = false }
    end
    local pause = deps.pause or function()
      local ok, GameLoop = pcall(require, 'scripts.core.game-loop')
      if ok and type(GameLoop) == "table" and type(GameLoop.requestPause) == "function" then
        GameLoop.requestPause()
        return true
      end
      return false
    end
    return { ok = true, action = "hold", held = true, requested = pause() }
  end

  if id == "step" then
    -- `emu.framestep()` is the emulator's own frame advance (RunFrameStep:
    -- PauseSet(PAUSE_STEP) + one frame), NOT `emu.frameadvance()`, which
    -- raises outside a driver coroutine -- and this runs inside an imgui render
    -- callback, which is exactly outside one.
    --
    -- `nil` AND `false` MEAN DIFFERENT THINGS HERE, and that is not pedantry.
    -- `deps.framestep == nil` is "you did not say, read the global"; `false` is
    -- "there is no such binding, and I am telling you so". A plain
    -- `deps.framestep or <global>` collapses them, and then a spec asserting the
    -- refusal is really asserting that no OTHER spec left an `emu` in _G --
    -- which is a fact about test ordering rather than about this code.
    -- `[MEASURED 2026-08-08]` two specs did leave one, so that is exactly how
    -- this check passed alone and failed in the suite.
    local step = deps.framestep
    if step == nil then step = (type(emu) == "table") and emu.framestep or nil end
    if type(step) ~= "function" then
      return { ok = false, action = "refuse",
               message = "emu.framestep is missing -- this build predates the binding" }
    end
    step()
    return { ok = true, action = "step" }
  end

  if id == "back" then
    -- nil vs false: see the step branch above.
    local rstep = deps.rewind_step
    if rstep == nil then rstep = (type(rewind) == "table") and rewind.step or nil end
    if type(rstep) ~= "function" then
      return { ok = false, action = "refuse", message = "this build has no rewind.step" }
    end
    -- ANNOUNCED, because it moves the machine. `rewind.step` is a seek by
    -- another name and everything downstream of a seek -- the phase feed's
    -- history, input-stream's dedup anchor, framedata's last_frame -- has to be
    -- told or it concludes the machine was moved by something unrelated and
    -- forgets. scripts/core/machine-jump.lua is the one writer; when the
    -- emulator-side hook is installed it announces for us and we must NOT
    -- announce a second time.
    local landed = rstep(-1)
    if landed == nil then
      return { ok = false, action = "refuse", message = "the ring would not step" }
    end
    Transport.announce(landed, deps)
    return { ok = true, action = "back", landed = landed }
  end

  if id == "rec" then
    local arm = deps.arm or function(n)
      local ok, Puppet = pcall(require, 'scripts.dev.puppet')
      if not ok or type(Puppet) ~= "table" then return nil, "puppet is missing" end
      return Puppet.arm(n)
    end
    local n = deps.take_frames or Transport.TAKE_FRAMES
    local take, why = arm(n)
    if not take then
      return { ok = false, action = "refuse", message = why or "the take would not arm" }
    end
    Transport.take = take
    return { ok = true, action = "rec", frames = n, take = take }
  end

  if id == "stop" then
    local hold = deps.hold_ring or function()
      local ok, Puppet = pcall(require, 'scripts.dev.puppet')
      if ok and type(Puppet) == "table" and type(Puppet.hold_ring) == "function" then
        Puppet.hold_ring()
        return true
      end
      return false
    end
    -- The macro half ends ITSELF: `macro.record_frames(n)` is bounded and the
    -- engine stops it on the frames actually recorded, so calling `macro.stop()`
    -- here would end a take early on a click that arrived a frame before the
    -- engine's own end -- and the two would report different row counts for the
    -- same take. This key stops the STATE ring growing, which is the half that
    -- has no bound of its own.
    local ok = hold()
    return { ok = true, action = "stop", held_ring = ok }
  end

  if id == "review" then
    local n = deps.review_frames or Transport.REVIEW_FRAMES
    local plan = Transport.review_plan(n, st)
    if not plan.ok then return plan end
    -- nil vs false: see the step branch above.
    local seek = deps.seek
    if seek == nil then seek = (type(rewind) == "table") and rewind.seeknearest or nil end
    if type(seek) ~= "function" then
      return { ok = false, action = "refuse", message = "this build has no rewind.seeknearest" }
    end
    local landed = seek(plan.frame)
    if landed == nil then
      return { ok = false, action = "refuse", message = "the ring refused that frame" }
    end
    Transport.announce(landed, deps)
    plan.landed = landed
    plan.asked  = n

    -- ARM THE PASS -- this is the playback. `origin` is where the press was
    -- made and where the machine will be held again; `from` is where the seek
    -- actually landed, which is not always `plan.frame` because `seeknearest`
    -- picks the closest frame it holds.
    --
    -- ONLY IF THE SEEK WENT BACKWARDS. A landing at or after the origin would
    -- arm a pass that fires on its own first step, stopping the machine where
    -- it already stood and calling it a review. That cannot happen through
    -- `review_plan` -- it refuses `head <= oldest` -- but `seeknearest` is the
    -- one call in this file whose landing is chosen by the ring rather than by
    -- us, so the guard is on the OBSERVED landing rather than on the plan.
    local origin = num(plan.origin, nil)
    if origin and landed < origin then
      Transport.review_pass = { origin = origin, from = landed, asked = n,
                                state = Transport.PASS.running, waited = 0 }
    else
      Transport.review_pass = nil
      plan.no_pass = true
    end

    -- REVIEW LEAVES THE MACHINE RUNNING, and that is the difference between it
    -- and a scrub. `ScrubLive.seek` pauses on landing, because a scrub is "let
    -- me look at this frame"; a review is "let me watch it again", so it has to
    -- run or there is nothing to watch -- and then it stops itself at `origin`,
    -- which is what makes the stretch bounded rather than a rewind you have to
    -- catch by hand. The disclosure says both halves.
    local resume = deps.resume or function()
      if type(config) == "table" and type(config.emulation) == "table" then
        config.emulation.paused = false
      end
    end
    resume()
    return plan
  end

  return { ok = false, action = "refuse", message = "no such key: " .. tostring(id) }
end

--[[
  step_pass(st, deps) -> act

  The thin half of `pass_step`: it reads the playhead out of the state, hands
  the pure function one instant, and performs the one side effect the pure
  function can ask for.

  THE PAUSE GOES THROUGH GameLoop, for `act`'s reason and scrub-live.lua's: the
  flag is consumed at the top of the next frame, so the machine stops on a whole
  frame boundary rather than wherever inside an imgui render callback the
  playhead happened to cross the origin.

  `st.current`, NOT `emu.frame_confirmed()`. They are the same clock -- fbneo-rr
  src/burner/win32/run.cpp:266 calls `RewindCapture(SpecConfirmedFrame())` -- but
  `current` is already in the sample, so reading the other one would be a second
  reading of one fact taken at a different instant from everything it is joined
  against. There is no pass without a ring anyway.
]]
function Transport.step_pass(st, deps)
  deps = deps or {}
  st = st or {}
  if not Transport.review_pass then return nil end

  local now = st.current
  if type(now) ~= "number" or now < 0 then now = nil end
  local act, pass, notice = Transport.pass_step(Transport.review_pass, now,
                                                st.motion == Transport.MOTION.held)
  Transport.review_pass = pass

  if act == "pause" then
    local pause = deps.pause or function()
      local okg, GameLoop = pcall(require, 'scripts.core.game-loop')
      if okg and type(GameLoop) == "table" and type(GameLoop.requestPause) == "function" then
        GameLoop.requestPause()
        return true
      end
      return false
    end
    Transport.pass_paused = pause()
  end

  if notice then
    Transport.notice = notice
    Transport.notice_until = (Transport.frames or 0) + Transport.NOTICE_FRAMES
    Transport.last_pass = notice
  end
  return act
end

--[[
  announce(landed, deps)

  Tell scripts/core/machine-jump.lua that the machine moved -- unless the
  emulator-side hook is installed, in which case IT is the writer and a second
  announcement would reset every anchor twice. One or the other, never both;
  the rule and its reasoning are scrub-live.lua's, and this calls the same
  module rather than restating it.
]]
function Transport.announce(landed, deps)
  deps = deps or {}
  local announce = deps.announce
  if announce then return announce(landed) end
  local ok, MachineJump = pcall(require, 'scripts.core.machine-jump')
  if not ok or type(MachineJump) ~= "table" then return false end
  if MachineJump.rewind_hooked then return false end
  MachineJump.announce{ reason = "rewind_seek", cframe = landed }
  return true
end

-- ---------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------

--[[
  place(tape) -> x, y   |   nil

  WHERE THE DECK OPENS, and it opens there ONCE. `imgui.SetNextWindowPos` called
  every frame pins the window and the user cannot move it; called on the first
  frame only, it is a starting position and the deck is a little machine you can
  put where you like. ImGui remembers the moved position in its own ini, so the
  choice survives a restart without this file persisting anything.

  Anchored to the band's own published geometry rather than to a number someone
  saw once: `margin.layout().tape.<region>` carries `track_x` (ABSOLUTE screen
  px) and `origin_y` (also absolute -- it is `tape_y` that is region-relative,
  which is the trap scrub-click.lua's header documents). The deck opens at the
  track's left edge and above the band, so it sits beside the tape it drives.

  nil when no tape has been drawn yet, and then nothing is set: ImGui's own
  default placement is a better answer than a position computed from zeros.
]]
function Transport.place(tape)
  if type(tape) ~= "table" then return nil end
  local x = tonumber(tape.track_x)
  local y = tonumber(tape.origin_y)
  if not x or not y then return nil end
  -- Clear of ScrubClick's own notice, which opens at (track_x, origin_y - 56).
  -- Two floating windows that opened at the same pixel would look like one
  -- broken one.
  return x, y - 132
end

--[[
  draw(st) -> true when the window was opened

  `[OPEN]` IT HAS A TITLE BAR AND IT SHOULD NOT. `imgui.Begin` is bound with no
  window-flags argument (fbneo-rr src/burner/lua/lua_imgui.cpp:172-178 calls
  `ImGui::Begin(name)` and nothing else), so there is no way from Lua to ask for
  NoDecoration or AlwaysAutoResize -- the same defect scrub-click.lua records for
  its notice. The right fix is an optional flags argument on that binding, which
  is a shared C++ surface and a separate change. Until then the deck is a small
  titled window whose title is its nameplate, and that is cosmetic rather than
  functional.

  `[OPEN]` NO STYLING EITHER. There is no PushStyleColor / PushStyleVar / any
  ImDrawList access on the Lua surface, so the keys are ImGui's default button
  chrome and the lamps carry all the colour. A deck drawn as chrome -- real key
  shapes, an LED, a milled counter window -- has to be C++ against an ImDrawList,
  exactly as margin_panels.cpp's DrawBand is. See the handoff for the shape.
]]
function Transport.draw(st)
  if type(imgui) ~= "table" or type(imgui.Begin) ~= "function" then return false end

  local open = imgui.Begin("TAPE DECK")
  if open then
    local plate = Transport.plate_px(st)

    -- The display line, then the hover readout under it. Both are readouts, so
    -- they sit together above the separator; the keys and what they did are
    -- below it.
    local lamps = Transport.lamps(st)
    for i, l in ipairs(lamps) do
      local c = Transport.COLOUR[l.kind] or Transport.COLOUR.dim
      if type(imgui.TextColored) == "function" then
        imgui.TextColored(c[1], c[2], c[3], 255, l.text)
      else
        imgui.Text(l.text)
      end
      if i < #lamps and type(imgui.SameLine) == "function" then imgui.SameLine() end
    end

    -- The hover line. Drawn in EVERY state, including "the pointer is nowhere
    -- near the tape", because a line that came and went would move everything
    -- under it each time the pointer crossed the band.
    local hov = Transport.hover_text(st.hover)
    local hc = st.hover and Transport.COLOUR.accent or Transport.COLOUR.dim
    if type(imgui.TextColored) == "function" then
      imgui.TextColored(hc[1], hc[2], hc[3], 255, hov)
    else
      imgui.Text(hov)
    end

    if type(imgui.Separator) == "function" then imgui.Separator() end

    -- WHAT IS ACTUALLY ON THE TAPE. A window of the open take's recorded input
    -- rows, anchored on wherever the machine is in it, so a take is something
    -- you can READ rather than the `TAKE 60` count the lamp gives. The whole
    -- surface is scripts/ui/transport-rows.lua -- pure, separately specced, and
    -- deliberately not merged into this file (see that module's header: this
    -- one is the most contended in the repo and grew 979 -> 1447 lines under a
    -- concurrent session while the rows were being written).
    --
    -- pcall'd, and NOT because a raise here would be tidier to swallow: a Lua
    -- error thrown between imgui.Begin and imgui.End leaves the pair unbalanced
    -- and corrupts the whole UI, so a broken row list has to degrade the deck to
    -- what it was rather than take the shell with it. The colour table is passed
    -- IN so the rows share this palette without the two modules sharing a
    -- dependency in either direction.
    local okr, Rows = pcall(require, 'scripts.ui.transport-rows')
    if okr and type(Rows) == "table" then
      pcall(function()
        Rows.state = Rows.read(Rows.sample())
        Rows.draw(Rows.state, Rows.getter(), Transport.COLOUR)
      end)
      if type(imgui.Separator) == "function" then imgui.Separator() end
    end

    -- The keys. `##dk<id>` keeps the ImGui id stable while the face changes,
    -- so the hold key does not become a different widget when it flips.
    local pressed = nil
    local ks = Transport.keys(st)
    for i, k in ipairs(ks) do
      if type(imgui.Button) == "function" then
        if imgui.Button(k.face .. "##dk" .. k.id, plate.key_w, 0) then pressed = k.id end
      end
      if i < #ks and type(imgui.SameLine) == "function" then imgui.SameLine() end
    end

    if pressed then
      Transport.presses = (Transport.presses or 0) + 1
      local res = Transport.act(pressed, st)
      Transport.last = { id = pressed, result = res, at = Transport.frames }
      Transport.notice = Transport.notice_of(pressed, res)
      Transport.notice_until = (Transport.frames or 0) + Transport.NOTICE_FRAMES
    end

    -- What it just did, then what REVIEW always is.
    local n = Transport.notice
    if n and (Transport.frames or 0) <= (Transport.notice_until or 0) then
      local c = Transport.COLOUR[n.kind] or Transport.COLOUR.dim
      if type(imgui.TextColored) == "function" then
        imgui.TextColored(c[1], c[2], c[3], 255, n.text)
      else
        imgui.Text(n.text)
      end
    elseif n then
      Transport.notice = nil
    end

    local d = Transport.COLOUR.dim
    if type(imgui.TextColored) == "function" then
      imgui.TextColored(d[1], d[2], d[3], 255, Transport.DISCLOSURE)
    else
      imgui.Text(Transport.DISCLOSURE)
    end
  end
  imgui.End()      -- ALWAYS, whatever Begin returned. ImGui's own contract.
  return open and true or false
end

--[[
  frame()

  One drawn frame. Registered through `imgui.register`, so this is the only
  place the deck may legally draw or read a click.

  WRAPPED IN pcall, AND THE ERROR IS KEPT, for the reason ScrubClick keeps its
  own: a callback that raises every frame turns into a notification storm and
  the cause scrolls away, and one that raises and is swallowed looks exactly
  like a callback that never ran.
]]
function Transport.frame()
  Transport.frames = (Transport.frames or 0) + 1
  local ok, err = pcall(function()
    local st = Transport.read(Transport.sample())
    Transport.state = st
    Transport.step_pass(st)
    if not Transport.placed and type(imgui.SetNextWindowPos) == "function" then
      local ScrubClick = require 'scripts.ui.scrub-click'
      local x, y = Transport.place(ScrubClick.tape_geometry())
      if x then
        imgui.SetNextWindowPos(x, y)
        Transport.placed = true
      end
    end
    Transport.draw(st)
  end)
  if not ok then Transport.last_error = tostring(err) end
  return ok
end

--[[
  attach(also) -> true, or nil plus why not

  CLAIMS THE SINGULAR `imgui.register` SLOT, AND CARRIES THE PREVIOUS TENANT.

  `ClearLuaCallback("imgui")` means a second `imgui.register` anywhere REPLACES
  the first -- scrub-click.lua says so where it claims the slot, and it claims it
  one line earlier in scripts/hooks/register-start.lua. Registering the deck on
  top of that would silently delete the tape's click path, and a scrub that
  stopped working because a deck was added is the shape of bug nothing here
  would attribute correctly.

  So this takes the previous callback as an argument and calls it FIRST -- the
  click is read before the deck draws, which is the order the two had when the
  click path was alone. It is composition, not replacement, and the deck never
  reaches into scrub-click.lua to do it.

  Returns nil rather than registering on a build with no imgui bridge, and in
  that case whatever attached before keeps the slot -- failure-safe in the
  direction that keeps the older feature working.
]]
function Transport.attach(also)
  if type(imgui) ~= "table" or type(imgui.register) ~= "function" then
    return nil, "no imgui bridge"
  end
  if type(imgui.Button) ~= "function" then
    return nil, "this build has no imgui.Button"
  end
  imgui.register(function()
    if type(also) == "function" then pcall(also) end
    Transport.frame()
  end)
  return true
end

-- Back to nothing, for a spec or a probe that ran the counters up. Takes no
-- arguments, for the reason PhaseFeed.reset takes no size: a reset that can be
-- parameterised is a reset that can leave a fixture behind.
function Transport.reset()
  Transport.frames, Transport.presses = 0, 0
  Transport.last, Transport.last_error, Transport.notice = nil, nil, nil
  Transport.notice_until, Transport.state, Transport.take = nil, nil, nil
  Transport.review_pass, Transport.last_pass, Transport.pass_paused = nil, nil, nil
  Transport.placed = false
end

return Transport
