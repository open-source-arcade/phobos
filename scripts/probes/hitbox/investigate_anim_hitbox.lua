--[[
  INVESTIGATION: how animation state, hitbox pointer tables, and box
  dimensions relate.

  What is already known, from cps2-hitboxes.lua's own navigation (this is
  the runtime path the trainer already walks every frame -- reading it
  first rather than rediscovering it):

    player + 0x1C   animation pointer   (attack boxes carry one)
    player + 0x8C   attack box address table
    player + 0x0A   attack box id       (shifted left 5)
    player + 0x80/0x84/0x88   vulnerability box address tables
    player + 0x94/0x95/0x96   their ids  (shifted left 3)
    player + 0x90   pushbox table,  + 0x97 its id (shifted 3)

    box record = { val_x @0x0, val_y @0x2, rad_x @0x4, rad_y @0x6 }
                 -- centre and RADII, so width = 2*rad_x. Signed words.

  So a box address is  table_base + (id << shift), and the dimensions
  live in the four words there. The open questions this samples for:

    1. Does the animation pointer change in lockstep with the box ids,
       or independently? Lockstep would mean one animation frame implies
       one box set, which is what a frame-data table would need.
    2. How many distinct box-id values does one animation pointer take?
       More than one means the id is not a pure function of animation.
    3. Do the address TABLES move per animation, or only the ids into
       them? Fixed tables + varying id is a compact per-character table;
       moving tables suggests per-move data.
    4. Are dimensions stable across the frames of one animation, or do
       they change every tick?

  Sampled on the TICK cadence, so states that exist only inside a
  frameskipped tick are included -- the hitbox pipeline updates on ticks,
  not on displayed frames.

  Output: investigate_anim_hitbox.ndjson, one row per distinct state, for
  tools/anim_hitbox_report.py to correlate against ROM.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/hitbox/investigate_anim_hitbox.lua \
      --log investigate_anim_hitbox.log --marker INVESTIGATE_ANIM_HITBOX_DONE --timeout 300

  EXPECT: `SUMMARY: 2 passed, 0 failed`. BOTH ASSERTIONS BELONG TO
  `Investigate.run`, NOT TO THIS FILE, and neither is the answer:

    * `observed N ticks`
    * `watched values actually varied (N distinct states; 1 means the scene was
      static or the watches are wrong)`

  The second is the one that matters and it is the only thing standing between a
  broken rig and a confident-looking report -- a wrong savestate, a frozen
  scene, or a watch reading a dead address all produce ONE distinct state and an
  otherwise perfectly formatted answer. This probe watches from
  `vsavj_p1_morrigan_midjump.fs` for 900 ticks on the TICK cadence.

  THE FOUR QUESTIONS ARE ANSWERED BY LOG LINES, and no assertion scores them --
  which is correct for an `investigate_`, and is also why the count cannot be
  the pass condition. Read:

    # distinct animation pointers : A
    #   ...with >1 attack box id  : M
    # distinct attack tables      : T1
    # distinct vulnerability tbls : T2
    # distinct pushbox tables     : T3
    # animation pointers whose attack-box dims varied: V

  Q1/Q2 lockstep: `M == 0` means every animation pointer mapped to exactly one
  attack box id, which is what a frame-data table needs, and the probe prints
  `# OBSERVED: ...consistent with the id being a function of the animation`.
  `M > 0` means it is not, and the probe says so instead. Q3: `T1/T2/T3 == 1`
  is fixed tables with only the ids moving -- a compact per-character table;
  more than one means the tables move per animation and the data is per-move.
  Q4: `V == 0` is dimensions stable across the frames of one animation.

  A > 1 IS THE NON-VACUITY QUANTITY FOR THE FINDING, and it is not the same as
  the harness's `distinct states` check -- the watch set includes box dimensions
  and ids, so states can vary while the animation pointer does not. `A == 1`
  with 2 passed is a run that measured one animation frame, and `M == 0` over
  one pointer is not evidence of anything.

  FAIL LOOKS LIKE: `watched values actually varied` failing -- the midjump
  savestate did not load, or P1 is not who this assumes. And the trap worth
  naming: a clean `M == 0` over a small `A` reads exactly like a strong result.
  This is one character in one situation; the header says so and the log's own
  OBSERVED line says so. Do not generalise it without a second character.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE (`investigate_anim_hitbox.log` does
  not exist here), so every figure above is a shape, not a measurement. The
  navigation it rests on is `[MEASURED]` in the sense that cps2-hitboxes.lua
  walks those offsets every frame in the live trainer; the correlation this run
  is for has never been recorded.
]]

local Investigate = require 'scripts.dev.investigate'
local MemoryMap   = require 'scripts.state.memory-map'

local P1 = MemoryMap.P1_BASE

local rb  = memory.readbyte
local rw  = memory.readword
local rdw = memory.readdword

