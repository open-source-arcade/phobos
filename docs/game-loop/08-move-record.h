// 8. The per-move record -- what an attack actually IS
// Part of docs/game-loop/ -- see README.md for the index and conventions.
// Address comments are HARDWARE addresses. Confidence tags:
//   [ROM] decoded from instructions      [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================
//
// Field names here mirror scripts/state/memory-map.lua MemoryMap.MoveRecord,
// which is authoritative. Working notes: docs/move-record-notes.md.
// Standing reference for values: docs/character-move-data.md.

// Each character has a numbered list of these. The list's length is
// per-character and BOUNDED -- reading past the end returns bytes that still
// look like a valid record, so bounds are load-bearing:
//     tools/box_tables_from_rom.py --bounds
struct MoveRecord {               // 32 bytes; table @ player+0x8C [ROM]

    Box      geometry;            // +0x00..0x07  ONE attack box. There is no
                                  // room for a second, so two simultaneous
                                  // attack boxes cannot be expressed here.
                                  // Whether the game has any is [OPEN].

    uint8_t  red_damage;          // +0x08  permanent damage        [ROM]
    uint8_t  white_damage;        // +0x09  recoverable damage      [ROM]
                                  // Published "damage" is the TOTAL, so
                                  // red = damage - white. Verified against
                                  // 11 single-hit normals, 2 characters.

    uint8_t  slot_id_echo;        // +0x0A  the animation frame's own slot id

    // On NORMALS these three are byte-identical copies of the same 0/1/2
    // strength tier -- and so are +0x11/+0x12/+0x14. SEVEN fields scale with
    // strength, which is why any strength-scaling quantity appears to match
    // any of them across an L/M/H sample. That coincidence cost a year of
    // believing field_0x1C was the recovery constant. They ARE separable, but
    // only at higher slot ids where the specials live. [ROM]
    uint8_t  strength_tier_a;     // +0x0C
    uint8_t  strength_tier_b;     // +0x0D
    uint8_t  strength_tier_c;     // +0x19

    uint8_t  field_0x11;          // scales with tier on normals; unidentified
    uint8_t  field_0x12;          // ditto
    uint8_t  field_0x14;          // 9 on Demitri's LMH specials, 0 on their ES

    uint8_t  field_0x16;          // BOOLEAN -- only 0/1 across all 1315
                                  // in-bounds records. Zero on normals AND on
                                  // supers, nonzero on specials and ES, so it
                                  // does NOT mean "is not a normal". [ROM]
    uint8_t  field_0x17;          // 48 distinct values -- a magnitude, not a flag
    uint8_t  field_0x1A;          // 8 distinct values

    // ** NOT a general recovery constant. ** [DISPROVED]
    //
    // Its 20/30/40 ladder matched a measured 20/30/38 block-recovery gap, and
    // that was coincidence -- see the seven-fields note above. The ONLY code
    // that reads it is Accumulate_Move_Property (0x0182B4), the renda
    // accumulator, gated on the defender's RENDA_WINDOW already being nonzero.
    // An exec-hook on that site fired ZERO times across every isolated hit of
    // all six Demitri normals. [MEASURED]
    //
    // Both halves hold independently: it IS a real per-move authored value
    // (Demon Cradle reads 70, off the ladder entirely), AND it does nothing on
    // an isolated hit because its only reader never runs.
    //
    // What encodes hit/block recovery duration is UNIDENTIFIED. [OPEN]
    uint8_t  renda_step;          // +0x1C

    uint8_t  field_0x1E;          // BITFIELD (0x08/0x10/0x20/0x30/0x60/0x80/
                                  // 0xFF observed; 0x30 == 0x10|0x20).
                                  // Demitri's ES sets 0x10, but 12 of 16
                                  // characters never set it -- NOT an ES
                                  // marker. [ROM]
    uint8_t  field_0x1F;          // 7 distinct values
};

// Selecting a record:
//     record = read_long(player + 0x8C) + slot_id * 32
// where slot_id is the CURRENT ANIMATION FRAME's byte at frame+0x0A. Slot 0 is
// the no-attack-box placeholder carried by every non-active frame. [ROM]
//
// A move spans several records as its animation advances. Which one connects
// depends on SPACING, so any live reading must state the range it was taken
// at. Consecutive hits of a multi-hit move are normally stored in ADJACENT
// slots (11 of 11 of Sasquatch's named "2nd hit" records sit immediately after
// their base move); Bishamon's 2MP is a known exception. [ROM]
