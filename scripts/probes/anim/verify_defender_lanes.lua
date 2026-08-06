--[[
  Do the DEFENDER's lanes reach the panel on a real hit?

  Both existing phase probes drive an ATTACKER. phase_model_spec checks the
  reacting role with literals, so its rules are tested and its WIRING is not.
  That gap has a specific shape here: PUSHBACK_TIMER (+0x164) is a WORD, and
  read as a byte it returns the high half -- almost the whole curve would read
  0, every offline spec would still pass, and the panel would quietly draw one
  lane where there should be three.

  THE SIDES ARE SWAPPED from the wakeup probes. P2 attacks, P1 defends, which is
  the convention scripts/dev/scenario.lua documents for the wakeup rig and the
  side Dev.begin derives its character precondition from.

  THE CONTROL IS THE NEUTRAL APPROACH, as everywhere else here: P1 must publish
  NOTHING before the hit lands. "There were lanes during blockstun" is worth
  nothing on its own -- a feed emitting one fixed lane per tick would pass it.

  THE TWO BRANCHES ARE SCORED SEPARATELY, because they promise different things
  and averaging them would hide either one failing:

    WALKING (+0x006 == 2)  time-to-actionable == #curve - index, and EXACT.
                           Phase 30: the defender is actionable exactly when the
                           pushback curve is exhausted.
    PINNED  (+0x006 == 0)  the index sits at the full curve length while
                           HITFREEZE_TIMER counts down. A figure may be offered
                           (freeze + curve) but NOTHING may be claimed exact --
                           claiming it overstates by up to +7 (Phase 31).

  THIS PROBE USED TO ASSERT THE OPPOSITE, and that is worth knowing if you are
  reading an older log. It required `actionable_claims == 0` and `gap_seen > 0`
  -- i.e. it demanded the model publish NO defender countdown and DO draw a
  `then a gap` lane for a supposed unencoded 20/30/38-tick wait after the curve.
  That wait does not exist (Phase 30; the figure came off a stream firing
  ~1.937x per logic tick), so both checks were pinning a defect in place.

  THIS IS ALSO THE ONLY ROLE WITH CONCURRENT LANES. `reaction`, `pushback` and
  `blockstun` all start at tick 0, so it is the only capture that exercises the
  strip's row packing (docs/attack-phases-decoded.md #6c). Worth photographing
  as well as scoring:

    VSAV_ROLL_CHAR=morrigan VSAV_HOLD=1 lemalta test --alongside \
      --lua scripts/probes/anim/verify_defender_lanes.lua \
      --log defender_lanes-morrigan.log --marker DEFENDER_DONE --timeout 300 \
      --setup 'sleep 18; lemalta --display :3 screenshot --which canvas ~/Documents/screencaps4claude/strip-defender.png'

  That variant used to trail off in `...`, which is not a command: it carried
  no --log and no --marker, so pasting it left lemalta with nothing to poll and
  nothing to terminate on. `--which canvas` is also load-bearing -- the default
  `--which game` does not composite the hires overlay, and returns a bare game
  frame that reads exactly like a broken strip.

  The scoring run, without the photograph:

    VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
      --lua scripts/probes/anim/verify_defender_lanes.lua \
      --log defender_lanes-morrigan.log --marker DEFENDER_DONE --timeout 300

  PASS, all seven:
    * at least 20 genuinely neutral ticks observed on P1;
    * 0 lanes across every one of them;
    * at least 10 ticks observed in the reacting role (the hit landed at all);
    * `pushback` appears and its value DECREASES, never grows;
    * the `then a gap` lane is GONE, 0 ticks;
    * the curve actually WALKED at some point -- without this every check below
      is vacuous and reads exactly like success;
    * while walking, the figure equals `#curve - index` and is exact on EVERY
      tick; while pinned, nothing is claimed exact.

  FAIL LOOKS LIKE: any lane during the neutral approach; 0 reacting ticks or 0
  walking ticks, both of which read exactly like success; a pushback figure that
  GROWS (the index ascends -- reading it as a countdown is the bug); a walking
  tick whose figure is not the curve remainder; or an exact claim while pinned.
]]
local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local Feed       = require 'scripts.state.phase-feed'
local PhaseModel = require 'scripts.state.phase-model'
local Strip      = require 'scripts.ui.phase-strip'
local MoveData   = require 'scripts.state.move-data'

