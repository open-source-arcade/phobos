--[[
  Every anim_table-shaped run in the ROM. DO NOT HAND-EDIT.
  Regenerate with: tools/anim_names_from_rom.py --write-candidates

  A candidate is a run of 16-bit offsets whose entries resolve to frame
  records pointing at 0x0002-headed sprite-list blocks -- the same structural
  test that found Gallon, who has no annotation at all.

  93 runs, of which 79 have no owner. Some of those are other
  structures: the ~110-entry runs recurring near every character are a
  different kind (0x114366 is annotated `Hurt`). Others may be content nobody
  has looked at -- Dark Gallon and Oboro have CHAR_IDs and graphics-bank rows
  but no annotated table, and PalMod lists Anita and Phobos as unused units.

  `label` is the annotation AT that address, when there is one. Most runs
  without an OWNER are not orphans: a character has several tables and only
  the main one is called <XX>_anim_table. 0x114366 is annotated `Hurt` and is
  Bulleta's hurt animations -- real, owned, and merely not the table this
  index tracks.

  So "unowned" here means "not a main anim_table", NOT "unclaimed content".
  The genuinely interesting runs are the ones with no label AND no character
  nearby -- 0x2776CA and the 0x2836C0 cluster, which sit 0x2E000 to 0x3B000
  past Jedah.

  `nearest` and `distance` are HINTS ONLY. Adjacency is not ownership.
]]

local AnimCandidates = {}

