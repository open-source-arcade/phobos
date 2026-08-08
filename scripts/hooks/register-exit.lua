-- emu.registerexit body, moved out of vsav_training_master_script.lua
-- verbatim. --Attempt to save if the script exits while recording.
--
-- NOTE: `recording`, `finalize`, and `recinputstream` are all `local` to
-- macro.lua (not globals), so this condition reads as always-nil/false
-- as written. Pre-existing behavior, not something introduced or fixed
-- by this move -- preserved exactly rather than silently "fixed" here.

local videoLayers = require 'scripts.trainers.vsav-video-layers'
local hudElements = require 'scripts.trainers.vsav-hud-elements'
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

	-- And put the HUD back, with ONE SYNCHRONOUS PASS rather than by going
	-- quiet. The two life gauges repair themselves -- 0x0893FA rebuilds them
	-- every frame -- but the twelve name-plate and surround entries do NOT:
	-- `[ROM]` 0x089370 early-outs unless a CHAR_ID changed, so simply
	-- removing the hook would leave them parked off-screen with no next frame
	-- to fix them and no menu left to ask. It restores the Y words the GAME
	-- wrote, from the snapshot taken before the first hide.
	hudElements.restore()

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
