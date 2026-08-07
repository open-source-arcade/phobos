--[[
  BACKGROUND, LAYER and SPRITE-BAND hiding, driven from the training menu's
  "Video" category.

  HOW TO SEE IT WORK
    Load the trainer, open the training menu (Coin/Select), and go to the
    "Video" category. Every entry starts on "Game Default", which writes
    nothing at all -- a fresh install renders exactly as before.

      Hide Background       : Game Default | Hidden   nBurnLayer 0x0E
      Hide Fighters + HUD   : Game Default | Hidden   nBurnLayer 0x01
      Scroll 1              : Game Default | Hidden   nBurnLayer 0x02
      Scroll 2              : Game Default | Hidden   nBurnLayer 0x04
      Scroll 3              : Game Default | Hidden   nBurnLayer 0x08
      Band 0 (empty)        : Game Default | Hidden   nSpriteEnable 0x01
      Band 1 (empty)        : Game Default | Hidden   nSpriteEnable 0x02
      Band 2 (empty)        : Game Default | Hidden   nSpriteEnable 0x04
      Band 3 (empty)        : Game Default | Hidden   nSpriteEnable 0x08
      Band 4 (empty)        : Game Default | Hidden   nSpriteEnable 0x10
      Band 5 (empty)        : Game Default | Hidden   nSpriteEnable 0x20
      Band 6 (empty)        : Game Default | Hidden   nSpriteEnable 0x40
      Band 7 (all objects)  : Game Default | Hidden   nSpriteEnable 0x80
      Show Everything                                 -- press to reset all

    Pick "Hidden" on the background and the stage art goes on the next drawn
    frame; the fighters and the life bars stay, because those are sprites.
    Put it back on "Game Default" and exactly what was there before comes
    back -- not an assumed 0xFF. Reloading the Lua script, or quitting, also
    puts it back (scripts/hooks/register-exit.lua).

    THE FOUR nBurnLayer BITS ARE EACH INDIVIDUALLY SWITCHABLE, but only three
    of them get a new row: bit 0 already had one. "Hide Fighters + HUD" IS
    nBurnLayer bit 0 and nothing else, so a second row for it would be the
    same switch under a second name. "Hide Background" is the only grouped
    entry -- it covers the same three bits as the three Scroll rows, and the
    two compose by UNION: a layer is hidden if ANY row asks for it, and comes
    back when the last row asking has gone back to Game Default. Nothing here
    is order-dependent.

  OFFLINE CHECK
    lua scripts/tests/run.lua          # video_layers_spec, 100% must pass

  ---------------------------------------------------------------------
  THE SPRITE BANDS ARE EXPOSED, AND SEVEN OF THE EIGHT DO NOTHING IN VSAV

  `nSpriteEnable`'s 8 bits filter CPS2 objects by the object's own 3-bit
  hardware PRIORITY BAND -- `[SOURCE]` fbneo-rr
  `src/burn/drv/capcom/cps_obj.cpp:411`:

      INT32 v = BURN_ENDIAN_SWAP_INT16(ps[0]) >> 13;
      if ((nSpriteEnable & (1 << v)) == 0) continue;

  `[MEASURED 2026-08-07]` -- and independently on 2026-08-06 --
  scripts/probes/video/investigate_sprite_bands.lua sweeps the eight bits one
  at a time and measures, per band, how much of the HUD region and of the
  fighter region changes against a paired baseline and a null control. SEVEN
  OF THE EIGHT BANDS MOVE NOTHING. The decisive line is not the per-band
  table, it is the direct comparison:

      CONFIRM 0x7F vs 0x00 (band 7 cleared vs ALL sprites off):
        fighter region differs by 0.0%
        HUD     region differs by 0.0%

  Clearing band 7 alone produces a frame IDENTICAL to clearing every sprite.
  Every VSAV object appears to live in band 7; bands 0-6 move nothing because
  nothing uses them.

  SO THE MENU SAYS SO. A toggle that appears to work and changes nothing is
  worse than an absent one, so each band row carries what the sweep found in
  its own LABEL -- "Band 3 (empty)" rather than "Band 3" -- and its
  description says the switch is real and the effect is not. The labels are
  generated from SPRITE_BAND_IN_USE below, which is the measurement, so a
  re-measurement that moves a band moves the label with it.

  THEY ARE STILL EXPOSED, for three reasons. The bits are real and writable;
  "we measured this and it does nothing" is a fact worth being able to
  re-check from the menu in one keypress rather than from a probe; and the
  `[OPEN]` below means band 7's row is not certainly a duplicate of the
  sprites row.

  `[OPEN]` It is indistinguishable from Lua whether band 7 is genuinely every
  object's hardware priority, or whether `sprite_mask` bit 7 is acting as a
  master enable in this build: the frames are identical either way.
  Separating the two means reading the priority nibble in `cps_obj.cpp`,
  which is fbneo-rr's lane.

  `[MEASURED 2026-08-06]` THE HUD IS SPRITES.
  scripts/probes/video/verify_hud_is_sprites.lua: with sprites off the HUD
  band changed 56.9% against a 40.6% fighter-band control. So the HUD goes
  when the object plane goes, it cannot be touched by any scroll-layer bit,
  and -- given the band sweep above -- THERE IS NO HUD-ONLY TOGGLE. The
  second entry is named for what it does rather than for what was wanted.

  ---------------------------------------------------------------------
  WHICH API, AND WHY -- emu.setlayers, NOT scripts/state/video/layers.lua

  There are two ways to hide a scroll layer in this project and they are not
  interchangeable. This module uses `emu.setlayers` for EVERY toggle.

  * `emu.setlayers{...}` writes the EMULATOR's `nBurnLayer` / `nSpriteEnable`
    and nothing else. `[SOURCE]` fbneo-rr `src/burner/lua/lua_fba.cpp`
    `fba_setlayers()` assigns those two globals and returns the previous
    pair. It writes no emulated memory, so it is invisible to savestates,
    rewind, movies and `spec.rollout` (which sets `pBurnDraw = NULL`, so the
    mask is never read).

  * `scripts/state/video/layers.lua` writes the GAME's work-RAM shadow of the
    CPS-B layer-control word (0xFF8032 / 0xFF8156). That is emulated memory:
    a savestate taken with the background off restores with it off, and a
    rollout replaying that RAM computes against a word the player never set.

  A view preference must not be able to travel inside a savestate, so the
  emulator-side mask is the correct one here. Three more reasons, in order of
  weight:

    1. THE SPRITE TOGGLES LEAVE NO CHOICE. `[ROM]` there is no OBJ enable bit
       anywhere in the CPS-A/CPS-B register file -- `Cps2Layers()` sets
       `nDrawMask = 1` unconditionally. Sprites are reachable ONLY through
       `nBurnLayer` bit 0 and `nSpriteEnable`. Driving every toggle through
       one API gives one snapshot, one restore path and one failure mode
       instead of two.
    2. EXACT RESTORE. `emu.setlayers` returns the PREVIOUS `{mask,
       sprite_mask}`, so "put it back" is a value we were handed rather than
       an assumed 0xFF.
    3. THE GAME RE-ARMS ITS OWN SHADOW. `[ROM]` ~190 `move.w #imm, 0x32(a5)`
       sites re-write the layer-control shadow on every screen/stage
       transition, so the game-side route needs a per-frame write into
       emulated RAM to survive as a user setting. The emulator-side mask
       needs no such thing.

  `scripts/state/video/layers.lua` is NOT superseded. It stays the right tool
  for anything that is a question about the GAME's view of its own layers --
  the readout panel, the register decode, checking what a stage asked for.
  This module is a question about the picture.

  ---------------------------------------------------------------------
  IT MUST NOT BE ABLE TO STRAND ANYONE IN A HIDDEN PICTURE

  Six rules, each aimed at a specific way that could happen:

  * "Game Default" ASSERTS NOTHING. On the transition out of Hidden the
    snapshot's bits are written back once, the snapshot is dropped, and this
    module goes quiet. It never holds a value at Game Default, so it cannot
    pin something hidden while claiming to be off.
  * ONLY THE BITS WE OWN ARE TOUCHED. Restore puts those bits back from the
    snapshot and leaves every other bit at whatever it is NOW, so another
    writer (the Win32 layer dialog, `ToggleLayer()`) is composed with rather
    than clobbered. Tracked per REGISTER: `owned` for `nBurnLayer`,
    `owned_sprite` for `nSpriteEnable`.
  * NO SNAPSHOT UNLESS WE ACTUALLY CHANGED SOMETHING. If a bit was already
    clear when the user chose Hidden, we wrote nothing and we restore
    nothing -- putting back a state we did not cause is how a toggle
    re-hides something it never hid.
  * "SHOW EVERYTHING" IS ONE KEYPRESS BACK. `reset_options` walks
    MENU_ITEMS, so a toggle added later is covered without anyone
    remembering to add it -- the spec asserts exactly that. It sets the
    OPTIONS rather than writing the machine, so the next per-frame tick does
    the restore through the same path Game Default uses; there is no second
    restore route that could disagree with the first.
  * THE MENU CANNOT HIDE ITSELF. It is drawn by the Lua GUI layer
    (`gui.text`, scripts/ui/menu/render.lua), which runs downstream of the
    emulated hardware and reads neither global. With every layer and every
    band hidden the screen is black and the menu is still on it, still
    navigable, still saying "Hidden". That is why a black screen is a
    recoverable state rather than a lockout.
  * THE FAILURE DIRECTION IS "YOU CAN SEE THE GAME AGAIN". `[SOURCE]`
    `nBurnLayer` is reset to 0xFF by DrvInit, and both globals are process
    globals initialised to 0xFF (`src/burn/burn.cpp:61-62`), so nothing this
    module hides can outlive the emulator process.

  ONE ASYMMETRY THAT IS NEW AND IS WORTH KNOWING. `[SOURCE]`
  `emu.setlayers`' own @luadoc: *"nBurnLayer is reset to 0xFF by DrvInit, so
  a game load or a hard reset restores all layers; nSpriteEnable is NOT reset
  there and persists until something writes it."* The band rows are therefore
  the ONLY controls here that survive a game load in the hidden state. They
  survive it CONSISTENTLY -- the menu still reads Hidden and the per-frame
  tick still owns them -- but a driver reset no longer doubles as a way out,
  so "Show Everything" and the exit hook are what that role falls to. Until
  2026-08-07 this module wrote `nSpriteEnable` never, and that paragraph read
  as a reason not to; exposing the bands is what changed it.

  One hazard from outside this module, survivable:

    THE WIN32 LAYER DIALOG'S CANCEL. `[SOURCE]`
    `src/burner/win32/sfactd.cpp` `SFactdExit()` restores `nBurnLayer` from
    the value it captured when the dialog opened and sets
    `nSpriteEnable = 0xFF` UNCONDITIONALLY. The per-frame tick puts our bits
    back on the next frame. `[OPEN]` we cannot detect that the dialog is
    open, so for the frames it is up the two writers fight; nothing is
    corrupted, the picture flickers between them.
]]

