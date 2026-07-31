; VSAV video hardware init -- 0x000B84..0x000CB0
;
; WHAT THIS BLOCK IS
; ------------------
; The one place VSAV programs the CPS video hardware from scratch: every CPS-A
; and CPS-B register, the CPS2-only 0x400000 block, and then a full SHADOW COPY
; of all of it into work RAM at 0xFF8018.. -- see the table in
; docs/cps2-hardware-registers.md, which this listing is the evidence for.
;
; It is the direct analogue of hardwareInit() in the CPS-1 SDK
; (~/dev/anita/ccps/cmd/ccps/hwAssets/m68k/main.c), which is how it was found:
; that file sets the same registers in nearly the same order.
;
; WHY IT WAS HARD TO FIND, AND THE TRAP THAT ALMOST WON
; -----------------------------------------------------
; Two dead ends, both of which returned plausible output rather than an error:
;
; 1. VSAV never names the register file at its documented base. A scan of all
;    4 MB for a longword in 0x800100-0x8001FF found 94 byte matches and ZERO
;    real ones -- every hit was an operand fragment. `move.b #0x80, 0x18a(a6)`
;    encodes as 1d7c 0080 018a, which contains the bytes "00 80 01 8a". The
;    discriminator that settles it is mechanical: require the PRECEDING word to
;    be an opcode that actually uses absolute-long addressing. 0 of 94 survive.
;
; 2. The registers are reached through the 0x804000 MIRROR, not 0x800100.
;    FBNeo decodes the whole 0x800000-0x807FFF window with
;    (a & 0xFF8000) == 0x800000 -> CpsWritePort(a & 0x1FF, d)
;    (fbneo-rr/src/burn/drv/capcom/cps_rw.cpp:441), so 0x804166 IS CPS-B
;    register 0x66. Searching for the canonical address finds nothing.
;    Re-running the same discriminated scan over the full 0x800000-0x807FFF
;    window returns 20 sites -- and they are all real.
;
; This is also why the register file is absent from the Ghidra annotations: a
; search of all 16,466 entries in fbneo-rr/annotations/vsavj-hw.json for the
; register addresses returns 2 hits, neither about the register file.
;
; NEGATIVE RESULT: 0x000B84 has NO xrefs -- no absolute jsr/jmp anywhere in the
; 4 MB image, and jump_tables.py --find reports no pattern-1 or pattern-2 entry
; either. Per WORKFLOW.md section 4b that is normal, not a dead end; the bytes
; immediately above (0x000B40-0x000B7C) are a table of `lea (6,pc),aN / bra.w`
; trampolines. Do not re-run that search.
;
; CONFIDENCE
; ----------
; [ROM]        every line below -- byte columns are GENERATED from the true
;              image, not transcribed, and the generator asserts the block is
;              contiguous (no gaps, no overlaps) across 0x000B84-0x000CB0.
; [ANNOTATION] nothing here; the annotations do not cover this block.
; [OPEN]       the entry point, D0's value at 0x000BBA (note [D]), 0x400002,
;              0xFF8154 / 0xFF8156 / 0xFF80EA.
;
0x000B84  4bf900ff8000     lea     $00FF8000, a5          ; A5 := SYSTEM_BASE for the rest of the routine

0x000B8A  33fc900000804100 move.w  #$9000, $00804100      ; CPS-A 0x00 OBJ base       -> 0x900000  (vestigial on CPS2)
0x000B92  33fc900000804102 move.w  #$9000, $00804102      ; CPS-A 0x02 SCROLL1 base   -> 0x900000
0x000B9A  33fc908000804104 move.w  #$9080, $00804104      ; CPS-A 0x04 SCROLL2 base   -> 0x908000
0x000BA2  33fc904000804106 move.w  #$9040, $00804106      ; CPS-A 0x06 SCROLL3 base   -> 0x904000
0x000BAA  33fc90e000804108 move.w  #$90E0, $00804108      ; CPS-A 0x08 OTHER base     -> 0x90E000  (rowscroll table -- note [E])
0x000BB2  33fc90c00080410a move.w  #$90C0, $0080410A      ; CPS-A 0x0A PALETTE base   -> 0x90C000

