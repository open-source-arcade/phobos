--[[
  Publish the phase model to the C++ timeline panel, once per logic tick.

  WAS `wakeup-feed.lua`. Renamed because it now publishes the ATTACKER's and
  the DEFENDER's phases as well as the downed machine's, and a name that
  describes a third of what a module does is the failure this repo keeps
  paying for -- `Air_Hit` for the routine that enters the downed state,
  `CHARSELECT_TIMER` for the in-match down timer. Two sessions each.

  WHY THE PANEL DOES NOT COMPUTE THIS. fbneo-rr's vsav_timeline_model.h models
  the BLOCK machine -- hit-freeze, block-stun, the pushback curve -- and has no
  concept of a knockdown, a down timer, a roll, a get-up, an active window or
  an animation block. Those are exactly what scripts/state/phase-model.lua and
  scripts/state/wakeup-model.lua model, with a spec behind every rule and rules
  the panel has no equivalent of: a character whose handler is not decoded, or
  a defender whose post-curve gap is not encoded, projects NOTHING rather than
  borrowing a plausible number.

  Porting those rules into C++ would leave two copies to keep in agreement, and
  both repos have written down why that goes wrong. So the rules stay here and
  the panel renders what it is handed (vsav.publishlanes).

  THE PUBLICATION EXPIRES. It is stamped with the game's logic tick and the
  panel ignores anything older than 8 ticks, so a script that stops running
  stops being drawn instead of freezing a stale projection on screen. That is
  the half of the contract worth testing, because a frozen projection looks
  exactly like a live one.

  This module is a pure translator: model lanes in, vsav.publishlanes out. It
  decides nothing, so there is nothing here to disagree with the model about.
]]
local PhaseModel  = require 'scripts.state.phase-model'
local WakeupModel = require 'scripts.state.wakeup-model'
local MemoryMap   = require 'scripts.state.memory-map'
local Frameskip   = require 'scripts.state.frameskip'
-- For the frame-entry offset of the guard-kind byte, and for the body
-- vocabulary. Both are pure; nothing here restates an address or a rule.
local AnimBlock   = require 'scripts.state.anim-block'
local BodyLane    = require 'scripts.state.body-lane'

local PhaseFeed = {}

-- Per-player, 0-based: the model's verdict on why it has (or has not) got
-- something to say this tick. See the write site in `publish`.
PhaseFeed.reason = { [0] = nil, [1] = nil }

-- ---------------------------------------------------------------------
-- WHAT ACTUALLY HAPPENED -- the past half of the strip
-- ---------------------------------------------------------------------
--
-- THE LEFT OF THE STRIP IS FACT AND THE RIGHT IS CLAIM, and that distinction is
-- the entire reason this ring exists rather than the renderer extrapolating
-- backwards from the current projection. A past tick is what the machine DID; a
-- future tick is what the model says it will do, and the model has been wrong
-- today -- the airborne `actionable` said 45 against a true ~117. Deriving the
-- past from the projection would draw the model's belief twice and call half of
-- it history.
--
-- IT LIVES HERE, NOT IN THE STRIP, for the reason `reason` does: this is the
-- module that already runs once per logic TICK. A ring filled from a draw
-- callback would sample once per FRAME and miss one tick in two at turbo, which
-- is most of what a knockdown is made of.
--
-- PREALLOCATED AND OVERWRITTEN IN PLACE. This runs on every logic tick, twice,
-- forever; allocating a table per tick per player is 120 tables a second that
-- the GC then has to walk. The entries are plain fields, reused.
PhaseFeed.HISTORY_TICKS = 100

-- A SEEK ANNOUNCES ITSELF, so the backwards jump it causes is not mistaken for
-- a savestate load. See scripts/state/scrub-live.lua for the full argument;
-- the short version is that a rewind seek lands on a tick we already hold, so
-- the history is still ours and wiping it would blank the tape mid-scrub.
--
-- One-shot: consumed by the next `record`, so a stale expectation cannot keep
-- suppressing real forgets afterwards.
local expected_seek = { [0] = nil, [1] = nil }

function PhaseFeed.expect_seek(player, cframe)
  expected_seek[player] = cframe
end

-- BOTH SEATS, and this exists as a function so there is one place that knows
-- it must be both.
--
-- `expected_seek` is per player because `record` is, but THE MACHINE IS NOT:
-- one `rewind.seek` moves both players' timelines, so on the landing tick both
-- feeds see the same backwards jump in the game's counter. Announcing to one
-- leaves the other to conclude "the machine was moved under us by something
-- unrelated" and call `forget` -- and the tape comes back from a scrub with
-- one player's past intact and the other's empty, which reads as a rendering
-- bug in the half that is actually correct.
--
-- It was a loop inside scrub-live.lua, which was fine while a scrub was the
-- only thing that jumped. It is here now because the announcement arrives
-- through scripts/core/machine-jump.lua from whichever producer moved the
-- machine, and the fan-out is phase-feed's own rule rather than any one
-- producer's.
PhaseFeed.PLAYERS = { 0, 1 }

