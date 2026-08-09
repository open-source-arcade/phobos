--[[
  WHAT A PLAYER'S BODY IS DOING, as one named state per tick, for the tape.

  Two states were decoded and confirmed live on 2026-08-07 --
  scripts/state/stance.lua (crouching, `IS_CROUCHING ~= 0`) and
  scripts/state/guard.lua (guarding, `0 < frame+0x0B < 0x80`, SIGNED). Both are
  pure predicates over bytes. This is the layer above them: it turns the two
  into ONE mutually-exclusive vocabulary a timeline row can carry, and it is
  where the decision about how they interact is written down.

  THIS FILE DECIDES NOTHING THE ROM DECIDES. It reads no memory, owns no
  address, and restates neither module's rule -- it CALLS them. If the crouch
  test or the guard test is ever corrected, this file inherits the correction
  and its specs still pass, which is the only reason it is allowed to exist as
  a separate layer at all.

  ----------------------------------------------------------------------------
  ONE ROW, NOT TWO, AND WHY -- the redundancy is EXPLOITED, deliberately
  ----------------------------------------------------------------------------

  Guard kind already encodes stance: frame+0x0B is 1 for a standing guard, 2
  for a crouching guard, 3 for an air guard. So while you are guarding, "am I
  crouching" and "what kind of guard" are not two independent facts, and two
  independent rows would spend the tape's scarcest resource -- vertical room --
  drawing one fact twice on the commonest case there is (crouch-blocking).

  So they share one row and the states are mutually exclusive, with GUARD
  WINNING. That ordering is not arbitrary:

    * guarding is the fact a player acts on. "I was blocking" is the answer to
      "why did that not hit me"; "I was crouching" is a detail of it.
    * guard.lua's rule is the ROM's own gate at 0x0182F6 and it is exact.
      IS_CROUCHING is exact too, but during BLOCKSTUN it is ASSIGNED from the
      opponent rather than from this player's stick (stance.lua, 0x024AB2..) --
      so on precisely the ticks where both are set, the crouch byte is the
      derived one and the guard frame is the primary one.

  WHAT IS LOST BY COLLAPSING THEM, said plainly rather than discovered later:
  the row does not distinguish a HIGH block from a LOW block from an AIR block.
  That distinction is real and it is wanted. It is not drawn because the band
  affords exactly two more legend chips at the rig's measured width (see
  docs-level note in scripts/ui/margin.lua) and a mark whose key does not fit is
  an undecodable colour -- which is the defect the legend exists to prevent.
  It is not thrown away either: `detail()` returns the kind, the publisher puts
  it on the wire, and a probe can assert on it. The moment the band's height
  problem is solved, the kind has a name, a colour and a spec already waiting.

  ----------------------------------------------------------------------------
  THE ONE PLACE THEY ARE NOT REDUNDANT IS A FINDING, so it gets a name
  ----------------------------------------------------------------------------

  guard.lua records that the ROM picks the high/low arm at 0x018352 from the
  defender's IS_CROUCHING (+0x121) -- NOT from the guard-kind byte it read at
  0x0182F6. Two separate reads of what ought to be one fact:

      "the two agree in practice (you are crouch-guarding because you are
       crouching) but they are separate reads"   -- scripts/state/guard.lua

  "In practice" is a hypothesis, and this module is where it becomes checkable.
  `detail().split` is true when the guard kind and the crouch byte disagree:

      kind 1 (standing guard)  expects IS_CROUCHING == 0
      kind 2 (crouching guard) expects IS_CROUCHING ~= 0
      kind 3 (air guard)       expects IS_CROUCHING == 0
                               -- every takeoff path stance.lua found clears it
                                  (0x022A44 shared, 0x0267C8 Anakaris)

  `[OPEN]` A split has never been observed; nothing has looked. It is exposed
  rather than assumed away so a probe can FAIL on it, exactly as
  Stance.contradiction and Guard.unexpected_kind are. If it ever fires, the
  finding is which of the two reads is stale, and that is a real question about
  0x018352 rather than a bug here.

  ----------------------------------------------------------------------------
  AIRBORNE IS DECODED, AND IS STILL NOT ON THIS RIBBON. TWO REASONS, BOTH HARD
  ----------------------------------------------------------------------------

  `scripts/state/airborne.lua` exists: AIR_STATE (+0x038), tested `~= 0`, which
  is the game's own convention rather than an invention -- of 96 reads in player
  context, 95 are a bare `tst.b` and 94 branch on Z, and the block handler picks
  air-block over ground-block off this byte alone (0x023954). Global by
  construction, like the two rules above: Anakaris runs his own airborne machine
  and re-implements the same convention (0x0267CC), with no CHAR_ID gate on the
  rule anywhere. So the predicate is available and it is not the problem.

  IT IS NOT DRAWN, and this is a decision rather than an oversight:

  `[SUPERSEDED 2026-08-09]` READ THE THREE REASONS BELOW AS HISTORY, NOT AS THE
  CURRENT STATE. Airborne IS on this ribbon now, as the `jumped` / `launched`
  pair, with chips. The reasons are kept because each was correct when written
  and reason 3 is still load-bearing -- it is WHY the pair sits below crouch in
  the precedence rather than sharing its row -- but reasons 1 and 2 have both
  been paid off, and a reader who stops here comes away believing the opposite
  of what ships. Reason 1's arithmetic still holds and the line was spent
  deliberately; reason 2's provenance gap closed when 0xFF was observed live.
  The current state is the section at the bottom of this header.

    1. THERE IS NO CHIP FOR IT. `[MEASURED 2026-08-07, offline]` the bottom band
       at the rig's 1041px affords exactly TWO more legend chips before the
       legend wraps to a third line; `crouch` and `guard` spend both. A third
       chip takes the band's ask from 129px to 154px, out of a budget that is
       already 25px short and already dropping nine chips. A mark whose key is
       in the `+N` overflow is an undecodable colour, which is the defect the
       legend exists to prevent -- so the constraint is not "is airborne worth
       drawing" but "there is nowhere to name it".
    2. ITS PROVENANCE IS WEAKER THAN THE OTHER TWO'S, and one ribbon means one
       apparent confidence. stance.lua is [MEASURED] live (81 passed / 0 failed,
       255 crouching ticks, all 15 characters) and guard.lua is [MEASURED] live
       (25 blocked ticks, 25 with a guard frame, 0 without). Airborne is [ROM]:
       its probe is written and has not been run. Painting all three in the same
       3px row would let the unmeasured one inherit the measured ones' standing,
       and nothing on screen could tell them apart.

    3. AND THE THIRD REASON IS THE ONE THAT ACTUALLY DECIDES THE DESIGN.
       `[MEASURED 2026-08-08]` A "posture lane" -- standing / crouching /
       airborne as ONE property with three values, sharing this row and one
       legend chip -- was proposed on the premise that crouch and airborne are
       mutually exclusive. THEY ARE NOT.

       scripts/probes/physics/investigate_posture_exclusivity.lua measured
       15 of 15 characters, two byte-identical cast runs: **731 ticks with
       IS_CROUCHING and AIR_STATE both non-zero**, every one of them
       `AIR_STATE=0xFF, IS_CROUCHING=1, MOVE_SUBSTATE=4` -- a crouching player
       who has been SWEPT. The same lane with the player STANDING when swept
       gives 0, which is the control that makes it "the crouch byte is carried
       into the air" rather than "the crouch byte is garbage in the air".
       Overlap was 0 in every other lane driven: jump, crouch, ground block
       and air block.

       The cause is in the ROM and it is not a bug: a LAUNCH is not a TAKEOFF.
       Takeoff clears the crouch byte (0x022A44, 0x0267C8); `SetSubstate_04_1`
       (0x0239A8) writes AIR_STATE = 0xFF at 0x0239BA and does not; and
       `Neutral_RederiveCrouchFromInput` (0x028F1C) is gated out while airborne
       by `0x028F0E tst.b $38(a6)` / `0x028F12 bne`.

       SO THE VOCABULARY DOES NOT COLLAPSE THE WAY GUARD AND CROUCH DO. Guard
       and crouch share a row because guard kind ENCODES stance, so the
       redundancy is real and exploitable. Crouch and airborne are independent
       axes that merely usually differ, which is a different thing and gives no
       such licence. Adding airborne here therefore still costs a chip AND
       needs a precedence rule DECIDED and written down -- exactly like
       `guard` winning above, with its reason -- rather than being waved
       through as "they never overlap". `Stance.of()` already picks airborne
       and says why; that is the precedent to follow, not a fourth invention.

  ----------------------------------------------------------------------------
  WHAT SHIPPED ON 2026-08-09, AND THE ONE THING STILL BLOCKING THE PICTURE
  ----------------------------------------------------------------------------

  The lane was BUILT, as `jumped` / `launched` rather than as one `airborne` --
  the split that carries information, since a viewer can already see that a
  player is off the ground and cannot see whether they chose it. `of()` has the
  two arms, the codes are on the wire (3 and 4, APPEND ONLY), phase-feed passes
  AIR_STATE, and it is specced with both precedence decisions perturbed.

  THE SHELL WIRE IS OPEN AS OF 2026-08-09, and the three things that were
  holding it shut are worth naming because the next state added here meets all
  three again.

  IT USED TO STOP AT TWO. fbneo-rr's enum ended at `MARGIN_BODY_GUARD = 2`,
  `body_col[]` was sized `MARGIN_BODY_GUARD + 1`, and the ingest CLAMPED any
  code outside 0..2 to `MARGIN_BODY_NONE` -- so codes 3 and 4 were not a crash
  and not an error, they silently became "nothing to say" and painted nothing.
  Now: `MARGIN_BODY_JUMPED = 3`, `MARGIN_BODY_LAUNCHED = 4`, and a
  `MARGIN_BODY_COUNT` that every array width and every bound is computed from,
  so growing the enum again does not need a grep.

  THE CLAMP WAS ALSO WHAT MADE THE DRAW SITE SAFE, and that was the trap: the
  draw site indexed `body_col[s]` with NO bounds test of its own, so the safety
  of a memory read depended on a validation four files away that nobody
  standing at the read could see. Loosening the clamp first would have read past
  the array with no crash and no error. There is now a bounds test AT the read
  (`MarginBodyColourOf`, margin_publish.h) and a `[BodyRibbon]` in-process
  self-test on it, gated by `python3 tools/selftest_check.py --check`. Its
  non-vacuity control is a canary buffer: an out-of-range code must not return
  the value that IS at that index. `[MEASURED 2026-08-09]` deleting the bounds
  test takes it from 18/18 to 15/18.

  THE LEGEND CHIPS ARE REAL NOW, and `vocabulary_spec.lua`'s `PENDING_SHELL`
  list -- which asserted their ABSENCE so a key could not name a colour that
  never appears -- was deleted in the same change. It had to be the same
  change: either half alone turns the suite red, which is what the list was for.

  WHAT THE CHIPS COST, decided rather than discovered: `[MEASURED 2026-08-09]`
  the pair takes the band's ask 129px -> 154px and the legend to THREE chip
  lines, and ANY added chip costs the same 25px (swept over one `air`, one
  two-tone `air jump/launch`, and four two-chip namings -- there is no cheaper
  naming to find). The third line was SPENT, on the grounds that a mark whose
  key sits in the `+N` overflow is an undecodable colour and that is the defect
  the legend exists to prevent. At a granted 154px nothing is dropped. At a
  granted 104px -- what a `margin_shrink_game = Never` user gets -- the shipped
  legend ALREADY dropped 13 chips including `guard` and `crouch` before either
  of these existed, so the pair joins a pre-existing defect rather than creating
  one, and the fix for THAT is the setting.

  Three things to carry over rather than rediscover:

    * IT IS NOT A BOOLEAN. 138 sites write 1, 100 clear it, 39 write 0xFF
      (airborne BY REACTION -- launched) and one writes 2 (Lilith, read back in
      her air throw). airborne.lua exposes `is_launched()` as `>= 0x80`
      separately, so "airborne" and "launched" are separable if the ribbon ever
      has room for both -- one byte, not two states that must be merged.
    * AND 0xFF IS NO LONGER `[ROM]`-ONLY. `[MEASURED 2026-08-08]` 1464 ticks of
      it in the run above, on all 15 characters -- the first time the launch
      value has been seen live, closing what verify_airborne_state.lua still
      logged as `launch: NOT OBSERVED`. Lilith's `2` remains `[ROM]` only.
      This matters to the provenance argument in reason 2 above: the airborne
      decode is no longer the weakest of the three, so if that reason ever
      stood alone it no longer does -- reasons 1 and 3 are what block the lane
      now.
    * RISING vs FALLING IS `[OPEN]`. It is Y_VELOCITY and the sign was
      deliberately not established. Do not infer it.

  DO NOT BUILD IT FROM `LANDED_STATE`. That is the specific wrong answer:
  Q-Bee's Float arm (0x022DDA) never writes +0x038, so AIR_STATE stays correct
  through Float exactly where `LANDED_STATE == 2` reports FALSE while she is in
  the air. Nothing in this module or its feed reads LANDED_STATE for height.

  `guard air` IS NOT AN AIRBORNE PREDICATE and must never be read as one. It
  says the frame currently displayed is an air-GUARD frame -- a fact about the
  animation, from guard.lua's table -- which implies airborne but is false on
  every airborne tick that is not guarding. It is a guard fact wearing a height
  word, and it is not a substitute for the byte above.

  ----------------------------------------------------------------------------

  PURE, by injection, like both modules it sits on. Nothing here reads memory:
  callers pass the bytes in, so every rule is testable offline against literals
  -- including combinations the game is not supposed to produce.
  Specced in scripts/tests/body_lane_spec.lua.
]]

