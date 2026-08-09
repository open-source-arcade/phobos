--[[
  Standing / crouching / airborne -- the stance predicate.

  WHY THIS EXISTS, AND WHY IT IS NOT `LANDED_STATE`

  Crouching had no predicate anywhere in this repo. The one consumer that
  needed it, scripts/state/move-conditions.lua, read
  `IS_CROUCHING ~= 0` inline against a memory-map entry whose entire
  justification was the comment `-- byte ~= 0`. That turned out to be RIGHT,
  but it was not established -- and the obvious alternative, reading
  LANDED_STATE (+0x007), is WRONG in a way that looks correct:

      LANDED_STATE is the phase index of WHICHEVER sub-state machine is
      running, and 2 means "standing" in the neutral ground machine and
      "airborne" in the airborne one.

  In the neutral ground machine (`Status2_0`, 0x02260C, dispatching on
  LANDED_STATE through the table at 0x022618) the arms are:

      LANDED_STATE 0  -> 0x02261E  entry: decide standing vs crouching
      LANDED_STATE 2  -> 0x022642  STANDING idle
      LANDED_STATE 4  -> 0x0226F0  CROUCHING idle

  while docs/qbee-float-decoded.md records that in the AIRBORNE machine
  (0x022A0E, table 0x022A24) LANDED_STATE 2 is an ordinary jump and 0x10 is
  Q-Bee's Float. Same byte, three meanings. So a stance predicate must not be
  built from it. `+0x121` is the byte that survives the machine change,
  because it is what the entry arm CONSULTS to pick which idle arm to run:

      0x02261E  move.b #2,$07(A6)    ; LANDED_STATE := 2  (standing)
      0x022624  moveq  #0,D0         ; anim 0             (stand)
      0x022626  tst.b  $121(A6)      ; IS_CROUCHING
      0x02262A  beq.b  0x022634
      0x02262C  move.b #4,$07(A6)    ; LANDED_STATE := 4  (crouching)
      0x022632  moveq  #1,D0         ; anim 1             (crouch)
      0x022634  bsr.w  LoadNonAttackAnimation

  `+0x121` is therefore CAUSE and LANDED_STATE is EFFECT. [ROM 2026-08-07]

  THE VALUE IS 0, 1 OR 2 -- NEVER TEST `== 1`

  141 instructions in the program image touch `$121(A6)`. Every one of the 15
  readers is a bare `tst.b` -- a separate sweep for the immediate forms that
  WOULD distinguish values (`cmpi.b #n,$121(A6)`, `btst #n,$121(A6)`, and the
  dynamic `btst Dn,$121(A6)`) returns ZERO sites in the whole image, so
  nothing in the game distinguishes 1 from 2. The writers write 0, 1 and 2:

      1  the crouch STANCE          0x027104  move.b #1,$121(A6)
                                    0x02778C  moveq  #1,D2 -> 0x027796 (proximity block)
      2  a crouch ATTACK            0x027500  moveq  #2,D0 -> 0x027502
                                    0x02754A  moveq  #2,D0 -> 0x02754C (alpha counter)
      0  standing, or airborne      0x027118, 0x022642, 0x022A44, ... (66 sites)

  The value-2 sites write the SAME register to CROUCH_ATTACK_INDICATOR
  (+0x100) in the very next instruction, which is where that field's
  documented "== 2 means a crouching normal attack" comes from -- the two
  bytes are two copies of one decision:

      0x0274F8  moveq  #0,D0
      0x0274FA  bsr.w  Crouching          ; 0x0270DC, Z clear == crouch held
      0x0274FE  beq.b  0x027502
      0x027500  moveq  #2,D0
      0x027502  move.b D0,$121(A6)        ; IS_CROUCHING       := 0 or 2
      0x027506  move.b D0,$100(A6)        ; CROUCH_ATTACK_IND. := 0 or 2

  So `~= 0` is the predicate and `== 1` would silently drop every crouching
  normal. [ROM 2026-08-07]

  The four `addq.b #1,$121(A6)` sites (0x02399E, 0x024AA2, 0x024ACE, 0x028F30)
  do NOT make it a counter: each is preceded by a `clr.b $121(A6)` in the same
  straight line, so they increment a known zero. 0x028F1C is the clearest:

      0x028F1C  clr.b  $100(A6)
      0x028F20  clr.b  $121(A6)
      0x028F24  btst   #2,$123(A6)        ; DOWN held?
      0x028F2A  beq.b  0x028F34
      0x028F2C  addq.b #2,$100(A6)
      0x028F30  addq.b #1,$121(A6)

  WHICH CHARACTERS

  The gate that decides it, `Crouching` (0x0270DC..0x0270FA), is 32 bytes long
  and contains no reference to CHAR_ID (+0x382) at all -- it ORs four GLOBAL
  disarm flags and then tests one input bit:

      102d010e 802d010d 802d008a 802d0107 6600000a 082e0002 0123 4e75 7000 4e75

  and the two state transitions it gates, Enter_Crouch (0x0270FC) and
  Return_To_Standing (0x027110), are single shared routines. Anakaris -- who
  per docs/qbee-float-decoded.md is vectored out of the shared airborne
  machine entirely at 0x022A0E -- still reaches those same two routines from
  his own machine (0x026A28, 0x026BE4, 0x026BFC, 0x026C46 all branch to
  0x0270FC). So this is a GLOBAL rule by construction rather than by sampling,
  which is a stronger claim than a per-character sweep could make and is why
  this module takes no char_id. [ROM 2026-08-07]

  IN BLOCKSTUN IT IS ASSIGNED, NOT INPUT-DERIVED

  The block-reaction assigner writes +0x121 from the OPPONENT rather than from
  this player's stick. `movea.w $32(A6),A4` loads the other player's struct
  (a word that sign-extends to 0xFF8400 / 0xFF8800), which Ghidra's own
  comment at 0x024ABC confirms by calling `$38(A4)` "check if opponent is in
  mid-air state":

      0x024AB2  clr.b  $121(A6)          ; default: standing block, anim 0x0C
      0x024AB8  movea.w $32(A6),A4       ; A4 := the OPPONENT
      0x024ABC  tst.b  $38(A4)           ; opponent airborne? -> stay standing
      0x024AC2  tst.b  $1BA(A4)
      0x024AC8  tst.b  $121(A4)          ; opponent crouching?
      0x024ACE  addq.b #1,$121(A6)       ; -> crouch block, anim 0x0D

  The byte still describes THIS player's stance -- they really are crouch
  blocking -- so the predicate stays correct. What changes is provenance: a
  read taken during blockstun reflects the guard the game assigned, not the
  direction the player is holding. Do not use it to infer input. The same
  shape appears at 0x023988..0x02399E. [ROM 2026-08-07]

  Not established, and deliberately not guessed here:
    * [OPEN] whether every character's special-move and Dark Force handlers
      leave +0x121 correct. 29 `move.b Dn,$121(A6)` sites sit in per-character
      `case_N` handlers this decode did not read.
    * [OPEN] what `$1BA` on the opponent means -- the other half of the
      crouch-block condition above, and unnamed in the annotations.

  PURE, like scripts/state/qbee-float.lua. Nothing here reads memory: callers
  pass the bytes in, so every rule is testable offline against literals --
  including combinations the game is not supposed to produce.
  Specced in scripts/tests/stance_spec.lua; confirmed live by
  scripts/probes/physics/verify_crouch_state.lua.
  Addresses live in scripts/state/memory-map.lua and are named, never
  restated, below.
]]