-- Attack boxes use id<<5; the others id<<3 (cps2-hitboxes.lua:77-82).
local function box_addr(table_ptr_off, id_off, shift)
  local base = rdw(P1 + table_ptr_off)
  local id = rb(P1 + id_off)
  if base == 0 or base == 0xFFFFFFFF then return nil, id end
  return base + id * (2 ^ shift), id
end

-- A box is four signed words: centre x/y then radii. Returned flat so a
-- change in any component shows up as a new state.
local function box_fields(addr)
  if not addr then return nil end
  local ok, x = pcall(memory.readwordsigned, addr)
  if not ok then return nil end
  return x,
    memory.readwordsigned(addr + 2),
    memory.readwordsigned(addr + 4),
    memory.readwordsigned(addr + 6)
end

local atk_x, atk_y, atk_rx, atk_ry

Investigate.run{
  name = "investigate_anim_hitbox",
  title = "animation pointer vs hitbox tables and box dimensions",
  savestate = "../dev-scripts/savestates/vsavj_p1_morrigan_midjump.fs",
  ticks = 900,
  cadence = "tick",
  require = { in_match = true },

  watch = {
    -- animation
    anim_ptr   = function() return rdw(P1 + 0x1C) end,
    action     = function() return rb(P1 + 0x102) end,

    -- the pointer tables themselves: do they move?
    atk_table  = function() return rdw(P1 + 0x8C) end,
    vul_table  = function() return rdw(P1 + 0x80) end,
    push_table = function() return rdw(P1 + 0x90) end,

    -- the ids indexing into them
    atk_id     = function() return rb(P1 + 0x0A) end,
    vul_id     = function() return rb(P1 + 0x94) end,
    push_id    = function() return rb(P1 + 0x97) end,

    -- resolved attack-box address and its dimensions
    atk_box    = function() local a = box_addr(0x8C, 0x0A, 5); return a end,
    atk_dims   = function()
      local a = box_addr(0x8C, 0x0A, 5)
      atk_x, atk_y, atk_rx, atk_ry = box_fields(a)
      if not atk_x then return nil end
      -- radii, so the drawn box is 2*rad wide/tall
      return string.format("%d,%d,%dx%d", atk_x, atk_y, atk_rx, atk_ry)
    end,
    push_dims  = function()
      local a = box_addr(0x90, 0x97, 3)
      local x, y, rx, ry = box_fields(a)
      if not x then return nil end
      return string.format("%d,%d,%dx%d", x, y, rx, ry)
    end,
  },

  analyze = function(rows, log)
    -- Question 1/2: is the box id a function of the animation pointer?
    local by_anim = {}
    local tables_seen = { atk = {}, vul = {}, push = {} }
    for _, r in ipairs(rows) do
      local a = r.anim_ptr
      by_anim[a] = by_anim[a] or {}
      by_anim[a][tostring(r.atk_id)] = true
      tables_seen.atk[tostring(r.atk_table)] = true
      tables_seen.vul[tostring(r.vul_table)] = true
      tables_seen.push[tostring(r.push_table)] = true
    end

    local n_anim, multi = 0, 0
    for _, ids in pairs(by_anim) do
      n_anim = n_anim + 1
      local c = 0
      for _ in pairs(ids) do c = c + 1 end
      if c > 1 then multi = multi + 1 end
    end

    local function count(t) local c = 0; for _ in pairs(t) do c = c + 1 end; return c end

    log(("# distinct animation pointers : %d"):format(n_anim))
    log(("#   ...with >1 attack box id  : %d"):format(multi))
    log(("# distinct attack tables      : %d"):format(count(tables_seen.atk)))
    log(("# distinct vulnerability tbls : %d"):format(count(tables_seen.vul)))
    log(("# distinct pushbox tables     : %d"):format(count(tables_seen.push)))

    -- Stated as an observation, not a conclusion: a 1:1 mapping over one
    -- character in one situation is suggestive, not proof.
    if n_anim > 0 and multi == 0 then
      log("# OBSERVED: every animation pointer mapped to exactly one attack")
      log("#   box id in this sample -- consistent with the id being a")
      log("#   function of the animation, which is what a frame-data table")
      log("#   would need. One character, one situation; not yet general.")
    elseif multi > 0 then
      log("# OBSERVED: some animation pointers took MORE than one box id,")
      log("#   so the id is not determined by the animation alone.")
    end

    -- Question 4: dimensions stable within an animation?
    local dims_per_anim = {}
    for _, r in ipairs(rows) do
      if r.atk_dims then
        dims_per_anim[r.anim_ptr] = dims_per_anim[r.anim_ptr] or {}
        dims_per_anim[r.anim_ptr][r.atk_dims] = true
      end
    end
    local varying = 0
    for _, d in pairs(dims_per_anim) do
      local c = 0; for _ in pairs(d) do c = c + 1 end
      if c > 1 then varying = varying + 1 end
    end
    log(("# animation pointers whose attack-box dims varied: %d"):format(varying))
  end,
}