function PhaseFeed.expect_seek_all(cframe)
  for _, p in ipairs(PhaseFeed.PLAYERS) do PhaseFeed.expect_seek(p, cframe) end
end

local function new_ring(n)
  local r = { n = n, count = 0, cursor = 0, seq = 0, hi = nil, slot = {} }
  for i = 1, n do
    r.slot[i] = { seq = nil, frame = nil, cframe = nil, first = nil,
                  label = nil, kind = nil, reason = nil, actionable = nil }
  end
  return r
end

PhaseFeed.history = { [0] = new_ring(PhaseFeed.HISTORY_TICKS),
                      [1] = new_ring(PhaseFeed.HISTORY_TICKS) }

-- The lane a player is actually IN this tick: the first one already running.
-- The model emits lanes in time order, so the first with `start == 0` is the
-- current phase. nil when nothing is running, which is a real answer.
local function running_lane(m)
  for _, l in ipairs(m.lanes) do
    if (l.start or 0) == 0 then return l end
  end
  return nil
end

-- Append one observed tick.
--
-- TWO COUNTERS, AND THEY ANSWER DIFFERENT QUESTIONS.
--
--   `seq`   ours, monotonic, one per recorded tick. This is the ORDERING and
--           the adjacency: entries differing by 1 in seq are adjacent ticks.
--   `frame` the game's own counter (Frameskip.COUNTER_ADDR). Recorded because
--           ours cannot see a savestate load or a rollout -- it just carries on
--           counting, describing a history that never happened.
--
-- IT IS A FRAME COUNTER, NOT A TICK COUNTER, and that is why it is not used for
-- adjacency. VSAV computes one to two logic ticks per emulated frame, so at
-- speed > 0 two consecutive ticks can carry the SAME value. Using it to order
-- or de-duplicate would silently merge those two ticks into one -- the ~2x
-- error this repo keeps paying for, arriving through the back door. It is used
-- only for the one thing it is reliable for: a BACKWARDS jump means the machine
-- was moved under us, so everything older is no longer history that led to now.
function PhaseFeed.record(player, frame, m, cframe, obs_body)
  local r = PhaseFeed.history[player]
  if not r then return end
  -- THE MACHINE MOVED UNDER US. A backwards jump in the game's own counter,
  -- beyond what its 0..255 wrap explains, means a savestate load or a rollout:
  -- the history before it did not lead to now, and the edge detector's `prev`
  -- belongs to a timeline that no longer exists.
  local last = r.slot[r.cursor > 0 and r.cursor or r.n]
  local announced = expected_seek[player]
  expected_seek[player] = nil
  if frame and (r.hi == nil or frame > r.hi) then r.hi = frame end
  if last and last.frame and frame and frame < last.frame then
    -- A BACKWARDS JUMP IS NOT NECESSARILY A LOAD, and reading it as one cost
    -- the whole past half of the tape.
    --
    -- `frame` is the game's own counter and it is MASKED TO 0-31
    -- (scripts/state/frameskip.lua, COUNTER_ADDR), so it wraps every 32 ticks.
    -- The rule here used to be "backwards by more than 8 means the machine
    -- moved", which 31 -> 0 satisfies -- so the history ring was being wiped
    -- roughly every 32 ticks and the visible past could never exceed about a
    -- second, however deep the ring was. The symptom is a tape that looks like
    -- it is working and simply never remembers much, which is why a spec found
    -- it and playing never would.
    --
    -- SELF-CALIBRATING, because the modulus is a property of the game rather
    -- than something to hardcode twice: a jump is a WRAP when it goes from near
    -- the highest value ever seen to near zero. Anything else is the machine
    -- being moved.
    local wrap = (r.hi ~= nil) and (last.frame >= r.hi - 3) and (frame <= 3)
    -- ...and a scrub is exempt regardless. A seek moves the playhead INTO
    -- history we already hold; a savestate load moves it somewhere unrelated.
    -- Same backwards jump, opposite correct response.
    if not wrap and announced == nil then PhaseFeed.forget(player) end
  end
  r.cursor = (r.cursor % r.n) + 1
  local e = r.slot[r.cursor]
  local l = running_lane(m)
  r.seq = (r.seq or 0) + 1
  e.seq    = r.seq
  e.frame  = frame
  -- THE CLOCK THE REWIND RING IS KEYED BY, and it is not the one above.
  --
  -- `lua_rewind.cpp`'s own header is emphatic: "FRAME NUMBERS ARE THE
  -- CALLER'S. The ring is keyed by whatever clock was passed to RewindCapture -
  -- run.cpp passes SpecConfirmedFrame() ... emu.framecount() is NOT it."
  -- `frame` above is the GAME's 0..255 counter, which wraps and is only fit for
  -- spotting a backwards jump. Keying a scrubber off it would seek to a frame
  -- number that means nothing to the ring.
  --
  -- `first` IS THE GRANULARITY, in one boolean. The ring captures at the TOP of
  -- RunFrame, before SpecStep, so it holds the machine as it was BEFORE the
  -- first logic tick of that frame. VSAV computes one to two ticks per frame,
  -- so the second tick of a frame HAS NO STATE -- seeking to its frame lands
  -- one tick early. Recording which tick was first is what lets the tape say so
  -- instead of quietly moving the user.
  e.cframe = cframe
  e.first  = (cframe ~= nil) and (cframe ~= r.last_cframe) or false
  r.last_cframe = cframe
  e.label  = l and l.label or nil
  e.kind   = l and l.kind or nil
  e.reason = m.reason and m.reason.code or nil
  -- WHAT THE MODEL CLAIMED AT THIS TICK, kept deliberately. It is one field and
  -- it is what would let the strip show a prediction DISAGREEING with what
  -- happened as it slides left -- "at tick T we said free in N" against when
  -- the player actually became free. Not built; recording it is what stops the
  -- data structure foreclosing it.
  e.actionable = m.actionable and m.actionable.exact and m.actionable.frames or nil
  -- WHAT THIS PLAYER'S BODY WAS DOING ON THIS TICK, as one word from
  -- scripts/state/body-lane.lua -- or nil, which is standing-and-not-guarding
  -- AND an unreadable byte, deliberately (see that module).
  --
  -- STORED RESOLVED rather than as the two raw bytes. The alternative is
  -- keeping both bytes on every ring entry and deriving on the way out, which
  -- doubles this ring's per-tick cost to preserve a distinction nothing
  -- downstream uses: the tape draws the state, and `BodyLane.detail` is for
  -- probes, which read the live bytes rather than the ring.
  --
  -- A FIFTH ARGUMENT, optional, so the four existing callers in scripts/probes
  -- keep working unchanged and simply record no body state.
  e.body = obs_body
  if r.count < r.n then r.count = r.count + 1 end
