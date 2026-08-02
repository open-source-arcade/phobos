; The tech roll (ground roll) -- from the input test to the last actionable
; frame. [ROM] unless marked otherwise.
;
; GENERATED, not transcribed: every byte column below came from
; tools/m68k_english.py --json against .ghidra-cache/program-image-true.bin.
; Check with `python3 tools/verify_dasm.py --check`.
;
; WHAT THE ROLL IS, STRUCTURALLY
;
; Three machines in sequence, and the roll lives in the THIRD one -- which is
; why the knockdown decode in docs/wakeup-decoded.md sections 8-10 could not
; see it:
;
;   MOVE_SUBSTATE 4   knockdown      0x024B24, 8 phases on LANDED_STATE
;   MOVE_SUBSTATE 10  downed/getup   0x024E5C, dispatches per CHARACTER
;   <character>       roll handler   Morrigan 0x039112, 4 phases
;
; The handoff is 0x027D52. Ghidra calls it `Air_Hit`, but what it does here is
; set MOVE_SUBSTATE = 10 -- and its `move.l #0x02020200, 0x4(a6)` writes FOUR
; bytes, the last of which IS LANDED_STATE. That is why the next machine
; enters at phase 0 rather than at the 8 the knockdown machine left behind.
; Nothing explicitly resets it.
;
; TWO TABLE-READ CONVENTIONS, AND THE ADDRESSING MODE DECIDES WHICH [MEASURED]
;
; CLAUDE.md's rule is "tables below 0x100000 are the DATA view". That is right
; for tables reached through an address register, and WRONG for a table read
; PC-relative -- the 68000 issues PC-relative reads in PROGRAM space, so they
; see decrypted bytes. Both appear in this one routine:
;
;   0x0298D8  move.b 0x298f6(pc,d0.w),...   -> CODE view. random_roll_table
;                                              reads 01 x12, FF x4; the data
;                                              view is noise.
;   0x027D2C  lea 0x28ca0(pc),a0            -> DATA view. The lea is program
;   0x027D4A  move.b (a0,d0.w),...             space, but the READ is through
;                                              A0: 6..10, plausible tick
;                                              counts. The code view is noise.
;
; Both were decided by reading both views and seeing which produced values in
; the field's own domain, not by reasoning.
;
; ------------------------------------------------------------------------
; Set_Player_Roll_Data -- decides WHETHER a roll happens, and which way
; ------------------------------------------------------------------------
0x02986A  4a2e000a         tst.b 0xa(a6)  ; P2.ROLL_DIRECTION
0x02986E  6634             bne.b 0x298a4
0x029870  4a2e011b         tst.b 0x11b(a6)
0x029874  6600002e         bne.w 0x298a4
0x029878  4a2e03b4         tst.b 0x3b4(a6)  ; P2.INPUT_LOCK_2
0x02987C  66000028         bne.w 0x298a6
0x029880  4a2e0126         tst.b 0x126(a6)  ; P2.INPUT_PRESSED
0x029884  6700001e         beq.w 0x298a4
0x029888  302e0122         move.w 0x122(a6), d0
0x02988C  02400003         andi.w 0x3, d0
0x029890  6712             beq.b 0x298a4
0x029892  522e000a         addq.b 0x1, 0xa(a6)  ; P2.ROLL_DIRECTION
0x029896  08000001         btst.b 0x1, d0
0x02989A  6604             bne.b 0x298a0
0x02989C  442e000a         neg.b 0xa(a6)  ; P2.ROLL_DIRECTION
0x0298A0  6000003c         bra.w 0x298de
0x0298A4  4e75             rts