local Registers = require 'scripts.state.video.registers'

local VideoLayers = {}

-- ---------------------------------------------------------------------
-- Pure. Everything down to the "LIVE" banner is decidable without a
-- machine, which is the point: which mask a menu choice produces is
-- catchable in scripts/tests/video_layers_spec.lua before a pixel moves.
-- ---------------------------------------------------------------------

local band = Registers.band
local function bclear(mask, bits) return mask - band(mask, bits) end
local function bor(a, b) return a + b - band(a, b) end

-- Which of the two emulator globals a toggle writes. Two registers, so a bit
-- VALUE alone no longer identifies a bit: nBurnLayer 0x01 is sprites and
-- nSpriteEnable 0x01 is band 0. Every ownership and restore decision below is
-- keyed on this pair, never on the value alone.
VideoLayers.LAYER  = "layer"    -- nBurnLayer
VideoLayers.SPRITE = "sprite"   -- nSpriteEnable

-- `nBurnLayer`'s bits, from `[SOURCE]` fbneo-rr `src/burn/burn.cpp:61` and
-- the `emu.layers` @luadoc: sprites 0x01, scroll1 0x02, scroll2 0x04,
-- scroll3 0x08.
--
-- These are NOT Registers.ENABLE_BIT. That table is the CPS-B layer-control
-- word's enable bits -- a different register that happens to use the same
-- three values for the same three layers. Aliasing them here would publish a
-- coincidence as a shared fact.
VideoLayers.BURN_LAYER_BIT = {
	sprites = 0x01, scroll1 = 0x02, scroll2 = 0x04, scroll3 = 0x08,
}

