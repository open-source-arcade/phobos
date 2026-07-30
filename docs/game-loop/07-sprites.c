// 7. Sprite list
// Part of docs/game-loop/ -- see README.md for the index and conventions.
// Address comments are HARDWARE addresses. Confidence tags:
//   [ROM] decoded from instructions      [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================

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
