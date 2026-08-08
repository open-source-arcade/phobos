--[[
  CAN ONE PART OF THE LIFE-BAR STRIP BE HIDDEN WITHOUT THE OTHERS? Asserted
  against the ROM-derived map in scripts/state/hud-elements.lua, and then
  measured in pixels.

  Decode with byte citations: docs/hud-elements-decoded.md
  Why this is game-side:      docs/video-layers-decoded.md section 8.1 --
  `[MEASURED 2026-08-06, reproduced 2026-08-07]` the HUD is sprites and no
  nSpriteEnable band cuts it finer, so a renderer-side HUD-only toggle does
  not exist. The only per-element route is the game's own sprite list.

  WHAT IT PROVES, in three layers, each of which can fail on its own:

    A. THE MAP IS THE LIVE LAYOUT. The list at 0xFF5D92 is read out of work
       RAM and checked field by field against what the ROM says must be
       there: program opcode 4 `[ROM 0x0891E8]`, entry count 30 (the counter
       holds 29, it is a dbra) `[ROM 0x089370 + two 0x0893FA]`, and the twelve
       persistent entries compared against the ROM block at 0x089834 and the
       per-character name-tile table at 0x089884. If the map is wrong, this
       is where it shows -- BEFORE anything is written.

    B. THE ELEMENTS ARE WHERE THE MAP SAYS. All 30 modelled entries must
       CLUSTER into one HUD strip before we touch anything. THIS IS THE
       NON-VACUITY CHECK and it is the one that matters: an element that was
       never drawn passes an "it is hidden now" test by saying nothing, and
       that is exactly what a wrong offset looks like. (It is a cluster test
       rather than an on-screen test because the absolute mapping from this
       coordinate to a scanline is [OPEN] -- the CPS2 global sprite Y offset
       sits between them.) The gauges additionally have to MOVE when health
       moves -- a static gauge would mean we are reading the wrong bytes.

    C. HIDING ONE MOVES ONLY ITS OWN PIXELS. Hide the P1 life gauge alone,
       grab the frame, and require that the gauge's own screen rectangle
       changed a lot while the P1 surround's rectangle did not. That is the
       user's question stated as a measurement: "a setting for the lifebar
       but not all the drawings around it".

  THE TIMING QUESTION THIS ALSO SETTLES. The game builds this list AND
  consumes it inside one emulated frame, so emu.registerbefore and
  emu.registerafter both sit outside the window -- neither can suppress an
  element the game rebuilds every frame. The write goes through
  memory.hookexec at 0x089310 (case_1) and 0x0892AE (case_4), the two
  instructions immediately after the last gauge emitter returns. Check 4
  counts hook firings: ZERO firings with a healthy HUD means the hook site is
  wrong, and every pixel result after it would be measuring nothing.

  RUN IT (the whole line; --alongside is not optional):

    lemalta test vsavj --alongside \
      --lua scripts/probes/video/verify_hud_elements.lua \
      --log hud_elements.log --marker HUD_ELEMENTS_DONE --timeout 240

  Log lands beside this script, at
  scripts/probes/video/hud_elements.log

  PASS is `SUMMARY: 12 passed, 0 failed`, and the two lines that carry the
  result are

    # P1 gauge rect: <N> of <M> sampled pixels changed (>= 20.0%)
    # P1 surround rect: <N> of <M> sampled pixels changed (<= 2.0%)
    VERDICT: the life bar hides WITHOUT its surround

  A WRONG RESULT IS RECOGNISABLE AS ONE:

    * `SUMMARY: 12 passed` with `VERDICT: the life bar and its surround move
      TOGETHER` -- the checks held but the separation did not. The offsets in
      ELEMENTS are wrong even though the header parsed; go back to
      hud-elements-decoded.md section 4.
    * check 4 red (`the hook fired`) with 0 firings -- 0x089310 is not
      executed on this path. Nothing downstream means anything. Do not read
      the pixel numbers.
    * check 6 red (`all 30 modelled entries lie in one HUD strip`) -- one of
      the eight elements is not where the map says. The probe logs every
      entry's screen x/y on the line before, so the stray one is named. This
      is the check that separates "hidden correctly" from "was never there".
    * check 3 red (`the persistent entries match the ROM block`) -- the RAM
      list disagrees with 0x089834 at a named entry index. The decode is
      wrong, not the toggle.
    * a TIMEOUT is not a result. `CLAUDE.md`: the emulator has an intermittent
      spin. Re-run before believing anything.

  PHOTOGRAPHS -- and the HUD is DRAWN, so `CLAUDE.md` requires one.
  A ~180-frame run is about three seconds and cannot be photographed against
  a sleep. With VSAV_HOLD=1 the probe instead cycles the eight elements, each
  hidden ALONE for 240 frames, printing `# HOLDING <kind>` as it enters each,
  and runs for about two minutes:

    VSAV_HOLD=1 lemalta test vsavj --alongside \
      --lua scripts/probes/video/verify_hud_elements.lua \
      --log hud_elements.log --marker HUD_ELEMENTS_DONE --timeout 400

  and, from another shell, once per element:

    DISPLAY=:3 import -window root ~/Documents/screencaps4claude/hud_<kind>.png

  Use `import -window root`, NOT `lemalta screenshot --which canvas`:
  `[MEASURED 2026-08-06]` canvas crops silently at this rig size (712x806
  against a 1041x791 shell), which cut the P2 margin off entirely -- and the
  P2 half of this HUD is exactly what four of the eight rows are about.

  WHAT A CORRECT PICTURE SHOWS, per element:

    p1_gauge / p2_gauge : that player's green/yellow bar gone, and the frame
                          around it, the name and the round markers all still
                          there. THIS IS THE DELIVERABLE.
    p1_name / p2_name   : the character's name gone, bar untouched.
    p1_frame / p2_frame : a three-piece 48-pixel-tall column on that side
                          gone. WHAT IT DEPICTS IS [OPEN] -- the photograph
                          is what names it, and the label in
                          scripts/state/hud-elements.lua is expected to
                          change once this has been looked at.
    p1_outer / p2_outer : a two-piece group at the outer edge of that side
                          gone. Also [OPEN].

  Nothing else on screen may move between the eight holds. If the fighters
  or the stage change, the write is landing outside the HUD list.
--]]

