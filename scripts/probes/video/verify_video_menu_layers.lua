--[[
  THE VIDEO MENU'S TWELVE INDIVIDUAL TOGGLES, AGAINST THE REAL REGISTERS.

  scripts/trainers/vsav-video-layers.lua exposes every bit of BOTH masks the
  emulator filters drawing with: `nBurnLayer`'s four (sprites, scroll1..3) and
  `nSpriteEnable`'s eight per-priority-band bits. The offline spec
  (scripts/tests/video_layers_spec.lua, 40 tests) proves which mask each menu
  choice PLANS. It proves nothing about whether that plan reaches the machine,
  because it runs against a fake `emu`.

  This is the other half. For every row in MENU_ITEMS it:

    * arms that row ALONE through the same registerAfter() the per-frame hook
      calls, with the same options-table shape training_settings has
    * reads emu.layers() back and requires the row's OWN register to have lost
      exactly its OWN bits
    * requires THE OTHER REGISTER NOT TO HAVE MOVED. This is the check with a
      real defect behind it: nBurnLayer bit 0 (sprites) and nSpriteEnable bit 0
      (band 0) are BOTH 0x01, so a module keying on the bit VALUE rather than
      on (value, register) hides the whole object plane when you ask for one
      empty band -- and every offline test that only looks at one mask passes.
    * puts the row back to Game Default and requires the pair to be EXACTLY the
      baseline again, not merely "all on"

  NON-VACUITY. A probe that presses nothing passes every "nothing moved" check
  by saying nothing, and that is precisely what a menu wired to nothing looks
  like. So the count of rows that ACTUALLY moved their bit is checked against
  the row count: all 13 must move, from an all-on baseline where every one of
  them has something to do.

  THE BLACK-SCREEN ROUND TRIP is the last part, and it is the claim that
  matters most: with every row Hidden, nBurnLayer is 0xF0 and nSpriteEnable is
  0x00 -- nothing is drawn by the emulated hardware at all -- and ONE call to
  reset_options() (what the "Show Everything" button does) followed by one tick
  puts both back to the baseline. The training menu itself is drawn by the Lua
  GUI layer, downstream of both masks, so it is still on screen throughout;
  that is why a black screen is recoverable rather than a lockout.

  RUN IT (the whole line; --alongside is not optional):

    lemalta test vsavj --alongside \
      --lua scripts/probes/video/verify_video_menu_layers.lua \
      --log video_menu_layers.log --marker VIDEO_MENU_LAYERS_DONE --timeout 200

  Log lands beside this script.

  PASS is SUMMARY: 33 passed, 0 failed -- 1 binding + 13 rows x 2 (its own
  register moved, the other did not) + 1 non-vacuity + 4 black-screen round
  trip. The log also carries a per-row table; every row must read `ok`:

    # row                      register        before  after  restored
    #   video_hide_background   nBurnLayer      0xFF -> 0xF1 -> 0xFF  ok
    ...
    #   video_hide_band7        nSpriteEnable   0xFF -> 0x7F -> 0xFF  ok

  FAIL LOOKS LIKE: a row whose `after` equals its `before` (the write never
  reached the machine); a row whose OTHER register moved (the register mix-up
  above); a `restored` that is not the baseline (a restore that assumed 0xFF,
  or that handed back a bit somebody else had cleared); or 13 rows reported
  with fewer than 13 having moved, which is the vacuity case.

  THE PICTURE, gated on VSAV_HOLD so the default run stays short. With
  VSAV_HOLD=1 the probe builds the REAL menu category through
  scripts/ui/menu/tree.lua's `Tree.video_category()` -- not a local copy of the
  row list -- and registers it with the real renderer BEFORE the sweep starts,
  so it is on screen for the whole run and a screenshot taken at any point
  should show the fourteen rows as the trainer draws them.

    VSAV_HOLD=1 lemalta test vsavj --alongside \
      --lua scripts/probes/video/verify_video_menu_layers.lua \
      --log video_menu_layers.log --marker VIDEO_MENU_LAYERS_DONE --timeout 400

  then, while it runs:

    DISPLAY=:3 import -window root ~/Documents/screencaps4claude/video-menu.png

  `lemalta screenshot --which canvas` was measured to crop at this rig size;
  `--which game` does not composite the overlay at all. `import -window root`
  gets the whole frame -- it demonstrably captures the FBNeo console and the
  game image, so the capture route itself is not in question.

  WHAT THIS HALF DOES AND DOES NOT ESTABLISH, as of 2026-08-07:

    * IT DOES establish that the category is wired and complete. The log
      names all fourteen rows in menu order, built by Tree.video_category():
      Hide Background, Hide Fighters + HUD, Scroll 1/2/3, Band 0..6 (empty),
      Band 7 (all objects), Show Everything. A category not wired into
      tree.lua could not produce that list.
    * `[OPEN]` IT DOES NOT yet establish that they DRAW. Three captures during
      a run whose log said "drawing the real Video category: 14 entries" came
      back with the game frame and NO overlay, and the once-only DRAW ERROR
      line above stayed silent -- so draw_menu is being called and is not
      throwing. Not yet explained. The first thing to try is a bare
      `gui.box`/`gui.text` canary in the same callback: "the callback never
      fired", "gui drawing does not reach this capture" and "draw_menu drew
      nothing visible" are three different failures that all look like an
      empty screen, and nothing here separates them yet. Do not read the empty
      capture as evidence about the menu rows -- the offline spec sizes every
      row against render.lua's own layout numbers, and that is what currently
      backs the widths.

  WHY THE CATEGORY IS BUILT AND NOT RESTATED: the failure this cannot afford
  is "the rows exist in the module and the menu never got them". Building
  through Tree.video_category() means a category that is not wired into
  tree.lua cannot produce that list here either.

  ORDERING NOTE, paid for: the drawing is registered BEFORE the sweep because
  in a block at the END every one of four spins landed before the drawing
  began, and those runs produced no picture at all. Put the capture surface up
  first and a spin costs you the checks, not the evidence.

  WHAT IS NOT CHECKED HERE. Whether a hidden band changes any PIXEL. It does
  not, for seven of the eight, and that is
  scripts/probes/video/investigate_sprite_bands.lua's finding, not this
  probe's: `[MEASURED 2026-08-07]` clearing band 7 alone gives a frame
  identical to clearing every sprite (0.0% in both regions), and bands 0-6 move
  nothing above the animation drift floor. This probe asserts the SWITCH
  works; that one measured what the switch is connected to. The menu labels
  seven bands "(empty)" because of it.
]]

