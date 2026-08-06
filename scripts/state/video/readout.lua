--[[
  What the video hardware and the HUD are actually doing right now, as
  structured data -- and as the ordered row list an ImGui panel renders.

  THE SPLIT, AND WHY IT IS THE WHOLE DESIGN
  -----------------------------------------
    Readout.sample()      touches memory. Impure. Not specced.
    Readout.rows(sample)  pure function of that table. Specced offline.

  Everything that can be wrong about a LABEL, a FORMAT, a threshold or a
  kind ("info" / "good" / "warn" / "bad") lives in rows(), so it is catchable
  without an emulator -- the PhaseStrip.advantage_text precedent, where an
  offline sweep caught a string too wide for its surface before a pixel was
  drawn. Feed rows() a hand-written sample table and assert on the result.

  WHAT EARNS A ROW
  ----------------
  "Tells you something you cannot see by looking at the screen." That rules
  out most of the register file. Each row below has a one-line reason:

    LAYERS      which scroll layers are ENABLED, and the bottom->top draw
                order. An enabled layer that happens to be blank looks
                identical to a disabled one on screen.
    PRIORITY    the layer-vs-sprite thresholds. Completely invisible: it is
                what decides whether a sprite passes in front of or behind a
                background layer, and VSAV rewrites it in lockstep with the
                layer order at every stage.
    OVERRIDE    whether WE are currently hiding a layer, and what the
                original words were. Without this a hidden background reads
                as a broken stage.
    ROWSCROLL   on/off plus the table address. VSAV genuinely uses it (the
                VS-screen background warp); nothing on screen says whether it
                is armed this frame.
    CAMERA      the LOGICAL scroll values against the STAGED ones. These
                differ by a fixed conversion AND by one frame, which is
                exactly the trap when correlating a screenshot with state.
    SPRITE OFS  the global sprite X/Y offset, which any objtap consumer needs
                to turn list coordinates into screen coordinates, and which
                the wiki mis-names as "HUD Location / Origin".
    PALETTE     which of the six palette pages are enabled.
    HUD         health as WHITE + RED (the bar merges them), and meter as
                STOCKS x 0x90 + FILL -- because the meter word alone
                under-reports above one stock, which is the single easiest
                way to read the meter wrong.
    CSS         cursor slot per player, whether it is the random slot, and
                the restriction timer -- inputs are ignored until it hits 0,
                so "the cursor will not move" has a readable cause.

  PHASE
  -----
  Which rows exist depends on the phase, and the phase comes from
  scripts/state/game-phase.lua, never from a byte guessed here. The HUD rows
  are match-only and the CSS rows are css-only for the reason CLAUDE.md keeps
  repeating: char_id 0x0B is Zabel mid-match and Random Select on CSS, and
  +0x39 is the CSS restriction timer on one screen and an attack-hit flag on
  the other. Reading either in the wrong phase produces a confident number.
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Registers = require 'scripts.state.video.registers'
local Layers    = require 'scripts.state.video.layers'
-- For METER_BAR_MAX and combine(). Requiring a trainer from state/ is a
-- layering wobble, but the alternative is a second copy of 0x90 in this
-- repo and "don't restate authoritative data" wins. MeterLock's top level
-- only requires memory-map, so this stays loadable off-emulator.
local MeterLock = require 'scripts.trainers.meterLock'

local Readout = {}

local V   = MemoryMap.Video
local VS  = MemoryMap.VideoStaged
local P   = MemoryMap.Player
local HP  = MemoryMap.HudPlayer
local HUD = MemoryMap.Hud
local CS  = MemoryMap.CharSelect

Readout.METER_BAR = MeterLock.METER_BAR_MAX   -- 0x90, one full stock

-- ---------------------------------------------------------------------
-- sample() -- the only impure function in this file
-- ---------------------------------------------------------------------

local function rw(a) return memory.readword(a) end
local function rb(a) return memory.readbyte(a) end

local function sample_video()
  return {
    layer_control     = rw(V.LAYER_CONTROL),
    layer_control_alt = rw(V.LAYER_CONTROL_ALT),
    layer_select      = rb(MemoryMap.SYSTEM_BASE + MemoryMap.TestMenu.Y_FLIP),
    layer_priority    = rw(V.LAYER_SPRITE_PRIO),
    videocontrol      = rw(V.VIDEOCONTROL),
    palette_control   = rw(V.PALETTE_CONTROL),
    other_base        = rw(V.OTHER_BASE),
    palette_base      = rw(V.PALETTE_BASE),
    obj_ram_base      = rw(V.OBJ_RAM_BASE),
    sprite_x          = rw(V.SPRITE_X_OFFSET),
    sprite_y          = rw(V.SPRITE_Y_OFFSET),
    logical = {
      s1x = rw(V.SCROLL1_X), s1y = rw(V.SCROLL1_Y),
      s2x = rw(V.SCROLL2_X), s2y = rw(V.SCROLL2_Y),
      s3x = rw(V.SCROLL3_X), s3y = rw(V.SCROLL3_Y),
      row = rw(V.ROWSCROLL_OFFS),
    },
    staged = {
      s1x = rw(VS.SCROLL1_X), s1y = rw(VS.SCROLL1_Y),
      s2x = rw(VS.SCROLL2_X), s2y = rw(VS.SCROLL2_Y),
      s3x = rw(VS.SCROLL3_X), s3y = rw(VS.SCROLL3_Y),
      row = rw(VS.ROWSCROLL_OFFS),
    },
  }
end

local function sample_hud_player(player)
  local base = (player == 2) and MemoryMap.P2_BASE or MemoryMap.P1_BASE
  return {
    white        = rw(base + P.WHITE_LIFE),
    red          = rw(base + P.RED_LIFE),
    stocks       = rb(base + P.METER_STOCKS),
    meter        = rw(base + P.METER),
    combo        = rb(base + HP.COMBO_HITS_RECEIVED),
    notification = rb(base + HP.NOTIFICATION),
    deathblow    = rb(base + HP.DEATHBLOW_TYPE),
  }
end

local function sample_css_player(player)
  local base = (player == 2) and MemoryMap.P2_BASE or MemoryMap.P1_BASE
  return {
    cursor      = rb(base + P.CHAR_SEL_CURSOR),
    countdown   = rb(base + P.CHARSELECT_TIMER),
    restriction = rb(player == 2 and CS.P2_RESTRICTION_TIMER or CS.P1_RESTRICTION_TIMER),
    random_flag = rb(player == 2 and CS.P2_RANDOM_FLAG or CS.P1_RANDOM_FLAG),
    locked_in   = GamePhase.char_active(player),
  }
end

function Readout.sample()
  local phase = GamePhase.name()
  local s = {
    phase = phase,
    video = sample_video(),
    override = {
      active = Layers.overridden(),
      saved  = Layers.saved_values(),
    },
  }

  if phase == "match" then
    s.hud = {
      p1          = sample_hud_player(1),
      p2          = sample_hud_player(2),
      round_clock = rb(HUD.ROUND_CLOCK),
      bats        = rb(HUD.BATS_REMAINING),
    }
  elseif phase == "css" then
    s.css = { p1 = sample_css_player(1), p2 = sample_css_player(2) }
  end

  -- objtap is optional: the binding only exists on a build with the CPS2
  -- sprite tap compiled in, and the tap is OFF unless someone enabled it.
  -- Absent and off are different things and the panel says which.
  --
  -- Deliberately NOT calling objtap.enable() to ask the level: called with no
  -- argument it defaults to level 1 and TURNS THE TAP ON. A readout that
  -- changes what it is reading is not a readout. objtap.frame() is -1 until
  -- something is captured, which answers the same question for free.
  if objtap then
    local ok_f, frame = pcall(objtap.frame)
    local ok_c, count = pcall(objtap.count)
    local capturing = ok_f and (frame or -1) >= 0
    s.objtap = {
      present = true,
      frame   = ok_f and frame or nil,
      count   = (capturing and ok_c) and count or nil,
    }
  else
    s.objtap = { present = false }
  end

  return s
end

-- ---------------------------------------------------------------------
-- rows() -- pure. Everything below is `sample table in, row list out`.
-- ---------------------------------------------------------------------

local function hex4(v) return ("0x%04X"):format(v or 0) end

local function push(rows, group, label, value, kind)
  rows[#rows + 1] = {
    label = label,
    value = value,
    group = group,
    kind  = kind or "info",
  }
end

Readout.NOTIFICATION_NAME = {
  [0x00] = "none",        [0x02] = "First Attack", [0x04] = "Tech-Hit",
  [0x06] = "Guard Cancel",[0x08] = "Down",         [0x0A] = "Fight",
  [0x0C] = "Reversal",    [0x0E] = "Winner!",
}

Readout.DEATHBLOW_NAME = {
  [0x00] = "Normal",  [0x04] = "Time Over", [0x05] = "GC Finish",
  [0x06] = "Dark Force", [0x07] = "Cheap Finish",
}

-- Total meter, in the units the meter bar draws. METER alone is the CURRENT
-- stock's fill only (0x000..0x090); anything reading it as "the meter"
-- under-reports by a whole bar per banked stock.
function Readout.meter_total(stocks, meter)
  return MeterLock.combine(stocks or 0, meter or 0)
end

function Readout.meter_text(stocks, meter)
  return ("%d + %d/%d"):format(stocks or 0, meter or 0, Readout.METER_BAR)
end

-- Health as the bar draws it: white is the recoverable part sitting on top of
-- red, so the visible bar is WHITE and the guaranteed part is RED.
function Readout.health_text(white, red)
  return ("%d (red %d)"):format(white or 0, red or 0)
end

-- Fixed-width so a column does not jump: "SLOT 0x07".
function Readout.cursor_text(slot)
  if slot == MemoryMap.CharSelect.RANDOM_SLOT then
    return ("0x%02X RANDOM"):format(slot)
  end
  return ("0x%02X"):format(slot or 0)
end

local function video_rows(rows, s)
  local v = s.video
  local d = Registers.decode_layer_control(v.layer_control)

  push(rows, "Layers", "enabled", Registers.enable_text(v.layer_control),
       (d.enabled[1] and d.enabled[2] and d.enabled[3]) and "good" or "warn")
  push(rows, "Layers", "order (bottom>top)", Registers.order_text(v.layer_control))
  push(rows, "Layers", "layer control", hex4(v.layer_control))
  -- The alternate word only matters when it DISAGREES; a matching pair is
  -- noise. Saying so beats printing two identical hex words forever.
  if v.layer_control_alt ~= v.layer_control then
    push(rows, "Layers", "layer control (alt)",
         ("%s  y-flip 0x%02X  [which is live is OPEN]")
         :format(hex4(v.layer_control_alt), v.layer_select or 0), "warn")
  end
  push(rows, "Layers", "vs-sprite priority",
       Registers.priority_text(v.layer_priority) .. "  " .. hex4(v.layer_priority))

  if s.override and s.override.active then
    local saved = s.override.saved or {}
    push(rows, "Layers", "OVERRIDE",
         "active, was " .. hex4(saved.primary) .. " / " .. hex4(saved.alternate), "bad")
  else
    push(rows, "Layers", "OVERRIDE", "none -- showing the game's own value", "good")
  end
  -- Sprites are not switchable from here and saying so once beats someone
  -- looking for the bit.
  push(rows, "Layers", "sprites",
       "always drawn -- no enable bit; emulator nBurnLayer bit0 only", "info")

  local vc = Registers.decode_videocontrol(v.videocontrol)
  push(rows, "Layers", "rowscroll",
       vc.rowscroll
         and ("on, table @ 0x%06X"):format(Registers.base_address(v.other_base))
         or "off",
       vc.rowscroll and "good" or "info")

  push(rows, "Palette", "pages", Registers.palette_text(v.palette_control))
  push(rows, "Palette", "palette RAM",
       ("0x%06X"):format(Registers.base_address(v.palette_base)))

  local L, S = v.logical, v.staged
  push(rows, "Camera", "scroll1 logical / staged",
       ("%d,%d  /  %d,%d"):format(L.s1x, L.s1y, S.s1x, S.s1y))
  push(rows, "Camera", "scroll2 logical / staged",
       ("%d,%d  /  %d,%d"):format(L.s2x, L.s2y, S.s2x, S.s2y))
  push(rows, "Camera", "scroll3 logical / staged",
       ("%d,%d  /  %d,%d"):format(L.s3x, L.s3y, S.s3x, S.s3y))
  push(rows, "Camera", "staged lags by", "1 frame -- a screenshot shows staged", "info")
  push(rows, "Camera", "global sprite offset",
       ("%d,%d"):format(v.sprite_x, v.sprite_y))
  push(rows, "Camera", "object RAM",
       ("0x%06X"):format(Registers.base_address(v.obj_ram_base)))

  local o = s.objtap or {}
  if not o.present then
    push(rows, "Sprites", "objtap", "binding absent in this build", "warn")
  elseif o.count == nil then
    push(rows, "Sprites", "objtap", "present, off -- objtap.enable(1)", "info")
  else
    push(rows, "Sprites", "objects this frame", tostring(o.count),
         o.count > 0 and "good" or "warn")
  end
end

local function hud_rows(rows, s)
  local h = s.hud
  for _, p in ipairs({ { 1, h.p1 }, { 2, h.p2 } }) do
    local n, d = p[1], p[2]
    push(rows, "HUD", ("P%d health"):format(n), Readout.health_text(d.white, d.red),
         (d.white or 0) == 0 and "bad" or "info")
    push(rows, "HUD", ("P%d meter"):format(n), Readout.meter_text(d.stocks, d.meter))
    push(rows, "HUD", ("P%d meter total"):format(n),
         tostring(Readout.meter_total(d.stocks, d.meter)))
    push(rows, "HUD", ("P%d combo taken"):format(n), tostring(d.combo or 0),
         (d.combo or 0) > 0 and "warn" or "info")
    local note = Readout.NOTIFICATION_NAME[d.notification]
    push(rows, "HUD", ("P%d banner"):format(n),
         note or ("unknown 0x%02X"):format(d.notification or 0),
         note and "info" or "warn")
    if (d.deathblow or 0) ~= 0 then
      push(rows, "HUD", ("P%d deathblow"):format(n),
           Readout.DEATHBLOW_NAME[d.deathblow] or ("unknown 0x%02X"):format(d.deathblow))
    end
  end
  push(rows, "HUD", "round clock", tostring(h.round_clock or 0))
  push(rows, "HUD", "bats remaining", tostring(h.bats or 0))
end

local function css_rows(rows, s)
  for _, p in ipairs({ { 1, s.css.p1 }, { 2, s.css.p2 } }) do
    local n, d = p[1], p[2]
    push(rows, "Select", ("P%d cursor"):format(n), Readout.cursor_text(d.cursor),
         d.cursor == MemoryMap.CharSelect.RANDOM_SLOT and "warn" or "info")
    push(rows, "Select", ("P%d locked in"):format(n),
         d.locked_in and "yes" or "no", d.locked_in and "good" or "info")
    push(rows, "Select", ("P%d restriction"):format(n),
         (d.restriction or 0) == 0 and "0 -- inputs accepted"
           or (tostring(d.restriction) .. " -- inputs IGNORED"),
         (d.restriction or 0) == 0 and "good" or "warn")
    push(rows, "Select", ("P%d countdown"):format(n), tostring(d.countdown or 0))
    push(rows, "Select", ("P%d random flag"):format(n), tostring(d.random_flag or 0))
  end
end

-- The ordered row list the panel renders:
--   { label = string, value = string, group = string,
--     kind = "info"|"good"|"warn"|"bad" }
function Readout.rows(s)
  local rows = {}
  push(rows, "Phase", "game phase", s.phase or "?",
       (s.phase == "match" or s.phase == "css") and "good" or "warn")

  if s.video then video_rows(rows, s) end

  if s.phase == "match" and s.hud then
    hud_rows(rows, s)
  elseif s.phase == "css" and s.css then
    css_rows(rows, s)
  else
    push(rows, "Phase", "per-phase rows",
         "none -- HUD rows need a match, cursor rows need CSS", "info")
  end

  return rows
end

-- Convenience for a caller that just wants the rows.
function Readout.publish()
  return Readout.rows(Readout.sample())
end

return Readout
