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
local Obs           = require 'scripts.dev.anim-observations'
local JsonFile      = require 'scripts.utilities.json'
local InputChecks   = require 'scripts.state.input-checks'

--[[ Which motion the GAME recognised, rather than which buttons were held.

  anim-observations already tallies held inputs, but holding HP while 5HP
  plays is correlation and can be coincidence. These hooks are the game's own
  answer, so a hit is causal evidence. The most recent one is remembered for a
  few ticks and attributed to whatever animation starts next -- a motion is
  recognised slightly before the animation it triggers, never after.

  Unverified: none of these addresses has been observed firing. A hook that
  never fires records nothing, which is indistinguishable from a move with no
  motion, so the fired-count is shown in the panel to tell those apart.
]]
local TRIGGER_WINDOW = 8      -- ticks a recognised motion stays attributable
local trigger = { motion = nil, age = 99, fired = 0 }

for _, e in ipairs(InputChecks.ENTRIES) do
  pcall(memory.registerexec, e.addr, function()
    trigger.motion, trigger.age = e.motion, 0
    trigger.fired = trigger.fired + 1
  end)
end

-- Evidence accumulates ACROSS sessions. A single sitting rarely exercises a
-- character's whole move list, so starting blind each time would mean the
-- database never fills in. Prior observations are merged on load and the file
-- is rewritten as play continues.
local OBS_PATH  = "scripts/anim-observations.json"
local FLUSH_EVERY = 600          -- ticks; ~10s of drawn play, cheap enough

local store = Obs.merge(Obs.new(), JsonFile.read_object_from_json_file(OBS_PATH))
local since_flush = 0

local ui = { frozen = false, show_p2 = false, seen = {}, triggers = {}, break_on = nil }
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

-- What gets written. The motion attributions ride alongside the observation
-- summary rather than inside it, because they come from a different and so far
-- UNVERIFIED source (the INPUT_* exec hooks). Keeping them separate means a
-- hook that never fires shows up as an empty section, not as a move with no
-- trigger -- those are different facts.
local function snapshot()
  local snap = Obs.summary(store)
  snap.triggers = ui.triggers
  snap.motion_hooks_fired = trigger.fired
  return snap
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
    local objs = objects()
    state.objects = objs
    state.screen = SpriteExplorer.screen_tiles(objs)
    ui.drawn_ticks = (ui.drawn_ticks or 0) + 1
  else
    ui.skipped_ticks = (ui.skipped_ticks or 0) + 1
  end

  local block, index = AnimNames.lookup(ptr)
  local prev_block = state.block
  state.prev_frame = state.frame
  state.block, state.index = block, index
  state.frame = block and block.seq[index] or nil

  trigger.age = trigger.age + 1

  -- BREAK ON MOVE. Freezing the moment a chosen move goes live is the only
  -- way to inspect a 4-frame startup: by the time you see it and reach for
  -- the freeze box it is several animations ago. Fires on the TRANSITION into
  -- the move, not every tick it stays live, or it would re-freeze instantly
  -- after every unfreeze.
  local entered = block and (not prev_block or prev_block.label ~= block.label)
  if entered and ui.break_on and block.label == ui.break_on then
    ui.frozen = true
    ui.broke_on = ("%s  (motion: %s)"):format(
      block.label,
      (trigger.motion and trigger.age <= TRIGGER_WINDOW) and trigger.motion or "none seen")
  end

  -- Attribute the recognised motion to the animation it triggered.
  if entered and block and trigger.motion and trigger.age <= TRIGGER_WINDOW then
    ui.triggers[block.label] = ui.triggers[block.label] or {}
    ui.triggers[block.label][trigger.motion] =
      (ui.triggers[block.label][trigger.motion] or 0) + 1
  end
  state.trigger = (trigger.age <= TRIGGER_WINDOW) and trigger.motion or nil

  if block then ui.seen[block.label] = (ui.seen[block.label] or 0) + 1 end

  -- Only DRAWN ticks are evidence. On a skipped tick there is no fresh object
  -- list, so "verified" would be measuring the previous frame -- the same
  -- mistake that made the panel show red before.
  if not drawn then return end

  local pad = {}
  pcall(function() pad = joypad.get() or {} end)

  local verified = false
  if state.frame and state.frame.tiles then
    local page, hits = SpriteExplorer.resolve_page(state.frame.tiles, state.screen)
    verified = page ~= nil and hits > 0
    -- Read the palette bank off the objects this frame's own tiles claim, so
    -- the sprite is drawn in the colours it is actually wearing.
    state.pal = SpriteExplorer.pal_for(state.frame.tiles, page, state.objects) or state.pal
  end

  Obs.record(store, block and block.label or nil, index, pad, verified, ptr)

  since_flush = since_flush + 1
  if since_flush >= FLUSH_EVERY then
    since_flush = 0
    -- Write failures are reported, not swallowed: silently losing a session's
    -- evidence is exactly the failure this file exists to prevent.
    local ok_write = JsonFile.write_object_to_json_file(snapshot(), OBS_PATH)
    ui.last_write = ok_write and "saved" or "SAVE FAILED"
  end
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
  local n, unnamed = 0, 0
  for _ in pairs(store.labels) do n = n + 1 end
  for _ in pairs(store.unnamed) do unnamed = unnamed + 1 end
  imgui.TextColored(150, 155, 160, 255,
    ("%d move(s) recorded, %d unnamed ptr(s)   %d drawn / %d skipped ticks   %s")
      :format(n, unnamed, ui.drawn_ticks or 0, ui.skipped_ticks or 0,
              ui.last_write or "not yet saved"))

  -- Break-on-move: pick from what has actually been seen this session, so
  -- the list is always reachable moves rather than 111 mostly-unreachable ones.
  imgui.TextColored(220, 220, 220, 255,
    ("break on: %s"):format(ui.break_on or "(off)"))
  if ui.break_on and imgui.Button and imgui.Button("clear break") then
    ui.break_on = nil
  end
  if ui.broke_on then
    imgui.TextColored(255, 200, 87, 255, ("BROKE ON  %s"):format(ui.broke_on))
  end
  local shown = 0
  for label in pairs(ui.seen) do
    if shown < 8 and label ~= ui.break_on then
      if imgui.Button and imgui.Button("brk " .. label) then
        ui.break_on, ui.broke_on = label, nil
      end
      shown = shown + 1
    end
  end

  imgui.TextColored(150, 155, 160, 255,
    ("motion hooks fired: %d   last: %s"):format(
      trigger.fired, state.trigger or "-"))

  if imgui.Button and imgui.Button("save now") then
    ui.last_write = JsonFile.write_object_to_json_file(snapshot(), OBS_PATH)
      and "saved" or "SAVE FAILED"
    since_flush = 0
  end
end)

print(("[sprite-explorer] loaded -- %d animations in the database")
  :format(#AnimNames.BLOCKS))
app.run()
