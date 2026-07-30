// 4. Frame gate / pacing
// Part of docs/game-loop/ -- see README.md for the index and conventions.
// Address comments are HARDWARE addresses. Confidence tags:
//   [ROM] decoded from instructions      [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================

// ---------------------------------------------------------------------------
// 4. Frame gate / pacing, 0x008EB2. NOT a renderer -- the "DrawFrame_
//    Rendering" / "eeprom_read" Ghidra labels here are both wrong. [ROM]
// ---------------------------------------------------------------------------
void frame_gate_and_raw_pad_read() {
    if (MAINLOOP_VBLANK_FLAG && !SKIP_NOW_FLAG) {   // vblank not yet happened, not skipping
        per_displayed_frame_counter();               // 0x002A9C, see below
        sleep_until_woken();                         // TRAP #3: wait for vblank;
        return;                                      // wake returns straight into MainGameLoop
    }
    // late, or this tick is a skip: do NOT wait -- read pads directly and
    // loop immediately, inside the SAME video frame.
    read_ports_directly_into(0xFF8058, 0xFF805C, 0xFF8060 /*...*/);  // 0x008ECC..8F3A
    reshift_0xFF8058_to_0xFF805A();     // own current/previous pair -- edge
                                         // detection still works on the extra tick
    // this duplicate reader is why Get_CPS2_Inputs measures 1.00/drawn-frame,
    // not 1.00/tick: skipped/late ticks get their pads here instead.
}
// 0x002A9C: gated on 0xFF8086; increments a 32-bit value held in TRIPLICATE
// at 0x661030/0x662030/0x663030 via MOVEP.L, then 0x002718 clamps all three
// to 0x127A3980. [OPEN] purpose -- battery-backed play-time/RTC counter is
// the obvious guess, NOT verified.
