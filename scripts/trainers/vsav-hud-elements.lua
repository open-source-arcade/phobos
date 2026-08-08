--[[
  PER-ELEMENT HUD HIDING, driven from the training menu's "Video" category.

  HOW TO SEE IT WORK
    Load the trainer, open the training menu (Coin/Select), and go to the
    "Video" category -- the same category the layer toggles live in. The HUD
    rows are BELOW them, and every entry starts on "Game Default", which
    writes nothing at all:

      P1 Life Bar       : Game Default | Hidden
      P2 Life Bar       : Game Default | Hidden
      P1 Name Plate     : Game Default | Hidden
      P2 Name Plate     : Game Default | Hidden
      P1 Bar Surround   : Game Default | Hidden
      P2 Bar Surround   : Game Default | Hidden
      P1 Outer Pair     : Game Default | Hidden
      P2 Outer Pair     : Game Default | Hidden

    "Show Everything" resets these along with the layer rows -- it walks
    MENU_ITEMS in both modules, so a row added later cannot be left behind by
    the one control whose whole job is to be the way back.

  OFFLINE CHECK
    lua scripts/tests/run.lua          # hud_elements_spec

  LIVE CHECK -- and it has NOT been run:
    lemalta test vsavj --alongside \
      --lua scripts/probes/video/verify_hud_elements.lua \
      --log hud_elements.log --marker HUD_ELEMENTS_DONE --timeout 240

  ---------------------------------------------------------------------
  THIS IS A DIFFERENT KIND OF TOGGLE FROM THE LAYER ROWS ABOVE IT, AND THE
  DIFFERENCE IS NOT COSMETIC.

  scripts/trainers/vsav-video-layers.lua writes the EMULATOR's nBurnLayer /
  nSpriteEnable. Nothing emulated sees it: not a savestate, not rewind, not a
  movie, not spec.rollout.

  This module writes EMULATED MEMORY -- one word per hidden sprite entry, in
  the game's own HUD sprite list at 0xFF5D98. It has to, because
  `[MEASURED 2026-08-06, reproduced 2026-08-07]` there is no renderer-side
  mask that cuts the HUD any finer than "every object": every VSAV object
  sits in sprite band 7. docs/video-layers-decoded.md section 8.1.

  What keeps that honest, and it is worth stating rather than assuming:

    * THE BYTES WE WRITE ARE READ BY EXACTLY ONE THING -- the sprite-program
      interpreter at 0x01BB0A. `[ROM]` `lea -0x2268(a5),a1` occurs at two
      addresses in the whole image and both are writers inside handler 1.
      No game rule reads a HUD sprite entry, so no game rule can notice.
    * WE WRITE ONLY THE Y OFFSET. The tile, the palette and the X are left
      exactly as the game wrote them, so a hidden element that the game
      rebuilds mid-hide comes back correct rather than corrupt, and putting
      it back is the same single word.
    * THE GAME REBUILDS THE GAUGE ENTRIES EVERY FRAME REGARDLESS, so nothing
      accumulates and nothing has to be un-done.

    * BUT IT IS STILL EMULATED MEMORY, so unlike the layer rows it CAN travel
      inside a savestate. The exposure is one frame wide for the gauges --
      0x0893FA overwrites them next frame -- but the twelve name-plate and
      surround entries are only rebuilt when a character changes, so a state
      saved with those hidden restores with them hidden until the next
      character change. Say so rather than claiming parity.

  ---------------------------------------------------------------------
  WHY memory.hookexec AND NOT emu.registerafter

  The game builds this list AND consumes it inside one emulated frame.
  emu.registerbefore runs before that frame's CPU work and emu.registerafter
  after it, so BOTH sit outside the window: a write from either is overwritten
  by the next frame's rebuild before anything reads it. A version of this
  feature built on registerafter would appear to work, do nothing, and be
  indistinguishable from a wrong offset.

  memory.hookexec fires when the 68000 executes an address. HOOK_SITES in
  scripts/state/hud-elements.lua are 0x089310 and 0x0892AE -- `[ROM]` the
  instructions immediately after the last gauge emitter returns, on the two
  paths that build this list. hookexec is the SHARED variant deliberately:
  memory.registerexec on an address another system already hooks would
  silently replace it.

  `[OPEN]` whether the draw pass runs before or after handler 1 within a
  frame. Either answer works -- the write is re-applied every frame, so the
  worst case is a toggle taking effect one frame late -- but it has not been
  measured, so no one-frame claim is made here. The probe settles it.

  ---------------------------------------------------------------------
  hide_super_meter IS SUPERSEDED, NOT REVIVED.

  docs/settings-inventory.md section 4.1 lists it among 34 keys with no
  reader anywhere. It predates all of the above, it names one element out of
  the eight that turn out to exist, and it is a plain boolean where every
  other Video row is the Game Default | Hidden two-choice list -- reviving it
  would make the super meter the one row that behaves differently from its
  neighbours. It stays on that document's delete list. (The super/ES meter is
  a SEPARATE object with its own handler at 0x08B1D6 and is not decoded yet;
  see docs/hud-elements-decoded.md section 7.)
--]]

