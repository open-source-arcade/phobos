; ============================================================================
; WAKEUP / KNOCKDOWN RECOVERY -- commented disassembly
;
; Evidence for the wakeup half of the blocking timeline. Byte columns checked
; by `python3 tools/verify_dasm.py --check`.
;
; A6 = the player struct throughout.
; Confidence: [ROM] decoded   [ANNOTATION] Ghidra label   [OPEN] undetermined
; ============================================================================


; ----------------------------------------------------------------------------
; 1. Wake-Up Status, 0x024996 -- the state batch written on getting up  [ROM]
;
; Ghidra names this "Wake-Up Status". It writes a whole block of state at once,
; which makes it the single best place to read what wakeup actually IS.
; ----------------------------------------------------------------------------

0x024996  2d7c020202000004  move.l  #$02020200, 0x04(a6)
                                    ; ACTION_STATE := 0x02020200.
                                    ; NOTE THE VALUE. memory-map.lua records
                                    ; 0x02020400 as "currently hit". This is a
                                    ; DIFFERENT dword -- 0x0202_02_00 vs
                                    ; 0x0202_04_00 -- so wakeup is its own
                                    ; state, distinguishable from hitstun by
                                    ; the same field. [ROM]
0x02499E  0a2e0001005d      eori.b  #1, 0x5D(a6)      ; toggles a bit each wakeup
0x0249A4  1d7c00ff0038      move.b  #$FF, 0x38(a6)    ; AIR_STATE := 0xFF
                                                      ; (grounded sentinel, not 0)
0x0249AA  422e0190          clr.b   0x190(a6)         ; DARK_FORCE_ON_CRAB
0x0249AE  1d7c00030054      move.b  #3, 0x54(a6)
0x0249B4  1d7c0000005a      move.b  #0, 0x5A(a6)
0x0249BA  1d7c00300140      move.b  #$30, 0x140(a6)   ; *** 48 ticks ***
                                                      ; The only DURATION set
                                                      ; here, and 0x30 is a
                                                      ; suspiciously round 48.
                                                      ; Strong candidate for the
                                                      ; wakeup timer. NOT yet
                                                      ; confirmed to decrement --
                                                      ; it is absent from the
                                                      ; shared ladder at
                                                      ; 0x02246E. [OPEN]
0x0249C0  1d7c00010117      move.b  #1, 0x117(a6)
0x0249C6  422e011b          clr.b   0x11B(a6)
0x0249CA  422e0145          clr.b   0x145(a6)
0x0249CE  386e0032          movea.w 0x32(a6), a4      ; a4 = the opponent
0x0249D2  202c0010          move.l  0x10(a4), d0      ; reads their position --
                                                      ; wakeup faces you at them


; ----------------------------------------------------------------------------
; 2. check_is_reversal, 0x0290FE -- "Come out of hit-stun/Wake-Up"      [ROM]
;
; Decides whether the player is in a state a reversal can emerge from. Reads
; ACTION_STATE as a LONG first, then as a WORD, then filters on ACTION_SUB_STATE
; -- and every sub-state value it tests is already named in memory-map.lua,
; which is a useful independent confirmation of that table.
; ----------------------------------------------------------------------------

0x0290FE  0cae020204000004  cmpi.l  #$02020400, 0x04(a6)
                                    ; the HIT dword -- matches memory-map's
                                    ; "dword == 0x02020400 -> currently hit"
0x029106  6700006c          beq.w   0x029174          ; in hitstun -> its own path
0x02910A  0c6e02000004      cmpi.w  #$0200, 0x04(a6)
                                    ; "word == 0x0200 -> not actively hurt"
0x029110  6600005e          bne.w   0x029170
0x029114  0c2e000e0006      cmpi.b  #$0E, 0x06(a6)    ; ACTION_SUB_STATE special
0x02911A  67000054          beq.w   0x029170
0x02911E  0c2e00100006      cmpi.b  #$10, 0x06(a6)    ; ES
0x029124  6700004a          beq.w   0x029170
0x029128  0c2e00120006      cmpi.b  #$12, 0x06(a6)    ; EX
0x02912E  67000040          beq.w   0x029170
0x029132  0c2e00160006      cmpi.b  #$16, 0x06(a6)    ; dark force startup
0x029138  67000036          beq.w   0x029170

; So a reversal is refused while a special, ES, EX or dark-force startup is
; already running -- the four ACTION_SUB_STATE values memory-map.lua lists.


; ----------------------------------------------------------------------------
; 3. Per-character wakeup reversal states                       [ANNOTATION]
;
; Ghidra annotates one "Reversal State for Wake-Up" per character, so wakeup
; reversal behaviour is per-character code rather than one shared rule --
; the same shape as the proximity dispatch:
;
;   Bulleta  0x02DEF6    Demitri  0x0310E8    Gallon   0x033508
;   Victor   0x035AD2    Morrigan 0x039178
;   ...and 0x024F0A, annotated for Zabel, Anakaris, Aulbath, Sasquatch and
;      DF Bee together -- a SHARED entry for five characters, so the mapping
;      is not one-per-character throughout. [OPEN]
;
; Not decoded here. Recorded so the next reader starts from the list rather
; than from a search.
