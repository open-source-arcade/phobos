// 9. Attack dispatch -- which animation a button press actually loads
// Part of docs/game-loop/ -- see README.md for the index and conventions.
// Address comments are HARDWARE addresses. Confidence tags:
//   [ROM] decoded from instructions      [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================
//
// EVIDENCE: docs/dasm/attack-dispatch.asm holds the commented listings this
// was derived from, with byte columns. The link is CHECKED, not asserted --
// `python3 tools/verify_dasm.py --check` verifies every one of those bytes
// against the program image, so this model cannot quietly drift from the ROM.
//
// NEW SECTION. Nothing in the original pseudocode covered the path between
// "the player pressed a button" and "an attack animation is playing", which is
// where proximity normals live. Per-character site addresses are in
// scripts/state/memory-map.lua MemoryMap.ProximityDispatch; the threshold
// VALUES stay in the ROM and are read by
// tools/box_tables_from_rom.py --inventory.

// ---------------------------------------------------------------------------
// The two loaders. 0x027E86 FALLS THROUGH into 0x027EB8 -- the earlier entry
// point only adds chain-cancel timer lookups first (from 0xBE89A / 0xBEC5A,
// indexed char*30 + index -- 0xBE89A is chain_cancel_timers, 0xBEC5A is
// EX_cancel_timers, NOT two halves of one thing). Both loaders then index the
// SAME attack-animation pointer array at 0xBCEFA.
//
// So the choice of entry point IS the classification, and it is how a dispatch
// site can be told apart mechanically:
//     0x027E86  standing normals -- chain-cancelable
//     0x027EB8  dash attacks     -- not
// [ROM]
// ---------------------------------------------------------------------------

void LoadCancelableAttackAnimation(int index) {   // 0x027E86
    // TWO tables, and they are not the same thing: 0xBE89A is
    // chain_cancel_timers, 0xBEC5A is EX_cancel_timers. Both indexed
    // char*30 + index. [ANNOTATION]
    add_cancel_timers(index);                    // 0xBE89A chain, 0xBEC5A EX
    /* falls through */
    LoadAttackAnimation(index);
}

void LoadAttackAnimation(int index) {            // 0x027EB8
    play(attack_anim_table[char_id][index]);     // pointer array @ 0xBCEFA
}

// ---------------------------------------------------------------------------
// PROXIMITY NORMALS ("near/far"). A standing normal plays a DIFFERENT MOVE
// depending on range -- separately authored, with its own damage. Representative
// site 0x048612 (Q-Bee); 26 standing sites across 13 characters. [ROM]
//
// Validated 3/3 against the only published thresholds in existence (the wiki's
// Demitri page: 5MP@32, 5HP@36, 5MK@52).
// ---------------------------------------------------------------------------

void standing_normal_dispatch(Player *p /*A6*/) {
    int d0 = p->incoming_move_strength;          // +0x102, the pressed button
    int threshold = THRESHOLD_TABLE[d0];         // move.w <tbl>(pc,d0.w),d1
                                                 // 3 words: light/medium/heavy

    // player+0x130 is the live distance to the opponent. [ANNOTATION]+[ROM]
    if (p->distance_to_opponent > threshold)
        d0 += 1;                                 // addq.w #1,d0

    // THE FAR VARIANT IS LITERALLY close_index + 1. That is why near/far pairs
    // sit adjacent in the record table (5LP -> slots 01|02, 5MP -> 03|04).
    LoadCancelableAttackAnimation(d0);
}

// Punch and kick are SEPARATE sites with separate tables, the kick site adding
// a base of 6 (`addi.w #6,d0`) where the punch site adds 0.
//
// EXCEPT on the two dash sites, which are FUSED -- one comparison serving both,
// with +0x101 selecting the base:
//
//     Zabel  0x0358B2   48/80/80   (his only proximity check: dash, not standing)
//     Lilith 0x04D988   36/36/36   (the only character with BOTH systems)
//
// [ROM]

// ---------------------------------------------------------------------------
// WHO DOES NOT HAVE THIS
//
// Anakaris, Hyper Zabel and Oboro Bishamon have no proximity normals at all --
// their standing normals index the animation directly by strength with no
// variant slot. Oboro's block contains ZERO references to 0x027E86; his
// normals are one animation per strength:
//
//     move.b 0x102(a6),d0 / lsr.b #1,d0 / addi.b #0x22,d0 / jmp 0x027EB8
//
// giving three slots, not six. [ROM]
//
// Zabel's STANDING normals do take a two-slot index -- but key it on +0x103,
// not on distance:
//
//     move.b 0x102(a6),d0
//     cmpi.b #2, 0x103(a6)      ; <-- the discriminator
//     bne    +
//     addq.w #1,d0
//   + addi.w #0,d0 / jmp 0x027E86
//
// +0x103 is written by TechHit_3Inputs (0x02758C) as
// `move.b 0x123(a6),d0 / andi.w #3,d0 / move.b d0,0x103(a6)` -- input-derived.
// A proximity-SHAPED mechanism driven by something that is not proximity.
// What it actually selects is [OPEN].
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// TWO TRAPS, both of which produced a WRONG published table before being found:
//
// 1. `cmp.w 0x130(a6),d1` is NOT a sufficient signature. 12 of its 30
//    occurrences are a camera/screen-edge test in shared engine code -- where
//    A6 is the SYSTEM base, not a player -- sitting directly above a
//    `jmp (pc,d1.w)` switch whose offset entries read as a plausible 3-word
//    threshold table. Require the tail jmp to one of the two loaders.
//
// 2. The PC-relative displacement is the LOW 8 BITS of the brief extension
//    word, SIGNED -- not all 16. Reading 16 agrees by luck wherever the high
//    byte is zero, which is every standing site, then fails silently on the
//    fused sites (`34 3B 10 18` is +0x18, not +0x1018).
// ---------------------------------------------------------------------------