local Dev = require 'scripts.dev.harness'
local Hud = require 'scripts.state.hud-elements'

local run = Dev.begin{
  title = "each part of the life-bar strip hides on its own",
  log = "hud_elements.log", marker = "HUD_ELEMENTS_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local HOLD = (os.getenv("VSAV_HOLD") or "") ~= ""

-- ---------------------------------------------------------------------
-- Capability gate. A missing binding must be a named failure, not a
-- traceback three screens down.
-- ---------------------------------------------------------------------
local have_hook = type(memory) == "table" and type(memory.hookexec) == "function"
local have_read = type(memory) == "table"
  and type(memory.readword) == "function"
  and type(memory.readdword) == "function"
  and type(memory.writeword) == "function"
local have_gd = type(gui) == "table" and type(gui.gdscreenshot) == "function"

Dev.check(run, have_hook and have_read and have_gd,
  "this build exposes memory.hookexec / memory.readword / memory.writeword "
  .. "/ gui.gdscreenshot")
if not (have_hook and have_read and have_gd) then Dev.finish(run); return end

local R16 = function(a) return memory.readword(a) end
local R32 = function(a) return memory.readdword(a) end

local function settle(n)
  for _ = 1, (n or 10) do Dev.hold(run); emu.frameadvance() end
end

settle(16)

-- ---------------------------------------------------------------------
-- A. The map is the live layout
-- ---------------------------------------------------------------------
local slot, why = Hud.locate(R32)
Dev.check(run, slot ~= nil,
  ("the top-HUD object was found by its +0x1C signature (%s)")
  :format(slot and ("slot 0x%06X"):format(slot) or tostring(why)))
if not slot then Dev.finish(run); return end

local opcode  = R16(Hud.LIST_OPCODE)
local counter = R16(Hud.LIST_COUNT)
local entries = counter + 1
local obj_x   = R16(slot + Hud.OBJ_X)
local obj_y   = R16(slot + Hud.OBJ_Y)
log(("# HUD object 0x%06X  X=0x%04X Y=0x%04X  draw_enable=%d")
    :format(slot, obj_x, obj_y, memory.readbyte(slot + Hud.OBJ_DRAW_ENABLE)))
log(("# list 0xFF5D92: opcode=%d capacity=0x%04X counter=0x%04X -> %d entries")
    :format(opcode, R16(Hud.LIST_CAPACITY), counter, entries))

Dev.check(run, opcode == Hud.PROGRAM_OPCODE,
  ("the list header is the HUD sprite program (opcode %d, expected %d) [ROM 0x0891E8]")
  :format(opcode, Hud.PROGRAM_OPCODE))
Dev.check(run, entries >= Hud.modelled_entries(),
  ("the list holds at least the %d entries the map accounts for (it holds %d) "
   .. "[ROM 0x089370 sets 0x0B, each 0x0893FA adds 9]")
  :format(Hud.modelled_entries(), entries))

-- The twelve persistent entries against the ROM they were copied from. The
-- name plates carry a per-character tile so only their FIXED words are
-- compared; the ten-entry block is compared whole. A mismatch here means the
-- decode is wrong, and it is much cheaper to learn that now than from a
-- picture.
local ROM_BLOCK = {
  -- tile, attr, Xoff, Yoff -- dump_data(0x089834), the DATA view, because the
  -- block is read through an address register rather than PC-relative.
  { 0x0490, 0x0520, 0xFFA0, 0xFFF0 }, { 0x04A0, 0x0320, 0xFFC0, 0x0000 },
  { 0x04B0, 0x0220, 0xFFD0, 0x0010 }, { 0x0490, 0x0500, 0x0000, 0xFFF0 },
  { 0x04A0, 0x0300, 0x0000, 0x0000 }, { 0x04B0, 0x0200, 0x0000, 0x0010 },
  { 0x0610, 0x0A00, 0xFF38, 0xFFF5 }, { 0x0698, 0x0700, 0xFF38, 0xFFE5 },
  { 0x0610, 0x0A20, 0x0018, 0xFFF5 }, { 0x0698, 0x0720, 0x0048, 0xFFE5 },
}
local block_bad = nil
for i = 1, #ROM_BLOCK do
  local base = Hud.ENTRY_BASE + 0x10 + (i - 1) * Hud.ENTRY_BYTES
  for w = 0, 3 do
    local got, wantv = R16(base + w * 2), ROM_BLOCK[i][w + 1]
    if got ~= wantv and not block_bad then
      block_bad = ("entry %d word %d: RAM 0x%04X, ROM 0x%04X (at 0x%06X)")
        :format(i - 1, w, got, wantv, base + w * 2)
    end
  end
end
Dev.check(run, block_bad == nil,
  ("the persistent entries match the ROM block at 0x089834 (%s)")
  :format(block_bad or "all 10 entries, 40 words"))

-- The two name plates: attribute and offsets are constants at 0x0893A0 /
-- 0x0893BA; only the tile varies with CHAR_ID.
local n1 = Hud.ENTRY_BASE + 0x00
local n2 = Hud.ENTRY_BASE + 0x08
local plates_ok = R16(n1 + Hud.WORD_ATTR) == 0x112A
  and R16(n1 + Hud.WORD_XOFF) == 0xFFC8 and R16(n1 + Hud.WORD_YOFF) == 0xFFF8
  and R16(n2 + Hud.WORD_ATTR) == 0x1110
  and R16(n2 + Hud.WORD_XOFF) == 0x0018 and R16(n2 + Hud.WORD_YOFF) == 0xFFF8
Dev.check(run, plates_ok,
  ("the name plates carry their ROM constants (P1 attr 0x%04X X 0x%04X, "
   .. "P2 attr 0x%04X X 0x%04X) [ROM 0x0893A0 / 0x0893BA]")
  :format(R16(n1 + Hud.WORD_ATTR), R16(n1 + Hud.WORD_XOFF),
          R16(n2 + Hud.WORD_ATTR), R16(n2 + Hud.WORD_XOFF)))

-- ---------------------------------------------------------------------
-- B. NON-VACUITY -- every element is actually drawn, before we hide anything
-- ---------------------------------------------------------------------
-- Every modelled entry must sit in ONE HUD strip. The absolute mapping from
-- this value to a scanline is [OPEN] -- the CPS2 global sprite Y offset sits
-- between them -- so the check is that they CLUSTER, which needs no mapping
-- and is what a wrong offset breaks: an entry that belongs to something else
-- lands somewhere else.
local ys, lo, hi = {}, nil, nil
for i = 1, #Hud.ELEMENTS do
  local e = Hud.ELEMENTS[i]
  for n = 0, e.entries - 1 do
    local sy = Hud.screen_y(R16(Hud.entry_word_address(e, n, Hud.WORD_YOFF)), obj_y)
    local sx = Hud.screen_x(R16(Hud.entry_word_address(e, n, Hud.WORD_XOFF)), obj_x)
    ys[#ys + 1] = ("%s[%d] y=%d x=%d"):format(e.kind, n, sy, sx)
    lo = (lo == nil or sy < lo) and sy or lo
    hi = (hi == nil or sy > hi) and sy or hi
  end
end
log("# entry positions: " .. table.concat(ys, " "))
Dev.check(run, lo and hi and (hi - lo) <= Hud.STRIP_SPAN,
  ("NON-VACUITY: all %d modelled entries lie in one HUD strip BEFORE we hide "
   .. "anything -- screen y %s..%s, span %s, budget %d. An element that was "
   .. "never drawn passes an 'it is hidden' test by saying nothing, and a "
   .. "wrong offset is exactly what a stray Y looks like")
  :format(Hud.modelled_entries(), tostring(lo), tostring(hi),
          tostring(hi and lo and hi - lo), Hud.STRIP_SPAN))

-- The gauges must respond to health. A gauge whose tiles never move is not a
-- gauge, and would mean the +0x60 / +0xA8 offsets point at something static.
local function gauge_tiles(kind)
  local e, out = Hud.element(kind), {}
  for n = 0, e.entries - 1 do
    out[#out + 1] = R16(Hud.entry_word_address(e, n, Hud.WORD_TILE))
  end
  return table.concat(out, ",")
end
local P1_HEALTH = 0xFF8400 + 0x052   -- RED_LIFE, the word 0x0893FA reads
local before_tiles = gauge_tiles("p1_gauge")
local before_hp = memory.readword(P1_HEALTH)
memory.writeword(P1_HEALTH, math.max(0, before_hp - 0x40))
settle(6)
local after_tiles = gauge_tiles("p1_gauge")
memory.writeword(P1_HEALTH, before_hp)
settle(6)
log(("# P1 gauge tiles at hp 0x%04X: %s"):format(before_hp, before_tiles))
log(("# P1 gauge tiles at hp 0x%04X: %s"):format(before_hp - 0x40, after_tiles))
Dev.check(run, before_tiles ~= after_tiles,
  "the P1 gauge entries track health -- dropping RED_LIFE by 0x40 changed the "
  .. "nine tiles, so +0x60 really is the gauge and not something static")

-- ---------------------------------------------------------------------
-- The mid-frame write
-- ---------------------------------------------------------------------
-- The natural X and Y of every entry, taken BEFORE anything is hooked. The
-- restore check at the end compares against this, so it has to be the
-- untouched state -- taking it after the first hide would make that check
-- compare the parked values with themselves and pass unconditionally.
local snapshot = {}
for i = 1, #Hud.ELEMENTS do
  local e = Hud.ELEMENTS[i]
  snapshot[e.kind] = {}
  for n = 0, e.entries - 1 do
    snapshot[e.kind][n + 1] = {
      x = R16(Hud.entry_word_address(e, n, Hud.WORD_XOFF)),
      y = R16(Hud.entry_word_address(e, n, Hud.WORD_YOFF)),
    }
  end
end

local hidden = {}          -- kind -> true
local fired = 0
local removers = {}

-- `held` keeps the natural Y words so the write is idempotent: the twelve
-- persistent entries are not rebuilt between frames, so a plan computed from
-- the LIVE value would shift them another 0x200 every frame.
local held = {}
local function apply()
  fired = fired + 1
  local p = Hud.plan(R16, R32, hidden, held)
  if not p.ok then return end
  for i = 1, #Hud.ELEMENTS do
    local e = Hud.ELEMENTS[i]
    if hidden[e.kind] then
      if not held[e.kind] then held[e.kind] = Hud.snapshot_element(R16, e) end
    elseif held[e.kind] then
      local back = Hud.restore_writes(e, held[e.kind])
      if back then
        for j = 1, #back do memory.writeword(back[j].address, back[j].value) end
      end
      held[e.kind] = nil
    end
  end
  for i = 1, #p.writes do
    memory.writeword(p.writes[i].address, p.writes[i].value)
  end
end

for i = 1, #Hud.HOOK_SITES do
  local rm = memory.hookexec(Hud.HOOK_SITES[i], 2, apply)
  if type(rm) == "function" then removers[#removers + 1] = rm end
end

hidden.p1_gauge = true
settle(20)
log(("# hook fired %d times over 20 frames at 0x%06X / 0x%06X")
    :format(fired, Hud.HOOK_SITES[1], Hud.HOOK_SITES[2]))
Dev.check(run, fired > 0,
  ("the hook fired (%d times in 20 frames) -- ZERO means the site is not "
   .. "executed on this path and every number below measures nothing")
  :format(fired))

-- ---------------------------------------------------------------------
-- C. Hiding one moves only its own pixels
-- ---------------------------------------------------------------------
local HEADER = 11
local function parse(gd)
  if type(gd) ~= "string" or #gd < HEADER then return nil end
  local b = { gd:byte(1, HEADER) }
  return b[3] * 256 + b[4], b[5] * 256 + b[6]
end
local function rgb_at(gd, w, x, y)
  local off = HEADER + ((y * w) + x) * 4 + 1
  return gd:byte(off + 1, off + 3)
end

local grabbed = nil
gui.register(function() if grabbed == false then grabbed = gui.gdscreenshot() end end)
local function grab()
  grabbed = false
  for _ = 1, 40 do
    Dev.hold(run); emu.frameadvance()
    if type(grabbed) == "string" then return grabbed end
  end
  return nil
end

-- The screen rectangle an element occupies, from ITS OWN entries rather than
-- from a constant: a hardcoded band is how a "the bar changed" reading ends
-- up including the surround, which is the mistake investigate_sprite_bands
-- records making with a fighter band wide enough to swallow the meters.
local function rect_of(kind, snapshot)
  local e = Hud.element(kind)
  local x0, x1, y0, y1
  for n = 0, e.entries - 1 do
    local sx = Hud.screen_x(snapshot[kind][n + 1].x, obj_x)
    local sy = Hud.screen_y(snapshot[kind][n + 1].y, obj_y)
    x0 = (x0 == nil or sx < x0) and sx or x0
    x1 = (x1 == nil or sx > x1) and sx or x1
    y0 = (y0 == nil or sy < y0) and sy or y0
    y1 = (y1 == nil or sy > y1) and sy or y1
  end
  -- One 16x16 tile beyond the last piece's origin.
  return x0, x1 + 16, y0, y1 + 16
end

local function differing(a, b, w, h, x0, x1, y0, y1)
  local diff, total = 0, 0
  for y = math.max(0, y0), math.min(h - 1, y1) do
    for x = math.max(0, x0), math.min(w - 1, x1) do
      local r1, g1, b1 = rgb_at(a, w, x, y)
      local r2, g2, b2 = rgb_at(b, w, x, y)
      total = total + 1
      if r1 ~= r2 or g1 ~= g2 or b1 ~= b2 then diff = diff + 1 end
    end
  end
  return diff, total
end

if HOLD then
  -- Long enough to photograph, one element at a time. Every hold announces
  -- itself so a capture can be matched to a row after the fact.
  for i = 1, #Hud.ELEMENTS do
    local e = Hud.ELEMENTS[i]
    hidden = { [e.kind] = true }
    log(("# HOLDING %s (%s) -- %d entries at +0x%02X")
        :format(e.kind, e.label, e.entries, e.offset))
    settle(240)
  end
  hidden = {}
  settle(30)
else
  hidden = {}
  settle(10)
  local shown = grab()
  hidden = { p1_gauge = true }
  settle(10)
  local bar_hidden = grab()
  hidden = {}
  settle(10)

  local w, h = parse(shown)
  local w2, h2 = parse(bar_hidden)
  Dev.check(run, w and w2 and w == w2 and h == h2 and w > 0,
    ("two frames grabbed at the same size (%sx%s vs %sx%s)")
    :format(tostring(w), tostring(h), tostring(w2), tostring(h2)))

  if w and w2 and w == w2 and h == h2 then
    local gx0, gx1, gy0, gy1 = rect_of("p1_gauge", snapshot)
    local sx0, sx1, sy0, sy1 = rect_of("p1_frame", snapshot)
    log(("# P1 gauge rect    x %d..%d  y %d..%d"):format(gx0, gx1, gy0, gy1))
    log(("# P1 surround rect x %d..%d  y %d..%d"):format(sx0, sx1, sy0, sy1))

    local gd_, gt = differing(shown, bar_hidden, w, h, gx0, gx1, gy0, gy1)
    local sd, st = differing(shown, bar_hidden, w, h, sx0, sx1, sy0, sy1)
    local gp = 100.0 * gd_ / math.max(1, gt)
    local sp = 100.0 * sd / math.max(1, st)
    log(("# P1 gauge rect: %d of %d sampled pixels changed (%.1f%%)")
        :format(gd_, gt, gp))
    log(("# P1 surround rect: %d of %d sampled pixels changed (%.1f%%)")
        :format(sd, st, sp))

    Dev.check(run, gp >= 20.0,
      ("hiding the P1 life bar changed its own rectangle by %.1f%% (need >= 20%%)")
      :format(gp))
    Dev.check(run, sp <= 2.0,
      ("...and left the P1 surround's rectangle alone: %.1f%% changed "
       .. "(need <= 2%%)"):format(sp))

    if gp >= 20.0 and sp <= 2.0 then
      log("VERDICT: the life bar hides WITHOUT its surround")
    else
      log("VERDICT: the life bar and its surround move TOGETHER -- the "
          .. "offsets in scripts/state/hud-elements.lua are wrong")
    end
  end
end

-- ---------------------------------------------------------------------
-- Put it back, and prove it went back
-- ---------------------------------------------------------------------
hidden = {}
for i = 1, #removers do removers[i]() end
settle(20)

local still_hidden = {}
for i = 1, #Hud.ELEMENTS do
  local e = Hud.ELEMENTS[i]
  for n = 0, e.entries - 1 do
    local a = Hud.entry_word_address(e, n, Hud.WORD_YOFF)
    if R16(a) ~= snapshot[e.kind][n + 1].y then
      still_hidden[#still_hidden + 1] =
        ("%s[%d] is 0x%04X, was 0x%04X"):format(e.kind, n, R16(a), snapshot[e.kind][n + 1].y)
    end
  end
end
Dev.check(run, #still_hidden == 0,
  ("every entry is back to the Y the game wrote, after the hooks came off "
   .. "(%s). The gauges repair themselves; the twelve persistent entries do "
   .. "NOT -- 0x089370 early-outs unless a CHAR_ID changed -- so this is the "
   .. "check that nobody is stranded with a hidden name plate")
  :format(#still_hidden == 0 and "all 30 entries" or table.concat(still_hidden, "; ")))

Dev.finish(run)
