-- One-time startup console message, moved out of
-- vsav_training_master_script.lua. Runs once at script load, before any
-- match/hook activity -- not an emu-registered callback like the rest of
-- scripts/hooks/, just startup output gated behind SHOW_CONTROLS_MESSAGE.
--
-- SHOW_CONTROLS_MESSAGE is a local constant, not a training_settings.json
-- field, because this hook runs before globals/training_settings exist --
-- see vsav_training_master_script.lua's boot order. It used to live in
-- macro-options.lua (the last field that file held after everything else
-- moved into training_settings.json); that file's gone now, since this
-- was its only remaining reader.

local SHOW_CONTROLS_MESSAGE = true

return function()
	if SHOW_CONTROLS_MESSAGE == true then
		print("* Press Start open the training menu..")
		print("* Press Coin to swap controls to dummy")
		print("* Press Volume Down to play back recording. (found in 'map game inputs')")
		print("* Press Volume Up to record dummy. (found in 'map game inputs')")
		print("* Press Alt + 3 to toggle looping playback.")
		print("* Press Alt + 4 to return to character select.")
	end
end
