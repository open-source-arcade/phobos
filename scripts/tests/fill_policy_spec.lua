--[[
  Spec for scripts/state/fill-policy.lua.

  Every case here is a place where a plausible implementation quietly does the
  wrong thing: declining versus holding nothing, running out of reference,
  writing on a row the macro still owns, and leaving unpressed bits unwritten.
]]

local H = require("harness")
local FP = require("scripts.state.fill-policy")

local function ctx(over)
  local c = { player = 0, index = 0, row = nil }
  for k, v in pairs(over or {}) do c[k] = v end
  return c
end

H.test("fill: live DECLINES rather than writing neutral", function()
  -- The C++ side already passes live input through an open row, so the correct
  -- action is none. Returning a neutral intent instead would SUPPRESS the human
  -- -- the region would be open in name and dead in practice.
  local p = FP.live()
  H.assert.eq(p.name, "live")
  H.assert.eq(p.fill(ctx()), nil, "nothing is written")
end)

H.test("fill: neutral HOLDS NOTHING, which is not the same as declining", function()
  local p = FP.neutral()
  local i = p.fill(ctx())
  H.assert.ok(i ~= nil, "neutral produces an intent")
  H.assert.eq(i.dir, 5, "and it is a real, centred direction")
  -- The distinction the whole module turns on.
  H.assert.ok(FP.live().fill(ctx()) == nil and p.fill(ctx()) ~= nil,
    "live declines; neutral asserts nothing-pressed")
end)

H.test("fill: a second take fills by INDEX, per player", function()
  local rows = {
    [1] = { p1 = { dir = 6, buttons = { true, false, false, false, false, false } },
            p2 = { dir = 4, buttons = { false, false, false, false, false, true } } },
    [2] = { p1 = { dir = 2, buttons = { false, false, false, false, false, false } } },
  }
  local p = FP.take(rows)
  H.assert.eq(p.name, "take")

  local a = p.fill(ctx{ index = 0, player = 0 })
  H.assert.eq(a.dir, 6)
  H.assert.eq(a.buttons.lp, true, "the recorded button comes through")
  H.assert.eq(a.buttons.hk, false, "and one that was not pressed stays false")

  -- The OTHER player's half of the same row.
  local b = p.fill(ctx{ index = 0, player = 1 })
  H.assert.eq(b.dir, 4)
  H.assert.eq(b.buttons.hk, true)

  -- Index alignment: row 1, not row 0 again.
  H.assert.eq(p.fill(ctx{ index = 1, player = 0 }).dir, 2)
end)

H.test("fill: past the end of the reference take it DECLINES, not neutral", function()
  -- Running out of reference is not a decision to hold nothing. Neutralising
  -- there would read as the second take telling the player to stand still --
  -- an instruction nobody recorded.
  local p = FP.take({ [1] = { p1 = { dir = 6, buttons = {} } } })
  H.assert.eq(p.fill(ctx{ index = 5 }), nil, "past the end")
  H.assert.eq(p.fill(ctx{ index = 0, player = 1 }), nil,
    "and for a player that take has nothing for")
  H.assert.eq(FP.take(nil).fill(ctx()), nil, "no reference at all")
end)

H.test("fill: hold produces a direction and no buttons", function()
  local p = FP.hold(6, "dummy: roll toward")
  H.assert.eq(p.name, "dummy: roll toward")
  local i = p.fill(ctx())
  H.assert.eq(i.dir, 6)
  for _, b in ipairs(FP.BUTTONS) do
    H.assert.ok(not i.buttons[b], b .. " is not pressed")
  end
end)

-- ---------------------------------------------------------------------
-- to_joypad
-- ---------------------------------------------------------------------

H.test("fill: EVERY bit is written, pressed or not", function()
  -- THE ONE THAT MATTERS. Setting only the true keys leaves the rest to
  -- whatever was held last frame, so a policy that presses nothing inherits the
  -- previous frame's buttons -- which is how a scripted dummy ends up mashing,
  -- and it looks like the game misbehaving rather than the policy.
  local t = FP.to_joypad(0, { dir = 6, buttons = { lp = true } })
  H.assert.eq(t["P1 Right"], true, "the held direction")
  H.assert.eq(t["P1 Left"], false, "and the opposite one, explicitly false")
  H.assert.eq(t["P1 Up"], false)
  H.assert.eq(t["P1 Down"], false)
  H.assert.eq(t["P1 Weak Punch"], true)
  H.assert.eq(t["P1 Strong Kick"], false, "an unpressed button is written false")

  local n = 0
  for _ in pairs(t) do n = n + 1 end
  H.assert.eq(n, 10, "four directions and six buttons, every frame")
end)

