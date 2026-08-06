--[[
  One knockdown, every column we can see, per tick.

  WHY. The wakeup views are accurate and not yet trustworthy: nothing lets you
  check the model's claim against what the game did, tick by tick. This produces
  the artifact that makes that possible -- the detailed look at the game in
  motion -- and it is the input tools/timeline.py renders.

  WHAT IS NEW HERE versus record_wakeup.lua, which records the same situation:

    Observers.WAKEUP_FULL   the superset. WAKEUP's 29 columns plus the ones
                            nobody was recording: the real Status 2 (+0x006,
                            where the recovery window dispatches), the +0x023
                            cue that makes the model withhold five characters'
                            countdowns, X velocity/acceleration (the roll SLIDE
                            is an X motion and neither was captured), and the
                            block/health groups that were defined and unused.
    skipped                 whether the game computed this tick and never drew
                            it -- already on the wire from the tick service and
                            discarded until now
    tick_abs                the unwrapped clock. The counter is a BYTE; keying
                            anything on it collides every 256 ticks.

  THE ZERO CHECK IS THE POINT. A newly added column that is wrong reads as a
  column of zeros, which looks exactly like a quiet byte. So every new column is
  asserted to MOVE across the recording, and the ones that legitimately may not
  are named and excluded rather than quietly tolerated.

    VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
      --lua scripts/probes/wakeup/record_wakeup_detail.lua \
      --log wakeup_detail-morrigan-roll-p1.log --marker DETAIL_DONE --timeout 250

  Then render it:

    python3 tools/timeline.py \
      scripts/probes/wakeup/wakeup_detail-morrigan-roll-p1.ndjson

  THE LOG NAME CARRIES THREE FIELDS, NOT ONE. `Dev.begin` builds it as
  `("wakeup_detail-%s-%s-%s.log"):format(slug, mode, VSAV_DOWNED or "p1")`, so
  the default run writes `wakeup_detail-morrigan-roll-p1.log`. This header said
  `--log wakeup_detail-morrigan.log` until 2026-08-06, which is a file nothing
  writes: lemalta would have polled it, timed out, and reported a HANG on a run
  that finished. `tools/probe_headers.py` could not see the disagreement -- its
  `log =` parser handles a literal and a `..` concatenation but not the
  `("..."):format(...)` form -- so change `--log` by hand whenever you change
  VSAV_ROLL_CHAR, VSAV_WAKEUP_MODE or VSAV_DOWNED.

  EXPECT: `SUMMARY: 7 passed, 0 failed`. The checks, in order:

    * the downed player is the one named (P1 unless VSAV_DOWNED says otherwise)
    * the rollout restored the machine
    * `the recording covers the exchange (N ticks)`, N > 100 -- the non-vacuity
      gate. A short recording is what a knockdown that never happened looks
      like, and every column check below it would pass on 3 rows
    * `the unwrapped clock advances by exactly one every tick (0 bad)` -- this
      is what tick_abs exists for; the raw counter is a BYTE and wraps every 256
    * `every column that describes the knockdown MOVES ... (frozen: none)` --
      the zero check. A newly added column read at a wrong offset reads as a
      column of zeros, which looks exactly like a quiet byte
    * `+0x020..0x023 is one longword and 3 of its four bytes move`
    * `the model produced lanes to draw`

  [MEASURED 2026-08-03] `scripts/probes/wakeup/wakeup_detail-morrigan-roll-p1.log`
  -- Morrigan rolling, P1 downed, 190 ticks recorded, 380 stream records:

    status2 4 distinct   cue 2   x_vel 37   x_acc 2   red 2   white 2
    in_held 3   in_pressed 3   in_released 2
    anim_b2, invuln, pushback  held constant (named and excluded, not frozen)
    anim_t 33 / anim_new 5 / anim_b2 1 / cue 2 distinct across the longword
    model: 117 tick(s) with a claim, 117 with lanes
    ticks the game computed but never drew: 0 of 190   (speed is pinned to 0)

  FAIL LOOKS LIKE: a name in the `frozen:` list -- that column is being read at
  the wrong offset, and it is the whole reason this check exists. `x_vel` with 1
  distinct value means the roll SLIDE was not captured and the take is a get-up
  under a roll's filename. A nonzero `ticks the game computed but never drew`
  means `game_speed` was not pinned to 0 and every duration in the stream is on
  the frame clock, not the tick clock.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'
local Scenario  = require 'scripts.dev.scenario'
local Model     = require 'scripts.state.wakeup-model'

local want = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end
local mode = (os.getenv("VSAV_WAKEUP_MODE") or "roll"):lower()

local run = Dev.begin{
  title = "one knockdown, every column, per tick",
  log = ("wakeup_detail-%s-%s-%s.log"):format(
          slug, mode, (os.getenv("VSAV_DOWNED") or "p1"):lower()),
  marker = "DETAIL_DONE",
  savestate = want,
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs observable-rollout support"); Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- WHICH SIDE ENDS UP ON THE FLOOR. VSAV_DOWNED=p1|p2, default p1 unchanged --
-- see Scenario.sides() for why the default must not move.
--
-- The three things that have to swap TOGETHER are the recorded base, the input
-- plan's roles, and the facing. Swapping two of the three walks the attacker
-- away and the run passes having measured nothing.
local S = Scenario.sides()
local toward = Scenario.toward_downed(S)

local APPROACH, HORIZON = 30, 160
local plan = {}
for i = 1, APPROACH do
  plan[i] = Scenario.row{ [S.attacker_key] = { dir = toward } }
end
for i = 1, HORIZON do
  local rolling = (mode == "roll" and i > 12)
                  and { dir = toward, lp = (i % 2 == 0) } or nil
  plan[APPROACH + i] = Scenario.row{
    [S.downed_key]   = rolling,
    [S.attacker_key] = { dir = i < 4 and 2 or 5, hk = i < 4 },
  }
end

-- THE SAVESTATES ARE NOT MIRROR MATCHES, and assuming they were would produce
-- a confidently mislabelled artifact.
--
-- Every state is P1 = the roster character, P2 = Morrigan
-- (scripts/probes/css/css_make_savestate.lua: "P2 = Morrigan -- the default P2
-- cursor position, so P2 costs zero taps every round"). Only the MORRIGAN state
-- is a mirror.
--
-- So VSAV_DOWNED=p2 with VSAV_ROLL_CHAR=zabel would record MORRIGAN's wakeup
-- into a file named for Zabel, and every number taken from it would be wrong
-- while looking perfectly reasonable. Refuse instead.
local downed_char   = memory.readbyte(S.downed + P.CHAR_ID)
local attacker_char = memory.readbyte(S.attacker + P.CHAR_ID)
log(("# downed side %s: char_id %d ; attacker: char_id %d")
  :format(S.label, downed_char, attacker_char))
Dev.check(run, S.label == "p1" or downed_char == attacker_char,
  ("VSAV_DOWNED=p2 needs a MIRROR savestate -- every state is P1=<char>, "
   .. "P2=Morrigan, so studying P2 here would record char_id %d while the run "
   .. "is named for char_id %d. Use VSAV_ROLL_CHAR=morrigan, or make a "
   .. "vsavj_p2_<char> state first."):format(downed_char, attacker_char))
if not (S.label == "p1" or downed_char == attacker_char) then
  Dev.finish(run); return
end

local rec = Recorder.open{ run = run, base = S.downed,
                           observers = Observers.WAKEUP_FULL,
                           name = ("%s_%s_%s"):format(slug, mode, S.label) }
rec:start()
local r = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()

Dev.check(run, r and r.restored, "the rollout restored the machine")
Dev.check(run, #rec.rows > 100, ("the recording covers the exchange (%d ticks)")
  :format(#rec.rows))
if #rec.rows == 0 then Dev.finish(run); return end

local cov = rec:coverage()
log(("# %d rows, coverage %s"):format(#rec.rows, tostring(cov)))

-- THE UNWRAPPED CLOCK. Strictly increasing by construction; a repeat or a jump
-- means the unwrap is wrong, and everything keyed on it would be wrong quietly.
local bad_abs, wraps = 0, 0
for i = 2, #rec.rows do
  local a, b = rec.rows[i - 1].tick_abs, rec.rows[i].tick_abs
  if not (a and b) or b ~= a + 1 then bad_abs = bad_abs + 1 end
  if rec.rows[i].tick < rec.rows[i - 1].tick then wraps = wraps + 1 end
end
log(("# tick_abs: %d irregular step(s); the byte wrapped %d time(s)")
  :format(bad_abs, wraps))
Dev.check(run, bad_abs == 0,
  ("the unwrapped clock advances by exactly one every tick (%d bad)")
    :format(bad_abs))

-- EVERY NEW COLUMN MUST MOVE. A wrong offset reads as a column of zeros, which
-- is indistinguishable from a byte that simply never changes -- so the ones
-- that legitimately hold still are named here rather than silently allowed.
local function spread(key)
  local seen, n = {}, 0
  for _, row in ipairs(rec.rows) do
    local v = row[key]
    if seen[v] == nil then seen[v] = true; n = n + 1 end
  end
  return n
end

local NEW = { "status2", "cue", "anim_b2", "x_vel", "x_acc",
              "invuln", "pushback", "red", "white",
              "in_held", "in_pressed", "in_released" }
local still = {}
for _, k in ipairs(NEW) do
  local n = spread(k)
  -- The constant VALUE matters when there is only one: a frozen 0 and a frozen
  -- 0x40 say different things about whether the offset is being read at all.
  local held = (n == 1) and ("  (held %s)"):format(tostring(rec.rows[1][k])) or ""
  log(("#   %-9s %d distinct value(s)%s"):format(k, n, held))
  if n < 2 then still[#still + 1] = k end
end

-- WHICH CONSTANTS ARE HONEST.
--
-- `red`/`white` hold still without chip damage and `invuln`/`pushback` when
-- nothing grants them -- those describe the situation, not the wiring.
--
-- `anim_b2` (+0x022) was in this list and should not have been: memory-map
-- documents it as "an X displacement in some move code", so a knockdown holding
-- it at one value is the expected reading, not a fault. Measured: constant
-- across all 190 ticks.
--
-- What proves +0x022 is being READ correctly is its NEIGHBOURS. 0x020..0x023
-- are one longword, loaded together by `move.l (a0), 0x20(a6)` at 0x027EEC, so
-- if the timer, the new-animation flag and the +0x023 cue all move, the read is
-- landing on the right longword and a still +0x022 is data.
-- The input words MUST move: this sweep drives P1 into a roll, so the game's
-- own view of the pad cannot be constant. A frozen in_held is the difference
-- between recording what the GAME saw and recording nothing.
-- `cue` (+0x023) is NOT here, and that is a correction. It moved for Morrigan
-- and held still for Zabel, and both are right: +0x023 is the exit condition
-- only for the phases that WATCH it (Q-Bee's roll recovery, the get-ups of
-- Victor/Felicia/Q-Bee). Zabel's roll is the ANIMATION kind and exits on
-- ANIM_NEW_FLAG instead, so a constant cue is his mechanism, not a bad offset.
-- Demanding it move encoded a claim about the character rather than the read.
local MUST_MOVE = { status2 = true, x_vel = true, x_acc = true,
                    in_held = true, in_pressed = true }
local frozen = {}
for _, k in ipairs(still) do if MUST_MOVE[k] then frozen[#frozen + 1] = k end end
Dev.check(run, #frozen == 0,
  ("every column that describes the knockdown MOVES -- a constant one is what a "
   .. "wrong offset looks like (frozen: %s)")
    :format(#frozen > 0 and table.concat(frozen, ", ") or "none"))

-- The longword check that licenses the paragraph above.
-- AT LEAST TWO of the four bytes, not three named ones. The longword read is
-- what is being checked; which of its bytes carry signal is per-character and
-- naming them turns a wiring check into a mechanism claim.
local moving = 0
for _, k in ipairs({ "anim_t", "anim_new", "anim_b2", "cue" }) do
  if spread(k) > 1 then moving = moving + 1 end
end
Dev.check(run, moving >= 2,
  ("+0x020..0x023 is one longword and %d of its four bytes move, so the read "
   .. "lands on it (anim_t %d, anim_new %d, anim_b2 %d, cue %d distinct)")
    :format(moving, spread("anim_t"), spread("anim_new"),
            spread("anim_b2"), spread("cue")))

-- THE MODEL STREAM, carrying the lanes rather than a count of them.
local claims, with_lanes = 0, 0
for _, row in ipairs(rec.rows) do
  local m = Model.lanes(row)
  if m.actionable then claims = claims + 1 end
  if #m.lanes > 0 then with_lanes = with_lanes + 1 end
  if run.streams then
    local labels, starts, lens, pend = {}, {}, {}, {}
    for li, l in ipairs(m.lanes) do
      labels[li] = l.label
      starts[li] = l.start or 0
      lens[li]   = l.frames or false   -- never 0: that reads as "over already"
      pend[li]   = l.pending and true or false
    end
    run.streams:emit(("%s_%s_%s.model"):format(slug, mode, S.label), {
      tick = row.tick, tick_abs = row.tick_abs,
      phase = m.phase, span = m.span,
      handler_known = m.handler_known,
      actionable = m.actionable and m.actionable.frames or nil,
      exact = m.actionable and m.actionable.exact or false,
      lanes = #m.lanes,
      lane_labels = labels, lane_starts = starts,
      lane_frames = lens,   lane_pending = pend,
    })
  end
end
log(("# model: %d tick(s) with a claim, %d with lanes"):format(claims, with_lanes))
Dev.check(run, with_lanes > 0, "the model produced lanes to draw")

-- WHICH TICKS THE PLAYER NEVER SAW. At the harness's pinned speed 0 this is
-- none, and that is the correct answer -- reported rather than asserted, since
-- the interesting case is a run at turbo.
local skipped = 0
for _, row in ipairs(rec.rows) do if row.skipped then skipped = skipped + 1 end end
log(("# ticks the game computed but never drew: %d of %d"):format(skipped, #rec.rows))

log(("# render:  python3 tools/timeline.py %s"):format(
  (run.streams and run.streams.path) and tostring(run.streams.path) or "<the .ndjson>"))

Dev.finish(run)
