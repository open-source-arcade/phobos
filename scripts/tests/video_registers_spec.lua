--[[
  Spec for scripts/state/video/registers.lua -- the pure CPS-A/CPS-B decoders.

  RUN IT:
    lua scripts/tests/run.lua          # the whole suite; this spec is registered
                                       # in run.lua's `specs` list as
                                       # "video_registers_spec"

  PASS looks like: every case below `ok`, and in particular
    * 0x1B0E decodes to all three scroll layers enabled and the draw order
      OBJ > SCROLL3 > SCROLL2 > SCROLL1, which is the value ~150 of VSAV's
      ~190 layer-control writes use (docs/video-layers-decoded.md);
    * 0x1B02, the BOOT value, decodes to the SAME order with only SCROLL1
      enabled -- the two differing only in the enable nibble is the whole
      reason "0x1B02 is VSAV's layer order" was a wrong thing to publish;
    * 0x2461 decodes to layer-vs-sprite thresholds S1=6 S2=4 S3=2.

  WRONG looks like an order string with four names when the word repeats a
  layer id, or an enable text that says "S2" for a word with bit 2 clear.

  THE THING THIS SPEC EXISTS TO CATCH is the repeated-layer rule. FBNeo's
  Cps2Layers discards a duplicate id and it is the LOWER slot that loses
  (`CRP(a,b)` with a > b sets Draw[b] = -1). Getting that backwards produces
  a draw order that is right for every non-repeating word -- which is most of
  them -- and silently wrong exactly where a game has parked a layer.
]]

local H = require("harness")
local R = require("scripts.state.video.registers")

-- ---------------------------------------------------------------------
-- Layer control
-- ---------------------------------------------------------------------

H.test("registers: 0x1B0E is the in-match layer configuration", function()
  local d = R.decode_layer_control(0x1B0E)
  H.assert.ok(d.enabled[1], "scroll1 enabled")
  H.assert.ok(d.enabled[2], "scroll2 enabled")
  H.assert.ok(d.enabled[3], "scroll3 enabled")
  -- bottom -> top
  H.assert.same(d.order, { R.OBJ, R.SCROLL3, R.SCROLL2, R.SCROLL1 })
  H.assert.eq(R.enable_text(0x1B0E), "S1 S2 S3")
  H.assert.eq(R.order_text(0x1B0E), "OBJ > SCROLL3 > SCROLL2 > SCROLL1")
end)

H.test("registers: 0x1B02 is the BOOT value -- same order, scroll1 only", function()
  local d = R.decode_layer_control(0x1B02)
  H.assert.ok(d.enabled[1], "scroll1 enabled")
  H.assert.ok(not d.enabled[2], "scroll2 NOT enabled")
  H.assert.ok(not d.enabled[3], "scroll3 NOT enabled")
  H.assert.same(d.order, { R.OBJ, R.SCROLL3, R.SCROLL2, R.SCROLL1 })
  H.assert.eq(R.enable_text(0x1B02), "S1 -- --")
end)

H.test("registers: the enable nibble and the order bits are independent", function()
  -- 0x1B0E and 0x1B02 differ only in the low nibble; the order must not move.
  H.assert.eq(R.order_text(0x1B0E), R.order_text(0x1B02))
end)

H.test("registers: a repeated layer id loses its LOWER slot", function()
  -- Order nibbles bottom->top: 0, 1, 1, 3  -> SCROLL1 appears twice.
  -- bits 7..6 = 0, 9..8 = 1, 11..10 = 1, 13..12 = 3
  local word = (3 * 4096) + (1 * 1024) + (1 * 256) + (0 * 64) + 0x0E
  local d = R.decode_layer_control(word)
  H.assert.same(d.order, { 0, 1, 1, 3 })
  -- The higher slot keeps SCROLL1; the lower one is dropped entirely.
  H.assert.eq(d.drawn[1], 0, "bottom slot keeps OBJ")
  H.assert.eq(d.drawn[2], nil, "the LOWER duplicate is discarded")
  H.assert.eq(d.drawn[3], 1, "the HIGHER duplicate survives")
  H.assert.eq(d.drawn[4], 3)
  H.assert.eq(R.order_text(word), "OBJ > SCROLL1 > SCROLL3")
end)