H.test("fill: the player prefix follows the player", function()
  local t = FP.to_joypad(1, { dir = 4, buttons = {} })
  H.assert.eq(t["P2 Left"], true)
  H.assert.eq(t["P1 Left"], nil, "nothing is written for the other player")
end)

H.test("fill: diagonals hold both components", function()
  local t = FP.to_joypad(0, { dir = 1, buttons = {} })
  H.assert.eq(t["P1 Down"], true)
  H.assert.eq(t["P1 Left"], true)
  H.assert.eq(t["P1 Right"], false)
end)

H.test("fill: neutral direction 5 holds no direction at all", function()
  local t = FP.to_joypad(0, { dir = 5, buttons = {} })
  for _, d in ipairs({ "Up", "Down", "Left", "Right" }) do
    H.assert.eq(t["P1 " .. d], false, d .. " is released")
  end
end)

H.test("fill: declining produces no joypad table", function()
  -- nil in, nil out -- so a caller cannot accidentally turn "decline" into a
  -- table of all-false, which is the neutral policy wearing live's name.
  H.assert.eq(FP.to_joypad(0, nil), nil)
end)

H.test("fill: the key mapper is applied to every name", function()
  local t = FP.to_joypad(0, { dir = 6, buttons = { hp = true } },
                         function(n) return "<" .. n .. ">" end)
  H.assert.eq(t["<P1 Right>"], true)
  H.assert.eq(t["<P1 Strong Punch>"], true)
  H.assert.eq(t["P1 Right"], nil, "the raw name is not also written")
end)

-- ---------------------------------------------------------------------
-- applies
-- ---------------------------------------------------------------------

H.test("fill: a policy only acts where the macro left the row OPEN", function()
  -- A policy writing on a closed row fights the take it is completing, and the
  -- run becomes neither the recording nor the policy.
  local open   = { p1 = { open = true },  p2 = { open = false } }
  local closed = { p1 = { open = false }, p2 = { open = true  } }
  H.assert.eq(FP.applies(open, 0), true)
  H.assert.eq(FP.applies(open, 1), false)
  H.assert.eq(FP.applies(closed, 0), false)
  H.assert.eq(FP.applies(closed, 1), true)
end)

H.test("fill: a missing row or side is not open", function()
  -- Absence must not read as permission. get_row returns nil past the end, and
  -- treating that as open would have a policy driving input past the take.
  H.assert.eq(FP.applies(nil, 0), false)
  H.assert.eq(FP.applies({}, 0), false)
  H.assert.eq(FP.applies({ p1 = {} }, 0), false, "a side with no flag is closed")
end)

H.test("fill: apply_to_keys mutates the pipeline's table, releases included", function()
  -- phobos drives input by having trainers mutate one shared key table with a
  -- SINGLE joypad.set at the end (scripts/trainers/dummyNeutral.lua is the
  -- model). A policy calling joypad.set itself would be a second writer racing
  -- that one, decided by hook order.
  local keys = { ["P1 Left"] = true, ["P1 Weak Punch"] = true, ["P2 Up"] = true }
  FP.apply_to_keys(keys, 0, { dir = 6, buttons = {} })

  H.assert.eq(keys["P1 Right"], true, "the new direction is held")
  H.assert.eq(keys["P1 Left"], false,
    "and the stale one is RELEASED, not left as someone else set it")
  H.assert.eq(keys["P1 Weak Punch"], false, "a stale button is released too")
  H.assert.eq(keys["P2 Up"], true, "the other player is untouched")
end)

H.test("fill: declining leaves the key table exactly as it was", function()
  -- live declines, and declining must not become "release everything" -- that
  -- is the neutral policy, and it would suppress the human it is handing to.
  local keys = { ["P1 Left"] = true }
  FP.apply_to_keys(keys, 0, nil)
  H.assert.eq(keys["P1 Left"], true, "untouched")
  H.assert.eq(keys["P1 Right"], nil, "and nothing new written")
end)

H.test("fill: the roll policy taps rather than holding", function()
  -- A held button is ONE press, and the reversal window may open after it. The
  -- wakeup probes drive a roll by alternating, and that is what was measured.
  local p = FP.roll(6)
  local a = p.fill(ctx{ index = 0 })
  local b = p.fill(ctx{ index = 1 })
  H.assert.eq(a.dir, 6)
  H.assert.ok(a.buttons.lp ~= b.buttons.lp, "the button alternates between rows")
end)

