--[[
  savestate.registersave / savestate.registerload bodies. The master script
  still owns the `if savestate.registersave and savestate.registerload then
  ... end` guard (registersave/registerload are unavailable in some emus) --
  that's entry-level wiring, not hook logic, so it stays there.

  registerLoad USED TO BE THE THIRTEEN RESETS THEMSELVES. It is now a
  PRODUCER: it announces one thing -- "a savestate file load happened" -- and
  scripts/hooks/machine-jump-policy.lua holds the consequences, in the same
  order, each attached to the fact it depends on.

  WHY THAT WAS WORTH DOING. A rewind SCRUB moves the machine exactly as
  violently and told nobody: `rewind.seek` fires no callback at all
  (fbneo-rr src/burner/lua/lua_rewind.cpp -- verified, there is no
  registerload equivalent and never was). The scrub-click work found this in
  ONE consumer and fixed it there by hand. Simply firing this function on a
  seek would have been wrong in the other direction: it closes the user's
  menu, re-enables both players and reloads config, which are "a foreign
  state arrived" consequences that a scrub does not have. Same invalidation,
  different consequences -- so the invalidation moved to a seam both can
  announce, and the consequences moved to a policy that reads the difference.
  See scripts/core/machine-jump.lua.

  registerSave is unchanged: saving invalidates nothing.
]]

local macroLuaModule = require 'scripts.vendor.macro'
local MachineJump    = require 'scripts.core.machine-jump'
local Policy         = require 'scripts.hooks.machine-jump-policy'

-- Attach the policy at require time, because app.lua already requires this
-- module and registers the two callbacks right after. Wiring it anywhere else
-- would create a load order where the callback exists and the consequences do
-- not.
Policy.wire()

local SavestateHooks = {}

function SavestateHooks.registerSave(slot)
	macroLuaModule.registerSave(slot)
end

--[[ THE NON-VACUITY CHECK, and it is the whole reason this indirection is safe.

  The failure this refactor could introduce is silent and severe: if the policy
  were not attached, a savestate load would announce into an empty room and
  reset NOTHING, while every log, every spec and the game itself look exactly
  as they do when it works. That is the shape of defect this repo keeps paying
  for, so it is made loud here rather than left to be discovered.

  It checks the SUBSCRIBER COUNT rather than a boolean somebody sets, because a
  boolean can be true while the list is empty -- which is the same vacuous pass
  wearing a different hat.
]]
function SavestateHooks.registerLoad(slot)
	if Policy.wired() == 0 then
		error("savestate: a load arrived with no machine-jump policy attached -- "
		      .. "nothing would have been reset. Call "
		      .. "require('scripts.hooks.machine-jump-policy').wire() first.", 0)
	end
	MachineJump.announce{
		reason = "savestate_load",
		slot   = slot,
		frame  = emu and emu.framecount and emu.framecount() or nil,
	}
end

return SavestateHooks