-- WHICH SPRITE PRIORITY BANDS VSAV ACTUALLY DRAWS INTO.
-- `[MEASURED 2026-08-07]` scripts/probes/video/investigate_sprite_bands.lua,
-- re-run of the 2026-08-06 sweep. Bands 0-6 change nothing above the
-- animation drift floor; clearing band 7 alone gives a frame identical to
-- clearing every sprite. This table IS the finding: the band labels and
-- descriptions are generated from it, so a re-measurement that moves a band
-- moves what the menu says about it.
VideoLayers.SPRITE_BAND_IN_USE = { [7] = true }
VideoLayers.SPRITE_BAND_MEASURED = "2026-08-07"

-- "The background" is every scroll layer, and that is a consequence of the
-- measurement rather than a taste call: the fighters are objects `[ROM]` and
-- the HUD is objects `[MEASURED 2026-08-06]`, so nothing the player needs to
-- see is on a scroll plane. Whatever else VSAV parks on SCROLL1 is scenery
-- by elimination.
--
-- "The fighters and the HUD" is the whole object plane, for the reason at
-- the top of this file: no single `nSpriteEnable` band cuts it any finer in
-- this game.
VideoLayers.BITS = {
	background = 0x02 + 0x04 + 0x08,   -- scroll1|scroll2|scroll3
	sprites    = 0x01,
	scroll1    = 0x02,
	scroll2    = 0x04,
	scroll3    = 0x08,
}
for n = 0, 7 do VideoLayers.BITS["band" .. n] = 2 ^ n end

