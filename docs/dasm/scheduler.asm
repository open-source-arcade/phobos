; ============================================================================
; COOPERATIVE KERNEL / SCHEDULER -- commented disassembly
;
; Evidence behind docs/game-loop/01-scheduler.c. Byte columns are checked
; against the program image by `python3 tools/verify_dasm.py --check`.
; Regenerate any block: python3 tools/m68k_english.py 0x<addr> --max-insns N
;
; A5 = 0xFF8000 throughout (the global RAM base), so an A5 displacement here is
; a system address, NOT a player field. Negative displacements reach BELOW
; 0xFF8000: -0x7DA4(a5) is 0xFF025C, the TCB array.
;
; 16 TCBs, stride 0x20, base 0xFF025C. Current-TCB pointer at 0xFF0460
; (-0x7BA0(a5)); the scheduler's own saved SSP at 0xFF045C (-0x7BA4(a5)).
;
; Confidence: [ROM] decoded   [MEASURED] observed live   [OPEN] undetermined
; ============================================================================


; ----------------------------------------------------------------------------
; 1. Scheduler_Scan_Loop, 0x0011A4 -- round-robin over 16 TCBs   [MEASURED]
;
; The idle spin at the bottom of this loop IS the game's vblank wait. There is
; no separate wait mechanism.
; ----------------------------------------------------------------------------

0x0011A4  422d8464       clr.b   -0x7B9C(a5)       ; 0xFF0464, "rescan wanted"
0x0011A8  41ed825c       lea.l   -0x7DA4(a5), a0   ; a0 = TCB[0] @ 0xFF025C
0x0011AC  303c000f       move.w  #15, d0           ; 16 TCBs, dbra counts to -1
0x0011B0  46fc2600       move.w  #0x2600, sr       ; mask interrupts while
                                                   ; inspecting a TCB
0x0011B4  4a2d8464       tst.b   -0x7B9C(a5)
0x0011B8  66ea           bne.b   0x0011A4          ; something asked for a
                                                   ; rescan -> start over
0x0011BA  1210           move.b  (a0), d1          ; TCB state byte
0x0011BC  0c010004       cmpi.b  #4, d1
0x0011C0  6414           bcc.b   0x0011D6          ; state >= 4 -> busy, skip.
                                                   ; 0/1/2 fall through and are
                                                   ; schedulable
0x0011C2  46fc2000       move.w  #0x2000, sr       ; unmask; this TCB is not
                                                   ; runnable, move on
0x0011C6  41e80020       lea.l   0x20(a0), a0      ; next TCB (stride 0x20)
0x0011CA  51c8ffe4       dbra    d0, 0x0011B0
0x0011CE  4eb900001520   jsr     0x001520.l        ; a whole pass found nothing
                                                   ; -> Idle_Spin_Call
0x0011D4  60ce           bra.b   0x0011A4          ; and scan again


; ----------------------------------------------------------------------------
; 2. The dispatch table at 0x0011EE -- DATA, not code                   [ROM]
;
; Three longwords, indexed by the TCB state byte, selecting how to resume that
; task. A disassembler renders them as `ori.b` because they are not
; instructions; the pseudocode cites 0x0011EE as a table and that is correct.
;
; Recorded explicitly because "the listing looks like nonsense" is exactly the
; symptom of reading data as code, and the next person will hit it here.
; ----------------------------------------------------------------------------

0x0011EE  00001204                                 ; -> 0x001204
0x0011F2  00001208                                 ; -> 0x001208
0x0011F6  00001218                                 ; -> 0x001218


; ----------------------------------------------------------------------------
; 3. Scheduler_Return_Trampoline, 0x0011FA                        [MEASURED]
;
; Where every yield lands. THREE call sites, confirmed live -- TRAP #3's tail
; (0x001444), TRAP #4's tail (0x001462) and the kill-task tail (0x0013E8) --
; not "only TRAP #3" as first assumed. TRAP #4 is ~96% of the traffic.
; ----------------------------------------------------------------------------

0x0011FA  2e6d845c       movea.l -0x7BA4(a5), a7   ; restore the scheduler's own
                                                   ; saved SSP (stashed at
                                                   ; 0x0011DE before jumping in)
0x0011FE  205f           movea.l (a7)+, a0         ; pop saved TCB pointer
0x001200  301f           move.w  (a7)+, d0         ; pop remaining TCB count
0x001202  4e75           rts                       ; back into the scan loop


; ----------------------------------------------------------------------------
; 4. TRAP #3 -- sleep until woken                                 [MEASURED]
;
; Measured 2.00 firings/tick across exactly 2 TCBs (indices 3 and 4). The
; wrapper saves all registers; TRAP #4's does not. That asymmetry is by design.
; ----------------------------------------------------------------------------

0x001416  48e7fffe       movem.l d0-d7/a0-a6, -(a7)   ; Sleep_Until_Woken wrapper
0x00141A  4e43           trap    #3
0x00141C  4cdf7fff       movem.l (a7)+, d0-d7/a0-a6
0x001420  4e75           rts

0x001422  206d8460       movea.l -0x7BA0(a5), a0   ; _TRAP_3_INSTRUCTION_VECTOR
                                                   ; a0 = current TCB
