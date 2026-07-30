// 6. Collision
// Part of docs/game-loop/ -- see README.md for the index and conventions.
// Address comments are HARDWARE addresses. Confidence tags:
//   [ROM] decoded from instructions      [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================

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
