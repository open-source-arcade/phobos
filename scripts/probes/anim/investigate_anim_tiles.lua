--[[
  INVESTIGATION: does one animation pointer imply one set of sprite tiles?

  If yes, an animation table can be derived EMPIRICALLY -- no reverse
  engineering of the game's sprite structures needed, which is where this
  was stuck (the annotations for them are six ?_-prefixed guesses with no
  layout comments).

  The insight: the emulator already resolves animation -> tiles every
  frame in order to draw, and cps_obj_tap captures the result. Its header
  describes it as ground truth for "what tiles compose the on-screen
  sprites right now", taken from the hardware-faithful, 1-frame-lagged,
  double-buffered list -- i.e. what is actually on screen, which is the
  side of the frameskip question RAM alone cannot show.

  So: record the animation pointer and the objtap tile set together, per
  tick, and ask whether the mapping is a function.

  ATTRIBUTION. objtap captures EVERY on-screen object -- both players,
  projectiles, effects, HUD -- so P1's tiles are a subset and the whole
  scene is expected to vary independently of P1's animation. A first
  attempt filtered by screen proximity to P1, which failed: in a mirror
  match at close range, distance says almost nothing, and 25 of 25
  animation pointers came back with multiple tile sets that differed by
  only a tile or two -- neighbours drifting through the window.

  This groups by PALETTE instead, which is already in every captured
  entry and is what actually distinguishes one character's sprite from
  another's (including both sides of a mirror match). And it does not
  need to be told which palette is P1's: it tests EVERY palette for
  whether its tile set is a function of P1's animation pointer, and
  reports which ones are. The palette that tracks P1's animation is P1's
  by definition -- self-identifying rather than assumed.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/anim/investigate_anim_tiles.lua \
      --log investigate_anim_tiles.log --marker INVESTIGATE_ANIM_TILES_DONE --timeout 300

  EXPECT: `SUMMARY: 2 passed, 0 failed`. Both come from `Investigate.run` and
  neither scores the question: `observed N ticks`, and `watched values actually
  varied (N distinct states)`. The second is the rig check -- 1 distinct state
  means the midjump savestate did not load or the watches are reading dead
  addresses, and it produces a perfectly formatted wrong answer otherwise.

  THE ANSWER IS THE PER-PALETTE TABLE, AND IT IS NEVER ASSERTED:

    # palettes on screen: P
    #   palette  NNN : A anim_ptrs, M with >1 tile set   <- tile set is a
    #                                       FUNCTION of P1's animation
    # OBSERVED: K palette(s) whose tiles are determined by P1's animation ...

  A palette earns the FUNCTION marker only at `A >= 5 and M == 0` -- five or
  more distinct animation pointers with no pointer taking two tile sets. The
  `>= 5` is the guard that stops a palette that barely moved from qualifying,
  and it is the reason the marker means something.

  A PASS IS `K >= 1`. That is the self-identifying result the header argues for:
  the palette tracking P1's animation IS P1's sprite, and an animation -> tiles
  table can be swept from it. `K == 0` prints the alternative reading and is a
  legitimate outcome -- either +0x1C is not the animation identity, or one
  palette covers several objects at once.

  READ `palettes on screen` FIRST, AND DO NOT SKIP IT. `palettes on screen: 0`
  means objtap captured NOTHING, and every line below it is empty in exactly the
  same shape as a real negative result. That is not a finding about animation;
  it is the render question -- see investigate_named_anims.lua's header, which
  records the same trap `[OPEN]`: objtap harnesses may need
  `lemalta test --needs-render` AND a live Xvfb or Cps2ObjDraw never runs, while
  `lemalta doctor` still reports "fully provisioned". A healthy capture sees on
  the order of 18 palettes. The command above carries no `--needs-render`.

  `# objtap unavailable -- CPS2 driver with the tap built in?` is the third
  outcome and short-circuits the whole analysis: the build has no tap at all.

  FAIL LOOKS LIKE: `watched values actually varied` failing (static scene). The
  more dangerous non-failure is `palettes on screen: 0` reported alongside
  `2 passed, 0 failed` -- a green summary over an empty capture. Check that line
  before believing a `K == 0`.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE (`investigate_anim_tiles.log` does
  not exist here). The `18 palettes` figure above is `[MEASURED]` from this
  probe per docs/animation-mapping-handoff.md, cited there by
  investigate_named_anims.lua; it is not reproduced by any file on disk here.
]]

local Investigate = require 'scripts.dev.investigate'
local MemoryMap   = require 'scripts.state.memory-map'