end

-- ---------------------------------------------------------------------
-- EVENTS -- things that HAPPENED, as against things being endured
-- ---------------------------------------------------------------------
--
-- A SPAN SAYS WHAT A PLAYER IS COMMITTED TO; AN EVENT SAYS WHAT JUST HAPPENED.
-- Both live on the tape, both are placed by the same rule (their tick's
-- distance from now), and together they are what makes this an all-state
-- viewer rather than a countdown: "you are in 24 ticks of roll slide" and "you
-- got swept 40 ticks ago" are different questions.
--
-- NO NEW FEED, DELIBERATELY. Every byte below is already read by `observe`
-- above, once per logic tick, for the models. An event is an EDGE in that
-- existing sample -- which is also why they land on the tick clock for free,
-- rather than being sampled per frame and missing one tick in two at turbo.
--
-- `blocked` vs `hit` is GET_HIT_TYPE (+0x054) == 0xFF, which is this thread's
-- own [ROM] finding: `move.b #$FF, 0x54(a1)` at 0x0183FC on the block arm,
-- read back at 0x02381E / 0x02383C. It is the only firm discriminator in the
-- struct -- the ACTION_STATE dwords cannot separate them, because they differ
-- only in a phase counter that both states pass through.
local BLOCK_SENTINEL = 0xFF

-- EVERY KIND `detect_events` CAN PUSH -- the DECLARED vocabulary.
--
-- IT EXISTS SO A CONSUMER CANNOT SILENTLY FALL BEHIND. `scripts/state/tape-marks.lua`
-- ranks these for display, and without a list to assert against, a sixth kind
-- added below would sort last by accident in the marks list and draw in the
-- legend's fallback grey with nothing saying so. That is drift this repo has
-- paid for before: `committed`, `free` and `skipped` were the three keys the
-- legend advertised and `key_for` could not name.
--
-- NOT USED BY `detect_events` ITSELF, deliberately. Pushing `K[1]` instead of
-- "attack" would make the pushed string depend on this table's ORDER, so a
-- reorder here would silently change what the detector emits -- a worse bug
-- than the one being prevented. The two are held together by a spec that drives
-- each branch and asserts the kinds actually pushed are exactly this set, which
-- catches a typo in either place rather than only a missing entry in one.
PhaseFeed.EVENT_KINDS = { "attack", "hit", "blocked", "knockdown", "downed" }

PhaseFeed.EVENT_TICKS = 100

local function new_events(n)
  local r = { n = n, count = 0, cursor = 0, slot = {} }
  for i = 1, n do r.slot[i] = { seq = nil, kind = nil, label = nil } end
  return r