-- Menu choices. 1 is always "Game Default" and writes nothing, same contract
-- as scripts/trainers/vsav-test-menu.lua's lists.
VideoLayers.CHOICE_DEFAULT = 1
VideoLayers.CHOICE_HIDDEN  = 2
VideoLayers.CHOICE_COUNT   = 2

-- What a band row says about itself, earned from SPRITE_BAND_IN_USE above
-- rather than typed. A dead switch that looks live is the failure this
-- exists to prevent, so the emptiness is in the LABEL, where it is readable
-- without selecting the row.
function VideoLayers.band_status_text(n)
	if VideoLayers.SPRITE_BAND_IN_USE[n] then return "all objects" end
	return "empty"
end

function VideoLayers.band_label(n)
	return ("Band %d (%s)"):format(n, VideoLayers.band_status_text(n))
end

function VideoLayers.band_description(n)
	if VideoLayers.SPRITE_BAND_IN_USE[n] then
		return ("Sprite priority band %d of nSpriteEnable.\n"
			.. "Measured %s: every VSAV object draws in this band, so hiding it "
			.. "gives the same picture as Hide Fighters + HUD.\n"
			.. "Unlike the layer bits, nSpriteEnable is NOT reset by a game load "
			.. "-- Game Default or Show Everything is the way back.\n"
			.. "Game Default puts back exactly what was there.")
			:format(n, VideoLayers.SPRITE_BAND_MEASURED)
	end
	return ("Sprite priority band %d of nSpriteEnable.\n"
		.. "Measured %s: no VSAV object draws in this band. The switch is real "
		.. "and it reaches the renderer -- the picture just does not change, "
		.. "because there is nothing in here to hide.\n"
		.. "Band 7 is the one that carries every object.\n"
		.. "Game Default puts back exactly what was there.")
		:format(n, VideoLayers.SPRITE_BAND_MEASURED)
