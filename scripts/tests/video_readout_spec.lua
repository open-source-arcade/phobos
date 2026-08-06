--[[
  Spec for scripts/state/video/readout.lua's PURE half -- rows(), and the
  small text builders it uses -- plus scripts/state/video/layers.lua's plan().

  RUN IT:
    lua scripts/tests/run.lua          # registered in run.lua as
                                       # "video_readout_spec"

  PASS looks like every case `ok`. The specific things this pins:

    * rows() emits exactly the panel contract -- every row has label, value,
      group and a kind drawn from {info, good, warn, bad}, all strings. The
      panel renders whatever Lua publishes, so a nil value or a typo'd kind
      is a panel bug that only shows up on someone else's screen.
    * The PHASE GATE. HUD rows appear only in a match, cursor rows only on
      CSS. This is the check that matters most here: the CSS restriction
      timer (+0x39) is an attack-hit flag mid-match, and the cursor's 0x0B is
      Random Select on CSS but Zabel as a mid-match char id. A readout that
      renders those in the wrong phase produces confident nonsense, and it
      looks exactly like a working panel.
    * METER IS NOT THE METER. meter_total must be stocks * 0x90 + fill;
      reading the meter word alone under-reports by a full bar per banked
      stock, which is the single easiest way to misread this game's state.
    * A layer override announces itself as "bad" and carries the ORIGINAL
      words, so a hidden background can never be mistaken for a broken stage.

  WRONG looks like: HUD rows present with phase = "css"; a meter total equal
  to the fill; an override row that says "none" while saved words exist.
]]

local H = require("harness")
local R = require("scripts.state.video.readout")
local L = require("scripts.state.video.layers")

local VALID_KINDS = { info = true, good = true, warn = true, bad = true }

local function video_block()
  return {
    layer_control = 0x1B0E, layer_control_alt = 0x1B0E, layer_priority = 0x2461,
    videocontrol = 0x000F, palette_control = 0x003F,
    other_base = 0x90E0, palette_base = 0x90C0, obj_ram_base = 0x7080,
    sprite_x = 0x40, sprite_y = 0x10,
    logical = { s1x = 1, s1y = 2, s2x = 3, s2y = 4, s3x = 5, s3y = 6, row = 7 },
    staged  = { s1x = 8, s1y = 9, s2x = 10, s2y = 11, s3x = 12, s3y = 13, row = 14 },
  }
end

local function css_block()
  return {
    p1 = { cursor = 0x07, countdown = 0x18, restriction = 0, random_flag = 0,
           locked_in = false },
    p2 = { cursor = 0x0B, countdown = 0x18, restriction = 12, random_flag = 0,
           locked_in = false },
  }
end

local function match_hud()
  return {
    p1 = { white = 0x120, red = 0x120, stocks = 2, meter = 0x40,
           combo = 0, notification = 0x0A, deathblow = 0 },
    p2 = { white = 0x30, red = 0x30, stocks = 0, meter = 0,
           combo = 0, notification = 0x00, deathblow = 0 },
    round_clock = 0x63, bats = 2,
  }
end

local function match_sample(over)
  local s = {
    phase = "match",
    video = video_block(),
    override = { active = false },
    objtap = { present = true, frame = 42, count = 97 },
    hud = match_hud(),
  }
  -- See css_sample: the other phase's block is present here too, so the gate
  -- is the only thing keeping Select rows out of a match.
  s.css = css_block()
  if over then for k, v in pairs(over) do s[k] = v end end
  return s
end

-- BOTH per-phase blocks are populated in BOTH samples, on purpose. If a
-- sample only carried the block its phase wants, "no HUD rows on CSS" would
-- hold whether or not rows() checks the phase at all -- a check that cannot
-- fail, which is what this repo keeps paying for. Measured: with both blocks
-- present, deleting the phase gate turns two cases red; with only one block
-- present it turned none.
local function css_sample()
  local s = {
    phase = "css",
    video = video_block(),
    override = { active = false },
    objtap = { present = false },
    css = css_block(),
  }
  s.hud = match_hud()
  return s
end

local function find(rows, group, label)
  for _, r in ipairs(rows) do
    if r.group == group and r.label == label then return r end
  end
  return nil
end

