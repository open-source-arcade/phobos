-- emu.registerexit body, moved out of vsav_training_master_script.lua
-- verbatim. --Attempt to save if the script exits while recording.
--
-- NOTE: `recording`, `finalize`, and `recinputstream` are all `local` to
-- macro.lua (not globals), so this condition reads as always-nil/false
-- as written. Pre-existing behavior, not something introduced or fixed
-- by this move -- preserved exactly rather than silently "fixed" here.

local videoLayers = require 'scripts.trainers.vsav-video-layers'
-- NOT `margin`: that name belongs to the emulator's global binding table, which
-- scripts/ui/margin.lua reads by name.
local marginModule = require 'scripts.ui.margin'

return function()
	if recording then recording = false finalize(recinputstream) end

	-- Put the picture back. The Video menu's toggles hide layers through the
	-- EMULATOR's nBurnLayer, which is not emulated memory and therefore does
	-- NOT come back on its own when the script goes away -- only a driver
	-- reset clears it, and a script reload is not one. Without this, quitting
	-- the trainer with "Hide Background" set would leave the game running
	-- with no stage and no menu left to turn it back on.
	--
	-- It restores from the value emu.setlayers HANDED BACK on the write that
	-- hid it, not from an assumed 0xFF, and it touches only the bits it
	-- cleared. No-op when nothing is hidden, and on a build with no
	-- emu.setlayers binding.
	videoLayers.restore()

	-- Stop publishing the margin layout. UNLIKE the layer restore above, this
	-- writes nothing back: the shell expires a publication after 8 logic ticks
	-- and falls back to its own built-in arrangement, which is the same one.
	-- So going quiet IS the restore, and publishing a "default" on the way out
	-- would be asserting a layout at the moment we stop being responsible for
	-- it.
	--
	-- Without this the subscription would survive a script reload and a second
	-- one would stack on top, publishing twice per tick.
	marginModule.detach()
end
