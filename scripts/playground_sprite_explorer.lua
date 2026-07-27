--[[
  PLAYGROUND: explore sprites against the animation database, live.

      lemalta --lua playground_sprite_explorer training

  (--lua takes a path or a fuzzy substring of scripts/ + dev-scripts/, and is
  a TOP-LEVEL option, so it precedes the subcommand.)

  Not a test. There is no marker, no pass/fail, and it never finishes -- it
  loads the normal trainer and adds a panel you can sit in front of while
  playing.

  WHAT IT SHOWS. Every tick it reads the live animation cursor
  (0xFF841C / 0xFF8C1C), names it against scripts/state/anim-names.lua, and
  shows the move, the frame within it, the sprite-list block that frame draws,
  and every piece in that block.

  WHAT MAKES IT A CHECK. The database comes from ROM; cps_obj_tap reports what
  the hardware was actually handed. Two independent sources for the same
  frame, so the panel colours each piece by whether it is genuinely on screen
  -- green agree, red missing. A move whose pieces are all red is not being
  drawn by this player, which usually means the tile page was misresolved or
  the pointer belongs to somebody else.

  DEMITRI. The database currently covers Demitri only, because he is the
  character the Ghidra annotations name (111 blocks). On anyone else every
  pointer reads UNNAMED -- that is honest, not broken. Regenerate wider with
  `tools/anim_names_from_rom.py --write` once more characters are annotated.

  CONTROLS: [F] freeze, [P] swap player.
]]

local MemoryMap     = require 'scripts.state.memory-map'
local SpriteExplorer = require 'scripts.dev.sprite-explorer'
local AnimNames     = require 'scripts.state.anim-names'

local ui = { frozen = false, show_p2 = false, seen = {} }
local state = { player = "P1", ptr = 0, prev_ptr = nil, screen = {} }

-- objtap is the whole point of the cross-check; without it the panel can
-- still name the animation but cannot verify a single piece.
local tap_ok = false
if objtap and objtap.enable then
  tap_ok = pcall(objtap.enable, 1)
end

local function objects()
  if not (tap_ok and objtap and objtap.count) then return {} end
  local n = objtap.count() or 0
  local out = {}
  for i = 0, n - 1 do
    local o = objtap.get(i)
    if o then out[#out + 1] = o end
  end
  return out
end

--[[ Sample on the TICK clock, cross-check on the FRAME clock.

  The animation pointer advances per logic tick, so it must be read every
  tick or transitions are missed. cps_obj_tap, though, only reflects frames
  that were actually DRAWN -- on a skipped tick its contents belong to the
  previous drawn frame. Comparing the current frame's pieces against a stale
  object list marks every piece missing, which reads as "the database is
  wrong" when the truth is "nothing was drawn to compare against".

  So the screen snapshot is refreshed only on drawn ticks, and the panel is
  told the comparison is held over rather than silently showing red. This is
  the same tick-vs-frame trap documented in docs/frameskip-and-hitboxes.md.
]]
local function sample(data)
  if ui.frozen then return end
  local base = ui.show_p2 and MemoryMap.P2_BASE or MemoryMap.P1_BASE
  local ok, ptr = pcall(memory.readdword, base + 0x1C)
  if not ok then return end

  state.prev_ptr = state.ptr
  state.ptr = ptr
  state.player = ui.show_p2 and "P2" or "P1"

  local drawn = not (data and data.last_frame_was_skipped)
  state.stale = not drawn
  if drawn then
    state.screen = SpriteExplorer.screen_tiles(objects())
    ui.drawn_ticks = (ui.drawn_ticks or 0) + 1
  else
    ui.skipped_ticks = (ui.skipped_ticks or 0) + 1
  end

  local block, index = AnimNames.lookup(ptr)
  state.prev_frame = state.frame
  state.block, state.index = block, index
  state.frame = block and block.seq[index] or nil

  -- Running tally of which moves have actually been seen live. This is the
  -- raw material for the `confirmed` flag: a label stops being an untested
  -- annotation once a driven input is observed landing in its block.
  if block then ui.seen[block.label] = (ui.seen[block.label] or 0) + 1 end
end

local frameskip = require 'scripts.core.frameskip-service'
local app = require 'scripts.app'
frameskip.get_current_frame_frameskip_data():subscribe(function(data) sample(data) end)

imgui.register(function()
  local changed
  changed, ui.frozen = imgui.Checkbox("freeze", ui.frozen)
  imgui.SameLine()
  changed, ui.show_p2 = imgui.Checkbox("P2", ui.show_p2)

  if not tap_ok then
    imgui.TextColored(255, 107, 107, 255,
      "objtap unavailable - names still work, pieces cannot be verified")
  end

  SpriteExplorer.draw(state)

  imgui.Separator()
  local n = 0
  for _ in pairs(ui.seen) do n = n + 1 end
  imgui.TextColored(150, 155, 160, 255,
    ("%d distinct move(s) seen live   %d drawn / %d skipped ticks")
      :format(n, ui.drawn_ticks or 0, ui.skipped_ticks or 0))
end)

print(("[sprite-explorer] loaded -- %d animations in the database")
  :format(#AnimNames.BLOCKS))
app.run()
