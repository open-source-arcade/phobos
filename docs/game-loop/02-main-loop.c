// 2. The spine: MainGameLoop
// Part of docs/game-loop/ -- see README.md for the index and conventions.
// Address comments are HARDWARE addresses. Confidence tags:
//   [ROM] decoded from instructions      [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================

// ---------------------------------------------------------------------------
// 2. The spine: MainGameLoop, 0x008E0C. This is the WHOLE loop. [ROM]
//    A5 == 0xFF8000 fixed for the game's lifetime; every field below is an
//    offset off A5 unless stated otherwise.
// ---------------------------------------------------------------------------
void MainGameLoop() {                              // 0x008E0C
    for (;;) {
        MAINLOOP_VBLANK_FLAG = 0xFF;               // +0x84 "frame-skip possible"
        LOGIC_TICK_COUNTER++;                      // +0x81
        frameskip_decision();                      // 1  0x008E32   (below)
        BufferInput();                             // 2  0x014E52   (below)
        single_object_at_0xFF8180();                // 3  0x091564   [OPEN] what this is
        game_mode_dispatch();                       // 4  0x008F3C   (below)
        credit_coin_flags();                        // 5  0x0014B2
        frame_gate_and_raw_pad_read();               // 6  0x008EB2   (below)
    }
    // note what is NOT here: no rendering, no animation pass, no collision
    // pass -- all of that is inside step 4.
}

// 0x008E32 -- frameskip decision. [ROM]
void frameskip_decision() {
    PREV_TICK_SKIPPED = 0;                     // +0x134
    if (SKIP_NOW_FLAG) {                       // +0x118, set LAST tick
        PREV_TICK_SKIPPED = 0xFF;
        SKIP_NOW_FLAG = 0;                     // consume it
        return;                                // do NOT decide again this tick
    }
    if (!IN_ACTIVE_BATTLE) return;             // +0x12D
    int speed = GAME_SPEED & 0xF;              // +0x116
    uint32_t pattern = SKIP_PATTERN_TABLE[speed];  // 16-longword table @ 0x8E6C
    int bit = LOGIC_TICK_COUNTER & 0x1F;       // +0x81 mod 32 (NOT mod 31 -- ANDI.W #$1F)
    if (pattern & (1 << bit))
        SKIP_NOW_FLAG = 0xFF;                  // skip THIS tick
}
// 0xFF8118 has exactly 6 readers in the whole image: 0x8E36, 0x8EB8, 0x154CC,
// 0x1ABC8, 0x06282A, 0x0825B8.

// 0x001528 -- Get_CPS2_Inputs. Called from EXACTLY ONE site: inside IRQ2.
// [ROM] Reads live at 1.00 firings per DRAWN frame, never per tick.
void Get_CPS2_Inputs() {
    P1_BUTTONS   = read_port(0x804001);   P1_DIRECTIONS = read_port(0x804011);  // -> 0xFF8058/59
    P2_BUTTONS   = read_port(0x804000);   P2_DIRECTIONS = read_port(0x804011);  // -> 0xFF805C/5D
    shift_previous_copies();              // -> 0xFF805A/5E
    COIN_START_SHIFT_REG   = read_port(0x804020);   // 0xFF8060..63, 4-deep
    COIN_START_SHIFT_REG_2 = read_port(0x804021);   // 0xFF8064..67
    SERVICE_CUR, SERVICE_PREV = read_port(0x804010);  // 0xFF7424/25
}

// 0x014E52 -- BufferInput, 5 instructions. [ROM]
void BufferInput() {
    P1_PREV_RAW = P1_THIS_TICK_RAW;        // +0x796 <- +0x794
    P2_PREV_RAW = P2_THIS_TICK_RAW;        // +0xB96 <- +0xB94
    P1_THIS_TICK_RAW = pack(P1_BUTTONS, P1_DIRECTIONS);   // -> +0x794 (== P1+0x394)
    P2_THIS_TICK_RAW = pack(P2_BUTTONS, P2_DIRECTIONS);   // -> +0xB94 (== P2+0x394)
}
// Path: port -> 0xFF8058 (IRQ2) -> 0xFF8794 = P1+0x394 (BufferInput)
//            -> P1+0x12A/+0x122 (player update, 0x022114)
//            -> P1+0x126 pressed / +0x128 released (edge detect, 0x02218E)
//            -> move ladder reads the history buffer (0x027B6C)
// Latency port->move-recognition: well under one frame (same tick).
// Latency port->pixels: exactly one frame (sprite list is built at the END
// of the tick that reacts to the input).
