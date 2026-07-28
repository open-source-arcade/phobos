--[[
  Every anim_table-shaped run in the ROM. DO NOT HAND-EDIT.
  Regenerate with: tools/anim_names_from_rom.py --write-candidates

  A candidate is a run of 16-bit offsets whose entries resolve to frame
  records pointing at 0x0002-headed sprite-list blocks -- the same structural
  test that found Gallon, who has no annotation at all.

  93 runs. 79 are not a main anim_table -- but that is a
  statement about which table they are, NOT about whether anyone owns them.

  45 of those resolve to a character's OWN secondary table, read
  from the character data tables at 0xBCE7A and its four siblings (Attacks
  0xBCEFA, Hurt 0xBCF7A, Throw 0xBCFFA, Projectile 0xBD07A). Those tables say
  outright which character each belongs to, so `table_char` and `table_kind`
  are facts, not inferences -- 0x114366 is Bulleta's Hurt table, full stop.

  A further 29 are not a table BASE but sit inside one character's
  table data (`inside_char` / `inside_kind`) -- still that character's, just
  reached partway in.

  That leaves 5 runs attributed to no character at all, and only those
  are candidates for content nobody has looked at. They sit well past Jedah:
  0x2776CA, 0x27775A, and the 0x2836C0 cluster.

  Why this matters: reading "unowned" as "unclaimed" sent a reader hunting for
  cut content in the ordinary hurt animations of half the roster. The runs are
  spread across all sixteen characters, so a sprite from any of them can turn
  up in a raw browse -- it is not one character's quirk.

  `nearest` and `distance` are HINTS ONLY. Adjacency is not ownership.
]]

local AnimCandidates = {}

