--[[
  Spec for scripts/dev/moves-panel.lua -- the live move-data panel.

  Three things are worth pinning, and all three are the kind of wrong that
  still looks right:

  1. The near/far boundary is STRICTLY GREATER (`distance > threshold`).
     At exactly the threshold you get the NEAR version. Off by one here
     misreports one pixel of every move's range and is invisible the rest
     of the time.

  2. The bounds guard. A slot past the table's extent still resolves to a
     readable address holding plausible-looking bytes, so if the guard
     silently fails nothing downstream notices.

  3. The harvest mismatch counter. It is the panel's only falsifiable
     claim, so it has to be shown going red on data that genuinely
     disagrees -- otherwise it is a check that cannot fail, which reads
     exactly like a passing one.
]]

local H = require("harness")
local MP = require("scripts.dev.moves-panel")

local function fake_mem(cells)
  local function get(a) return cells[a] or 0 end
  return { byte = get, word = get, dword = get, wordsigned = get }
end

-- ---------------------------------------------------------------------
-- 1. the near/far boundary
-- ---------------------------------------------------------------------

H.test("moves panel: at exactly the threshold the move is still NEAR", function()
  -- The dispatch is `if distance > threshold then slot = slot + 1`.
  H.assert.eq(MP.variant(36, 36).far, false, "distance == threshold is near")
  H.assert.eq(MP.variant(37, 36).far, true, "one past the threshold is far")
  H.assert.eq(MP.variant(35, 36).far, false, "inside the threshold is near")
end)

H.test("moves panel: margin counts the pixels that would change the answer", function()
  -- Walking out: at 35 with a threshold of 36, moving 2px reaches 37 = far.
  H.assert.eq(MP.variant(35, 36).margin, 2, "near: pixels until it flips to far")
  -- Walking in: at 40 with a threshold of 36, it is 4px past.
  H.assert.eq(MP.variant(40, 36).margin, 4, "far: pixels past the threshold")
  -- The boundary case must not report zero pixels to go, which would read
  -- as "already flipped".
  H.assert.eq(MP.variant(36, 36).margin, 1, "at the boundary, 1px flips it")
end)

H.test("moves panel: a character with no thresholds yields no variant", function()
  H.assert.eq(MP.variant(30, nil), nil, "no threshold -> no answer")
  H.assert.eq(MP.variant(nil, 36), nil, "no distance -> no answer")
end)

-- ---------------------------------------------------------------------
-- 2. record resolution and the bounds guard
-- ---------------------------------------------------------------------

local BASE, ANIM, TBL = 0xFF8400, 0x00120000, 0x00093EF4

local function record_cells(slot, fields)
  local cells = {
    [BASE + 0x01C] = ANIM,     -- ANIM_FRAME_PTR
    [BASE + 0x08C] = TBL,      -- MOVE_DATA_TABLE
    [ANIM + 0x0A]  = slot,     -- the frame's own slot selector
  }
  local addr = TBL + slot * 32
  for off, v in pairs(fields or {}) do cells[addr + off] = v end
  return cells, addr
end

H.test("moves panel: record address is table + slot*32", function()
  local cells, addr = record_cells(3, { [0x08] = 11, [0x09] = 6, [0x1C] = 30 })
  local r = MP.read_record(fake_mem(cells), BASE, 83)
  H.assert.eq(r.slot, 3, "slot read from the animation frame, not the player")
  H.assert.eq(r.addr, addr, "table + slot * 0x20")
  H.assert.eq(r.fields.red, 11, "RED_DAMAGE")
  H.assert.eq(r.fields.white, 6, "WHITE_DAMAGE")
  H.assert.eq(r.fields.renda, 30, "RENDA_STEP")
  H.assert.eq(r.out_of_bounds, nil, "slot 3 of 83 is in bounds")
end)

H.test("moves panel: slot 0 is 'not attacking', not record zero", function()
  local cells = record_cells(0, {})
  local r = MP.read_record(fake_mem(cells), BASE, 83)
  H.assert.eq(r.slot, 0, "slot 0 is reported")
  H.assert.eq(r.addr, nil, "but it resolves to no record")
  H.assert.eq(r.fields, nil, "and no fields are read")
end)

