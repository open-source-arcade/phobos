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

  A caveat this cannot dodge: objtap captures EVERY on-screen object --
  both players, projectiles, effects, HUD. P1's tiles are a subset. The
  analysis therefore reports the full-scene set AND a P1-position-filtered
  set, because attributing every tile to P1 is exactly the contamination
  that made the earlier sprite-loader run unusable.

  RUN:
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/investigate_anim_tiles.lua \
      --log investigate_anim_tiles.log --marker INVESTIGATE_ANIM_TILES_DONE --timeout 300
]]

local Investigate = require 'scripts.dev.investigate'
local MemoryMap   = require 'scripts.state.memory-map'

local P1 = MemoryMap.P1_BASE

if objtap and objtap.enable then objtap.enable(1) end

-- Tiles of every captured object, and of those plausibly belonging to P1
-- (within a box around its on-screen position). Sorted+joined so the set
-- is comparable as a string.
local function tile_sets()
  if not objtap or not objtap.count then return "no-objtap", "no-objtap", 0 end
  local n = objtap.count() or 0
  if n == 0 then return "", "", 0 end
  local all, mine = {}, {}
  local px = memory.readword(MemoryMap.addr(1, MemoryMap.Player.X_POS))
  for i = 0, n - 1 do
    local o = objtap.get(i)
    if o and o.tile then
      all[#all + 1] = o.tile
      -- Screen-space proximity is a heuristic, not ownership -- stated
      -- as such in the report rather than presented as P1's sprite.
      if o.x and math.abs(o.x - (px % 512)) < 80 then mine[#mine + 1] = o.tile end
    end
  end
  table.sort(all); table.sort(mine)
  return table.concat(all, ","), table.concat(mine, ","), n
end

local t_all, t_near, t_n = "", "", 0

Investigate.run{
  name = "investigate_anim_tiles",
  title = "animation pointer vs the sprite tiles actually drawn",
  savestate = "../dev-scripts/savestates/vsavj_p1_morrigan_midjump.fs",
  ticks = 900,
  cadence = "tick",

  watch = {
    anim_ptr = function() return memory.readdword(P1 + 0x1C) end,
    action   = function() return memory.readbyte(P1 + 0x102) end,
    tiles    = function() t_all, t_near, t_n = tile_sets(); return t_all end,
    tiles_near_p1 = function() return t_near end,
    obj_count = function() return t_n end,
  },

  analyze = function(rows, log)
    local function fn_check(field)
      local m, empty = {}, 0
      for _, r in ipairs(rows) do
        local v = r[field]
        if v == nil or v == "" then empty = empty + 1
        else
          m[r.anim_ptr] = m[r.anim_ptr] or {}
          m[r.anim_ptr][v] = true
        end
      end
      local n, multi, worst = 0, 0, 0
      for _, s in pairs(m) do
        n = n + 1
        local c = 0; for _ in pairs(s) do c = c + 1 end
        if c > 1 then multi = multi + 1 end
        if c > worst then worst = c end
      end
      return n, multi, worst, empty
    end

    if rows[1] and rows[1].tiles == "no-objtap" then
      log("# objtap unavailable -- is this a CPS2 driver, and is the tap built in?")
      return
    end

    local n1, m1, w1, e1 = fn_check("tiles")
    local n2, m2, w2, e2 = fn_check("tiles_near_p1")
    log(("# whole-scene tiles : %d anim_ptrs, %d with >1 tile set (worst %d), %d empty")
      :format(n1, m1, w1, e1))
    log(("# near-P1 tiles     : %d anim_ptrs, %d with >1 tile set (worst %d), %d empty")
      :format(n2, m2, w2, e2))

    -- The whole-scene set is EXPECTED to vary: it includes the opponent
    -- and effects moving independently. The near-P1 set is the one that
    -- would support an animation table.
    if n2 > 0 and m2 == 0 then
      log("# OBSERVED: every animation pointer mapped to exactly one near-P1")
      log("#   tile set. If that holds across characters and moves, an")
      log("#   animation->tiles table can be swept empirically.")
    elseif m2 > 0 then
      log(("# OBSERVED: %d of %d animation pointers took more than one near-P1")
        :format(m2, n2))
      log("#   tile set. Either the proximity filter is too crude, or the")
      log("#   tiles depend on more than the animation pointer alone.")
    end

    -- A sample, so the shape of the data is visible rather than only its
    -- summary statistics.
    local shown = 0
    for _, r in ipairs(rows) do
      if shown < 4 and r.tiles_near_p1 and r.tiles_near_p1 ~= "" then
        log(("#   anim 0x%X -> %d tiles: %s"):format(
          r.anim_ptr, select(2, r.tiles_near_p1:gsub(",", "")) + 1,
          r.tiles_near_p1:sub(1, 60)))
        shown = shown + 1
      end
    end
  end,
}