end

PhaseFeed.events = { [0] = new_events(PhaseFeed.EVENT_TICKS),
                     [1] = new_events(PhaseFeed.EVENT_TICKS) }

local prev = { [0] = {}, [1] = {} }

-- FORGET EVERYTHING ABOUT THIS PLAYER'S PAST.
--
-- Called when the machine is moved under us -- a savestate load, a rollout --
-- and the reason it must exist is that `prev` is what edge detection compares
-- against. A stale `prev` against a fresh state is not a neutral starting
-- point: it is a comparison between two unrelated timelines, and EVERY byte
-- that happens to differ reads as a rising edge. The symptom is a burst of
-- phantom hits and knockdowns on the first tick after every load, which on the
-- tape is indistinguishable from a real exchange.
--
-- Found by the spec that asserts a first sample emits nothing, which failed
-- because `prev` had survived from an earlier case.
-- START OVER: rebuild this player's rings at the CONFIGURED size.
--
-- WHY THIS EXISTS SEPARATELY FROM `forget`. `forget` says "the history I hold is
-- not the history that led to now" and keeps the rings themselves -- it is a
-- runtime event. This says "give me the rings as if the module had just
-- loaded", which nothing at runtime needs and every test does.
--
-- IT EXISTS BECAUSE ITS ABSENCE CAUSED A BUG. Without a supported way to start
-- clean, `phase_strip_spec` hand-rolled its own replacement rings -- at n = 8,
-- and missing `hi` and `last_cframe`, which `record` writes. Those 8-slot rings
-- then LEAKED into every spec file that ran afterwards, so `scrub_spec` was
-- silently recording 32 ticks into 8 slots and two of its cases failed in the
-- suite while passing alone. The rings are module-level singletons; the only
-- safe way to offer that is to own the reset rather than leave callers to
-- reconstruct internals that will drift.
--
-- NO SIZE PARAMETER, DELIBERATELY. A test that could ask for a small ring is a
-- test that can leak a small ring, which is the defect this replaces. A spec
-- that wants to exercise wrap-around should assert on counts against
-- HISTORY_TICKS, not shrink the ring.
function PhaseFeed.reset(player)
  if player == nil then
    PhaseFeed.reset(0); PhaseFeed.reset(1); return
  end
  PhaseFeed.history[player] = new_ring(PhaseFeed.HISTORY_TICKS)
  PhaseFeed.events[player]  = new_events(PhaseFeed.EVENT_TICKS)
  prev[player] = {}
  expected_seek[player] = nil
end

function PhaseFeed.forget(player)
  prev[player] = {}
  local r = PhaseFeed.events[player]
  if r then r.count, r.cursor = 0, 0 end
  local h = PhaseFeed.history[player]
  -- `hi` GOES TOO. It is calibration about the counter on THIS timeline, and a
  -- high-water mark carried across a load makes the next wrap unrecognisable --
  -- which forgets again, which keeps the mark stale. A spec caught exactly that
  -- loop: a ring that had once seen frame 50 stopped recognising the 31 -> 0
  -- wrap and wiped itself every lap.
  if h then h.count, h.cursor, h.hi = 0, 0, nil end
end

-- Both seats, for the same reason expect_seek_all covers both: a jump that
-- brought a FOREIGN timeline invalidates every seat's history, not the one the
-- caller happened to name.
function PhaseFeed.forget_all()
  for _, p in ipairs(PhaseFeed.PLAYERS) do PhaseFeed.forget(p) end
end

local function push_event(player, seq, kind, label)
  local r = PhaseFeed.events[player]
  if not r then return end
  r.cursor = (r.cursor % r.n) + 1
  local e = r.slot[r.cursor]
  e.seq, e.kind, e.label = seq, kind, label
  if r.count < r.n then r.count = r.count + 1 end
end

-- Edges in this tick's sample against the last. Returns nothing; pushes.
--
-- ORDER MATTERS ONLY IN ONE PLACE: `blocked` and `hit` are the same edge
-- (entering the reaction machine) discriminated by one byte, so they are
-- emitted from one branch rather than two that could both fire.
function PhaseFeed.detect_events(player, seq, s)
  local p = prev[player]
  local was = p.seen
  p.seen = true

  if was then
    -- A MOVE CAME OUT. IS_ATTACKING's own run is the commitment (measured: its
    -- run equals the animation block's end exactly), so its rising edge is the
    -- initiation.
    if (s.attacking or 0) ~= 0 and (p.attacking or 0) == 0 then
      push_event(player, seq, "attack", nil)
    end
    -- CONTACT. Status 1 (+0x005) entering 0x02 is "hurt or block"; the
    -- sentinel says which.
    if (s.st2 or 0) == 0x02 and (p.st2 or 0) ~= 0x02 then
      push_event(player, seq,
                 (s.hit_type == BLOCK_SENTINEL) and "blocked" or "hit", nil)
    end
    -- THE TWO KNOCKDOWN MACHINES, by their own dispatch value.
    if (s.substate or 0) == 4 and (p.substate or 0) ~= 4 then
      push_event(player, seq, "knockdown", nil)
    end
    if (s.substate or 0) == 10 and (p.substate or 0) ~= 10 then
      push_event(player, seq, "downed", nil)
    end
  end

  p.attacking, p.st2, p.substate = s.attacking, s.st2, s.substate