local want = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "the defender's lanes reach the panel on a real hit",
  log = "defender_lanes-" .. slug .. ".log", marker = "DEFENDER_DONE",
  -- NO `streams`: this probe opens no Recorder. It drives LIVE frames so the
  -- multi-row strip can be photographed, and a rollout never draws.
  savestate = want, require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

if type(vsav) ~= "table" or not vsav.publishlanes or not vsav.publishedlanes then
  Dev.check(run, false, "this build exposes vsav.publishlanes / publishedlanes")
  Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- Direction from RELATIVE POSITION, never from a facing byte: memory-map records
-- two candidate facing addresses that have never been confirmed, and a probe
-- that guesses wrong drives the defender INTO the attack while calling it a
-- block.
local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6

-- THE STRIP NORMALLY RIDES ON register-start's HOOKS, and a bare probe has
-- none. Without this the feed still publishes and the ImGui panel still fills
-- in -- the first photograph of this run showed exactly that, a correct panel
-- and no strip -- because the panel reads the publication while the strip is a
-- gui LAYER that has to be attached.
Strip.attach()

-- LIVE FRAMES, not a rollout: this run is also photographed, and a rollout
-- never draws.
local function step(set)
  pcall(joypad.set, set or {})
  Feed.publish()
  emu.frameadvance()
end

