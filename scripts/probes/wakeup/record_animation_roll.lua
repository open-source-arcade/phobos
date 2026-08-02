--[[
  Record a roll from the ANIMATION-DRIVEN handler, and settle how long it lasts.

  tools/roll_handlers_from_rom.py finds two roll implementations:

    kind = timer      Morrigan (and char 14). Phase 4 arms +0x26 = 24 and
                      phase 6 counts it down. A FIXED slide.
    kind = animation  the handler at 0x024EA4, shared by SIX characters --
                      Zabel, Anakaris, Aulbath, Sasquatch, Jedah (and slot 11,
                      Random Select, which is not a fighter). Phase 4 arms
                      nothing; phase 6 does X_POS += X_VELOCITY every tick and
                      exits when ANIM_NEW_FLAG goes negative. The slide lasts
                      as long as the ANIMATION.

  THE QUESTION THIS ANSWERS, restated after Zabel (wakeup-decoded.md #14).
  Zabel's slide measured 20 and his block 0x16E37A sums to exactly 20 -- but he
  CANNOT discriminate the two live hypotheses, because his block has a single
  segment, so both give the same number for him:

    H1  the slide is ONE CYCLE, ending at the first 0x40 loop-back
    H2  the slide runs to the 0x80 frame, where ANIM_NEW_FLAG goes negative

  Every other character on this handler has 0x40 loop-backs before the 0x80,
  where the two predictions diverge hard:

    char        H1    H2
    Zabel       20    20     <- the existing anchor, cannot separate them
    Aulbath     24    90     <- RUN THIS ONE: unmistakable either way
    Sasquatch   24    44
    Jedah       24    27     <- worst choice: 3 ticks is inside frame-boundary
                                artefact range, this very probe produced a
                                23-vs-24 split on one ROM constant already
    Anakaris    24    71     <- do not generalise FROM him: unique anti-pursuit
                                wakeup, and his block is three 0x40 segments

  H1 gives a uniform 24 -- exactly the literal Morrigan's timer-driven handler
  hardcodes -- which is a good story and not a measurement.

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
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'
local Scenario  = require 'scripts.dev.scenario'

-- THE WHOLE CAST, slug -> char_id. Slugs are the savestate spellings, which is
-- why lei-lei and q-bee lose their hyphens here.
--
-- Id 11 (Random Select) is deliberately absent: it is a select-screen slot, not
-- a fighter, and its hurt-table pointer ALIASES Zabel's. Iterating the roll
-- handler table without excluding it yields a sixth row of Zabel's data wearing
-- another name.
--
-- Opened up from the five animation-driven characters to all fifteen because
-- the ROM extractor refuses EIGHT of the eleven handlers -- but a live capture
-- does not need the extractor. Measuring is available where decoding is not.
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
  title = "an animation-driven roll: how long is the slide?",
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

-- The measurement: how many ticks does phase 6 (LANDED_STATE 6) last, and how
-- does that compare with one cycle of the roll animation?
local slide_start, slide_end, anim_at_slide = nil, nil, nil
for i, row in ipairs(rec.rows) do
  if row.substate == 10 and (row.landed or 0) == 6 then
    if not slide_start then slide_start = i; anim_at_slide = row.anim end
    slide_end = i
  end
end
if slide_start then
  local slide = slide_end - slide_start + 1
  log(("# animation-driven slide: LANDED_STATE 6 for %d ticks (rows %d..%d)")
    :format(slide, slide_start, slide_end))
  log(("#   anim pointer at slide start: 0x%06X"):format(anim_at_slide or 0))
  log(("#   Morrigan's timer-driven slide, for comparison: 24"))
  Dev.check(run, slide > 0, "the slide lasted a measurable number of ticks")
  -- Whether it is ONE animation cycle or several is the open question; report
  -- the number and let the ROM block length settle it offline rather than
  -- asserting a multiple here.
else
  Dev.check(run, false, "phase 6 (the slide) was never entered -- nothing to measure")
end

Dev.finish(run)
