--[[
  Interactive, toggleable breakpoint for hand-verifying block-stun recovery.

  investigate_blockflag_writer.lua found the exact instruction that ends
  block-stun recovery: 0x027138 writes the dword covering
  Player.BLOCKING_OR_HIT_FLAG (player+0x005) with the byte going 2 -> 0 --
  confirmed live, ~20 ticks after the block-stun timer itself already reads
  zero (see docs/game-loop.md, "Block-stun recovery lags the timer's zero").
  That was all measured headless via automated proxies (a timer read, an
  AIR_STATE flip cross-checked against a jump-startup baseline). This script
  is the complementary manual check: pause the game AT that exact instruction,
  by hand, while actually playing, and mash your own held input to see
  with your own eyes whether it registers.

  USAGE. Load this file directly through FBNeo's own Lua script loader
  while playing normally (NOT through `lemalta test` -- that pipeline is
  for unattended headless captures with a completion marker; this tool
  needs your hands on the pad and your eyes on the screen).

    Hotkey 1  -- toggle "pause on block-stun-recovery-complete" on/off.
                 Leaves the game running until a real block-stun recovery
                 actually happens, THEN pauses on that exact tick.
    Hotkey 2  -- unpause and re-arm (so the next recovery pauses again too).

  While paused, use FBNeo's own frame-advance control (or open the ImGui
  debugger panel, cpu.debugger(true), for its Step Frame / Resume buttons)
  to single-step and confirm exactly which frame your held input takes
  effect, rather than trusting a memory-read proxy for it.

  Distinct from cpu.debugbreak(): that HALTS unconditionally every single
  time the address executes, which would fire on every character's every
  frame this shared instruction runs for (not just the block-stun case
  under test). This uses the non-halting cpu.setbreak() instead and calls
  fba.pause() only when armed, so normal play is undisturbed until you
  explicitly arm it.
]]

local RECOVERY_COMPLETE_PC = 0x027138

local armed = false
local break_handle = nil

local function on_hit(address, kind, value, pc)
  if not armed then return end
  print(("[blockstun-break] 0x%06X hit -- block-stun recovery complete, pausing")
        :format(pc))
  armed = false -- one-shot per arm, so it doesn't immediately re-trigger post-unpause
  fba.pause()
end

local function try_arm()
  if break_handle then
    armed = true
    print("[blockstun-break] armed -- will pause on the next block-stun recovery")
    return
  end
  local handle, err = cpu.setbreak(RECOVERY_COMPLETE_PC, "exec", on_hit)
  if not handle then
    print("[blockstun-break] could not set breakpoint: " .. tostring(err))
    return
  end
  break_handle = handle
  armed = true
  print("[blockstun-break] armed -- will pause on the next block-stun recovery")
end

input.registerhotkey(1, function()
  if armed then
    armed = false
    print("[blockstun-break] disarmed")
  else
    try_arm()
  end
end)

input.registerhotkey(2, function()
  fba.unpause()
  armed = true
  print("[blockstun-break] unpaused -- re-armed for the next recovery")
end)

print("[blockstun-break] loaded. Hotkey 1: arm/disarm. Hotkey 2: unpause + re-arm.")
print(("[blockstun-break] watching 0x%06X (block-stun recovery complete, per "
      .. "docs/game-loop.md)"):format(RECOVERY_COMPLETE_PC))