0x001426  323c0100       move.w  #0x0100, d1       ; wait-reason bit A
0x00142A  4a00           tst.b   d0
0x00142C  6604           bne.b   0x001432
0x00142E  323c0200       move.w  #0x0200, d1       ; wait-reason bit B
0x001432  8041           or.w    d1, d0
0x001434  3080           move.w  d0, (a0)          ; TCB state |= reason
0x001436  4e69           move    usp, a1
0x001438  21490008       move.l  a1, 0x08(a0)      ; save caller USP
0x00143C  315f0002       move.w  (a7)+, 0x02(a0)   ; save SR
                                                   ; (+0x04 PC saved next, then
                                                   ; bra to 0x0011FA at 0x001444)


; ----------------------------------------------------------------------------
; 5. TRAP #4 -- the hot path                                      [MEASURED]
;
; 45.49 firings/tick, from exactly ONE task (TCB index 15, 0xFF043C). Not a
; general primitive -- one specific high-frequency task yields this way ~45
; times every tick. The wrapper is two instructions precisely because of that.
; ----------------------------------------------------------------------------

0x001448  4e44           trap    #4                ; TRAP_4_Wrapper -- no
0x00144A  4e75           rts                       ; register save at all

0x00144C  206d8460       movea.l -0x7BA0(a5), a0   ; _TRAP_4_INSTRUCTION_VECTOR
0x001450  10bc0004       move.b  #4, (a0)          ; state = 4 (busy)
0x001454  4e69           move    usp, a1
0x001456  21490008       move.l  a1, 0x08(a0)
0x00145A  315f0002       move.w  (a7)+, 0x02(a0)
0x00145E  215f0004       move.l  (a7)+, 0x04(a0)
0x001462  6000fd96       bra.w   0x0011FA          ; -> the trampoline


; ----------------------------------------------------------------------------
; 6. Kill_Task_Handler, 0x0013CE -- TRAP #1                       [MEASURED]
;
; NEVER observed firing across a steady 240-tick in-match capture, which is
; consistent with "terminate a task" rather than anything per-tick. A silent
; hook here means the operation did not happen, not that the address is wrong.
; ----------------------------------------------------------------------------

0x0013CE  206d8460       movea.l -0x7BA0(a5), a0
0x0013D2  7000           moveq   #0, d0
0x0013D4  21400010       move.l  d0, 0x10(a0)      ; zero TCB +0x10
0x0013D8  21400014       move.l  d0, 0x14(a0)      ;         +0x14
0x0013DC  21400018       move.l  d0, 0x18(a0)      ;         +0x18
0x0013E0  2140001c       move.l  d0, 0x1C(a0)      ;         +0x1C
0x0013E4  10bc0000       move.b  #0, (a0)          ; state = 0 -> schedulable
0x0013E8  6000fe10       bra.w   0x0011FA


; ----------------------------------------------------------------------------
; 7. Idle_Spin_Call 0x001520 and Get_CPS2_Inputs 0x001528         [MEASURED]
;
; Eight bytes apart, and the second is the frame-pacing reference clock this
; whole investigation calibrated against: exactly 1.00 firings per DRAWN frame.
; ----------------------------------------------------------------------------

0x001520  303c0020       move.w  #0x20, d0         ; Idle_Spin_Call
0x001524  7200           moveq   #0, d1
0x001526  4e75           rts

0x001528  0c80726a4baf   cmpi.l  #0x726A4BAF, d0   ; Get_CPS2_Inputs
0x00152E  323c807d       move.w  #0x807D, d1
0x001532  102d0096       move.b  0x96(a5), d0
0x001536  e148           lsl.w   #8, d0
0x001538  806d0030       or.w    0x30(a5), d0
0x00153C  33c000804122   move.w  d0, 0x804122.l    ; CPS2 input latch
0x001542  6a04           bpl.b   0x001548
0x001544  323c808e       move.w  #0x808E, d1
0x001548  33c100400002   move.w  d1, 0x400002.l


; ----------------------------------------------------------------------------
; 8. Interrupt entry, 0x00122C / 0x00127C                         [MEASURED]
; ----------------------------------------------------------------------------

0x00122C  13ed0094008040e1  move.b 0x94(a5), 0x8040E1.l   ; _LEVEL_2_AUTOVECTOR
0x001234  48e7fffe          movem.l d0-d7/a0-a6, -(a7)
0x001238  61000042          bsr.w  0x00127C                ; the vblank body
0x00123C  0c80726a4baf      cmpi.l #0x726A4BAF, d0
0x001242  4cdf7fff          movem.l (a7)+, d0-d7/a0-a6
0x001246  4e73              rte

0x00127C  4bf900ff8000   lea.l   0xFF8000.l, a5    ; VBlankHandler? -- and this
                                                   ; is where A5 gets its value,
                                                   ; which is why every A5
                                                   ; displacement in this file
                                                   ; is a global, not a player
0x001282  4eb90000177a   jsr     0x00177A.l
0x001288  33ed004000804102  move.w 0x40(a5), 0x804102.l   ; scroll registers out
0x001290  3b6d00180040      move.w 0x18(a5), 0x40(a5)     ; to the CPS2 hardware
0x001296  33ed004200804104  move.w 0x42(a5), 0x804104.l
0x00129E  3b6d001a0042      move.w 0x1a(a5), 0x42(a5)
