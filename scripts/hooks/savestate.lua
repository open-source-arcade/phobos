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

  registerSave invalidates nothing -- but it is now also the only place a
  savestate can be given something to CARRY, so it is no longer a bare
  passthrough. See below.
]]

local macroLuaModule = require 'scripts.vendor.macro'
local MachineJump    = require 'scripts.core.machine-jump'
local Policy         = require 'scripts.hooks.machine-jump-policy'
local TakeLive       = require 'scripts.state.savestate-take-live'

local unpack = unpack or table.unpack   -- 5.1 global; table.unpack on 5.2+

local function pack(...) return select("#", ...), { ... } end

-- Attach the policy at require time, because app.lua already requires this
-- module and registers the two callbacks right after. Wiring it anywhere else
-- would create a load order where the callback exists and the consequences do
-- not.
Policy.wire()

local SavestateHooks = {}

--[[ WHATEVER THIS RETURNS IS WHAT THE SAVESTATE CARRIES, and until 2026-08-08
  it returned nothing -- so every savestate this stack has ever written carried
  nothing.

  `[ROM/source, read 2026-08-08]` The line here was
  `macroLuaModule.registerSave(slot)` with no `return`, and FBNeo builds the
  sidecar purely from the callback's return values
  (luasav.cpp:650-673). With an empty stack `LuaSaveData::SaveRecord` finds
  `cur->size <= 0`, deletes the record and leaves `recordList` NULL
  (luasav.cpp:480), at which point `luasav_save` `unlink()`s the sidecar
  outright (lua_savestate.cpp:47-65). Not an empty `.luasav` -- no `.luasav`.

  ORDER IS LOAD-BEARING AND IT IS LEGACY FIRST. scripts/vendor/macro.lua reads
  the sidecar back positionally --
  `tmp.frame, tmp.inputstream, tmp.macrosize, tmp.recframe, tmp.recinputstream
  = savestate.loadscriptdata(slot)` (macro.lua:994) -- so anything placed ahead
  of its five values would arrive as its `frame`, and `bulletproof` would then
  run `for f = 1, f2` over a table. Legacy's values go first and keep their
  positions; the take is appended after them. The take is found by MAGIC rather
  than by position (SavestateTake.find), so it does not care that legacy
  contributes five values sometimes and none the rest of the time.

  A SIDE EFFECT WORTH NAMING: this also restores legacy MacroLua's own
  save-across-a-savestate, which has been silently broken for as long as the
  `return` was missing. It only ever engages while legacy playback or recording
  is running, which this stack does not do -- but it is no longer severed, and
  a successor finding it working should know it was fixed here rather than
  assume it always was.

  NEITHER CALL MAY THROW. `[ROM/source]` an error raised in this callback makes
  FBNeo nil it out of the registry for the rest of the session
  (luasav.cpp:657-659), so script data would silently stop for every later
  savestate. TakeLive.capture() is wrapped in scripts/core/safe.lua on its own
  side and returns nil on any failure.
]]
function SavestateHooks.registerSave(slot)
	local n, vals = pack(macroLuaModule.registerSave(slot))
	local take = TakeLive.capture()
	if take ~= nil then
		n = n + 1
		vals[n] = take
	end
	-- Return NOTHING rather than a lone nil when there is nothing to carry: a
	-- nil on the stack still serializes to a non-empty record, which writes a
	-- `.luasav` for every savestate that has nothing in it.
	if n == 0 then return end
	return unpack(vals, 1, n)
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
