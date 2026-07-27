--[[
  PLAYGROUND: walk the hitbox pointer chain live, while playing.

      lemalta --lua playground_pointers training

  Not a test -- it never finishes. Shows the animation pointer, each box
  table, the id into it, the resolved box address and its dimensions,
  highlighting whatever changed since the previous tick. Use it to watch
  the chain move: the tables stay put, the ids advance with the
  animation, and the dimensions swap under them.

  Sampled on the TICK cadence via frameskip-service's exec hook, so it
  also sees the ticks that are computed but never drawn -- which is where
  a box that never appears on screen would be hiding.

  See docs/frameskip-and-hitboxes.md for what this has established.
]]

local MemoryMap    = require 'scripts.state.memory-map'
local PointerPanel = require 'scripts.dev.pointer-panel'
local Frameskip    = require 'scripts.state.frameskip'

local mem = {
  byte = memory.readbyte,
  word = memory.readword,
  dword = memory.readdword,
  wordsigned = memory.readwordsigned,
}

local ui = { frozen = false, show_p2 = false, anim_ids = {} }
local chain, prev = nil, nil

local function sample()
  if ui.frozen then return end
  local base = ui.show_p2 and MemoryMap.P2_BASE or MemoryMap.P1_BASE
  local ok, c = pcall(PointerPanel.read_chain, mem, base)
  if not ok then return end
  prev, chain = chain, c
  -- Running tally of the relationship under investigation: does one
  -- animation pointer ever take more than one attack box id?
  local atk = c.rows[1]
  if c.anim_ptr and atk then
    ui.anim_ids[c.anim_ptr] = ui.anim_ids[c.anim_ptr] or {}
    ui.anim_ids[c.anim_ptr][tostring(atk.id)] = true
  end
end

-- Tick cadence: the frameskip service's hook fires per logic tick,
-- including skipped ones. Started here because its registerStart runs
-- during the app boot and we register before that.
local frameskip = require 'scripts.core.frameskip-service'
local app = require 'scripts.app'
frameskip.get_current_frame_frameskip_data():subscribe(function() sample() end)

imgui.register(function()
  PointerPanel.draw(chain, prev, ui)
  if ui.reset_requested then
    ui.reset_requested = false
    ui.anim_ids = {}
  end
end)

print(("[pointers] playground loaded -- frameskip at speed byte %d skips %d of 32 ticks")
  :format(memory.readbyte(MemoryMap.SYSTEM_BASE + 0x116),
          Frameskip.skips_per_cycle(memory.readbyte(MemoryMap.SYSTEM_BASE + 0x116)) or -1))
app.run()
