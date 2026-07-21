--[[
  Environment capability detection, checked once at script load rather
  than as inline `if X.Y then` guards scattered at each point of use.
  savestate.registersave/registerload specifically: unavailable in some
  emus (see hooks/savestate.lua's own header) -- this doesn't remove that
  check, just moves it to one place so any other capability-gated code
  added later has somewhere to live instead of growing its own ad hoc
  guard.
]]

return {
	has_savestate_hooks = savestate ~= nil
		and savestate.registersave ~= nil
		and savestate.registerload ~= nil,
}
