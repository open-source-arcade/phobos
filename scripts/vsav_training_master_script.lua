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
local macroModules = require './scripts/macro-modules'
for k, v in pairs(macroModules) do _G[k] = v end

serialize                = require './scripts/ser'
local configModule       = require './scripts/config'
training_settings_file   = "training_settings.json"
training_settings        = configModule.default_training_settings
Rx                       = require "./scripts/rx-lua/rx"
-- Hooks: each emu/savestate/gui lifecycle callback's body lives in its
-- own file under scripts/hooks/ -- this script just requires them and
-- wires them up. See scripts/hooks/register-before.lua and
-- register-start.lua for why those two stay as single sequential
-- pipelines rather than being driven from scripts/systems.lua's registry
-- (real data dependencies between steps), and scripts/systems.lua itself
-- for why registerAfter/guiRegister could be.
local hotkeysHook        = require './scripts/hooks/hotkeys'
local preMatchHook       = require './scripts/hooks/pre-match'
local registerStartHook  = require './scripts/hooks/register-start'
local registerBeforeHook = require './scripts/hooks/register-before'
local registerAfterHook  = require './scripts/hooks/register-after'
local registerExitHook   = require './scripts/hooks/register-exit'
local savestateHooks     = require './scripts/hooks/savestate'
local guiRegisterHook    = require './scripts/hooks/gui-register'
local gameLoopService    = require './scripts/game-loop'
local garbageCollector   = require './scripts/garbage-collector'
local capabilities       = require './scripts/capabilities'

preMatchHook()

globals = require './scripts/globals'

-- Prev/current per-frame dummy-state snapshots, read by playerObject.lua
-- (dash/pursuit/pushblock/jump-in tracking) and guardCancel.lua
-- (reversal/dash timing) -- live, not the dead debug-graph mechanism
-- (last_dummy_config) that used to sit alongside this and got removed.
last_dummy_dict = {}

hotkeysHook.registerAll()

emu.registerstart(registerStartHook)

emu.registerbefore(registerBeforeHook)

emu.registerafter(registerAfterHook)

if capabilities.has_savestate_hooks then
	savestate.registersave(savestateHooks.registerSave)
	savestate.registerload(savestateHooks.registerLoad)
end

emu.registerexit(registerExitHook)

----------------------------------------------------------------------------------------------------
--[[ Main loop: draw, advance a frame (honoring any pending pause
     request), keep the Lua heap in check. ]]--
while true do
	gui.register(guiRegisterHook)

	gameLoopService.tick()

	garbageCollector.collectIfNeeded()
end