0x000BBA  33c000804110     move.w  d0, $00804110          ; CPS-A 0x10 SCROLL2 X <- D0   (D0 not bounded here -- see [D])
0x000BC0  33c000804112     move.w  d0, $00804112          ; CPS-A 0x12 SCROLL2 Y <- D0
0x000BC6  33c000804114     move.w  d0, $00804114          ; CPS-A 0x14 SCROLL3 X <- D0
0x000BCC  33c000804116     move.w  d0, $00804116          ; CPS-A 0x16 SCROLL3 Y <- D0
0x000BD2  33c000804120     move.w  d0, $00804120          ; CPS-A 0x20 ROWSCROLL offset <- D0
0x000BD8  33fc000f00804122 move.w  #$000F, $00804122      ; CPS-A 0x22 VIDEOCONTROL (bit0 = rowscroll enable)

0x000BE0  33fc1b0200804166 move.w  #$1B02, $00804166      ; CPS-B 0x66 LAYER CONTROL  -- see note [B] below
0x000BE8  33fc003f00804170 move.w  #$003F, $00804170      ; CPS-B 0x70 PALETTE CONTROL := all 6 pages

0x000BF0  33fc02000080414e move.w  #$0200, $0080414E      ; 0x4E raster-IRQ control
0x000BF8  33fc010600804150 move.w  #$0106, $00804150      ; 0x50 IRQ scanline A := 262
0x000C00  33fc010600804152 move.w  #$0106, $00804152      ; 0x52 IRQ scanline B := 262

0x000C08  33fc708000400000 move.w  #$7080, $00400000      ; CPS2-only block: OBJ RAM base -> 0x708000
0x000C10  33fc807d00400002 move.w  #$807D, $00400002      ; 0x400002  [OPEN] not decoded
0x000C18  33fc246100400004 move.w  #$2461, $00400004      ; 0x400004 layer-vs-sprite priority -- note [C]
0x000C20  33fc004000400008 move.w  #$0040, $00400008      ; 0x400008 global sprite X offset = 0x40
0x000C28  33fc00100040000a move.w  #$0010, $0040000A      ; 0x40000A global sprite Y offset = 0x10

0x000C30  3b7c90000018     move.w  #$9000, 0x18(a5)       ; shadow 0xFF8018 <- SCROLL1 base
0x000C36  3b7c9080001a     move.w  #$9080, 0x1A(a5)       ; shadow 0xFF801A <- SCROLL2 base
0x000C3C  3b7c9040001c     move.w  #$9040, 0x1C(a5)       ; shadow 0xFF801C <- SCROLL3 base
0x000C42  3b7c90e0001e     move.w  #$90E0, 0x1E(a5)       ; shadow 0xFF801E <- OTHER base
0x000C48  3b7c90c00020     move.w  #$90C0, 0x20(a5)       ; shadow 0xFF8020 <- PALETTE base
0x000C4E  2b7c0090c00000d0 move.l  #$0090C000, 0xD0(a5)   ; shadow 0xFF80D0 <- palette RAM pointer, LONGWORD

0x000C56  3b400022         move.w  d0, 0x22(a5)           ; shadow 0xFF8022 <- SCROLL1 X
0x000C5A  3b400024         move.w  d0, 0x24(a5)           ; shadow 0xFF8024 <- SCROLL1 Y
0x000C5E  3b400026         move.w  d0, 0x26(a5)           ; shadow 0xFF8026 <- SCROLL2 X
0x000C62  3b400028         move.w  d0, 0x28(a5)           ; shadow 0xFF8028 <- SCROLL2 Y
0x000C66  3b40002a         move.w  d0, 0x2A(a5)           ; shadow 0xFF802A <- SCROLL3 X
0x000C6A  3b40002c         move.w  d0, 0x2C(a5)           ; shadow 0xFF802C <- SCROLL3 Y
0x000C6E  3b400154         move.w  d0, 0x154(a5)          ; 0xFF8154 -- second copy, [OPEN] which consumer
0x000C72  3b40002e         move.w  d0, 0x2E(a5)           ; shadow 0xFF802E <- ROWSCROLL offset
0x000C76  3b7c000f0030     move.w  #$000F, 0x30(a5)       ; shadow 0xFF8030 <- VIDEOCONTROL
0x000C7C  3b7c1b020032     move.w  #$1B02, 0x32(a5)       ; shadow 0xFF8032 <- LAYER CONTROL
0x000C82  3b7c1b020156     move.w  #$1B02, 0x156(a5)      ; 0xFF8156 -- second copy of layer control
0x000C88  3b7c003f0034     move.w  #$003F, 0x34(a5)       ; shadow 0xFF8034 <- PALETTE CONTROL
0x000C8E  422d00ea         clr.b   0xEA(a5)               ; 0xFF80EA := 0  [OPEN] purpose
0x000C92  3b7c020000e4     move.w  #$0200, 0xE4(a5)       ; shadow 0xFF80E4 <- raster-IRQ control (0x4E)
0x000C98  3b7c010600e6     move.w  #$0106, 0xE6(a5)       ; shadow 0xFF80E6 <- IRQ scanline A (0x50)
0x000C9E  3b7c010600e8     move.w  #$0106, 0xE8(a5)       ; shadow 0xFF80E8 <- IRQ scanline B (0x52)
0x000CA4  3b7c70800036     move.w  #$7080, 0x36(a5)       ; shadow 0xFF8036 <- 0x400000 OBJ RAM base
0x000CAA  3b7c807d0038     move.w  #$807D, 0x38(a5)       ; shadow 0xFF8038 <- 0x400002


