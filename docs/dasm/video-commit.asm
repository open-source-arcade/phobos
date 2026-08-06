; VSAV per-frame video register COMMIT -- 0x001288, 0x001372, 0x00161A, 0x001762
;
; WHAT THIS IS, AND WHY IT MATTERS
; -------------------------------
; docs/dasm/video-init.asm decodes where the video registers are SET UP, once,
; at boot, and docs/cps2-hardware-registers.md's section 3 marked "does the
; per-frame writer keep the work-RAM shadow in step?" as [OPEN] and listed
; "the per-frame video register writer" as its first unchased lead. This is
; that writer. It also answers two other [OPEN]s from the same doc: what reads
; 0xFF8154 and 0xFF8156, and what 0xFF803A / 0xFF803C / 0xFF803E are.
;
; The shape is a DOUBLE BUFFER, and that is the finding. Once per frame the
; game pushes LAST frame's staged word to the hardware and latches THIS
; frame's working value into the staged slot, in adjacent instructions:
;
;     move.w  0x40(a5), 0x00804102      ; hardware <- staged
;     move.w  0x18(a5), 0x40(a5)        ; staged   <- working
;
; So there are THREE copies of every scroll value, not the two the init
; listing implied:
;
;     0xFF8018..0xFF802E   the game's own working / LOGICAL camera
;     0xFF8040..0xFF8056   STAGED -- hardware form, one frame behind
;     CPS-A via 0x804100   what the current frame is actually drawn from
;
; A screenshot shows the STAGED values. Correlating a captured frame against
; the logical camera is off by a frame AND by the conversion in block 3.
;
; HOW THESE FOUR BLOCKS WERE FOUND
; --------------------------------
; A discriminated scan of the true image below 0x100000 for `move.<sz> <ea>,
; abs.l` whose destination lands in 0x800000-0x807FFF (per WORKFLOW.md
; section 4). 74 sites, all real. video-init.asm's own scan missed these
; because it only whitelisted opcodes where the abs.l is the FIRST extension
; word; every site here is `move.w (d16,A5), abs.l` (opcode 0x33ED), where the
; displacement comes first. Widening the whitelist is what turned 20 sites
; into 74.
;
; NEGATIVE RESULTS, so nobody re-runs them:
;   * ZERO `movea.l #imm32,An` and ZERO `lea abs.l,An` anywhere in the low
;     megabyte target the 0x800000-0x807FFF window. Every register access in
;     this game is a direct absolute-long move; there is no pointer-walking
;     path to find.
;   * The ONLY writes to CPS-B 0x66 (layer control) in the whole low megabyte
;     are the two init sites (0x0009FC, 0x000BE0) and the four commit sites
;     below. Nothing else programs it directly. The ~190 sites that CHANGE the
;     layer configuration all write the work-RAM shadow 0xFF8032 instead.
;
; CONFIDENCE
; ----------
; [ROM]        every line -- byte columns are read from the true (decrypted)
;              image and checked by tools/verify_dasm.py --check.
; [ANNOTATION] 0x001372 carries Ghidra's hedged `PostVBlankYScrollHandler?`;
;              0xFF8096 is the Mizuumi map's "Monitor Y-Axis flip", which
;              memory-map.lua also holds as TestMenu.Y_FLIP (legal bytes
;              0x00 / 0x80, EORI.B #$80 @0x00FC78).
; [OPEN]       WHICH of the two layer-control sources is live in a match --
;              see note [P], the polarity problem. 0xFF80EA's meaning.
;
;
; ---------------------------------------------------------------------------
; BLOCK 1 -- the frame commit. 0x001288..0x0012F6.
; Reached from the routine that immediately afterwards calls Get_CPS2_Inputs
; (0x001528), i.e. this runs at the top of a frame.
; ---------------------------------------------------------------------------
;
0x001288  33ed004000804102 move.w  0x40(a5), $00804102     ; CPS-A 0x02 SCROLL1 base <- STAGED
0x001290  3b6d00180040     move.w  0x18(a5), 0x40(a5)      ; staged <- working (0xFF8018)
0x001296  33ed004200804104 move.w  0x42(a5), $00804104     ; CPS-A 0x04 SCROLL2 base <- STAGED
0x00129E  3b6d001a0042     move.w  0x1a(a5), 0x42(a5)      ; staged <- working (0xFF801A)
0x0012A4  33ed004400804106 move.w  0x44(a5), $00804106     ; CPS-A 0x06 SCROLL3 base <- STAGED
0x0012AC  3b6d001c0044     move.w  0x1c(a5), 0x44(a5)      ; staged <- working (0xFF801C)
0x0012B2  33ed004600804108 move.w  0x46(a5), $00804108     ; CPS-A 0x08 OTHER base <- STAGED
0x0012BA  3b6d001e0046     move.w  0x1e(a5), 0x46(a5)      ; staged <- working (0xFF801E)

0x0012C0  33ed003600400000 move.w  0x36(a5), $00400000     ; OBJ RAM base   <- 0xFF8036
0x0012C8  33ed003a00400004 move.w  0x3a(a5), $00400004     ; LAYER-vs-SPRITE PRIORITY <- 0xFF803A  -- note [A]
0x0012D0  33ed003c00400008 move.w  0x3c(a5), $00400008     ; global sprite X offset  <- 0xFF803C  -- note [B]
0x0012D8  33ed003e0040000a move.w  0x3e(a5), $0040000A     ; global sprite Y offset  <- 0xFF803E  -- note [B]

0x0012E0  33ed00e40080414e move.w  0xe4(a5), $0080414E     ; 0x4E raster-IRQ control <- 0xFF80E4
0x0012E8  33ed00e600804150 move.w  0xe6(a5), $00804150     ; 0x50 IRQ scanline A     <- 0xFF80E6
0x0012F0  33ed00e800804152 move.w  0xe8(a5), $00804152     ; 0x52 IRQ scanline B     <- 0xFF80E8

;
; The 0x400000 block is NOT double buffered -- 0x36/0x3A/0x3C/0x3E go straight
; out. 0xFF8038 (0x400002) is written at init and never committed; still [OPEN].
;
;
; ---------------------------------------------------------------------------
; BLOCK 2 -- layer control + SCROLL2 Y, the short path. 0x001372..0x0013A6.
; Ghidra: PostVBlankYScrollHandler?
; ---------------------------------------------------------------------------
;
0x001372  4a2d0096         tst.b   0x96(a5)                ; 0xFF8096 = monitor Y-axis flip
0x001376  6618             bne.b   0x1390                  ; flip SET -> use 0xFF8032 -- note [P]

;   ... flip CLEAR: the ALT copies
0x001378  33ed015600804166 move.w  0x156(a5), $00804166    ; CPS-B 0x66 LAYER CONTROL <- 0xFF8156
0x001380  303c0300         move.w  #$0300, d0
0x001384  906d0154         sub.w   0x154(a5), d0           ; d0 = 0x300 - 0xFF8154
0x001388  33c000804112     move.w  d0, $00804112           ; CPS-A 0x12 SCROLL2 Y
0x00138E  4e75             rts

;   ... flip SET: the primary copies
0x001390  33ed003200804166 move.w  0x32(a5), $00804166     ; CPS-B 0x66 LAYER CONTROL <- 0xFF8032
0x001398  303c0300         move.w  #$0300, d0
0x00139C  906d0028         sub.w   0x28(a5), d0            ; d0 = 0x300 - 0xFF8028 (SCROLL2 Y)
0x0013A0  33c000804112     move.w  d0, $00804112           ; CPS-A 0x12 SCROLL2 Y
0x0013A6  4e75             rts

;
; THIS IS WHAT 0xFF8154 AND 0xFF8156 ARE. video-init.asm recorded both as
; "second copy, [OPEN] which consumer". They are the MONITOR-Y-FLIP variants
; of SCROLL2 Y and LAYER CONTROL: the two arms above are the same two writes
; against two different source words.
;
;
; ---------------------------------------------------------------------------
; BLOCK 3 -- the full scroll commit, with the staged latch. 0x00161A..0x0016B8.
; Same flip decision, then every scroll axis: push the staged word, then
; recompute it from the logical one.
; ---------------------------------------------------------------------------
;
0x00161A  102d0096         move.b  0x96(a5), d0            ; monitor Y-axis flip
0x00161E  c02d00ea         and.b   0xea(a5), d0            ; & 0xFF80EA  [OPEN] what this gates
0x001622  66000096         bne.w   0x16ba                  ; -> the ALT arm  -- note [P]

0x001626  33ed003200804166 move.w  0x32(a5), $00804166     ; CPS-B 0x66 LAYER CONTROL <- 0xFF8032
0x00162E  7240             moveq   #$40, d1                ; the X bias, used four times below

0x001630  33ed004a0080410c move.w  0x4a(a5), $0080410C     ; CPS-A 0x0C SCROLL1 X <- STAGED
0x001638  302d0022         move.w  0x22(a5), d0            ;   d0 = logical SCROLL1 X (0xFF8022)
0x00163C  9041             sub.w   d1, d0                  ;   - 0x40
0x00163E  3b40004a         move.w  d0, 0x4a(a5)            ;   -> staged 0xFF804A

0x001642  33ed004e00804110 move.w  0x4e(a5), $00804110     ; CPS-A 0x10 SCROLL2 X <- STAGED
0x00164A  302d0026         move.w  0x26(a5), d0            ;   d0 = logical SCROLL2 X (0xFF8026)
0x00164E  04400100         subi.w  #$0100, d0              ;   - 0x100
0x001652  3b40004e         move.w  d0, 0x4e(a5)            ;   -> staged 0xFF804E

0x001656  33ed005200804114 move.w  0x52(a5), $00804114     ; CPS-A 0x14 SCROLL3 X <- STAGED
0x00165E  302d002a         move.w  0x2a(a5), d0            ;   d0 = logical SCROLL3 X (0xFF802A)
0x001662  9041             sub.w   d1, d0                  ;   - 0x40
0x001664  3b400052         move.w  d0, 0x52(a5)            ;   -> staged 0xFF8052

0x001668  33ed004c0080410e move.w  0x4c(a5), $0080410E     ; CPS-A 0x0E SCROLL1 Y <- STAGED
0x001670  303c0100         move.w  #$0100, d0
0x001674  906d0024         sub.w   0x24(a5), d0            ;   d0 = 0x100 - logical SCROLL1 Y
0x001678  3b40004c         move.w  d0, 0x4c(a5)            ;   -> staged 0xFF804C

0x00167C  33ed005000804112 move.w  0x50(a5), $00804112     ; CPS-A 0x12 SCROLL2 Y <- STAGED
0x001684  303c0300         move.w  #$0300, d0
0x001688  906d0028         sub.w   0x28(a5), d0            ;   d0 = 0x300 - logical SCROLL2 Y
0x00168C  3b400050         move.w  d0, 0x50(a5)            ;   -> staged 0xFF8050

0x001690  33ed005400804116 move.w  0x54(a5), $00804116     ; CPS-A 0x16 SCROLL3 Y <- STAGED
0x001698  303c0700         move.w  #$0700, d0
0x00169C  906d002c         sub.w   0x2c(a5), d0            ;   d0 = 0x700 - logical SCROLL3 Y
0x0016A0  3b400054         move.w  d0, 0x54(a5)            ;   -> staged 0xFF8054

0x0016A4  33ed005600804120 move.w  0x56(a5), $00804120     ; CPS-A 0x20 ROWSCROLL offset <- STAGED
0x0016AC  303c0300         move.w  #$0300, d0
0x0016B0  906d002e         sub.w   0x2e(a5), d0            ;   d0 = 0x300 - logical ROWSCROLL
0x0016B4  3b400056         move.w  d0, 0x56(a5)            ;   -> staged 0xFF8056
0x0016B8  4e75             rts

0x0016BA  33ed015600804166 move.w  0x156(a5), $00804166    ; the ALT arm opens the same way,
;                                                         ; from 0xFF8156 instead. Its scroll
;                                                         ; math mirrors the above with the Y
;                                                         ; terms flipped; not transcribed here.

;
; X IS logical-minus-k AND Y IS k-minus-logical. Both directions appear in the
; same block, four instructions apart. Reading one and generalising gives a
; camera that tracks correctly on one axis and mirrors on the other, which
; looks like a bug in whatever consumes it rather than in the decode.
;
;
; ---------------------------------------------------------------------------
; BLOCK 4 -- palette commit. 0x001762..0x001778.
; ---------------------------------------------------------------------------
;
0x001762  33ed003400804170 move.w  0x34(a5), $00804170     ; CPS-B 0x70 PALETTE CONTROL <- 0xFF8034
0x00176A  33ed00480080410a move.w  0x48(a5), $0080410A     ; CPS-A 0x0A PALETTE base <- STAGED
0x001772  3b6d00200048     move.w  0x20(a5), 0x48(a5)      ; staged <- working (0xFF8020)
0x001778  4e75             rts

;
; ---------------------------------------------------------------------------
; NOTES
; ---------------------------------------------------------------------------
;
; [A] 0xFF803A -> 0x400004, the layer-vs-sprite priority word. FBNeo reads it
;     as (CpsSaveFrg[4] << 8) | CpsSaveFrg[5] and splits it into three 3-bit
;     thresholds (cps_draw.cpp:340). The ~190 sites that write the layer-
;     control shadow write this in the very next instruction, always as a
;     matched pair -- 0x1B0E/0x2461 is the common one, with 0x1E0E/0x4261,
;     0x2D0E/0x4621, 0x270E/0x2641 and 0x360E/0x6241 as the alternatives.
;
;     CONFLICTING CLAIMANT. The Mizuumi RAM map has 0xFF803A as "Standing
;     Height mirror - used for air-throw elevation checks", imported into the
;     annotations as `wiki_standing_height_mirror_used_for_air_throw_e`. That
;     cannot be what this instruction pushes to a video register. Either the
;     wiki name is wrong or the word is reused across phases; both claimants
;     are recorded in memory-map.lua rather than one being picked.
;
; [B] 0xFF803C / 0xFF803E -> 0x400008 / 0x40000A, the GLOBAL SPRITE X and Y
;     OFFSETS (FBNeo's pof->nShiftX / nShiftY, cps_obj.cpp:236-239; init
;     values 0x40 / 0x10). The Mizuumi map calls 0xFF803D "HUD Location" and
;     0xFF803F "HUD Origin" -- those are the LOW BYTES of these two words.
;     They do move the HUD, because the HUD is drawn as sprites, but they
;     move EVERY sprite including the fighters. Anything converting objtap
;     list coordinates to screen coordinates should read these live rather
;     than the init constants.
;
; [P] THE POLARITY PROBLEM, and why it does not have to be solved.
;     Block 2 branches to the 0xFF8032 arm when 0xFF8096 is NON-zero.
;     Block 3 branches to the 0xFF8156 arm when (0xFF8096 & 0xFF80EA) is
;     NON-zero. Same flag, opposite conclusions, and 0xFF80EA is `clr.b` at
;     init with no other decoded writer. So which shadow word is live in a
;     given frame is [OPEN] and is NOT settled by this listing.
;
;     scripts/state/video/layers.lua writes BOTH words rather than betting on
;     a reading. That costs one extra word write and makes the ambiguity
;     irrelevant, which is cheaper than being wrong about it.
;
; [S] SPRITES HAVE NO ENABLE BIT anywhere in this register file.
;     Cps2Layers() sets nDrawMask = 1 before it consults the layer-control
;     word; only the three scroll bits come from LayerCont. The object plane
;     can only be masked emulator-side, via nBurnLayer bit 0, which this build
;     does not expose to Lua.