; ------------------------------------------------------------------------
; ...the CPU/RNG branch, and the +0x1A8 facing normalisation
; ------------------------------------------------------------------------
0x0298A6  4a2e020d         tst.b 0x20d(a6)
0x0298AA  6666             bne.b 0x29912
0x0298AC  522e020d         addq.b 0x1, 0x20d(a6)
0x0298B0  4a6d0090         tst.w 0x90(a5)
0x0298B4  670a             beq.b 0x298c0
0x0298B6  0c2e001403b3     cmpi.b 0x14, 0x3b3(a6)
0x0298BC  64000010         bcc.w 0x298ce
0x0298C0  227c000bc800     movea.l 0xbc800, a1
0x0298C6  4eb90002d62a     jsr 0x2d62a.l  ; Should_Do_Handicap_Based_Action
0x0298CC  6744             beq.b 0x29912
0x0298CE  4eb900014e8a     jsr 0x14e8a.l  ; Get_Next_RNG
0x0298D4  0240000f         andi.w 0xf, d0
0x0298D8  1d7b001c000a     move.b 0x298f6(pc, d0.w), 0xa(a6)  ; random_roll_table
0x0298DE  102e000b         move.b 0xb(a6), d0  ; P2.FACING
0x0298E2  b02e0120         cmp.b 0x120(a6), d0
0x0298E6  661e             bne.b 0x29906
0x0298E8  4a2e000a         tst.b 0xa(a6)  ; P2.ROLL_DIRECTION
0x0298EC  6bb6             bmi.b 0x298a4

; ------------------------------------------------------------------------
; ...if_facing_did_change
; ------------------------------------------------------------------------
0x029906  4a2e000a         tst.b 0xa(a6)
0x02990A  6a98             bpl.b 0x298a4
0x02990C  1d7c000101a8     move.b 0x1, 0x1a8(a6)
0x029912  4e75             rts

; ------------------------------------------------------------------------
; GroundRollCheck -- loads the DOWN-TIME into +0x26 from one of three tables
; ------------------------------------------------------------------------
0x027D1A  1d7c00010145     move.b 0x1, 0x145(a6)
0x027D20  1d7c001401a4     move.b 0x14, 0x1a4(a6)
0x027D26  1d7c00010180     move.b 0x1, 0x180(a6)
0x027D2C  41fa0f72         lea.l 0x28ca0(pc), a0
0x027D30  4a2e01a8         tst.b 0x1a8(a6)
0x027D34  660e             bne.b 0x27d44
0x027D36  41fa0ea8         lea.l 0x28be0(pc), a0
0x027D3A  4a2e000a         tst.b 0xa(a6)
0x027D3E  6704             beq.b 0x27d44
0x027D40  41fa0efe         lea.l 0x28c40(pc), a0

; ------------------------------------------------------------------------
; knockdown state 4 -- the bounce relaunch, roll polled
; ------------------------------------------------------------------------
0x024C06  4a2e0021         tst.b 0x21(a6)  ; P1.ANIM_NEW_FLAG
0x024C0A  6a14             bpl.b 0x24c20
0x024C0C  542e0007         addq.b 0x2, 0x7(a6)  ; P1.LANDED_STATE
0x024C10  7001             moveq 0x1, d0
0x024C12  61003772         bsr.w 0x28386
0x024C16  1d7c00ff0038     move.b 0xff, 0x38(a6)  ; P1.AIR_STATE
0x024C1C  422e0190         clr.b 0x190(a6)  ; P1.DARK_FORCE_ON_CRAB
0x024C20  4eb90002986a     jsr 0x2986a.l  ; Set_Player_Roll_Data

; ------------------------------------------------------------------------
; knockdown state 6 -- landing from the bounce; calls GroundRollCheck
; ------------------------------------------------------------------------
0x024C2A  610027b6         bsr.w 0x273e2
0x024C2E  643a             bcc.b 0x24c6a
0x024C30  0c2e003b0054     cmpi.b 0x3b, 0x54(a6)  ; P2.GET_HIT_TYPE
0x024C36  6700003c         beq.w 0x24c74
0x024C3A  542e0007         addq.b 0x2, 0x7(a6)  ; P2.LANDED_STATE
0x024C3E  422e0038         clr.b 0x38(a6)  ; P2.AIR_STATE
0x024C42  3d6e003a0014     move.w 0x3a(a6), 0x14(a6)  ; P2.FLOOR_Y
0x024C48  426e0016         clr.w 0x16(a6)
0x024C4C  1d7c00010180     move.b 0x1, 0x180(a6)
0x024C52  610030c6         bsr.w 0x27d1a
0x024C56  7000             moveq 0x0, d0
0x024C58  102e0054         move.b 0x54(a6), d0  ; P2.GET_HIT_TYPE
0x024C5C  41fa40a2         lea.l 0x28d00(pc), a0
0x024C60  10300000         move.b (a0, d0.w), d0
0x024C64  5440             addq.w 0x2, d0
0x024C66  60003258         bra.w 0x27ec0
0x024C6A  4eb90002986a     jsr 0x2986a.l  ; Set_Player_Roll_Data