local function groups_present(rows)
  local seen = {}
  for _, r in ipairs(rows) do seen[r.group] = true end
  return seen
end

-- ---------------------------------------------------------------------
-- The panel contract
-- ---------------------------------------------------------------------

H.test("readout: every row satisfies the panel's row contract", function()
  for _, s in ipairs({ match_sample(), css_sample() }) do
    local rows = R.rows(s)
    H.assert.ok(#rows > 0, "rows were produced for phase " .. s.phase)
    for i, r in ipairs(rows) do
      H.assert.eq(type(r.label), "string", "row " .. i .. " label is a string")
      H.assert.eq(type(r.value), "string", "row " .. i .. " value is a string")
      H.assert.eq(type(r.group), "string", "row " .. i .. " group is a string")
      H.assert.ok(VALID_KINDS[r.kind],
                  "row " .. i .. " kind is one of info/good/warn/bad, got "
                  .. tostring(r.kind))
    end
  end
end)

H.test("readout: the phase row leads, and names the phase", function()
  local rows = R.rows(match_sample())
  H.assert.eq(rows[1].group, "Phase")
  H.assert.eq(rows[1].value, "match")
end)

-- ---------------------------------------------------------------------
-- The phase gate -- the expensive one
-- ---------------------------------------------------------------------

H.test("readout: HUD rows appear in a match and NOT on CSS", function()
  H.assert.ok(groups_present(R.rows(match_sample()))["HUD"], "HUD rows in a match")
  H.assert.ok(not groups_present(R.rows(css_sample()))["HUD"],
              "no HUD rows on CSS -- those bytes mean something else there")
end)

H.test("readout: cursor rows appear on CSS and NOT in a match", function()
  H.assert.ok(groups_present(R.rows(css_sample()))["Select"], "Select rows on CSS")
  H.assert.ok(not groups_present(R.rows(match_sample()))["Select"],
              "no Select rows in a match -- +0x39 is an attack-hit flag there")
end)

H.test("readout: video rows are phase-independent", function()
  for _, s in ipairs({ match_sample(), css_sample(),
                       { phase = "other", video = video_block(),
                         override = { active = false }, objtap = { present = false } } }) do
    H.assert.ok(groups_present(R.rows(s))["Layers"],
                "Layers rows present in phase " .. s.phase)
  end
end)

H.test("readout: an unknown phase says so rather than inventing rows", function()
  local rows = R.rows({ phase = "other", video = video_block(),
                        override = { active = false }, objtap = { present = false } })
  H.assert.eq(rows[1].kind, "warn", "the phase row is flagged")
  H.assert.ok(find(rows, "Phase", "per-phase rows"), "and the absence is explained")
end)

-- ---------------------------------------------------------------------
-- Meter, health, cursor -- the value traps
-- ---------------------------------------------------------------------

H.test("readout: meter_total is stocks * 0x90 + fill, not the fill", function()
  H.assert.eq(R.meter_total(2, 0x40), 2 * 0x90 + 0x40)
  H.assert.eq(R.meter_total(0, 0x40), 0x40)
  H.assert.eq(R.meter_total(3, 0), 3 * 0x90)
  -- The failure being guarded against: returning the fill alone.
  H.assert.ok(R.meter_total(2, 0x40) ~= 0x40, "a banked stock is not dropped")
end)

H.test("readout: the meter row shows stocks and fill separately", function()
  local rows = R.rows(match_sample())
  H.assert.eq(find(rows, "HUD", "P1 meter").value, "2 + 64/144")
  H.assert.eq(find(rows, "HUD", "P1 meter total").value, "352")
end)

H.test("readout: zero white life reads as bad, not as info", function()
  local s = match_sample()
  s.hud.p2.white = 0
  H.assert.eq(find(R.rows(s), "HUD", "P2 health").kind, "bad")
  H.assert.eq(find(R.rows(match_sample()), "HUD", "P2 health").kind, "info")
end)

H.test("readout: an unmapped banner value is flagged, not printed as fact", function()
  local s = match_sample()
  s.hud.p1.notification = 0x77
  local row = find(R.rows(s), "HUD", "P1 banner")
  H.assert.eq(row.kind, "warn")
  H.assert.ok(row.value:find("unknown"), "and says it is unknown: " .. row.value)
end)

H.test("readout: the random slot is called out on the cursor row", function()
  local rows = R.rows(css_sample())
  H.assert.eq(find(rows, "Select", "P2 cursor").value, "0x0B RANDOM")
  H.assert.eq(find(rows, "Select", "P2 cursor").kind, "warn")
  H.assert.eq(find(rows, "Select", "P1 cursor").value, "0x07")
end)

H.test("readout: a live restriction timer says inputs are IGNORED", function()
  local rows = R.rows(css_sample())
  H.assert.eq(find(rows, "Select", "P1 restriction").kind, "good")
  H.assert.eq(find(rows, "Select", "P2 restriction").kind, "warn")
  H.assert.ok(find(rows, "Select", "P2 restriction").value:find("IGNORED"))
end)

-- ---------------------------------------------------------------------
-- Override reporting
-- ---------------------------------------------------------------------

H.test("readout: an active override is 'bad' and carries the original words", function()
  local s = match_sample()
  s.override = { active = true, saved = { primary = 0x1B0E, alternate = 0x1B0E } }
  local row = find(R.rows(s), "Layers", "OVERRIDE")
  H.assert.eq(row.kind, "bad")
  H.assert.ok(row.value:find("0x1B0E"), "the original word is shown: " .. row.value)
end)

H.test("readout: no override reads 'good' and says the value is the game's", function()
  local row = find(R.rows(match_sample()), "Layers", "OVERRIDE")
  H.assert.eq(row.kind, "good")
  H.assert.ok(row.value:find("none"))
end)

H.test("readout: a disabled scroll layer is warned about, not shown as normal", function()
  local s = match_sample()
  s.video.layer_control = 0x1B02        -- scroll2/3 off
  s.video.layer_control_alt = 0x1B02
  H.assert.eq(find(R.rows(s), "Layers", "enabled").kind, "warn")
  H.assert.eq(find(R.rows(match_sample()), "Layers", "enabled").kind, "good")
end)

H.test("readout: the alt layer word only appears when it DISAGREES", function()
  H.assert.eq(find(R.rows(match_sample()), "Layers", "layer control (alt)"), nil,
              "a matching pair is not printed twice")
  local s = match_sample()
  s.video.layer_control_alt = 0x1B02
  s.video.layer_select = 0x80
  local row = find(R.rows(s), "Layers", "layer control (alt)")
  H.assert.ok(row, "a disagreeing pair IS printed")
  H.assert.eq(row.kind, "warn")
  H.assert.ok(row.value:find("0x1B02"), "with the alt word: " .. row.value)
  H.assert.ok(row.value:find("y%-flip 0x80"),
              "and the selector byte, because that is what decides which is "
              .. "live: " .. row.value)
end)

H.test("readout: objtap absent, off and running are three different rows", function()
  local absent = match_sample(); absent.objtap = { present = false }
  H.assert.eq(find(R.rows(absent), "Sprites", "objtap").kind, "warn")

  local off = match_sample(); off.objtap = { present = true, frame = -1 }
  H.assert.ok(find(R.rows(off), "Sprites", "objtap").value:find("off"))

  H.assert.eq(find(R.rows(match_sample()), "Sprites", "objects this frame").value, "97")
end)

-- ---------------------------------------------------------------------
-- layers.plan -- the pure half of the control
-- ---------------------------------------------------------------------

H.test("layers: plan edits both shadow words, because either may be live", function()
  local p = L.plan(0x1B0E, 0x1B0E, { scroll2 = false, scroll3 = false })
  H.assert.eq(p.primary, 0x1B02)
  H.assert.eq(p.alternate, 0x1B02)
end)

H.test("layers: plan carries a DIFFERING alternate through independently", function()
  -- The two words are not guaranteed equal; the plan must edit each in place
  -- rather than copying one over the other.
  local p = L.plan(0x1B0E, 0x2D0E, { scroll3 = false })
  H.assert.eq(p.primary, 0x1B06)
  H.assert.eq(p.alternate, 0x2D06, "the alternate keeps its own order bits")
end)

H.test("layers: plan refuses a sprite request instead of no-oping", function()
  local p, err = L.plan(0x1B0E, 0x1B0E, { obj = false })
  H.assert.eq(p, nil)
  H.assert.ok(err and #err > 0, "with a reason")
end)