-- ---------------------------------------------------------------------
-- with_layers -- the pure edit the toggle is built on
-- ---------------------------------------------------------------------

H.test("registers: with_layers clears only the bits asked for", function()
  H.assert.eq(R.with_layers(0x1B0E, { scroll2 = false, scroll3 = false }), 0x1B02)
  H.assert.eq(R.with_layers(0x1B0E, { scroll1 = false }), 0x1B0C)
end)

H.test("registers: with_layers is idempotent and restores exactly", function()
  local off = R.with_layers(0x1B0E, { scroll2 = false })
  H.assert.eq(R.with_layers(off, { scroll2 = false }), off, "clearing twice is a no-op")
  H.assert.eq(R.with_layers(off, { scroll2 = true }), 0x1B0E, "setting it back is exact")
end)

H.test("registers: with_layers leaves the ORDER bits untouched", function()
  local off = R.with_layers(0x1B0E, { scroll1 = false, scroll2 = false, scroll3 = false })
  H.assert.eq(off, 0x1B00)
  H.assert.eq(R.order_text(off), "OBJ > SCROLL3 > SCROLL2 > SCROLL1")
end)

H.test("registers: with_layers REFUSES to pretend sprites can be disabled", function()
  local word, err = R.with_layers(0x1B0E, { obj = false })
  H.assert.eq(word, nil, "no word is returned")
  H.assert.ok(err and err:find("no enable bit"), "and it says why: " .. tostring(err))
end)

-- ---------------------------------------------------------------------
-- Layer-vs-sprite priority
-- ---------------------------------------------------------------------

H.test("registers: 0x2461 is the in-match layer-vs-sprite priority", function()
  local p = R.decode_layer_priority(0x2461)
  H.assert.eq(p[0], 0, "OBJ's own entry is hardcoded 0 by FBNeo")
  H.assert.eq(p[1], 6, "scroll1 threshold")
  H.assert.eq(p[2], 4, "scroll2 threshold")
  H.assert.eq(p[3], 2, "scroll3 threshold")
  H.assert.eq(R.priority_text(0x2461), "S1=6 S2=4 S3=2")
end)

H.test("registers: priority nibbles are masked to 3 bits, not 4", function()
  -- 0xFFF0: every nibble is 0xF. FBNeo applies `& 7`, so each reads 7.
  local p = R.decode_layer_priority(0xFFF0)
  H.assert.eq(p[1], 7)
  H.assert.eq(p[2], 7)
  H.assert.eq(p[3], 7)
end)

-- ---------------------------------------------------------------------
-- Palette control, videocontrol, base words
-- ---------------------------------------------------------------------

H.test("registers: 0x003F enables all six palette pages", function()
  H.assert.eq(R.palette_text(0x003F), "obj,scroll1,scroll2,scroll3,stars1,stars2")
  H.assert.eq(R.palette_text(0x0000), "none")
  H.assert.eq(R.palette_text(0x0005), "obj,scroll2")
end)

H.test("registers: videocontrol bit 0 is rowscroll enable", function()
  H.assert.ok(R.decode_videocontrol(0x000F).rowscroll, "0x000F has bit 0 set")
  H.assert.ok(not R.decode_videocontrol(0x000E).rowscroll, "0x000E does not")
end)

H.test("registers: a base word is the address >> 8", function()
  H.assert.eq(R.base_address(0x9000), 0x900000)
  H.assert.eq(R.base_address(0x90E0), 0x90E000, "the rowscroll table")
  H.assert.eq(R.base_address(0x7080), 0x708000, "object RAM")
end)