end

-- The settings the training menu exposes, and the config key each reads.
-- Kept here rather than in tree.lua so the menu cannot drift from the module
-- that knows which bits a choice means. Order is the menu's order, and
-- render.lua sends the 12th visible entry onward into a second column, so
-- the order is also what decides which rows have to fit the narrower budget
-- -- see the label-width test in the spec.
--
-- `label` / `description` are the ENGLISH fallbacks. `label_key` /
-- `desc_key` are looked up in the string catalog first, so a translated
-- build uses the catalog and a build whose catalog does not carry these keys
-- yet still renders a readable menu instead of erroring on a nil label. Only
-- the first two keys exist in the catalog today.
VideoLayers.MENU_ITEMS = {
	{ kind = "background", option = "video_hide_background",
	  register = VideoLayers.LAYER,
	  label_key = "VIDEO_HIDE_BACKGROUND", desc_key = "VIDEO_HIDE_BACKGROUND_DESC",
	  label = "Hide Background",
	  description = "Hide the stage art (all three scroll layers).\n"
		.. "The fighters and the life bars stay -- those are sprites.\n"
		.. "Game Default puts back exactly what was there." },
	{ kind = "sprites", option = "video_hide_sprites",
	  register = VideoLayers.LAYER,
	  label_key = "VIDEO_HIDE_SPRITES", desc_key = "VIDEO_HIDE_SPRITES_DESC",
	  label = "Hide Fighters + HUD",
	  description = "Hide the whole sprite plane -- this takes the FIGHTERS as "
		.. "well as the HUD.\nThere is no HUD-only option: every VSAV object "
		.. "sits in one hardware priority band.\n"
		.. "Game Default puts back exactly what was there." },
}

do
	local SCROLL_DESC = "Hide this scroll layer on its own -- nBurnLayer bit %d.\n"
		.. "Hide Background covers all three at once; the two compose, and a "
		.. "layer comes back when the last row asking for it does.\n"
		.. "Game Default puts back exactly what was there."
	for n = 1, 3 do
		VideoLayers.MENU_ITEMS[#VideoLayers.MENU_ITEMS + 1] = {
			kind = "scroll" .. n,
			option = "video_hide_scroll" .. n,
			register = VideoLayers.LAYER,
			label_key = "VIDEO_HIDE_SCROLL" .. n,
			desc_key = "VIDEO_HIDE_SCROLL" .. n .. "_DESC",
			label = "Scroll " .. n,
			description = SCROLL_DESC:format(n),
		}
	end
	for n = 0, 7 do
		VideoLayers.MENU_ITEMS[#VideoLayers.MENU_ITEMS + 1] = {
			kind = "band" .. n,
			option = "video_hide_band" .. n,
			register = VideoLayers.SPRITE,
			band = n,
			label_key = "VIDEO_HIDE_BAND" .. n,
			desc_key = "VIDEO_HIDE_BAND" .. n .. "_DESC",
			label = VideoLayers.band_label(n),
			description = VideoLayers.band_description(n),
		}
	end
end

-- The "Show Everything" button. Not a MENU_ITEMS row -- it has no option of
-- its own and no Hidden/Default value -- but it is part of the category, and
-- the spec sizes it against the same budget as the rows.
VideoLayers.RESET_LABEL_KEY = "VIDEO_SHOW_EVERYTHING"
VideoLayers.RESET_LABEL = "Show Everything"
VideoLayers.RESET_DESC_KEY = "VIDEO_SHOW_EVERYTHING_DESC"
VideoLayers.RESET_DESC =
	"Put every row in this category back to Game Default, in one press.\n"
	.. "The way out of a black screen: the menu is drawn by the script, not by "
	.. "the emulated hardware, so it is still here however much is hidden.\n"
	.. "Restores through the same path Game Default uses -- exactly the bits "
	.. "this menu cleared, and nothing else."

