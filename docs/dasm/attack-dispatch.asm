; ============================================================================
; ATTACK DISPATCH -- commented disassembly
;
; The evidence behind docs/game-loop/09-attack-dispatch.c. Pseudocode is a
; model; this is what the machine actually does. Bytes and mnemonics are as
; emitted by tools/m68k_english.py against the TRUE (decrypted) image --
; regenerate any block with:
;
;     python3 tools/m68k_english.py 0x<addr> --max-insns 22
;
; Below 0x100000 the DATA view is different bytes entirely, so a data-image
; read of any of this returns garbage that still disassembles.
;
; Confidence: [ROM] decoded   [ANNOTATION] Ghidra label   [OPEN] undetermined
; ============================================================================


; ----------------------------------------------------------------------------
; 1. STANDING NORMALS -- the proximity ("near/far") dispatch          [ROM]
;
; Representative site: Q-Bee, 0x048612. 26 such sites across 13 characters,
; two per character (punches, then kicks). A6 = the player struct.
;
; The whole mechanism is six instructions. Everything before 0x048608 is the
; renda / landing-state preamble that shares the routine.
; ----------------------------------------------------------------------------

0x0485E8  0c2e00000102   cmpi.b  #0x00, 0x102(a6)  ; INCOMING_MOVE_STRENGTH == 0?
0x0485EE  6710           beq.b   0x048600
0x0485F0  0c2e00040102   cmpi.b  #0x04, 0x102(a6)  ; == 4 (heavy)?
0x0485F6  6610           bne.b   0x048608
0x0485F8  1d7c00040007   move.b  #4, 0x07(a6)      ; LANDED_STATE = 4
0x0485FE  6008           bra.b   0x048608
0x048600  7054           moveq   #0x54, d0
0x048602  4a2e011a       tst.b   0x11A(a6)         ; RENDA_FLAG        [ANNOTATION]
0x048606  6616           bne.b   0x04861E          ; renda active -> skip the
                                                   ; proximity test entirely and
                                                   ; load animation 0x54

; --- the proximity test proper ---------------------------------------------
0x048608  7000           moveq   #0, d0
0x04860A  102e0102       move.b  0x102(a6), d0     ; d0 = attack strength (0/2/4)
0x04860E  323b0014       move.w  0x048624(pc,d0.w), d1
                                                   ; d1 = THRESHOLD[strength].
                                                   ; NOTE the extension word
                                                   ; 0x0014: the displacement is
                                                   ; its LOW BYTE (0x14), signed.
                                                   ; Reading all 16 bits agrees
                                                   ; here only because the high
                                                   ; byte is 0 -- see block 2.
0x048612  b26e0130       cmp.w   0x130(a6), d1     ; vs DISTANCE_TO_OPPONENT
                                                   ;                  [ANNOTATION]
0x048616  6402           bcc.b   0x04861A          ; within threshold -> CLOSE
0x048618  5240           addq.w  #1, d0            ; beyond -> index+1 = FAR
0x04861A  06400000       addi.w  #0x0000, d0       ; punch base (+0 here; the
                                                   ; kick site at 0x0486D4 is
                                                   ; identical but adds #6).
                                                   ; This no-op is the branch
                                                   ; target, which is why the
                                                   ; Ghidra comment "Close
                                                   ; normals vs Far normals"
                                                   ; sits on an ADDI #0 and the
                                                   ; site looks empty alone.
0x04861E  4ef900027e86   jmp     0x027E86.l        ; LoadCancelableAttackAnimation

; The threshold table is inline, immediately after the jmp:
0x048624  0024 0024 0020                           ; L=36 M=36 H=32 (pixels)

; SO: the FAR variant is literally close_index + 1. That is why near/far pairs
; occupy adjacent slots in the move-data table (5LP -> 01|02, 5MP -> 03|04).


; ----------------------------------------------------------------------------
; 2. ZABEL -- a FUSED site, and the one that exposed a decoding bug   [ROM]
;
; Zabel has NO distance-keyed standing normals. This is his DASH ATTACK, and
; unlike every other site it serves punches AND kicks from one comparison.
; It also uses D1/D2 rather than D0/D1.
; ----------------------------------------------------------------------------

0x03589C  122e0102       move.b  0x102(a6), d1     ; strength
0x0358A0  7000           moveq   #0, d0            ; base = 0 (punches)
0x0358A2  343b101e       move.w  0x0358C2(pc,d1.w), d2
                                                   ; ext 0x101E -> disp 0x1E.
0x0358A6  4a2e0101       tst.b   0x101(a6)         ; NORMAL_GROUP_IS_KICK
0x0358AA  6706           beq.b   0x0358B2          ; zero -> punches, keep base 0
0x0358AC  7006           moveq   #6, d0            ; nonzero -> base = 6 (kicks)
0x0358AE  343b1018       move.w  0x0358C8(pc,d1.w), d2
                                                   ; ext 0x1018 -> disp 0x18.
                                                   ; *** READ ALL 16 BITS HERE AND
                                                   ; YOU GET +0x1018, landing
                                                   ; 0x10000 past the table and
                                                   ; returning plausible garbage.
                                                   ; Every other site has a zero
                                                   ; high byte, so this is the
                                                   ; only place the bug shows. ***
