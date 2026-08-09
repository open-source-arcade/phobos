--[[
  emu.registerstart body, moved out of vsav_training_master_script.lua
  verbatim -- a real sequential pipeline (each step's return value gets
  stashed under a bespoke globals.* field name that later steps or other
  hooks depend on), not a bag of independent calls, so it stays one
  function rather than being forced into scripts/systems.lua's registry.
]]

local MachineJump            = require 'scripts.core.machine-jump'
local MemoryMap              = require 'scripts.state.memory-map'
local rawStateServiceModule  = require 'scripts.state.rawStateService'
local playerStateServiceModule = require 'scripts.state.playerStateService'
local stateEvents            = require 'scripts.core.state-events'
local dashTracker            = require 'scripts.trackers.dash-tracker'
local jumpInTracker          = require 'scripts.trackers.jump-in-tracker'
local pursuitTracker         = require 'scripts.trackers.pursuit-tracker'
local pushblockTracker       = require 'scripts.trackers.pushblock-tracker'
local attackTimingTracker    = require 'scripts.trackers.attack-timing-tracker'
local guardInputTracker      = require 'scripts.trackers.guard-input-tracker'
local gcEventTracker         = require 'scripts.trackers.gc-event-tracker'
local autoguardModule        = require 'scripts.trainers.autoguard'
local guardCancelModule      = require 'scripts.trainers.guardCancel'
local util                   = require 'scripts.utilities'
local configModule           = require 'scripts.config'
local controllerModule       = require 'scripts.core.controller'
local menuModule              = require 'scripts.ui.menu'
local charMovesModule        = require 'scripts.state.charMoves'
local playerObject            = require 'scripts.state.playerObject'
local stageSelectModule      = require 'scripts.ui.stage-select'
local frameDataModule        = require 'scripts.trainers.framedata'
local cps2HitboxModule       = require 'scripts.state.cps2-hitboxes'
local macroLuaModule          = require 'scripts.vendor.macro'
local phaseFeed              = require 'scripts.state.phase-feed'
local phaseStrip             = require 'scripts.ui.phase-strip'
local wakeupCoach             = require 'scripts.state.wakeup-coach'
local wakeupScenario          = require 'scripts.state.wakeup-scenario'
-- NOT `margin`: that is the name of the emulator's own global binding table
-- (margin.publishconfig / margin.layout), which scripts/ui/margin.lua reads by
-- name. A file-local called `margin` would shadow it for the rest of this file.
local marginModule           = require 'scripts.ui.margin'
local scrubClickModule       = require 'scripts.ui.scrub-click'
local scrubReadoutModule     = require 'scripts.ui.scrub-readout'
local transportModule        = require 'scripts.ui.transport'