H.test("moves panel: a slot past the extent is flagged, not silently read", function()
  -- extent is a COUNT, so the last valid slot is extent-1. This is the
  -- check that stops "past the table end" from looking like real data.
  local cells = record_cells(83, { [0x08] = 99 })
  local r = MP.read_record(fake_mem(cells), BASE, 83)
  H.assert.eq(r.out_of_bounds, true, "slot 83 of 83 records is out of bounds")
  H.assert.eq(r.extent, 83, "the extent is reported alongside")

  -- ...and the last in-bounds slot must NOT be flagged, or the guard is
  -- just always-on and proves nothing.
  local ok = MP.read_record(fake_mem((record_cells(82, {}))), BASE, 83)
  H.assert.eq(ok.out_of_bounds, nil, "slot 82 of 83 is the last valid one")
end)

H.test("moves panel: a null table pointer yields no record", function()
  for _, sentinel in ipairs({ 0, 0xFFFFFFFF }) do
    local cells = record_cells(3, {})
    cells[BASE + 0x08C] = sentinel
    local r = MP.read_record(fake_mem(cells), BASE, 83)
    H.assert.eq(r.addr, nil,
      ("table pointer 0x%X is absent, not dereferenced"):format(sentinel))
  end
end)

-- ---------------------------------------------------------------------
-- 3. the harvest, and proving it can fail
-- ---------------------------------------------------------------------

H.test("moves panel: harvest stays undecided until two slots are seen", function()
  local t = {}
  MP.observe(t, 0x01, 20, 0x03)
  H.assert.eq(t.observed, 1, "the observation counted")
  H.assert.eq(t.decided, 0, "one slot proves nothing, so nothing is decided")
  H.assert.eq(t.agree, 0, "and nothing is claimed to agree")
end)

H.test("moves panel: two adjacent slots, near closer, agrees", function()
  local t = {}
  MP.observe(t, 0x01, 20, 0x03)          -- close -> slot 3
  MP.observe(t, 0x01, 40, 0x04)          -- far   -> slot 4
  H.assert.eq(t.decided, 1, "decided once both variants are seen")
  H.assert.eq(t.agree, 1, "adjacent and correctly ordered by distance")
  H.assert.eq(t.mismatch, 0, "so nothing disagrees")
end)

H.test("moves panel: THE CHECK CAN FAIL -- non-adjacent slots mismatch", function()
  -- If this does not go red the harvest is decoration.
  local t = {}
  MP.observe(t, 0x04, 20, 0x05)
  MP.observe(t, 0x04, 50, 0x09)          -- 0x09 is not 0x05 + 1
  H.assert.eq(t.decided, 1, "still decided")
  H.assert.eq(t.mismatch, 1, "and counted as a MISMATCH")
  H.assert.eq(t.agree, 0, "not quietly counted as agreement")
  H.assert.eq(t.by_key[0x04].why, "slots are not adjacent", "and it says why")
end)

H.test("moves panel: THE CHECK CAN FAIL -- far variant seen too close", function()
  -- Adjacent slots, but the higher one showed up nearer than the lower did.
  -- That contradicts "distance > threshold selects the higher slot", and is
  -- the failure a merely-adjacent check would miss.
  local t = {}
  MP.observe(t, 0x08, 50, 0x03)          -- lower slot, but FAR away
  MP.observe(t, 0x08, 20, 0x04)          -- higher slot, but CLOSE
  H.assert.eq(t.mismatch, 1, "ordering violation is a mismatch")
  H.assert.eq(t.by_key[0x08].why, "far variant seen closer than a near one",
    "and it names the ordering, not just adjacency")
end)

H.test("moves panel: a third slot for one attack is a mismatch", function()
  local t = {}
  MP.observe(t, 0x02, 10, 0x01)
  MP.observe(t, 0x02, 40, 0x02)
  MP.observe(t, 0x02, 60, 0x07)          -- there are only ever two variants
  H.assert.eq(t.mismatch, 1, "three variants contradicts the dispatch")
  H.assert.eq(t.by_key[0x02].why, "more than two variants", "and says so")
end)

H.test("moves panel: attacks are tallied independently", function()
  local t = {}
  MP.observe(t, 0x01, 10, 0x01)
  MP.observe(t, 0x01, 40, 0x02)          -- agrees
  MP.observe(t, 0x10, 10, 0x0A)
  MP.observe(t, 0x10, 60, 0x0F)          -- disagrees, not adjacent
  H.assert.eq(t.decided, 2, "both decided")
  H.assert.eq(t.agree, 1, "one agrees")
  H.assert.eq(t.mismatch, 1, "one does not, and they do not cancel out")
end)