local Stance   = require 'scripts.state.stance'
local Guard    = require 'scripts.state.guard'
local Airborne = require 'scripts.state.airborne'

local BodyLane = {}

-- A byte, and nothing that merely resembles one -- the same private guard
-- stance.lua and guard.lua each keep. Used only by `readable()`; see the note
-- there for why this one cannot be delegated.
local function is_byte(v)
  return type(v) == "number" and v == v
     and v >= 0 and v <= 0xFF and v % 1 == 0
end

-- The vocabulary. FOUR states plus the absence of one, and the absence is NOT a
-- fifth state -- see `of()` on why nil is returned rather than a "neutral".
--
-- `jumped` and `launched` are ONE BYTE read at two thresholds, not two fields.
-- They are separate words here because the difference is the only thing about
-- being airborne that a reader cannot get from the picture: you can SEE that a
-- player is off the ground, and you cannot see whether they chose it.
BodyLane.STATE = {
  guard    = "guard",
  crouch   = "crouch",
  jumped   = "jumped",    -- AIR_STATE == 1: you put yourself there
  launched = "launched",  -- AIR_STATE >= 0x80: you were put there
}

-- THE WIRE. Mirrors Margin.SCRUB_CODE's discipline: 0 is the value an unset
-- byte already has, and 0 means "nothing to say" rather than a claim.
-- APPEND ONLY -- 1 and 2 keep their meanings, because a code is a contract with
-- whatever is already reading the far side of the wire.
BodyLane.CODE = { none = 0, crouch = 1, guard = 2, jumped = 3, launched = 4 }
BodyLane.NAME = { [0] = "none", [1] = "crouch", [2] = "guard",
                  [3] = "jumped", [4] = "launched" }

