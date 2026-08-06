--[[
  BACKGROUND and SPRITE hiding, driven from the training menu's "Video"
  category.

  HOW TO SEE IT WORK
    Load the trainer, open the training menu (Coin/Select), and go to the
    "Video" category. Both entries start on "Game Default", which writes
    nothing at all -- a fresh install renders exactly as before.

      Hide Background       : Game Default | Hidden
      Hide Fighters + HUD   : Game Default | Hidden

    Pick "Hidden" on the background and the stage art goes on the next drawn
    frame; the fighters and the life bars stay, because those are sprites.
    Put it back on "Game Default" and exactly what was there before comes
    back -- not an assumed 0xFF. Reloading the Lua script, or quitting, also
    puts it back (scripts/hooks/register-exit.lua).

  OFFLINE CHECK
    lua scripts/tests/run.lua          # video_layers_spec, 100% must pass

  ---------------------------------------------------------------------
  THERE IS NO HUD-ONLY TOGGLE, AND THAT IS MEASURED, NOT ASSUMED

  This shipped as "hide the HUD" and came back as "you cannot". The second
  entry is named for what it actually does because of two measurements:

  1. `[MEASURED 2026-08-06]` THE HUD IS SPRITES.
     scripts/probes/video/verify_hud_is_sprites.lua: with sprites off the HUD
     band changed 56.9% against a 40.6% fighter-band control. So the HUD goes
     when the object plane goes, and it cannot be touched by any scroll-layer
     bit.

  2. `[MEASURED 2026-08-06]` `nSpriteEnable` CANNOT SEPARATE THEM.
     scripts/probes/video/investigate_sprite_bands.lua (commit b1cb544) swept
     `sprite_mask` one bit at a time. On CPS2 those 8 bits filter by the
     object's 3-bit hardware priority band -- `[SOURCE]`
     fbneo-rr `src/burn/drv/capcom/cps_obj.cpp:411`:

         INT32 v = BURN_ENDIAN_SWAP_INT16(ps[0]) >> 13;
         if ((nSpriteEnable & (1 << v)) == 0) continue;

     The decisive line of the sweep is not the per-band table, it is the
     direct comparison: clearing band 7 ALONE produces a frame identical to
     clearing every sprite --

         CONFIRM 0x7F vs 0x00 (band 7 cleared vs ALL sprites off):
           fighter region differs by 0.0%
           HUD  region differs by 0.0%

     Every VSAV object appears to live in band 7. Bands 0-6 move nothing
     because nothing uses them, and band 7 only LOOKS like "the HUD band"
     because it is the whole sprite plane.

  So a per-band control is one live band, which is the same switch as
  `sprites`. This module never writes `sprite_mask` at all -- both toggles
  are `nBurnLayer` bits.

  `[OPEN]` It is indistinguishable from Lua whether band 7 is genuinely every
  object's hardware priority, or whether `sprite_mask` bit 7 is acting as a
  master enable in this build: the frames are identical either way.
  Separating the two means reading the priority nibble in `cps_obj.cpp`,
  which is fbneo-rr's lane. Nothing here depends on the answer -- either way
  there is no HUD-only mask.

  ---------------------------------------------------------------------
  WHICH API, AND WHY -- emu.setlayers, NOT scripts/state/video/layers.lua

  There are two ways to hide a scroll layer in this project and they are not
  interchangeable. This module uses `emu.setlayers` for BOTH toggles.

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

    1. THE SECOND TOGGLE LEAVES NO CHOICE. `[ROM]` there is no OBJ enable bit
       anywhere in the CPS-A/CPS-B register file -- `Cps2Layers()` sets
       `nDrawMask = 1` unconditionally. Sprites are reachable ONLY through
       `nBurnLayer` bit 0. Driving both toggles through one API gives one
       snapshot, one restore path and one failure mode instead of two.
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

  Five rules, each aimed at a specific way that could happen:

  * "Game Default" ASSERTS NOTHING. On the transition out of Hidden the
    snapshot's bits are written back once, the snapshot is dropped, and this
    module goes quiet. It never holds a value at Game Default, so it cannot
    pin something hidden while claiming to be off.
  * ONLY THE BITS WE OWN ARE TOUCHED. Restore puts those bits back from the
    snapshot and leaves every other bit at whatever it is NOW, so another
    writer (the Win32 layer dialog, `ToggleLayer()`) is composed with rather
    than clobbered.
  * NO SNAPSHOT UNLESS WE ACTUALLY CHANGED SOMETHING. If a bit was already
    clear when the user chose Hidden, we wrote nothing and we restore
    nothing -- putting back a state we did not cause is how a toggle
    re-hides something it never hid.
  * `nSpriteEnable` IS NEVER WRITTEN. This is the important one.
    `[SOURCE]` `nBurnLayer` is reset to 0xFF by DrvInit; `nSpriteEnable` is
    NOT. Everything this module hides therefore comes back on a driver reset
    or a game load, with or without us -- the failure direction is "you can
    see the game again". Had the HUD toggle been possible it would have been
    the one control here that could survive a reset in the hidden state, and
    that is worth remembering if anyone revisits the idea.
  * BOTH BITS CANNOT BE ON AT ONCE BY ACCIDENT, and even if a user sets both
    (a black screen), the menu is drawn by the Lua GUI layer, not by the
    emulated hardware, so it is still on screen and still says "Hidden".

  One hazard from outside this module, survivable:

    THE WIN32 LAYER DIALOG'S CANCEL. `[SOURCE]`
    `src/burner/win32/sfactd.cpp` `SFactdExit()` restores `nBurnLayer` from
    the value it captured when the dialog opened and sets
    `nSpriteEnable = 0xFF` UNCONDITIONALLY -- it would silently discard a
    Lua-set sprite mask, which is a second reason not to keep state there.
    The per-frame tick puts our `nBurnLayer` bits back on the next frame.
    `[OPEN]` we cannot detect that the dialog is open, so for the frames it
    is up the two writers fight; nothing is corrupted, the picture flickers
    between them.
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

-- "The background" is every scroll layer, and that is a consequence of the
-- measurement rather than a taste call: the fighters are objects `[ROM]` and
-- the HUD is objects `[MEASURED 2026-08-06]`, so nothing the player needs to
-- see is on a scroll plane. Whatever else VSAV parks on SCROLL1 is scenery
-- by elimination.
--
-- "The fighters and the HUD" is the whole object plane, for the reason at
-- the top of this file: `nSpriteEnable` cannot cut it any finer in this
-- game.
VideoLayers.BITS = {
	background = 0x02 + 0x04 + 0x08,   -- scroll1|scroll2|scroll3
	sprites    = 0x01,
}

-- Menu choices. 1 is always "Game Default" and writes nothing, same contract
-- as scripts/trainers/vsav-test-menu.lua's lists.
VideoLayers.CHOICE_DEFAULT = 1
VideoLayers.CHOICE_HIDDEN  = 2
VideoLayers.CHOICE_COUNT   = 2

-- The settings the training menu exposes, and the config key each reads.
-- Kept here rather than in tree.lua so the menu cannot drift from the module
-- that knows which bits a choice means. Order is the menu's order.
VideoLayers.MENU_ITEMS = {
	{ kind = "background", option = "video_hide_background" },
	{ kind = "sprites",    option = "video_hide_sprites" },
}

-- Every bit this module will ever write, so a caller (and the spec) can
-- assert that nothing outside it moves.
function VideoLayers.owned_bits()
	local all = 0
	for i = 1, #VideoLayers.MENU_ITEMS do
		all = bor(all, VideoLayers.BITS[VideoLayers.MENU_ITEMS[i].kind])
	end
	return all
end

-- Put back `bits` from `snapshot`, keep every other bit of `current`. This
-- is what makes a restore compose with another writer instead of clobbering
-- it -- we hand back only what we took.
function VideoLayers.restore_bits(current, snapshot, bits)
	return bor(bclear(current, bits), band(snapshot, bits))
end

-- options table -> { background = choice, sprites = choice }, clamped.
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

-- THE DECISION. `current` is { mask = , sprite_mask = }. `snapshot` is
-- { mask = , sprite_mask = , owned = } or nil when this module has not
-- changed anything yet; `owned` is the set of bits it has actually CLEARED
-- while holding that snapshot, which is not the same as the set it wanted
-- hidden -- see below. Returns
--
--   { mask = , sprite_mask = , active = , active_bits = , changed_bits = ,
--     holding = }
--
--   mask          what should be asserted now
--   sprite_mask   handed straight back unchanged -- see the header; this
--                 module does not write nSpriteEnable, and returning it
--                 makes that assertable rather than merely stated
--   active        at least one toggle is asking for Hidden
--   active_bits   the bits those toggles cover
--   changed_bits  the subset of active_bits that this plan actually turns
--                 OFF, i.e. the ones that were on. THE DIFFERENCE IS THE
--                 WHOLE POINT: a bit somebody else had already cleared is
--                 not ours, and putting it back on a restore would re-show
--                 something we never hid.
--   holding       a snapshot is still needed after this write; false means
--                 the caller should drop it and go quiet
--
-- The two "quiet" cases matter more than the hiding ones:
--   * not active, no snapshot  -> current, unchanged. We assert nothing.
--   * not active, snapshot     -> our bits back from the snapshot, once.
function VideoLayers.plan(current, snapshot, want)
	local mask = current.mask
	local active_bits = 0
	local owned = (snapshot and snapshot.owned) or 0

	for i = 1, #VideoLayers.MENU_ITEMS do
		local kind = VideoLayers.MENU_ITEMS[i].kind
		local bits = VideoLayers.BITS[kind]
		if want[kind] == VideoLayers.CHOICE_HIDDEN then
			mask = bclear(mask, bits)
			active_bits = bor(active_bits, bits)
		elseif band(owned, bits) ~= 0 then
			-- Restore only the bits we are recorded as having cleared, and
			-- take everything else from `mask` as it is now, so a concurrent
			-- writer is composed with rather than overwritten.
			mask = VideoLayers.restore_bits(mask, snapshot.mask, band(owned, bits))
		end
	end

	return {
		mask = mask,
		sprite_mask = current.sprite_mask,
		active = active_bits ~= 0,
		active_bits = active_bits,
		changed_bits = band(current.mask, active_bits),
		holding = active_bits ~= 0,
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
	if p.mask ~= current.mask then
		-- The return is the PREVIOUS pair. Capturing it here, on the write
		-- that first changed something, is what makes "Game Default" put
		-- back what the user had instead of 0xFF.
		local prev = E.setlayers{ mask = p.mask }
		if p.holding and type(prev) == "table" then
			if not snapshot then
				snapshot = { mask = prev.mask, sprite_mask = prev.sprite_mask, owned = 0 }
			end
			snapshot.owned = bor(snapshot.owned, p.changed_bits)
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
