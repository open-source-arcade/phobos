--[[
  Spec for scripts/dev/moves-state.lua -- the moves panel's live READ path.

  This half of the panel had NO tests at all until now, and could not have
  had any: it lived as a local inside playground_moves.lua, which is an entry
  point ending in app.run(). The 20-odd project() specs prove that a table is
  transformed correctly; nothing proved the table was built from the right
  addresses. A wrong offset here produces a timeline that is internally
  consistent and describes a different byte.

  What is worth pinning, and why each is the kind of wrong that still looks
  right:

  1. THE OFFSETS. Every field reads base + a specific offset. If blockstun
     silently moved to a neighbouring byte the panel would still draw a
     plausible countdown.

  2. `stunned` is `Status 1 == 2` EXACTLY, not "non-zero". Status 1 is an
     11-state machine (0x00..0x14) -- treating it as a flag makes throws,
     win poses and the intro read as blockstun.

  3. `hurt` requires `stunned` as well as the dword. Dropping that
     conjunction would let the compound dword pattern fire in neutral.

  4. THE PHASE 28 HAZARD, pinned as a REGRESSION TEST RATHER THAN AN
     ENDORSEMENT: the "hit" and "waking" dwords are compound tests over
     [0x004][Status 1][Status 2][LANDED_STATE] and both patterns occur while
     blocking. These tests assert the CURRENT behaviour so that when the byte
     combinations are measured and the logic is fixed, the tests fail loudly
     and force the decision rather than letting it drift.

  Memory is stubbed PER TEST, never at require time -- every spec file is
  loaded before any test body runs, so a require-time assignment is clobbered
  by whichever spec loads last. That has broken this suite twice.
]]

local H = require("harness")
local MS = require("scripts.dev.moves-state")
local MemoryMap = require("scripts.state.memory-map")

local P = MemoryMap.Player
local BASE = 0xFF8400

-- Install a fake `memory` for the duration of one call, then restore it.
-- Returns whatever the body returned, plus the set of addresses touched, so a
-- test can assert on WHICH addresses were read and not merely on the result.
local function with_mem(cells, body)
  local prev = _G.memory
  local touched = {}
  local function get(a) touched[a] = true; return cells[a] or 0 end
  _G.memory = {
    readbyte = get, readword = get, readdword = get, readwordsigned = get,
  }
  local ok, res = pcall(body)
  _G.memory = prev
  if not ok then error(res, 0) end
  return res, touched
end

H.test("moves state: reads blockstun/hitfreeze/invuln from their documented offsets", function()
  local st = with_mem({
    [BASE + 0x158]                     = 14,
    [BASE + P.HITFREEZE_TIMER]         = 11,
    [BASE + P.INVULN_TIMER]            = 7,
    [BASE + P.THROW_INVULN_TIMER]      = 5,
    [BASE + P.BLOCKING_OR_HIT_FLAG]    = 2,
  }, function() return MS.read_side(BASE) end)

  H.assert.eq(st.blockstun, 14, "blockstun comes from +0x158")
  H.assert.eq(st.hitfreeze, 11, "hitfreeze from HITFREEZE_TIMER")
  H.assert.eq(st.invuln, 7, "invuln from INVULN_TIMER")
  H.assert.eq(st.throw_invuln, 5, "throw invuln from THROW_INVULN_TIMER")
end)

H.test("moves state: stunned is Status 1 == 2 exactly, not merely non-zero", function()
  -- Status 1 is an 11-state jump table: 0x04 is Throw, 0x08 is Win Pose,
  -- 0x0E is Intro. Any of those reading as "stunned" would put a timeline on
  -- a player who is not in stun at all.
  for _, v in ipairs({ 0, 4, 6, 8, 0x0A, 0x0C, 0x10, 0x12, 0x14 }) do
    local st = with_mem({ [BASE + P.BLOCKING_OR_HIT_FLAG] = v },
      function() return MS.read_side(BASE) end)
    H.assert.eq(st.stunned, false, "Status 1 == " .. v .. " is not stunned")
  end
  local st = with_mem({ [BASE + P.BLOCKING_OR_HIT_FLAG] = 2 },
    function() return MS.read_side(BASE) end)
  H.assert.eq(st.stunned, true, "Status 1 == 2 is stunned")
end)

