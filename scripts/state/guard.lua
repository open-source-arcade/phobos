--[[
  GUARDABILITY -- when a connecting attack becomes a block instead of a hit.

  WHAT THE GAME ACTUALLY ASKS AT CONTACT, AND WHY IT IS NOT WHAT YOU EXPECT

  The two block sub-states (MOVE_SUBSTATE 2 ground / 18 air, see
  scripts/state/memory-map.lua) are the RESULT -- by the time either is written
  the block has already happened. The DECISION is made a level up, on the
  ATTACKER's side of the exchange, in `?_Get-Hit` (0x018230). A1 is the
  defender there and A6 the attacker, which three independent annotations
  agree on (+0x39 chain permission and +0x169 CHAIN_TIMER on A6; +0x5A
  KNOCKDOWN_TYPE, +0x161 RENDA_COUNTER and +0x54 GET_HIT_TYPE on A1).

  Two exits, and everything below is about which one you reach:

      0x0183FC  move.b #$FF,$54(a1)   -- BLOCKED  (the GET_HIT_TYPE sentinel)
      0x01840C  bsr    $01841C        -- HIT      (combo counter, +0x18E)

  And the FIRST thing it asks is not about state bytes at all:

      0x0182F2  movea.l $1C(a1),a0    ; the DEFENDER's ANIM_FRAME_PTR
      0x0182F6  move.b  $0B(a0),d0    ; frame+0x0B  -- THE GUARD KIND
      0x0182FA  ble.w   $01840C       ; <= 0 (SIGNED) -> HIT

  So: *** YOU BLOCK IF AND ONLY IF THE ANIMATION FRAME YOU ARE CURRENTLY
  DISPLAYING IS A GUARD FRAME. *** Not because of a state byte, not because of
  what you are holding at that instant -- because of which frame of which
  animation is on screen. [ROM 2026-08-07]

  THIS IS THE FINDING THAT MATTERS, SO IT IS STATED PLAINLY

  Guardability is therefore NOT a free-standing per-tick predicate over the
  defender's state, and a lane that tried to draw one from state bytes alone
  would be inventing it. The question "could this player block right now?"
  decomposes into two different questions answered by two different routines
  on two different ticks:

    1. WOULD THEY BE IN A GUARD FRAME? -- decided the tick BEFORE contact, by
       the proximity-guard machinery (`Proximity_Block_Inactive` 0x027694, and
       the state entry at 0x02777C which writes ACTION_SUB_STATE 0x0C). That
       is the WINDOW, and it is where holding back is consumed
       (0x02769C `btst #0,$12B(a6)`, Ghidra: "Direction input is not neutral").
    2. GIVEN A GUARD FRAME, DOES THIS PARTICULAR ATTACK GET THROUGH? -- decided
       at contact by the rules below: high/low, air-guard, and per-move
       overrides.

  This module owns (2) and only (2), because (2) is what the ROM was read end
  to end for. (1) is partly [OPEN] -- see the bottom of this comment. Do not
  paper over the seam by having one function pretend to answer both; the whole
  reason the two block sub-states misled is that a RESULT was read as a CAUSE.

  THE GUARD KIND BYTE -- frame+0x0B, and the sign is load-bearing

  Values, confirmed from the animation tables themselves rather than from any
  label. Every character's table holds one contiguous nine-entry run:

      1  STANDING guard   4 frames
      2  CROUCHING guard  4 frames
      3  AIR guard        1 frame
      0  not a guard frame -- everything else

  The four-frame runs are sprite-pointer PALINDROMES (A B B A), which is what
  a guard flinch looks like and is why the run is recognisable without a
  label. Verified on three characters, chosen because two of them are the
  cast's known outliers:

      Demitri   0x12CC5A   dur 3,3,3,3 / 3,3,3,3 / 3
      Anakaris  0x18C054   dur 4,3,4,4 / 4,3,4,4 / 1
      Q-Bee     0x204066   dur 3,3,3,3 / 2,2,2,2 / 2

  All nine entries in each run carry +0x0A == 0 (no attack box) and +0x17 ==
  0xFF (not an attacking frame), which is the corroboration that they are
  guard poses and not something that merely happens to hold 1/2/3.

  `ble` IS A SIGNED TEST. A byte of 0xFE reads as -2 and is NOT a guard frame
  -- Demitri's `Knocked_Down?` entry (0x130D1C) holds exactly that. So the
  predicate is `0 < v < 0x80`, and `v ~= 0` would wrongly report a knocked-down
  player as guarding. This is the same shape of trap as IS_CROUCHING's `== 1`
  (scripts/state/stance.lua) pointed the other way: there the narrow test was
  wrong, here the wide one is. [ROM 2026-08-07]

  WHICH CHARACTERS -- GLOBAL BY CONSTRUCTION, NOT BY SAMPLING

  `?_Get-Hit` (0x018230, ~300 instructions covering the whole gate), its renda
  twin at 0x0187BC, and `Proximity_Block_Inactive` (0x027694) contain NO
  reference to CHAR_ID (+0x382) anywhere. The rule cannot vary per character
  because there is no site at which it could. That is the argument
  scripts/state/stance.lua used for the crouch gate and it is stronger than a
  cast sweep, which is why it is made here too.

  What IS per-character is the DATA: each character's animation table must
  contain the nine guard frames. Three of fifteen are confirmed above.
  [OPEN] the other twelve -- and Oboro (slot 24) and Shadow go last. The scan
  that closes it is mechanical, needs no live run, and is recorded in
  docs/guardability-decoded.md so it can be re-run rather than trusted.

  GUARDABLE IS NOT ACTIONABLE -- and they disagree in both directions

  scripts/state/phase-model.lua's `actionable` is a COUNTDOWN (frames until
  this player can act, from the pushback curve), not a set membership, so the
  two are not even the same kind of object. The interesting part is that the
  underlying notions genuinely come apart:

    * BLOCKSTUN: not actionable, but guarding. The guard animation is still
      on screen, so frame+0x0B is still non-zero and the next attack of a
      blockstring is blocked too. `Anim_ProcessFrameEntry` (0x027688) is the
      ROM saying so directly -- it tests this same byte and, when it is set,
      branches to keep proximity block engaged. That is what "jailing" is.
    * PREJUMP: committed, and NOT guarding. Prejump frames are ordinary
      animation frames with frame+0x0B == 0, and the proximity-guard entry is
      reached from the neutral ground routine (0x02766A) and the airborne one
      (`AirState_ProxyBlock` 0x0277BE), not from the prejump machine. So the
      user's "you cannot guard once you have committed" is real, and prejump
      is the cleanest case of it. Anakaris does not run the shared prejump
      machine at all (0x022A0E) -- but he does not need to run it for this,
      because the rule is a property of his animation data, and his guard run
      above is the ordinary 4/4/1. [ROM]

  So: guardable and actionable are DIFFERENT SETS, blockstun is in one and not
  the other, and prejump is in neither. Never derive one from the other.

  PURE. Nothing here reads memory: callers pass the bytes in, so every rule is
  testable offline against literals -- including combinations the game is not
  supposed to produce. Same contract as scripts/state/stance.lua and
  scripts/state/qbee-float.lua.
  Specced in scripts/tests/guard_spec.lua; confirmed live by
  scripts/probes/blockstun/verify_guard_state.lua.
  Addresses live in scripts/state/memory-map.lua and are named, never
  restated, below.
]]