local Stance = {}

-- The two non-zero values IS_CROUCHING (+0x121) is written with. Both mean
-- crouching; they differ in WHY, not in stance. Named so a reader of a dump
-- can tell them apart -- never so a caller can test equality against one.
Stance.CROUCH_STANCE = 1  -- crouch idle / proximity block  (0x027104, 0x02778C)
Stance.CROUCH_ATTACK = 2  -- a crouching normal / alpha counter (0x027500, 0x02754A)

Stance.KIND = {
  standing  = "standing",
  crouching = "crouching",
  airborne  = "airborne",
}

-- A byte, and nothing that merely resembles one. The integer test is
-- load-bearing: a fractional value reaching here means the caller did
-- arithmetic on a read rather than passing the read, and 1.5 would otherwise
-- report "crouching" as confidently as 1 does. (Caught by stance_spec.)
local function is_byte(v)
  return type(v) == "number" and v == v
     and v >= 0 and v <= 0xFF and v % 1 == 0
end

--[[ Is this player crouching?

  `crouch_byte` is Player.IS_CROUCHING (+0x121), read as a BYTE.

  Anything that is not a byte returns false rather than a plausible answer --
  a nil read must not report "standing" as though it were measured. Callers
  that need to tell "not crouching" from "no reading" should check the byte
  themselves before calling.
]]
function Stance.is_crouching(crouch_byte)
  if not is_byte(crouch_byte) then return false end
  return crouch_byte ~= 0
end