; ------------------------------------------------------------------------
; knockdown state 8 -- the down-time countdown
; ------------------------------------------------------------------------
0x024CA4  532e0026         subq.b 0x1, 0x26(a6)  ; P1_TIMER
0x024CA8  66000016         bne.w 0x24cc0
0x024CAC  4a6e0052         tst.w 0x52(a6)  ; P1.RED_LIFE
0x024CB0  6b003036         bmi.w 0x27ce8
0x024CB4  4a6e0050         tst.w 0x50(a6)  ; P1.WHITE_LIFE
0x024CB8  6b00302e         bmi.w 0x27ce8
0x024CBC  61003094         bsr.w 0x27d52
0x024CC0  4eb90002986a     jsr 0x2986a.l  ; Set_Player_Roll_Data
0x024CC6  600032a8         bra.w 0x27f70

; ------------------------------------------------------------------------
; knockdown state 10 -- getup complete
; ------------------------------------------------------------------------
0x024CCA  4a2e0021         tst.b 0x21(a6)  ; P1.ANIM_NEW_FLAG
0x024CCE  6a0032a0         bpl.w 0x27f70
0x024CD2  2d7c020204000004 move.l 0x2020400, 0x4(a6)  ; P1.ACTION_STATE
0x024CDA  422e018e         clr.b 0x18e(a6)

; ------------------------------------------------------------------------
; 0x27D52 -- hands off to MOVE_SUBSTATE 10 (Ghidra calls it Air_Hit)
; ------------------------------------------------------------------------
0x027D52  2d7c020202000004 move.l 0x2020200, 0x4(a6)  ; P2.ACTION_STATE
0x027D5A  1d7c000a0140     move.b 0xa, 0x140(a6)  ; P2_GUARDING
0x027D60  1d7c00010145     move.b 0x1, 0x145(a6)
0x027D66  1d7c001401a4     move.b 0x14, 0x1a4(a6)
0x027D6C  1d7c00010180     move.b 0x1, 0x180(a6)
0x027D72  1d7c0016014e     move.b 0x16, 0x14e(a6)  ; P2.GUARD_CANCEL_MOVE_VALUE_ALT
0x027D78  422e0147         clr.b 0x147(a6)  ; P2.INVULN_TIMER
0x027D7C  422e01a7         clr.b 0x1a7(a6)  ; P2.PURSUIT_COUNT
0x027D80  422e0038         clr.b 0x38(a6)  ; P2.AIR_STATE
0x027D84  4e75             rts

; ------------------------------------------------------------------------
; MOVE_SUBSTATE 10 -- pursuit count, then the per-character Roll_Handlers dispatch
; ------------------------------------------------------------------------
0x024E5C  4a2e011f         tst.b 0x11f(a6)
0x024E60  671c             beq.b 0x24e7e
0x024E62  386e0032         movea.w 0x32(a6), a4
0x024E66  4a2c011f         tst.b 0x11f(a4)
0x024E6A  6706             beq.b 0x24e72
0x024E6C  4a6c0050         tst.w 0x50(a4)
0x024E70  6b0c             bmi.b 0x24e7e
0x024E72  1d7c000101a9     move.b 0x1, 0x1a9(a6)  ; P2.WAS_KOD
0x024E78  4a2d015d         tst.b 0x15d(a5)  ; DISARMAMENT_INTRO
0x024E7C  661e             bne.b 0x24e9c
0x024E7E  4a2e0194         tst.b 0x194(a6)  ; P2.PURSUIT_EXEMPT
0x024E82  661a             bne.b 0x24e9e
0x024E84  522e01a7         addq.b 0x1, 0x1a7(a6)  ; P2.PURSUIT_COUNT
0x024E88  7000             moveq 0x0, d0
0x024E8A  102e0382         move.b 0x382(a6), d0  ; P2.CHAR_ID
0x024E8E  e548             lsl.w 0x2, d0
0x024E90  207c000bd47a     movea.l 0xbd47a, a0