local Guard = {}

Guard.KIND = {
  standing  = "standing",
  crouching = "crouching",
  air       = "air",
}

-- The three values frame+0x0B takes on a guard frame. Named so a reader of a
-- dump can tell them apart. Callers should prefer Guard.kind_of().
Guard.STANDING = 1
Guard.CROUCHING = 2
Guard.AIR = 3

-- The one attack hit type that is never blocked, whatever the defender does:
-- 0x0182E8 `cmpi.b #$2D,$17(a3) / beq $01840C` is tested BEFORE the guard
-- frame is even read. [ROM]
Guard.UNBLOCKABLE_HIT_TYPE = 0x2D

-- Attack hit types that DEFEAT a standing guard -- the lows.
--   0x018358..0x01837C, four `cmpi.b #n,$17(a3) / beq $01840C` on the arm
--   reached when the defender's IS_CROUCHING is zero. [ROM]
Guard.BEATS_STANDING = { [0x02] = true, [0x03] = true, [0x38] = true, [0x39] = true }

-- Attack hit types that DEFEAT a crouching guard -- the overheads.
--   0x018384..0x0183BC, six of the same form on the IS_CROUCHING ~= 0 arm.
Guard.BEATS_CROUCHING = {
  [0x4D] = true, [0x4A] = true, [0x2C] = true,
  [0x37] = true, [0x42] = true, [0x48] = true,
}

