--[[
  Deriving an animation -> sprite-tiles table empirically, per character.

  WHY THIS IS DERIVED AND NOT DECODED. The game's own sprite structures
  are barely reverse engineered -- vsav-knowledge and the Ghidra
  annotations have six ?_-prefixed guesses (?_LoadSpriteData,
  ?_DE_sprite_animation_struct, ?_DE_animation_sprite_offsets,
  sprite_data?_pointer_table) with no layout comments, unlike frameskip
  (fully documented, decodable in one ROM read) or the hitbox pointer
  chain (already navigated by cps2-hitboxes.lua). So instead of decoding
  the tables, this reads the answer the EMULATOR computes: cps_obj_tap
  captures every on-screen object's tile, palette, position and size per
  frame, from the hardware-faithful double-buffered list. The mapping is
  observed, not inferred.

  THE PALETTE-GROUP PROBLEM, and why it is discovered rather than
  configured. objtap sees every object -- both players, projectiles,
  effects, HUD. Attributing tiles to P1 by screen proximity FAILS (in a
  mirror match at close range it is nearly meaningless: 0 of 25
  animation pointers resolved). Palette works, because a character's
  sprite uses its own palettes:

    measured, Morrigan mid-jump, 900 ticks, 18 palettes on screen --
    5 of them (1, 22, 24, 25, 26) had tile sets that were a PERFECT
    function of P1's animation pointer, 25 of 25 pointers unambiguous;
    the other 13 ranged from 14 to 22 multi-valued, as scenery should.

  Note FIVE, not one: a CPS2 character is composed from several palettes
  (body, effects -- Morrigan's wings/bats are separately palettized). So
  "P1's sprite" is a palette GROUP, it differs per character, and it must
  be discovered per character rather than hardcoded. That is what
  discover_group does.

  Pure: no emulator globals. Callers feed it observations; this decides
  what they mean.
]]

local SpriteMap = {}

-- Minimum distinct animation pointers before a palette's consistency
-- means anything. With one or two observations everything looks like a
-- function, which would silently promote scenery into the group.
local MIN_POINTERS = 5

-- A palette must also VARY across animations to be part of the sprite.
-- Consistency alone is not evidence: a palette whose tiles never change
-- -- a static HUD element, an unmoving background layer -- is a CONSTANT
-- function of the animation pointer and would pass a
-- "no ambiguity" test perfectly while carrying no information about the
-- character at all. Found by testing rather than by inspection.
local MIN_DISTINCT_SETS = 2

-- obs: array of { anim = <pointer>, pal_tiles = { [pal] = "t,t,t" } }
--
-- Returns:
--   group   sorted array of palettes whose tiles are a function of anim
--   report  per-palette { pal, pointers, ambiguous, functional }
function SpriteMap.discover_group(obs)
  local per_pal = {}
  for _, o in ipairs(obs) do
    for pal, tiles in pairs(o.pal_tiles or {}) do
      per_pal[pal] = per_pal[pal] or {}
      per_pal[pal][o.anim] = per_pal[pal][o.anim] or {}
      per_pal[pal][o.anim][tiles] = true
    end
  end

  local report, group = {}, {}
  for pal, by_anim in pairs(per_pal) do
    local pointers, ambiguous = 0, 0
    local all_sets = {}
    for _, sets in pairs(by_anim) do
      pointers = pointers + 1
      local c = 0
      for tiles in pairs(sets) do c = c + 1; all_sets[tiles] = true end
      if c > 1 then ambiguous = ambiguous + 1 end
    end
    local distinct = 0
    for _ in pairs(all_sets) do distinct = distinct + 1 end
    local functional = (pointers >= MIN_POINTERS and ambiguous == 0
                        and distinct >= MIN_DISTINCT_SETS)
    report[#report + 1] = { pal = pal, pointers = pointers,
                            ambiguous = ambiguous, distinct = distinct,
                            functional = functional }
    if functional then group[#group + 1] = pal end
  end
  table.sort(group)
  table.sort(report, function(a, b) return a.pal < b.pal end)
  return group, report
end

-- Build the animation table from observations, keeping only the palettes
-- in `group`. Returns { [anim] = { tiles = "...", palettes = {...}, n } }
-- plus a conflicts count -- which must be 0 for the table to be trusted.
function SpriteMap.build_table(obs, group)
  local want = {}
  for _, p in ipairs(group) do want[p] = true end

  local out, conflicts = {}, 0
  for _, o in ipairs(obs) do
    local parts = {}
    for pal, tiles in pairs(o.pal_tiles or {}) do
      if want[pal] and tiles ~= "" then
        parts[#parts + 1] = string.format("%d=%s", pal, tiles)
      end
    end
    table.sort(parts)
    local key = table.concat(parts, ";")
    if key ~= "" then
      local prev = out[o.anim]
      if prev == nil then
        local n = 1
        for _ in key:gmatch(",") do n = n + 1 end
        out[o.anim] = { tiles = key, n = n }
      elseif prev.tiles ~= key then
        -- Recorded, never silently overwritten: a conflict means the
        -- group is wrong or the animation pointer is not the full
        -- identity, and a table built over it would be quietly false.
        conflicts = conflicts + 1
        prev.conflicted = true
      end
    end
  end
  return out, conflicts
end

-- How many distinct animations the table covers.
function SpriteMap.size(tbl)
  local n = 0
  for _ in pairs(tbl) do n = n + 1 end
  return n
end

return SpriteMap