return function()
	-- THE MACHINE-JUMP SEAM, installed before anything that could be
	-- invalidated by one exists.
	--
	-- With fbneo-rr's `rewind.registerseek` present, EVERY seek announces --
	-- including a bare `rewind.step` from a probe, which scrub-live.lua never
	-- sees -- and the emulator is the single writer. Without it (any build
	-- before that binding, and stock FBNeo) this returns false and
	-- scripts/state/scrub-live.lua announces for itself instead, covering the
	-- clicked-tape path only. Exactly one of the two is ever active; see
	-- machine-jump.lua for why two writers would be worse than one.
	--
	-- Its consequences are attached by scripts/hooks/machine-jump-policy.lua,
	-- which scripts/hooks/savestate.lua wires at require time.
	MachineJump.install_rewind_hook()

	globals.modules.frameskipService.registerStart()
	rawStateServiceModule.registerStart()
	playerStateServiceModule.registerStart()

	-- The PHASE model -- attacker, defender and downed -- published to
	-- fbneo-rr's timeline panel (Alt+L). It subscribes to the frameskip service
	-- above rather than hooking the tick address itself: the Lua hook table
	-- holds ONE function per address, so a second registerexec on
	-- MAIN_LOOP_POST_DISPATCH would replace the service that everything else
	-- here depends on.
	--
	-- Returns nil on a build without the vsav.* bridge, which is the normal
	-- case for stock FBNeo; the panel then keeps drawing its own block model and
	-- nothing else notices.
	phaseFeed.attach()
	-- The in-game surface for the same segment stream the panel gets. It reads
	-- what the feed published rather than the model directly, so the two cannot
	-- drift apart -- a strip disagreeing with the panel would be a bug nobody
	-- could see was a bug.
	phaseStrip.attach()
	-- Judges the wakeup input against the model's actionable tick and hands the
	-- answer to the strip. Per TICK, not per frame: the verdict is in ticks, and
	-- at turbo a frame is one or two of them.
	wakeupCoach.attach()

	-- THE SCENARIO FEATURE: record a knockdown, open the wakeup region, let a
	-- named fill policy answer for the defender there, judge it. Hotkey 6 arms
	-- it, hotkey 7 asks the oracle, and everything it does shows in the "VSAV
	-- Readout" tab under the group "Scenario".
	--
	-- This attaches only the TICK half (the judgement); the fill runs on the
	-- frame clock in hooks/register-before.lua, because that is where the shared
	-- key table is and because FillPolicy.step's one-row lead is calibrated
	-- against joypad.set landing on the NEXT frame.
	--
	-- Its coach is PRIVATE and not the pair wakeupCoach.attach() just made: those
	-- read joypad.getdown(), the physical pad, and a policy's press is never on
	-- the physical pad -- judging it there would report "nothing was pressed" on
	-- every run and look exactly like a policy that is not wired.
	--
	-- Silent until armed; returns nil on a build with no frameskip service.
	wakeupScenario.attach()

	-- THE MARGINS AROUND THE GAME. Resolves the "Margins" menu category and
	-- publishes the layout to the shell, plus whatever the phase strip handed
	-- over for the legend band.
	--
	-- PER TICK, for the same reason phaseFeed above is: it rides the frameskip
	-- service rather than hooking the tick address itself, because the Lua hook
	-- table holds ONE function per address and a second registerexec on
	-- MAIN_LOOP_POST_DISPATCH would replace the service everything here depends
	-- on.
	--
	-- The options are read through a function rather than captured, because
	-- globals.config.options is REPLACED (not mutated) when the settings are
	-- reloaded -- capturing the table once would pin the margins to whatever was
	-- configured at startup, which looks exactly like the menu not working.
	--
	-- Returns nil on a build with no margin.* bridge, which is the normal case
	-- for stock FBNeo; the shell then keeps its own built-in default, which is
	-- the same arrangement.
	marginModule.attach(function() return globals.config.options end)

	-- CLICKING THE TAPE SEEKS THE REWIND RING. The scrub ribbon the band just
	-- gained says, per cell and before any click, whether the machine can be put
	-- back there; this is what lets you actually go.
	--
	-- ON THE DRAWN FRAME, NOT THE TICK, and that is forced rather than chosen:
	-- `imgui.GetMousePos` / `IsMouseClicked` raise anywhere except inside an
	-- `imgui.register` callback (lua_imgui.cpp's imgui_require_in_render), which
	-- runs once per rendered frame. A press is a frame-clock event anyway -- a
	-- human cannot click twice inside one frame -- so nothing about the seek
	-- itself is sampled on the wrong clock. What it lands ON is a TICK offset,
	-- and `Scrub.plan` is the thing that keeps those two straight.
	--
	-- Returns nil on a build without the mouse bindings (fbneo-rr 7a4f0c9b4) or
	-- without the imgui bridge at all, which is the normal case for stock FBNeo:
	-- the ribbon still draws and the tape is simply not clickable, rather than a
	-- callback raising on its first frame.
	scrubClickModule.attach()

	-- THE TAPE DECK: hold, step, record, stop, and REVIEW the last N frames.
	--
	-- ONE SLOT, TWO TENANTS, AND THE ORDER MATTERS. `imgui.register` is
	-- singular -- `ClearLuaCallback("imgui")` means a second call anywhere
	-- REPLACES the first, which scrub-click.lua says where it claims the slot
	-- one line above. So the deck takes the slot and carries the click path
	-- through it rather than registering on top and silently deleting it: a
	-- scrub that stopped working because a transport was added is a bug nothing
	-- here would attribute correctly. `ScrubClick.frame` runs FIRST, which is
	-- the order the two had when the click path was alone.
	--
	-- `scrubClickModule.attach()` above still runs, and is not redundant: it is
	-- the capability check ("this build has no mouse bindings"), and if the deck
	-- cannot attach -- a build with no imgui bridge, or one predating
	-- imgui.Button -- the slot stays where it was. Failure-safe in the direction
	-- that keeps the older feature working.
	--
	-- It publishes nothing to the margin band and takes NO band height: the
	-- bottom band is already dropping chips at this rig's width, and a transport
	-- that cost the band 25px would cost the game its pixels. The deck is a
	-- floating ImGui plate anchored to the band's own published geometry.
	transportModule.attach(scrubClickModule.frame)

	-- WHICH FRAME A CLICK WOULD LAND ON, DRAWN AT THE POINTER. The deck above
	-- already renders `Transport.hover_text` and it is the right line; it is in
	-- the wrong PLACE, because the deck is a floating window the user can
	-- collapse -- and every screenshot taken on 2026-08-08 shows it collapsed to
	-- `> TAPE DECK`, so the answer was computed and drawn where it could not be
	-- read. This draws the SAME STRING beside the pointer as ink on the `debug`
	-- gui layer, in addition to the deck's copy rather than instead of it.
	--
	-- AFTER `transportModule.attach`, and it has to be: this reads
	-- `ScrubClick.hover`, which `ScrubClick.frame` writes from inside the shared
	-- `imgui.register` slot the line above owns. The gui layers run later in the
	-- same rendered frame (`FBA_LuaRenderImGui` at vid_imguioverlay.cpp:740, the
	-- layers at :742), so the plate is drawn at the pointer that frame's hover
	-- was computed from -- not last frame's.
	--
	-- Returns nil on a build with no `gui.registerlayer` or no hires drawing;
	-- the deck's copy is then the only one, which is where this started.
	scrubReadoutModule.attach()

	-- state-events.lua's delta subjects must exist before any tracker
	-- subscribes to them.
	stateEvents.registerStart()
	dashTracker.registerStart()
	jumpInTracker.registerStart()
	pursuitTracker.registerStart()
	pushblockTracker.registerStart()
	attackTimingTracker.registerStart()
	guardInputTracker.registerStart()
	gcEventTracker.registerStart()
	autoguardModule.registerStart()
	guardCancelModule.registerStart()

	util.load_training_data()
	globals.config.options = configModule.registerBefore()
	globals.ui.show_menu = false
	globals.modules.controllerModule = controllerModule.registerStart()
	globals.modules.util = util.registerStart()
	globals.modules.menuModule = menuModule.registerStart()
	globals.modules.getCharacter = util.get_character
	globals.modules.get_bishamon_ubk_ranges_by_char = charMovesModule.get_bishamon_ubk_ranges_by_char()

	player_objects = {
		playerObject.make_player_object(1, MemoryMap.P1_BASE, "P1"),
		playerObject.make_player_object(2, MemoryMap.P2_BASE, "P2")
	}
	P1 = player_objects[1]
	P2 = player_objects[2]
	stageSelectModule.registerStart()
	frameDataModule.registerStart(globals.config.options.mo_enable_frame_data)
	cps2HitboxModule.registerStart(globals)
	macroLuaModule.registerStart()
end