-- A byte, and nothing that merely resembles one. Same guard as stance.lua's:
-- a fractional value reaching here means the caller did arithmetic on a read
-- rather than passing the read.
local function is_byte(v)
  return type(v) == "number" and v == v
     and v >= 0 and v <= 0xFF and v % 1 == 0
end

--[[ Which guard the current animation frame permits, or nil for none.

  `frame_guard_byte` is the byte at frame+0x0B of the entry ANIM_FRAME_PTR
  (+0x01C) currently points at -- NOT a player-struct offset. It is animation
  data in ROM, so it never changes for a given frame; what changes is which
  frame you are on.

  Returns one of Guard.KIND, or nil when this frame cannot guard.

  THE SIGNED TEST. The ROM branches on `ble`, so 0x80..0xFF are negative and
  are NOT guard frames. Returning nil for them is the ROM's own answer, not a
  defensive choice.

  A value in 4..0x7F is positive, so the ROM would let it past the first gate,
  but no such value was found in any animation table read. It returns nil --
  and Guard.unexpected_kind() reports it separately, so a probe can FAIL on it
  instead of it being silently folded into "not guarding".
]]
function Guard.kind_of(frame_guard_byte)
  if not is_byte(frame_guard_byte) then return nil end
  if frame_guard_byte == Guard.STANDING then return Guard.KIND.standing end
  if frame_guard_byte == Guard.CROUCHING then return Guard.KIND.crouching end
  if frame_guard_byte == Guard.AIR then return Guard.KIND.air end
  return nil
end

--[[ Is this animation frame a guard frame at all?

  This is the ROM's own first gate, sign and all: `0 < v < 0x80`. It is
  deliberately WIDER than kind_of() -- it is true for a positive value this
  decode has no name for, because the ROM would also let that value through.
  The difference between the two is exactly Guard.unexpected_kind().
]]
function Guard.is_guard_frame(frame_guard_byte)
  if not is_byte(frame_guard_byte) then return false end
  return frame_guard_byte > 0 and frame_guard_byte < 0x80
end

--[[ True for a byte the ROM accepts as a guard frame but this decode cannot name.

  Exposed so a live probe can fail on it rather than kind_of() hiding it. If
  it ever fires, an animation table holds a fourth guard kind and the finding
  is that table.
]]
function Guard.unexpected_kind(frame_guard_byte)
  return Guard.is_guard_frame(frame_guard_byte)
     and Guard.kind_of(frame_guard_byte) == nil
end

