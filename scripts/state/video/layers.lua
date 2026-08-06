--[[
  Switch VSAV's background tile layers off, and put them back.

  WHAT IS AND IS NOT REACHABLE -- read this before wiring a button to it.

  REACHABLE: the three scroll layers.
    The game does not talk to the CPS-B layer-control register directly per
    frame. It keeps a WORK-RAM shadow and copies shadow -> hardware once per
    frame, so writing the shadow is a normal `memory.writeword` into work RAM
    and the game itself pushes it to the video hardware on the next frame.
    Nothing is written to an I/O port, no frame is half-programmed, and the
    original value is a word we can save and put back.  [ROM]

      docs/dasm/video-commit.asm -- the commit block, with byte columns.

    The shadow is re-armed by the game on every screen/stage transition
    (~190 `move.w #imm, 0x32(a5)` sites in the low megabyte), so an override
    is LOST at the next transition rather than persisting into a savestate.
    That is a feature here -- the failure mode is "the background comes back",
    not "the ROM is corrupted".

  NOT REACHABLE: sprites.
    `Cps2Layers()` sets `nDrawMask = 1` before it looks at the layer-control
    word, so bit 0 (sprites) is unconditional. There is no bit anywhere in the
    CPS-A/CPS-B register file that disables the object plane. The only switch
    is the EMULATOR's `nBurnLayer` (`src/burn/burn.cpp:61`, masked in at
    `cps_draw.cpp` `nDrawMask[nSlice] &= nBurnLayer`), whose bit 0 is sprites
    and bits 1..3 the scroll layers. `nBurnLayer` WAS not exposed to Lua in
    this build -- the only writers are the Win32 layer dialog
    (`src/burner/win32/sfactd.cpp`) and `ToggleLayer()` (`run.cpp:194`).
    SUPERSEDED 2026-08-06: that binding now exists -- `emu.setlayers{sprites
    = false}` / `emu.layers()`, in fbneo-rr. Use it for sprites; this module
    stays the right tool for the SCROLL layers, because those go through the
    game's own shadow and survive a driver reset that clears nBurnLayer to
    0xFF. The original note read:
    If sprite-off is wanted, the honest fix is a Lua binding for `nBurnLayer`
    / `nSpriteEnable` on the fbneo-rr side, not a game-state write here.
    Do not try to fake it by blanking object RAM: the game rebuilds the whole
    list from 20 priority buckets every frame, so a blank would be one frame
    long and would race the build.

  WHY BOTH SHADOW WORDS ARE WRITTEN.
    Two commit sites push CPS-B 0x66: one sources 0xFF8032, the other
    0xFF8156, and the selector reads 0xFF8096 (annotated "Monitor Y-Axis
    flip") -- but the two sites branch on it with OPPOSITE polarity, which is
    `[OPEN]`. Writing both words makes that irrelevant instead of betting on a
    reading of it. Costs one extra word write.

  USE:
    local Layers = require 'scripts.state.video.layers'
    Layers.set{ scroll2 = false, scroll3 = false }   -- background off
    Layers.overridden()                              -- true
    Layers.restore()                                 -- exactly what was there

  `set` is idempotent and only snapshots ONCE, so calling it every frame does
  not lose the original. `restore` is safe to call when nothing is overridden.
]]

local MemoryMap = require 'scripts.state.memory-map'
local Registers = require 'scripts.state.video.registers'

local Layers = {}

local V = MemoryMap.Video

-- Saved originals, or nil when nothing is overridden. One table so the two
-- words can never get half-restored.
local saved = nil

-- ---------------------------------------------------------------------
-- The pure half -- specced offline, no memory access
-- ---------------------------------------------------------------------

-- Given the two current shadow words and a request, return the two words to
-- write. Returns nil + reason when the request cannot be honoured, so a caller
-- that asks for something impossible finds out instead of silently succeeding.
function Layers.plan(primary, alternate, want)
  local a, err = Registers.with_layers(primary, want)
  if not a then return nil, err end
  local b = Registers.with_layers(alternate, want)
  return { primary = a, alternate = b }
end

-- ---------------------------------------------------------------------
-- The live half
-- ---------------------------------------------------------------------

function Layers.overridden()
  return saved ~= nil
end

function Layers.saved_values()
  if not saved then return nil end
  return { primary = saved.primary, alternate = saved.alternate }
end

-- Current shadow words, whether or not we are overriding.
function Layers.read()
  return {
    primary   = memory.readword(V.LAYER_CONTROL),
    alternate = memory.readword(V.LAYER_CONTROL_ALT),
  }
end

-- want = { scroll1 = bool|nil, scroll2 = bool|nil, scroll3 = bool|nil }
-- Absent keys are left alone. Returns true, or false + reason.
function Layers.set(want)
  local now = Layers.read()
  local plan, err = Layers.plan(now.primary, now.alternate, want)
  if not plan then return false, err end

  if not saved then
    -- Snapshot BEFORE the first write only. A second set() must not capture
    -- our own override as "the original".
    saved = { primary = now.primary, alternate = now.alternate }
  end

  memory.writeword(V.LAYER_CONTROL, plan.primary)
  memory.writeword(V.LAYER_CONTROL_ALT, plan.alternate)
  return true
end

function Layers.restore()
  if not saved then return false end
  memory.writeword(V.LAYER_CONTROL, saved.primary)
  memory.writeword(V.LAYER_CONTROL_ALT, saved.alternate)
  saved = nil
  return true
end

-- Forget the snapshot without writing. For a caller that has just reloaded a
-- savestate and knows the saved words no longer describe anything.
function Layers.forget()
  saved = nil
end

return Layers
