--[[
  AIRBORNE -- what AIR_STATE (+0x038) is, and what it is not.

  WHY A SECOND MODULE WHEN stance.lua ALREADY HAS is_airborne()

  scripts/state/stance.lua exposes `Stance.is_airborne(air_state)` as a bare
  `~= 0`, justified by memory-map.lua's one-line comment "byte, ~= 0 means
  airborne". That predicate is CORRECT -- this decode confirms it against
  every reader in the program image -- but it was never established, and the
  byte turned out to carry more than a boolean. This module owns the decode
  and the values; stance.lua keeps the stance question. Neither is deleted and
  nothing here contradicts it.

  THE GAME'S OWN PREDICATE IS `~= 0`, AND THAT IS MEASURABLE

  Scanning the decrypted image for every instruction that addresses
  `(0x38,A6)` finds 618 sites. Split by what A6 actually holds -- because the
  projectile/helper objects share the player struct's shape and +0x038 is a
  scratch field on them (memory-map.lua's MemoryMap.Projectile) -- 421 fall in
  the range where A6 is normally a PLAYER (0x01F000..0x0546A3: the shared
  engine plus the fifteen per-character blocks), and 418 remain once the one
  object handler known to sit INSIDE a character block is removed (0x04FA1A..
  0x04FB1C, in Lilith's; see the dead ends below). Treat 418 as an UPPER BOUND
  on player sites: the range is a heuristic and only that one intruder was
  identified. Every count below was classified individually, not by range.

  Of those 418, ninety-six are READS. Ninety-five are a bare `tst.b`, and
  ninety-four of those branch on Z:

      beq.b 30   beq.w 18   bne.b 19   bne.w 27      = 94 zero-tests
      bpl.w  1                                        = 1 SIGN test  (0x02920C)
      cmpi.b #2 1                                     = 1 equality   (0x04D8CE)

  So `air_state ~= 0` is not a convention this project chose. It is what the
  game asks, at 94 of 96 places it asks anything. [ROM 2026-08-07]

  THE VALUES, AND WHERE EACH IS WRITTEN

  The 322 player-context writes are overwhelmingly three immediates:

      #1     138 sites   airborne under your own power
      clr    100 sites   grounded
      #0xFF   39 sites   airborne, entered by a hit reaction or a ballistic
                         character move
      #2       1 site    Lilith only -- 0x04EB42
      (the remaining 44 are register-fed or table-fed; see [OPEN] below)

  1 IS SET AT TAKEOFF AND CLEARED BY THE GROUND TEST. The shared airborne
  machine is `Status2_6` (0x022A0E), which dispatches on LANDED_STATE (+0x007)
  through the table at 0x022A24. Two of its arms are the whole airborne
  interval:

      LANDED_STATE 0 -> 0x022A38   PREJUMP. Waits for ANIM_NEW_FLAG (+0x21) to
                                   go negative, then:
                          0x022A40  addq.b #2,$07(A6)   ; -> LANDED_STATE 2
                          0x022A44  clr.b  $121(A6)     ; IS_CROUCHING := 0
                          0x022A48  move.b #1,$38(A6)   ; AIR_STATE   := 1

      LANDED_STATE 2 -> 0x022A6C   AIRBORNE.
                          0x022A6C  bsr.w  $273E2       ; integrate + ground test
                          0x022A70  bcc.b  $22ADC       ; carry clear -> still up
                          0x022A72  move.w $3A(A6),$14(A6) ; Y := FLOOR_Y
                          0x022A7C  clr.b  $38(A6)      ; AIR_STATE := 0

  So the byte goes non-zero on the tick the prejump animation ends and zero on
  the tick `Physics_IntegrateAndGroundTest` (0x0273E2) reports the floor. That
  is exactly the interval a stance lane wants, and it is a boundary the game
  publishes rather than one we infer. [ROM 2026-08-07]

  THAT LANDING IDIOM IS THE RULE, NOT AN EXAMPLE. Of the 119 `clr.b $38(A6)`
  sites in the image, 77 sit within 40 bytes of `move.w $3A(A6),$14(A6)`
  (snap Y to FLOOR_Y) and 65 within 40 bytes of a call to 0x0273E2. The rest
  are state resets -- e.g. 0x027D80, inside the DOWNED/wakeup path whose
  neighbouring `move.l #0x02020200,$4(A6)` already resets LANDED_STATE.
  [ROM 2026-08-07]

  0xFF IS ALSO AIRBORNE, AND IT IS NEGATIVE

  The 39 `move.b #0xFF,$38(A6)` sites are not a sentinel meaning "unknown".
  They are written as the player BECOMES airborne by something other than a
  jump, and they are cleared by the same landing idiom. Two shapes, both read
  end to end:

    * hit reactions. 0x0239BA..0x025C72 lie inside the MOVE_SUBSTATE (+0x140)
      handler block, and ten of them sit within thirty instructions of
      `bsr.w $28386` -- the launch-kinematics routine that loads the launch
      record selected by KNOCKDOWN_TYPE (+0x05A). 0x025C72 is the clearest:
      it sets +0x026 to 10, Y_VELOCITY (+0x044) to 0x60000, X_VELOCITY to
      +/-0x80000 by FACING, and AIR_STATE to 0xFF, in one straight line. That
      is a player being thrown into the air.
    * character moves that launch themselves. 0x02DEBC (Bulleta), 0x0310D4
      (Demitri), 0x035A94 (Zabel), 0x0408DC and 0x040972 (Felicia), 0x042FB0
      (Bishamon) all share one shape: wait on the animation flag, advance
      LANDED_STATE by 2, write 0xFF, then run the ground test in the next arm
      and `clr.b $38(A6)` on landing -- 0x02DEDE is that clear.

    One site guards on the current value instead: 0x0256CC does
    `tst.b $38(A6) / beq` and only re-marks 0xFF when the player is ALREADY
    airborne, then arms Y velocity and gravity.

  EXACTLY ONE ROUTINE IN THE GAME CARES THAT 0xFF IS NEGATIVE:

      0x029202  cmpi.w #$202,$04(A6)   ; Status1 == 2 and BLOCKING_OR_HIT == 2
      0x02920C  tst.b  $38(A6)
      0x029210  bpl.w  $29170          ; >= 0 -> refuse
      0x029214  tst.b  $11F(A6)
      0x02921C  tst.b  $117(A6)
      0x029224  cmpi.b #6,$382(A6)     ; CHAR_ID == 6 -- ANAKARIS
      0x02922E  move.b #1,$194(A6)
      0x029234  bsr.w  $29062          ; the kick-strength allocator

  An Anakaris-only option that requires him to be in a hit/block reaction AND
  airborne-by-reaction rather than airborne-by-jump. `bpl` falls through only
  for 0x80..0xFF, so a predicate written as `== 0xFF` would be narrower than
  the ROM and one written as `~= 0` wider. Use Airborne.is_launched(). This is
  the same shape of trap as guard.lua's `ble`, and it is the reason this
  module exposes a signed test at all. [ROM 2026-08-07]

  WHAT THE BYTE DOES *NOT* DISTINGUISH -- STATED PLAINLY

  There is no rising/falling bit, no air-dash bit, no air-guard bit and no
  float bit in +0x038. The sub-states a stance lane might want are carried by
  four OTHER fields, each already owned by another module, and this decode
  found nothing that unifies them:

      float          LANDED_STATE (+0x007) == 0x10 inside ACTION_SUB_STATE 6.
                     scripts/state/qbee-float.lua. The Float arm (0x022DDA)
                     never touches +0x038 at all, which is precisely why
                     AIR_STATE survives Float and LANDED_STATE does not.
      air BLOCK      MOVE_SUBSTATE (+0x140) == 18, chosen at 0x023954 by
                     `tst.b $38(A6)` -- the game picks ground block (2) or air
                     block (18) off THIS byte. memory-map.lua owns it.
      air GUARD      guard kind 3 on the displayed animation frame,
                     scripts/state/guard.lua. It already implies airborne:
                     0x01830E refuses an air guard when the ATTACKER's
                     AIR_STATE is zero.
      air HIT        AIR_STATE itself, negative -- Airborne.is_launched().
      rising/falling Y_VELOCITY (+0x044). NOT established here: memory-map's
                     [VERIFIED] jump-table entry says Demitri's neutral jump
                     starts at +507904 with acceleration -24576, which implies
                     positive == rising, but this decode did not read the
                     integration and does not assert the sign. [OPEN]

  So: airborne IS a single trustworthy predicate. The sub-states are real but
  they are not in this byte, and a lane that wants them must read the four
  fields above rather than expecting AIR_STATE to enumerate them.

  WHICH CHARACTERS -- GLOBAL, AND ANAKARIS CHECKED SEPARATELY BY CONSTRUCTION

  Anakaris is the only character vectored out of the shared airborne machine:
  0x022A0E opens `cmpi.b #6,$382(A6) / beq.w $2678C`. His machine has its own
  LANDED_STATE jump table (0x0267BA) -- and its takeoff arm writes the same
  pair of bytes as the shared one:

      0x0267C4  addq.b #2,$07(A6)
      0x0267C8  clr.b  $121(A6)
      0x0267CC  move.b #1,$38(A6)

  and every landing arm in his machine clears it with the same idiom:
  0x026A00, 0x026ACA, 0x026C16 and 0x026E18 are each `moveq #0,D0` followed by
  `move.b D0,$38(A6)` immediately after `move.w $3A(A6),$14(A6)`. So the
  convention is not merely unbroken for Anakaris -- his separate machine
  re-implements it. Q-Bee is NOT vectored out; she runs the shared machine and
  her Float leaves the byte alone (above). This is a claim by construction,
  the same argument stance.lua and guard.lua make, and it is stronger than a
  cast sweep. [ROM 2026-08-07]

  ONE CHARACTER WRITES A THIRD VALUE. Lilith, and only Lilith:

      0x04EB3A  move.l #$02000602,$04(A6)  ; ACTION_SUB_STATE 6, LANDED_STATE 2
      0x04EB42  move.b #2,$38(A6)          ; AIR_STATE := 2, not 1

  and her air throw is the single `cmpi.b` in the whole image:

      0x04D8CE  cmpi.b #2,$38(A6)
      0x04D8D4  bne.b  $4D8DC
      0x04D8D6  move.b $120(A6),$0B(A6)    ; re-face from INPUT_SIDE

  2 is airborne for every other reader -- it is non-zero, so all 95 zero-tests
  see it -- and it is non-negative, so Anakaris's sign test correctly excludes
  it. Airborne.kind() names it rather than folding it into "jumped", because
  calling it a jump would be inventing a fact. WHICH Lilith move enters this
  way is [OPEN]; the block is `case_1` at 0x04EB2E with no character-prefixed
  label. [ROM 2026-08-07]

  DEAD ENDS, RECORDED SO THEY ARE NOT RE-WALKED

    * The exotic values (3, 4, 8, 0x18, 0x20), the eleven `subq.b #1,$38(A6)`
      countdowns, the 37 `cmp.b $38(A6),Dn` sites, `lea.l $38(A6),A1`,
      `clr.l $38(A6)` and `st.b $38(A6)` are ALL in object/helper code, where
      A6 is a projectile and +0x038 is not AIR_STATE. Most sit above
      0x0546A4 (SetProjectileBoxes), but NOT all -- 0x04FA1A..0x04FB1C lives
      inside Lilith's character block and is still an object handler: it
      indexes a jump table with `move.b $40(A6),D1`, which cannot be a player
      (+0x040 is X_VELOCITY, a signed long), and its spawner forty bytes
      earlier does `move.w A3,$30(A4)` -- MemoryMap.Projectile.OWNER_STRUCT.
      Region alone does not classify a site; the field usage does.
    * 0x01DC96, 0x01DE04, 0x01E332, 0x01E722 and the three `eori.b` sites at
      0x01DF16 / 0x01E47C / 0x01E822 are inside `?_ManageStage&Camera`, where
      A6 is the camera struct. Not AIR_STATE either.
    * 0x03E686 (`ori.b #0x36,$38(A6)`) is a false positive: the bytes there
      are a data table, and disassembling them only looks like an instruction.
      An opcode-pattern scan over a 4MB image finds data; each site has to be
      classified, not counted.

  [OPEN], and deliberately not guessed:
    * 44 player-context writes are register-fed or table-fed and were not
      read. Two are worth naming because their SOURCE is surprising:
      0x03EB68 `move.b $23(A6),$38(A6)` copies ANIM_FRAME_MARK into AIR_STATE
      (Felicia's block), and 0x044648 writes it from a PC-relative table at
      0x044655 (Aulbath's). Neither value is known. This is the same residual
      stance.lua carries for +0x121, and it is why kind() has an "unknown".
    * whether 0xFF can ever be live while the player is on the FLOOR. The ROM
      argument says no -- it is written as the launch begins and cleared by
      the ground test -- but that is a structural argument, not a measurement.
      verify_airborne_state.lua checks it.

  WHAT THE LIVE RUN CONFIRMED, AND WHAT IT DID NOT

  verify_airborne_state.lua ran 2026-08-07 across the whole cast. It observed
  values 0 and 1 ONLY, so the evidence behind this module is UNEVEN and the
  header says which part is which rather than letting one lend weight to the
  other:

    [MEASURED 2026-08-07] `~= 0` as the predicate -- 784 airborne ticks across
      15 characters, and every observed value had a decoded writer.
    [MEASURED 2026-08-07] Q-Bee's Float leaves AIR_STATE non-zero: 20 of 20
      Float ticks in the first run, and the probe now drives all three jump
      directions to widen that beyond one variant. This was the stated
      falsifier for preferring this byte to LANDED_STATE, and it held.
    [MEASURED 2026-08-07] the ground-machine invariant: zero rows airborne
      while ACTION_SUB_STATE was 0.
    [ROM ONLY -- NEVER OBSERVED] 0xFF, and therefore is_launched() and the
      whole `bpl` argument at 0x029210. Seeing it needs a player HIT into the
      air, which that run never produced. The 39 write sites and the sign test
      are read out of the image and nothing more. A caller relying on
      is_launched() is relying on a ROM decode, not a measurement.
    [ROM ONLY -- NEVER OBSERVED] Lilith's 2. Reaching it needs whichever of her
      moves enters air via 0x04EB42, which is still [OPEN].

  Both unobserved marks are still in MARK and kind(), because the ROM evidence
  for them is good and hiding them would make an undecoded value look decoded.
  But do not quote them as measured.

  PURE, like stance.lua and qbee-float.lua. Nothing here reads memory: callers
  pass the bytes in, so every rule is testable offline against literals,
  including combinations the game is not supposed to produce.
  Specced in scripts/tests/airborne_spec.lua; checked live by
  scripts/probes/physics/verify_airborne_state.lua.
  Addresses live in scripts/state/memory-map.lua and are named, never
  restated, below.
]]

local Airborne = {}

-- The values AIR_STATE (+0x038) is written with in PLAYER context, named so a
-- reader of a dump can tell them apart -- never so a caller can test equality
-- against one. Only LAUNCHED is ever tested for specifically by the game, and
-- it is tested by SIGN (0x029210 `bpl`), not by equality: use is_launched().
Airborne.MARK = {
  GROUNDED   = 0x00, -- 100 `clr.b` sites; the landing idiom (0x022A7C)
  JUMPED     = 0x01, -- 138 sites; takeoff (shared 0x022A48, Anakaris 0x0267CC)
  LILITH_AIR = 0x02, -- 1 site (0x04EB42); read back at 0x04D8CE
  LAUNCHED   = 0xFF, -- 39 sites; hit reactions and ballistic character moves
}

Airborne.KIND = {
  grounded = "grounded",
  jumped   = "jumped",
  lilith   = "lilith",
  launched = "launched",
  unknown  = "unknown",
}

-- Anything at or above this is NEGATIVE as a signed byte, which is the only
-- distinction the ROM ever draws inside "airborne" (0x029210 `bpl.w`).
Airborne.NEGATIVE = 0x80

-- A byte, and nothing that merely resembles one. The integer test is
-- load-bearing: a fractional value reaching here means the caller did
-- arithmetic on a read rather than passing the read, and 0.5 would otherwise
-- report "airborne" as confidently as 1 does. (Caught by airborne_spec.)
local function is_byte(v)
  return type(v) == "number" and v == v
     and v >= 0 and v <= 0xFF and v % 1 == 0
end

--[[ Is this player airborne?

  `air_state` is Player.AIR_STATE (+0x038), read as a BYTE.

  `~= 0`, which is what 94 of the game's 96 player-context reads ask and what
  the block handler asks at 0x023954 to choose air block over ground block.

  Anything that is not a byte returns false rather than a plausible answer -- a
  nil read must not report "grounded" as though it were measured. Callers that
  need to tell "on the ground" from "no reading" should check the byte
  themselves before calling.

  DO NOT substitute LANDED_STATE (+0x007) == 2. That is the documented Q-Bee
  trap: Float is LANDED_STATE 0x10 and this byte stays non-zero through it,
  because the Float arm (0x022DDA) never writes +0x038.
]]
function Airborne.is_airborne(air_state)
  if not is_byte(air_state) then return false end
  return air_state ~= 0
end

--[[ Did this player get here by being HIT, rather than by jumping?

  The signed test the ROM makes at 0x029210, and the only distinction it ever
  draws between two airborne values. True for 0x80..0xFF.

  `== 0xFF` would be narrower than the game and `~= 0` wider, which is why
  this is a separate function rather than an equality anywhere in a caller.
]]
function Airborne.is_launched(air_state)
  if not is_byte(air_state) then return false end
  return air_state >= Airborne.NEGATIVE
end

--[[ AIR_STATE read as a SIGNED byte, the way `tst.b`/`bpl` sees it.

  Exposed so a probe or a dump can print -1 where the ROM's one signed reader
  sees -1, instead of 255. Not a predicate; use is_launched() for the test.
]]
function Airborne.as_signed(air_state)
  if not is_byte(air_state) then return nil end
  if air_state >= Airborne.NEGATIVE then return air_state - 0x100 end
  return air_state
end

--[[ Which mark the byte is carrying, as one of Airborne.KIND.

  "unknown" is deliberately not an error and deliberately not folded into
  "jumped": 44 player-context writers are register-fed or table-fed and were
  not read (0x03EB68 and 0x044648 among them), so a fifth value is possible
  and must be VISIBLE rather than silently renamed to a value it is not.

  Note the asymmetry with is_launched(): every value in 0x80..0xFF is
  launched, but only 0xFF is named. A 0x80 would come back "unknown" AND
  is_launched() -- both answers are correct and neither is guessed.

  Returns nil for a non-byte, never a guessed kind.
]]
function Airborne.kind(air_state)
  if not is_byte(air_state) then return nil end
  if air_state == Airborne.MARK.GROUNDED   then return Airborne.KIND.grounded end
  if air_state == Airborne.MARK.JUMPED     then return Airborne.KIND.jumped   end
  if air_state == Airborne.MARK.LILITH_AIR then return Airborne.KIND.lilith   end
  if air_state == Airborne.MARK.LAUNCHED   then return Airborne.KIND.launched end
  return Airborne.KIND.unknown
end

--[[ True when AIR_STATE says airborne and LANDED_STATE says the player is
  standing in the neutral GROUND machine.

  [ROM] says this cannot happen: LANDED_STATE 2 means "airborne" inside
  ACTION_SUB_STATE 6 and "standing" inside ACTION_SUB_STATE 0, so the pair is
  only contradictory when the sub-state says which machine is running. That is
  why this takes the sub-state and does not try to answer from two bytes.

  Exposed so a live probe can FAIL on it rather than a predicate hiding it. If
  it ever fires, a path this decode did not find is leaving +0x038 set after a
  landing, and THAT path is the finding.

  `action_sub_state` is Player.ACTION_SUB_STATE (+0x006); 6 is the airborne
  machine (0x022A0E), 0 the neutral ground machine (0x02260C).
]]
function Airborne.contradiction(air_state, action_sub_state)
  if not is_byte(air_state) or not is_byte(action_sub_state) then return false end
  return air_state ~= 0 and action_sub_state == 0
end

return Airborne
