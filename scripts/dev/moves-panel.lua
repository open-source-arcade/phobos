--[[
  ImGui panel for the move-data findings, live.

  Everything decoded in docs/character-move-data.md is about state you can
  only see while playing: how far apart the players are, which of a move's
  two proximity variants that distance selects, which 32-byte record the
  current animation frame landed on. As a table it is inert. Walking
  forward and watching the near/far rows flip one at a time is the finding.

  SIX SECTIONS, each pinned to something decoded:

    header      live player+0x8C vs the ROM-derived table address. They must
                agree; a disagreement is a finding about box_tables_from_rom,
                so it is shown rather than assumed away.
    proximity   distance to opponent, each button's threshold, NEAR/FAR, and
                the pixels remaining before it flips.
    record      the active slot and its named fields (memory-map.lua's
                MemoryMap.MoveRecord), plus its annotated move name if one
                exists -- Morrigan and Sasquatch have near-complete maps.
    bounds      a slot id past the character's verified extent goes red.
                "Past the table end" is otherwise completely invisible: the
                bytes there still look like a valid record.
    renda       RENDA_WINDOW and RENDA_COUNTER. renda_step (+0x1C) does
                nothing on an isolated hit because its only reader sits
                behind that window; mashing lights the counter. The
                disproof, demonstrated instead of asserted.
    projectiles active objects and their OWN attack tables. A player box and
                a projectile box live together is the "two boxes, two
                objects" answer on screen.

  HARVEST. Each attack latches (input bits, distance at startup, resulting
  slot). Thirteen characters' thresholds are ROM-derived and validated
  against exactly three published numbers; a session of play turns that into
  a measurement.

  The check is deliberately THRESHOLD-FREE, so it cannot merely confirm the
  number it was handed: one attack must yield at most two slots, adjacent,
  with every near sighting closer than every far one. See observe().

  Draws only. All state is passed in -- thresholds included, so the caller
  decides whether they came from live ROM or a generated table, and the
  maths stays testable against scripts/tests/fake-emulator.lua.
]]

local MemoryMap = require 'scripts.state.memory-map'

local MovesPanel = {}

local WHITE = { 220, 220, 220, 255 }
local DIM   = { 150, 155, 160, 255 }
local HOT   = { 255, 200,  87, 255 }   -- changed this tick
local GREEN = { 143, 227, 136, 255 }
local RED   = { 255, 107, 107, 255 }
local BLUE  = { 130, 190, 255, 255 }
local AMBER = { 255, 176,  59, 255 }   -- derived from ROM
local GHOST = { 120, 124, 138, 255 }   -- estimated, deliberately faint
local PLUM  = { 198, 149, 255, 255 }   -- wakeup / special states

-- Segment colour by CERTAINTY, matching the glyph. Live is bright, derived is
-- amber, estimated is deliberately dimmer than everything around it -- the eye
-- should be drawn to what is known, not to the guess.
MovesPanel.SEG_COLOUR = {
  live = WHITE, derived = AMBER, estimate = GHOST,
}

-- Button order is the threshold table's own index order: the dispatch reads
-- INCOMING_MOVE_STRENGTH and indexes a 3-word punch table, with the kick
-- site adding a base of 6. Punches then kicks, light to heavy.
MovesPanel.BUTTONS = { "LP", "MP", "HP", "LK", "MK", "HK" }

local R = MemoryMap.MoveRecord
local P = MemoryMap.Player

-- Fields worth showing, in the order a reader wants them. Confirmed names
-- first, then the FIELD_* ones -- and the distinction is deliberate: a
-- confident name on an unconfirmed field is how +0x1C spent a year being
-- called a recovery constant.
MovesPanel.FIELDS = {
  { key = "red",    off = R.RED_DAMAGE,      label = "red" },
  { key = "white",  off = R.WHITE_DAMAGE,    label = "white" },
  { key = "tier_a", off = R.STRENGTH_TIER_A, label = "tier" },
  { key = "renda",  off = R.RENDA_STEP,      label = "renda_step" },
  { key = "f16",    off = R.FIELD_16,        label = "f16" },
  { key = "f17",    off = R.FIELD_17,        label = "f17" },
  { key = "f1a",    off = R.FIELD_1A,        label = "f1a" },
  { key = "f1e",    off = R.FIELD_1E,        label = "f1e" },
  { key = "f1f",    off = R.FIELD_1F,        label = "f1f" },
}

-- ---------------------------------------------------------------------
-- Pure logic -- no emulator, no globals
-- ---------------------------------------------------------------------

--[[ Which variant a distance selects, and how far until it flips.

  The dispatch is `if distance > threshold then slot = slot + 1`, i.e. the
  comparison is STRICTLY GREATER: at exactly the threshold you still get the
  near version. Getting that boundary backwards would misreport every move
  by one pixel and look right the rest of the time.
]]
function MovesPanel.variant(distance, threshold)
  if not (distance and threshold) then return nil end
  local far = distance > threshold
  return {
    far = far,
    -- Pixels of movement needed to change the answer. Walking in: how many
    -- until NEAR. Walking out: how many until FAR.
    margin = far and (distance - threshold) or (threshold - distance + 1),
  }