-- Catalog first, English fallback second. A nil label is not a cosmetic
-- problem: the list widget concatenates it, so it would take the whole menu
-- down on the frame the category is opened.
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

function VideoLayers.menu_label(S, item)
	return catalog_lookup(S, "labels", item.label_key) or item.label
end

function VideoLayers.menu_description(S, item)
	return catalog_lookup(S, "descriptions", item.desc_key) or item.description
end

function VideoLayers.reset_label(S)
	return catalog_lookup(S, "labels", VideoLayers.RESET_LABEL_KEY)
		or VideoLayers.RESET_LABEL
end

function VideoLayers.reset_description(S)
	return catalog_lookup(S, "descriptions", VideoLayers.RESET_DESC_KEY)
		or VideoLayers.RESET_DESC
end

-- Every nBurnLayer bit this module will ever write, so a caller (and the
-- spec) can assert that nothing outside it moves.
function VideoLayers.owned_bits()
	local all = 0
	for i = 1, #VideoLayers.MENU_ITEMS do
		local item = VideoLayers.MENU_ITEMS[i]
		if item.register == VideoLayers.LAYER then
			all = bor(all, VideoLayers.BITS[item.kind])
		end
	end
	return all
end

-- The same for nSpriteEnable. Separate function rather than a union, because
-- the two registers' bit values collide and a single number could not say
-- which register a bit belongs to.
function VideoLayers.owned_sprite_bits()
	local all = 0
	for i = 1, #VideoLayers.MENU_ITEMS do
		local item = VideoLayers.MENU_ITEMS[i]
		if item.register == VideoLayers.SPRITE then
			all = bor(all, VideoLayers.BITS[item.kind])
		end
	end
	return all
end

-- Put back `bits` from `snapshot`, keep every other bit of `current`. This
-- is what makes a restore compose with another writer instead of clobbering
-- it -- we hand back only what we took.
function VideoLayers.restore_bits(current, snapshot, bits)
	return bor(bclear(current, bits), band(snapshot, bits))
end

-- options table -> { <kind> = choice, ... }, clamped.
-- Anything that is not a legal choice comes back as Game Default, so a stale
-- or hand-edited training_settings.json cannot arm something the menu could
-- not produce.
function VideoLayers.wanted(options)
	local out = {}
	for i = 1, #VideoLayers.MENU_ITEMS do
		out[VideoLayers.MENU_ITEMS[i].kind] = VideoLayers.CHOICE_DEFAULT
	end
	if type(options) ~= "table" then return out end
	for i = 1, #VideoLayers.MENU_ITEMS do
		local item = VideoLayers.MENU_ITEMS[i]
		local v = options[item.option]
		if type(v) == "number" and v == math.floor(v)
		   and v > VideoLayers.CHOICE_DEFAULT and v <= VideoLayers.CHOICE_COUNT then
			out[item.kind] = v
		end
	end
	return out
end

-- "Show Everything". Walks MENU_ITEMS rather than naming keys, so a toggle
-- added later cannot be left behind by the one control whose whole job is to
-- be the way back. Returns how many it actually changed, so a caller can
-- skip the settings write when there was nothing to do -- and so the spec
-- can tell "it reset them" from "there was nothing to reset".
function VideoLayers.reset_options(options)
	if type(options) ~= "table" then return 0 end
	local changed = 0
	for i = 1, #VideoLayers.MENU_ITEMS do
		local option = VideoLayers.MENU_ITEMS[i].option
		if options[option] ~= VideoLayers.CHOICE_DEFAULT then
			options[option] = VideoLayers.CHOICE_DEFAULT
			changed = changed + 1
		end
	end
	return changed
