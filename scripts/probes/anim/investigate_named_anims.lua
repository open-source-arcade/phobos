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
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/probes/anim/investigate_named_anims.lua \
      --log investigate_named_anims.log --marker NAMED_ANIMS_DONE --timeout 300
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