; ------------------------------------------------------------------------
; Morrigan's roll handler -- a second dispatch, on LANDED_STATE
; ------------------------------------------------------------------------
0x039112  102e0007         move.b 0x7(a6), d0  ; P1.LANDED_STATE
0x039116  323b0006         move.w 0x3911e(pc, d0.w), d1
0x03911A  4efb1002         jmp 0x3911e(pc, d1.w)

; ------------------------------------------------------------------------
; Morrigan phase 0 -- the three-way branch on ROLL_DIRECTION
; ------------------------------------------------------------------------
0x039126  4a2e000a         tst.b 0xa(a6)  ; P1.ROLL_DIRECTION
0x03912A  673a             beq.b 0x39166
0x03912C  6b1c             bmi.b 0x3914a
0x03912E  1d7c00040007     move.b 0x4, 0x7(a6)  ; P1.LANDED_STATE
0x039134  1d7c00010186     move.b 0x1, 0x186(a6)
0x03913A  2d7cfffa00000040 move.l 0xfffa0000, 0x40(a6)  ; P1.X_VELOCITY
0x039142  7045             moveq 0x45, d0
0x039144  4ef900027ec0     jmp 0x27ec0.l  ; SetHurtAnimationById
0x03914A  1d7c00040007     move.b 0x4, 0x7(a6)  ; P1.LANDED_STATE
0x039150  1d7c00010186     move.b 0x1, 0x186(a6)
0x039156  2d7c000600000040 move.l 0x60000, 0x40(a6)  ; P1.X_VELOCITY
0x03915E  7047             moveq 0x47, d0
0x039160  4ef900027ec0     jmp 0x27ec0.l  ; SetHurtAnimationById
0x039166  542e0007         addq.b 0x2, 0x7(a6)  ; P1.LANDED_STATE
0x03916A  7044             moveq 0x44, d0
0x03916C  4ef900027ec0     jmp 0x27ec0.l  ; SetHurtAnimationById

; ------------------------------------------------------------------------
; Morrigan phase 2 -- getup ends: actionable + 5-tick reversal window
; ------------------------------------------------------------------------
0x039172  4a2e0021         tst.b 0x21(a6)  ; P1.ANIM_NEW_FLAG
0x039176  6a10             bpl.b 0x39188
0x039178  2d7c020204000004 move.l 0x2020400, 0x4(a6)  ; P1.ACTION_STATE
0x039180  1d7c00050174     move.b 0x5, 0x174(a6)  ; P1.REVERSAL

; ------------------------------------------------------------------------
; Morrigan phase 4 -- arms the 24-tick slide, applies FACING to X velocity
; ------------------------------------------------------------------------
0x03918E  4a2e0023         tst.b 0x23(a6)
0x039192  6722             beq.b 0x391b6
0x039194  542e0007         addq.b 0x2, 0x7(a6)  ; P1.LANDED_STATE
0x039198  7000             moveq 0x0, d0
0x03919A  1d7c00180026     move.b 0x18, 0x26(a6)  ; P1_TIMER
0x0391A0  4a2e000b         tst.b 0xb(a6)  ; P1.FACING
0x0391A4  6704             beq.b 0x391aa
0x0391A6  44ae0040         neg.l 0x40(a6)  ; P1.X_VELOCITY
0x0391AA  2d400044         move.l d0, 0x44(a6)  ; P1.Y_VELOCITY
0x0391AE  2d400048         move.l d0, 0x48(a6)  ; P1.X_ACCELERATION

; ------------------------------------------------------------------------
; Morrigan phase 6 -- the slide, then the recovery animation
; ------------------------------------------------------------------------
0x0391BC  532e0026         subq.b 0x1, 0x26(a6)  ; P1_TIMER
0x0391C0  6616             bne.b 0x391d8
0x0391C2  1d7c00020007     move.b 0x2, 0x7(a6)  ; P1.LANDED_STATE
0x0391C8  7046             moveq 0x46, d0
0x0391CA  4a2e000a         tst.b 0xa(a6)  ; P1.ROLL_DIRECTION
0x0391CE  6602             bne.b 0x391d2
0x0391D0  7048             moveq 0x48, d0
0x0391D2  4ef900027ec0     jmp 0x27ec0.l  ; SetHurtAnimationById

