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

local function new_ring(n)
  local r = { n = n, count = 0, cursor = 0, seq = 0, slot = {} }
  for i = 1, n do
    r.slot[i] = { seq = nil, frame = nil, label = nil, kind = nil,
                  reason = nil, actionable = nil }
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
function PhaseFeed.record(player, frame, m)
  local r = PhaseFeed.history[player]
  if not r then return end
  -- THE MACHINE MOVED UNDER US. A backwards jump in the game's own counter,
  -- beyond what its 0..255 wrap explains, means a savestate load or a rollout:
  -- the history before it did not lead to now, and the edge detector's `prev`
  -- belongs to a timeline that no longer exists.
  local last = r.slot[r.cursor > 0 and r.cursor or r.n]
  if last and last.frame and frame and frame < last.frame
     and (last.frame - frame) > 8 then
    PhaseFeed.forget(player)
  end
  r.cursor = (r.cursor % r.n) + 1
  local e = r.slot[r.cursor]
  local l = running_lane(m)
  r.seq = (r.seq or 0) + 1
  e.seq    = r.seq
  e.frame  = frame
  e.label  = l and l.label or nil
  e.kind   = l and l.kind or nil
  e.reason = m.reason and m.reason.code or nil
  -- WHAT THE MODEL CLAIMED AT THIS TICK, kept deliberately. It is one field and
  -- it is what would let the strip show a prediction DISAGREEING with what
  -- happened as it slides left -- "at tick T we said free in N" against when
  -- the player actually became free. Not built; recording it is what stops the
  -- data structure foreclosing it.
  e.actionable = m.actionable and m.actionable.exact and m.actionable.frames or nil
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
function PhaseFeed.forget(player)
  prev[player] = {}
  local r = PhaseFeed.events[player]
  if r then r.count, r.cursor = 0, 0 end
  local h = PhaseFeed.history[player]
  if h then h.count, h.cursor = 0, 0 end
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
  return {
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
  }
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

-- Publish both players. Call once per logic tick.
function PhaseFeed.publish()
  if type(vsav) ~= "table" or not vsav.publishlanes then return false end
  local kinds = vsav.lanekinds()
  -- Hoisted out of the loop: the block walk calls this once per frame record,
  -- twice per tick, and this hook runs on every logic tick.
  local read_byte = function(a) return memory.readbyte(a) end

  local models = {}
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
    PhaseFeed.record(player - 1, memory.readbyte(Frameskip.COUNTER_ADDR), m)
    -- AFTER `record`, so the ring's `seq` is this tick's and an event lands on
    -- the tick it happened rather than the one before it.
    PhaseFeed.detect_events(player - 1,
                            PhaseFeed.history[player - 1].seq, obs)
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
  return true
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
