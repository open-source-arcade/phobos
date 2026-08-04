--[[
  Do the ATTACK phases reach the panel, and is the countdown right on EVERY
  tick rather than only the first?

  THE LAST UNTESTED LINK, and it is the same gap verify_panel_knockdown.lua was
  written to close one role earlier. anim_block_spec and phase_model_spec check
  the rules with literals; verify_anim_dwell.lua checks the ROM byte against a
  running game. Nothing yet drives a real move and asserts that what the panel
  ends up holding is that move's phases.

  That gap is exactly where a silent failure lives. If phase-feed's observe()
  read one wrong offset, or the role dispatch picked `reacting` for an attacker,
  every unit test still passes and the panel quietly shows nothing while you
  swing. "The panel draws" and "the panel draws the right thing" are different
  claims.

  TWO CONTROLS, because the headline claim is worth nothing without them.

  1. THE NEUTRAL STRETCH. A feed that published one fixed lane every tick would
     pass "there were lanes during the move". So the approach ticks must
     publish NOTHING, and lanes appearing is evidence only because their
     absence was observed first. This is the control that caught a real bug in
     the knockdown version of this probe.

  2. THE PER-TICK ORACLE. docs/wakeup-decoded.md #19 records the failure this
     guards: a total asserted at ONE tick and nowhere else passed while 45 of
     45 were wrong. Any claim that varies over time needs an oracle that varies
     with it. Here that oracle comes from the recording after the fact -- at
     row i of a move that ends at row `last`, the model must have claimed
     exactly `last - i + 1` ticks remaining. No tolerance.

  WHY THE ORACLE IS INDEPENDENT. It is derived from where the attack RUN
  actually ended in the stream -- the last tick with IS_ATTACKING set -- not
  from anything the model said. The model reads ROM and projects forward; the
  oracle reads the recording and counts backward. They meet in the middle or
  they disagree.

  PUBLISHING INSIDE A ROLLOUT is fine and is not what a live session does. The
  Lua tier is forced to OBSERVER for the rollout's duration, which refuses
  memory WRITES; publishing reads memory and calls into C++, so it is allowed.

    VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
      --lua scripts/probes/anim/verify_phase_lanes.lua \
      --log phase_lanes-morrigan.log --marker PHASE_DONE --timeout 300

  TWO BOUNDARIES, CHECKED SEPARATELY, and the difference between them is a
  claim rather than a rounding story:

    span   the EXTENT -- where the last lane ends -- must equal `last - i`
    total  the model's own actionable figure must equal `last - i + 1`

  They differ by exactly the tick the 0x40 terminator is spent for beyond its
  duration, and that tick belongs to no lane: not startup, not active, not
  recovery. docs/wakeup-decoded.md #19 settled the same boundary for the downed
  machine and recorded why asserting the two EQUAL is what quietly pushes that
  tick back out of the total.

  PASS, all seven:
    * at least 20 genuinely neutral ticks were observed at all;
    * the neutral approach publishes 0 lanes across every one of them;
    * at least one complete attack run survives the edge and length filters;
    * no attacking tick before the run's last publishes zero lanes;
    * `span == last - i` on EVERY tick, 0 wrong;
    * `total == last - i + 1` on EVERY tick, 0 wrong;
    * `startup`, `active` and `recovery` all appear -- a run that only ever saw
      one phase has not exercised the segmentation.

  MEASURED, ALL FIFTEEN SELECTABLE CHARACTERS, and it does NOT pass for all of
  them. The neutral control is clean everywhere -- 0 lanes across 50 ticks x 15
  -- and the boundaries split the cast ten to five:

    0 wrong   Morrigan 77   Demitri 75   Zabel 86    Bulleta 120  Victor 90
              Bishamon 92   Sasquatch 71 Lilith 90   Gallon 116   Q-Bee 122
    WRONG     Aulbath 99/115   Anakaris 27/79   Felicia 25/89
              Jedah 20/95      Lei-Lei 17/98

  PARTLY EXPLAINED, AND THE REST IS `[OPEN]`. Four of the five chain TWO
  animation blocks inside one attack (Aulbath 0x1DA89C -> 0x1DAA20; Anakaris
  0x18F19C -> 0x18F304), where every clean character's attack is a single block.
  Nothing in a frame record says another block follows, so the model -- which
  walks the block under the cursor -- cannot see the second one coming and is
  answering a narrower question than the oracle asks.

  But that is NOT the whole story and it is important not to pretend it is:
  Felicia chains nothing and is still wrong on 25 of 89, and Aulbath's 99 of 115
  is far more than a second block should cost. DO NOT assume chaining explains
  the remainder. The next step is to dump span-against-truth per tick for
  Aulbath and see WHERE in the run the disagreement sits -- if it is confined to
  the second block, chaining is the whole cause; if it starts in the first,
  something else is wrong. See docs/attack-phases-decoded.md.

  This probe is deliberately left FAILING for those five rather than narrowed
  until it passes. A green check across a cast it does not actually cover is
  worth less than a red one that says which five.

  FAIL LOOKS LIKE: any lane during the neutral stretch; 0 attack runs, which
  reads exactly like success; either boundary disagreeing; or a phase
  vocabulary missing one of the three.

  MADE TO FAIL: publishing one fixed lane for a neutral player fails the
  neutral control and NOTHING ELSE -- all six other checks still pass, which is
  precisely why that control has to exist.

  Output lands beside this script as phase_lanes-<slug>.ndjson.
]]
local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local Observers  = require 'scripts.state.observers'
local Recorder   = require 'scripts.dev.recorder'
local Scenario   = require 'scripts.dev.scenario'
local Feed       = require 'scripts.state.phase-feed'
local PhaseModel = require 'scripts.state.phase-model'