H.test("moves panel: slot 0 is never harvested", function()
  local t = {}
  MP.observe(t, 0x01, 20, 0)
  H.assert.eq(t.observed, nil, "the no-attack-box placeholder is not an attack")
end)

-- ---------------------------------------------------------------------
-- 4. the projected timeline
--
-- The segments carry HOW WELL each is known, and that tag is the reason
-- the function exists: a derived quantity and a measured guess rendered
-- identically is the overclaim this project keeps retracting.
-- ---------------------------------------------------------------------

H.test("moves panel: pushback remainder is curve length minus the index", function()
  -- The curve is walked by PUSHBACK_TIMER and ends at the first negative
  -- byte, so what is left is exact arithmetic, not an estimate.
  local segs = MP.project{
    curve = { 4, 4, 4, 4, 3, 3, 3, 2, 1, 1, 1 },   -- strength 0, 11 frames
    pushback_index = 4,
    strength = 0,
  }
  H.assert.eq(segs[1].kind, "pushback", "pushback comes first with no blockstun")
  H.assert.eq(segs[1].frames, 7, "11 - 4 = 7 frames of curve left")
  H.assert.eq(segs[1].how, "derived", "and it is DERIVED, not estimated")
end)

H.test("moves panel: frames-until-actionable is DERIVED, not estimated", function()
  -- Was "the actionable gap is tagged as an estimate", pinning a separate
  -- `until actionable` segment of 13 frames. That segment is gone: the
  -- defender becomes actionable exactly when the pushback curve is exhausted
  -- (measured three for three, Phase 30), so the curve remainder IS the
  -- answer and the estimate was counting the same window twice.
  local segs = MP.project{
    curve = { 4, 4, 4 }, pushback_index = 0, strength = 2,
  }
  local last = segs[#segs]
  H.assert.eq(last.kind, "pushback", "the curve remainder is the projection")
  H.assert.eq(last.how, "derived", "ROM data, not a measured guess")
  H.assert.eq(last.frames, 3, "three curve entries left = three frames")
end)

H.test("moves panel: NO segment is an estimate any more", function()
  -- The timeline's last unexplained mechanism. If something reintroduces an
  -- estimate, that should be a deliberate act with evidence, not a drift.
  local segs = MP.project{
    hitfreeze = 4, blockstun = 8, curve = { 1, 1, 1, 1 },
    pushback_index = 1, strength = 2, throw_invuln = 3,
  }
  for _, sg in ipairs(segs) do
    H.assert.eq(sg.how ~= "estimate", true,
      "every segment is live or derived: " .. sg.kind)
  end
end)

H.test("moves panel: a neutral player projects nothing", function()
  local segs, total = MP.project{ curve = { 1, 2, 3 }, pushback_index = 3 }
  H.assert.eq(#segs, 0, "curve exhausted and no blockstun -> no timeline")
  H.assert.eq(total, 0, "and no total")
  H.assert.eq(#MP.project(nil), 0, "no state at all is also empty, not an error")
end)

H.test("moves panel: blockstun precedes pushback and is live", function()
  local segs = MP.project{
    blockstun = 6, curve = { 1, 1, 1, 1 }, pushback_index = 1, strength = 1,
  }
  H.assert.eq(segs[1].kind, "blockstun", "blockstun first")
  H.assert.eq(segs[1].how, "live", "it is a real RAM counter")
  H.assert.eq(segs[2].frames, 3, "then 4 - 1 = 3 frames of pushback")
end)

H.test("moves panel: the bar renders each certainty with its own fill", function()
  -- Distinct glyphs are the whole point; identical ones would let a reader
  -- mistake the estimated tail for measured fact.
  local segs = {
    { kind = "blockstun", frames = 2, how = "live" },
    { kind = "pushback",  frames = 3, how = "derived" },
    { kind = "gap",       frames = 4, how = "estimate" },
  }
  H.assert.eq(MP.bar(segs, 1), "##===....", "live/derived/estimate are distinct")
end)

H.test("moves panel: a hurt player is labelled hitstun, not blockstun", function()
  -- BLOCKING_OR_HIT_FLAG cannot tell these apart; ACTION_STATE can, and the
  -- caller passes the resolved answer in.
  local hit = MP.project{ hurt = true, blockstun = 8, strength = 1 }
  H.assert.eq(hit[1].kind, "hitstun", "resolved as a hit")
  local blk = MP.project{ hurt = false, blockstun = 8, strength = 1 }
  H.assert.eq(blk[1].kind, "blockstun", "and as a block otherwise")
end)

H.test("moves panel: proximity block is its own label", function()
  local segs = MP.project{ proximity = true, blockstun = 5, strength = 0 }
  H.assert.eq(segs[1].kind, "proximity block",
    "the game's automatic guard is a real Status 2 state, not an inference")
end)

H.test("moves panel: a HURT player gets NO estimated tail", function()
  -- The ~20/30/38 gap was measured on BLOCK. Reusing it for hitstun would be
  -- inventing a number, so a hit projects only what is actually known.
  local hit = MP.project{ hurt = true, blockstun = 8,
                          curve = {1,1,1,1}, pushback_index = 0, strength = 2 }
  for _, sg in ipairs(hit) do
    H.assert.eq(sg.how ~= "estimate", true,
      "no estimated segment on a hit -- that gap was never measured")
  end
  -- ...and a block still projects its remaining window, or the exclusion
  -- above proves nothing -- it would pass trivially if blocks projected
  -- nothing either. That window is now DERIVED from the curve rather than
  -- estimated, so the discriminator is the segment's presence, not its tag.
  local blk = MP.project{ hurt = false, blockstun = 8,
                          curve = {1,1,1,1}, pushback_index = 0, strength = 2 }
  local kinds = {}
  for _, sg in ipairs(blk) do kinds[sg.kind] = true end
  H.assert.eq(kinds["pushback"], true, "a block still projects its gap")
end)

H.test("moves panel: hitfreeze leads the timeline", function()
  -- Hitfreeze freezes BOTH players and happens before any stun, so a
  -- timeline that omits it is wrong at the moment of impact.
  local segs = MP.project{ hitfreeze = 4, blockstun = 8,
                           curve = {1,1,1}, pushback_index = 0, strength = 0 }
  H.assert.eq(segs[1].kind, "hitfreeze", "it comes first")
  H.assert.eq(segs[1].how, "live", "and it is a real RAM counter")
  H.assert.eq(segs[2].kind, "blockstun", "stun follows it, not the reverse")
end)

H.test("moves panel: hitfreeze alone still projects", function()
  local segs, total = MP.project{ hitfreeze = 3 }
  H.assert.eq(#segs, 1, "frozen but not yet stunned is a real state")
  H.assert.eq(total, 3, "and it has a duration")
end)

-- ---------------------------------------------------------------------
-- 5. folding and the gauge
-- ---------------------------------------------------------------------

H.test("moves panel: sections default to OPEN", function()
  -- A panel that starts collapsed hides the finding it exists to show.
  local ui = {}
  local Fake = require("scripts.tests.fake-emulator")
  local env = Fake.install()
  H.assert.eq(MP.fold(ui, "proximity", "PROXIMITY"), true, "open unless told otherwise")
  H.assert.eq(ui.open.proximity, true, "and the flag is recorded")
  env.restore()
end)

H.test("moves panel: clicking a fold header toggles it", function()
  local Fake = require("scripts.tests.fake-emulator")
  local env = Fake.install()
  local ui = {}
  MP.fold(ui, "renda", "RENDA")                  -- first pass: open
  env.imgui.click = "[-] RENDA"                  -- the caption while open
  H.assert.eq(MP.fold(ui, "renda", "RENDA"), false, "a click closes it")
  env.imgui.click = "[+] RENDA"                  -- the caption while closed
  H.assert.eq(MP.fold(ui, "renda", "RENDA"), true, "and another reopens it")
  env.restore()
end)

H.test("moves panel: the gauge puts the threshold at the midpoint", function()
  -- The bar spans 0..threshold*2, so "|" is always dead centre and the
  -- marker's offset from it reads as distance from the switch.
  local g = MP.gauge(36, 36, 20)
  H.assert.eq(#g, 20, "requested width honoured")
  -- Cells are built 0-based and string.sub is 1-based, so the midpoint cell
  -- (i == 10) is character 11. Asserting 10 fails against correct output.
  H.assert.eq(g:find("O"), 11, "at exactly the threshold the marker sits on it")
end)

H.test("moves panel: the gauge marks near, far and off-scale distinctly", function()
  local near = MP.gauge(10, 36, 20)
  local far  = MP.gauge(60, 36, 20)
  H.assert.eq(near:find("O") < 11, true, "well inside -> marker left of centre")
  H.assert.eq(far:find("O") > 11, true, "well outside -> marker right of centre")
  -- Beyond the bar's span the marker must pin to the end and CHANGE, or a
  -- player at 200px looks identical to one at 72px.
  H.assert.eq(MP.gauge(500, 36, 20):sub(20, 20), ">", "off-scale is marked '>'")
end)

H.test("moves panel: the gauge degrades rather than erroring", function()
  H.assert.eq(#MP.gauge(nil, 36, 12), 12, "no distance still returns a bar")
  H.assert.eq(#MP.gauge(10, 0, 12), 12, "a zero threshold does not divide by zero")
end)

H.test("moves panel: a knockdown is not blank -- invuln bounds the window", function()
  -- Demitri's 2HK knocks down: no blockstun, so every other segment finds
  -- nothing and the timeline went BLANK, which reads as "neutral, act now".
  -- Observed live. The invuln timers run through that window and are exact.
  local segs = MP.project{ hitfreeze = 0, blockstun = 0, throw_invuln = 34 }
  H.assert.eq(#segs, 1, "the down window is shown, not blank")
  H.assert.eq(segs[1].kind, "down (invuln)", "and named for what it is")
  H.assert.eq(segs[1].how, "live", "an exact ladder countdown, not an estimate")
end)

H.test("moves panel: waking is distinguished from down", function()
  local segs = MP.project{ blockstun = 0, throw_invuln = 12, waking = true }
  H.assert.eq(segs[1].kind, "waking (invuln)", "wakeup has its own label")
end)

H.test("moves panel: invuln does NOT displace blockstun", function()
  -- Invuln can overlap a normal blocked hit; it must not replace the stun
  -- segment or a blocked hit would start reporting as a knockdown.
  local segs = MP.project{ blockstun = 9, throw_invuln = 40, strength = 1 }
  H.assert.eq(segs[1].kind, "blockstun", "stun still leads")
  for _, sg in ipairs(segs) do
    H.assert.eq(sg.kind ~= "down (invuln)", true, "and no knockdown segment")
  end
end)

-- Hitfreeze overlaps blockstun; it does not precede it. Measured out of the
-- ROM ladder (0x158 decremented at 0x022492, before the hitfreeze gate at
-- 0x0224C4) and live: both counters fall together on 8 of 10 frozen ticks.
H.test("moves panel: hitfreeze inside blockstun adds NOTHING to the total", function()
  -- Stated as a DIFFERENCE rather than an absolute, so the assertion is about
  -- the overlap alone and does not silently also pin the "until actionable"
  -- estimate that gets appended (which is what an absolute expectation of 14
  -- got wrong on the first attempt).
  local _, without = MP.project{ hitfreeze = 0,  blockstun = 14 }
  local _, with    = MP.project{ hitfreeze = 11, blockstun = 14 }
  -- The bug this replaces summed them: 11 + 14 = 25, nearly double the truth.
  H.assert.eq(with, without, "a freeze inside the stun changes nothing")
end)

H.test("moves panel: hitfreeze still SHOWS its real value", function()
  local segs = MP.project{ hitfreeze = 11, blockstun = 14 }
  H.assert.eq(segs[1].kind, "hitfreeze", "still drawn first, at impact")
  H.assert.eq(segs[1].frames, 11, "and reports the counter it actually read")
  H.assert.eq(segs[1].counts_as, 0, "while contributing nothing to the total")
end)

H.test("moves panel: freeze extending BEYOND stun contributes the excess", function()
  local _, without = MP.project{ hitfreeze = 0,  blockstun = 14 }
  local _, with    = MP.project{ hitfreeze = 20, blockstun = 14 }
  H.assert.eq(with - without, 6, "only the 6 ticks of freeze past the stun count")
end)

H.test("moves panel: hitfreeze with no stun is unaffected", function()
  -- A freeze on its own (attacker side, or before stun registers) is still
  -- real waiting and must count in full.
  local segs, total = MP.project{ hitfreeze = 9, blockstun = 0 }
  H.assert.eq(#segs, 1, "just the freeze")
  H.assert.eq(total, 9, "counted in full when nothing overlaps it")
end)

-- ---------------------------------------------------------------------
-- lanes(): concurrent windows, not summed segments
-- ---------------------------------------------------------------------

H.test("moves panel: lanes share an origin so overlap is visible", function()
  -- The end-to-end oracle proved these run at the same time. Summing them
  -- overstated time-to-actionable by up to +7 (Phase 31).
  local m = MP.lanes{ stunned = true, hitfreeze = 11, blockstun = 13,
                      curve = {1,1,1,1,1,1,1,1,1,1,1}, pushback_index = 0 }
  H.assert.eq(#m.lanes, 3, "freeze, stun and the envelope are separate lanes")
  H.assert.eq(m.span, 13, "span is the LONGEST lane, never the sum")
end)

H.test("moves panel: until-actionable is EXACT once the curve is advancing", function()
  local m = MP.lanes{ stunned = true,
                      curve = {1,1,1,1,1,1,1,1,1,1,1}, pushback_index = 3 }
  H.assert.eq(m.actionable.frames, 8, "curve length minus index")
  H.assert.eq(m.actionable.certainty, "exact",
    "verified against the game tick by tick once the walk has begun")
end)

H.test("moves panel: NO time-to-actionable is claimed before the curve moves", function()
  -- The pinned curve length is not a wrong estimate of the answer, it is not
  -- an estimate of the answer at all -- measured pinned at 11 while the truth
  -- was 19. Reported as pending rather than as a number that is out by 8.
  local m = MP.lanes{ stunned = true, blockstun = 13,
                      curve = {1,1,1,1,1,1,1,1,1,1,1}, pushback_index = 0 }
  H.assert.eq(m.actionable.certainty, "pending", "pending, not a figure")
  H.assert.eq(m.actionable.frames, nil, "and NO frame count is offered")
end)

H.test("moves panel: a pending lane says so in its name", function()
  -- The lane still shows the curve length -- that is real, and it is what the
  -- pushback phase WILL be -- but it must not read as time-to-actionable.
  local m = MP.lanes{ stunned = true, blockstun = 13,
                      curve = {1,1,1}, pushback_index = 0 }
  local env
  for _, l in ipairs(m.lanes) do if l.envelope then env = l end end
  H.assert.eq(env.kind, "pushback (pending)", "named for what it is")
  H.assert.eq(env.certainty, "pending", "and tagged pending")
end)

H.test("moves panel: exact is only ever claimed once the walk has begun", function()
  local walking = MP.lanes{ stunned = true, curve = {1,1,1,1}, pushback_index = 2 }
  local pinned  = MP.lanes{ stunned = true, curve = {1,1,1,1},
                            pushback_index = 0, blockstun = 9 }
  H.assert.eq(walking.actionable.certainty, "exact", "walk started -> exact")
  H.assert.eq(walking.actionable.frames, 2, "and the figure is the remainder")
  H.assert.eq(pinned.actionable.certainty, "pending", "not started -> pending")
end)

H.test("moves panel: a neutral player has no lanes and no actionable claim", function()
  local m = MP.lanes{ blockstun = 0, hitfreeze = 0 }
  H.assert.eq(#m.lanes, 0, "nothing to draw")
  H.assert.eq(m.actionable, nil, "and nothing is asserted about being free")
end)

H.test("moves panel: a NEUTRAL player with a curve still projects nothing", function()
  -- The bug this replaces: MOVE_STRENGTH_RECEIVED is 0 in neutral, so `curve`
  -- is strength 0's table and `pushback_index` is 0 -- a full curve, every
  -- frame, forever. Both idle players showed "pushback ? 11" on screen while
  -- standing still. Status 1 == 2 is the gate.
  local m = MP.lanes{
    stunned = false, blockstun = 0, hitfreeze = 0,
    curve = {1,1,1,1,1,1,1,1,1,1,1}, pushback_index = 0,
  }
  H.assert.eq(#m.lanes, 0, "a curve alone is not evidence of being in stun")
  H.assert.eq(m.actionable, nil, "and nothing is claimed about acting")
end)

H.test("moves panel: the stun gate does not suppress a REAL stun", function()
  -- Or the check above would pass by projecting nothing, ever.
  local m = MP.lanes{
    stunned = true, blockstun = 6,
    curve = {1,1,1,1,1,1,1,1,1,1,1}, pushback_index = 2,
  }
  H.assert.eq(#m.lanes >= 2, true, "stun and envelope both drawn")
  H.assert.eq(m.actionable.certainty, "exact", "and the exact claim survives")
end)

-- ---------------------------------------------------------------------
-- layout(): pure geometry, so the canvas renderer stays thin
-- ---------------------------------------------------------------------

H.test("moves panel: layout scales the widest lane to the full track", function()
  local m = MP.lanes{ hitfreeze = 5, blockstun = 10 }
  local rects = MP.layout(m, 0, 0, 100, 8, 2)
  H.assert.eq(#rects, 2, "one rectangle per lane")
  H.assert.eq(rects[2].x2 - rects[2].x1, 100, "the longest lane fills the track")
  H.assert.eq(rects[1].x2 - rects[1].x1, 50, "half as long = half the width")
end)

H.test("moves panel: every lane starts at the same x", function()
  -- If lanes were laid end to end the picture would be the summed model again.
  local m = MP.lanes{ stunned = true, hitfreeze = 4, blockstun = 9,
                      curve = {1,1,1}, pushback_index = 0 }
  local rects = MP.layout(m, 40, 0, 90, 8, 2)
  for _, r in ipairs(rects) do
    H.assert.eq(r.x1, 40, "shared origin: " .. r.kind)
  end
end)

H.test("moves panel: layout never emits a zero-width bar", function()
  -- A 1-frame window on a wide span still has to be visible; that frame is
  -- often the whole decision.
  local m = MP.lanes{ hitfreeze = 1, blockstun = 60 }
  local rects = MP.layout(m, 0, 0, 120, 8, 2)
  H.assert.eq(rects[1].x2 > rects[1].x1, true, "the 1-frame lane is drawn")
end)

-- ---------------------------------------------------------------------
-- lane_row(): alignment is tested, not eyeballed
-- ---------------------------------------------------------------------

H.test("moves panel: lane rows are all the same width", function()
  -- Three attempts at this by eye each shipped something misaligned and were
  -- only caught from a screenshot afterwards. ImGui's default font is fixed
  -- width, so identical string length means identical columns.
  local m = MP.lanes{ stunned = true, hitfreeze = 4, blockstun = 11,
                      curve = {1,1,1,1,1,1,1}, pushback_index = 2 }
  local w
  for _, l in ipairs(m.lanes) do
    local row = MP.lane_row(l, m.span)
    w = w or #row
    H.assert.eq(#row, w, "every row is " .. w .. " chars: " .. l.kind)
  end
end)

H.test("moves panel: bar length is proportional to the shared span", function()
  local m = MP.lanes{ stunned = true, hitfreeze = 5, blockstun = 10 }
  local half = MP.lane_row(m.lanes[1], m.span, 20)
  local full = MP.lane_row(m.lanes[2], m.span, 20)
  local _, half_n = half:gsub("#", "")
  local _, full_n = full:gsub("#", "")
  H.assert.eq(full_n, 20, "the longest lane fills the track")
  H.assert.eq(half_n, 10, "half the frames is half the bar")
end)

H.test("moves panel: a 1-frame lane still draws a mark", function()
  -- That frame is often the whole decision; rounding it to nothing hides it.
  local m = MP.lanes{ stunned = true, hitfreeze = 1, blockstun = 60 }
  local row = MP.lane_row(m.lanes[1], m.span, 20)
  local _, n = row:gsub("#", "")
  H.assert.eq(n, 1, "one column, not zero")
end)

H.test("moves panel: the glyph encodes certainty", function()
  local pending = MP.lanes{ stunned = true, blockstun = 9,
                            curve = {1,1,1}, pushback_index = 0 }
  local exact   = MP.lanes{ stunned = true, curve = {1,1,1}, pushback_index = 1 }
  local prow, erow
  for _, l in ipairs(pending.lanes) do if l.envelope then prow = MP.lane_row(l, pending.span) end end
  for _, l in ipairs(exact.lanes)   do if l.envelope then erow = MP.lane_row(l, exact.span) end end
  H.assert.eq(prow:find("%.") ~= nil, true, "pending uses dots")
  H.assert.eq(erow:find("=") ~= nil, true, "derived-and-exact uses '='")
end)