local HudElements = require 'scripts.state.hud-elements'

local HudTrainer = {}

HudTrainer.CHOICE_DEFAULT = 1
HudTrainer.CHOICE_HIDDEN  = 2
HudTrainer.CHOICE_COUNT   = 2

-- The menu rows, one per element, in the order the elements are declared --
-- which puts the life bars first, because they are what anybody came for.
-- Built from HudElements.ELEMENTS rather than listed here, so the menu
-- cannot drift from the module that knows which bytes a row owns.
HudTrainer.MENU_ITEMS = {}
do
	local WHY = "\nThis writes the game's own HUD sprite list, not the "
		.. "emulator's layer mask -- there is no renderer-side mask that "
		.. "hides the HUD without the fighters.\n"
		.. "Game Default puts the entry back on the next frame."
	for i = 1, #HudElements.ELEMENTS do
		local e = HudElements.ELEMENTS[i]
		HudTrainer.MENU_ITEMS[i] = {
			kind = e.kind,
			option = "hud_hide_" .. e.kind,
			label_key = "HUD_HIDE_" .. string.upper(e.kind),
			desc_key = "HUD_HIDE_" .. string.upper(e.kind) .. "_DESC",
			label = e.label,
			description = "Hide " .. e.label .. " on its own -- "
				.. e.entries .. " sprite entries at +0x"
				.. ("%02X"):format(e.offset) .. " of the HUD list.\n"
				.. e.note .. WHY,
		}
	end
end

-- options table -> { <kind> = true, ... }. Anything that is not a legal
-- choice reads as Game Default, so a stale or hand-edited
-- training_settings.json cannot arm something the menu could not produce.
function HudTrainer.wanted(options)
	local out = {}
	if type(options) ~= "table" then return out end
	for i = 1, #HudTrainer.MENU_ITEMS do
		local item = HudTrainer.MENU_ITEMS[i]
		local v = options[item.option]
		if type(v) == "number" and v == math.floor(v)
		   and v > HudTrainer.CHOICE_DEFAULT and v <= HudTrainer.CHOICE_COUNT then
			out[item.kind] = true
		end
	end
	return out
end

function HudTrainer.any_wanted(want)
	if type(want) ~= "table" then return false end
	for _ in pairs(want) do return true end
	return false
end

-- "Show Everything", the HUD half. Returns how many rows it changed so a
-- caller can skip the settings write when there was nothing to do.
function HudTrainer.reset_options(options)
	if type(options) ~= "table" then return 0 end
	local changed = 0
	for i = 1, #HudTrainer.MENU_ITEMS do
		local option = HudTrainer.MENU_ITEMS[i].option
		if options[option] ~= HudTrainer.CHOICE_DEFAULT then
			options[option] = HudTrainer.CHOICE_DEFAULT
			changed = changed + 1
		end
	end
	return changed
end

local function catalog_lookup(S, section, key)
	if type(S) ~= "table" then return nil end
	local menu = S.menu
	if type(menu) ~= "table" then return nil end
	local tbl = menu[section]
	if type(tbl) ~= "table" then return nil end
	local v = tbl[key]
	if type(v) == "string" and v ~= "" then return v end
	return nil
end

function HudTrainer.menu_label(S, item)
	return catalog_lookup(S, "labels", item.label_key) or item.label
end

function HudTrainer.menu_description(S, item)
	return catalog_lookup(S, "descriptions", item.desc_key) or item.description
end

-- ---------------------------------------------------------------------
-- LIVE
-- ---------------------------------------------------------------------

local want = {}          -- kind -> true, refreshed each frame from options
local saved = {}         -- kind -> the Y words the game wrote, before we hid it
local removers = nil     -- hookexec removers, nil until installed
local fired = 0          -- how many times the mid-frame hook has run
local writes = 0         -- how many words it has written

local function holding_anything()
	for _ in pairs(saved) do return true end
	return false
end