--[[ Does this attack's hit type get through a guard of this kind?

  `kind` is a Guard.KIND (what the defender's frame permits); `hit_type` is
  the attack's type byte, the one the resolver reads from 0xFF8017 and that
  ends up in GET_HIT_TYPE (+0x054) on a hit.

  Returns true when the attack BEATS the guard (it hits anyway).

  The high/low arms are selected in the ROM by the defender's IS_CROUCHING
  (+0x121) at 0x018352, not by the guard-kind byte -- the two agree in
  practice (you are crouch-guarding because you are crouching) but they are
  separate reads. Pass the kind you got from kind_of() and keep them
  consistent; scripts/state/stance.lua owns the stance byte itself.

  AIR guard is NOT in this table. The ROM never reaches the high/low
  comparisons for it -- air guard is resolved earlier, by
  Guard.air_guard_beaten(). Passing the air kind here returns false and you
  must ask that function instead.
]]
function Guard.beats_guard(kind, hit_type)
  if not is_byte(hit_type) then return false end
  if hit_type == Guard.UNBLOCKABLE_HIT_TYPE then return true end
  if kind == Guard.KIND.standing then return Guard.BEATS_STANDING[hit_type] == true end
  if kind == Guard.KIND.crouching then return Guard.BEATS_CROUCHING[hit_type] == true end
  return false
end

--[[ Is an AIR guard beaten by this attack?

  `attacker_air_state` is the ATTACKER's AIR_STATE (+0x038).
  `move_air_unblockable` is the attack-property byte the resolver reads at
  0x018314 alongside the hit type.

  0x01830E..0x018326, reached only when the guard kind is 3:

      cmpi.b #3,d0            ; AIR guard?
      tst.b  $1D(a3)          ; this move refuses air guard  -> HIT
      tst.b  $38(a6)          ; ATTACKER airborne?
      beq    $01840C          ; attacker on the GROUND        -> HIT

  So an air guard stops an airborne attacker and NOTHING ELSE. That is the
  ROM behind the community line that you cannot air-block ground normals, and
  it is why "you can guard in the air" is true but much narrower than it
  sounds. [ROM]

  A caveat kept rather than smoothed over: 0x01831C tests the attacker's
  +0x008 and skips the airborne requirement when it is non-zero. That byte is
  unnamed in the annotations and this decode did not establish it, so this
  function does not model it -- see Guard.AIR_GUARD_CAVEAT. A caller that
  sees an air guard hold against a grounded attacker has found that byte, not
  a bug here. [OPEN]
]]
Guard.AIR_GUARD_CAVEAT =
  "attacker +0x008 (0x01831C) bypasses the airborne requirement; byte unnamed, not modelled"

function Guard.air_guard_beaten(attacker_air_state, move_air_unblockable)
  if not is_byte(attacker_air_state) then return false end
  if is_byte(move_air_unblockable) and move_air_unblockable ~= 0 then return true end
  return attacker_air_state == 0
end

--[[ The whole contact question, for the conditions this decode established.

  Returns `true` (blocked), `false` (hit), or nil when a byte is unreadable --
  never a guessed outcome.

  `o` is a table of the bytes, all optional except the first:
      frame_guard_byte      defender's anim frame +0x0B      (required)
      hit_type              the attack's type byte (0xFF8017)
      attacker_air_state    attacker AIR_STATE (+0x038)
      move_air_unblockable  the attack property at 0xFF801D

  WHAT THIS DELIBERATELY DOES NOT MODEL, so that a caller cannot mistake it
  for a complete simulation of 0x018230:
    * the defender's +0x11F override at 0x0183F2, which forces a hit. That
      byte is unnamed on the player struct -- memory-map's +0x11F entry is a
      TestMenuDerived/system offset and is a DIFFERENT field. [OPEN]
    * the autoguard toggle (+0x3B2), the Dark Force arm (+0x190), the debug
      flag and the no-mix-up DIP, all of which force a block. They are
      training/dev switches, not match rules.
    * the projectile arm at 0x0182FE.
  Each is a real branch in the ROM. They are listed rather than silently
  omitted, because an omission a reader cannot see is how a partial model gets
  cited as a full one.
]]
function Guard.would_block(o)
  if type(o) ~= "table" then return nil end
  if not is_byte(o.frame_guard_byte) then return nil end
  if not Guard.is_guard_frame(o.frame_guard_byte) then return false end

  local kind = Guard.kind_of(o.frame_guard_byte)
  if kind == nil then return nil end            -- a guard kind we cannot name

  if is_byte(o.hit_type) and o.hit_type == Guard.UNBLOCKABLE_HIT_TYPE then
    return false
  end

  if kind == Guard.KIND.air then
    if not is_byte(o.attacker_air_state) then return nil end
    return not Guard.air_guard_beaten(o.attacker_air_state, o.move_air_unblockable)
  end

  if not is_byte(o.hit_type) then return nil end
  return not Guard.beats_guard(kind, o.hit_type)
end

return Guard