end

-- THE DECISION. `current` is { mask = , sprite_mask = }. `snapshot` is
-- { mask = , sprite_mask = , owned = , owned_sprite = } or nil when this
-- module has not changed anything yet; `owned`/`owned_sprite` are the sets
-- of bits it has actually CLEARED in each register while holding that
-- snapshot, which is not the same as the set it wanted hidden -- see below.
-- Returns
--
--   { mask = , sprite_mask = , active = , active_bits = ,
--     active_sprite_bits = , changed_bits = , changed_sprite_bits = ,
--     owned_after = , owned_sprite_after = , holding = }
--
--   mask / sprite_mask   what should be asserted now, in each register
--   active               at least one toggle is asking for Hidden
--   active_bits          the nBurnLayer bits those toggles cover
--   active_sprite_bits   the nSpriteEnable bits they cover
--   changed_bits         the subset of active_bits this plan actually turns
--                        OFF, i.e. the ones that were on. THE DIFFERENCE IS
--                        THE WHOLE POINT: a bit somebody else had already
--                        cleared is not ours, and putting it back on a
--                        restore would re-show something we never hid.
--   changed_sprite_bits  the same for nSpriteEnable
--   owned_after          what we will hold after this write
--   holding              a snapshot is still needed after this write; false
--                        means the caller should drop it and go quiet
--
-- TWO PASSES, NOT ONE, and that is a fix rather than a style: the union of
-- everything wanted hidden is computed BEFORE anything is restored. With one
-- pass, "Hide Background" hidden and "Scroll 1" at Game Default gave
-- different answers depending on which row came first in MENU_ITEMS -- the
-- later row would hand back a bit the earlier one had just taken. Two
-- overlapping rows for the same bit is exactly what this category now has.
--
-- The two "quiet" cases matter more than the hiding ones:
--   * not active, no snapshot  -> current, unchanged. We assert nothing.
--   * not active, snapshot     -> our bits back from the snapshot, once.
function VideoLayers.plan(current, snapshot, want)
	local active_bits, active_sprite_bits = 0, 0
	for i = 1, #VideoLayers.MENU_ITEMS do
		local item = VideoLayers.MENU_ITEMS[i]
		if want[item.kind] == VideoLayers.CHOICE_HIDDEN then
			local bits = VideoLayers.BITS[item.kind]
			if item.register == VideoLayers.SPRITE then
				active_sprite_bits = bor(active_sprite_bits, bits)
			else
				active_bits = bor(active_bits, bits)
			end
		end
	end

	local owned        = (snapshot and snapshot.owned) or 0
	local owned_sprite = (snapshot and snapshot.owned_sprite) or 0

	local mask        = bclear(current.mask, active_bits)
	local sprite_mask = bclear(current.sprite_mask or 0xFF, active_sprite_bits)

	-- Hand back only what we are recorded as having cleared AND are no longer
	-- asking to hide. Everything else comes from the register as it is NOW,
	-- so a concurrent writer is composed with rather than overwritten.
	if snapshot then
		mask = VideoLayers.restore_bits(mask, snapshot.mask,
			bclear(owned, active_bits))
		sprite_mask = VideoLayers.restore_bits(sprite_mask, snapshot.sprite_mask or 0xFF,
			bclear(owned_sprite, active_sprite_bits))
	end

	local changed_bits        = band(current.mask, active_bits)
	local changed_sprite_bits = band(current.sprite_mask or 0xFF, active_sprite_bits)
	local owned_after         = bor(band(owned, active_bits), changed_bits)
	local owned_sprite_after  = bor(band(owned_sprite, active_sprite_bits), changed_sprite_bits)

	return {
		mask = mask,
		sprite_mask = sprite_mask,
		active = (active_bits ~= 0) or (active_sprite_bits ~= 0),
		active_bits = active_bits,
		active_sprite_bits = active_sprite_bits,
		changed_bits = changed_bits,
		changed_sprite_bits = changed_sprite_bits,
		owned_after = owned_after,
		owned_sprite_after = owned_sprite_after,
		holding = (owned_after ~= 0) or (owned_sprite_after ~= 0),
	}
