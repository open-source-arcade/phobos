-- emu.registerexit body, moved out of vsav_training_master_script.lua
-- verbatim. --Attempt to save if the script exits while recording.
--
-- NOTE: `recording`, `finalize`, and `recinputstream` are all `local` to
-- macro.lua (not globals), so this condition reads as always-nil/false
-- as written. Pre-existing behavior, not something introduced or fixed
-- by this move -- preserved exactly rather than silently "fixed" here.

return function()
	if recording then recording = false finalize(recinputstream) end
end
