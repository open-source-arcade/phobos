# VSAV's per-frame game loop, in pseudocode

A single-file, C-like rendering of everything currently dasm+annotated in
[`game-loop.md`](game-loop.md) — one function per decoded ROM routine,
translated directly from the instructions there, not from Ghidra prose.
`game-loop.md` remains the source of truth; this is a reading aid over it.
Confidence tags and address comments are carried over unchanged, so this file
should be read alongside — not instead of — that document.

Tags, same convention as `game-loop.md`:

- `[ROM]` — decoded from instructions. Not in doubt.
- `[MEASURED]` — observed live.
- `[ANNOTATION]` — rests on an unverified Ghidra label.
- `[OPEN]` — not yet decoded.

Left out on purpose, because there is no decoded body yet to translate:
`0x091564`'s single object at `0xFF8180`, `0x00D254`'s internals, `0x002A9C`'s
purpose, and which of the two top-level loops (`MainGameLoop` vs `0x005050`)
actually owns a live match.

```c
// ============================================================================
// VSAV per-frame game loop, in pseudocode -- everything currently dasm+
// annotated in phobos/docs/game-loop.md, translated 1:1 from the decoded
// 68000 instructions (not from Ghidra prose). Address comments are hardware
// addresses. Confidence tags per game-loop.md's own convention:
//   [ROM] decoded from instructions   [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================

// ---------------------------------------------------------------------------
// 1. Cooperative kernel: 16 TCBs at 0xFF025C, stride 0x20. current-TCB
//    pointer 0xFF0460. [ROM]+[MEASURED]
// ---------------------------------------------------------------------------

struct TCB {              // stride 0x20, base 0xFF025C
    uint16_t state;        // +0x00  0/1/2 schedulable, >=4 busy/running (8 = dispatched)
    uint32_t saved_pc;      // +0x04  popped from TRAP's exception frame
    uint16_t saved_sr;      // +0x02
    uint32_t saved_usp;     // +0x08
    uint32_t initial_pc;    // +0x04  (fresh-start case only, aliases saved_pc)
    uint32_t initial_usp;   // +0x0C
    // ... +0x10/+0x14/+0x18/+0x1C zeroed by "kill task"
};

// 0x0011A4 -- the scanner. Round-robins the 16 TCBs every pass.  [ROM]+[MEASURED]
void scheduler_scan() {
    for (;;) {                                   // 0011A4: restart point
        scan_restart_flag = 0;
        TCB *tcb = &TCB_TABLE[0];
        for (int i = 0; i < 16; i++, tcb++) {     // dbra-counted, 0x20 stride
            mask_interrupts();
            if (scan_restart_flag) goto restart;  // another task asked for a rescan
            if (tcb->state >= 4) continue;        // busy/running, skip
            dispatch_table[tcb->state](tcb);      // 0/1/2 -> table at 0x0011EE.. [ROM]
            // dispatch_table[n] never returns here: it RTEs into the task
        }
        idle_spin();                              // 0x001520, full pass found nothing
        // falls through to restart
        restart:;
    }
}

// 0x0011EE/F2/F6 -- 3-entry table, indexed by tcb->state.  [ROM]
void TCB_Resume_Sleeping(TCB *tcb) {   // state == 0
    tcb->state = 8;                    // mark running
    push_exception_frame(tcb->saved_pc, tcb->saved_sr);
    restore_usp(tcb->saved_usp);
    return_from_exception();           // RTE
}
void TCB_Resume_Running(TCB *tcb) {    // state == 1 -- shared tail of Resume_Sleeping,
    push_exception_frame(tcb->saved_pc, tcb->saved_sr);  // skips the "mark running" store
    restore_usp(tcb->saved_usp);
    return_from_exception();
}
void TCB_Fresh_Start(TCB *tcb) {       // state == 2 -- first dispatch of a new task
    tcb->state = 8;
    push_exception_frame(tcb->initial_pc, /*sr=*/0);  // full interrupts enabled
    restore_usp(tcb->initial_usp);
    return_from_exception();
}

// 0x001416 -- userland "sleep until woken" wrapper. [ROM]
void sleep_until_woken() {             // callers: 0x001416
    save_all_registers();              // MOVEM.L D0-D7/A0-A6,-(A7)
    TRAP_3();                          // -> trap3_handler() below
    restore_all_registers();
}

// 0x001422 -- TRAP #3 tail (vector 35). [ROM]
void trap3_handler() {
    TCB *tcb = CURRENT_TCB;            // 0xFF0460
    uint16_t reason = D0_was_zero() ? 0x200 : 0x100;   // caller's D0 selects which
    tcb->state |= reason;              // OR in a wait-*reason* bit, not overwrite
    tcb->saved_usp = current_usp();
    tcb->saved_sr  = pop_sr_from_stack();
    tcb->saved_pc  = pop_pc_from_stack();
    goto scheduler_tail;               // 0x0011FA -- shared trampoline
}

// 0x00144C -- TRAP #4 tail. Same shape as TRAP #3 but its wrapper (0x001448:
// "trap #4; rts", 4 bytes) is far cheaper -- no register save.
// [MEASURED] one single task (TCB 15, 0xFF043C) uses this ~45x/tick;
// this is NOT a general per-object yield primitive. [ROM]+[MEASURED]
void trap4_handler() {
    TCB *tcb = CURRENT_TCB;
    tcb->state = 4;                    // plain value, not OR'd
    tcb->saved_usp = current_usp();
    tcb->saved_sr  = pop_sr_from_stack();
    tcb->saved_pc  = pop_pc_from_stack();
    goto scheduler_tail;
}

// 0x0013CE -- "kill task" tail, reached via TRAP #1. [ROM]  [MEASURED: 0 firings
// in every capture so far -- present in the jump table, never observed live]
void kill_task_handler() {
    TCB *tcb = CURRENT_TCB;
    tcb->field_0x10 = tcb->field_0x14 = tcb->field_0x18 = tcb->field_0x1C = 0;
    tcb->state = 0;
    goto scheduler_tail;
}

// 0x0011FA -- shared return-to-scheduler trampoline, reached by all three
// syscalls above and by nothing else (100.0% of firings accounted for,
// 11397/11397 in a 240-tick capture). [MEASURED]
void scheduler_tail() {
    restore_scanner_a7();
    restore_scanner_loop_state();      // TCB pointer + remaining dbra count
    goto scheduler_scan;               // resume the interrupted round-robin scan
}

// IRQ2 (vector 26, hw 0x000068) -- the ONLY per-frame housekeeping interrupt.
// IRQ4 is 4 instructions (raster split only). IRQ6 just runs IRQ2+IRQ4. [ROM]
void IRQ2_vblank_handler() {           // 0x00122C -> 0x00127C
    commit_scroll_and_priority_registers_to_0x8041xx();
    Get_CPS2_Inputs();                 // 0x001528, see below
    VIDEO_FRAME_COUNTER++;             // 0xFF8080
    MAINLOOP_VBLANK_FLAG = 0;          // 0xFF8084 -- "vblank has now happened"
    SPRITE_LIST_BUILT_FLAG = 0;        // 0xFF8095
    // [OPEN] what marks a specific SLEEPING task (state bit 0x100/0x200)
    // runnable is not decoded; the scan/dispatch half above IS fully decoded.
    // Strong unverified hypothesis: this handler clears the specific reason
    // bit (0x100 vs 0x200) the woken task was waiting on.
}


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


// ---------------------------------------------------------------------------
// 5. Step 3 -- player update, 0x02207E. Where moves are checked. [ROM]
// ---------------------------------------------------------------------------
void update_players() {
    if (HIT_STOP_GATE) return;                 // +0x137 gate
    clear_stale_opponent_pointers();            // 0x022268
    int coin = Get_Next_RNG() & 1;              // 0x014E8A -- ** RNG parity picks order **
    if (coin == 0) { update_player(P1); update_player(P2); }
    else           { update_player(P2); update_player(P1); }
    determine_who_is_in_front();                // 0x02228E -> 0xFF8127
    PushboxCollision();                         // 0x01926A
}
// "Which player updates first is decided by a coin flip every tick." [ROM]

// 0x022114 -- per player (A6 = player base, 0xFF8400 or 0xFF8800). [ROM]
void update_player(Player *p) {
    p->held_prev  = p->held_cur;                // +0x124 <- +0x122
    p->held_cur   = p->input_word;               // +0x122 <- +0x394 (BufferInput's word)
    p->dir_prev   = p->dir_cur;                  // +0x12C <- +0x12A
    p->dir_cur    = p->input_word;               // +0x12A <- +0x394
    resolve_opponent_pointer(p);                 // 0x022140 -> +0x32; player index -> +0x108
    resolve_which_side(p);                       // 0x022160 -> +0x120
    edge_detect(p);                               // 0x02218E: +0x126 pressed, +0x128 released,
                                                   // +0x1AC/+0x1AE mirrored; facing-left remaps
                                                   // the low two attack bits through the 4-byte
                                                   // table @0x0221C8 (00 02 01 03) -- swapped
    compute_distance_to_opponent(p);              // 0x022218 -> +0x130
    int state = p->state_04;                      // +0x04 top-level player state
    per_player_state_table[state](p);             // 0x0222AC switch, "state 2" is below
}

// state 2 -- the normal in-match player body, 0x02239E. [ROM]
void player_body_in_match(Player *p) {
    if (p->char_id == 0x0A) character_specific_hook(p);   // Anakaris only
    bool human = !p->cpu_controlled;                       // +0x3B4
    if (HandleSpecialAttempt(p)) return;                    // 0x027B6C, see below
    check_pursuit_chain_cancel_eligibility(p);               // 0x027ACC
    DetermineTechHitSuccess(p);                              // 0x0275CE
    p->forward_dash = INPUT_66_Check(p);                     // 0x029F12 -> +0x113
    p->back_dash    = INPUT_44_Check(p);                     // 0x029F1C -> +0x114
    decrement_shared_timer_ladder(p);                        // 0x02246E, see below
    int status1 = p->status1;                                // +0x05 "Status 1", 11 cases
    Status1_table[status1](p);                                // 0x02244C
}

// HandleSpecialAttempt, 0x027B6C -- ONE dispatch site per player per tick,
// into a per-character hand-written straight-line ladder (NOT a shared
// table of recognisers). [ROM]
bool HandleSpecialAttempt(Player *p) {
    void (*ladder)(Player*) = per_character_ladder_table[p->char_id];  // 0xBD57A, 4B/char
    return ladder(p);   // e.g. character 0's ladder tries, IN ORDER:
                         //   4123+K, 4123+P, 6324+P, 6324+K, 214+P, 623+K,
                         //   623+P, Charge46+P, Charge46+K, Charge28+P,
                         //   2+KK, Taunts  -- stops at first match
}
// 48 total motion-recogniser stubs (0x029DC2..0x029F42, 8B apart), each a
// 2-instruction trampoline: LEA <pattern>,A3 ; BRA.W <shared matcher>.
// 7 shared matchers: CheckArcInput, Check2SpecialInput, CheckCommandEXInput,
// Check360720Input, Check4628Input, CheckMashInput, Check6644Input.
// Referenced 145x across the image, clustering into ~16 per-character
// ladders. "Last handler to fire before the animation changed" == ladder
// order, nothing else -- confirms the 0.51-fires/handler/tick measurement.

// Animation advance -- there is NO global animation pass. Two identical-
// bodied primitives, each invoked from inside an object's OWN state handler:
void Animate_Frame(Object *o) {                 // 0x027F70 -- players (1313 call sites)
    if (--o->anim_timer != 0) return;           // +0x20
    AnimFrame *f = o->anim_ptr;                 // +0x1C
    advance_or_loop_or_mark_initiation(o, f);   // -> 0x027EE8
}
void ReduceAnimationTimer(Object *o) {          // 0x015030 -- projectiles/effects/stage (507)
    // identical body, timer at +0x08 instead of +0x20
}
void LoadAnimationById(Object *o, int id) {     // 0x015084
    AnimFrame *f = o->anim_table + (id & 0xFF) * 2;
    SetPlayerAnimation(o, f);                    // falls through, does NOT return first
}
void SetPlayerAnimation(Object *o, AnimFrame *f) {  // 0x015092
    o->anim_ptr = f;      // +0x1C
    o->anim_timer = f->duration;  // +0x20 <- *f
}
// So: animation advances during step 3 for players, during steps 6-11 for
// everything else -- always before collision, always before the sprite list.


// ---------------------------------------------------------------------------
// 5b. Hit/block registration -- NOT inside the Status1 dispatch chain above
//     (that chain only READS the flag afterward). The real write is in
//     collision-adjacent code, uses A1 for the DEFENDER (not A6). [ROM]+[MEASURED]
// ---------------------------------------------------------------------------
void maybe_register_hit_or_block(Player *defender /*A1*/, Object *attack /*A3, from A0=+0x1C*/) {
    if (defender->ko_flag)              return;              // +0x11F
    if (defender->renda_gate_0x15E == 0) return;              // +0x15E (see decrement ladder)
    if (defender->air_state)            return;               // +0x038 -- airborne skips straight to write
    // (all three of the above: fall straight through to the write, no accumulation)
    if (defender->field_0x18F) { goto different_path_0x187BC; }  // flag never set this tick
    defender->renda_counter_0x161 += attack->move_record.field_0x1C;  // per-move constant, see §5c
    defender->status1 = 2;              // +0x04, dword write pattern 0x02020000
    defender->blocking_or_hit_flag = 2; // +0x05  ** THE write, 0x0182D8 **
}
// player+0x15E is not bespoke: it's one of MANY fields serviced by a single
// shared per-object per-tick decrement pass (0x02246E), which also handles
// INVULN_TIMER (+0x147), THROW_INVULN_TIMER (+0x143), BLOCK_STUN_TIMER's
// per-player offset (+0x158), +0x174, +0x1AB, +0x160, +0x162. This is why
// the codebase has so many separately-named "timer" fields -- one routine,
// many clients. Per the user, the +0x15E-gated accumulation is "renda" (the
// light-attack rapid-chain mechanic).
void decrement_shared_timer_ladder(Player *p) {           // 0x02246E
    for (field in [0x147, 0x174, 0x143, 0x158, 0x1AB, 0x15E, 0x160, 0x162])
        if (p->field(field) != 0) p->field(field)--;
}

// Block-stun timer (PlayerAbsolute.P1_BLOCK_STUN_TIMER) reaching 0 does NOT
// mean the defender can act. [MEASURED, real hits, not RAM injection]
// Real recovery write is 0x027138 (a 4-byte MOVE.L, part of a dword pattern
// 0x02020000 shared with two earlier no-op-for-this-field writes at
// 0x024AE2/0x026D5C). Gap from timer==0 to blocking_or_hit_flag leaving 2:
//   light 20 ticks, medium 30 ticks, heavy 38 ticks -- timer's OWN duration
//   (28 ticks) does NOT change across strengths; ALL strength-scaling lives
//   in this post-timer gap. [MEASURED, Demitri LP/MP/HP only]


// ---------------------------------------------------------------------------
// 5c. Per-move properties table -- attacker_base+0x8C, 32-byte records,
//     indexed by (current animation's +0x0A byte) << 5. SAME table
//     cps2-hitboxes.lua already reads for hitbox visualization. [ROM]
// ---------------------------------------------------------------------------
struct MoveRecord {           // 32 bytes, one per move, table @ attacker+0x8C
    uint8_t  field_0x0C;      // scales 0/1/2 across LP/MP/HP -- unidentified,
                              // paired with 0x19 (candidates: hitstop/hitstun)
    uint8_t  field_0x0F;      // 0 for all of LP/MP/HP so far -- unidentified
    uint8_t  field_0x19;      // scales in lockstep with 0x0C
    uint8_t  field_0x1C;      // ** post-block/hit recovery-gap constant **
                              // Demitri: LP=20 MP=30 HP=40 (HP measured 38,
                              // within this doc's own noise margin elsewhere)
};
// Scope: Demitri LP/MP/HP ONLY, verified against real ROM bytes. Do not
// extrapolate field values (or field 0x0C/0x19's identity) to other
// characters/moves without testing each -- the +0x8C pointer and box ids
// are per-character/per-move by construction.


// ---------------------------------------------------------------------------
// 6. Step 12 -- collision, 0x017F0C. [ROM]
// ---------------------------------------------------------------------------
void resolve_collision() {
    if (HIT_STOP_GATE) return;                  // +0x137 gate (same flag as players)
    pairwise_pass_over_object_bucket();          // 0x01A728
    every_object_attack_vs_players();            // 0x0193B8
    fixed_player_partner_pairs();                // 0x017F22
}

// 0x01A728 -- O(n^2) over the bucket list @0xFF7982 (count @0xFF79C5),
// skipping same-team pairs (+0x70). Tests VULNERABILITY box against
// VULNERABILITY box (id<<3 against +0x80 table), NOT attack vs hurt.
// On overlap, dispatches through 0x1A790. [ROM]
void pairwise_pass_over_object_bucket() { /* ... */ }

// 0x0193B8 walks the same list backwards, calling attack_vs_hurt() per
// object against both P1 (0xFF8400) and P2 (0xFF8800). 0x017F22 calls the
// same body for the fixed slot pairs 0xFF8400/8800/8C00/9000, gated on bits
// in +0x508/+0x908. Both converge on: [ROM]
void attack_vs_hurt(Object *attacker /*A0*/, Player *defender /*A1*/) {
    int attack_box_id = attacker->anim_ptr[0x0A];     // A0 = attacker's anim ptr, +0x1C
    if (attack_box_id == 0) return;                    // no active attack box
    MoveRecord *rec = (attacker->base_ptr_0x8C) + (attack_box_id << 5);   // A3
    uint32_t hurt_ids = *(uint32_t*)(defender->hurt_box_record_0x68 /*A2*/);
    // (four hurt-box ids cached at once -- id, id, id, id -- one per limb)
    if (aabb_overlap(rec->attack_box, defender->head_box(hurt_ids.id0)))  set_bit(0xFF3470, 1);
    if (aabb_overlap(rec->attack_box, defender->body_box(hurt_ids.id1)))  set_bit(0xFF343F, 2);
    if (aabb_overlap(rec->attack_box, defender->foot_box(hurt_ids.id2)))  set_bit(0xFF3440, 4);
    // if any bit set: fall-through past the BHI branch at 0x018128 is a REAL
    // hit. Hooking the ENTRY of the AABB primitive below is NOT a hit signal
    // -- it fires whenever an attack box is live AND the defender has a
    // nonzero hurt-box id, i.e. every active attack frame, hit or not.
}
// UniqueGetHitAnimations (0x027FE4) is what populates +0x68 (live pointer)
// and +0x94..0x97 (cached copy of the four ids) from the current animation.

// Attack_Did_Hit_Opponent_Hurtbox, 0x019172 -- pure AABB overlap primitive,
// centre+radius, signed words, negated per-side for facing. [ROM]
bool aabb_overlap(Box a /*A3*/, Box b /*A2*/) {
    int cx_a = a.center_x + a.owner_world_x;    // negate center_x if A6 faces left
    int cx_b = b.center_x + b.owner_world_x;    // negate center_x if A1 faces left
    stash_world_centers(cx_a, cx_b);            // 0xFF344A/0xFF344E -- ready-made hitbox-viewer read
    if (abs(cx_a - cx_b) > a.radius_x + b.radius_x) return false;
    // same test on y (+0x14/+0x02/+0x06)
    return true;
}
// Position in the frame: collision is step 12 of 13, AFTER every object has
// moved/animated, immediately BEFORE the sprite list. A hit detected on
// tick N is reacted to on tick N+1.


// ---------------------------------------------------------------------------
// 7. Step 13 -- sprite list, 0x01ABC8. [ROM]
// ---------------------------------------------------------------------------
void build_sprite_list() {
    if (SKIP_NOW_FLAG) return;                  // +0x118 -- build NOTHING on a skipped tick
    if (SPRITE_LIST_BUILT_FLAG) return;          // +0x95 -- already built this video frame
    uint8_t *cps2_obj_ram = (uint8_t*)0x708000;
    zero(cps2_obj_ram, 32);
    int sprite_budget = 0x380;                   // +0x11A
    for (int bucket = 0; bucket < 20; bucket++)  // 20 BSRs, one per priority bucket
        drain_bucket(bucket, &cps2_obj_ram, &sprite_budget);
    SPRITES_EMITTED_0xFF811A = 0x380 - sprite_budget;
    write_terminator(cps2_obj_ram);              // 0x8000
    OBJECT_RAM_BANK ^= 1;                        // +0x94 -- flip
    SPRITE_LIST_BUILT_FLAG = 1;                  // +0x95 -- ISR clears this at IRQ2
    reset_bucket_list_pointers();                // 0x016D2C: 17 head ptrs + 15 counts reset
}
void drain_bucket(int bucket, uint8_t **out, int *budget) {  // e.g. 0x01AD42
    int count = BUCKET_COUNT[bucket];            // 0xFF79D3 region
    Object *head = BUCKET_LIST_HEAD[bucket];     // 0xFF79BA region
    for (Object *o = head; o && count--; o = o->next)
        emit_sprites(o, out, budget);            // 0x01B7E8
}
// Objects APPEND THEMSELVES to a priority bucket during their own update
// (steps 3-11); step 13 just walks the buckets into object RAM. Nothing is
// drawn on a skipped tick -- object RAM keeps last tick's contents and the
// same bank is scanned out again.
```

**510 lines** (293 code, 178 comment lines carrying address/confidence
annotations, 39 blank), 37 functions/structs.
