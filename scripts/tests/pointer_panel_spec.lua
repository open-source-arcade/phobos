--[[
  Spec for scripts/dev/pointer-panel.lua -- the live hitbox pointer
  explorer.

  The chain arithmetic is the part worth pinning: box address is
  table + (id << shift), with shift 5 for attack boxes and 3 for the
  rest. Getting the shift wrong yields an address that is still readable
  and still produces plausible-looking boxes, which is exactly the kind
  of wrong that goes unnoticed.
]]

local H = require("harness")
local Fake = require("scripts.tests.fake-emulator")
local PP = require("scripts.dev.pointer-panel")

-- A fake memory map with a known chain planted in it.
local function fake_mem(cells)
  local function get(a) return cells[a] or 0 end
  return { byte = get, word = get, dword = get, wordsigned = get }
end

H.test("pointer panel: resolves box address as table + (id << shift)", function()
  local BASE = 0xFF8400
  local cells = {
    [BASE + 0x1C] = 0x00123456,   -- anim ptr
    [BASE + 0x102] = 0x0E,
    [BASE + 0x8C] = 0x00900000,   -- attack table
    [BASE + 0x0A] = 3,            -- attack id, shift 5 -> +0x60
    [BASE + 0x90] = 0x00800000,   -- pushbox table
    [BASE + 0x97] = 2,            -- pushbox id, shift 3 -> +0x10
  }
  cells[0x00900000 + 3 * 32] = -11      -- attack box val_x
  cells[0x00900000 + 3 * 32 + 4] = 20   -- rad_x
  cells[0x00800000 + 2 * 8] = 7         -- pushbox val_x

  local c = PP.read_chain(fake_mem(cells), BASE)
  H.assert.eq(c.anim_ptr, 0x00123456, "animation pointer read")

  local atk = c.rows[1]
  H.assert.eq(atk.name, "attack", "attack row first")
  H.assert.eq(atk.addr, 0x00900000 + 96, "attack: id 3 shifted 5 = +0x60")
  H.assert.eq(atk.x, -11, "signed centre read from the resolved address")
  H.assert.eq(atk.rx, 20, "radius read")

  local push = c.rows[5]
  H.assert.eq(push.name, "pushbox", "pushbox row last")
  H.assert.eq(push.addr, 0x00800000 + 16, "pushbox: id 2 shifted 3 = +0x10")
  H.assert.eq(push.x, 7, "its own centre, not the attack box's")
end)

H.test("pointer panel: a null table means no box, not address zero", function()
  local BASE = 0xFF8400
  -- Table pointer 0 and the all-ones sentinel must both be treated as
  -- absent; dereferencing either yields plausible garbage.
  for _, sentinel in ipairs({ 0, 0xFFFFFFFF }) do
    local c = PP.read_chain(fake_mem({ [BASE + 0x8C] = sentinel }), BASE)
    H.assert.eq(c.rows[1].addr, nil,
      ("table pointer 0x%X is treated as absent"):format(sentinel))
  end
end)

H.test("pointer panel: draws, balances Begin/End, and requests reset", function()
  local env = Fake.install()
  local c = PP.read_chain(fake_mem({ [0xFF8400 + 0x8C] = 0x900000 }), 0xFF8400)
  local ui = { anim_ids = {} }
  env.imgui.click = "Reset observations"
  PP.draw(c, nil, ui)
  local ends, wins = env.imgui.ends, #env.imgui.windows
  local text = table.concat(env.imgui.text, "\n")
  local floats = env.imgui.suspect_float_colour
  env.restore()

  H.assert.eq(ends, wins, "every Begin matched by an End")
  H.assert.eq(ui.reset_requested, true, "the button requests a reset")
  H.assert.eq(floats, 0, "0-255 colours, not floats")
  H.assert.ok(text:find("anim_ptr"), "shows the animation pointer")
end)

H.test("pointer panel: shows drawn size as twice the radius", function()
  local env = Fake.install()
  local BASE = 0xFF8400
  local cells = { [BASE + 0x8C] = 0x900000, [BASE + 0x0A] = 0 }
  cells[0x900000 + 4] = 20      -- rad_x
  cells[0x900000 + 6] = 30      -- rad_y
  local c = PP.read_chain(fake_mem(cells), BASE)
  PP.draw(c, nil, { anim_ids = {} })
  local text = table.concat(env.imgui.text, "\n")
  env.restore()
  -- Reading a radius as a width is the silent mistake this guards.
  H.assert.ok(text:find("40x60"),
    "drawn size is 2x the radii (40x60 from 20x30), shown alongside them")
end)