-- The reserved slot, named so it is visible in a dump and in a grep rather than
-- being an absence a reader has to notice. Same shape as
-- Guard.AIR_GUARD_CAVEAT: a string that says what is missing and why.
BodyLane.AIRBORNE_OPEN =
  "airborne is DECODED (scripts/state/airborne.lua, AIR_STATE +0x038 ~= 0) but " ..
  "deliberately not on this ribbon: no third legend chip fits at the rig's " ..
  "band width, and -- MEASURED 2026-08-08, 731 ticks on all 15 characters -- " ..
  "it is NOT mutually exclusive with crouch, so it cannot share crouch's row " ..
  "as a three-valued posture property. A crouching player who is SWEPT keeps " ..
  "IS_CROUCHING set while AIR_STATE is 0xFF, because a launch is not a " ..
  "takeoff (0x0239A8 does not clear it; 0x028F1C is gated out while " ..
  "airborne). Adding it needs a DECIDED precedence rule, like guard's. " ..
  "Never rebuild it from LANDED_STATE -- Q-Bee's Float " ..
  "leaves that 0x10 while AIR_STATE stays correct."

--[[ The state, or nil.

  `o` is a table of bytes, both optional:
      crouch_byte        Player.IS_CROUCHING (+0x121)
      frame_guard_byte   frame+0x0B of the entry ANIM_FRAME_PTR (+0x01C) points
                         at -- animation data in ROM, NOT a player offset

  Returns BodyLane.STATE.guard, BodyLane.STATE.crouch, or nil.

  nil COVERS TWO DIFFERENT FACTS and that is deliberate, but it has to be said
  out loud because elsewhere in this repo collapsing those is the bug:

      * standing and not guarding -- the ordinary case, most ticks of a match
      * a byte that could not be read

  On a ribbon both draw NOTHING, and they are genuinely indistinguishable in
  ink. That identity is honest here for the reason it is honest on the scrub
  ribbon -- blank is the absence of a claim, not the claim "you were standing"
  -- but a caller that needs to tell them apart must ask `readable()`, and
  every live probe over this MUST, because "no ink" is also exactly what a
  probe reading the wrong address produces.

  ----------------------------------------------------------------------------
  THE PRECEDENCE, ALL OF IT, AND WHY EACH STEP BEATS THE NEXT
  ----------------------------------------------------------------------------

      guard  >  launched  >  jumped  >  crouch

  GUARD IS TESTED FIRST. See the header: it wins, and it wins for a reason.
  It also uses Guard.is_guard_frame, NOT Guard.kind_of -- the ROM's own gate is
  the wider one (`0 < v < 0x80`), so a positive value this decode cannot name
  still reports `guard`, because the ROM would still block. Narrowing to the
  three named kinds here would silently report "not guarding" for a frame the
  game blocks with.

  GUARD ALSO BEATS AIRBORNE, which is the same argument as guard beating crouch
  rather than a new one: guard kind 3 IS the air guard, so while you are
  guarding, "airborne" is already encoded in the kind and drawing it instead
  would replace the fact you acted on with a fact you can see. `guard` and
  `launched` cannot co-occur anyway -- a launch is hitstun -- so the ordering
  only ever decides the air-BLOCK case, which is exactly the case guard should
  win.

  LAUNCHED IS TESTED BEFORE JUMPED because `is_launched` is a SUBSET of
  `is_airborne` (>= 0x80 implies ~= 0). Testing `is_airborne` first would report
  every launch as a jump and the distinction would silently never appear -- a
  bug that draws a perfectly plausible ribbon.

  AND CROUCH IS TESTED LAST, WHICH IS HOW AIRBORNE IGNORES IT. This is the one
  step that is a FINDING rather than a preference, so it is written down here
  and not only in the header:

    `[MEASURED 2026-08-08]` a crouching player who is SWEPT stays IS_CROUCHING
    != 0 for the whole airborne reaction -- 731 ticks, all 15 characters, every
    one AIR_STATE=0xFF / IS_CROUCHING=1 / MOVE_SUBSTATE=4, against 0 ticks for
    the same sweep taken STANDING. That control is what makes the crouch byte
    RESIDUE rather than state: the launch path never cleared it.
    `[ROM]` SetSubstate_04_1 (0x0239A8) writes AIR_STATE = 0xFF at 0x0239BA and
    clears +0x190/+0x173/+0x146/+0x11B -- not +0x121 -- and
    Neutral_RederiveCrouchFromInput (0x028F1C), the only routine that rebuilds
    the byte from the stick, is gated out while airborne by
    `0x028F0E tst.b $38(a6)` / `0x028F12 bne` -> rts.

  DO NOT "FIX" THIS BACK by drawing crouch on an airborne tick. The byte is not
  wrong -- the player really was crouching when they were hit -- but on an
  airborne tick it carries NO INFORMATION, because it says only what they were
  doing before the hit, and it is set or clear purely according to that.
  Reporting it would put a crouch mark under a player who is in the air, which
  is the single most confusing thing this ribbon could draw.

  WHAT IS NOT DISTINGUISHED, deliberately: rising vs falling. That is
  Y_VELOCITY's sign and it is `[OPEN]` -- see the header. Do not infer it.
]]
function BodyLane.of(o)
  if type(o) ~= "table" then return nil end
  if Guard.is_guard_frame(o.frame_guard_byte) then return BodyLane.STATE.guard end
  -- Launched BEFORE jumped: >= 0x80 is a subset of ~= 0.
  if Airborne.is_launched(o.air_state) then return BodyLane.STATE.launched end
  if Airborne.is_airborne(o.air_state) then return BodyLane.STATE.jumped end
  -- Reached only when NOT airborne, which is what makes the crouch byte
  -- meaningful here. See the note above.
  if Stance.is_crouching(o.crouch_byte) then return BodyLane.STATE.crouch end
  return nil
