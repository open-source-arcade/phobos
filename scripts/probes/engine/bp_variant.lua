--[[
  The _Attempt variant question, rewritten in the harness vocabulary.

  Three earlier attempts at this produced confident but meaningless output. Each
  failed for a reason a precondition would have caught at frame 0:

    * A hand-written char_id table claimed P1 was Morrigan. It is 0x01 = Demitri,
      0x05 = Morrigan -- inverted. Morrigan's breakpoints were armed while
      Demitri's inputs were driven.
    * The driven quarter-circle produced no special at all, so the phase
      comparison it fed was noise.

  So this declares what it needs and stops if the rig doesn't match, rather than
  measuring anyway. lemalta sees the marker plus a parseable SUMMARY and fails
  immediately with the reason, instead of waiting out the whole timeout.

  MOSTLY ANSWERED FROM THE ANNOTATIONS, 2026-08-06 [ROM] -- gate 1 rather than a
  fourth probe. All 161 _Attempt labels across the cast, and the axes separate
  differently:

    BUTTON STRENGTH (L/M/H)  -> NOT indexed. Demitri has exactly ONE
                                DE_ChaosFlare_Attempt (0x02FF7C), not four,
                                even though Chaos Flare has L, M, H and ES
                                versions. There is no _L_/_M_/_H_ or per-button
                                _Attempt label anywhere in the 161.
    AIR vs GROUND            -> NOT A RULE, it follows the HANDLER. Gallon has
                                a separate GA_Beast-Diagonal_Air_Attempt, but
                                Demitri has ONE DE_ChaosFlare_Attempt covering
                                both ground (move 0x00) and air (0x02) --
                                because our own char-moves/demitri.lua records
                                them as sharing a handler ("0x30026, same
                                handler as Ground Chaos Flare"). So an air
                                version gets its own entry only when it has its
                                own handler. Stating this as "air is indexed"
                                was wrong.
    ES (2 buttons, metered)  -> NOT indexed. An ES special uses the SAME
                                motion as its L/M/H versions and differs only
                                in pressing two buttons, so it shares the one
                                entry with them. ES Chaos Flare is inside
                                DE_ChaosFlare_Attempt.
    EX (metered SUPER)       -> INDEXED, its own entry.
                                DE_CommaEX_MidnightPleasure_Attempt,
                                GA_EX_DragonCannon_Attempt. A super has its own
                                motion (often a doubled one), so it needs its
                                own recogniser.

  EX AND ES ARE DIFFERENT THINGS AND THE LABELS ARE CONSISTENT ABOUT IT. BOTH
  COST METER; what differs is what they enhance -- EX is the super, ES is the
  two-button version of an ordinary special. So meter is not the discriminator
  and must not be used as one. An
  earlier note in this repo called the naming inconsistent and was wrong. It
  also flagged GA_EX_DragonCannon_Attempt having no plain GA_DragonCannon_Attempt
  beside it as an anomaly; it is not. Dragon Cannon is a super, so no non-EX
  version exists.

  That is coherent if these are INPUT-MOTION RECOGNISERS rather than move
  entries: L/M/H share one motion (qcf+P) and differ only in the button, so one
  check serves all three; airborne is a different input context; a two-button ES
  move is a genuinely different check. The tables are fixed-stride -- Demitri's
  eight run 0x02FF44, 0x02FF52, 0x02FF60 ... 14 bytes apart -- and the head
  entry is <XX>_Handle_Special_Attempt, i.e. a dispatcher.

  RESOLVED 2026-08-06 -- and four claims in this header were WRONG. The real
  structure is `Special_Attempt_Handlers` at 0x0BD57A, a per-character dispatch
  table of 32 longwords indexed by CHAR_ID*4, decoding to 17 blocks and 159
  entries. Generated, not transcribed: `python3 tools/attempt_tables_from_rom.py
  --check`. Full writeup in docs/per-character-tables.md.

    * SUPERS DO GET ENTRIES -- the counting problem below is answered. The EX
      prefix lives on the BRANCH TARGET, not the recogniser: 6 `_Attempt` labels
      carry EX but FIFTY handler labels do, 48 reached directly.
    * `<XX>_Handle_Special_Attempt` IS NOT A DISPATCHER. It names the block and
      sits on an ordinary recogniser -- Demitri's head is Midnight Bliss,
      Bulleta's Beautiful Memory, Zabel's Hell Dunk, all supers. Reading it as a
      dispatcher loses one super per character, which is most of why the EX
      count looked impossible.
    * THE STRIDE IS NOT FIXED AT 14. A taunt entry has no `lea` and is 10 bytes.
      What looked like a stride was entries of differing length.
    * "161 _Attempt labels" UNDERCOUNTS the table: 159 real entries, six of them
      labelled `_Check` or otherwise, three stray `_Attempt` labels elsewhere.
    * AU_EX_AquaSpread#1/#2 is NOT an artefact -- two entries with different
      motions, 632+K and 632+P.

  RUN FOR THE FIRST TIME 2026-08-06, and the result is that THIS PROBE'S METRIC
  CANNOT ANSWER ITS QUESTION EITHER. SUMMARY: 3 passed, 1 failed.

    MO_SoulFist_Attempt          @ 0x03981A
    MO_SPCL_SoulFist_Air_Attempt @ 0x039828   (14 bytes apart -- the stride)
    input phase: specials=9 (474 frames)
    hits       ground=3598 air=3589
    coincident ground=948  air=948

  The non-vacuity check passed -- nine specials really came out, so the numbers
  are about something. And the two entries ARE distinct addresses, which the ROM
  decode predicts: Morrigan's air Soul Fist has its own handler, so it has its
  own entry, exactly as Gallon's air Beast Diagonal does and Demitri's air Chaos
  Flare does not.

  BUT THE COINCIDENCE COUNTS ARE IDENTICAL, 948 and 948, AND THAT IS THE
  PROBLEM. This header already argued that raw hit counts cannot answer the
  question because these addresses are the input CHECK, which runs every frame
  regardless (~2.55/frame idle). Coincidence was the proposed fix. It is not
  one: BOTH checks are still running during every frame a special comes out, so
  coincidence measures "was this check running", not "did this check MATCH".
  Two non-discriminating metrics, one level apart.

  WHAT WOULD ACTUALLY DISCRIMINATE: whether the BRANCH WAS TAKEN. Each entry is
  `lea 0xNNN(a6),a4 / jsr INPUT_<motion>_Check / bne <handler>` -- so watch the
  HANDLER, the branch target, not the recogniser. A handler only executes when
  its motion matched. `python3 tools/attempt_tables_from_rom.py --json` emits
  every entry's handler address, which is what makes this cheap now and was not
  available when this file was written.

  The failing check's wording is also inverted against what is now known: it
  asserts "ground and air differ in coincidence -- indexed per VARIANT", and the
  ROM decode says the index is the HANDLER. Identical counts are consistent with
  that, not evidence against it -- but neither are they evidence FOR it, because
  the metric cannot tell.

  BUTTON STRENGTH: ANSWERED 2026-08-06, AND NOT BY THIS FILE. [ROM] It is
  resolved DOWNSTREAM of the recogniser, inside the move's HANDLER, by one
  routine shared by all 17 blocks -- CHAR_SPCL_StrengthAllocation-P_Check
  (0x02904A) / -K_Check (0x029062). It ORs INPUT_PRESSED (+0x126) with
  INPUT_RELEASED (+0x128), masks to the punch bits (0x07; kicks 0x70 >> 3),
  and indexes a table at 0x02909E to write INCOMING_MOVE_STRENGTH (+0x102):
  L/M/H = 0/2/4, any two buttons = 6 (ES), downgraded to the weakest button
  pressed when METER_STOCKS is 0. The recogniser never sees strength at all --
  its descriptor carries one button-GROUP mask (0x0F punch / 0xF0 kick), so
  one descriptor serves LP, MP and HP. Full decode in
  docs/per-character-tables.md; live check in verify_strength_allocation.lua.

  ONE CONCRETE REASON THE METRIC COULD NOT WORK, worth recording next to the
  948/948: Morrigan's ground and air Soul Fist entries (0x03981A, 0x039828)
  call the SAME recogniser address, 0x029DCA. The two hooks were watching two
  addresses whose checks are literally the same routine invoked twice per
  frame, so identical counts were the only possible outcome. `[ROM]`

  THE HANDLER ADDRESSES TO RE-ASK WITH, so the next session does not re-derive
  them: 0x039920 MO_SPCL_SoulFist (ground) and 0x039944 MO_SoulFist_Air. Count
  those instead of the entries. verify_strength_allocation.lua is built that
  way and carries the control that proves the difference is real -- the ENTRY
  fires during an idle phase with nothing pressed, the HANDLER does not. So the
  original per-MOVE-or-per-VARIANT question is STILL OPEN, and this file cannot
  close it.

  The superseded counting problem, for the record: there are only
  SIX EX-labelled _Attempt entries in the whole cast -- AU_EX_AquaSpread#1 and
  #2, DE_CommaEX_MidnightPleasure, GA_EX_DragonCannon, LE_EX_Bomb,
  LE_EX_Swords. Fifteen characters with two or three supers each should be
  thirty-odd. So either most supers are not EX-labelled in the annotations, or
  most supers do NOT get their own entry and only these six do. Until that is
  settled, "EX is indexed" is true of six moves and unproven of the rest.
  Aulbath having TWO entries for one move (#1 and #2) is a second thread from
  the same knot.

  WHAT IS STILL WORTH RUNNING, and it is now a sharper question than the one
  below: if one entry serves L/M/H, WHERE is the strength resolved? Either the
  handler reads the button after the motion matches, or the strength never
  reaches this path at all. A probe that drives qcf+LP and qcf+HP and watches
  whether the SAME address hits both times answers it -- and unlike hit counts,
  that comparison is not defeated by the ~2.55 hits/frame idle rate, because it
  asks which address rather than how many.

  THE ORIGINAL QUESTION: is the per-character _Attempt table indexed per MOVE or per move
  VARIANT? MO_SoulFist_Attempt and MO_SPCL_SoulFist_Air_Attempt are separate
  labels for what char-moves records as one move. But the addresses are the
  input CHECK, which runs every frame regardless (2.55 hits/frame with nothing
  pressed), so hit counts alone can never answer it. What distinguishes them is
  whether a hit COINCIDES with a special actually coming out.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/bp_variant.lua \
      --log bp_variant.log --marker BP_VARIANT_DONE --timeout 200

  Log lands at scripts/probes/engine/bp_variant.log.

  EXPECT, four checks at most, and the last two only run if the earlier ones
  cleared:

    1. both catalogue entries exist
    2. ground and air are distinct addresses (early return if either is nil,
       so the SUMMARY stops at 2 there)
    3. NON-VACUITY -- watch.entries > 0, "a special actually came out". This
       is the check the whole file turns on. The _Attempt addresses are the
       input CHECK, which runs every frame regardless (~2.55 hits/frame with
       nothing pressed), so a run whose qcf+P never produced a move still
       reports large, stable, entirely meaningless hit counts. 0 entries
       means every number below it is noise.
    4. only if (3) passed -- coincident ground ~= air, i.e. indexed per
       VARIANT. EQUAL coincidence counts is the per-MOVE answer: a real
       result, reported as a FAIL. Read the verdict off the
       "# coincident ground=N air=M" line, not off pass/fail.

  THE QUESTION HAD NEVER BEEN ASKED UNTIL 2026-08-06, and the only log this
  probe has ever written says so -- dev-scripts/bp_variant.log, 2026-07-26 (the
  pre-move location; a fresh run writes beside this file now):

      # PRECONDITIONS FAILED:
      #   - P1 is Demitri, expected MO
      SUMMARY: 0 passed, 1 failed
      BP_VARIANT_DONE

  THAT LOG IS A RECORD OF AN ABORT, NOT A RESULT. It contains no hit counts, no
  coincidence counts and no verdict, because the run stopped at frame 0. It is
  the precondition working exactly as designed -- and it is worth keeping
  precisely because it is unmistakable: nothing in it could be mistaken for an
  answer to the _Attempt question. Compare that with what the three earlier
  attempts produced, which is why this file was rewritten. `[MEASURED 2026-07-26]`

  The defect was that the precondition could never be SATISFIED. This file
  declared `require.character = {[1] = "MO"}` and no `savestate =`, and nothing
  else in it put Morrigan on P1 -- so on the default rig (Demitri) it aborted
  every time, and the header told the reader to fix it by hand rather than
  fixing the file. A precondition nothing can meet is a probe that cannot run.

  FIXED by adding `savestate = "morrigan"` to Dev.begin. A BARE SLUG, not the
  `"../dev-scripts/savestates/vsavj_p1_morrigan.fs"` this header used to
  suggest: Harness.state_path expands a slug to vsavj_p1_morrigan.fs and probes
  every depth and both cwds, so it resolves from wherever the probe is run,
  while the "../" spelling is correct only for a script two levels shallower
  than this one. The explicit `require.character` stays -- Dev.begin would
  derive it from the filename anyway, but a stated intent should not depend on
  a naming convention.

  So the first run after this change is the FIRST TIME the header's question
  gets asked at all. Treat its answer as new, not as a confirmation. `[OPEN]`

  FAIL LOOKS LIKE: `SUMMARY: 2 passed, 1 failed` with the rig genuinely on
  Morrigan and "# input phase:" reporting 0 entries -- the addresses
  resolved and the driven qcf+P still produced no special, so nothing was
  measured. Also wrong, and quieter: "# coincident ground=0 air=0", which
  fails check 4 for the reason that looks most like the per-MOVE answer --
  no coincidence was ever recorded at all, so the two are equal by absence
  rather than by indexing. Compare the coincident line against the hits line
  before believing either verdict.
]]

local Dev = require 'scripts.dev.harness'
local BP  = require 'scripts.core.breakpoints'

local GROUND = "MO_SoulFist_Attempt"
local AIR    = "MO_SPCL_SoulFist_Air_Attempt"
local PHASE  = 900

local run = Dev.begin{
  title = "Soul Fist ground vs air: per-move or per-variant?",
  log = "bp_variant.log",
  marker = "BP_VARIANT_DONE",
  -- WITHOUT THIS THE PROBE ABORTED AT FRAME 0 ON EVERY RIG. The precondition
  -- below demands Morrigan and nothing here loaded her, so the question this
  -- file exists to ask was never asked once. A bare slug, so Harness.state_path
  -- resolves it at any depth and from either cwd -- see header.
  savestate = "morrigan",
  require = {
    character = {[1] = "MO"},   -- must actually BE Morrigan this time
    in_match  = true,
    inputs    = true,
  },
}
if not run then return end      -- aborted; SUMMARY + marker already written

local log = run.log
local g, a = BP.get(GROUND), BP.get(AIR)
Dev.check(run, g ~= nil and a ~= nil, "both catalogue entries exist")
Dev.check(run, g and a and g.address ~= a.address,
          "ground and air are distinct addresses")
if not (g and a) then Dev.finish(run); return end

log(string.format("# %s @ 0x%06X", GROUND, g.address))
log(string.format("# %s @ 0x%06X", AIR, a.address))

-- Count hits, but ALSO whether a special was live on the same frame. The hit
-- alone means "checked"; the coincidence means "this check is the one that
-- fired the move".
local hits, coincident = {[GROUND] = 0, [AIR] = 0}, {[GROUND] = 0, [AIR] = 0}
local watch = Dev.new_move_watch(1)
local in_special = false

BP.on(GROUND, function()
  hits[GROUND] = hits[GROUND] + 1
  if in_special then coincident[GROUND] = coincident[GROUND] + 1 end
end)
BP.on(AIR, function()
  hits[AIR] = hits[AIR] + 1
  if in_special then coincident[AIR] = coincident[AIR] + 1 end
end)

local driver = Dev.new_driver(run.keys, Dev.PROGRAMS.qcf_punch)

emu.registerafter(function()
  run.frame = run.frame + 1
  if run.frame <= PHASE then
    Dev.release_all()                       -- idle baseline
  else
    Dev.drive(driver)                       -- qcf+P on the ground
  end
  Dev.move_watch_tick(watch)
  in_special = (watch.prev == Dev.SPECIAL)

  if run.frame == PHASE then
    log("# idle phase: " .. Dev.move_watch_summary(watch))
  elseif run.frame >= PHASE * 2 then
    log("# input phase: " .. Dev.move_watch_summary(watch))
    log(string.format("# hits       ground=%d air=%d", hits[GROUND], hits[AIR]))
    log(string.format("# coincident ground=%d air=%d",
                      coincident[GROUND], coincident[AIR]))

    -- The whole point of the rewrite: only claim a result if a move actually
    -- happened. Otherwise say so plainly instead of inventing a verdict.
    local moved = Dev.check(run, watch.entries > 0,
      "a special actually came out (otherwise nothing below means anything)")
    if moved then
      Dev.check(run, coincident[GROUND] ~= coincident[AIR],
        "ground and air differ in coincidence -- indexed per VARIANT")
    end
    Dev.finish(run)
    BP.disarm_all()
    emu.registerafter(nil)
  end
end)
