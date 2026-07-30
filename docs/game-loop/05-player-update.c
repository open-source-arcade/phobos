// 5. Player update -- where moves are checked
// Part of docs/game-loop/ -- see README.md for the index and conventions.
// Address comments are HARDWARE addresses. Confidence tags:
//   [ROM] decoded from instructions      [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================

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
    // 0x0182B4 Accumulate_Move_Property -- the ONLY reader of renda_step
    // anywhere. Note it sits BEHIND the +0x15E gate above, so on a first,
    // isolated hit it never executes: measured 0 fires across every isolated
    // hit of all six Demitri normals. That is what disproves renda_step being
    // a general recovery constant. See 08-move-record.h. [MEASURED]
    defender->renda_counter_0x161 += attack->move_record.renda_step;  // +0x1C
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
// The per-move record that maybe_register_hit_or_block() reads through A3 has
// MOVED to 08-move-record.h, and its contents were substantially wrong here:
// this file used to describe field_0x1C as the "post-block/hit recovery-gap
// constant". That is DISPROVED -- see 08-move-record.h for the mechanism and
// docs/move-record-notes.md for the measurement that killed it.
