--[[
  Measure one character's roll slide, and check it against what the ROM says.

  WHAT THIS TESTS. tools/roll_handlers_from_rom.py decodes all eleven roll
  handlers and predicts, per character, how long the slide lasts and which
  LANDED_STATE it runs in. This drives that character into a real roll and
  compares. The prediction is read from scripts/state/wakeup-rom.lua through
  the model -- never retyped here, because a probe carrying its own copy of the
  answer is a probe that agrees with itself.

  THE PHASE IS NOT A CONSTANT, and assuming it was is what made this probe's
  previous results wrong for seven characters. Phase 0 picks its own successor:

    Bishamon   0 -> 4 -> 6     slides in 6
    Demitri    0 -> 2 -> 4     slides in 4, and has no phase 6 AT ALL
    Lei-Lei    0 -> 2          slides in 2

  Hardcoded to LANDED_STATE 6, this measured Bulleta's and Victor's RECOVERY
  (4-5 ticks) and reported "phase 6 never entered" for the four characters
  whose handler has only three phases. Both read as data about the roll. They
  were data about the probe.

  THREE MECHANISMS end the slide, so there is no single number to expect:

    timer      +0x26 armed with a literal, counted down
    animation  exit when ANIM_NEW_FLAG (+0x21) goes negative -- one cycle of
               that character's own roll block, which is why Zabel is 20 and
               the four characters sharing his handler are 24
    physics    a ballistic HOP; Physics_IntegrateAndGroundTest (0x0273E2) runs
               until it reports the floor

  The LANDED_STATE progression is logged run-length encoded on every run,
  whatever the verdict. Durations alone cannot separate "the slide was short"
  from "that was not the slide", and that distinction is the whole history of
  this file.

  ROLES ARE REVERSED HERE. Every catalogued savestate is p1_<char> versus
  Morrigan, so to observe a non-Morrigan defender the ATTACKER must be P2 and
  the recorded player P1. That is the only way to vary the defender with the
  states we have.

    VSAV_ROLL_CHAR=aulbath lemalta test --alongside \
      --lua scripts/probes/wakeup/record_animation_roll.lua \
      --log record_animation_roll-aulbath.log \
      --marker ANIM_ROLL_DONE --timeout 300

  If the env var does not survive the trip through Wine the run FAILS by name
  rather than quietly recording the default character -- see the gate below.
  That matters more than the convenience: a propagation failure that silently
  answered for Zabel again would look exactly like a confirmation.

  THE EVIDENCE IS NAMED AFTER THE CHARACTER, and that is not cosmetic. The first
  cast-wide sweep wrote every run to one `record_animation_roll.log`/`.ndjson`
  and tagged every take "zabel", so fifteen recordings overwrote each other and
  the survivor was Lilith's data under Zabel's name. The per-tick streams that
  would have answered the follow-up questions -- which LANDED_STATE sequence the
  short readings actually run -- had to be re-measured because of a filename.
  `--log` names the file lemalta POLLS and `Dev.begin{log=}` names the file this
  writes: they must agree, or the run times out on a zero-byte log.

  EXPECT: `SUMMARY: 11 passed, 0 failed`, and the line that carries the answer:

    # ok   <what> matches the ROM prediction (N predicted, N measured)

  EXACT, not a tolerance -- see the comment at the check itself. The timer and
  physics kinds compare against `dec.slide`; the animation kind compares phase 0
  to the end of the slide against `dec.slide + 1`, because a `0x40` terminator
  is spent for duration +1.

  [MEASURED 2026-08-02] all fifteen characters, one log each beside this file,
  every one `11 passed, 0 failed`:

    char       ROM kind        predicted  LANDED_STATE  measured
    anakaris   animation          24          6            24
    aulbath    animation          24          6            24
    bishamon   physics            28          6            28
    bulleta    physics            24          4            24
    demitri    physics            24          4            24
    felicia    physics            13          4            13
    gallon     animation          20          4            21   (20+1)
    jedah      animation          24          6            24
    leilei     anim-or-timer      20          2            21   (20+1)
    lilith     timer              24          6            24
    morrigan   timer              24          6            24
    qbee       timer              24          4            24
    sasquatch  animation          24          6            24
    victor     physics            24          4            24
    zabel      animation          20          6            20

  Read the LANDED_STATE column, not just the duration: it is the evidence for
  the paragraph above -- three different phases host the slide, and Demitri has
  no phase 6 at all. Gallon and Lei-Lei measure 21 against a 20-tick block
  because their check is the `+1` animation form, and their log says so
  (`animation kind: 21 ticks from LANDED_STATE N to the end of the slide`).

  FAIL LOOKS LIKE: `the LOADED character is the one requested` failing, which
  means VSAV_ROLL_CHAR did not survive the trip through Wine and the run is
  answering for the default character under your character's filename -- the
  exact failure this probe was rewritten to make loud. `P1 rolled
  (ROLL_DIRECTION went non-zero)` failing means the mash never landed and the
  recording is a get-up. A duration off by 2 or more from the ROM figure is a
  real finding about the decode; off by exactly 1 on a timer or physics
  character means the terminator convention is being applied to the wrong kind.

  A STALE LOG SITS BESIDE THIS FILE UNDER THE OLD NAME. `record_animation_roll.log`
  and `.ndjson` (no character suffix) are the survivor of the overwrite disaster
  described above -- fifteen runs into one filename, all tagged "zabel". It reads
  `SUMMARY: 8 passed, 0 failed` against the per-character logs' 11, so it also
  predates three of the current checks. Nothing writes that name any more. Do not
  read it as a result for any character.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'
local Scenario  = require 'scripts.dev.scenario'
local WakeupModel = require 'scripts.state.wakeup-model'

-- THE WHOLE CAST, slug -> char_id. Slugs are the savestate spellings, which is
-- why lei-lei and q-bee lose their hyphens here.
--
-- Id 11 (Random Select) is deliberately absent: it is a select-screen slot, not
-- a fighter, and its hurt-table pointer ALIASES Zabel's. Iterating the roll
-- handler table without excluding it yields a sixth row of Zabel's data wearing
-- another name.
--
-- Opened up from the five animation-driven characters to all fifteen: every
-- handler is decoded now, so every character has a prediction worth checking.
local CHARS = {
  bulleta = 0, demitri = 1, gallon = 2, victor = 3, zabel = 4,
  morrigan = 5, anakaris = 6, felicia = 7, bishamon = 8, aulbath = 9,
  sasquatch = 10, qbee = 12, leilei = 13, lilith = 14, jedah = 15,
}
local SHARED = CHARS   -- name kept for the gates below

local want = (os.getenv("VSAV_ROLL_CHAR") or "zabel"):lower()

-- The slug reaches us from the environment and goes into a FILENAME, so strip
-- anything that is not a bare word rather than trusting the trip through Wine.
-- An unknown slug still reaches the gate below and still fails by name; this
-- only decides where the log lands.
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "one character's roll slide, measured against the ROM prediction",
  log = "record_animation_roll-" .. slug .. ".log", marker = "ANIM_ROLL_DONE",
  -- A bare slug: Dev.state_path expands it to vsavj_p1_<slug>.fs and probes
  -- every root at every depth, which is what makes this parameterisable at all.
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
local defender_id = memory.readbyte(P1 + MemoryMap.Player.CHAR_ID)
log(("# requested '%s' (expect char_id %s); loaded P1 char_id %d (attacker is P2)")
  :format(want, tostring(SHARED[want]), defender_id))

-- TWO gates, and the second is the one that earns its keep.
--
-- 1. Is this character even on the animation-driven handler? Recording someone
--    else answers a question nobody asked, and looks like an answer to this one.
-- 2. Is it the character we ASKED for? If VSAV_ROLL_CHAR did not survive the
--    trip through Wine, the savestate silently falls back to zabel -- whose
--    answer we already have and whose block cannot discriminate H1 from H2. A
--    re-confirmation of the anchor would read exactly like a new result.
Dev.check(run, SHARED[want] ~= nil,
  ("'%s' is a known character slug"):format(want))
Dev.check(run, defender_id == SHARED[want],
  ("the LOADED character is the one requested (wanted %s = id %s, got id %d)")
    :format(want, tostring(SHARED[want]), defender_id))
if SHARED[want] == nil or defender_id ~= SHARED[want] then Dev.finish(run); return end

-- P2 walks toward P1, then sweeps. Direction from relative position, never a
-- facing byte (Scenario.toward's own warning).
local p2_toward = (memory.readword(P2 + MemoryMap.Player.X_POS)
                   > memory.readword(P1 + MemoryMap.Player.X_POS)) and 4 or 6

local APPROACH, HORIZON = 60, 130
local plan = {}
for i = 1, APPROACH do plan[i] = Scenario.row{ p2 = { dir = p2_toward } } end
for i = 1, HORIZON do
  -- P1 mashes to force the roll, but only after the sweep has landed.
  local p1 = (i > 12) and { dir = p2_toward, lp = (i % 2 == 0) } or nil
  plan[APPROACH + i] = Scenario.row{
    p1 = p1, p2 = { dir = i < 4 and 2 or 5, hk = i < 4 },
  }
end

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.WAKEUP, name = slug }
rec:start()
local r, ticks = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()

local n, expected = rec:coverage()
Dev.check(run, r and r.restored, "the rollout restored the machine")
Dev.check(run, expected ~= nil and n == expected,
  ("%d samples for a %s-tick span -- every tick captured"):format(n, tostring(expected)))

-- Did a knockdown even happen? Without this the slide measurement below could
-- report 0 and read as "the slide is instant".
local saw_kd, saw_downed, saw_roll = false, false, false
for _, row in ipairs(rec.rows) do
  if row.substate == 4 then saw_kd = true end
  if row.substate == 10 then saw_downed = true end
  if (row.roll_dir or 0) ~= 0 then saw_roll = true end
end
Dev.check(run, saw_kd, "P1 was knocked down (MOVE_SUBSTATE 4)")
Dev.check(run, saw_downed, "P1 reached the downed/getup machine (MOVE_SUBSTATE 10)")
Dev.check(run, saw_roll, "P1 rolled (ROLL_DIRECTION went non-zero)")

-- THE LANDED_STATE PROGRESSION, run-length encoded. Printed for every run,
-- whatever the verdict, because the durations alone cannot tell "the slide was
-- short" from "that was not the slide". This is the line that would have
-- explained the seven characters immediately.
local runs = {}
for _, row in ipairs(rec.rows) do
  if row.substate == 10 then
    local st = row.landed or 0
    local last = runs[#runs]
    if last and last.state == st then
      last.n = last.n + 1
    else
      runs[#runs + 1] = { state = st, n = 1, anim = row.anim }
    end
  end
end
local parts = {}
for _, r0 in ipairs(runs) do
  parts[#parts + 1] = ("%d x%d"):format(r0.state, r0.n)
end
log("# LANDED_STATE while downed: " .. table.concat(parts, " -> "))

-- The measurement, against what the ROM predicts FOR THIS CHARACTER.
--
-- Which phase to watch is NOT a constant. Phase 0 picks its own successor and
-- characters disagree -- Bishamon 0->4->6, Demitri 0->2->4, Lei-Lei slides in
-- 2 -- so a probe hardcoded to LANDED_STATE 6 measured the RECOVERY for some
-- characters and nothing at all for the four who have no phase 6. Both read as
-- data. The phase, the predicted length and the mechanism all come from
-- wakeup-rom.lua, which tools/roll_handlers_from_rom.py generates.
local dec = WakeupModel.decoded_for(defender_id)
Dev.check(run, dec ~= nil, "the ROM decode covers this character")
if not dec then Dev.finish(run); return end

log(("# ROM predicts: kind=%s, slide=%s ticks, in LANDED_STATE %d")
  :format(dec.kind, tostring(dec.slide), dec.slide_state))

local slide_start, slide_end, anim_at_slide = nil, nil, nil
for i, row in ipairs(rec.rows) do
  if row.substate == 10 and (row.landed or 0) == dec.slide_state then
    if not slide_start then slide_start = i; anim_at_slide = row.anim end
    slide_end = i
  end
end

Dev.check(run, slide_start ~= nil,
  ("LANDED_STATE %d (the predicted slide phase) was entered"):format(dec.slide_state))
if not slide_start then Dev.finish(run); return end

local slide = slide_end - slide_start + 1
log(("# MEASURED slide: LANDED_STATE %d for %d ticks (rows %d..%d)")
  :format(dec.slide_state, slide, slide_start, slide_end))
log(("#   anim pointer at slide start: 0x%06X"):format(anim_at_slide or 0))
Dev.check(run, slide > 0, "the slide lasted a measurable number of ticks")

-- WHAT THE SLIDE'S LENGTH IS MEASURED FROM depends on the mechanism, and
-- getting this wrong is worth exactly one tick per character.
--
--   timer, physics   the clock starts when the SLIDE PHASE does. +0x26 is only
--                    decremented there, and the arc is only integrated there,
--                    so the phase's own duration is the whole answer.
--
--   animation        the clock starts at PHASE 0, which is where
--                    SetHurtAnimationById is called. Any phase in between --
--                    the shared handler's one-tick wait on +0x23 -- is already
--                    spending animation ticks. And the exit costs ONE MORE
--                    tick than the block: ANIM_NEW_FLAG goes negative on the
--                    tick AFTER the block's last frame is spent, and the
--                    handler is still in the slide phase when it reads it.
--
-- Measured, not reasoned: Aulbath runs 1 tick of phase 4 then 24 of phase 6
-- (25 = block 24 + 1), Gallon has no intervening phase and runs 21 of phase 4
-- (= block 20 + 1), Lei-Lei 21 of phase 2 (= block 20 + 1). Aulbath only
-- LOOKED exact against the bare block length because his wait tick absorbed
-- the exit tick -- two errors of one, cancelling.
local anim_kind = (dec.kind == "animation" or dec.kind == "anim-or-timer")
local measured, predicted, what = slide, dec.slide, "the slide phase"
if anim_kind then
  local span_start = nil
  for i, row in ipairs(rec.rows) do
    if row.substate == 10 and (row.landed or 0) == dec.roll_next_state then
      span_start = i; break
    end
  end
  if span_start and span_start <= slide_end then
    measured = slide_end - span_start + 1
    predicted = dec.slide and (dec.slide + 1)
    what = "phase 0 -> end of slide"
    log(("# animation kind: %d ticks from LANDED_STATE %d to the end of the slide")
      :format(measured, dec.roll_next_state))
  end
end

-- EXACT, not a tolerance. Every character reproduces its ROM figure to the
-- tick once sampling is on the tick clock; the historical 55-vs-56 split was
-- the old frame-clock instrument, not the game. A tolerance of one here would
-- have hidden all three of the mechanism differences this run found.
Dev.check(run, predicted ~= nil and measured == predicted,
  ("%s matches the ROM prediction (%s predicted, %d measured)")
    :format(what, tostring(predicted), measured))

Dev.finish(run)