end

-- Resolve the active record from the live animation frame.
function MovesPanel.read_record(mem, base, extent)
  local anim = mem.dword(base + P.ANIM_FRAME_PTR)
  local table_ptr = mem.dword(base + P.MOVE_DATA_TABLE)
  local out = { anim_ptr = anim, table_ptr = table_ptr }
  if not anim or anim == 0 or anim == 0xFFFFFFFF then return out end

  -- The frame's own byte selects the record. Slot 0 is the no-attack-box
  -- placeholder every non-active frame carries, so it is "not attacking",
  -- not "record zero".
  local slot = mem.byte(anim + 0x0A)
  out.slot = slot
  if not slot or slot == 0 then return out end
  if not table_ptr or table_ptr == 0 or table_ptr == 0xFFFFFFFF then return out end

  out.addr = table_ptr + slot * R.SIZE
  out.fields = {}
  for _, f in ipairs(MovesPanel.FIELDS) do
    out.fields[f.key] = mem.byte(out.addr + f.off)
  end
  -- The bounds guard. extent is the record COUNT, so the last valid slot is
  -- extent-1. Reading past it returns bytes that still parse as a record.
  if extent and slot >= extent then
    out.out_of_bounds = true
    out.extent = extent
  end
  return out
end

--[[ Fold one observation into the harvest tally.

  Called on an attack's startup: the raw pressed-input bits identify WHICH
  attack (as a key, not a name), plus the distance the dispatch compared and
  the slot it chose.

  DELIBERATELY THRESHOLD-FREE AND LABEL-FREE. An earlier version keyed this
  on a friendly button name and needed the threshold to bucket near vs far.
  Both were guesses: the input bit layout is undecoded (the pseudocode notes
  only that facing-left remaps the low two attack bits through a table at
  0x0221C8), and using the threshold to classify the observation makes the
  check partly circular -- it would confirm the number it was given.

  The invariant below needs neither, and is what the dispatch actually
  claims:

      one attack yields AT MOST TWO slots;
      they are ADJACENT (far == near + 1);
      and every near sighting is closer than every far sighting.

  A wrong threshold cannot make that pass, which is the point.
]]
function MovesPanel.observe(tally, key, distance, slot)
  if not (key and distance and slot and slot ~= 0) then return tally end
  tally.by_key = tally.by_key or {}
  local b = tally.by_key[key]
  if not b then b = { slots = {} }; tally.by_key[key] = b end

  local s = b.slots[slot]
  if not s then s = { n = 0, min = distance, max = distance }; b.slots[slot] = s end
  s.n = s.n + 1
  if distance < s.min then s.min = distance end
  if distance > s.max then s.max = distance end

  tally.observed = (tally.observed or 0) + 1

  -- Sorted slot list, so "adjacent" and "ordered by distance" are checkable.
  local ids = {}
  for id in pairs(b.slots) do ids[#ids + 1] = id end
  table.sort(ids)
  b.slot_ids = ids

  if #ids < 2 then
    -- One slot seen so far proves nothing: this attack has simply never
    -- been thrown from the other side of its threshold yet.
    b.decided = false
  elseif #ids > 2 then
    b.decided, b.agrees = true, false
    b.why = "more than two variants"
  else
    local lo, hi = b.slots[ids[1]], b.slots[ids[2]]
    local adjacent = (ids[2] == ids[1] + 1)
    local ordered = lo.max < hi.min      -- near always closer than far
    b.decided = true
    b.agrees = adjacent and ordered
    b.near_slot, b.far_slot = ids[1], ids[2]
    if not adjacent then b.why = "slots are not adjacent"
    elseif not ordered then b.why = "far variant seen closer than a near one"
    else b.why = nil end
  end

  tally.agree, tally.mismatch, tally.decided = 0, 0, 0
  for _, bb in pairs(tally.by_key) do
    if bb.decided then
      tally.decided = tally.decided + 1
      if bb.agrees then tally.agree = tally.agree + 1
      else tally.mismatch = tally.mismatch + 1 end
    end
  end
  return tally
end

--[[ Project what happens next to a player who is blocking or being hit.

  Returns an ordered list of segments, each tagged with HOW WELL IT IS KNOWN.
  That tag is the point of this function. A timeline that renders a derived
  quantity and a guess with the same weight is exactly the overclaim this
  project keeps having to retract, so the caller is given no way to draw one
  without also having the label.

    "live"     a counter read straight out of RAM this tick
    "derived"  computed from ROM data -- exact, not an estimate
    "estimate" MEASURED but unexplained; the mechanism is unidentified

  The pushback remainder is genuinely derived: the curve at
  0x0285DE + u16[strength*2] is walked by PUSHBACK_TIMER and ends at the
  first negative byte, so frames_left = #curve - index, full stop.

  The gap between the curve ending and the defender actually being able to
  act is NOT derived. It is measured, and what encodes it is unknown --
  docs/move-record-notes has the disproof of the field that was once believed
  to. It is shown because a timeline that stops at the pushback would imply
  you can act there, which is worse than showing an honest estimate.
]]
-- Measured on BLOCK, light/medium/heavy, indexed by MOVE_STRENGTH_RECEIVED
-- (0x059). Deliberately NOT reused for a hit: those were measured separately
-- and differ, so borrowing the block figure for hitstun would invent a number.
-- A hurt player gets no estimated tail.
--
-- CORRECTED 2026-07-30 from 20/30/38 to 8/13/16. The old figures were counted
-- in frameskip-stream emissions while the stream was double-firing under
-- run-ahead; re-measured on the fixed clock, twice, identical both times
-- (scripts/probes/blockstun/investigate_blockstun_recovery_sweep.lua, Phase 26). Note that
-- halving the old numbers does NOT give these -- that predicts 10/15/19 --
-- because the probe's own phase logic was denominated in the same inflated
-- samples. Re-run the probe; never scale these.
MovesPanel.ACTIONABLE_GAP = { [0] = 8, [1] = 8, [2] = 13, [3] = 16 }

-- Status 2 (ACTION_SUB_STATE) value for the game's automatic guard.
MovesPanel.PROXIMITY_BLOCK = 0x0C

--[[ Timers the shared per-tick ladder at 0x02246E decrements.

  That routine walks 0x147, 0x174, 0x143, 0x158, 0x1AB, 0x15E, 0x160, 0x162
  and decrements each if non-zero -- so every one of them is a genuine
  COUNTDOWN and its remaining frames are exact, not estimated. Worth stating
  because 0x164 sits right next to several of them and is NOT one: it
  ASCENDS, indexing a pushback curve, and was documented as a countdown for
  years before that was corrected.
]]
MovesPanel.LADDER_TIMERS = {
  { off = 0x147, label = "invuln" },
  { off = 0x143, label = "throw invuln" },
  { off = 0x174, label = "reversal" },
}

--[[ LANES: the timeline as concurrent windows, which is what it actually is.

  project() returns SEGMENTS and sums them, and the end-to-end oracle proved
  that model wrong: hitfreeze, blockstun and the pushback curve all start at
  impact and run at the same time, so summing them overstated time-to-actionable
  by up to +7 (Phase 31). Two of those overlaps were patched with `counts_as`,
  which was treating the symptom -- a single row cannot express three
  simultaneous windows at all.

  A lane is one window, measured from NOW, in frames. Every lane shares the
  same origin, so overlap is visible instead of being summed away and the
  longest lane is the envelope.

  UNTIL-ACTIONABLE IS REPORTED WITH ITS CERTAINTY, and the distinction is
  load-bearing rather than decorative:

    * once the pushback curve has begun advancing (index > 0), `#curve - index`
      is EXACT -- verified against the game tick by tick (10, 9, 8, 7 vs
      10, 9, 8, 7).
    * before it begins, NO time-to-actionable is reported at all. The index
      sits pinned at the full curve length while blockstun runs, and that
      number is not a wrong estimate of the answer -- it is not an estimate of
      the answer at all. It is the length of a phase that has not started.
      Measured: pinned at 11 while the truth was 19.

  This was got wrong twice in one session, which is why it is spelled out.
  First the pinned value was published as if exact (summed with blockstun,
  overstating by up to +7). Then it was relabelled a LOWER BOUND, and the
  oracle disproved that within one run -- it exceeds the truth by up to +2 in
  the ticks just before the walk begins. It is neither. So the panel says
  "pending" and shows the lanes it does know, rather than putting a number on
  screen that is out by 8.

  Saying "I do not know yet" is the whole difference between this and
  "20/30/38".
]]
function MovesPanel.lanes(st)
  if not st then return { lanes = {}, span = 0 } end
  local lanes = {}

  local hitfreeze = st.hitfreeze or 0
  local blockstun = st.blockstun or 0
  if hitfreeze > 0 then
    lanes[#lanes + 1] = { kind = "hitfreeze", frames = hitfreeze, how = "live" }
  end
  if blockstun > 0 then
    lanes[#lanes + 1] = {
      kind = st.hurt and "hitstun" or st.proximity and "proximity block" or "blockstun",
      frames = blockstun, how = "live",
    }
  end

  -- *** GATE ON ACTUALLY BEING IN STUN. ***
  -- `#curve - index` is non-zero for a player standing in neutral doing
  -- nothing: MOVE_STRENGTH_RECEIVED is 0, so `curve` is strength 0's table and
  -- `pushback_index` is 0, giving a full curve every frame. Seen live -- both
  -- idle players showed "pushback ? 11" while standing still.
  --
  -- That is the knockdown bug inverted. A blank timeline reads as "act now"
  -- when you are helpless; a populated one reads as "you are stuck" when you
  -- are free. Status 1 == 2 is the game's own answer to "is this player in
  -- hit-or-block", so use it rather than inferring stun from a curve that is
  -- always there.
  local curve, pushback_left = st.curve, 0
  if st.stunned and curve and st.pushback_index then
    pushback_left = #curve - st.pushback_index
    if pushback_left < 0 then pushback_left = 0 end
  end
  local walking = (st.pushback_index or 0) > 0
  if pushback_left > 0 then
    lanes[#lanes + 1] = {
      kind = walking and "until actionable" or "pushback (pending)",
      frames = pushback_left, how = "derived",
      envelope = true, certainty = walking and "exact" or "pending",
    }
  end

  local inv = math.max(st.throw_invuln or 0, st.invuln or 0)
  if inv > 0 and blockstun == 0 then
    lanes[#lanes + 1] = {
      kind = st.waking and "waking (invuln)" or "down (invuln)",
      frames = inv, how = "live",
    }
  end

  local span = 0
  for _, l in ipairs(lanes) do if l.frames > span then span = l.frames end end

  -- A time-to-actionable is reported ONLY when it is exact. Anything else is
  -- "pending": stunned, but how long is not yet knowable from what is on
  -- screen. Callers must handle pending rather than reading `frames`.
  local actionable
  if walking and pushback_left > 0 then
    actionable = { frames = pushback_left, certainty = "exact" }
  elseif pushback_left > 0 or blockstun > 0 or hitfreeze > 0 then
    actionable = { certainty = "pending" }
  end

  return { lanes = lanes, span = span, actionable = actionable }
end

-- Pure LAYOUT: lanes -> rectangles. Separated from drawing so it can be
-- tested without an emulator, a canvas, or a running game -- the renderer
-- below is then thin enough to be read at a glance.
--
-- `frame_px` is derived from the widest lane so the envelope always fills the
-- track: a fixed scale either clips a long stun or wastes most of the width.
function MovesPanel.layout(model, x, y, w, row_h, gap)
  row_h = row_h or 10
  gap = gap or 3
  local out = {}
  local span = math.max(model.span or 0, 1)
  local frame_px = w / span
  for i, l in ipairs(model.lanes) do
    local top = y + (i - 1) * (row_h + gap)
    out[#out + 1] = {
      kind = l.kind, how = l.how, frames = l.frames,
      envelope = l.envelope, certainty = l.certainty,
      x1 = x, y1 = top,
      x2 = x + math.max(1, math.floor(l.frames * frame_px + 0.5)),
      y2 = top + row_h,
    }
  end
  return out, frame_px
end

--[[ One lane as an aligned monospace row.

  PURE, so alignment is tested rather than eyeballed. Three attempts at this
  by eye all shipped something misaligned -- labels running into the track,
  a header colliding with its own first row -- and each was only caught by
  looking at a screenshot afterwards.

  ImGui's default font is fixed-width, so a single pre-formatted string
  guarantees the columns line up. Building the row from several TextColored +
  SameLine calls does NOT: SameLine advances by the drawn width of proportional
  glyphs, so the bars drift apart as the numbers change.

  Every lane is scaled against the SAME span (the longest lane), which is what
  makes overlap readable: bars share an origin and a scale, so a lane that ends
  halfway is visibly half the envelope.
]]
function MovesPanel.lane_row(lane, span, cols)
  cols = cols or 34
  span = math.max(span or 0, 1)
  local filled = math.floor(lane.frames / span * cols + 0.5)
  if filled < 1 then filled = 1 end
  if filled > cols then filled = cols end
  -- Solid for a live counter, '=' for ROM-derived, '.' for a pending window
  -- whose length is known but whose start is not.
  local glyph = lane.certainty == "pending" and "."
    or (lane.how == "derived" and "=" or "#")
  return string.format("%-11s %s%s %3d",
    MovesPanel.SHORT_LANE[lane.kind] or lane.kind,
    string.rep(glyph, filled), string.rep(" ", cols - filled), lane.frames)
end

-- Display names. The model's are precise but long; a lane label has to fit a
-- fixed column or it runs into the track. Presentation only -- the model keeps
-- its exact vocabulary.
MovesPanel.SHORT_LANE = {
  ["hitfreeze"]          = "freeze",
  ["blockstun"]          = "blockstun",
  ["hitstun"]            = "hitstun",
  ["proximity block"]    = "prox block",
  ["until actionable"]   = "ACTIONABLE",
  ["pushback (pending)"] = "pushback ?",
  ["down (invuln)"]      = "down inv",
  ["waking (invuln)"]    = "wake inv",
}

-- SUPERSEDED [2026-08-04], and kept only because one probe still measures it.
--
-- `scripts/state/phase-model.lua` now models both roles with a curve-walk gate,
-- an animation-block walk, and a withholding rule -- and `PhaseModel.exchange`
-- produces the real frame-advantage figure this function could never give. What
-- is below models a DEFENDER only, has no curve-walk gate at all, and does not
-- apply the blockstun/pushback overlap its own comment further down promises.
--
-- NOT DELETED YET, and the reason is worth stating rather than leaving as a
-- silent TODO: `scripts/probes/wakeup/verify_timeline_predicts_actionable.lua`
-- calls it as the thing under test, so removing it means re-running that probe
-- live to decide whether the check moves to `PhaseModel` or retires with the
-- function. That is rig work; deleting the function without it would delete a
-- passing check and call it a cleanup.
--
-- Do not add callers. New work wants `PhaseModel.lanes`.
function MovesPanel.project(st)
  if not st then return {} end
  local segs = {}

  -- HITFREEZE COMES FIRST and freezes BOTH players, so a timeline that skips
  -- it is wrong at the exact moment of impact -- which is the moment anyone
  -- is looking. investigate_move_advantage_sweep.lua subtracts these ticks
  -- explicitly for the same reason.
  --
  -- *** HITFREEZE AND BLOCKSTUN OVERLAP -- they are NOT consecutive. ***
  -- Read out of the ROM, the shared decrement ladder services BLOCK_STUN_TIMER
  -- (0x158) at 0x022492, BEFORE the hitfreeze gate at 0x0224C4
  -- (`tst.b 0x5C(a6) / bne`) that skips only the cancel timers. So blockstun
  -- counts down while the defender is still frozen. Measured live
  -- (scripts/probes/wakeup/investigate_wakeup_and_hitfreeze.lua), Demitri blocking
  -- Morrigan's HP -- both fall together, on 8 of the 10 frozen ticks:
  --
  --     tick  freeze  blockstun            tick  freeze  blockstun
  --       34      11         14              39       5          8
  --       35       9         12              40       3          6
  --       36       8         11              41       2          5
  --       37       7         10              42       1          4
  --       38       6          9              43       0          3
  --
  -- Drawing them end to end and summing said 11 + 14 = 25 ticks to actionable
  -- where the truth is ~14 -- nearly double, on every single hit. Only the
  -- part of hitfreeze that EXTENDS BEYOND blockstun is additional waiting.
  local hitfreeze = st.hitfreeze or 0
  local blockstun = st.blockstun or 0
  local freeze_beyond_stun = hitfreeze > blockstun and (hitfreeze - blockstun) or 0
  if hitfreeze > 0 then
    segs[#segs + 1] = {
      kind = "hitfreeze", frames = hitfreeze, how = "live",
      -- What it contributes to the total, as opposed to what it reads.
      counts_as = freeze_beyond_stun,
      overlaps = blockstun > 0 and math.min(hitfreeze, blockstun) or 0,
    }
  end

  -- BLOCKING_OR_HIT_FLAG is 2 for both blocking and being hit -- an
  -- ambiguity this file has carried for a long time. ACTION_STATE resolves
  -- it: the dword reads 0x02020400 while actually in hitstun.
  local label = st.hurt and "hitstun"
             or st.proximity and "proximity block"
             or "blockstun"
  if blockstun > 0 then
    segs[#segs + 1] = { kind = label, frames = blockstun, how = "live" }
  end

  -- PUSHBACK IS THE ENVELOPE, not a segment that follows the others.
  --
  -- Phase 30 established that the defender becomes actionable exactly when
  -- this curve is exhausted. So its remaining length IS the time to
  -- actionable, and hitfreeze and blockstun both run INSIDE it rather than
  -- before it. The end-to-end oracle
  -- (scripts/probes/wakeup/verify_timeline_predicts_actionable.lua) shows this directly --
  -- when pushback is the only segment the prediction is exact, and every
  -- error appears when another segment is added on top:
  --
  --     tick  predicted  actual  segments
  --       31         24      19  hitfreeze+blockstun+pushback   +5
  --       40         12      10  blockstun+pushback             +2
  --       42          8       8  pushback                        0
  --       43          7       7  pushback                        0
  --
  -- So blockstun gets the same `counts_as` treatment hitfreeze already had:
  -- it displays its real counter, and contributes only what it adds beyond
  -- the envelope. Three concurrent windows summed as if sequential was
  -- overstating time-to-actionable by up to 7 ticks, always in the direction
  -- that makes the defender look more helpless than they are.
  local curve = st.curve
  local pushback_left = 0
  if curve and st.pushback_index then
    pushback_left = #curve - st.pushback_index
    if pushback_left < 0 then pushback_left = 0 end
  end
  if pushback_left > 0 then
    segs[#segs + 1] = { kind = "pushback", frames = pushback_left, how = "derived" }
  end

  -- KNOCKDOWN. A knockdown move (Demitri's 2HK) produces no blockstun, so
  -- everything above finds nothing and the timeline goes BLANK for the whole
  -- down-and-wakeup window -- observed live, and a blank is indistinguishable
  -- from "neutral, act now", which is the opposite of the truth.
  --
  -- The window is not unmeasurable though: THROW_INVULN (0x143) and INVULN
  -- (0x147) run through it and are in the shared decrement ladder at
  -- 0x02246E, so they are EXACT countdowns, not estimates. Observed reading
  -- accurately in the panel while everything around them was blank.
  --
  -- They bound the window rather than define it -- being throw-invulnerable
  -- is not the same as being unable to act -- so this is tagged `live` for
  -- the number and named for what it actually is.
  local inv = math.max(st.throw_invuln or 0, st.invuln or 0)
  if inv > 0 and (st.blockstun or 0) == 0 then
    segs[#segs + 1] = {
      kind = st.waking and "waking (invuln)" or "down (invuln)",
      frames = inv, how = "live",
    }
  end

  -- *** THE "until actionable" ESTIMATE IS GONE. It was measuring the
  -- pushback segment twice. ***
  --
  -- Decoded and then confirmed live (Phase 30). The Status 2 == 0x02 handler
  -- reaches, via +0x140 and LANDED_STATE, a per-tick call to
  -- HitState_PushBack/HitStun (0x027DE4). That routine walks the per-strength
  -- curve at 0x0285DE with PUSHBACK_TIMER (0x164) as an ascending index and
  -- returns "done" the moment the curve byte is negative; its caller at
  -- 0x024A3A then does `addq.b #2, 0x7(a6)`, advancing the defender out of
  -- the stun sub-state. So the curve running out IS the moment of becoming
  -- actionable -- there is no separate recovery timer to estimate.
  --
  -- Measured at the last stunned tick, exactly, three for three:
  --
  --     strength 0 : pushback_index 11 == curve length 11
  --     strength 1 : pushback_index 16 == curve length 16
  --     strength 2 : pushback_index 20 == curve length 20
  --
  -- The `pushback` segment above already reports `#curve - index`, which is
  -- therefore the frames until actionable, exact and ROM-derived. Emitting an
  -- estimate on top of it added the same window a second time -- the same
  -- shape of bug as summing hitfreeze with blockstun, and in the same
  -- direction: it made the defender look more helpless than they are.
  --
  -- ACTIONABLE_GAP is kept only as the historical measurement; nothing reads
  -- it. Do not reintroduce a segment from it.

  -- `counts_as` lets a segment display one number and contribute another --
  -- currently only hitfreeze, which overlaps blockstun rather than preceding
  -- it. Everything else contributes what it shows.
  local total = 0
  for _, sg in ipairs(segs) do
    total = total + (sg.counts_as or sg.frames)
  end
  return segs, total
end

-- One row of a timeline, as text. Solid = live, hatched = derived from ROM,
-- dotted = measured estimate. Distinct on purpose; see project().
local FILL = { live = "#", derived = "=", estimate = "." }

function MovesPanel.bar(segs, scale)
  scale = scale or 1
  local out = {}
  for _, sg in ipairs(segs) do
    -- Draw the contribution, not the reading, so the bar's length matches the
    -- total beside it. An overlapping hitfreeze that is entirely inside
    -- blockstun contributes nothing and draws nothing.
    local width = sg.counts_as or sg.frames
    if width > 0 then
      out[#out + 1] = string.rep(FILL[sg.how] or "?",
                                 math.max(1, math.floor(width / scale)))
    end
  end
  return table.concat(out)
end

--[[ A fold header. Returns whether the section should be drawn.

  The binding has no CollapsingHeader or TreeNode -- checked against
  fbneo-rr/src/burner/lua/lua_imgui.cpp, whose whole surface is Begin/End,
  Button, Checkbox, Selectable, Separator, Spacing, SameLine, Text,
  TextColored, InputText, SliderInt/Float, Image and the tile helpers. So
  folding is a Button that toggles a flag.

  Button rather than the better-looking Selectable because the fake emulator
  can drive a Button (env.imgui.click) and stubs Selectable as always-false,
  which would make the fold itself untestable.

  Sections default to OPEN: a panel that starts collapsed hides the finding.
]]
function MovesPanel.fold(ui, key, label)
  ui.open = ui.open or {}
  if ui.open[key] == nil then ui.open[key] = true end
  if imgui.Button(((ui.open[key] and "[-] ") or "[+] ") .. label) then
    ui.open[key] = not ui.open[key]
  end
  return ui.open[key]
end

--[[ A position gauge: where `value` sits relative to `threshold`.

  The bar spans 0..threshold*2 so the threshold is always at the midpoint and
  the marker's distance from it is readable at a glance -- which is the whole
  question for a proximity normal. ASCII only, deliberately: the default ImGui
  font ships ASCII glyph ranges, and block-drawing characters would render as
  boxes on the very machine this is meant to be watched on.
]]
function MovesPanel.gauge(value, threshold, width)
  width = width or 20
  if not (value and threshold) or threshold <= 0 then return string.rep("-", width) end
  local span = threshold * 2
  local mid = math.floor(width / 2)
  local pos = math.floor((value / span) * width + 0.5)
  if pos < 0 then pos = 0 end
  local past = pos > width - 1
  if past then pos = width - 1 end
  local out = {}
  for i = 0, width - 1 do
    if i == pos then out[#out + 1] = past and ">" or "O"
    elseif i == mid then out[#out + 1] = "|"
    elseif i < pos then out[#out + 1] = "="
    else out[#out + 1] = "." end
  end
  return table.concat(out)
end

-- ---------------------------------------------------------------------
-- Draw
-- ---------------------------------------------------------------------

local function tc(c, s) imgui.TextColored(c[1], c[2], c[3], c[4], s) end

function MovesPanel.draw(st, ui)
  ui = ui or {}
  imgui.SetNextWindowSize(600, 560)
  if not imgui.Begin("VSAV move data") then imgui.End() return ui end

  if not st then
    tc(RED, "no data")
    imgui.End()
    return ui
  end

  -- 1. header ---------------------------------------------------------
  tc(WHITE, string.format("%s  (id 0x%02X)", st.character or "?", st.char_id or 0))
  if st.table_ptr and st.rom_table then
    local ok = st.table_ptr == st.rom_table
    tc(ok and GREEN or RED, string.format(
      "attack table  live 0x%06X   rom 0x%06X   %s   %d slots",
      st.table_ptr, st.rom_table, ok and "agree" or "** DISAGREE **",
      st.extent or 0))
  elseif st.table_ptr then
    tc(WHITE, string.format("attack table  live 0x%06X   %d slots",
      st.table_ptr, st.extent or 0))
  end

  -- 2. proximity ------------------------------------------------------
  imgui.Separator()
  if MovesPanel.fold(ui, "proximity", string.format(
       "PROXIMITY   distance %d px", st.distance or 0)) then
    if st.thresholds then
      tc(DIM, "      near  |=== O marks you, | is the threshold ===|  far")
      for _, name in ipairs(MovesPanel.BUTTONS) do
        local thr = st.thresholds[name]
        local v = MovesPanel.variant(st.distance, thr)
        if v then
          tc(v.far and BLUE or GREEN, string.format(
            "  %-3s %s  thr %3d  %-4s %3d px %s",
            name, MovesPanel.gauge(st.distance, thr, 22), thr,
            v.far and "FAR" or "NEAR", v.margin, v.far and "past" or "to go"))
        else
          tc(DIM, string.format("  %-3s  --", name))
        end
      end
    else
      tc(DIM, "  none -- Anakaris, Hyper Zabel and Oboro Bishamon have no")
      tc(DIM, "  proximity normals; Zabel's only check is on his dash attack")
    end
    imgui.Spacing()
  end

  -- 3/4. active record + bounds guard ---------------------------------
  imgui.Separator()
  local r = st.record
  local rec_open = MovesPanel.fold(ui, "record", "MOVE RECORD" ..
    (r and r.slot and r.slot ~= 0 and string.format("   slot 0x%02X %s",
      r.slot, st.slot_name or "") or "   (idle)"))
  if not rec_open then r = nil end
  if r and r.slot and r.slot ~= 0 and r.addr then
    tc(WHITE, string.format("active record  slot 0x%02X  @ 0x%06X   %s",
      r.slot, r.addr, st.slot_name or ""))
    local f = r.fields or {}
    tc(WHITE, string.format("  red %-4d white %-4d tier %-3d renda_step %d",
      f.red or 0, f.white or 0, f.tier_a or 0, f.renda or 0))
    tc(DIM, string.format("  f16 %-3d f17 %-3d f1a %-3d f1e %-3d f1f %d",
      f.f16 or 0, f.f17 or 0, f.f1a or 0, f.f1e or 0, f.f1f or 0))
    if r.out_of_bounds then
      tc(RED, string.format(
        "  ** slot 0x%02X IS PAST THE VERIFIED EXTENT (%d records) **",
        r.slot, r.extent or 0))
      tc(RED, "  these bytes are not known to be a move record")
    end
  else
    tc(DIM, "active record  -- not attacking --")
  end

  -- 5. renda ----------------------------------------------------------
  imgui.Separator()
  local w, c = st.renda_window, st.renda_counter
  if MovesPanel.fold(ui, "renda", "RENDA") and w then
    tc(w ~= 0 and HOT or DIM, string.format(
      "renda   window %-4d counter %-4d   %s", w, c or 0,
      w ~= 0 and "OPEN -- renda_step accumulates" or "closed -- renda_step inert"))
  end

  -- 6. projectiles ----------------------------------------------------
  imgui.Separator()
  local pr = st.projectiles or {}
  if MovesPanel.fold(ui, "projectiles",
       string.format("PROJECTILES   %d active", #pr)) then
  if #pr == 0 then
    tc(DIM, "projectiles  none active")
  else
    for _, o in ipairs(pr) do
      tc(BLUE, string.format(
        "projectile @0x%06X  owner id 0x%02X  attack table 0x%06X  slot 0x%02X",
        o.base, o.owner or 0, o.table_ptr or 0, o.slot or 0))
    end
    if st.two_boxes then
      tc(GREEN, "  player box AND projectile box live -- two boxes, two objects")
    end
  end
  end   -- projectiles fold

  -- 7. projected timeline, both players at once ----------------------
  imgui.Separator()
  if MovesPanel.fold(ui, "timeline", "TIMELINE") then
  tc(DIM, "      # live (RAM)   = derived (ROM)   . length known, start not")
  for _, side in ipairs({ "p1", "p2" }) do
    local ps = st[side]
    if ps then
      local model = MovesPanel.lanes(ps)
      local flags = {}
      if ps.proximity then flags[#flags + 1] = "auto-guard" end
      if ps.proxy_trigger then flags[#flags + 1] = "forces proxy-block" end
      if ps.attacking then flags[#flags + 1] = "attacking" end
      if ps.chain then flags[#flags + 1] = "chain window" end
      if ps.cancel then flags[#flags + 1] = "cancel window" end
      if (ps.invuln or 0) > 0 then
        flags[#flags + 1] = ("invuln %d"):format(ps.invuln) end
      if (ps.throw_invuln or 0) > 0 then
        flags[#flags + 1] = ("throw-invuln %d"):format(ps.throw_invuln) end
      if (ps.pushblock or 0) > 0 then
        flags[#flags + 1] = ("PUSHBLOCK %d -- curve n/a"):format(ps.pushblock) end
      local tail = #flags > 0 and ("   [" .. table.concat(flags, ", ") .. "]") or ""

      -- HEADER: who, and the one number a player actually wants. Stated as
      -- "?" whenever the pushback walk has not begun -- the pinned curve
      -- length is not an estimate of the answer (measured at 11 while the
      -- truth was 19), so no figure is offered rather than a wrong one.
      local act = model.actionable
      local head
      if not act then
        head = string.format("  %s   neutral", side:upper())
      elseif act.certainty == "exact" then
        head = string.format("  %s   actionable in %d", side:upper(), act.frames)
      else
        head = string.format("  %s   actionable in ?", side:upper())
      end
      tc(act and (ps.hurt and RED or (ps.waking and PLUM or WHITE)) or GREEN,
         head .. (ps.waking and "  (waking)" or "") .. tail)

      -- LANES, one per row, all sharing an origin and a scale. Rows rather
      -- than one summed bar because the windows are CONCURRENT: hitfreeze,
      -- blockstun and the pushback curve all run from impact, and summing
      -- them overstated time-to-actionable by up to +7 (Phase 31).
      for _, lane in ipairs(model.lanes) do
        local col = WHITE
        if lane.kind == "hitfreeze" then col = BLUE
        elseif lane.kind:find("invuln") then col = PLUM
        elseif lane.envelope then
          col = lane.certainty == "exact" and AMBER or GHOST
        else col = RED end
        tc(col, "     " .. MovesPanel.lane_row(lane, model.span))
      end
      if ps.hurt then
        tc(DIM, "        hitstun tail is NOT measured -- see docs Phase 28")
      end
    end
  end
  -- STILL NOT frame advantage, and still labelled so -- but the parenthetical
  -- used to say frame advantage could not be computed at all, and as of
  -- 2026-08-04 that is false. `PhaseModel.exchange` computes it from both
  -- roles, and the in-game strip draws it as `ADV P1+2` (`~` when a term is an
  -- estimate). This number remains what it always was: how much longer one side
  -- is stuck than the other, from a defender-only projection with no curve-walk
  -- gate. Leaving the old text would have this panel teaching that the figure
  -- does not exist, on the same screen as the strip showing it.
  if st.stun_delta then
    tc(st.stun_delta >= 0 and GREEN or RED, string.format(
      "  stun difference %+d f   (NOT frame advantage -- defender-only)",
      st.stun_delta))
    tc(DIM, "     real frame advantage: the ADV line on the in-game strip")
  end

  end   -- timeline fold

  -- harvest -----------------------------------------------------------
  imgui.Separator()
  if MovesPanel.fold(ui, "harvest", "HARVEST") then
  local t = st.tally or {}
  local mism = t.mismatch or 0
  tc(mism > 0 and RED or WHITE, string.format(
    "harvest   %d observed   %d buttons decided   %d agree   %d MISMATCH",
    t.observed or 0, t.decided or 0, t.agree or 0, mism))
  if mism > 0 and t.by_key then
    for key, b in pairs(t.by_key) do
      if b.decided and not b.agrees then
        tc(RED, string.format("  input 0x%02X: slots %s -- %s",
          key, table.concat(b.slot_ids or {}, "/"), b.why or "disagrees"))
      end
    end
  end
  tc(DIM, "  an attack is decided once seen from both sides of its threshold;")
  tc(DIM, "  the check is threshold-free: two adjacent slots, near always closer")
  end   -- harvest fold

  imgui.Separator()
  if imgui.Button("Reset harvest") then ui.reset_requested = true end
  imgui.SameLine()
  local _, p2 = imgui.Checkbox("Show P2", ui.show_p2)
  ui.show_p2 = p2

  imgui.End()
  return ui
end

return MovesPanel