end

-- Is this state one of the airborne pair? Exported so a caller does not
-- re-derive `s == "jumped" or s == "launched"` -- the set is this module's to
-- own, and a caller's copy is what goes stale when a state is added.
function BodyLane.is_air(state)
  return state == BodyLane.STATE.jumped or state == BodyLane.STATE.launched
end

--[[ Could either byte be read at all?

  True when at least one of the two arrived as a byte. This is the
  NON-VACUITY HOOK: a run in which `of()` never returned a state is a pass by
  every downstream check, and it is also exactly what a probe pointed at the
  wrong address looks like. A probe asserts `readable` on the ticks it sampled
  and `of()` on the ticks it set up.
]]
function BodyLane.readable(o)
  if type(o) ~= "table" then return false end
  -- The crouch side is DELEGATED, because a delegate exists and is exact:
  -- `Stance.of(air, crouch)` returns nil when EITHER byte is unreadable, so
  -- pinning air_state to a literal 0 (which is a byte) makes the crouch byte
  -- the only way out. If stance.lua tightens what a byte is, this follows.
  --
  -- The guard side is NOT delegated, and the reason is worth recording so the
  -- next reader does not "fix" it back: every exported guard predicate answers
  -- the same thing for `0x00`, `0x80` and `nil` -- `is_guard_frame` is false
  -- for all three and `kind_of` is nil for all three, correctly, because the
  -- ROM does not distinguish them EITHER. `would_block` looks like a byte test
  -- and is not: it returns nil for a perfectly readable guard frame when no
  -- hit_type accompanies it. So there is no delegate for "was this byte read",
  -- and `is_byte` below is a local TYPE GUARD -- the same three lines
  -- stance.lua and guard.lua each keep privately. It is not restated
  -- authority: no address, no game value, nothing that can go out of date.
  -- AIR_STATE joins the disjunction rather than replacing anything: a tick on
  -- which only the air byte read is still a tick this module can speak about,
  -- and the whole point of `readable` is to tell "nothing to say" apart from
  -- "nothing could be read". A probe pointed at the wrong player struct gets
  -- three unreadable bytes and false, which is what it must get.
  return is_byte(o.crouch_byte) or is_byte(o.frame_guard_byte)
      or is_byte(o.air_state)