0x0358B2  b46e0130       cmp.w   0x130(a6), d2     ; vs DISTANCE_TO_OPPONENT
0x0358B6  6402           bcc.b   0x0358BA
0x0358B8  5241           addq.w  #1, d1            ; beyond -> FAR
0x0358BA  d041           add.w   d1, d0            ; index = base + variant
0x0358BC  4ef900027eb8   jmp     0x027EB8.l        ; LoadAttackAnimation -- the
                                                   ; NON-cancelable loader. That
                                                   ; choice is what marks this a
                                                   ; dash attack rather than a
                                                   ; standing normal.

0x0358C2  0030 0050 0050                           ; punch L=48 M=80 H=80
0x0358C8  0030 0050 0050                           ; kick  L=48 M=80 H=80


; ----------------------------------------------------------------------------
; 3. ZABEL'S STANDING NORMALS -- proximity-shaped, NOT proximity      [ROM]
;
; He does take a two-slot index. It is not keyed on distance.
; ----------------------------------------------------------------------------

0x036294  7000           moveq   #0, d0
0x036296  102e0102       move.b  0x102(a6), d0     ; strength
0x03629A  0c2e00020103   cmpi.b  #2, 0x103(a6)     ; NORMAL_VARIANT_SELECT
0x0362A0  6602           bne.b   0x0362A4
0x0362A2  5240           addq.w  #1, d0            ; -> the second variant
0x0362A4  06400000       addi.w  #0x0000, d0       ; punch base (kick twin at
                                                   ; 0x036320 adds #6)
0x0362A8  4ef900027e86   jmp     0x027E86.l

; 0x103 is written by TechHit_3Inputs (0x02758C):
;     move.b 0x123(a6),d0 / andi.w #3,d0 / move.b d0,0x103(a6)
; i.e. INPUT-derived, from TECHHIT_INPUT_STATE. What it actually selects is
; [OPEN] -- and it is the most interesting loose end in this file, because it
; is a proximity-shaped mechanism driven by something that is not proximity.


; ----------------------------------------------------------------------------
; 4. OBORO BISHAMON -- no variant slot at all                          [ROM]
;
; Proof that "no proximity dispatch found" is a real absence, not a failed
; search: his whole normal-attack dispatch is four instructions, and his block
; contains ZERO references to 0x027E86.
; ----------------------------------------------------------------------------

0x050DF6  102e0102       move.b  0x102(a6), d0     ; strength 0/2/4
0x050DFA  e208           lsr.b   #1, d0            ; -> 0/1/2  (THREE slots)
0x050DFC  06000022       addi.b  #0x22, d0         ; + this move group's base
0x050E00  4ef900027eb8   jmp     0x027EB8.l

; Same shape repeats at 0x050EA2 (+0x26), 0x050FC0 (+0x4E), 0x051006 (+0x52),
; 0x0520FA (+0x45), 0x0521A6 (+0x4A). One animation per strength, no pair.


; ----------------------------------------------------------------------------
; 5. THE FALSE POSITIVE -- shared engine code that looks identical    [ROM]
;
; This is NOT attack dispatch. It is a camera/screen-edge test in a routine
; with 32 callers spread across every character block, and A6 here is
; SYSTEM_BASE, not a player struct.
;
; It published a wrong per-character threshold table before being caught,
; because `cmp.w 0x130(a6),d1` matches, and the jump table's offset entries
; immediately below read as a perfectly plausible 3-word threshold table
; (00 06 00 06 00 12 -> "6, 6, 18").
; ----------------------------------------------------------------------------

0x02D3A2  4efb1002       jmp     0x02D3A6(pc,d1.w) ; <- a JUMP TABLE, and its
                                                   ; entries are what got
                                                   ; misread as thresholds
0x02D3A6  0006 0006 0012                           ; jump offsets, NOT pixels
          ...
0x02D3AC  322e0246       move.w  0x246(a6), d1     ; CAMERA_RIGHT_EDGE
                                                   ; (A6 = SYSTEM_BASE here)
0x02D3B0  b26e0130       cmp.w   0x130(a6), d1     ; <- the matching bytes

; THE DISCRIMINATOR: a real dispatch site ends in `jmp 0x027E86` or
; `jmp 0x027EB8`. Nothing else does. Requiring that tail jump removes all 12
; false positives and keeps all 28 real sites.
;
; Same class, also checked and rejected: 0x02BC60 / 0x02BD44 (0x242(a6),
; CAMERA_BOTTOM_EDGE) and eight D0-form matches in the same camera routine.
; One genuine-but-different site: 0x04992C in Lei-Lei's block is a command-throw
; range check against a stored value, calling Get-Throw_Routine (0x02947E) --
; a distance comparison, but not a normal-attack variant selector.