local P1 = MemoryMap.P1_BASE

if objtap and objtap.enable then objtap.enable(1) end

-- Tiles of every captured object, and of those plausibly belonging to P1
-- (within a box around its on-screen position). Sorted+joined so the set
-- is comparable as a string.
-- Tiles grouped by palette: { [pal] = "t1,t2,..." }, plus the whole
-- scene and the object count.
local function tile_sets()
  if not objtap or not objtap.count then return nil, "no-objtap", 0 end
  local n = objtap.count() or 0
  if n == 0 then return {}, "", 0 end
  local by_pal, all = {}, {}
  for i = 0, n - 1 do
    local o = objtap.get(i)
    if o and o.tile then
      all[#all + 1] = o.tile
      local p = o.pal or -1
      by_pal[p] = by_pal[p] or {}
      table.insert(by_pal[p], o.tile)
    end
  end
  local out = {}
  for p, list in pairs(by_pal) do
    table.sort(list)
    out[p] = table.concat(list, ",")
  end
  table.sort(all)
  return out, table.concat(all, ","), n
end

local t_pal, t_all, t_n = {}, "", 0

Investigate.run{
  name = "investigate_anim_tiles",
  title = "animation pointer vs the sprite tiles actually drawn",
  savestate = "../dev-scripts/savestates/vsavj_p1_morrigan_midjump.fs",
  ticks = 900,
  cadence = "tick",

  watch = {
    anim_ptr = function() return memory.readdword(P1 + 0x1C) end,
    action   = function() return memory.readbyte(P1 + 0x102) end,
    tiles    = function() t_pal, t_all, t_n = tile_sets(); return t_all end,
    obj_count = function() return t_n end,
    -- Flattened per-palette sets, so a change in any palette's tiles
    -- registers as a new state and the row carries them all.
    pal_sets = function()
      if not t_pal then return "no-objtap" end
      local keys = {}
      for p in pairs(t_pal) do keys[#keys + 1] = p end
      table.sort(keys)
      local parts = {}
      for _, p in ipairs(keys) do
        parts[#parts + 1] = string.format("%d=%s", p, t_pal[p])
      end
      return table.concat(parts, ";")
    end,
  },

  analyze = function(rows, log)
    if rows[1] and rows[1].tiles == "no-objtap" then
      log("# objtap unavailable -- CPS2 driver with the tap built in?")
      return
    end

    -- Rebuild per-palette sets from the flattened column, then ask, for
    -- each palette independently: is its tile set a function of P1's
    -- animation pointer?
    local per_pal = {}          -- pal -> anim_ptr -> set of tile-strings
    local seen_pal = {}
    for _, r in ipairs(rows) do
      local flat = r.pal_sets
      if flat and flat ~= "" and flat ~= "no-objtap" then
        for pal, tiles in flat:gmatch("(%-?%d+)=([^;]*)") do
          pal = tonumber(pal)
          seen_pal[pal] = true
          per_pal[pal] = per_pal[pal] or {}
          per_pal[pal][r.anim_ptr] = per_pal[pal][r.anim_ptr] or {}
          per_pal[pal][r.anim_ptr][tiles] = true
        end
      end
    end

    local pals = {}
    for p in pairs(seen_pal) do pals[#pals + 1] = p end
    table.sort(pals)
    log(("# palettes on screen: %d"):format(#pals))

    local functional = {}
    for _, p in ipairs(pals) do
      local n, multi = 0, 0
      for _, sets in pairs(per_pal[p]) do
        n = n + 1
        local c = 0; for _ in pairs(sets) do c = c + 1 end
        if c > 1 then multi = multi + 1 end
      end
      local mark = ""
      if n >= 5 and multi == 0 then
        mark = "   <- tile set is a FUNCTION of P1's animation"
        functional[#functional + 1] = p
      end
      log(("#   palette %3d : %2d anim_ptrs, %2d with >1 tile set%s")
        :format(p, n, multi, mark))
    end

    if #functional > 0 then
      log(("# OBSERVED: %d palette(s) whose tiles are determined by P1's"):format(#functional))
      log("#   animation pointer. That is the self-identifying result: a")
      log("#   palette tracking P1's animation IS P1's sprite, without")
      log("#   having to assume which palette that is. An animation->tiles")
      log("#   table can be swept from this.")
    else
      log("# OBSERVED: no palette's tile set was a function of the animation")
      log("#   pointer. Either the pointer is not the animation identity, or")
      log("#   one palette covers several objects at once.")
    end
  end,
}