end

--[[ Everything the row carries plus everything it does not draw.

  Returns a table, always -- never nil, so a caller cannot forget to check:

      state        BodyLane.STATE.* or nil, exactly `of()`
      guard_kind   Guard.KIND.* or nil -- the hi/lo/air the row cannot show
      unexpected   true for a positive guard byte this decode cannot name
                   (Guard.unexpected_kind) -- the ROM blocks, we have no word
      split        true when the guard kind and IS_CROUCHING disagree; see the
                   header. Only ever true while guarding with a NAMED kind:
                   an unnamed kind has no expectation to disagree with.

  `guard_kind` IS ON THE WIRE AND OFF THE RIBBON. That is the whole point of
  returning it separately -- the distinction exists, it is measured, and it is
  not drawn, so it must be somewhere a probe can reach or the claim "we kept
  it" is empty.
]]
function BodyLane.detail(o)
  local out = { state = BodyLane.of(o), guard_kind = nil,
                unexpected = false, split = false }
  if type(o) ~= "table" then return out end

  out.unexpected = Guard.unexpected_kind(o.frame_guard_byte)
  local kind = Guard.kind_of(o.frame_guard_byte)
  if out.state ~= BodyLane.STATE.guard or kind == nil then return out end
  out.guard_kind = kind

  -- The two reads, compared. `expects_crouch` is what the guard kind claims
  -- about the stance; `Stance.is_crouching` is what the stance byte says.
  local expects_crouch = (kind == Guard.KIND.crouching)
  out.split = (Stance.is_crouching(o.crouch_byte) ~= expects_crouch)
  return out
