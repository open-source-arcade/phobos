--[[
  Shared player/dummy role resolution. globals.ui.controlling_p1 (default
  true: P1=player, P2=dummy) is swappable at runtime via the "P1 Coin"
  hotkey (core/controller.lua's togglecontrolling) -- any training feature
  should target whichever physical player currently holds its relevant
  role, rather than assuming a fixed side.

  Player = the human (tracked/displayed for their own state, e.g. which
  seat they're in). Dummy = the AI-controlled target (monitored/acted on
  by trainers like guard-cancel/autoguard). autoguard.lua/guardCancel.lua's
  own "attacker"/"defender" local names map onto these 1:1 -- attacker ==
  player, defender == dummy.

  Plain functions, not a Signal/reactive wrapper -- every existing
  controlling_p1 check already reads it fresh each frame with no
  subscription to the toggle itself, so this preserves that exactly.
]]

local PlayerRoles = {}

function PlayerRoles.player_num()
  return globals.ui.controlling_p1 and 1 or 2
end

function PlayerRoles.dummy_num()
  return globals.ui.controlling_p1 and 2 or 1
end

function PlayerRoles.player()
  return player_objects[PlayerRoles.player_num()]
end

function PlayerRoles.dummy()
  return player_objects[PlayerRoles.dummy_num()]
end

return PlayerRoles