; ---------------------------------------------------------------------------
; NOTES
; ---------------------------------------------------------------------------
;
; [A] The 0x804000 mirror. Every store above targets 0x8041xx / 0x8040xx.
;     Mask with 0x1FF to get the port index, then subtract 0x100 to get the
;     CPS-A/CPS-B byte offset that ccps/gfx/cps/cpsa.h and cpsb.h document:
;         0x804166 & 0x1FF = 0x166 -> CpsReg[0x66]   (CPS-B layer control)
;         0x804110 & 0x1FF = 0x110 -> CpsReg[0x10]   (CPS-A scroll2 X)
;     CPS-A occupies CpsReg 0x00-0x3F, CPS-B 0x40-0x7F. ccps indexes CPS-B from
;     its own base 0x800140, so every ccps CPS-B offset is 0x40 lower than the
;     CpsReg index used here and by FBNeo.
;
; [B] Layer control, 0x1B02, decoded per fbneo-rr cps_draw.cpp:324-337
;     (the shared Cps2Layers path):
;         bits 6-7   = 0 -> bottom layer is OBJ (sprites)
;         bits 8-9   = 3 -> then SCROLL3
;         bits 10-11 = 2 -> then SCROLL2
;         bits 12-13 = 1 -> SCROLL1 on top
;         enable bits (CpsLayEn[] from CPS_B_21_DEF): 0x02 SCROLL1 = SET,
;         0x04 SCROLL2 = clear, 0x08 SCROLL3 = clear.
;     So this is a BOOT state with only scroll1 enabled, not the in-match
;     configuration. Do not quote 0x1B02 as "VSAV's layer order" -- it is the
;     order at init; the per-frame writer may change it.
;
; [C] 0x400004 = 0x2461, layer-vs-sprite priority, read at cps_draw.cpp:340 as
;     (CpsSaveFrg[nSlice][4] << 8) | CpsSaveFrg[nSlice][5]:
;         Prio[3] = (0x2461 >> 12) & 7 = 2
;         Prio[2] = (0x2461 >>  8) & 7 = 4
;         Prio[1] = (0x2461 >>  4) & 7 = 6
;         Prio[0] = 0 (hardcoded)
;     A layer whose Prio >= a sprite's 3-bit level draws over that sprite.
;
; [D] D0 is NOT bounded by this listing. The five `move.w d0, ...` stores are
;     almost certainly zeroing scroll, but nothing here proves D0 == 0 and the
;     routine has no reachable entry to read backwards from. Treat the VALUES
;     as unknown; the register-to-address mapping is what this block
;     establishes and that does not depend on D0.
;
; [E] The rowscroll table lives in "other" video RAM, at CpsReg[0x08] << 8 =
;     0x90E000, masked to 0xFFF800 and 0x800 bytes long
;     (cps_draw.cpp:137-143). FBNeo's comment on the mask at line 141 is
;     literally "Vampire - Row scroll effect in VS screen background", so this
;     path is exercised by this game.
;
; [F] The 0x40 / 0x10 written to 0x400008 / 0x40000A are the global sprite
;     offsets. FBNeo reads them as CpsSaveFrg[0][0x9] and [0xB] and applies
;     them as pof->nShiftX / nShiftY (cps_obj.cpp:236-239); the CPS1 defaults
;     in the same function are the same -0x40 / -0x10. DrawScroll2Init adds the
;     identical 0x40 / 0x10 to the scroll coordinates (cps_draw.cpp:114,121).
;     Anything converting objtap sprite-list coordinates to screen coordinates
;     needs this pair.
