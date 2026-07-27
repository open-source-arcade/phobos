--[[
  The training application: builds and wires every module, and binds the
  emulator lifecycle hooks.

  Split out of vsav_training_master_script.lua, which now does nothing but
  `require('scripts.app').run()`. The reason is testability, not tidiness:
  the master script ended in `while true do ... end`, so `require`ing it
  NEVER RETURNED. Everything after the require was dead code, which meant
  nothing -- no test, no dev harness -- could load the real stack and then
  do anything with it. Three separate harness failures this session
  presented identically as a silent hang because of it.

  This file returns. Requiring it performs the same wiring in the same
  order (that order matters -- pre-match runs before `globals` exists),
  and hands back an object you can drive:

      local app = require 'scripts.app'
      app.step()          -- one iteration of the main loop
      app.run()           -- the loop, forever (what the entry point calls)

  Under scripts/tests/fake-emulator.lua the requires and registrations all
  succeed against stub globals, so the whole wiring is exercisable
  off-emulator -- the middle tier between pure unit specs and a full
  lemalta run.
]]

-- macro-modules.lua is a proper require+return module, but macro.lua's
-- keymap lookups across dozens of call sites still read its fields as
-- bare globals -- rewiring that is a separate, larger follow-up (it's
-- MacroLua's own multi-emulator keymap library, not a training setting,
-- so it doesn't belong in config.lua/training_settings.json). Spreading
-- the returned table onto globals here reproduces the old dofile-based
-- loading behavior exactly, while at least making the source file itself
-- a normal, testable module instead of a dofile-injected script.
--
-- macro-options.lua used to get the same treatment. Everything it held
-- except show_controls_message has been migrated into
-- config.lua/training_settings.json (quiet_framedata, use_hb_config/
-- hb_config_*, path, playkey/recordkey/togglepausekey/toggleloopkey,
-- longwait/longpress/longline, framemame) or dropped as dead
-- (log_debug, show_position/show_meter/show_life, use_last_recording,
-- playbackfile -- zero readers anywhere). show_controls_message was its
-- last remaining field, couldn't move the same way (hooks/pre-match.lua
-- reads it before globals/training_settings exist), and is now just a
-- local constant in pre-match.lua -- so the file itself is gone.
local macroModules = require 'scripts.vendor.macro-modules'
for k, v in pairs(macroModules) do _G[k] = v end

serialize                = require 'scripts.vendor.ser'
local configModule       = require 'scripts.config'
training_settings_file   = "training_settings.json"
training_settings        = configModule.default_training_settings
-- Hooks: each emu/savestate/gui lifecycle callback's body lives in its
-- own file under scripts/hooks/ -- this script just requires them and
-- wires them up. See scripts/hooks/register-before.lua and
-- register-start.lua for why those two stay as single sequential
-- pipelines rather than being driven from scripts/systems.lua's registry
-- (real data dependencies between steps), and scripts/systems.lua itself
-- for why registerAfter/guiRegister could be.
local hotkeysHook        = require 'scripts.hooks.hotkeys'
local preMatchHook       = require 'scripts.hooks.pre-match'
local registerStartHook  = require 'scripts.hooks.register-start'
local registerBeforeHook = require 'scripts.hooks.register-before'
local registerAfterHook  = require 'scripts.hooks.register-after'
local registerExitHook   = require 'scripts.hooks.register-exit'
local savestateHooks     = require 'scripts.hooks.savestate'
local guiRegisterHook    = require 'scripts.hooks.gui-register'
local gameLoopService    = require 'scripts.core.game-loop'
local garbageCollector   = require 'scripts.core.garbage-collector'
local capabilities       = require 'scripts.core.capabilities'

preMatchHook()

globals = require 'scripts.globals'

-- Prev/current per-frame dummy-state snapshots (read by guardCancel.lua for
-- reversal/dash timing) now live behind scripts/state/snapshot-history.lua
-- instead of the bare `last_dummy_dict` global this used to declare: the
-- ring reuses its snapshot tables, which removed ~300 KB/s of garbage.
-- Honour the configured window if one is set.
require('scripts.state.snapshot-history').configure(globals.stats.dummy_snapshot_history_max)

-- Allocation profiler entry point, deliberately a GLOBAL so it can be
-- typed straight into the ImGui Lua console:
--     alloc_profile()      -- 300 frames, then print KB/frame per module
--     alloc_profile(600)
-- The GC is paused for the window (see scripts/dev/alloc-profiler.lua),
-- so the heap climbs while it runs and settles when it finishes.
function alloc_profile(frame_count)
	local AllocProfiler = require 'scripts.dev.alloc-profiler'
	local n = tonumber(frame_count) or 300
	local ok, err = AllocProfiler.start(n, AllocProfiler.print_report)
	if not ok then
		print("[alloc] " .. tostring(err))
		return
	end
	print(("[alloc] profiling %d frames; GC paused until it completes..."):format(n))
end

hotkeysHook.registerAll()

emu.registerstart(registerStartHook)

emu.registerbefore(registerBeforeHook)

emu.registerafter(registerAfterHook)

if capabilities.has_savestate_hooks then
	savestate.registersave(savestateHooks.registerSave)
	savestate.registerload(savestateHooks.registerLoad)
end

emu.registerexit(registerExitHook)

local App = {}

-- One iteration of the main loop: draw, advance a frame (honoring any
-- pending pause request), keep the Lua heap in check. Exposed separately
-- from run() so a harness can drive frames at its own pace.
function App.step()
	gui.register(guiRegisterHook)
	gameLoopService.tick()
	garbageCollector.collectIfNeeded()
end

-- The main loop. Never returns -- this is the program, and only the
-- entry point should call it.
function App.run()
	while true do
		App.step()
	end
end

-- The wired hook bodies, so a test can assert what got bound without
-- reaching into the emulator globals.
App.hooks = {
	start    = registerStartHook,
	before   = registerBeforeHook,
	after    = registerAfterHook,
	exit     = registerExitHook,
	gui      = guiRegisterHook,
	savestate = savestateHooks,
}

return App