end

--[[ A recorded history into the sparse offset -> state map the tape wants.

  `cells` is scripts/state/phase-feed.lua's `PhaseFeed.recent(player)`: an
  array of ring entries, OLDEST FIRST, each carrying the `body` word `record()`
  resolved for that tick. `limit` bounds the walk.

  Returns { [0] = <newest tick's state>, [-1] = ..., ... } -- the SAME offset
  convention Scrub.classify_all uses, deliberately, because both rows are drawn
  against one time axis and two conventions would put them a tick apart on
  screen with nothing to show for it.

  TICKS WITH NO STATE ARE OMITTED, not written as a word for "none". The map is
  sparse and the packer fills the holes; a hole and a `none` mean the same thing
  and only one of them costs a table entry per neutral tick, which is most
  ticks of most matches.

  PURE -- it reads a table of tables, touches no memory and no globals, so the
  offset arithmetic is checkable offline against literals. That matters more
  than it looks: an off-by-one here slides the whole ribbon one tick against
  the cells above it, which is exactly the class of error a photograph cannot
  settle.
]]
function BodyLane.row_from(cells, limit)
  if type(cells) ~= "table" then return nil end
  local n = #cells
  if n == 0 then return nil end
  limit = limit or n
  local out, any = {}, false
  for off = 0, -(limit - 1), -1 do
    local i = n + off
    if i < 1 then break end
    local e = cells[i]
    local s = type(e) == "table" and e.body or nil
    -- Membership is tested against NAME rather than against a list of the
    -- states spelled out again. A hand-written `s == guard or s == crouch or
    -- ...` here is a fifth place the vocabulary lives, and it is the place that
    -- silently drops a newly added state on the floor -- which is precisely
    -- what happened to this line when `jumped` and `launched` were added.
    if s ~= nil and BodyLane.CODE[s] ~= nil and s ~= "none" then
      out[off] = s
      any = true
    end
  end
  -- nil, NOT an empty table, when nothing was recorded. An empty map packs to
  -- no row at all, and "no row" is what the renderer must draw as no ribbon --
  -- so returning {} here would be publishing a measurement we did not make.
  if not any then return nil end
  return out
end

-- Name -> wire code, with anything unrecognised becoming `none`. The inverse of
-- BodyLane.NAME, and the same rule the scrub row uses: an unknown name must
-- become "nothing to say", never a state the far side would paint.
function BodyLane.code_of(name)
  return BodyLane.CODE[name] or BodyLane.CODE.none
end

return BodyLane