H.test("moves state: hurt requires stunned AND the dword, not the dword alone", function()
  -- The dword pattern with Status 1 NOT 2 must not report hurt.
  local st = with_mem({
    [BASE + P.BLOCKING_OR_HIT_FLAG] = 0,
    [BASE + P.ACTION_STATE]         = 0x02020400,
  }, function() return MS.read_side(BASE) end)
  H.assert.eq(st.hurt, false, "the dword alone does not mean hurt")
end)

-- ---------------------------------------------------------------------
-- Phase 28 hazard. These pin CURRENT behaviour, which is known to be wrong.
-- ---------------------------------------------------------------------

H.test("moves state: [KNOWN HAZARD] the 'hit' dword fires while BLOCKING", function()
  -- 0x02020400 decomposes to Status1=2, Status2=0x04 (Walk), LANDED=0 -- a
  -- blocking player who has started walking away. Measured live on clean
  -- blocks (Phase 28: lp t49, hp t66), with no hitstun anywhere in the run.
  -- Asserting the CURRENT behaviour on purpose: when this is fixed, this test
  -- must fail and force the change to be deliberate.
  local st = with_mem({
    [BASE + P.BLOCKING_OR_HIT_FLAG] = 2,       -- blocking
    [BASE + P.ACTION_SUB_STATE]     = 0x04,    -- Walk
    [BASE + P.ACTION_STATE]         = 0x02020400,
  }, function() return MS.read_side(BASE) end)
  H.assert.eq(st.hurt, true,
    "known false positive: a blocking, walking player reads as hurt")
end)

H.test("moves state: [KNOWN HAZARD] the 'waking' dword fires while BLOCKING", function()
  -- 0x02020200 decomposes to Status1=2, Status2=0x02 (Stand/Crouch
  -- Transition), LANDED=0 -- which is exactly the post-blockstun recovery
  -- state (Phase 28: mp t62, hp t49). It is currently harmless only because
  -- project() gates the knockdown segment on blockstun == 0, and at both
  -- observed ticks blockstun was still non-zero. That is luck, not design.
  local st = with_mem({
    [BASE + P.BLOCKING_OR_HIT_FLAG] = 2,
    [BASE + P.ACTION_SUB_STATE]     = 0x02,
    [BASE + P.ACTION_STATE]         = 0x02020200,
  }, function() return MS.read_side(BASE) end)
  H.assert.eq(st.waking, true,
    "known false positive: a blocking player in recovery reads as waking")
end)

H.test("moves state: read_status_bytes exposes the four bytes separately", function()
  -- The fix for the hazard above needs these as bytes, not as a dword.
  local b = with_mem({
    [BASE + P.BLOCKING_OR_HIT_FLAG] = 2,
    [BASE + P.ACTION_SUB_STATE]     = 0x0C,
    [BASE + P.LANDED_STATE]         = 0,
    [BASE + P.ACTION_STATE]         = 0x02000C00,
  }, function() return MS.read_status_bytes(BASE) end)
  H.assert.eq(b.status1, 2, "Status 1 read as its own byte")
  H.assert.eq(b.status2, 0x0C, "Status 2 read as its own byte")
  H.assert.eq(b.landed, 0, "LANDED_STATE read as its own byte")
  -- And the dword really is the concatenation, which is the Phase 28 finding.
  H.assert.eq(b.action_state_dword, 0x02000C00, "dword spans the same bytes")
end)

H.test("moves state: proximity is Status 2 == 0x0C, not an inference", function()
  local st = with_mem({ [BASE + P.ACTION_SUB_STATE] = 0x0C },
    function() return MS.read_side(BASE) end)
  H.assert.eq(st.proximity, true, "0x0C is proximity block")
  local st2 = with_mem({ [BASE + P.ACTION_SUB_STATE] = 0x02 },
    function() return MS.read_side(BASE) end)
  H.assert.eq(st2.proximity, false, "0x02 is not")
end)
