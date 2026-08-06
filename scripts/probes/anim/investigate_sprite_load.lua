--[[
  INVESTIGATION: what does the sprite loader actually receive?

  Goal: establish the animation -> sprite/tile mapping, which is the
  missing piece for showing sprites next to hitboxes. It is NOT currently
  reverse engineered -- the annotations near the sprite structures are
  six speculative labels (?_LoadSpriteData, ?_DE_sprite_animation_struct,
  ?_DE_animation_sprite_offsets, sprite_data?_pointer_table) with no
  comments describing any layout. So this reads the machine rather than
  the map.

  Method: an exec hook on ?_LoadSpriteData (0x01AF9E) captures the m68k
  registers at entry -- the arguments, whatever they turn out to be --
  alongside the player's animation pointer and box ids read from RAM at
  the same moment. If a register consistently tracks the animation
  pointer, that is the link. If one holds an address in the
  sprite_data?_pointer_table region (0x267536), that is the table being
  indexed.

  This is the harness's CPU-observation path doing what it was built for:
  seeing a value the game computes and passes in a register, never
  storing it anywhere RAM watching could find.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/anim/investigate_sprite_load.lua \
      --log investigate_sprite_load.log --marker INVESTIGATE_SPRITE_LOAD_DONE --timeout 300

  EXPECT: `SUMMARY: 2 passed, 0 failed` -- `observed N ticks` and `watched
  values actually varied`, both from `Investigate.run`. Neither says anything
  about the sprite loader; they say the midjump savestate loaded and the scene
  moved. THE QUESTION IS ANSWERED BY THE LOG AND NOTHING SCORES IT.

  THE NON-VACUITY QUANTITY IS THE FIRST LINE OF THE ANALYSIS, and it is not one
  of the two checks:

    # rows with a sprite-loader hit: H of N

  `H == 0` short-circuits everything and the probe says so in three lines:
  either 0x01AF9E is not on the path this savestate exercises, or the label
  `?_LoadSpriteData` is wrong -- which is entirely possible, since it is one of
  the six speculative `?_` names this probe exists because of. A run reporting
  `2 passed, 0 failed` with `H == 0` has proved nothing and looks identical to
  one that worked. Read that line first, every time.

  A USEFUL RUN LOOKS LIKE, per captured register d0/d1/d2/a0/a1/a2:

    #   sl_aN: S samples, D distinct offsets from anim_ptr  <- EQUALS anim_ptr
    #   sl_aN: S samples, 1 distinct offsets from anim_ptr  <- constant offset
    #   sl_aN falls in the sprite_data?_pointer_table region (0x267536) on S samples

  Any register carrying `EQUALS anim_ptr` or a single constant offset over a
  useful sample count IS the link -- that is the finding, and it is the argument
  for the whole probe: a value the game computes and passes in a register,
  which no amount of RAM watching would find. A register landing in
  0x260000..0x280000 names the table being indexed.

  A NULL RESULT IS A RESULT: every register showing many distinct offsets and
  none in the table region means the arguments are not the animation pointer,
  and the link is somewhere else. State it that way rather than re-running.

  FAIL LOOKS LIKE: `watched values actually varied` failing -- the savestate did
  not load, or P1 is not animating, and `H` would be 0 for a rig reason rather
  than a code one. Note also that a single distinct offset over 2 samples is not
  a constant offset; the log prints the sample count next to it for exactly that
  reason.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE (`investigate_sprite_load.log` does
  not exist here). The hook has never been observed firing, so even `H > 0` is
  unestablished, and the target address is a `?_`-prefixed Ghidra guess rather
  than a verified entry point.
]]

local Investigate = require 'scripts.dev.investigate'
local MemoryMap   = require 'scripts.state.memory-map'

local P1 = MemoryMap.P1_BASE
local LOAD_SPRITE_DATA = 0x01AF9E

Investigate.run{
  name = "investigate_sprite_load",
  title = "what the sprite loader is handed, vs the animation pointer",
  savestate = "../dev-scripts/savestates/vsavj_p1_morrigan_midjump.fs",
  ticks = 600,
  cadence = "tick",

  watch = {
    anim_ptr = function() return memory.readdword(P1 + 0x1C) end,
    action   = function() return memory.readbyte(P1 + 0x102) end,
    atk_id   = function() return memory.readbyte(P1 + 0x0A) end,
  },

  exec = {
    -- Capture the whole register file at entry. Which register carries
    -- what is the open question, so nothing is assumed -- the analysis
    -- below looks for whichever one correlates.
    [LOAD_SPRITE_DATA] = function(regs)
      return {
        sl_d0 = regs.d0, sl_d1 = regs.d1, sl_d2 = regs.d2,
        sl_a0 = regs.a0, sl_a1 = regs.a1, sl_a2 = regs.a2,
        sl_hit = 1,
      }
    end,
  },

  analyze = function(rows, log)
    local hits = 0
    for _, r in ipairs(rows) do if r.sl_hit then hits = hits + 1 end end
    log(("# rows with a sprite-loader hit: %d of %d"):format(hits, #rows))
    if hits == 0 then
      log("# The hook never fired. Either 0x01AF9E is not on the path this")
      log("# savestate exercises, or the label is wrong. Try a state with a")
      log("# character actively animating, or hook a caller instead.")
      return
    end

    -- Which captured register tracks the animation pointer? Report the
    -- relationship rather than asserting one: equality, a constant
    -- offset, or neither.
    local regs = { "sl_d0", "sl_d1", "sl_d2", "sl_a0", "sl_a1", "sl_a2" }
    for _, name in ipairs(regs) do
      local equal, offsets, n = 0, {}, 0
      for _, r in ipairs(rows) do
        if r[name] and r.anim_ptr then
          n = n + 1
          if r[name] == r.anim_ptr then equal = equal + 1 end
          offsets[tostring(r[name] - r.anim_ptr)] = true
        end
      end
      if n > 0 then
        local distinct = 0
        for _ in pairs(offsets) do distinct = distinct + 1 end
        local note = ""
        if equal == n then note = "  <- EQUALS anim_ptr"
        elseif distinct == 1 then note = "  <- constant offset from anim_ptr"
        end
        log(("#   %s: %d samples, %d distinct offsets from anim_ptr%s")
          :format(name, n, distinct, note))
      end
    end

    -- Does any register point into the sprite pointer-table region?
    for _, name in ipairs(regs) do
      local inregion = 0
      for _, r in ipairs(rows) do
        local v = r[name]
        if v and v >= 0x260000 and v < 0x280000 then inregion = inregion + 1 end
      end
      if inregion > 0 then
        log(("#   %s falls in the sprite_data?_pointer_table region (0x267536) "
             .. "on %d samples"):format(name, inregion))
      end
    end
  end,
}