end

-- ---------------------------------------------------------------------
-- LIVE
-- ---------------------------------------------------------------------

-- What the user had before our FIRST write, straight out of emu.setlayers'
-- previous-value return. nil when we are not overriding anything.
local snapshot = nil

-- Resolved per call rather than captured at require time, so a build without
-- the binding is a clean no-op and so a spec can swap in a fake without
-- fighting `package.loaded`.
local function api()
	if type(emu) == "table"
	   and type(emu.layers) == "function"
	   and type(emu.setlayers) == "function" then
		return emu
	end
	return nil
end

function VideoLayers.supported()
	return api() ~= nil
end

function VideoLayers.overridden()
	return snapshot ~= nil
end

-- What we will put back, and which bits of it we will actually put back.
function VideoLayers.saved_values()
	if not snapshot then return nil end
	return {
		mask = snapshot.mask,
		sprite_mask = snapshot.sprite_mask,
		owned = snapshot.owned,
		owned_sprite = snapshot.owned_sprite,
	}
end

-- NOTE there is deliberately no `forget()` here, unlike
-- scripts/state/video/layers.lua. That one exists because a savestate load
-- makes its saved words describe nothing. Neither global this module touches
-- is scanned into a savestate `[SOURCE]`, so there is no moment at which the
-- snapshot goes stale and no caller that would need to drop it unwritten.

local function apply(want)
	local E = api()
	if not E then return 0 end

	local now = E.layers()
	local current = { mask = now.mask, sprite_mask = now.sprite_mask }
	local p = VideoLayers.plan(current, snapshot, want)

	local wrote = 0
	local mask_moves   = (p.mask ~= current.mask)
	local sprite_moves = (p.sprite_mask ~= (current.sprite_mask or 0xFF))
	if mask_moves or sprite_moves then
		-- ONE write, both registers. Splitting it would give a frame where one
		-- register is ours and the other is not, and would take two
		-- previous-value returns that could disagree about what the user had.
		local write = {}
		if mask_moves then write.mask = p.mask end
		if sprite_moves then write.sprite_mask = p.sprite_mask end
		-- The return is the PREVIOUS pair. Capturing it here, on the write
		-- that first changed something, is what makes "Game Default" put
		-- back what the user had instead of 0xFF.
		local prev = E.setlayers(write)
		if p.holding and type(prev) == "table" then
			if not snapshot then
				snapshot = {
					mask = prev.mask,
					sprite_mask = prev.sprite_mask,
					owned = 0, owned_sprite = 0,
				}
			end
			snapshot.owned        = bor(snapshot.owned, p.changed_bits)
			snapshot.owned_sprite = bor(snapshot.owned_sprite, p.changed_sprite_bits)
		end
		wrote = 1
	end

	if not p.holding then snapshot = nil end
	return wrote
end

-- Runs from emu.registerafter, ungated. Unlike the test-menu settings there
-- is no phase to respect: this writes no emulated memory, so there is no
-- cabinet menu to fight and no match state to disturb, and a player who
-- hides the background wants it hidden on character select too.
--
-- Returns the number of writes made, so a probe can prove it is not a no-op.
-- 0 is what "nothing to do" and "wired to nothing" both look like.
function VideoLayers.registerAfter(options)
	return apply(VideoLayers.wanted(options))
end

-- Runs from emu.registerexit. Puts our bits back and goes quiet. Safe to
-- call when nothing is overridden, and safe on a build with no binding.
function VideoLayers.restore()
	if not snapshot then return false end
	local want = {}
	for i = 1, #VideoLayers.MENU_ITEMS do
		want[VideoLayers.MENU_ITEMS[i].kind] = VideoLayers.CHOICE_DEFAULT
	end
	apply(want)
	return true
end

return VideoLayers