end

-- Events as tick OFFSETS from the newest recorded tick -- the shape the tape
-- wants, since a tape places everything by distance from now. Newest last.
-- Offsets are <= 0: an event is something that has already happened.
function PhaseFeed.recent_events(player)
  local r, h = PhaseFeed.events[player], PhaseFeed.history[player]
  local out = {}
  if not (r and h and h.seq) then return out end
  for i = 1, r.count do
    local idx = ((r.cursor - r.count + i - 1) % r.n) + 1
    local e = r.slot[idx]
    if e.seq then
      out[#out + 1] = { kind = e.kind, label = e.label, at = e.seq - h.seq }
    end
  end
  return out
end

-- Oldest-first, as a plain array of at most `count` entries. Pure read; the
-- entries are the ring's own tables, so a caller must not hold them past the
-- next tick.
function PhaseFeed.recent(player)
  local r = PhaseFeed.history[player]
  local out = {}
  if not r then return out end
  for i = 1, r.count do
    -- cursor points at the NEWEST, so walk back and emit forwards.
    local idx = ((r.cursor - r.count + i - 1) % r.n) + 1
    out[i] = r.slot[idx]
  end
  return out
end

-- The panel's lane-kind enum is about COLOUR, not meaning: it has four bands
-- and the two models between them emit thirteen kinds. So this maps intent
-- onto the nearest available band rather than inventing a fifth.
--
--   envelope  a window running down -- the default, and what most phases are
--   freeze    ACTIVE frames. Not an arbitrary pick: an active frame connecting
--             is precisely what produces hit-freeze, so the band already means
--             "the moment of contact" in the panel's own model.
--   stun      committed and unable to act -- recovery, the hurt reaction,
--             block-stun
--   invuln    the reversal window
local function lane_kind(kinds, k)
  local K = PhaseModel.KIND
  if k == WakeupModel.KIND.reversal then return kinds.invuln end
  if k == WakeupModel.KIND.airborne then return kinds.freeze end
  if k == K.active then return kinds.freeze end
  if k == K.recovery or k == K.hurt or k == K.blockstun then return kinds.stun end
  return kinds.envelope
end

PhaseFeed.lane_kind = lane_kind

-- One player's observed tick, in the shape the models expect. Reads only
-- fields memory-map.lua owns; no address is written out here.
--
-- THE KEYS MATCH scripts/state/observers.lua's, deliberately. A probe reducing
-- a RECORDING can then feed the same model the same shape with no translation
-- layer between them -- which is what lets an offline check exercise the live
-- code path rather than a paraphrase of it.
local function observe(base)
  local P = MemoryMap.Player
  local o = {
    char      = memory.readbyte(base + P.CHAR_ID),
    substate  = memory.readbyte(base + P.MOVE_SUBSTATE),
    landed    = memory.readbyte(base + P.LANDED_STATE),
    air       = memory.readbyte(base + P.AIR_STATE),
    hit_type  = memory.readbyte(base + P.GET_HIT_TYPE),
    kd_type   = memory.readbyte(base + P.KNOCKDOWN_TYPE),
    roll_dir  = memory.readbyte(base + P.ROLL_DIRECTION),
    roll_norm = memory.readbyte(base + P.ROLL_FACING_NORM),
    timer     = memory.readbyte(base + P.DOWN_TIMER),
    freeze    = memory.readbyte(base + P.HITFREEZE_TIMER),
    -- The animation cursor and the integrator's inputs, so the model can say
    -- how much of the slide is LEFT rather than only how long it was. Which of
    -- these matters depends on the character's roll mechanism.
    --
    -- `anim` and `anim_t` are now load-bearing for the attacker and the
    -- defender too: they ARE the input to the animation-block walk, so this
    -- one pair drives all three roles.
    anim      = memory.readdword(base + P.ANIM_FRAME_PTR),
    anim_t    = memory.readbyte(base + P.ANIM_TIMER),
    y_full    = memory.readdword(base + P.Y_POS),
    y_vel     = memory.readdword(base + P.Y_VELOCITY),
    y_acc     = memory.readdword(base + P.Y_ACCELERATION),
    floor     = memory.readword(base + P.FLOOR_Y),
    -- The phase model's role selector and the defender's two clocks. `st2` is
    -- +0x005 under the name the `action` observer group already uses, so the
    -- live shape and the recorded shape stay interchangeable.
    attacking = memory.readbyte(base + P.IS_ATTACKING),
    st2       = memory.readbyte(base + P.BLOCKING_OR_HIT_FLAG),
    -- STATUS 2 (+0x006), and without it the defender's curve gate is dead.
    --
    -- `st2` above is +0x005 -- Status ONE -- under the name the `action`
    -- observer group has always used. Status TWO is a different byte and it is
    -- the one that says whether the pushback walk has started: the dispatch at
    -- 0x0247F2 is reached only on +0x006 == 2, and 0x0243E4 holds it at 0 while
    -- HITFREEZE_TIMER counts down. Omitting it makes `PhaseModel.walking`
    -- return false forever, which withholds every defender figure rather than
    -- reporting a wrong one -- safe, silent, and completely useless.
    status2   = memory.readbyte(base + P.ACTION_SUB_STATE),
    pushback  = memory.readword(base + P.PUSHBACK_TIMER),
    strength  = memory.readbyte(base + P.MOVE_STRENGTH_RECEIVED),
    blockstun = memory.readbyte(base + P.BLOCK_STUN_TIMER),
    -- THE TWO BYTES THE BODY RIBBON IS DERIVED FROM. Read here rather than in
    -- a second sampler for the reason `detect_events` gives about itself: this
    -- function already runs once per LOGIC TICK, so anything derived from it
    -- lands on the tick clock for free, and a per-frame sampler would miss one
    -- tick in two at turbo.
    --
    -- `crouch` is IS_CROUCHING (+0x121), a plain player byte.
    crouch    = memory.readbyte(base + P.IS_CROUCHING),
  }
  -- `guard_frame` IS A DEREFERENCE, not a player offset, which is the whole
  -- reason it is read here instead of in the table above. It is frame+0x0B of
  -- the animation entry ANIM_FRAME_PTR is pointing at -- data in ROM, so it
  -- never changes for a given frame; what changes is which frame you are on.
  --
  -- THE POINTER IS TESTED FIRST. `anim` is sampled a field earlier and can be
  -- 0 (nothing loaded) or mid-write, and reading through a bad pointer returns
  -- a byte that looks exactly like a real guard kind -- a value of 1, 2 or 3
  -- from anywhere in the bus would paint "you were blocking" over a tick
  -- nobody blocked on. So an implausible pointer yields NIL, and every module
  -- downstream of this treats a non-byte as "not readable" rather than as
  -- "not guarding". The floor is the start of ROM; below it the value is not a
  -- pointer into an animation table at all.
  if AnimBlock.ptr_plausible(o.anim) then
    o.guard_frame = memory.readbyte(o.anim + AnimBlock.OFF.GUARD)
  end
  return o
end

PhaseFeed.observe = observe

-- WHICH OF THE TICKS AHEAD WILL NEVER BE DRAWN.
--
-- Read here rather than in the panel for the same reason the lane rules are:
-- it is a rule about the GAME (a 32-bit pattern indexed by the tick counter),
-- and it already exists, specced, in scripts/state/frameskip.lua. The panel
-- gets an answer, not a second implementation to keep in agreement.
--
-- THIS MATTERS MORE FOR ATTACK PHASES THAN IT DID FOR WAKEUP. Demitri's 5HP is
-- active for three ticks; at speed 8 one tick in four is computed and never
-- drawn, so an active window can pass with a third of it invisible -- hit
-- testing the whole time. A wakeup phase is 20 to 28 ticks and survives that;
-- a 2-tick window does not. Shading them is the only way it is visible at all.
--
-- Bounded at 32 because that is the pattern's period AND the width the panel
-- stores; past it the honest answer is "no claim", which `skip_span` carries.
local SKIP_HORIZON = 32

local function skips_ahead(extent)
  if not (extent and extent > 0) then return nil, 0 end
  local speed = memory.readbyte(Frameskip.SPEED_ADDR)
  local tick  = memory.readbyte(Frameskip.COUNTER_ADDR)
  local n = extent < SKIP_HORIZON and extent or SKIP_HORIZON
  local list = Frameskip.upcoming_skips(speed, tick, n)
  -- nil means the speed has no known pattern. Publishing an empty list there
  -- would claim every one of those ticks is drawn, which is a stronger
  -- statement than "I do not know".
  if not list then return nil, 0 end
  return list, n
end

--[[ Publish both players.

  `record` is true for the tick clock's own call and FALSE for a rebuild after
  the machine jumped -- see PhaseFeed.republish below. Everything else is
  identical on purpose: two ways of producing a publication is two things to
  keep in agreement, and the panel would have no way to tell which one drew it.
]]
local function pass(record)
  if type(vsav) ~= "table" or not vsav.publishlanes then return 0 end
  local kinds = vsav.lanekinds()
  -- Hoisted out of the loop: the block walk calls this once per frame record,
  -- twice per tick, and this hook runs on every logic tick.
  local read_byte = function(a) return memory.readbyte(a) end

  local models = {}
  local published = 0
  for player, base in ipairs({ MemoryMap.P1_BASE, MemoryMap.P2_BASE }) do
    local obs0 = observe(base)
    local m = PhaseModel.lanes(obs0, read_byte)
    models[player] = m
    -- WHY THERE IS NOTHING TO DRAW, kept Lua-side.
    --
    -- `vsav.publishlanes` is a per-player binding with no field for this
    -- (fbneo-rr src/burner/lua/lua_vsav.cpp), and inventing a C++ change to
    -- carry one string is the wrong trade -- the same call this module already
    -- makes for frame advantage. So it lives here and scripts/ui/phase-strip.lua
    -- reads it back, exactly as it reads `advantage`.
    --
    -- INDEXED 0/1 to match the panel and the strip, not 1/2 like the loop.
    -- NOT STICKY, deliberately, unlike `last_exchange`: this describes THIS
    -- tick, and a remembered "cannot say" shown over a live projection would be
    -- the frozen-projection hazard the top of this file expires publications to
    -- avoid.
    PhaseFeed.reason[player - 1] = m.reason
    local obs = obs0
    -- ONLY ON THE TICK CLOCK. A rebuild after a machine jump publishes the
    -- landing tick's model without APPENDING it: the machine has moved back
    -- into ticks this ring already holds, and recording again would put a tick
    -- on the tape that never happened -- the past changing under a rewind,
    -- which is the one thing a scrub must not do.
    if record then
      PhaseFeed.record(player - 1, memory.readbyte(Frameskip.COUNTER_ADDR), m,
                       (type(emu) == "table" and emu.frame_confirmed)
                         and emu.frame_confirmed() or nil,
                       -- The body state for THIS tick, derived from the same
                       -- sample the models were built from -- not a second read,
                       -- so the ribbon cannot disagree with the lanes about which
                       -- tick it is describing.
                       -- `air` is AIR_STATE (+0x038), already sampled above for
                       -- the models -- NOT a second read, for the same reason
                       -- the other two are not.
                       BodyLane.of{ crouch_byte = obs0.crouch,
                                    frame_guard_byte = obs0.guard_frame,
                                    air_state = obs0.air })
      -- AFTER `record`, so the ring's `seq` is this tick's and an event lands on
      -- the tick it happened rather than the one before it.
      PhaseFeed.detect_events(player - 1,
                              PhaseFeed.history[player - 1].seq, obs)
    end
    local lanes = {}
    for i, l in ipairs(m.lanes) do
      lanes[i] = {
        label   = l.label,
        -- nil, NOT 0, when the model has no figure. The binding renders a
        -- missing count as pending; a zero would read as "free next tick",
        -- which is the opposite of what the model is saying.
        frames  = l.frames,
        -- WHERE THE SEGMENT STARTS. Rebuilding the lane by naming its fields
        -- means a field left out is silently dropped, and this one was: the
        -- model chained its offsets, `span` (passed separately) still showed
        -- the full 35-tick extent, and every lane arrived at the panel with
        -- start 0 -- drawn from a common edge, which is the exact bug the
        -- offsets exist to fix. The same shape of mistake dropped
        -- own_ground_test out of decoded_for earlier.
        start   = l.start,
        kind    = lane_kind(kinds, l.kind),
        pending = l.pending,
      }
    end
    -- Over the projection's own extent: shading ticks beyond what is being
    -- claimed would decorate time the model says nothing about.
    local skips, skip_span = skips_ahead(m.span)

    vsav.publishlanes{
      player = player - 1,           -- ipairs is 1-based, the panel is 0-based
      lanes  = lanes,
      span   = m.span,
      skips      = skips,
      skip_span  = skip_span,
      actionable = m.actionable and {
        frames = m.actionable.exact and m.actionable.frames or nil,
        exact  = m.actionable.exact,
      } or nil,
    }
    published = published + 1
  end

  -- FRAME ADVANTAGE, which is a property of the PAIR and so has nowhere to go
  -- in `publishlanes` -- that binding is per-player and has no field for it
  -- (fbneo-rr src/burner/lua/lua_vsav.cpp). Rather than invent a C++ change to
  -- carry one number, it is computed here, where both models exist in the same
  -- pass, and read back by scripts/ui/phase-strip.lua.
  --
  -- IT IS NOT RECOMPUTED BY THE STRIP. That is the same rule the strip already
  -- follows for lanes: two surfaces computing the same thing separately is how
  -- they come to disagree. The strip could not reproduce this one anyway --
  -- `actionable.frames` is stripped above unless the claim is exact, and an
  -- advantage between two inexact terms is still worth showing as inexact.
  --
  -- NO STALENESS STAMP OF ITS OWN, deliberately. The strip draws this only when
  -- BOTH players have a fresh publication, and a fresh publication means this
  -- line ran within the panel's own 8-tick window. A second freshness clock
  -- would be a second thing to keep in agreement.
  PhaseFeed.advantage = PhaseModel.exchange(models[1], models[2])

  -- THE LAST INTERACTION, KEPT. `advantage` is nil the moment the exchange
  -- ends, which is roughly the moment you have time to read it -- during the
  -- exchange you are playing, not studying a number. So the last non-nil one is
  -- held here until another replaces it.
  --
  -- IT IS NEVER CLEARED BY A NEUTRAL TICK, deliberately. "What just happened"
  -- stays answerable for as long as nothing else has happened; a field that
  -- blanked after a second would be unreadable for the same reason the live
  -- one is.
  --
  -- It is a SEPARATE field rather than a stickier `advantage`, so a consumer
  -- cannot mistake a remembered figure for a live one. That distinction has to
  -- survive to the screen: `phase-feed.lua` expires publications precisely
  -- because a frozen projection looks exactly like a live one, and this is the
  -- same hazard one layer up.
  if PhaseFeed.advantage then
    PhaseFeed.last_exchange = PhaseFeed.advantage
  end
  return published
end

-- Publish both players. Call once per logic tick.
function PhaseFeed.publish()
  return pass(true) > 0
end

--[[ REBUILD THE PUBLICATION AFTER THE MACHINE JUMPED. Returns how many players
  were published (2 in a match, 0 when this build has no publish binding).

  THE DEFECT IT CLOSES, and it is the user's own diagnosis -- "maybe it needs to
  rerun some code on load re: timeline". `[MEASURED 2026-08-08]`
  scripts/probes/engine/investigate_scrub_blanks_the_tape.lua.

  Every publication fbneo-rr stores is stamped with the GAME's tick counter
  (0xFF8081) and rejected when `((now - stamp) + 256) % 256` exceeds 8 ticks
  (src/burner/vsav_timeline_record.cpp:416, and the same test three more times
  in src/burner/margin_publish.cpp). A rewind seek moves that byte BACKWARDS:
  measured 218 -> 187 on a 31-tick scrub, which the age test reads as 225 ticks
  old. So the projection every surface reads -- the timeline panel, the phase
  strip, the margin tape -- is refused the instant the machine jumps, for any
  backwards seek from 1 to 247 ticks. The run above shows it plainly:
  `stored=yes fresh=NO`. Nothing was lost; it is hidden by its own clock.

  ORDINARILY THAT LASTS ONE TICK, because the next tick republishes. A SCRUB IS
  NOT ORDINARY: scripts/state/scrub-live.lua pauses the machine on the frame it
  landed on, so no tick runs, so nothing republishes, and the tape stays blank
  until the user resumes. Re-stamping HERE fixes the whole paused window in one
  call -- `now` is frozen at the landing tick too, so a publication stamped at
  that tick reads as age 0 for as long as the pause lasts.

  IT DOES NOT WRITE HISTORY. `pass(false)` skips `record` and `detect_events`:
  the machine has jumped back INTO ticks this ring already holds, and appending
  the landing tick again would add a tick that never happened. The past does not
  change under a rewind; only the playhead moves.

  Wired in scripts/hooks/machine-jump-policy.lua on `anchors_survive`, which is
  false for every jump -- a savestate load lands on an unrelated tick count and
  strands the stamp exactly as a seek does.
]]
function PhaseFeed.republish()
  return pass(false)
end

-- Attach to the tick clock, THROUGH THE FRAMESKIP SERVICE.
--
-- NOT memory.registerexec, which stores ONE function per address and would
-- silently replace the frameskip service's hook on MAIN_LOOP_POST_DISPATCH --
-- the app's entire tick clock. (fbneo-rr now also ships memory.hookexec, which
-- shares an address properly and returns an unsubscribe; either would be safe.
-- This rides the service because that is where the frameskip data comes from
-- and because scripts/dev/recorder.lua already does.)
--
-- The service hooks 0x008E26, which is POST-dispatch: the tick's logic has
-- already run, so a sample taken here is this tick's state rather than the
-- previous one's.
--
-- Returns an unsubscribe function, or nil when there is nothing to attach to.
function PhaseFeed.attach()
  if type(vsav) ~= "table" or not vsav.publishlanes then return nil end
  local frameskip = require 'scripts.core.frameskip-service'
  if not (frameskip and frameskip.get_current_frame_frameskip_data) then return nil end
  return frameskip.get_current_frame_frameskip_data():subscribe(function()
    PhaseFeed.publish()
  end)
end

return PhaseFeed