; ------------------------------------------------------------------------
; THE TABLES  [ROM]
; ------------------------------------------------------------------------
; 0x0BD47A  Roll_Handlers      32 longwords, CHAR_ID*4 (pattern 2, DATA view).
;                              Only 11 distinct handlers for 16 characters;
;                              ids 0x10-0x1B alias to their base character.
;                              Morrigan (5) -> 0x039112. Six characters share
;                              the default at 0x024EA4.
; 0x0298F6  random_roll_table  16 bytes, CODE view: 0x01 x12, 0xFF x4.
;                              The CPU path picks from this with RNG & 0xF --
;                              no zero entry, so a CPU dummy ALWAYS rolls once
;                              its +0x20D latch is clear.
; 0x028BE0  down-time, no roll         96 bytes by GET_HIT_TYPE, DATA view.
; 0x028C40  down-time, roll, +0x1A8=0  All three are near-uniform: 10 / 9 / 9
; 0x028CA0  down-time, roll, +0x1A8!=0 everywhere except index 3 (7 / 6 / 2).
;
; ------------------------------------------------------------------------
; NEGATIVE RESULTS, so they are not rediscovered  [ROM]
; ------------------------------------------------------------------------
; - Morrigan's roll table at 0x03911E has FOUR live entries (0/2/4/6). The
;   resolver prints ten; entries from index 8 on point into other characters'
;   code and are past the end. The WORKFLOW.md "ends at the first odd target"
;   rule does NOT bound this one -- every target is even. It is bounded by the
;   fact that LANDED_STATE is only ever 0..6 inside this machine.
; - The roll animation does NOT gate the slide. Phase 4 waits on +0x23, which
;   goes non-zero on the FIRST animation frame, so anim 0x45/0x47 (9 ticks)
;   plays THROUGH the 24-tick slide rather than before it. Measured: phase 0
;   at step 85, phase 4 arming the slide at 86.
; - GET_HIT_TYPE 0x3B is special-cased at 0x024C36 -> 0x024C74, which sets
;   +0x26 = 0x28 and LANDED_STATE = 0x0E. Not decoded.

; ========================================================================
; THE SECOND ROLL IMPLEMENTATION  [ROM] + [MEASURED]
; ========================================================================
;
; Roll_Handlers (0x0BD47A) has ELEVEN distinct handlers for sixteen base
; characters, and they do NOT all roll the same way. Two kinds are decoded:
;
;   kind = timer      0x039112 (Morrigan) and 0x04DB5A (char 14).
;                     Phase 4 arms +0x26 = 0x18 and phase 6 counts it down.
;                     A FIXED slide: 24 ticks, character-independent within
;                     this kind.
;
;   kind = animation  0x024EA4, shared by SIX ids -- 4, 6, 9, 10, 11, 15.
;                     Phase 4 arms NOTHING. Phase 6 adds X_VELOCITY into
;                     X_POS every tick and leaves when ANIM_NEW_FLAG goes
;                     negative, so the slide lasts as long as the ANIMATION.
;
; MEASURED: Zabel (char_id 4, the shared handler) slides for 20 ticks against
; Morrigan's 24 (scripts/probes/wakeup/record_animation_roll.lua, 190/190 ticks captured). Slide
; length is therefore PER-CHARACTER and no single constant covers the cast.
;
; Of those six ids, 11 is Random Select -- a character-select slot, not a
; fighter (CLAUDE.md: the same byte means different things by phase). So the
; handler serves FIVE real characters: Zabel, Anakaris, Aulbath, Sasquatch,
; Jedah.
;
; WHY THIS WAS NEARLY MISSED. An extractor that assumed every handler armed a
; literal timer in phase 4 would have written 24 for all eleven -- a number
; that appears nowhere in 0x024EA4. tools/roll_handlers_from_rom.py refuses
; instead, and reports the reason, which is how the difference surfaced.
;
; ------------------------------------------------------------------------
; THE SHARED HANDLER: dispatch on LANDED_STATE, same shape as Morrigan's
; ------------------------------------------------------------------------
0x024EA4  102e0007         move.b 0x7(a6), d0  ; P1.LANDED_STATE
0x024EA8  323b0006         move.w 0x24eb0(pc, d0.w), d1
0x024EAC  4efb1002         jmp 0x24eb0(pc, d1.w)

