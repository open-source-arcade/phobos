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
      <<   REVIEW: rewind N frames and run             rewind.seek / seeknearest

  ---------------------------------------------------------------------------
  THE ONE THAT IS NOT WHAT IT LOOKS LIKE, AND THE REASON IT IS NAMED `REVIEW`.
  ---------------------------------------------------------------------------

  There is NO REPLAY in the rewind surface. Every binding on `rewind.*` is
  state: `seek` restores a machine snapshot and the game continues LIVE from
  that instant. Nothing feeds the inputs back.

  So "replay the last N frames" is two different features wearing one name:

    rewind-and-WATCH    seek back N, run. What this deck does. The outcome will
                        NOT match what happened, because live input (or the
                        dummy) drives instead of the recorded inputs.
    rewind-and-REPLAY   seek back N and feed the recorded inputs until caught
                        up. NOT BUILT AND DELIBERATELY NOT BUILT --
                        scripts/hooks/register-before.lua:132 makes MacroLua
                        playback mutually exclusive with every dummy trainer by
                        if/else, and a third writer of the pad cannot be
                        expressed there. That is fbneo-rr/TODO.md's `input
                        arbitration` thread, which defers to .planning/ROADMAP.md's
                        eight evidence-first phases.

  A key labelled REPLAY that silently produces a DIFFERENT outcome is the worst
  lie a training tool can tell, because the tool's whole product is "you can
  trust what you just saw". So the key is `<<` and its name is REVIEW -- which
  is also, exactly, what the button is called on a cassette deck: rewind while
  playing. `Transport.DISCLOSURE` is drawn under the keys PERMANENTLY, for the
  reason the scrub ribbon's key is permanent (scripts/ui/margin.lua): a caption
  that comes and goes is a caption that is absent when it matters.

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

  `read`, `lamps`, `keys`, `counter_text`, `review_plan`, `plate_px` and
  `notice_of` take plain tables and return plain tables, so the wording and the
  width are specced offline against literals -- the PhaseStrip.advantage_text
  discipline, which caught `ADV P2 ~-99` at 121px on a 117px surface before a
  pixel was drawn. `sample`, `act` and `frame` are the thin parts that touch the
  emulator.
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
Transport.DISCLOSURE =
  "<< REVIEW rewinds and runs LIVE -- you drive; recorded inputs are NOT replayed"

-- How far back `<<` goes, in FRAMES. 60 is one second of emulated time at
-- 60fps and comfortably inside the ring's ~15s, so the default press always has
-- somewhere to land; `review_plan` clamps and SAYS SO when it does not.
Transport.REVIEW_FRAMES = 60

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
  else
    st.ring = false
  end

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
  lamps(state) -> array of { text = string, kind = string }

  The display line, left to right. Fixed COUNT and fixed ORDER: four lamps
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
  local w = keys_w
  if lamps_w > w then w = lamps_w end
  if disclosure_w > w then w = disclosure_w end
  return { keys_w = keys_w, lamps_w = lamps_w, disclosure_w = disclosure_w,
           key_w = key_w, w = w }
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
    "review"       the ring holds `newest - n`; go there
    "review_short" it does not, so this lands on `oldest` -- and `behind` says
                   how many frames short of the ask that is
    "refuse"       there is no ring, or the ring is empty, or n <= 0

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
  local newest, oldest = num(st.newest, -1), num(st.oldest, -1)
  if newest < 0 or oldest < 0 then
    return { ok = false, action = "refuse",
             message = "the ring is empty -- there is nothing to review" }
  end
  local target = newest - n
  if target < oldest then
    return { ok = true, action = "review_short", frame = oldest,
             behind = oldest - target,
             message = ("only %d frames are held -- landing %d short of %d")
                       :format(newest - oldest, oldest - target, n) }
  end
  return { ok = true, action = "review", frame = target, behind = 0 }
end

--[[
  notice_of(id, result) -> { text, kind }

  WHAT THE DECK SAYS IT DID. One line, under the keys, for the reason
  ScrubClick draws one: a control that acts in silence and a control that is
  broken look identical, and so do a refusal that was honoured and a click that
  was never read.

  REVIEW's success line carries the disclosure a second time, in the past tense
  ("running live from there"), because that is the moment somebody is deciding
  what they are about to watch.
]]
function Transport.notice_of(id, res)
  res = res or {}
  if res.ok == false then
    return { text = ("%s refused -- %s"):format(tostring(id):upper(),
                                                tostring(res.message or "no reason given")),
             kind = "bad" }
  end
  if id == "review" then
    if res.action == "review_short" then
      return { text = ("REVIEW -- %s -- running live from there")
                      :format(tostring(res.message)), kind = "warn" }
    end
    return { text = ("REVIEW -%df -> frame %s -- running live from there")
                    :format(num(res.asked, Transport.REVIEW_FRAMES),
                            tostring(res.landed or res.frame)),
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
    -- REVIEW LEAVES THE MACHINE RUNNING, and that is the difference between it
    -- and a scrub. `ScrubLive.seek` pauses on landing, because a scrub is "let
    -- me look at this frame"; a review is "let me watch it again", so it has to
    -- run or there is nothing to watch. The disclosure is what makes that
    -- honest rather than surprising.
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

    -- The display line.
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

    if type(imgui.Separator) == "function" then imgui.Separator() end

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
  Transport.placed = false
end

return Transport
