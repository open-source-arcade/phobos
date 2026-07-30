; ============================================================================
; MAIN GAME LOOP -- commented disassembly
;
; Evidence behind docs/game-loop/02-main-loop.c and 04-frame-gate.c. Byte
; columns are checked by `python3 tools/verify_dasm.py --check`.
;
; A5 = 0xFF8000 (global RAM base), set in the vblank handler -- see
; scheduler.asm block 8. Every A5 displacement here is a SYSTEM address.
;
; Confidence: [ROM] decoded   [MEASURED] observed live   [OPEN] undetermined
; ============================================================================


; ----------------------------------------------------------------------------
; 1. MainGameLoop, 0x008E0C -- the whole spine, nine instructions [MEASURED]
;
; This is the entire per-frame loop. Everything else in the game hangs off
; these calls.
; ----------------------------------------------------------------------------

0x008E0C  50ed0084       st.b    0x84(a5)          ; frame-skip POSSIBLE flag
                                                   ; (in-match only) := true
0x008E10  522d0081       addq.b  #1, 0x81(a5)      ; LOGICAL_FRAME_COUNTER++
                                                   ; -- ticks even when the
                                                   ; frame is never drawn
0x008E14  611c           bsr.b   0x008E32          ; FrameSkip_Confirmation
0x008E16  4eb900014e52   jsr     0x014E52.l
0x008E1C  4eb900091564   jsr     0x091564.l
0x008E22  61000118       bsr.w   0x008F3C          ; game-mode dispatch
0x008E26  4eb9000014b2   jsr     0x0014B2.l
0x008E2C  61000084       bsr.w   0x008EB2          ; DrawFrame_Rendering
0x008E30  60da           bra.b   0x008E0C          ; forever


; ----------------------------------------------------------------------------
; 2. FrameSkip_Confirmation, 0x008E32                             [MEASURED]
;
; Decides whether THIS tick is computed-and-drawn or computed-and-discarded.
; This is the routine scripts/state/frameskip.lua predicts, and the reason a
; probe hooked to emu.registerbefore is structurally blind to some ticks.
;
; *** 0x008E5E IS THE TRAP CLAUDE.md WARNS ABOUT. *** Its Ghidra comment says
; "% 31". The instruction is ANDI.W #$001F -- mod 32. Assuming 31 gives
; 8/31 = 0.258 for a rate that is really 8/32 = 0.250, and cost an afternoon.
; Prefer the instruction over the annotation prose, always.
; ----------------------------------------------------------------------------

0x008E32  422d0134       clr.b   0x134(a5)         ; "previous frame skipped" := 0
0x008E36  4a2d0118       tst.b   0x118(a5)
0x008E3A  670a           beq.b   0x008E46
0x008E3C  50ed0134       st.b    0x134(a5)         ; it WAS skipped -> latch it
0x008E40  422d0118       clr.b   0x118(a5)         ; and consume the request
0x008E44  6024           bra.b   0x008E6A
0x008E46  4a2d012d       tst.b   0x12d(a5)         ; 0x12D -- "In-Match, No
                                                   ; Active Battle Indicator";
                                                   ; the round-start freeze gate
0x008E4A  671e           beq.b   0x008E6A
0x008E4C  102d0116       move.b  0x116(a5), d0     ; configured turbo level
0x008E50  0240000f       andi.w  #0x000F, d0       ; 0..15
0x008E54  e548           lsl.w   #2, d0            ; *4 -> longword index
0x008E56  203b0014       move.l  0x008E6C(pc,d0.w), d0
                                                   ; d0 = that level's skip MASK
0x008E5A  122d0081       move.b  0x81(a5), d1      ; LOGICAL_FRAME_COUNTER
0x008E5E  0241001f       andi.w  #0x001F, d1       ; *** MOD 32, not 31 ***


; ----------------------------------------------------------------------------
; 3. DrawFrame_Rendering, 0x008EB2 -- NOT a renderer               [MEASURED]
;
; The name is Ghidra's and it misleads. This is the frame GATE: if the frame is
; to be skipped it returns immediately; otherwise it sleeps the task until the
; next vblank via TRAP #3. The actual drawing is the sprite-list build in
; step 13, elsewhere.
; ----------------------------------------------------------------------------

0x008EB2  4a2d0084       tst.b   0x84(a5)          ; frame-skip possible?
0x008EB6  6714           beq.b   0x008ECC          ; no -> go do the real work
0x008EB8  4a2d0118       tst.b   0x118(a5)         ; a skip actually requested?
0x008EBC  660e           bne.b   0x008ECC
0x008EBE  4eb900002a9c   jsr     0x002A9C.l
0x008EC4  7001           moveq   #1, d0
0x008EC6  4ef900001416   jmp     0x001416.l        ; Sleep_Until_Woken (TRAP #3)
                                                   ; -- THE per-frame yield.
                                                   ; This is the 2.00/tick
                                                   ; TRAP #3 traffic measured in
                                                   ; scheduler.asm block 4.
0x008ECC  123900804020   move.b  0x804020.l, d1    ; read a hardware register
0x008ED2  4601           not.b   d1
0x008ED4  1b410060       move.b  d1, 0x60(a5)
0x008ED8  3b6d0058005a   move.w  0x58(a5), 0x5a(a5)
0x008EDE  3b6d005c005e   move.w  0x5c(a5), 0x5e(a5)


; ----------------------------------------------------------------------------
; 4. 0x0014B2 -- the unnamed step 7 of MainGameLoop                     [ROM]
;
; No annotation, no name. Recorded because the loop calls it every tick and
; "unnamed" is not the same as "unimportant" -- it is currently the least
; understood link in the spine. [OPEN]
; ----------------------------------------------------------------------------

0x0014B2  102d006b       move.b  0x6b(a5), d0      ; saved, restored at 0x0014C0
0x0014B6  4a2d009c       tst.b   0x9c(a5)
0x0014BA  660a           bne.b   0x0014C6          ; gated on 0x9C -- when set,
                                                   ; both subroutines are skipped
0x0014BC  6112           bsr.b   0x0014D0
0x0014BE  612a           bsr.b   0x0014EA
0x0014C0  1b40006b       move.b  d0, 0x6b(a5)
0x0014C4  4e75           rts
