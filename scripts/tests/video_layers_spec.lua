--[[
  Spec for scripts/trainers/vsav-video-layers.lua -- the Video menu's
  background / sprite hiding.

  WHAT THIS IS DEFENDING. The module writes the EMULATOR's nBurnLayer, which
  is not in a savestate and is not visible to the game, so the only way it can
  hurt anyone is by leaving the picture hidden when the menu says it is not.
  Every test below is a way that could happen:

    * "Game Default" writing something anyway
    * a restore that assumes 0xFF instead of using the previous-value return
    * a restore that puts back a bit the user, not us, had cleared
    * a snapshot taken on a frame where we changed nothing, so the restore
      later turns something ON that was never on
    * a stale training_settings.json arming a choice the menu cannot produce

  RUN IT
    lua scripts/tests/run.lua          # 100% must pass

  THE PERTURBATIONS THAT WERE CONFIRMED TO FAIL, 2026-08-06. A check that
  cannot fail reads exactly like a passing one, so each of these was made in
  the module, the suite was run, the named test went red, and the change was
  undone:

    1. plan(): `elseif band(owned, bits) ~= 0` -> `elseif snapshot`, and the
       restore widened from `band(owned, bits)` to `bits` -- i.e. put back
       every bit a toggle covers rather than only the ones we cleared
         -> "a restore does not undo a bit somebody else cleared later"
            FAILS, expected 0xFE, got 0xFF.
       NOTE this is the perturbation that needed a better test. The first
       attempt ("restore leaves a bit the user cleared alone") did NOT catch
       it, because when the third party clears the bit BEFORE the snapshot,
       the snapshot itself records it as off and both versions agree. Only a
       writer that acts AFTER the snapshot separates them.
    2. apply(): `bor(snapshot.owned, p.changed_bits)` ->
       `bor(snapshot.owned, p.active_bits)` -- claim every bit we wanted
       hidden rather than the ones we actually turned off
         -> "the snapshot records the previous pair, not an assumption"
            FAILS, expected 0x06, got 0x0E.
    3. apply(): restore to a hardcoded 0xFF instead of the snapshot
         -> "Game Default puts back exactly what emu.setlayers handed us"
            FAILS, expected 0xF6, got 0xFF, and
            "restore leaves a bit the user cleared alone" FAILS,
            expected 0xFB, got 0xFF.
    4. wanted(): drop the `v <= CHOICE_COUNT` bound
         -> "a choice the menu cannot produce is refused" FAILS,
            expected 1, got 3.
    5. BITS.sprites 0x01 -> 0x10 (a wrong nBurnLayer bit constant)
         -> five tests FAIL, including "hiding sprites clears bit 0 and
            nothing else", expected 0xFE, got 0xEF.

  These stub the `emu` global per test and restore it before asserting: the
  assert helpers raise, so a stub restored afterwards leaks into every later
  spec.  -> docs/harness.md section 7
]]

local H = require("harness")
local A = H.assert

local MODULE = "scripts.trainers.vsav-video-layers"