local seen = {}
local function observe()
  local got = vsav.publishedlanes(0, 8)
  -- TWO MAPS, AND THE SECOND ONE IS THE POINT.
  --
  -- `byname` holds each lane's FRAMES, and a lane with no length reports none --
  -- the binding says so explicitly, because a zero would read as "over already"
  -- instead of "not knowable". So `byname[x] ~= nil` asks "does x have a
  -- length", NOT "is x present".
  --
  -- The gap lane is exactly the case where those differ: it is always present
  -- and never has a length. Testing it through `byname` reported it missing on
  -- all 34 reacting ticks and failed a check that was measuring the probe.
  local labels, byname, present = {}, {}, {}
  if got then
    for _, l in ipairs(got.lanes) do
      labels[#labels + 1] = l.label
      byname[l.label] = l.frames
      present[l.label] = true
    end
  end
  local m = PhaseModel.lanes(Feed.observe(P1),
                             function(a) return memory.readbyte(a) end)
  seen[#seen + 1] = {
    st2        = memory.readbyte(P1 + P.BLOCKING_OR_HIT_FLAG),
    substate   = memory.readbyte(P1 + P.MOVE_SUBSTATE),
    attacking  = memory.readbyte(P1 + P.IS_ATTACKING),
    n          = got and #got.lanes or 0,
    labels     = table.concat(labels, "+"),
    pushback   = byname["pushback"],
    blockstun  = byname["blockstun"],
    has_gap    = present["then a gap"] or false,
    actionable = m.actionable and m.actionable.frames or nil,
    act_exact  = m.actionable and m.actionable.exact or false,
    -- Is the pushback curve actually ADVANCING this tick? The model's own gate,
    -- so the probe scores each tick against the branch that produced it rather
    -- than against an average of the two.
    walking    = PhaseModel.walking(Feed.observe(P1)),
    idx        = memory.readword(P1 + P.PUSHBACK_TIMER),
    strength   = memory.readbyte(P1 + P.MOVE_STRENGTH_RECEIVED),
    role       = m.role,
    rows       = (function()
      local g = Strip.layout(got, Strip.filters)
      return g and g.rows or 0
    end)(),
  }
end

-- A LONG NEUTRAL APPROACH FIRST, and it is the control rather than setup.
-- P1 does nothing at all for these ticks and the panel must hold nothing.
local NEUTRAL = 50
log("# neutral approach...")
for _ = 1, NEUTRAL do step{}; observe() end
log(("# neutral done, %d ticks"):format(#seen))

-- Walk P2 in and hit P1. P1 holds NOTHING -- a defender who blocks produces the
-- block machine and one who does not produces hitstun; both are the reacting
-- role and both are worth seeing, but holding back would bias which.
for _ = 1, 40 do step{ [key("P2 " .. (p2_toward == 4 and "Left" or "Right"))] = true }; observe() end
log(("# approach done, %d ticks"):format(#seen))
-- WHERE THE HOLD HAPPENS, when VSAV_HOLD is set: at a REACTING tick with more
-- than one row, not at the end of the run.
--
-- Holding after the loops captured a NEUTRAL frame -- by tick 180 P1 has long
-- recovered, so the strip correctly published nothing and the photograph showed
-- an empty screen. The reacting stretch is about 34 ticks in the middle, and it
-- is the only part worth a picture.
--
-- Enough ticks are collected first that the checks below still have something
-- to score: breaking at the first reacting tick would hold a good frame and
-- fail "the hit actually landed" on a technicality.
local HOLD = os.getenv("VSAV_HOLD")
local held = false
for _ = 1, 90 do
  local i = #seen
  step{ [key("P2 Strong Punch")] = (i % 40 < 3) }
  observe()
  if HOLD and not held then
    local n = 0
    for _, s in ipairs(seen) do if s.role == "reacting" then n = n + 1 end end
    local now = seen[#seen]
    if n >= 12 and now.role == "reacting" and now.rows >= 2 then
      log(("# holding at a reacting tick: %d rows, lanes [%s]")
          :format(now.rows, now.labels))
      held = true
      break
    end
  end
end

log(("%d ticks observed"):format(#seen))

-- ---------------------------------------------------------------------
-- Control: the neutral stretch
-- ---------------------------------------------------------------------

local neutral_ticks, neutral_lanes = 0, 0
for i = 1, math.min(NEUTRAL, #seen) do
  local s = seen[i]
  if (s.attacking or 0) == 0 and (s.substate or 0) == 0 and (s.st2 or 0) == 0 then
    neutral_ticks = neutral_ticks + 1
    neutral_lanes = neutral_lanes + s.n
  end
end

-- ---------------------------------------------------------------------
-- The reacting stretch
-- ---------------------------------------------------------------------

local reacting, pushback_seen, blockstun_seen, gap_seen = 0, 0, 0, 0
local actionable_claims, pushback_grew, max_rows = 0, 0, 0
local walk_ticks, walk_exact, walk_wrong = 0, 0, 0
local pinned_ticks, pinned_exact_claims = 0, 0
local first_walk_bad = nil
local prev_pb, prev_idx = nil, nil
for _, s in ipairs(seen) do
  if s.role == "reacting" then
    reacting = reacting + 1
    if s.rows > max_rows then max_rows = s.rows end
    if s.pushback then
      pushback_seen = pushback_seen + 1
      -- THE INDEX ASCENDS, so the REMAINDER must shrink -- WITHIN ONE HIT.
      -- A fresh hit resets the index (0x018828 `clr.w 0x164(a1)` at hit
      -- registration), so the remainder legitimately jumps back to the full
      -- curve. A live run flagged exactly that as a bug when a second hit
      -- landed; scoring it would have made the check demand the game not hit
      -- twice.
      local reset = prev_idx and s.idx < prev_idx
      if prev_pb and not reset and s.pushback > prev_pb then
        pushback_grew = pushback_grew + 1
      end
      prev_pb = s.pushback
      prev_idx = s.idx
    else
      prev_pb, prev_idx = nil, nil
    end
    if s.blockstun then blockstun_seen = blockstun_seen + 1 end
    if s.has_gap then gap_seen = gap_seen + 1 end

    -- THE TWO BRANCHES ARE SCORED SEPARATELY, because they make different
    -- promises and averaging them would hide either one failing.
    local curve = MoveData.pushback_curves and MoveData.pushback_curves[s.strength]
    if s.walking then
      walk_ticks = walk_ticks + 1
      if s.act_exact and curve and s.actionable == (#curve - s.idx) then
        walk_exact = walk_exact + 1
      else
        walk_wrong = walk_wrong + 1
        if not first_walk_bad then
          first_walk_bad = ("idx %d curve %s claimed %s exact=%s")
            :format(s.idx, curve and #curve or -1, tostring(s.actionable),
                    tostring(s.act_exact))
        end
      end
    else
      pinned_ticks = pinned_ticks + 1
      -- Pinned must never claim EXACT. The figure itself may be offered.
      if s.act_exact then pinned_exact_claims = pinned_exact_claims + 1 end
    end
  end
end

log(("neutral %d ticks / %d lanes | reacting %d ticks: pushback %d, "
     .. "blockstun %d, gap %d, pushback grew %d, max strip rows %d | "
     .. "WALKING %d ticks (%d exact, %d wrong), PINNED %d ticks (%d claimed exact)")
    :format(neutral_ticks, neutral_lanes, reacting, pushback_seen,
            blockstun_seen, gap_seen, pushback_grew, max_rows,
            walk_ticks, walk_exact, walk_wrong, pinned_ticks, pinned_exact_claims))

Dev.check(run, neutral_ticks >= 20,
  ("observed at least 20 genuinely neutral ticks (got %d) -- the control has to "
   .. "happen for its silence to mean anything"):format(neutral_ticks))

Dev.check(run, neutral_lanes == 0,
  ("the panel held NOTHING through the neutral approach (%d lanes)")
    :format(neutral_lanes))

Dev.check(run, reacting >= 10,
  ("the hit actually landed -- at least 10 reacting ticks (got %d); 0 reads "
   .. "exactly like success"):format(reacting))

Dev.check(run, pushback_seen > 0 and pushback_grew == 0,
  ("the pushback remainder appeared (%d ticks) and never GREW (%d did) -- "
   .. "PUSHBACK_TIMER ascends, so a remainder that grows is the bug")
    :format(pushback_seen, pushback_grew))

Dev.check(run, gap_seen == 0,
  ("the phantom `then a gap` lane is GONE (%d ticks still drew it) -- Phase 30 "
   .. "settled that there is no wait after the curve; this check used to assert "
   .. "the opposite"):format(gap_seen))

Dev.check(run, walk_ticks > 0,
  ("the curve actually WALKED at some point (%d ticks) -- if it never does, "
   .. "every check below is vacuous and reads exactly like success")
    :format(walk_ticks))

Dev.check(run, walk_wrong == 0,
  ("while walking, time-to-actionable == #curve - index and is EXACT on every "
   .. "tick (%d of %d wrong)%s -- Phase 30: the defender is actionable exactly "
   .. "when the curve is exhausted")
    :format(walk_wrong, walk_ticks,
            first_walk_bad and ("; first: " .. first_walk_bad) or ""))

Dev.check(run, pinned_exact_claims == 0,
  ("while PINNED, nothing was claimed exact (%d of %d ticks did) -- the index "
   .. "sits at the full curve length before the walk starts, and claiming it "
   .. "overstates by up to +7"):format(pinned_exact_claims, pinned_ticks))

-- ---------------------------------------------------------------------
-- Hold the frame, so the multi-row strip can be photographed
-- ---------------------------------------------------------------------
--
-- This is the only role with CONCURRENT lanes, so it is the only capture that
-- exercises the row packing at all. The marker goes out last, as in the other
-- hold rigs: `lemalta test` polls the log and tears the run down the moment it
-- appears, so emitting it before the hold leaves nothing to photograph.
if held then
  local slot = "defender_lanes.fs"
  pcall(savestate.save, slot)
  Dev.check(run, true, "holding the frame -- capture during this window")
  for _ = 1, 60 * 40 do
    pcall(savestate.load, slot)
    Feed.publish()
    emu.frameadvance()
  end
end

Dev.finish(run)
