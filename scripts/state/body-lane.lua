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

  WHEN THE BAND'S HEIGHT PROBLEM IS SOLVED it is the first thing to add, and the
  work is one arm in `of()` plus one code on the wire. Three things to carry
  over rather than rediscover:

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

local Stance = require 'scripts.state.stance'
local Guard  = require 'scripts.state.guard'

local BodyLane = {}

-- A byte, and nothing that merely resembles one -- the same private guard
-- stance.lua and guard.lua each keep. Used only by `readable()`; see the note
-- there for why this one cannot be delegated.
local function is_byte(v)
  return type(v) == "number" and v == v
     and v >= 0 and v <= 0xFF and v % 1 == 0
end

-- The vocabulary. Two states plus the absence of one, and the absence is NOT a
-- third state -- see `of()` on why nil is returned rather than a "neutral".
BodyLane.STATE = {
  guard  = "guard",
  crouch = "crouch",
}

-- THE WIRE. Mirrors Margin.SCRUB_CODE's discipline: 0 is the value an unset
-- byte already has, and 0 means "nothing to say" rather than a claim.
BodyLane.CODE = { none = 0, crouch = 1, guard = 2 }
BodyLane.NAME = { [0] = "none", [1] = "crouch", [2] = "guard" }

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

  GUARD IS TESTED FIRST. See the header: it wins, and it wins for a reason.
  It also uses Guard.is_guard_frame, NOT Guard.kind_of -- the ROM's own gate is
  the wider one (`0 < v < 0x80`), so a positive value this decode cannot name
  still reports `guard`, because the ROM would still block. Narrowing to the
  three named kinds here would silently report "not guarding" for a frame the
  game blocks with.
]]
function BodyLane.of(o)
  if type(o) ~= "table" then return nil end
  if Guard.is_guard_frame(o.frame_guard_byte) then return BodyLane.STATE.guard end
  if Stance.is_crouching(o.crouch_byte) then return BodyLane.STATE.crouch end
  return nil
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
  return is_byte(o.crouch_byte) or is_byte(o.frame_guard_byte)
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
    if s == BodyLane.STATE.guard or s == BodyLane.STATE.crouch then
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