-- A fake emulator holding the two masks emu.layers()/emu.setlayers() talk
-- about, plus a log of every write -- so a test can assert on the WRITES and
-- not only on the resting state. "It ended up right" and "it never touched
-- it" are different claims, and only the second one says Game Default is
-- inert.
local function machine(mask, sprite_mask)
	local m = { mask = mask or 0xFF, sprite_mask = sprite_mask or 0xFF, writes = {} }
	m.emu = {
		layers = function()
			return { mask = m.mask, sprite_mask = m.sprite_mask }
		end,
		setlayers = function(t)
			local prev = { mask = m.mask, sprite_mask = m.sprite_mask }
			if t.mask then m.mask = t.mask end
			if t.sprite_mask then m.sprite_mask = t.sprite_mask end
			m.writes[#m.writes + 1] = { mask = m.mask, sprite_mask = m.sprite_mask }
			return prev
		end,
	}
	return m
end

-- Load a FRESH copy of the module against a given machine. Fresh matters:
-- the snapshot is a module-level local, and it is the whole subject here.
local function withMachine(m, fn)
	local saved = rawget(_G, "emu")
	rawset(_G, "emu", m and m.emu or nil)
	package.loaded[MODULE] = nil
	local ok, err = pcall(function() fn(require(MODULE)) end)
	rawset(_G, "emu", saved)
	package.loaded[MODULE] = nil
	if not ok then error(err, 0) end
end

-- The module without any emulator at all, for the pure functions.
local function pure()
	package.loaded[MODULE] = nil
	local mod = require(MODULE)
	package.loaded[MODULE] = nil
	return mod
end

local HIDDEN  = 2
local DEFAULT = 1

-- ---------------------------------------------------------------------
-- The bit vocabulary
-- ---------------------------------------------------------------------

H.test("video-layers: the background is every scroll layer and no sprite bit", function()
	local V = pure()
	A.eq(V.BITS.background, 0x0E, "scroll1|scroll2|scroll3")
	A.eq(V.BITS.sprites, 0x01, "nBurnLayer bit 0")
	-- The two must not overlap, or "hide the background" would take the
	-- fighters with it and the restore bookkeeping would be ambiguous.
	A.eq(V.BITS.background % 2, 0, "the background set contains no sprite bit")
	A.eq(V.owned_bits(), 0x0F, "everything this module will ever write")
end)

H.test("video-layers: nSpriteEnable is never named as an owned bit", function()
	-- The sprite-band sweep said nSpriteEnable cannot separate the HUD from
	-- the fighters in VSAV, so the module writes it at all. This pins that:
	-- plan() hands sprite_mask straight back.
	local V = pure()
	local p = V.plan({ mask = 0xFF, sprite_mask = 0x5A }, nil,
	                 { background = HIDDEN, sprites = HIDDEN })
	A.eq(p.sprite_mask, 0x5A, "sprite_mask is passed through untouched")
end)

-- ---------------------------------------------------------------------
-- wanted() -- clamping the config
-- ---------------------------------------------------------------------

H.test("video-layers: a missing or junk options table is Game Default", function()
	local V = pure()
	for _, bad in ipairs({ "nope", 7, true }) do
		local w = V.wanted(bad)
		A.eq(w.background, DEFAULT, "background for " .. tostring(bad))
		A.eq(w.sprites, DEFAULT, "sprites for " .. tostring(bad))
	end
	local w = V.wanted(nil)
	A.eq(w.background, DEFAULT, "background for nil")
	A.eq(w.sprites, DEFAULT, "sprites for nil")
end)

H.test("video-layers: a choice the menu cannot produce is refused", function()
	local V = pure()
	-- A hand-edited or stale training_settings.json is the realistic source
	-- of these. None of them may arm a toggle.
	for _, bad in ipairs({ 0, 3, 99, -1, 1.5 }) do
		local w = V.wanted({ video_hide_background = bad, video_hide_sprites = bad })
		A.eq(w.background, DEFAULT, "background rejects " .. tostring(bad))
		A.eq(w.sprites, DEFAULT, "sprites rejects " .. tostring(bad))
	end
	local w = V.wanted({ video_hide_background = "2" })
	A.eq(w.background, DEFAULT, "a string is not a choice")
end)

H.test("video-layers: the two legal choices come through", function()
	local V = pure()
	local w = V.wanted({ video_hide_background = 2, video_hide_sprites = 1 })
	A.eq(w.background, HIDDEN, "background hidden")
	A.eq(w.sprites, DEFAULT, "sprites default")
end)

-- ---------------------------------------------------------------------
-- plan() -- which mask a choice produces
-- ---------------------------------------------------------------------

H.test("video-layers: Game Default with no snapshot plans no change at all", function()
	local V = pure()
	local p = V.plan({ mask = 0xFF, sprite_mask = 0xFF }, nil,
	                 { background = DEFAULT, sprites = DEFAULT })
	A.eq(p.mask, 0xFF, "mask untouched")
	A.eq(p.active, false, "nothing is being asserted")
	A.eq(p.holding, false, "no snapshot wanted")
end)

H.test("video-layers: hiding the background clears the three scroll bits", function()
	local V = pure()
	local p = V.plan({ mask = 0xFF, sprite_mask = 0xFF }, nil,
	                 { background = HIDDEN, sprites = DEFAULT })
	A.eq(p.mask, 0xF1, "0xFF minus scroll1|scroll2|scroll3")
	A.eq(p.active, true, "active")
	A.eq(p.changed_bits, 0x0E, "all three were on, so all three are ours")
end)

H.test("video-layers: hiding sprites clears bit 0 and nothing else", function()
	local V = pure()
	local p = V.plan({ mask = 0xFF, sprite_mask = 0xFF }, nil,
	                 { background = DEFAULT, sprites = HIDDEN })
	A.eq(p.mask, 0xFE, "only nBurnLayer bit 0")
end)

H.test("video-layers: both hidden clears the low nibble and leaves the high one", function()
	local V = pure()
	local p = V.plan({ mask = 0xFF, sprite_mask = 0xFF }, nil,
	                 { background = HIDDEN, sprites = HIDDEN })
	A.eq(p.mask, 0xF0, "bits 4..7 are not ours to touch")
end)

H.test("video-layers: changed_bits excludes a bit that was already off", function()
	local V = pure()
	-- scroll2 (0x04) already cleared by somebody else.
	local p = V.plan({ mask = 0xFB, sprite_mask = 0xFF }, nil,
	                 { background = HIDDEN, sprites = DEFAULT })
	A.eq(p.mask, 0xF1, "the result is the same either way")
	A.eq(p.changed_bits, 0x0A, "scroll1|scroll3 -- scroll2 was not ours to take")
end)

H.test("video-layers: restore_bits takes only the named bits from the snapshot", function()
	local V = pure()
	-- Current 0xF1, snapshot 0xFB, restoring only scroll1|scroll3 (0x0A).
	A.eq(V.restore_bits(0xF1, 0xFB, 0x0A), 0xFB, "scroll2 stays off, the rest come back")
	A.eq(V.restore_bits(0xF1, 0xFF, 0x0E), 0xFF, "all three come back")
	A.eq(V.restore_bits(0x00, 0xFF, 0x00), 0x00, "an empty bit set changes nothing")
end)

-- ---------------------------------------------------------------------
-- The live loop -- snapshot, restore, and staying quiet
-- ---------------------------------------------------------------------

H.test("video-layers: Game Default writes nothing, ever", function()
	local m = machine(0xFF, 0xFF)
	local wrote
	withMachine(m, function(V)
		wrote = 0
		for _ = 1, 5 do
			wrote = wrote + V.registerAfter({ video_hide_background = 1, video_hide_sprites = 1 })
		end
	end)
	A.eq(wrote, 0, "no writes")
	A.eq(#m.writes, 0, "emu.setlayers was never called")
	A.eq(m.mask, 0xFF, "mask untouched")
end)

H.test("video-layers: hiding writes once and then goes quiet", function()
	local m = machine(0xFF, 0xFF)
	local wrote, overridden
	withMachine(m, function(V)
		wrote = 0
		for _ = 1, 5 do
			wrote = wrote + V.registerAfter({ video_hide_background = 2 })
		end
		overridden = V.overridden()
	end)
	-- NON-VACUITY: exactly one write. Zero would mean the module is wired to
	-- nothing, which is what a broken toggle and a working one both look
	-- like from the resting state alone.
	A.eq(wrote, 1, "one write, then nothing to do")
	A.eq(m.mask, 0xF1, "background hidden")
	A.eq(overridden, true, "a snapshot is held")
end)

H.test("video-layers: Game Default puts back exactly what emu.setlayers handed us", function()
	-- 0xF6 = 1111 0110: the user arrived with SPRITES (0x01) and SCROLL3
	-- (0x08) already off, via the Win32 layer dialog. A restore that assumed
	-- 0xFF would turn both back on. This is the test that says so.
	local m = machine(0xF6, 0xFF)
	local hidden, final, overridden
	withMachine(m, function(V)
		V.registerAfter({ video_hide_background = 2 })
		hidden = m.mask
		V.registerAfter({ video_hide_background = 1 })
		final, overridden = m.mask, V.overridden()
	end)
	A.eq(hidden, 0xF0, "scroll1|scroll2 cleared; scroll3 and sprites were already off")
	A.eq(final, 0xF6, "exactly what was there -- not 0xFF")
	A.eq(overridden, false, "and the snapshot is dropped")
end)

H.test("video-layers: hiding something already hidden takes no ownership of it", function()
	-- Everything we could hide is already off. We write nothing, we hold
	-- nothing, and Game Default therefore turns nothing back on -- putting
	-- back a state we did not cause is how a toggle un-hides someone else's
	-- choice.
	local m = machine(0xF0, 0xFF)
	local wrote, final, overridden
	withMachine(m, function(V)
		wrote = V.registerAfter({ video_hide_background = 2, video_hide_sprites = 2 })
		V.registerAfter({ video_hide_background = 1, video_hide_sprites = 1 })
		final, overridden = m.mask, V.overridden()
	end)
	A.eq(wrote, 0, "nothing to write")
	A.eq(#m.writes, 0, "emu.setlayers never called")
	A.eq(final, 0xF0, "untouched")
	A.eq(overridden, false, "nothing held")
end)

H.test("video-layers: restore leaves a bit the user cleared alone", function()
	-- scroll2 (0x04) was already off before we arrived. We hide the
	-- background, then go back to Game Default. scroll1 and scroll3 must come
	-- back; scroll2 must NOT -- we never hid it.
	local m = machine(0xFB, 0xFF)
	local final
	withMachine(m, function(V)
		V.registerAfter({ video_hide_background = 2 })
		A.eq(m.mask, 0xF1, "hidden")
		V.registerAfter({ video_hide_background = 1 })
		final = m.mask
	end)
	A.eq(final, 0xFB, "scroll2 is still the user's, and still off")
end)

H.test("video-layers: a restore does not undo a bit somebody else cleared later", function()
	-- The composability case, and the only one that distinguishes "restore
	-- the bits we cleared" from "restore every bit this toggle covers": the
	-- Win32 layer dialog (or ToggleLayer) clears SPRITES *after* we
	-- snapshotted 0xFF. Our snapshot still says sprites were on. Going back
	-- to Game Default must put back the three scroll bits and must NOT turn
	-- sprites back on -- we never touched them.
	local m = machine(0xFF, 0xFF)
	local final
	withMachine(m, function(V)
		V.registerAfter({ video_hide_background = 2 })
		A.eq(m.mask, 0xF1, "background hidden, snapshot holds 0xFF")
		m.mask = 0xF0                       -- somebody else turns sprites off
		V.registerAfter({ video_hide_background = 1 })
		final = m.mask
	end)
	A.eq(final, 0xFE, "scroll layers back, sprites left as the other writer set them")
end)

H.test("video-layers: turning one toggle off leaves the other one holding", function()
	local m = machine(0xFF, 0xFF)
	local mid, final, overridden
	withMachine(m, function(V)
		V.registerAfter({ video_hide_background = 2, video_hide_sprites = 2 })
		mid = m.mask
		V.registerAfter({ video_hide_background = 1, video_hide_sprites = 2 })
		final, overridden = m.mask, V.overridden()
	end)
	A.eq(mid, 0xF0, "both hidden")
	A.eq(final, 0xFE, "background back, sprites still hidden")
	A.eq(overridden, true, "still holding for the sprite toggle")
end)

H.test("video-layers: a driver reset to 0xFF is re-asserted while Hidden", function()
	-- [SOURCE] DrvInit resets nBurnLayer to 0xFF. The safe direction: the
	-- picture comes back, and the tick puts the choice back on the next
	-- frame rather than the user being stranded either way.
	local m = machine(0xFF, 0xFF)
	local after_reset, restored
	withMachine(m, function(V)
		V.registerAfter({ video_hide_background = 2 })
		m.mask = 0xFF                       -- the reset
		V.registerAfter({ video_hide_background = 2 })
		after_reset = m.mask
		V.registerAfter({ video_hide_background = 1 })
		restored = m.mask
	end)
	A.eq(after_reset, 0xF1, "re-asserted")
	A.eq(restored, 0xFF, "and still restorable afterwards")
end)

H.test("video-layers: restore() is what the exit hook calls, and is idempotent", function()
	local m = machine(0xFF, 0xFF)
	local first, second, final
	withMachine(m, function(V)
		A.eq(V.restore(), false, "nothing to restore before anything is hidden")
		V.registerAfter({ video_hide_background = 2, video_hide_sprites = 2 })
		first = V.restore()
		final = m.mask
		second = V.restore()
	end)
	A.eq(first, true, "it restored")
	A.eq(final, 0xFF, "the picture is back")
	A.eq(second, false, "and a second call does nothing")
end)

H.test("video-layers: a build with no emu.setlayers is a clean no-op", function()
	-- Not a hypothetical: the binding landed 2026-08-06, and an older FBNeo
	-- has neither function. A menu entry that throws is worse than one that
	-- does nothing.
	local wrote, supported, restored
	withMachine(nil, function(V)
		supported = V.supported()
		wrote = V.registerAfter({ video_hide_background = 2, video_hide_sprites = 2 })
		restored = V.restore()
	end)
	A.eq(supported, false, "reported unsupported")
	A.eq(wrote, 0, "no writes attempted")
	A.eq(restored, false, "nothing held, nothing to put back")
end)

H.test("video-layers: the snapshot records the previous pair, not an assumption", function()
	local m = machine(0xF7, 0x3C)
	local saved
	withMachine(m, function(V)
		V.registerAfter({ video_hide_background = 2 })
		saved = V.saved_values()
	end)
	-- 0xF7 = 1111 0111, so scroll3 (0x08) was already off before we arrived.
	A.eq(saved.mask, 0xF7, "the mask as it was")
	A.eq(saved.sprite_mask, 0x3C, "and the sprite mask, recorded but never written")
	A.eq(saved.owned, 0x06, "scroll1|scroll2 only -- scroll3 was already off, so it is not ours")
end)