-- ---------------------------------------------------------------------
-- step: one frame against a playing macro
-- ---------------------------------------------------------------------

local function withMacro(m, fn)
  local saved = rawget(_G, "macro")
  rawset(_G, "macro", m)
  local ok, err = pcall(fn)
  rawset(_G, "macro", saved)
  if not ok then error(err, 0) end
end

local function fakeMacro(rows, playing, head)
  return {
    is_playing = function() return playing ~= false end,
    playhead   = function() return head or 0 end,
    get_row    = function(i) return rows[i + 1] end,
  }
end

H.test("fill: step fills only the OPEN side of the row it will REACH", function()
  -- Row 0 is where the playhead is; row 1 is the one the input written now will
  -- land on. Only the latter is consulted -- see the timing spec below.
  local rows = {
    { p1 = { open = false }, p2 = { open = false } },   -- row 0, at the playhead
    { p1 = { open = true  }, p2 = { open = false } },   -- row 1, the target
  }
  local got = {}
  local n
  withMacro(fakeMacro(rows), function()
    n = FP.step(FP.neutral(), function(pl, it) got[pl] = it end)
  end)
  H.assert.eq(n, 1, "one player filled")
  H.assert.ok(got[0] ~= nil, "P1 was open on the target row and got an intent")
  H.assert.eq(got[1], nil, "P2 was closed and was left to the macro")
end)

H.test("fill: step does nothing when no macro is playing", function()
  -- A policy driving input outside a replay would be a dummy nobody asked for.
  local rows = { { p1 = { open = true } } }
  local n
  withMacro(fakeMacro(rows, false), function()
    n = FP.step(FP.neutral(), function() end)
  end)
  H.assert.eq(n, 0)
end)

H.test("fill: step distinguishes DECLINED from no-open-row", function()
  -- Both write nothing, and they are different facts: one says the policy had
  -- nothing to say, the other that the macro still owned the frame. The count
  -- is what lets a probe assert the policy actually ran.
  local rows = { { p1 = { open = true } } }
  local declined, closed
  withMacro(fakeMacro(rows), function()
    declined = FP.step(FP.live(), function() end)          -- open, but declines
  end)
  withMacro(fakeMacro({ { p1 = { open = false } } }), function()
    closed = FP.step(FP.neutral(), function() end)         -- nothing open
  end)
  H.assert.eq(declined, 0, "live declines")
  H.assert.eq(closed, 0, "and a closed row is not filled either")
end)

H.test("fill: step aims ONE ROW AHEAD of the playhead, because input lands late",
function()
  -- THE ONE THAT COST A DEBUGGING SESSION, and it is invisible offline: a policy
  -- filling at the playhead presses everything exactly one frame late.
  --
  -- Two offsets compose. macro.playhead() is the row the LAST frame applied, so
  -- a script reading it is already one behind; and a joypad.set does not affect
  -- the frame it is written in -- lua_joypads[] is drained at the top of the
  -- NEXT frame, before that frame's block is encoded.
  --
  -- Measured: refilling an open region from the take's own rows -- which must
  -- reproduce the closed replay frame for frame -- differed on 30 of 40 frames
  -- when aimed at the playhead, and the identical presses issued by hand
  -- differed on 0. Right about what to press, wrong about when.
  local rows = {
    { p1 = { open = true } },   -- row 0: at the playhead. NOT the one to use.
    { p1 = { open = true } },   -- row 1: the one the input will reach.
    { p1 = { open = true } },
  }
  local seen = nil
  withMacro(fakeMacro(rows, true, 1), function()      -- playhead on row 1
    FP.step(FP.take({
      [2] = { p1 = { dir = 9, buttons = {} } },       -- row 1, the playhead
      [3] = { p1 = { dir = 3, buttons = {} } },       -- row 2, one ahead
    }), function(_, it) seen = it end)
  end)
  H.assert.ok(seen ~= nil, "a row was used")
  H.assert.eq(seen.dir, 3,
    "the row ONE AHEAD of the playhead, not the playhead's own")
end)

H.test("fill: past the last row it fills nothing rather than wrapping", function()
  -- Aiming one ahead runs off the end one frame sooner. That must be "nothing
  -- to fill", not an index that wraps or a nil that throws inside the policy.
  local rows = { { p1 = { open = true } } }
  local n
  withMacro(fakeMacro(rows, true, 0), function()      -- target row 1 does not exist
    n = FP.step(FP.neutral(), function() end)
  end)
  H.assert.eq(n, 0)
end)
