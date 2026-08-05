--[[
  GENERATED FILE -- do not edit by hand.
  Regenerate with: python3 tools/box_tables_from_rom.py --lua

  Move data that Lua cannot derive at runtime. A live memory.read*
  below 0x100000 returns the OPCODE view of the program ROM, not the
  DATA view, and these tables live there -- so reading them in-game
  yields plausible garbage rather than an error.

  Measured, not assumed. scripts/probes/engine/verify_threshold_rom_read.lua reads
  Demitri's threshold table live and gets 23475/44916/384 where the
  data view holds 28/32/36. Re-run it before ever trusting a live read
  of this region again.

  thresholds: distance in PIXELS below which the NEAR variant plays.
  The dispatch compares strictly greater, so at exactly the threshold
  you still get the near version. Order is LP MP HP LK MK HK.

  Absent thresholds are an absence we decoded, not a gap: Anakaris and
  Hyper Zabel have no proximity normals at all, and Zabel's only
  proximity check is on his dash attack.
]]

return {
  extents = {
    [0x00] = 58,   -- Bulleta, table 0x09250A
    [0x01] = 83,   -- Demitri, table 0x093EF4
    [0x02] = 72,   -- Gallon, table 0x095FDE
    [0x03] = 120,   -- Victor, table 0x097D28
    [0x04] = 94,   -- Zabel, table 0x09AF2A
    [0x05] = 100,   -- Morrigan, table 0x09F390
    [0x06] = 69,   -- Anakaris, table 0x0A17AE
    [0x07] = 113,   -- Felicia, table 0x0A2B70
    [0x08] = 104,   -- Bishamon, table 0x0A67AA
    [0x09] = 67,   -- Aulbath, table 0x0A828C
    [0x0A] = 86,   -- Sasquatch, table 0x0A9822
    [0x0B] = 24,   -- Hyper Zabel, table 0x0ABA74
    [0x0C] = 65,   -- Q-Bee, table 0x0AC1AE
    [0x0D] = 72,   -- Lei-Lei, table 0x0ADA24
    [0x0E] = 118,   -- Lilith, table 0x0AED3E
    [0x0F] = 70,   -- Jedah, table 0x0B1138
  },

  thresholds = {
    [0x00] = { 16, 48, 48, 16, 48, 48 },   -- Bulleta
    [0x01] = { 28, 32, 36, 40, 52, 60 },   -- Demitri
    [0x02] = { 36, 36, 32, 36, 36, 36 },   -- Gallon
    [0x03] = { 32, 64, 64, 32, 64, 64 },   -- Victor
    -- Zabel: dash attacks only, fused site 0x0358B2, 48/80/80
    [0x05] = { 36, 36, 32, 36, 36, 36 },   -- Morrigan
    -- Anakaris: no proximity normals
    [0x07] = { 36, 36, 32, 36, 36, 36 },   -- Felicia
    [0x08] = { 36, 36, 32, 36, 36, 36 },   -- Bishamon
    [0x09] = { 40, 40, 40, 40, 40, 40 },   -- Aulbath
    [0x0A] = { 36, 36, 32, 36, 36, 36 },   -- Sasquatch
    -- Hyper Zabel: no proximity normals
    [0x0C] = { 36, 36, 32, 36, 36, 36 },   -- Q-Bee
    [0x0D] = { 40, 40, 48, 40, 40, 40 },   -- Lei-Lei
    [0x0E] = { 36, 36, 32, 36, 36, 36 },   -- Lilith (also a dash site at 0x04D988)
    [0x0F] = { 16, 48, 48, 16, 48, 48 },   -- Jedah
  },

  -- slot -> annotated move name, for the characters that have them.
  names = {
    [0x00] = {   -- Bulleta, 9 named
      [0x00] = "Attack",
      [0x01] = "5LP",
      [0x02] = "5LP",
      [0x03] = "5MP",
      [0x04] = "5MP",
      [0x05] = "5HP",
      [0x06] = "5LK",
      [0x07] = "5LK",
      [0x1E] = "BU_ES-Molly",
    },
    [0x01] = {   -- Demitri, 13 named
      [0x00] = "Attack",
      [0x01] = "5LP",
      [0x02] = "5LP",
      [0x03] = "5MP",
      [0x04] = "5MP",
      [0x05] = "5HP",
      [0x07] = "5HP",
      [0x2F] = "LP_Demon_Cradle",
      [0x3F] = "LP_Chaos_Flare",
      [0x40] = "MP_Chaos_Flare",
      [0x41] = "HP_Chaos_Flare",
      [0x42] = "ES_Chaos_Flare",
      [0x43] = "Bat",
    },
    [0x03] = {   -- Victor, 1 named
      [0x00] = "Attack",
    },
    [0x04] = {   -- Zabel, 1 named
      [0x00] = "Attack",
    },
    [0x05] = {   -- Morrigan, 85 named
      [0x01] = "MO_Close-ST.LP",
      [0x02] = "MO_FAR-ST.LP",
      [0x03] = "MO_Close-ST.MP",
      [0x04] = "MO_FAR-ST.MP",
      [0x06] = "MO_CLOSE-ST.HP",
      [0x07] = "MO_FAR-ST.HP",
      [0x08] = "MO_CLOSE-ST.LK",
      [0x09] = "MO_FAR-ST.LK",
      [0x0A] = "MO_CLOSE-ST.MK",
      [0x0B] = "MO_FAR-ST.MK",
      [0x0C] = "MO_CLOSE-ST.HK",
      [0x0D] = "MO_CLOSE-ST.HK",
      [0x0E] = "MO_Close-ST.HK2",
      [0x0F] = "MO_Close-ST.HK3",
      [0x10] = "MO_DarknessIllusion-Air",
      [0x11] = "MO_FAR-ST.HK",
      [0x12] = "MO_CR.LP",
      [0x13] = "MO_CR.LP1",
      [0x14] = "MO_CR.MP",
      [0x15] = "MO_CR.HP",
      [0x16] = "MO_CR.LK",
      [0x17] = "MO_CR.MK",
      [0x18] = "MO_CR.HK",
      [0x19] = "MO_D.LP",
      [0x1A] = "MO_D.MP",
      [0x1B] = "MO_D.HP",
      [0x1C] = "MO_D.LK",
      [0x1D] = "MO_D.MK",
      [0x1E] = "MO_D.HK",
      [0x25] = "MO_LP-ShadowBlade",
      [0x26] = "MO_LP-ShadowBlade",
      [0x27] = "MO_LP-ShadowBlade",
      [0x28] = "MO_MP-ShadowBlade",
      [0x29] = "MO_MP-ShadowBlade",
      [0x2A] = "MO_MP-ShadowBlade",
      [0x2B] = "MO_HP-ShadowBlade",
      [0x2C] = "MO_HP-ShadowBlade",
      [0x2D] = "MO_HP-ShadowBlade",
      [0x2E] = "MO_ES-ShadowBlade",
      [0x2F] = "MO_ES-ShadowBlade2",
      [0x30] = "MO_ES-ShadowBlade3",
      [0x31] = "MO_ES-ShadowBlade4",
      [0x32] = "MO_ES-ShadowBlade5",
      [0x33] = "MO_ES-ShadowBlade6",
      [0x34] = "MO_ES-ShadowBlade7",
      [0x35] = "MO_ES-ShadowBlade8",
      [0x36] = "MO_DarknessIllusion",
      [0x37] = "MO_DarknessIllusion2",
      [0x38] = "MO_DarknessIllusion3",
      [0x39] = "MO_DarknessIllusion4",
      [0x3A] = "MO_DarknessIllusion5",
      [0x3B] = "MO_DarknessIllusion6",
      [0x3C] = "MO_DarknessIllusion7",
      [0x3D] = "MO_DarknessIllusion8",
      [0x3E] = "MO_DarknessIllusion9",
      [0x3F] = "MO_DarknessIllusion10",
      [0x40] = "MO_DarknessIllusion11",
      [0x41] = "MO_DarknessIllusion12",
      [0x42] = "MO_DarknessIllusion13",
      [0x43] = "MO_DarknessIllusion14",
      [0x44] = "MO_DarknessIllusion-Air2",
      [0x45] = "MO_DarknessIllusion-Air3",
      [0x46] = "MO_DarknessIllusion-Air4",
      [0x47] = "MO_DarknessIllusion-Air5",
      [0x48] = "MO_DarknessIllusion-Air6",
      [0x49] = "MO_DarknessIllusion-Air7",
      [0x4A] = "MO_DarknessIllusion-Air8",
      [0x4B] = "MO_DarknessIllusion-Air9",
      [0x4C] = "MO_DarknessIllusion-Air10",
      [0x4D] = "MO_DarknessIllusion-Air11",
      [0x4E] = "MO_P-Throw",
      [0x4F] = "MO_Pursuit",
      [0x50] = "MO_Pursuit2",
      [0x51] = "MO_ValkyrieTurn",
      [0x52] = "MO_ValkyrieTurn2",
      [0x53] = "MO_ValkyrieTurn3",
      [0x54] = "MO_ValkyrieTurn4",
      [0x55] = "MO_Air-Throw",
      [0x56] = "MO_CrypticNeedle2",
      [0x57] = "MO_VectorDrain",
      [0x5B] = "MO_VectorDrain",
      [0x5C] = "MO_ES-Pursuit",
      [0x5D] = "MO_ES-Pursuit2",
      [0x62] = "MO_K-Throw",
      [0x63] = "MO_FAR-ST.HK",
    },
    [0x06] = {   -- Anakaris, 1 named
      [0x00] = "Attack",
    },
    [0x08] = {   -- Bishamon, 1 named
      [0x00] = "Attack",
    },
    [0x0A] = {   -- Sasquatch, 69 named
      [0x01] = "SAS_CloseLP",
      [0x02] = "SAS_FarLP",
      [0x03] = "SAS_CloseMP",
      [0x04] = "SAS_FarMP",
      [0x05] = "SAS_CloseHP",
      [0x06] = "SAS_CloseHP2ndHit",
      [0x07] = "SAS_FarHP",
      [0x08] = "SAS_FarHP2ndHit",
      [0x09] = "SAS_CloseLK",
      [0x0A] = "SAS_FarLK",
      [0x0B] = "SAS_CloseMK",
      [0x0C] = "SAS_FarMK",
      [0x0D] = "SAS_CloseHK",
      [0x0E] = "SAS_CloseHK2ndHit",
      [0x0F] = "SAS_FarHK",
      [0x10] = "SAS_FarHK2ndHit",
      [0x11] = "SAS_Cr.LP",
      [0x12] = "SAS_Cr.MP",
      [0x13] = "SAS_Cr.HP",
      [0x14] = "SAS_Cr.HP2ndHit",
      [0x15] = "SAS_Cr.LK",
      [0x16] = "SAS_Cr.MK",
      [0x17] = "SAS_Cr.HK",
      [0x18] = "SAS_8J.LP",
      [0x19] = "SAS_8J.MP",
      [0x1A] = "SAS_8J.HP",
      [0x1B] = "SAS_8J.LK",
      [0x1C] = "SAS_8J.MK",
      [0x1E] = "SAS_8J.HK",
      [0x1F] = "SAS_8J.HK2ndHit",
      [0x20] = "SAS_9J.LP",
      [0x21] = "SAS_9J.MP",
      [0x22] = "SAS_9J.HP",
      [0x23] = "SAS_9J.LK",
      [0x24] = "SAS_9J.MK",
      [0x26] = "SAS_9J.HK",
      [0x27] = "SAS_9J.HK2ndHit",
      [0x28] = "SAS_360K",
      [0x29] = "SAS_EX-720KK",
      [0x2A] = "SAS_BigBrunch",
      [0x2B] = "SAS-EX-BigEisbahn",
      [0x2D] = "SAS_GroundThrow",
      [0x2E] = "SAS_EX-720KKButt",
      [0x2F] = "SAS_LP-BigBlow",
      [0x30] = "SAS_BigBlowLateHit",
      [0x33] = "SAS_Charged-BigBlow",
      [0x37] = "SAS_LP-BigTower",
      [0x38] = "SAS_LP-BigTowersLateHit",
      [0x39] = "SAS_MP-BigTower",
      [0x3A] = "SAS_MP-BigTowersLateHit",
      [0x3B] = "SAS_HP-BigTower",
      [0x3C] = "SAS_HP-BigTowersLateHit",
      [0x3D] = "SAS_LK-BigTyphoon",
      [0x3E] = "SAS_LK-BigTyphoon2ndHit",
      [0x3F] = "SAS_MK-BigTyphoon1st&3rdHit",
      [0x40] = "SAS_MK-BigTyphoon2ndHit",
      [0x41] = "SAS_ES-BigTyphoon",
      [0x42] = "SAS_Pursuit",
      [0x44] = "SAS_ES-BigtyphoontLateHit",
      [0x45] = "SAS_AirThrow",
      [0x46] = "SAS_ES-BigBlow1stHit",
      [0x47] = "SAS_ES-BigBlow2ndHit",
      [0x48] = "SAS_ES-BigBlow3rdHit",
      [0x49] = "SAS_ES-BigBrunch",
      [0x4A] = "SAS_ES-Pursuit",
      [0x4C] = "SAS_HK-BigTyphoon1st&3rdHit",
      [0x4D] = "SAS_HK-BigTyphoon2nd&4thHit",
      [0x4E] = "SAS_GC-BigTyphoon",
      [0x4F] = "SAS_GC-BigTyphoon2ndHit",
    },
  },

  -- PUSHBACK CURVES, decoded at 0x027DE4-0x027E04:
  --   curve = 0x0285DE + u16[0x0285DE + received_strength*2]
  --   each byte is that frame's pushback velocity, walked by
  --   Player.PUSHBACK_TIMER (0x164), and the run ENDS at the
  --   first NEGATIVE byte (the `bmi` at 0x027E04).
  --
  -- So remaining pushback frames = #curve - current index.
  --
  -- AND THAT IS THE WHOLE ANSWER. This comment used to warn about
  -- a further gap between the curve ending and the defender
  -- becoming actionable, 'measured (20/30/38), encoding UNKNOWN'.
  -- THERE IS NO SUCH GAP. docs/move-record-notes.md Phase 30
  -- settled it: the defender becomes actionable EXACTLY when the
  -- curve is exhausted, confirmed at the last stunned tick as
  -- index 11/16/20 against curve lengths 11/16/20, then 6/6
  -- across two defenders. The 20/30/38 figure was an artefact of
  -- the doubled clock (Phase 23) and should never have existed.
  -- Retracted here rather than deleted, because it sent a later
  -- session hunting a ROM encoding for a quantity that is not real.
  --
  -- ONE REAL CAVEAT REMAINS, and it is about WHEN not whether:
  -- the index sits PINNED at the full curve length until blockstun
  -- is nearly over, so `#curve - index` is exact only once the walk
  -- has started and must be withheld before that (Phase 31 measured
  -- +7 of overstatement from claiming it early).
  pushback_curves = {
    [0] = { 4, 4, 4, 4, 3, 3, 3, 2, 1, 1, 1 },   -- 11 frames
    [1] = { 3, 4, 4, 4, 5, 6, 6, 5, 4, 3, 2, 1, 1, 1, 1, 1 },   -- 16 frames
    [2] = { 4, 5, 6, 7, 8, 8, 8, 7, 6, 5, 4, 3, 2, 1, 1, 1, 1, 1, 1, 1 },   -- 20 frames
    [3] = { 10, 10, 10, 10, 10, 10, 10, 10, 9, 9, 8, 8, 7, 7, 6, 6, 5, 4, 3, 2, 2, 1, 1, 1 },   -- 24 frames
    [4] = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },   -- 24 frames
    [5] = { 6, 6, 6, 6, 5, 5, 5, 5, 4, 4, 3, 2, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },   -- 48 frames
    [6] = { 6, 6, 6, 5, 5, 5, 4, 4, 3, 3, 2, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },   -- 64 frames
    [7] = { 12, 14, 16, 16, 16, 16, 8, 8, 6, 6, 4, 4, 3, 3, 2, 2, 1, 1, 1, 1 },   -- 20 frames
  },

  -- ATTACK RECOVERY IS NOT A MOVE-RECORD FIELD -- it is the sum
  -- of the animation's own frame durations after the last active
  -- frame. SetPlayerAnimation (0x015092) loads frame+0x00 into the
  -- frame timer, and frames carrying an attack slot at +0x0A are
  -- the active window. That is why seven strength-scaling fields
  -- were searched and none encoded recovery: wrong structure.
  --
  -- VALIDATED 9/9 against the published Demitri frame data:
  -- ACTIVE frames match EXACTLY, startup differs by a constant +1
  -- and recovery by +2 (counting conventions -- the input frame,
  -- and returning to neutral).
  --
  -- NO TABLE IS EMITTED, AND THAT IS NO LONGER A GAP.
  --
  -- The old reason was a missing end-of-animation rule:
  -- +0x17 == 0xFF truncated Demitri 5HP to 12 ticks of recovery
  -- against a real 24, and 553 moves at that accuracy would have
  -- been worse than none. That rule was FOUND -- the terminator
  -- is +0x01, where 0x40 loops back and its duration COUNTS and
  -- 0x80 stops and its duration does NOT (docs/wakeup-decoded.md
  -- #14). box_tables_from_rom.py --check-phases now reproduces
  -- all ten published Demitri anchors exactly.
  --
  -- The reason there is still no table is different and better:
  -- ANIMATION BLOCKS LIVE ABOVE 0x100000, so a live memory.read*
  -- gets the correct view of them and Lua can walk the block
  -- itself -- see scripts/state/anim-block.lua. The data-view
  -- trap that forces the tables above into this generated file
  -- simply does not apply, and a generated copy would be one more
  -- thing to keep in agreement with the game.
  --
  -- So this tool AUDITS the live walk rather than feeding it, and
  -- the two are independent readers of the same bytes.
}