AnimCandidates.RUNS = {
  { addr = 0x112C2C, entries = 46, owner = "BU", label = "BU_anim_table", nearest = "BU", distance = 0x0 },
  { addr = 0x114366, entries = 110, owner = nil, label = "Hurt", nearest = "BU", distance = 0x173A },
  { addr = 0x114458, entries = 45, owner = nil, label = "", nearest = "BU", distance = 0x182C },
  { addr = 0x116E62, entries = 94, owner = nil, label = "Attacks", nearest = "BU", distance = 0x4236 },
  { addr = 0x11DD7A, entries = 29, owner = nil, label = "", nearest = "BU", distance = 0xB14E },
  { addr = 0x12C2FE, entries = 49, owner = "DE", label = "DE_anim_table", nearest = "DE", distance = 0x0 },
  { addr = 0x12D1AE, entries = 89, owner = nil, label = "Attacks", nearest = "DE", distance = 0xEB0 },
  { addr = 0x12D1F6, entries = 23, owner = nil, label = "", nearest = "DE", distance = 0xEF8 },
  { addr = 0x1306C2, entries = 110, owner = nil, label = "Hurt", nearest = "DE", distance = 0x43C4 },
  { addr = 0x1307B8, entries = 45, owner = nil, label = "?", nearest = "DE", distance = 0x44BA },
  { addr = 0x13335C, entries = 25, owner = nil, label = "", nearest = "DE", distance = 0x705E },
  { addr = 0x13B494, entries = 56, owner = "GA", label = "GA_Projectile_Anim_Start", nearest = "GA", distance = 0x0 },
  { addr = 0x13D0C6, entries = 117, owner = nil, label = "Attacks", nearest = "GA", distance = 0x1C32 },
  { addr = 0x13D10E, entries = 56, owner = nil, label = "", nearest = "GA", distance = 0x1C7A },
  { addr = 0x142672, entries = 110, owner = nil, label = "Hurt", nearest = "GA", distance = 0x71DE },
  { addr = 0x142766, entries = 44, owner = nil, label = "", nearest = "GA", distance = 0x72D2 },
  { addr = 0x1448C4, entries = 47, owner = nil, label = "", nearest = "GA", distance = 0x9430 },
  { addr = 0x1451FE, entries = 44, owner = nil, label = "", nearest = "GA", distance = 0x9D6A },
  { addr = 0x150910, entries = 49, owner = "VI", label = "VI_anim_table", nearest = "VI", distance = 0x0 },
  { addr = 0x151B5C, entries = 63, owner = nil, label = "Attacks", nearest = "VI", distance = 0x124C },
  { addr = 0x151BEC, entries = 21, owner = nil, label = "", nearest = "VI", distance = 0x12DC },
  { addr = 0x15795A, entries = 110, owner = nil, label = "", nearest = "VI", distance = 0x704A },
  { addr = 0x157A50, entries = 26, owner = nil, label = "", nearest = "VI", distance = 0x7140 },
  { addr = 0x1643D2, entries = 57, owner = "ZA", label = "ZA_anim_table", nearest = "ZA", distance = 0x0 },
  { addr = 0x167398, entries = 30, owner = nil, label = "Attacks", nearest = "HZ", distance = 0x72 },
  { addr = 0x16C234, entries = 110, owner = nil, label = "", nearest = "HZ", distance = 0x4F0E },
  { addr = 0x16C32A, entries = 110, owner = nil, label = "", nearest = "HZ", distance = 0x5004 },
  { addr = 0x16C420, entries = 39, owner = nil, label = "", nearest = "HZ", distance = 0x50FA },
  { addr = 0x16E706, entries = 30, owner = nil, label = "Attacks", nearest = "HZ", distance = 0x73E0 },
  { addr = 0x16F9FE, entries = 22, owner = nil, label = "", nearest = "HZ", distance = 0x86D8 },
  { addr = 0x178F38, entries = 56, owner = "MO", label = "MO_anim_table", nearest = "MO", distance = 0x0 },
  { addr = 0x17D17C, entries = 91, owner = nil, label = "Attacks", nearest = "MO", distance = 0x4244 },
  { addr = 0x17D1DC, entries = 21, owner = nil, label = "", nearest = "MO", distance = 0x42A4 },
  { addr = 0x18AF96, entries = 56, owner = "AN", label = "AN_anim_table", nearest = "AN", distance = 0x0 },
  { addr = 0x18CB1C, entries = 110, owner = nil, label = "", nearest = "AN", distance = 0x1B86 },
  { addr = 0x18CC12, entries = 44, owner = nil, label = "", nearest = "AN", distance = 0x1C7C },
  { addr = 0x18EFEE, entries = 66, owner = nil, label = "Attacks", nearest = "AN", distance = 0x4058 },
  { addr = 0x18F036, entries = 30, owner = nil, label = "", nearest = "AN", distance = 0x40A0 },
  { addr = 0x1968DA, entries = 30, owner = nil, label = "", nearest = "AN", distance = 0xB944 },
  { addr = 0x1B1934, entries = 40, owner = "FE", label = "FE_anim_table", nearest = "FE", distance = 0x0 },
  { addr = 0x1B3CAC, entries = 111, owner = nil, label = "Attacks", nearest = "FE", distance = 0x2378 },
  { addr = 0x1B3CF4, entries = 55, owner = nil, label = "", nearest = "FE", distance = 0x23C0 },
  { addr = 0x1B9430, entries = 110, owner = nil, label = "", nearest = "FE", distance = 0x7AFC },
  { addr = 0x1B9526, entries = 47, owner = nil, label = "", nearest = "FE", distance = 0x7BF2 },
  { addr = 0x1BBD8C, entries = 23, owner = nil, label = "Projectile", nearest = "BI", distance = 0x8EF2 },
  { addr = 0x1C4C7E, entries = 62, owner = "BI", label = "BI_anim_table", nearest = "BI", distance = 0x0 },
  { addr = 0x1C6578, entries = 104, owner = nil, label = "Attacks", nearest = "BI", distance = 0x18FA },
  { addr = 0x1C65C0, entries = 22, owner = nil, label = "", nearest = "BI", distance = 0x1942 },
  { addr = 0x1CBDBA, entries = 110, owner = nil, label = "", nearest = "BI", distance = 0x713C },
  { addr = 0x1CBEAE, entries = 45, owner = nil, label = "", nearest = "BI", distance = 0x7230 },
  { addr = 0x1D8E82, entries = 51, owner = "AU", label = "AU_anim_table", nearest = "AU", distance = 0x0 },
  { addr = 0x1D8EEA, entries = 30, owner = nil, label = "Attacks", nearest = "AU", distance = 0x68 },
  { addr = 0x1E0124, entries = 26, owner = nil, label = "", nearest = "AU", distance = 0x72A2 },
  { addr = 0x1EC1A4, entries = 50, owner = "SA", label = "SA_anim_table", nearest = "SA", distance = 0x0 },
  { addr = 0x1ED460, entries = 37, owner = nil, label = "", nearest = "SA", distance = 0x12BC },
  { addr = 0x1EED80, entries = 32, owner = nil, label = "Attacks", nearest = "SA", distance = 0x2BDC },
  { addr = 0x1F400A, entries = 41, owner = nil, label = "", nearest = "SA", distance = 0x7E66 },
  { addr = 0x1FC8C2, entries = 49, owner = "QB", label = "QB_anim_table", nearest = "QB", distance = 0x0 },
  { addr = 0x1FE666, entries = 30, owner = nil, label = "Attacks", nearest = "QB", distance = 0x1DA4 },
  { addr = 0x203AA2, entries = 110, owner = nil, label = "", nearest = "QB", distance = 0x71E0 },
  { addr = 0x203AEA, entries = 24, owner = nil, label = "", nearest = "QB", distance = 0x7228 },
  { addr = 0x203B96, entries = 45, owner = nil, label = "", nearest = "QB", distance = 0x72D4 },
  { addr = 0x206352, entries = 65, owner = nil, label = "", nearest = "QB", distance = 0x9A90 },
  { addr = 0x2063F8, entries = 21, owner = nil, label = "Projectile", nearest = "QB", distance = 0x9B36 },
  { addr = 0x208234, entries = 32, owner = nil, label = "", nearest = "QB", distance = 0xB972 },
  { addr = 0x2089BA, entries = 68, owner = nil, label = "", nearest = "QB", distance = 0xC0F8 },
  { addr = 0x2089FA, entries = 37, owner = nil, label = "", nearest = "QB", distance = 0xC138 },
  { addr = 0x208A62, entries = 22, owner = nil, label = "", nearest = "QB", distance = 0xC1A0 },
  { addr = 0x208B22, entries = 25, owner = nil, label = "", nearest = "QB", distance = 0xC260 },
  { addr = 0x208B62, entries = 45, owner = nil, label = "", nearest = "QB", distance = 0xC2A0 },
  { addr = 0x20B1E0, entries = 168, owner = nil, label = "", nearest = "LE", distance = 0xC106 },
  { addr = 0x20B220, entries = 48, owner = nil, label = "", nearest = "LE", distance = 0xC0C6 },
  { addr = 0x20B290, entries = 58, owner = nil, label = "", nearest = "LE", distance = 0xC056 },
  { addr = 0x2172E6, entries = 28, owner = "LE", label = "LE_anim_table", nearest = "LE", distance = 0x0 },
  { addr = 0x218B70, entries = 106, owner = nil, label = "Attacks", nearest = "LE", distance = 0x188A },
  { addr = 0x21D932, entries = 110, owner = nil, label = "", nearest = "LE", distance = 0x664C },
  { addr = 0x21DA28, entries = 45, owner = nil, label = "", nearest = "LE", distance = 0x6742 },
  { addr = 0x21FD58, entries = 26, owner = nil, label = "", nearest = "LE", distance = 0x8A72 },
  { addr = 0x21FDCA, entries = 80, owner = nil, label = "Projectile", nearest = "LE", distance = 0x8AE4 },
  { addr = 0x232644, entries = 98, owner = nil, label = "", nearest = "LI", distance = 0x2CA6 },
  { addr = 0x23273C, entries = 37, owner = nil, label = "", nearest = "LI", distance = 0x2D9E },
  { addr = 0x234914, entries = 110, owner = nil, label = "Attacks", nearest = "LI", distance = 0x4F76 },
  { addr = 0x23A98A, entries = 36, owner = nil, label = "", nearest = "LI", distance = 0xAFEC },
  { addr = 0x248B88, entries = 32, owner = "JE", label = "JE_anim_table", nearest = "JE", distance = 0x0 },
  { addr = 0x248BEC, entries = 110, owner = nil, label = "", nearest = "JE", distance = 0x64 },
  { addr = 0x248CE2, entries = 45, owner = nil, label = "", nearest = "JE", distance = 0x15A },
  { addr = 0x24CAAC, entries = 53, owner = nil, label = "Attacks", nearest = "JE", distance = 0x3F24 },
  { addr = 0x250DFA, entries = 45, owner = nil, label = "", nearest = "JE", distance = 0x8272 },
  { addr = 0x2776CA, entries = 26, owner = nil, label = "Feast_of_the_Damned_Lookup_Table", nearest = "JE", distance = 0x2EB42 },
  { addr = 0x27775A, entries = 20, owner = nil, label = "Red_Thirst_Lookup_Table", nearest = "JE", distance = 0x2EBD2 },
  { addr = 0x2836C0, entries = 25, owner = nil, label = "", nearest = "JE", distance = 0x3AB38 },
  { addr = 0x283750, entries = 35, owner = nil, label = "", nearest = "JE", distance = 0x3ABC8 },
  { addr = 0x2837EC, entries = 55, owner = nil, label = "0x2836f8_?_offset_table", nearest = "JE", distance = 0x3AC64 },
}

function AnimCandidates.unowned()
  local out = {}
  for _, r in ipairs(AnimCandidates.RUNS) do
    if not r.owner then out[#out + 1] = r end
  end
  return out
end

return AnimCandidates
