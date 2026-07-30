// 3. Game-mode dispatch
// Part of docs/game-loop/ -- see README.md for the index and conventions.
// Address comments are HARDWARE addresses. Confidence tags:
//   [ROM] decoded from instructions      [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================

// ---------------------------------------------------------------------------
// 3. Game-mode dispatch, 0x008E22 -> 0x008F3C. Four nested PC-relative word
//    switches, state used as a BYTE offset (state 4 == case index 2). [ROM]
// ---------------------------------------------------------------------------
void game_mode_dispatch() {
    switch (STATE_0xFF8000) {              // 2 entries
        case 2: switch (STATE_0xFF8004) {  // 8 entries
            case 4: switch (STATE_0xFF8008) {  // 6 entries
                case 4: in_match_tick(SUBSTATE_0xFF800C);  // -> 0x0093DA
            }
        }
    }
}
// 0x0093DA has a SECOND entry point: 0x005B64 (a case of a DIFFERENT
// top-level loop, 0x005050) does round-timer countdown then jumps straight
// in. [OPEN] which of the two loops is live during which phase; frameskip
// evidence puts MainGameLoop live during gameplay -- presumed the normal path.
// [MEASURED]: hooking TRAP #3 live shows TWO distinct TCBs (idx 3 @0xFF02BC,
// idx 4 @0xFF02DC) each sleeping-until-woken once per tick during a real
// match -- at least two top-level loops ARE both actively yielding; which
// TCB is which loop is still open.

// 0x0093DA -- the in-match tick body. This is the ordered list. [ROM]
void in_match_tick() {
    if (SOME_HALT_FLAG) return;                 // +0x10F
    compute_hit_stop_gate();                    // -> +0x137, see below
    if (!PREV_TICK_SKIPPED) DRAWN_FRAME_COUNTER++;  // +0xB4
     1  round_hud_timer_bookkeeping();          // 0x00D254   [OPEN: internals]
     2  update_object_list(0xFFB400, 8, 0x80);  // 0x05D816
     3  update_players();                       // 0x02207E   ** PLAYERS **, see §4
     4  update_input_history_ring_buffer();      // 0x029BDA
        DARK_FORCE_FLAG_0xFF8133 = P1[0x111] | P2[0x111];
     5  manage_stage_and_camera_shake();         // 0x01DA3C   [ANNOTATION]
     6  update_object_list(0xFF9400, 32, 0x100); // 0x054458   update_projectiles
     7  update_object_list(0xFFB800, 32, 0x80);  // 0x05E52A
     8  update_object_list(0xFFE800, 6,  0x200); // 0x088FE8
    if (!DARK_FORCE_FLAG && !some_other_0xFF8124_flag) {
     9      update_object_list(0xFFC800, 24, 0x80); // 0x07D240
    10      update_object_list(0xFFE400, 16, 0x40); // 0x084738 (early-outs on skip flag)
    11      update_object_list(0xFFD400, 32, 0x80); // 0x080A80
    }
    12  resolve_collision();                    // 0x017F0C   ** COLLISION **, see §5
    13  build_sprite_list();                    // 0x01ABC8   ** SPRITE LIST **, see §6
}
// Steps 2 and 6-11 are the SAME driver, copy-pasted with different base/
// count/stride/table args:
void update_object_list(void *base, int count, int stride) {
    OBJECT_LIST_REMAINING = count;             // 0xFF80B5
    void *obj = base;
    for (int i = 0; i < count; i++, obj = (char*)obj + stride) {
        if (!obj->active) continue;            // TST.B (A6)
        int handler_id = obj->state;           // +0x02
        per_object_handler_table[handler_id](obj);
    }
}

// hit-stop computation, 0x0093E2. Gates ONLY step 3 (players, 0x02207E) and
// step 12 (collision, 0x017F0C) -- both start with TST.B +0x137/BNE rts.
// Every other step in the list runs regardless: a super-freeze is not a
// freeze, it's players+collision paused while stage/projectiles/effects
// keep ticking at full rate. [ROM] (20 sites read +0x137; rest are per-move.)
void compute_hit_stop_gate() {
    int frozen = 0;
    if (FREEZE_COUNTER) {                      // +0x11C
        frozen = 1;
        if (--FREEZE_SUBTIMER == 0) {          // +0x11D
            FREEZE_COUNTER--;
            FREEZE_SUBTIMER = FREEZE_PERIOD;   // reload from +0x11E
            frozen = 0;                        // this tick runs after reload
        }
    }
    HIT_STOP_GATE_0xFF8137 = frozen;
}