; ------------------------------------------------------------------------
; ...phase 0 -- the three-way branch on ROLL_DIRECTION
; ------------------------------------------------------------------------
0x024EB8  4a2e000a         tst.b 0xa(a6)  ; P1.ROLL_DIRECTION
0x024EBC  6700003a         beq.w 0x24ef8
0x024EC0  6b00001c         bmi.w 0x24ede
0x024EC4  1d7c00040007     move.b 0x4, 0x7(a6)  ; P1.LANDED_STATE
0x024ECA  2d7cfffa00000040 move.l 0xfffa0000, 0x40(a6)  ; P1.X_VELOCITY
0x024ED2  1d7c00010186     move.b 0x1, 0x186(a6)  ; P1.GROUND_ROLL_FLAG
0x024ED8  7045             moveq 0x45, d0
0x024EDA  60002fe4         bra.w 0x27ec0
0x024EDE  1d7c00040007     move.b 0x4, 0x7(a6)  ; P1.LANDED_STATE
0x024EE4  2d7c000600000040 move.l 0x60000, 0x40(a6)  ; P1.X_VELOCITY
0x024EEC  1d7c00010186     move.b 0x1, 0x186(a6)  ; P1.GROUND_ROLL_FLAG
0x024EF2  7047             moveq 0x47, d0
0x024EF4  60002fca         bra.w 0x27ec0
0x024EF8  542e0007         addq.b 0x2, 0x7(a6)  ; P1.LANDED_STATE
0x024EFC  7044             moveq 0x44, d0
0x024EFE  60002fc0         bra.w 0x27ec0
0x024F02  4a2e0021         tst.b 0x21(a6)  ; P1.ANIM_NEW_FLAG
0x024F06  6a003068         bpl.w 0x27f70
0x024F0A  2d7c020204000004 move.l 0x2020400, 0x4(a6)  ; P1.ACTION_STATE
0x024F12  1d7c00050174     move.b 0x5, 0x174(a6)  ; P1.REVERSAL

; ------------------------------------------------------------------------
; ...phase 2 -- getup ends: actionable + reversal window
; ------------------------------------------------------------------------
0x024F02  4a2e0021         tst.b 0x21(a6)  ; P1.ANIM_NEW_FLAG
0x024F06  6a003068         bpl.w 0x27f70
0x024F0A  2d7c020204000004 move.l 0x2020400, 0x4(a6)  ; P1.ACTION_STATE
0x024F12  1d7c00050174     move.b 0x5, 0x174(a6)  ; P1.REVERSAL
0x024F18  422e018e         clr.b 0x18e(a6)
0x024F1C  4e75             rts

; ------------------------------------------------------------------------
; ...phase 4 -- applies FACING and arms NOTHING (this is the difference)
; ------------------------------------------------------------------------
0x024F1E  4a2e0021         tst.b 0x21(a6)  ; P1.ANIM_NEW_FLAG
0x024F22  6600304c         bne.w 0x27f70
0x024F26  542e0007         addq.b 0x2, 0x7(a6)  ; P1.LANDED_STATE
0x024F2A  4a2e000b         tst.b 0xb(a6)  ; P1.FACING
0x024F2E  6704             beq.b 0x24f34
0x024F30  44ae0040         neg.l 0x40(a6)  ; P1.X_VELOCITY
0x024F34  6000303a         bra.w 0x27f70

; ------------------------------------------------------------------------
; ...phase 6 -- slides by INTEGRATING until the animation ends
; ------------------------------------------------------------------------
0x024F38  4a2e0021         tst.b 0x21(a6)  ; P1.ANIM_NEW_FLAG
0x024F3C  6b00000e         bmi.w 0x24f4c
0x024F40  202e0040         move.l 0x40(a6), d0  ; P1.X_VELOCITY
0x024F44  d1ae0010         add.l d0, 0x10(a6)  ; P1.X_POS
0x024F48  60003026         bra.w 0x27f70
0x024F4C  1d7c00020007     move.b 0x2, 0x7(a6)  ; P1.LANDED_STATE
0x024F52  7048             moveq 0x48, d0
0x024F54  4a2e000a         tst.b 0xa(a6)  ; P1.ROLL_DIRECTION
0x024F58  6b02             bmi.b 0x24f5c
0x024F5A  7046             moveq 0x46, d0
0x024F5C  60002f62         bra.w 0x27ec0
0x024F60  102e0007         move.b 0x7(a6), d0  ; P1.LANDED_STATE
0x024F64  323b0006         move.w 0x24f6c(pc, d0.w), d1
0x024F68  4efb1002         jmp 0x24f6c(pc, d1.w)
0x024F6C  00060018         ori.b 0x18, d6
0x024F70  0034542e0007     ori.b 0x2e, 0x7(a4, d0.w)

