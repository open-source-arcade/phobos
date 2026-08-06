--[[
  INVESTIGATION: label animation pointers with the move that produced them.

  Everything so far derives an animation -> tiles table keyed by an
  ANONYMOUS pointer. Driving known inputs and recording which pointers
  appear during each gives those pointers NAMES -- idle, walk forward,
  walk back, crouch, jump, dash -- which is what turns the table into
  something a trainer can use.

  Cheap because the basics are unambiguous: hold forward and whatever
  animates is the walk cycle. No move list, no frame data, no RE.

  Input driving works here because this does NOT load the training stack
  -- the stack's controller overwrites the pad, which is why an earlier
  probe's inputs never reached the game. A bare harness drives normally
  (the same reason the savestate sweep works).

  Tiles come from cps_obj_tap grouped by palette, and the palette group
  is DISCOVERED rather than assumed (scripts/state/sprite-map.lua): the
  palettes whose tiles track P1's animation are P1's sprite.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/anim/investigate_named_anims.lua \
      --log investigate_named_anims.log --marker NAMED_ANIMS_DONE --timeout 300

  EXPECT, and read this before running it: THIS PROBE AS WRITTEN IS KNOWN TO
  FAIL ITS SECOND CHECK. docs/animation-mapping-handoff.md records it as
  `[OPEN]`: "investigate_named_anims.lua returns no palette group. It samples
  from match start, through the round-start freeze, so P1's palette is
  constant and sprite-map's 'must vary' guard correctly refuses it." That
  guard is MIN_DISTINCT_SETS in scripts/state/sprite-map.lua -- a palette
  whose tiles never change is a CONSTANT function of the animation pointer,
  and would sail through a no-ambiguity test while carrying no information
  about the character at all.

  So the current expected result is SUMMARY: 2 passed, 1 failed, and the
  failing line is:

    # FAIL discovered a palette group (none -- P1 never animated?)

  A run reporting 3 passed means either the sampling was fixed or the rig
  differs -- say which, and update this header. The documented fix, if this
  path is wanted again: gate sampling on the game's own state
  (scripts/state/game-phase.lua; annotation 0x12D is "In-Match, No Active
  Battle Indicator", precisely the round-start freeze) rather than on a tick
  count -- wait for a live battle plus ~120 frames, then sample.

  THE COMMAND ABOVE CARRIES NO --needs-render, AND objtap MAY THEREFORE SEE
  NOTHING. The same doc's second, unruled-out hypothesis for the empty
  palette group is that objtap harnesses need `lemalta test --needs-render`
  AND a live Xvfb, or Cps2ObjDraw never runs and the harness silently
  captures ZERO objects -- while `lemalta doctor` still reports "fully
  provisioned" with no Xvfb installed. Confirm the run had render before
  attributing an empty group to the round-start freeze. [OPEN]

  THE NON-VACUITY QUANTITY IS NOT THE FIRST CHECK. `#obs > 0` counts TICKS,
  not captures: a row is appended on every sampled tick whether or not objtap
  returned a single object, so it passes at exactly the same rate on a run
  that saw nothing. Judge on the line above it instead:

    # observations: 390   palettes seen: N

  390 is fixed by construction (510 phase ticks minus five 24-tick settles),
  so it says only that the phase machine ran to the end. `palettes seen: 0`
  is the signature of objtap capturing nothing at all, and is what an empty
  palette group looks like when the cause is render rather than the freeze.
  A healthy capture sees on the order of 18 palettes on screen
  (investigate_anim_tiles.lua, same doc).

  THE PART THAT WORKS, AND THE REASON TO RUN THIS AT ALL, IS THE POINTER
  TABLE -- WHICH IS LOGGED AND NEVER ASSERTED. Morrigan, `[MEASURED]` in
  docs/animation-mapping-handoff.md under "The animation pointer is at
  player + 0x1C". The log prints one line per move,
  "<name> <n> pointers (<new>): <first four in hex> ...", and these are the
  counts and first pointers to match:

    idle        9 pointers, first 0x17902E
    walk_fwd   12 pointers, first 0x1791CA
    walk_back  12 pointers, first 0x17940E
    crouch      7 pointers, first 0x17965A
    jump_up     9 pointers, first 0x1799C2
    jump_fwd    9 pointers, first 0x179796

  58 pointers, ZERO SHARED between moves -- so every move's "(N new)" figure
  must equal its pointer count. Each move is a contiguous ascending block at
  a 0x18 stride, i.e. an animation is an array of 24-byte frame records and
  each move owns one run of them. The frame counts match intuition: a
  9-frame idle, a 12-frame walk cycle.

  FAIL LOOKS LIKE: a move reporting "1 pointers", which is P1 frozen and the
  whole run measuring the round-start freeze; a "(0 new)" on anything after
  idle, i.e. two moves sharing pointers, which means the 24-tick settle was
  too short and the previous animation got attributed to the next move; a
  nonzero conflict count, which means one animation pointer mapped to two
  different tile sets and the table cannot be trusted; or pointers within a
  move that do not ascend in 0x18 steps, which breaks the frame-record
  reading rather than just this run.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local SpriteMap = require 'scripts.state.sprite-map'

local P1 = MemoryMap.P1_BASE

local run = Dev.begin{
  title = "name animation pointers by the move that produced them",
  log = "investigate_named_anims.log",
  marker = "NAMED_ANIMS_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_morrigan.fs",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

if objtap and objtap.enable then objtap.enable(1) end

-- Held for `ticks` each. Settle frames between phases let the previous
-- animation finish, so its pointers are not attributed to the next move.
local PHASES = {
  { name = "idle",       ticks = 90,  keys = {} },
  { name = "walk_fwd",   ticks = 90,  keys = { "P1 Right" } },
  { name = "walk_back",  ticks = 90,  keys = { "P1 Left" } },
  { name = "crouch",     ticks = 60,  keys = { "P1 Down" } },
  { name = "jump_up",    ticks = 90,  keys = { "P1 Up" } },
  { name = "jump_fwd",   ticks = 90,  keys = { "P1 Up", "P1 Right" } },
}
local SETTLE = 24

local function pal_tiles()
  if not objtap or not objtap.count then return {} end
  local n = objtap.count() or 0
  local by = {}
  for i = 0, n - 1 do
    local o = objtap.get(i)
    if o and o.tile then
      local p = o.pal or -1
      by[p] = by[p] or {}
      table.insert(by[p], o.tile)
    end
  end
  local out = {}
  for p, list in pairs(by) do table.sort(list); out[p] = table.concat(list, ",") end
  return out
end

local obs, per_phase = {}, {}
local pi, pframe, settling = 1, 0, 0

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local done = false
frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  local ph = PHASES[pi]
  if not ph then return end

  -- Drive every tick: releasing between ticks would read as tapping.
  local set = {}
  for _, k in ipairs(ph.keys) do set[key(k)] = true end
  pcall(joypad.set, set)

  pframe = pframe + 1
  if settling > 0 then settling = settling - 1; return end

  local anim = memory.readdword(P1 + 0x1C)
  local pt = pal_tiles()
  obs[#obs + 1] = { anim = anim, pal_tiles = pt }
  per_phase[ph.name] = per_phase[ph.name] or {}
  per_phase[ph.name][anim] = (per_phase[ph.name][anim] or 0) + 1

  if pframe >= ph.ticks then
    pi, pframe, settling = pi + 1, 0, SETTLE
    if not PHASES[pi] then
      done = true
      -- ---- analysis ----
      local group, report = SpriteMap.discover_group(obs)
      log(("# observations: %d   palettes seen: %d"):format(#obs, #report))
      log(("# P1 palette group (discovered): %s"):format(
        #group > 0 and table.concat(group, ",") or "NONE"))

      local tbl, conflicts = SpriteMap.build_table(obs, group)
      log(("# animation table: %d entries, %d conflicts")
        :format(SpriteMap.size(tbl), conflicts))

      log("# animation pointers by move:")
      local names = {}
      for _, p in ipairs(PHASES) do names[#names + 1] = p.name end
      local seen_before = {}
      for _, nm in ipairs(names) do
        local m = per_phase[nm] or {}
        local ptrs, uniq = {}, 0
        for a in pairs(m) do
          ptrs[#ptrs + 1] = a
          if not seen_before[a] then uniq = uniq + 1 end
        end
        table.sort(ptrs)
        for _, a in ipairs(ptrs) do seen_before[a] = true end
        local shown = {}
        for i = 1, math.min(#ptrs, 4) do shown[i] = string.format("0x%X", ptrs[i]) end
        log(("#   %-10s %2d pointers (%d new): %s%s"):format(
          nm, #ptrs, uniq, table.concat(shown, " "), #ptrs > 4 and " ..." or ""))
      end

      Dev.check(run, #obs > 0, ("collected %d observations"):format(#obs))
      Dev.check(run, #group > 0,
        ("discovered a palette group (%s)"):format(
          #group > 0 and table.concat(group, ",") or "none -- P1 never animated?"))
      Dev.check(run, conflicts == 0,
        ("animation->tiles is consistent (%d conflicts)"):format(conflicts))
      Dev.finish(run)
    end
  end
end)
