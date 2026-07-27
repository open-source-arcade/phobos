-- gui.register callback body, moved out of vsav_training_master_script.lua.
-- The enclosing `while true do ... end` main loop (this
-- callback + macroLuaModule.gameLoop() + the garbage-collect check) stays
-- in the master script -- that's the program's main loop, not a single
-- hook.

local stageDataModule = require 'scripts.ui.stage-data'
local S = require 'scripts.i18n.strings'
local systemsModule    = require 'scripts.core.systems'
local vsavScriptModule = require 'scripts.legacy.vsavscriptv2'
local languagePicker   = require 'scripts.ui.language-picker'
local Safe             = require 'scripts.core.safe'
local allocProfiler    = require 'scripts.dev.alloc-profiler'
local P = allocProfiler.measure

local function frame()
	if globals == nil or globals.config.options == nil then
		gui.clearuncommitted()
		return
	end
	-- First-run one-time language prompt takes over the screen until the
	-- user chooses a language.
	if languagePicker.is_pending() then
		gui.clearuncommitted()
		languagePicker.update()
		return
	end
	if globals.state.game_state and globals.state.game_state.match_begun == false then
		gui.clearuncommitted()
		if globals.state.desired_stage ~= nil then
			gui.text(5, emu.screenheight() - 40, S.gui_register.SELECTED_STAGE_PREFIX .. stageDataModule.get_stage_name(globals.state.desired_stage))
		end
		gui.text(0,0,
		S.gui_register.CONTROLS_HELP
	)
		return
	end
	P("gui.beforeCheats", systemsModule.guiRegisterBeforeCheats)
	P("gui.runCheats", vsavScriptModule.runCheats)
	P("gui.afterCheats", systemsModule.guiRegisterAfterCheats)
end

return function()
	Safe.call("gui-register", frame)
end