; ------------------------------------------------------------------------
; READING THE SHARED HANDLER, line by line
; ------------------------------------------------------------------------
;
; 0x024EA4  move.b 0x7(a6),d0      LANDED_STATE is the phase index. Note it is
;                                  0 on entry, not 8 -- 0x027D52's
;                                  `move.l #0x02020200,0x4(a6)` writes FOUR
;                                  bytes and the last one IS +0x007. Nothing
;                                  explicitly resets it.
; 0x024EAC  jmp (pc,d1.w)          Four live entries (0/2/4/6). Entries past
;                                  index 3 point into other characters' code;
;                                  the table is bounded by its own handler's
;                                  extent, not by an odd-target rule (every
;                                  target here is even).
;
; PHASE 0 (0x024EB8) -- identical in shape to Morrigan's 0x039126:
;     tst.b 0xa(a6)                ROLL_DIRECTION: 0 none, +1 toward, -1 away
;     beq -> no-roll               the getup branch, anim 0x44
;     bmi -> away                  anim 0x47
;     (fall through) toward        anim 0x45
;   The three-way order in MEMORY is toward, away, no-roll, which is what
;   tools/roll_handlers_from_rom.py relies on -- and why that tool is gated on
;   reproducing Morrigan's three ids before it is allowed to read anyone else's.
;
; PHASE 4 (0x024F1E) -- THE DIVERGENCE:
;     tst.b 0x21(a6) / bne         ANIM_NEW_FLAG: wait for the roll animation
;                                  to actually start before moving.
;     addq.b #2,0x7(a6)            -> phase 6
;     tst.b 0xb(a6) / neg.l 0x40   FACING applied to X_VELOCITY here, exactly
;                                  as Morrigan's phase 4 does at 0x0391A6.
;     bra Animate_Frame            ...and NO `move.b #imm,0x26(a6)`. No timer
;                                  is armed. This single absence is the whole
;                                  difference between the two kinds.
;
; PHASE 6 (0x024F38) -- the animation-driven slide:
;     tst.b 0x21(a6) / bmi         ANIM_NEW_FLAG negative == the animation
;                                  ended. THIS is the exit condition, in place
;                                  of Morrigan's `subq.b #1,0x26(a6)`.
;     move.l 0x40(a6),d0
;     add.l  d0,0x10(a6)           X_POS += X_VELOCITY, once per tick, for as
;                                  long as the animation runs. Morrigan's
;                                  phase 6 instead calls 0x015466 and lets the
;                                  timer bound it.
;     move.b #2,0x7(a6)            on exit -> phase 2, the shared getup tail
;     moveq  #0x48,d0              recovery animation (Morrigan's is 0x46)
;
; [MEASURED] for Zabel, [OPEN] for the other four -- see wakeup-decoded.md #14.
; The flag this phase branches on is the frame record's sign bit: 0x80 stops
; the slide (and its own duration is NOT spent), while 0x40 is a loop-back
; whose duration DOES count. Zabel's block 0x16E37A is 4/00 x5 then 4/80 --
; 20 ticks, exactly the measured slide, and that block address is the pointer
; observed live at slide start.
;
; It does not generalise yet. Zabel's block has ONE segment, so "one cycle"
; and "run to the 0x80" are the same number for him; every other character
; here has 0x40 loop-backs first, where the two hypotheses give 24 vs 27..90.
; Aulbath discriminates them best (24 vs 90). Anakaris is the worst witness --
; unique anti-pursuit wakeup, and a block of three 0x40 segments.
; The model publishes a slide length for Zabel only.