-- Resolved per call rather than captured at require time, so a build without
-- the bindings is a clean no-op and a spec can swap in a fake.
local function api()
	if type(memory) == "table"
	   and type(memory.hookexec) == "function"
	   and type(memory.readword) == "function"
	   and type(memory.readdword) == "function"
	   and type(memory.writeword) == "function" then
		return memory
	end
	return nil
end

function HudTrainer.supported() return api() ~= nil end
function HudTrainer.installed() return removers ~= nil end
function HudTrainer.stats() return fired, writes end

--[[ The mid-frame write. Three states per element, and the third one is the
  one that is easy to leave out:

    wanted, not held  -> snapshot its Y words, THEN park it
    wanted, held      -> park it again (the gauges are rebuilt every frame)
    not wanted, held  -> put the snapshot back and stop holding it

  Deliberately does nothing when plan() refuses -- a half-built list, a
  missing HUD object and "nothing is hidden" are all normal, and only the
  probe needs to tell them apart. But note that a refusal must NOT drop the
  snapshots: the HUD goes away between rounds and comes back, and forgetting
  what we were holding across that gap is how an element gets stranded.
--]]
local function on_hook()
	local M = api()
	if not M then return end
	fired = fired + 1

	local read16 = function(a) return M.readword(a) end
	local p = HudElements.plan(read16, function(a) return M.readdword(a) end, want)
	if not p.ok then return end

	for i = 1, #HudElements.ELEMENTS do
		local e = HudElements.ELEMENTS[i]
		if want[e.kind] then
			if not saved[e.kind] then
				saved[e.kind] = HudElements.snapshot_element(read16, e)
			end
		elseif saved[e.kind] then
			local back = HudElements.restore_writes(e, saved[e.kind])
			if back then
				for j = 1, #back do
					M.writeword(back[j].address, back[j].value)
					writes = writes + 1
				end
			end
			saved[e.kind] = nil
		end
	end

	for i = 1, #p.writes do
		M.writeword(p.writes[i].address, p.writes[i].value)
		writes = writes + 1
	end
end

-- Installed once, on the first frame a row asks for anything. Not at require
-- time: a hook that is always armed costs every user of this script a
-- per-instruction comparison for a feature almost nobody has turned on.
local function install()
	local M = api()
	if not M or removers then return false end
	removers = {}
	for i = 1, #HudElements.HOOK_SITES do
		local rm = M.hookexec(HudElements.HOOK_SITES[i], 2, on_hook)
		if type(rm) == "function" then removers[#removers + 1] = rm end
	end
	return true
end

-- Take the hooks back off and let the game redraw. Removing rather than
-- leaving an inert hook matters for the same reason installing lazily does,
-- and it is what makes "Game Default" cost nothing once it is chosen.
function HudTrainer.uninstall()
	if not removers then return false end
	for i = 1, #removers do
		if type(removers[i]) == "function" then removers[i]() end
	end
	removers = nil
	return true
end

-- Runs from emu.registerafter. It does NOT write anything itself -- it only
-- decides what the mid-frame hook will do, and arms or disarms that hook.
-- Returns true when a hook is currently installed, so a probe can prove the
-- module is not a no-op.
-- THE HOOK STAYS ON WHILE WE ARE STILL HOLDING A SNAPSHOT, which is why the
-- condition is not simply "does any row say Hidden". Going quiet the instant
-- the last row goes back to Game Default would leave the twelve persistent
-- entries parked off-screen with nothing to put them back -- the hook has to
-- survive one more firing to do the restore, and only then come off.
function HudTrainer.registerAfter(options)
	want = HudTrainer.wanted(options)
	if HudTrainer.any_wanted(want) or holding_anything() then
		install()
	else
		HudTrainer.uninstall()
	end
	return removers ~= nil
end

-- Runs from emu.registerexit. Puts everything back with ONE synchronous pass
-- rather than by going quiet: at exit there is no next frame to do it in, and
-- the gauges' self-repair does not extend to the name plates or the surround.
function HudTrainer.restore()
	want = {}
	local M = api()
	if M and holding_anything() then
		for i = 1, #HudElements.ELEMENTS do
			local e = HudElements.ELEMENTS[i]
			if saved[e.kind] then
				local back = HudElements.restore_writes(e, saved[e.kind])
				if back then
					for j = 1, #back do M.writeword(back[j].address, back[j].value) end
				end
				saved[e.kind] = nil
			end
		end
	end
	saved = {}
	return HudTrainer.uninstall()
end

return HudTrainer