--[[ Is this player airborne?

  `air_state` is Player.AIR_STATE (+0x038). This is the Float-safe byte:
  docs/qbee-float-decoded.md records that AIR_STATE stays 1 throughout Q-Bee's
  Float while LANDED_STATE leaves 2 for 0x10, so `LANDED_STATE == 2` reports
  FALSE mid-air for her and this does not.
]]
function Stance.is_airborne(air_state)
  if not is_byte(air_state) then return false end
  return air_state ~= 0
end

--[[ Which crouch the byte is recording, or nil when it is not crouching.

  Returns "stance", "attack", or "unknown" for a non-zero value this decode
  did not find a writer for. "unknown" is deliberately not an error: 29
  register-fed writers in per-character handlers were not read, so a third
  value is possible and must be visible rather than silently folded into one
  of the two known ones.
]]
function Stance.crouch_kind(crouch_byte)
  if not Stance.is_crouching(crouch_byte) then return nil end
  if crouch_byte == Stance.CROUCH_STANCE then return "stance" end
  if crouch_byte == Stance.CROUCH_ATTACK then return "attack" end
  return "unknown"
end

--[[ The stance, as one of Stance.KIND.

  AIRBORNE WINS, and that precedence is now LOAD-BEARING rather than a tidy
  default. The ROM clears IS_CROUCHING on every takeoff path found -- the
  shared prejump at 0x022A44 and Anakaris's at 0x0267C8 -- so "airborne and
  crouching" is unreachable BY JUMPING. It is reachable by being LAUNCHED:
  `[MEASURED 2026-08-08]` 731 ticks, all 15 characters, crouching players
  knocked into the air with the crouch byte still set. See
  Stance.contradiction() below for the routines and the control.

  So this function is answering a real question on real ticks, not tidying a
  case the game cannot produce, and `airborne` is the right answer there: the
  player's body is off the ground and that is what a consumer means by stance.
  Stance.contradiction() reports the disagreement separately so a probe can
  measure the case instead of the case being hidden.

  Returns nil when either byte is unreadable, never a guessed stance.
]]
function Stance.of(air_state, crouch_byte)
  if not is_byte(air_state) or not is_byte(crouch_byte) then return nil end
  if air_state ~= 0 then return Stance.KIND.airborne end
  if crouch_byte ~= 0 then return Stance.KIND.crouching end
  return Stance.KIND.standing
end

--[[ True when the two bytes disagree: airborne with IS_CROUCHING still set.

  THIS FIRES, AND IT IS NOT A DEFECT. `[MEASURED 2026-08-08]` It was exposed so
  a live probe could FAIL on it, this file predicted it "should be unreachable",
  and the prediction was WRONG in a way worth keeping written down.

  What was measured: 731 ticks across ALL 15 characters, every one of them
  `AIR_STATE=0xFF, IS_CROUCHING=1, MOVE_SUBSTATE=4` -- a CROUCHING player who
  gets swept. 0 ticks in the same lane when the player was STANDING when swept,
  which is the control that says the byte is CARRIED rather than garbage.
  (scripts/probes/physics/investigate_posture_exclusivity.lua, two identical
  cast runs.)

  THE OLD GUESS AT THE CAUSE WAS ALSO WRONG, and it would have sent the next
  reader to the wrong routine: this is not "a takeoff path that forgets to
  clear the flag". Every takeoff path clears it exactly as documented above.
  It is that a LAUNCH is not a takeoff. `SetSubstate_04_1` (0x0239A8) writes
  AIR_STATE = 0xFF at 0x0239BA and clears +0x190, +0x173, +0x146 and +0x11B --
  not +0x121 -- and `Neutral_RederiveCrouchFromInput` (0x028F1C), the only
  routine that rebuilds this byte from the stick, is gated out four
  instructions earlier by `0x028F0E tst.b $38(a6)` / `0x028F12 bne` -> rts. So
  the crouch byte you were holding when you got hit rides into the air with
  you and is not corrected until you land.

  THE BYTE IS STILL CORRECT ON BOTH SIDES. It is not stale data: the player
  really was crouching, and really is airborne. What is false is the
  ASSUMPTION that the two exclude each other -- so anything treating stance as
  one property with three values (standing / crouching / airborne) must pick a
  precedence deliberately. Stance.of() already does, and picks airborne; this
  predicate is what lets a caller see the case rather than have it hidden.
]]
function Stance.contradiction(air_state, crouch_byte)
  if not is_byte(air_state) or not is_byte(crouch_byte) then return false end
  return air_state ~= 0 and crouch_byte ~= 0
end

return Stance