AnimCandidates.RUNS = {
  { addr = 0x112C2C, entries = 46, owner = "BU", table_char = "BU", table_kind = "main", inside_char = nil, inside_kind = nil, label = "BU_anim_table", nearest = "BU", distance = 0x0 },
  { addr = 0x114366, entries = 110, owner = nil, table_char = "BU", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "Hurt", nearest = "BU", distance = 0x173A },
  { addr = 0x114458, entries = 45, owner = nil, table_char = "BU", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "BU", distance = 0x182C },
  { addr = 0x116E62, entries = 94, owner = nil, table_char = "BU", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "BU", distance = 0x4236 },
  { addr = 0x11DD7A, entries = 29, owner = nil, table_char = nil, table_kind = nil, inside_char = "BU", inside_kind = "Projectile", label = "", nearest = "BU", distance = 0xB14E },
  { addr = 0x12C2FE, entries = 49, owner = "DE", table_char = "DE", table_kind = "main", inside_char = nil, inside_kind = nil, label = "DE_anim_table", nearest = "DE", distance = 0x0 },
  { addr = 0x12D1AE, entries = 89, owner = nil, table_char = "DE", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "DE", distance = 0xEB0 },
  { addr = 0x12D1F6, entries = 23, owner = nil, table_char = nil, table_kind = nil, inside_char = "DE", inside_kind = "Attacks", label = "", nearest = "DE", distance = 0xEF8 },
  { addr = 0x1306C2, entries = 110, owner = nil, table_char = "DE", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "Hurt", nearest = "DE", distance = 0x43C4 },
  { addr = 0x1307B8, entries = 45, owner = nil, table_char = "DE", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "?", nearest = "DE", distance = 0x44BA },
  { addr = 0x13335C, entries = 25, owner = nil, table_char = nil, table_kind = nil, inside_char = "DE", inside_kind = "Throw", label = "", nearest = "DE", distance = 0x705E },
  { addr = 0x13B494, entries = 56, owner = "GA", table_char = "GA", table_kind = "main", inside_char = nil, inside_kind = nil, label = "GA_Projectile_Anim_Start", nearest = "GA", distance = 0x0 },
  { addr = 0x13D0C6, entries = 117, owner = nil, table_char = "GA", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "GA", distance = 0x1C32 },
  { addr = 0x13D10E, entries = 56, owner = nil, table_char = nil, table_kind = nil, inside_char = "GA", inside_kind = "Attacks", label = "", nearest = "GA", distance = 0x1C7A },
  { addr = 0x142672, entries = 110, owner = nil, table_char = "GA", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "Hurt", nearest = "GA", distance = 0x71DE },
  { addr = 0x142766, entries = 44, owner = nil, table_char = "GA", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "GA", distance = 0x72D2 },
  { addr = 0x1448C4, entries = 47, owner = nil, table_char = nil, table_kind = nil, inside_char = "GA", inside_kind = "Throw", label = "", nearest = "GA", distance = 0x9430 },
  { addr = 0x1451FE, entries = 44, owner = nil, table_char = nil, table_kind = nil, inside_char = "GA", inside_kind = "Projectile", label = "", nearest = "GA", distance = 0x9D6A },
  { addr = 0x150910, entries = 49, owner = "VI", table_char = "VI", table_kind = "main", inside_char = nil, inside_kind = nil, label = "VI_anim_table", nearest = "VI", distance = 0x0 },
  { addr = 0x151B5C, entries = 63, owner = nil, table_char = "VI", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "VI", distance = 0x124C },
  { addr = 0x151BEC, entries = 21, owner = nil, table_char = nil, table_kind = nil, inside_char = "VI", inside_kind = "Attacks", label = "", nearest = "VI", distance = 0x12DC },
  { addr = 0x15795A, entries = 110, owner = nil, table_char = "VI", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "VI", distance = 0x704A },
  { addr = 0x157A50, entries = 26, owner = nil, table_char = "VI", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "VI", distance = 0x7140 },
  { addr = 0x1643D2, entries = 57, owner = "ZA", table_char = "ZA", table_kind = "main", inside_char = nil, inside_kind = nil, label = "ZA_anim_table", nearest = "ZA", distance = 0x0 },
  { addr = 0x167398, entries = 30, owner = nil, table_char = "ZA", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "HZ", distance = 0x72 },
  { addr = 0x16C234, entries = 110, owner = nil, table_char = "ZA", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "HZ", distance = 0x4F0E },
  { addr = 0x16C32A, entries = 110, owner = nil, table_char = "HZ", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "HZ", distance = 0x5004 },
  { addr = 0x16C420, entries = 39, owner = nil, table_char = "ZA", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "HZ", distance = 0x50FA },
  { addr = 0x16E706, entries = 30, owner = nil, table_char = "HZ", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "HZ", distance = 0x73E0 },
  { addr = 0x16F9FE, entries = 22, owner = nil, table_char = nil, table_kind = nil, inside_char = "HZ", inside_kind = "Attacks", label = "", nearest = "HZ", distance = 0x86D8 },
  { addr = 0x178F38, entries = 56, owner = "MO", table_char = "MO", table_kind = "main", inside_char = nil, inside_kind = nil, label = "MO_anim_table", nearest = "MO", distance = 0x0 },
  { addr = 0x17D17C, entries = 91, owner = nil, table_char = "MO", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "MO", distance = 0x4244 },
  { addr = 0x17D1DC, entries = 21, owner = nil, table_char = nil, table_kind = nil, inside_char = "MO", inside_kind = "Attacks", label = "", nearest = "MO", distance = 0x42A4 },
  { addr = 0x18AF96, entries = 56, owner = "AN", table_char = "AN", table_kind = "main", inside_char = nil, inside_kind = nil, label = "AN_anim_table", nearest = "AN", distance = 0x0 },
  { addr = 0x18CB1C, entries = 110, owner = nil, table_char = "AN", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "AN", distance = 0x1B86 },
  { addr = 0x18CC12, entries = 44, owner = nil, table_char = "AN", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "AN", distance = 0x1C7C },
  { addr = 0x18EFEE, entries = 66, owner = nil, table_char = "AN", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "AN", distance = 0x4058 },
  { addr = 0x18F036, entries = 30, owner = nil, table_char = nil, table_kind = nil, inside_char = "AN", inside_kind = "Attacks", label = "", nearest = "AN", distance = 0x40A0 },
  { addr = 0x1968DA, entries = 30, owner = nil, table_char = nil, table_kind = nil, inside_char = "AN", inside_kind = "Projectile", label = "", nearest = "AN", distance = 0xB944 },
  { addr = 0x1B1934, entries = 40, owner = "FE", table_char = "FE", table_kind = "main", inside_char = nil, inside_kind = nil, label = "FE_anim_table", nearest = "FE", distance = 0x0 },
  { addr = 0x1B3CAC, entries = 111, owner = nil, table_char = "FE", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "FE", distance = 0x2378 },
  { addr = 0x1B3CF4, entries = 55, owner = nil, table_char = nil, table_kind = nil, inside_char = "FE", inside_kind = "Attacks", label = "", nearest = "FE", distance = 0x23C0 },
  { addr = 0x1B9430, entries = 110, owner = nil, table_char = "FE", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "FE", distance = 0x7AFC },
  { addr = 0x1B9526, entries = 47, owner = nil, table_char = "FE", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "FE", distance = 0x7BF2 },
  { addr = 0x1BBD8C, entries = 23, owner = nil, table_char = "FE", table_kind = "Projectile", inside_char = nil, inside_kind = nil, label = "Projectile", nearest = "BI", distance = 0x8EF2 },
  { addr = 0x1C4C7E, entries = 62, owner = "BI", table_char = "BI", table_kind = "main", inside_char = nil, inside_kind = nil, label = "BI_anim_table", nearest = "BI", distance = 0x0 },
  { addr = 0x1C6578, entries = 104, owner = nil, table_char = "BI", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "BI", distance = 0x18FA },
  { addr = 0x1C65C0, entries = 22, owner = nil, table_char = nil, table_kind = nil, inside_char = "BI", inside_kind = "Attacks", label = "", nearest = "BI", distance = 0x1942 },
  { addr = 0x1CBDBA, entries = 110, owner = nil, table_char = "BI", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "BI", distance = 0x713C },
  { addr = 0x1CBEAE, entries = 45, owner = nil, table_char = "BI", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "BI", distance = 0x7230 },
  { addr = 0x1D8E82, entries = 51, owner = "AU", table_char = "AU", table_kind = "main", inside_char = nil, inside_kind = nil, label = "AU_anim_table", nearest = "AU", distance = 0x0 },
  { addr = 0x1D8EEA, entries = 30, owner = nil, table_char = "AU", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "AU", distance = 0x68 },
  { addr = 0x1E0124, entries = 26, owner = nil, table_char = nil, table_kind = nil, inside_char = "AU", inside_kind = "Throw", label = "", nearest = "AU", distance = 0x72A2 },
  { addr = 0x1EC1A4, entries = 50, owner = "SA", table_char = "SA", table_kind = "main", inside_char = nil, inside_kind = nil, label = "SA_anim_table", nearest = "SA", distance = 0x0 },
  { addr = 0x1ED460, entries = 37, owner = nil, table_char = "SA", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "SA", distance = 0x12BC },
  { addr = 0x1EED80, entries = 32, owner = nil, table_char = "SA", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "SA", distance = 0x2BDC },
  { addr = 0x1F400A, entries = 41, owner = nil, table_char = nil, table_kind = nil, inside_char = "SA", inside_kind = "Attacks", label = "", nearest = "SA", distance = 0x7E66 },
  { addr = 0x1FC8C2, entries = 49, owner = "QB", table_char = "QB", table_kind = "main", inside_char = nil, inside_kind = nil, label = "QB_anim_table", nearest = "QB", distance = 0x0 },
  { addr = 0x1FE666, entries = 30, owner = nil, table_char = "QB", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "QB", distance = 0x1DA4 },
  { addr = 0x203AA2, entries = 110, owner = nil, table_char = "QB", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "QB", distance = 0x71E0 },
  { addr = 0x203AEA, entries = 24, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Hurt", label = "", nearest = "QB", distance = 0x7228 },
  { addr = 0x203B96, entries = 45, owner = nil, table_char = "QB", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "QB", distance = 0x72D4 },
  { addr = 0x206352, entries = 65, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Throw", label = "", nearest = "QB", distance = 0x9A90 },
  { addr = 0x2063F8, entries = 21, owner = nil, table_char = "QB", table_kind = "Projectile", inside_char = nil, inside_kind = nil, label = "Projectile", nearest = "QB", distance = 0x9B36 },
  { addr = 0x208234, entries = 32, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Projectile", label = "", nearest = "QB", distance = 0xB972 },
  { addr = 0x2089BA, entries = 68, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Projectile", label = "", nearest = "QB", distance = 0xC0F8 },
  { addr = 0x2089FA, entries = 37, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Projectile", label = "", nearest = "QB", distance = 0xC138 },
  { addr = 0x208A62, entries = 22, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Projectile", label = "", nearest = "QB", distance = 0xC1A0 },
  { addr = 0x208B22, entries = 25, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Projectile", label = "", nearest = "QB", distance = 0xC260 },
  { addr = 0x208B62, entries = 45, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Projectile", label = "", nearest = "QB", distance = 0xC2A0 },
  { addr = 0x20B1E0, entries = 168, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Projectile", label = "", nearest = "LE", distance = 0xC106 },
  { addr = 0x20B220, entries = 48, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Projectile", label = "", nearest = "LE", distance = 0xC0C6 },
  { addr = 0x20B290, entries = 58, owner = nil, table_char = nil, table_kind = nil, inside_char = "QB", inside_kind = "Projectile", label = "", nearest = "LE", distance = 0xC056 },
  { addr = 0x2172E6, entries = 28, owner = "LE", table_char = "LE", table_kind = "main", inside_char = nil, inside_kind = nil, label = "LE_anim_table", nearest = "LE", distance = 0x0 },
  { addr = 0x218B70, entries = 106, owner = nil, table_char = "LE", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "LE", distance = 0x188A },
  { addr = 0x21D932, entries = 110, owner = nil, table_char = "LE", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "LE", distance = 0x664C },
  { addr = 0x21DA28, entries = 45, owner = nil, table_char = "LE", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "LE", distance = 0x6742 },
  { addr = 0x21FD58, entries = 26, owner = nil, table_char = nil, table_kind = nil, inside_char = "LE", inside_kind = "Throw", label = "", nearest = "LE", distance = 0x8A72 },
  { addr = 0x21FDCA, entries = 80, owner = nil, table_char = "LE", table_kind = "Projectile", inside_char = nil, inside_kind = nil, label = "Projectile", nearest = "LE", distance = 0x8AE4 },
  { addr = 0x232644, entries = 98, owner = nil, table_char = "LI", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "LI", distance = 0x2CA6 },
  { addr = 0x23273C, entries = 37, owner = nil, table_char = "LI", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "LI", distance = 0x2D9E },
  { addr = 0x234914, entries = 110, owner = nil, table_char = "LI", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "LI", distance = 0x4F76 },
  { addr = 0x23A98A, entries = 36, owner = nil, table_char = nil, table_kind = nil, inside_char = "LI", inside_kind = "Attacks", label = "", nearest = "LI", distance = 0xAFEC },
  { addr = 0x248B88, entries = 32, owner = "JE", table_char = "JE", table_kind = "main", inside_char = nil, inside_kind = nil, label = "JE_anim_table", nearest = "JE", distance = 0x0 },
  { addr = 0x248BEC, entries = 110, owner = nil, table_char = "JE", table_kind = "Hurt", inside_char = nil, inside_kind = nil, label = "", nearest = "JE", distance = 0x64 },
  { addr = 0x248CE2, entries = 45, owner = nil, table_char = "JE", table_kind = "Throw", inside_char = nil, inside_kind = nil, label = "", nearest = "JE", distance = 0x15A },
  { addr = 0x24CAAC, entries = 53, owner = nil, table_char = "JE", table_kind = "Attacks", inside_char = nil, inside_kind = nil, label = "Attacks", nearest = "JE", distance = 0x3F24 },
  { addr = 0x250DFA, entries = 45, owner = nil, table_char = nil, table_kind = nil, inside_char = "JE", inside_kind = "Attacks", label = "", nearest = "JE", distance = 0x8272 },
  { addr = 0x2776CA, entries = 26, owner = nil, table_char = nil, table_kind = nil, inside_char = nil, inside_kind = nil, label = "Feast_of_the_Damned_Lookup_Table", nearest = "JE", distance = 0x2EB42 },
  { addr = 0x27775A, entries = 20, owner = nil, table_char = nil, table_kind = nil, inside_char = nil, inside_kind = nil, label = "Red_Thirst_Lookup_Table", nearest = "JE", distance = 0x2EBD2 },
  { addr = 0x2836C0, entries = 25, owner = nil, table_char = nil, table_kind = nil, inside_char = nil, inside_kind = nil, label = "", nearest = "JE", distance = 0x3AB38 },
  { addr = 0x283750, entries = 35, owner = nil, table_char = nil, table_kind = nil, inside_char = nil, inside_kind = nil, label = "", nearest = "JE", distance = 0x3ABC8 },
  { addr = 0x2837EC, entries = 55, owner = nil, table_char = nil, table_kind = nil, inside_char = nil, inside_kind = nil, label = "0x2836f8_?_offset_table", nearest = "JE", distance = 0x3AC64 },
}

--[[ Runs attributed to no character at all -- the actual leads.

  Distinct from unowned(), which merely means "not a main anim_table" and
  includes most of the roster's ordinary secondary animation data.
]]
function AnimCandidates.orphans()
  local out = {}
  for _, r in ipairs(AnimCandidates.RUNS) do
    if not r.owner and not r.table_char and not r.inside_char then
      out[#out + 1] = r
    end
  end
  return out
end

function AnimCandidates.unowned()
  local out = {}
  for _, r in ipairs(AnimCandidates.RUNS) do
    if not r.owner then out[#out + 1] = r end
  end
  return out
end

return AnimCandidates