local Dev = require 'scripts.dev.harness'
local VideoLayers = require 'scripts.trainers.vsav-video-layers'
local Registers = require 'scripts.state.video.registers'

local run = Dev.begin{
  title = "the Video menu's individual layer and sprite-band toggles",
  log = "video_menu_layers.log", marker = "VIDEO_MENU_LAYERS_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local HOLD = (os.getenv("VSAV_HOLD") or "") ~= ""

local have = type(emu) == "table" and type(emu.layers) == "function"
             and type(emu.setlayers) == "function"
Dev.check(run, have, "this build exposes emu.layers / emu.setlayers")
if not have then Dev.finish(run); return end

local function settle(n)
  for _ = 1, (n or 3) do Dev.hold(run); emu.frameadvance() end
end

-- The per-frame hook's call, with the options table shaped exactly as
-- training_settings is. Going through registerAfter rather than poking
-- emu.setlayers is the point: this is the path the menu uses.
local function tick(options)
  local wrote = VideoLayers.registerAfter(options)
  settle(2)
  return wrote
end

local function masks()
  local m = emu.layers()
  return m.mask, (m.sprite_mask or 0xFF)
end

-- Baseline. Every check below compares against THIS, never against an assumed
-- 0xFF -- a restore that "ends up at 0xFF" and a restore that "puts back what
-- was there" are different claims and only the second one is true.
settle(6)
local base_mask, base_sprite = masks()
log(("# baseline  nBurnLayer 0x%02X  nSpriteEnable 0x%02X")
    :format(base_mask, base_sprite))
Dev.check(run, base_mask == 0xFF and base_sprite == 0xFF,
  ("the baseline has every layer and every band on (0x%02X / 0x%02X) -- "
   .. "otherwise a row with nothing to do would read as a row that did nothing")
  :format(base_mask, base_sprite))

local ITEMS = VideoLayers.MENU_ITEMS

-- ---------------------------------------------------------------------
-- THE PICTURE, and it is registered HERE -- before the sweep, not after it.
--
-- The gui layer keeps firing for the rest of the run once registered, so the
-- menu is on screen throughout and a screenshot taken at any point catches
-- it. Drawing in a block at the END instead cost four attempts: this probe
-- shares the rig's intermittent emulator spin (~1 run in 4, tracking run
-- length), and every stall landed BEFORE the drawing began, so the run that
-- was supposed to produce the photograph produced nothing at all. Put the
-- capture surface up first and the spin costs you the checks, not the
-- evidence.
-- ---------------------------------------------------------------------
if HOLD then
  -- The REAL category builder, so a category that never got wired into
  -- tree.lua cannot produce a picture here either. tree.lua reads the
  -- `training_settings` global, and its own require runs localize(), which
  -- reads both players -- hence the in_match precondition above.
  if type(training_settings) ~= "table" then training_settings = {} end
  for i = 1, #ITEMS do
    if training_settings[ITEMS[i].option] == nil then
      training_settings[ITEMS[i].option] = VideoLayers.CHOICE_DEFAULT
    end
  end
  -- Two rows armed so the picture shows both values, not one column of
  -- identical text. These are the MENU's settings only -- the sweep below
  -- drives registerAfter from its own tables, so nothing here perturbs it.
  training_settings.video_hide_scroll2 = VideoLayers.CHOICE_HIDDEN
  training_settings.video_hide_band7   = VideoLayers.CHOICE_HIDDEN

  local ok_tree, Tree = pcall(require, 'scripts.ui.menu.tree')
  local ok_render, Render = pcall(require, 'scripts.ui.menu.render')
  if ok_tree and ok_render and type(Tree) == "table"
     and type(Tree.video_category) == "function" then
    local ok_cat, category = pcall(Tree.video_category)
    if ok_cat and type(category) == "table" then
      log(("# drawing the real Video category: %d entries")
          :format(#category.entries))
      for i = 1, #category.entries do
        log(("#   %2d  %s"):format(i, tostring(category.entries[i].name)))
      end
      -- The draw error is logged ONCE rather than swallowed. A pcall'd gui
      -- callback that throws every frame looks exactly like a callback that
      -- was never registered -- the screen is simply empty -- and that cost a
      -- capture run on 2026-08-07.
      -- The draw error is logged ONCE rather than swallowed. A pcall'd gui
      -- callback that throws every frame looks exactly like a callback that
      -- was never registered -- the screen is simply empty -- and telling
      -- those apart was worth a run on 2026-08-07. It reported NO error, so
      -- whatever is stopping the overlay reaching the capture is downstream
      -- of draw_menu; see THE PICTURE in the header.
      local draw_reported = false
      gui.register(function()
        local ok_draw, err = pcall(Render.draw_menu, { category }, 1, 1, false, nil)
        if not ok_draw and not draw_reported then
          draw_reported = true
          log("# DRAW ERROR: " .. tostring(err))
        end
      end)
    else
      log("# VSAV_HOLD: Tree.video_category() threw: " .. tostring(category))
    end
  else
    log("# VSAV_HOLD: could not load the menu tree/renderer in a probe: "
        .. tostring(Tree) .. " / " .. tostring(Render))
  end
end

log("#")
log("# row                      register        before  after  restored")

local moved = 0

for i = 1, #ITEMS do
  local item = ITEMS[i]
  local is_sprite = (item.register == VideoLayers.SPRITE)
  local bits = VideoLayers.BITS[item.kind]
  local reg_name = is_sprite and "nSpriteEnable" or "nBurnLayer"

  local options = { [item.option] = VideoLayers.CHOICE_HIDDEN }
  local before_mask, before_sprite = masks()
  tick(options)
  local hid_mask, hid_sprite = masks()

  -- Its own register lost exactly its own bits...
  local own_before = is_sprite and before_sprite or before_mask
  local own_after  = is_sprite and hid_sprite or hid_mask
  -- `own_before` with `bits` cleared. Registers.band is the module's own AND,
  -- so this is that arithmetic rather than a second implementation of it --
  -- and `bits` is 0x0E for the grouped Hide Background row, not a single bit,
  -- which a shift-based single-bit clear would get wrong.
  local want_own   = own_before - Registers.band(own_before, bits)
  local own_ok = (own_after == want_own)
  if own_after ~= own_before then moved = moved + 1 end

  -- ...and the OTHER register did not move at all. The 0x01/0x01 collision.
  local other_before = is_sprite and before_mask or before_sprite
  local other_after  = is_sprite and hid_mask or hid_sprite
  local other_ok = (other_after == other_before)

  options[item.option] = VideoLayers.CHOICE_DEFAULT
  tick(options)
  local back_mask, back_sprite = masks()
  local restored_ok = (back_mask == base_mask and back_sprite == base_sprite)

  log(("#   %-22s %-14s 0x%02X -> 0x%02X -> 0x%02X  %s")
      :format(item.option, reg_name, own_before, own_after,
              is_sprite and back_sprite or back_mask,
              (own_ok and other_ok and restored_ok) and "ok" or "FAIL"))

  Dev.check(run, own_ok and restored_ok,
    ("%s clears 0x%02X of %s and Game Default puts the pair back to the "
     .. "baseline (got 0x%02X, wanted 0x%02X; restored 0x%02X/0x%02X)")
    :format(item.option, bits, reg_name, own_after, want_own, back_mask, back_sprite))
  Dev.check(run, other_ok,
    ("%s leaves the OTHER register alone (%s stayed 0x%02X)")
    :format(item.option, is_sprite and "nBurnLayer" or "nSpriteEnable", other_before))
end

-- NON-VACUITY. Zero rows moving passes every "the other register did not
-- move" check above by saying nothing, and is exactly what a menu wired to
-- nothing looks like.
Dev.check(run, moved == #ITEMS,
  ("every row actually moved its own bit (%d of %d) -- 0 is what a menu wired "
   .. "to nothing looks like"):format(moved, #ITEMS))

-- ---------------------------------------------------------------------
-- The black screen, and the one press back out of it
-- ---------------------------------------------------------------------
log("#")
local all_hidden = {}
for i = 1, #ITEMS do all_hidden[ITEMS[i].option] = VideoLayers.CHOICE_HIDDEN end
tick(all_hidden)
local dark_mask, dark_sprite = masks()
log(("# every row Hidden: nBurnLayer 0x%02X  nSpriteEnable 0x%02X")
    :format(dark_mask, dark_sprite))
Dev.check(run, dark_mask == 0xF0,
  ("with every layer row Hidden nBurnLayer's low nibble is clear (0x%02X) and "
   .. "bits 4-7 are untouched"):format(dark_mask))
Dev.check(run, dark_sprite == 0x00,
  ("with every band row Hidden nSpriteEnable is 0x%02X"):format(dark_sprite))

local changed = VideoLayers.reset_options(all_hidden)
tick(all_hidden)
local back_mask, back_sprite = masks()
log(("# after Show Everything: nBurnLayer 0x%02X  nSpriteEnable 0x%02X (%d rows reset)")
    :format(back_mask, back_sprite, changed))
Dev.check(run, changed == #ITEMS,
  ("Show Everything reset every row (%d of %d)"):format(changed, #ITEMS))
Dev.check(run, back_mask == base_mask and back_sprite == base_sprite,
  ("one press puts BOTH registers back to the baseline "
   .. "(0x%02X/0x%02X, baseline 0x%02X/0x%02X)")
  :format(back_mask, back_sprite, base_mask, base_sprite))

-- A short tail so a capture started late still lands on a live frame rather
-- than on the gap after the last check.
if HOLD then
  for _ = 1, 900 do Dev.hold(run); emu.frameadvance() end
end

Dev.finish(run)