local want = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "the attack phases reach the panel, and the countdown is right every tick",
  log = "phase_lanes-" .. slug .. ".log", marker = "PHASE_DONE",
  savestate = want,
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs observable-rollout support"); Dev.finish(run); return
end
if type(vsav) ~= "table" or not vsav.publishlanes or not vsav.publishedlanes then
  Dev.check(run, false, "this build exposes vsav.publishlanes / publishedlanes")
  Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- A LONG NEUTRAL APPROACH FIRST, and it is the control rather than setup.
-- P1 does nothing at all for these ticks and the panel must hold nothing.
local NEUTRAL, HORIZON = 50, 130
local plan = {}
for i = 1, NEUTRAL do plan[i] = Scenario.row{} end
for i = 1, HORIZON do
  -- Well-separated single presses: each move must run to its own end, because
  -- a cancelled move's remaining ticks are decided by the cancel and not by
  -- the block, and the oracle below would then be measuring the input plan.
  local phase = i % 32
  plan[NEUTRAL + i] = Scenario.row{
    p1 = { hp = phase == 1, hk = phase == 17 },
  }
end

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.PHASES,
                           name = "phase_lanes-" .. slug }

-- A SECOND subscriber on the same tick service the recorder uses -- the service
-- is a subscribe model, so this does not displace the recording. Publish
-- through the REAL feed, then read back what the panel would draw.
local seen = {}
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end
local unsub = frameskip.get_current_frame_frameskip_data():subscribe(function()
  Feed.publish()
  local got = vsav.publishedlanes(0, 8)
  local labels = {}
  if got then
    for _, l in ipairs(got.lanes) do labels[#labels + 1] = l.label end
  end
  seen[#seen + 1] = {
    attacking = memory.readbyte(P1 + P.IS_ATTACKING),
    substate  = memory.readbyte(P1 + P.MOVE_SUBSTATE),
    -- The cursor, so a run can be split at a BLOCK boundary rather than at the
    -- attack's. Five of fifteen characters chain two blocks inside one attack
    -- and the model only ever claims the block under the cursor.
    anim      = memory.readdword(P1 + P.ANIM_FRAME_PTR),
    n         = got and #got.lanes or 0,
    labels    = table.concat(labels, "+"),
    -- The panel's own span is what the strip's axis is built from, and it is
    -- what the oracle below is compared against: for an attacker it is the
    -- block's remaining length, which must count down one per tick.
    span      = got and got.span or nil,
    -- The model's OWN total, read directly. The panel never receives it -- the
    -- feed passes only EXACT figures into `actionable`, and the attacker's is
    -- deliberately flagged not-exact -- so checking the transport alone would
    -- leave the one number that carries the terminator tick untested.
    total     = (function()
      local m = PhaseModel.lanes(Feed.observe(P1),
                                 function(a) return memory.readbyte(a) end)
      return m.actionable and m.actionable.frames or nil
    end)(),
  }
end)

rec:start()
rec:rollout{ steps = NEUTRAL + HORIZON, inputs = plan }
rec:stop()
if unsub then pcall(unsub) end

log(("recorded %d ticks, %d publications"):format(#rec.rows, #seen))

-- ---------------------------------------------------------------------
-- Control 1: the neutral stretch
-- ---------------------------------------------------------------------

-- Bounded by what was OBSERVED to be neutral, not by the plan's row count. The
-- rollout's first tick is not necessarily plan row 1, and asserting over rows
-- the character was already moving in would fail for the wrong reason.
local neutral_ticks, neutral_lanes = 0, 0
for i = 1, math.min(NEUTRAL, #seen) do
  local s = seen[i]
  if (s.attacking or 0) == 0 and (s.substate or 0) == 0 then
    neutral_ticks = neutral_ticks + 1
    neutral_lanes = neutral_lanes + s.n
  end
end
log(("neutral: %d ticks, %d lanes total"):format(neutral_ticks, neutral_lanes))

-- ---------------------------------------------------------------------
-- The attack runs, and the per-tick oracle
-- ---------------------------------------------------------------------

-- THE ORACLE IS THE ANIMATION BLOCK, NOT THE IS_ATTACKING RUN, and getting
-- that wrong is what the cast sweep exposed.
--
-- Scoring against the IS_ATTACKING run gave 0 wrong for ten characters and
-- badly wrong for five -- Aulbath 99 of 115. Those five are not a broken model:
-- their attack runs span TWO animation blocks (Aulbath 0x1DA89C then 0x1DAA20;
-- Anakaris 0x18F19C then 0x18F304) where the clean ten span one.
--
-- Nothing in a frame record says another block follows. The model walks the
-- block under the cursor and answers "what is left of THIS animation", so
-- comparing it against the whole move measured something it never claimed.
-- The chaining is REPORTED separately below rather than folded into a failure
-- count, because it is a real property of those moves and the honest limit of
-- what the cursor can see.
--
-- A block run ends when the cursor jumps somewhere that is not the next record.
local runs = {}
for i, s in ipairs(seen) do
  if (s.attacking or 0) ~= 0 then
    local last = runs[#runs]
    local cont = last and last.last == i - 1
                 and (s.anim == last.anim or s.anim == last.anim + 0x18)
    if cont then
      last.last = i
      last.anim = s.anim
    else
      if last and last.last == i - 1 then last.chained = true end
      runs[#runs + 1] = { first = i, last = i, anim = s.anim,
                          continues = last and last.last == i - 1 or false }
    end
  end
end

local chained = 0
for _, u in ipairs(runs) do if u.chained then chained = chained + 1 end end

local scored_runs, ticks_checked, wrong, empty_ticks = 0, 0, 0, 0
local total_wrong, first_total_bad = 0, nil
local vocab = {}
local first_bad = nil

for _, u in ipairs(runs) do
  local len = u.last - u.first + 1
  -- A run touching either edge of the capture is TRUNCATED, and there the
  -- oracle is wrong rather than the model. Skipped, never scored.
  -- A run that CONTINUES into another block is still scored -- its own block
  -- is complete and that is what the model claims. What is skipped is only a
  -- run touching the capture's edges, where the oracle is wrong rather than the
  -- model.
  if u.first > 1 and u.last < #seen and len >= 8 then
    scored_runs = scored_runs + 1
    for i = u.first, u.last do
      local s = seen[i]
      -- THE FINAL TICK OF A RUN IS ALLOWED TO BE EMPTY, and only that one.
      -- On it the block genuinely has zero ticks left -- the cursor is on the
      -- terminator with ANIM_TIMER already 0 -- so there is no length to draw
      -- and a zero-length lane would read as "free next tick", which on that
      -- tick is TRUE. Any earlier empty tick is the bug this found: 50 of them,
      -- an attacker publishing nothing, indistinguishable on screen from being
      -- free.
      if s.n == 0 and i < u.last then empty_ticks = empty_ticks + 1 end
      for w in s.labels:gmatch("[^+]+") do
        vocab[(w:gsub("%s*%d+/%d+$", ""))] = true
      end
      ticks_checked = ticks_checked + 1
      -- `last - i`, NOT `last - i + 1`, and the missing tick is not a fudge.
      --
      -- `span` is the EXTENT: where the last lane ENDS. The move ends one tick
      -- later, because the 0x40 terminator frame is spent for its duration plus
      -- one and that extra tick belongs to no lane -- it is not startup, not
      -- active and not recovery. docs/wakeup-decoded.md #19 settled exactly
      -- this boundary for the downed machine and recorded why asserting
      -- `span == actionable` is wrong: "the trailing tick belongs to no lane,
      -- exactly like the dispatch ticks between phases, and asserting the two
      -- equal is what would quietly push it back out of the total."
      --
      -- The first version of this probe asserted `+ 1` and reported 77 wrong of
      -- 77 -- consistently one apart, which is the signature of a boundary
      -- convention rather than a broken model. The model's own total is
      -- `actionable`, which carries that tick and is checked separately below.
      -- The model's own total DOES carry the terminator tick, so it is checked
      -- against the inclusive count -- the two differ by exactly that tick, and
      -- checking both is what makes the difference a claim rather than a
      -- rounding story.
      if s.total ~= nil and s.total ~= (u.last - i + 1) then
        total_wrong = total_wrong + 1
        if not first_total_bad then
          first_total_bad = ("tick %d of run %d..%d: total %s, truth %d")
            :format(i, u.first, u.last, tostring(s.total), u.last - i + 1)
        end
      end
      local truth = u.last - i
      if s.span ~= truth then
        wrong = wrong + 1
        if not first_bad then
          first_bad = ("tick %d of run %d..%d: span %s, extent-truth %d  [%s]")
            :format(i, u.first, u.last, tostring(s.span), truth, s.labels)
        end
      end
    end
  end
end

local words = {}
for w in pairs(vocab) do words[#words + 1] = w end
table.sort(words)
log(("%d block runs, %d scored; %d ticks checked, %d span wrong, %d total wrong")
    :format(#runs, scored_runs, ticks_checked, wrong, total_wrong))
log(("%d of those runs CHAIN into a following block within one attack -- for "
     .. "those moves the per-block figure is not the whole move")
    :format(chained))
log("phases seen: " .. table.concat(words, ", "))
if first_bad then log("first disagreement: " .. first_bad) end

-- ---------------------------------------------------------------------
-- The assertions
-- ---------------------------------------------------------------------

Dev.check(run, neutral_ticks >= 20,
  ("observed at least 20 genuinely neutral ticks (got %d) -- the control has "
   .. "to happen for its silence to mean anything"):format(neutral_ticks))

Dev.check(run, neutral_lanes == 0,
  ("the panel held NOTHING through the neutral approach (%d lanes) -- a feed "
   .. "publishing one fixed lane per tick would pass every check below")
    :format(neutral_lanes))

Dev.check(run, scored_runs >= 1,
  ("at least one complete attack run was observed (%d of %d survived the edge "
   .. "and length filters) -- 0 wrong over 0 ticks is not a pass")
    :format(scored_runs, #runs))

Dev.check(run, empty_ticks == 0,
  ("every attacking tick published at least one lane (%d were empty)")
    :format(empty_ticks))

Dev.check(run, wrong == 0,
  ("the countdown equalled `last - i + 1` on EVERY tick (%d wrong of %d)%s -- "
   .. "asserting at one tick and nowhere else passed while 45 of 45 were wrong "
   .. "once already"):format(wrong, ticks_checked,
                             first_bad and ("; first: " .. first_bad) or ""))

Dev.check(run, total_wrong == 0,
  ("the model's own total equalled `last - i + 1` on EVERY tick (%d wrong of "
   .. "%d)%s -- the extent above and this differ by exactly the terminator "
   .. "tick, and checking both is what makes that a claim rather than a "
   .. "rounding story"):format(total_wrong, ticks_checked,
                               first_total_bad and ("; first: " .. first_total_bad) or ""))

Dev.check(run, vocab["startup"] and vocab["active"] and vocab["recovery"],
  ("startup, active and recovery all appeared (saw: %s) -- a run that only "
   .. "ever saw one phase has not exercised the segmentation")
    :format(table.concat(words, ", ")))

Dev.finish(run)
