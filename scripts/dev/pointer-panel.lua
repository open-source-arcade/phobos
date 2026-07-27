--[[
  ImGui panel for walking the hitbox pointer chain live.

  The chain (as cps2-hitboxes.lua navigates it):

      player + 0x1C   animation pointer
      player + 0x8C   attack box table      id @ +0x0A, << 5
      player + 0x80   vulnerability table   id @ +0x94, << 3
      player + 0x84   vulnerability table   id @ +0x95, << 3
      player + 0x88   vulnerability table   id @ +0x96, << 3
      player + 0x90   pushbox table         id @ +0x97, << 3

      box address = table + (id << shift)
      box = { val_x @0, val_y @2, rad_x @4, rad_y @6 }   signed words

  Boxes are CENTRE + RADII, so the drawn box is twice the radius in each
  direction -- the panel shows both, because reading a radius as a width
  is an easy and silent mistake.

  Values that changed since the previous tick are highlighted, which is
  what makes the chain legible: you can see the id move while the table
  stays put, and watch dimensions swap as an animation advances.

  Draws only. State is passed in, so the maths stays testable and the
  panel can be exercised against the fake emulator's imgui stub.
]]

local PointerPanel = {}

local WHITE  = { 220, 220, 220, 255 }
local DIM    = { 150, 155, 160, 255 }
local HOT    = { 255, 200,  87, 255 }   -- changed this tick
local GREEN  = { 143, 227, 136, 255 }
local RED    = { 255, 107, 107, 255 }

-- The chain, as data, so adding a box type is a table entry rather than
-- more panel code.
PointerPanel.CHAIN = {
  { name = "attack",       table_off = 0x8C, id_off = 0x0A, shift = 5 },
  { name = "vulnerable 1", table_off = 0x80, id_off = 0x94, shift = 3 },
  { name = "vulnerable 2", table_off = 0x84, id_off = 0x95, shift = 3 },
  { name = "vulnerable 3", table_off = 0x88, id_off = 0x96, shift = 3 },
  { name = "pushbox",      table_off = 0x90, id_off = 0x97, shift = 3 },
}

-- Read the whole chain for one player. `mem` is an injectable reader
-- table ({byte, word, dword, wordsigned}) so this is testable without an
-- emulator.
function PointerPanel.read_chain(mem, base)
  local out = {
    base = base,
    anim_ptr = mem.dword(base + 0x1C),
    action = mem.byte(base + 0x102),
    rows = {},
  }
  for _, e in ipairs(PointerPanel.CHAIN) do
    local tbl = mem.dword(base + e.table_off)
    local id = mem.byte(base + e.id_off)
    local row = { name = e.name, table_ptr = tbl, id = id,
                  table_off = e.table_off, id_off = e.id_off, shift = e.shift }
    -- A null or all-ones table pointer means "no box of this kind right
    -- now" -- shown as such rather than dereferenced into nonsense.
    if tbl and tbl ~= 0 and tbl ~= 0xFFFFFFFF then
      local addr = tbl + id * (2 ^ e.shift)
      row.addr = addr
      row.x  = mem.wordsigned(addr)
      row.y  = mem.wordsigned(addr + 2)
      row.rx = mem.wordsigned(addr + 4)
      row.ry = mem.wordsigned(addr + 6)
    end
    out.rows[#out.rows + 1] = row
  end
  return out
end

local function col(changed) return changed and HOT or WHITE end

function PointerPanel.draw(chain, prev, ui)
  imgui.SetNextWindowSize(560, 420)
  if not imgui.Begin("Hitbox pointers") then imgui.End() return ui end

  if not chain then
    imgui.TextColored(RED[1], RED[2], RED[3], RED[4], "no data")
    imgui.End()
    return ui
  end

  local anim_changed = prev and prev.anim_ptr ~= chain.anim_ptr
  local c = col(anim_changed)
  imgui.TextColored(c[1], c[2], c[3], c[4], string.format(
    "player 0x%06X   anim_ptr 0x%08X   action 0x%02X",
    chain.base, chain.anim_ptr or 0, chain.action or 0))
  imgui.TextColored(DIM[1], DIM[2], DIM[3], DIM[4],
    "amber = changed since the previous tick")
  imgui.Separator()

  imgui.Text("kind          table        id   box addr    centre      radii     drawn size")
  for i, r in ipairs(chain.rows) do
    local p = prev and prev.rows[i]
    local id_changed = p and p.id ~= r.id
    local tbl_changed = p and p.table_ptr ~= r.table_ptr
    local cc = col(id_changed or tbl_changed)
    if r.addr then
      imgui.TextColored(cc[1], cc[2], cc[3], cc[4], string.format(
        "%-13s 0x%08X %3d  0x%08X  %5d,%-5d %4dx%-4d %4dx%d",
        r.name, r.table_ptr, r.id, r.addr, r.x, r.y, r.rx, r.ry,
        (r.rx or 0) * 2, (r.ry or 0) * 2))
    else
      imgui.TextColored(DIM[1], DIM[2], DIM[3], DIM[4], string.format(
        "%-13s 0x%08X %3d  -- no box --", r.name, r.table_ptr or 0, r.id or 0))
    end
  end

  imgui.Separator()
  -- The relationship the investigation is about: does one animation
  -- pointer imply one box id? Shown live so it can be watched rather
  -- than only reported after a run.
  if ui.anim_ids then
    local n, multi = 0, 0
    for _, ids in pairs(ui.anim_ids) do
      n = n + 1
      local c2 = 0
      for _ in pairs(ids) do c2 = c2 + 1 end
      if c2 > 1 then multi = multi + 1 end
    end
    local cc = (multi == 0) and GREEN or HOT
    imgui.TextColored(cc[1], cc[2], cc[3], cc[4], string.format(
      "%d animation pointers seen, %d with more than one attack id", n, multi))
    imgui.TextColored(DIM[1], DIM[2], DIM[3], DIM[4],
      multi == 0 and "  so far the id is a function of the animation"
                 or "  so the id is NOT determined by the animation alone")
  end

  imgui.Separator()
  if imgui.Button("Reset observations") then ui.reset_requested = true end
  imgui.SameLine()
  local _, frozen = imgui.Checkbox("Freeze", ui.frozen)
  ui.frozen = frozen
  imgui.SameLine()
  local _, p2 = imgui.Checkbox("Show P2", ui.show_p2)
  ui.show_p2 = p2

  imgui.End()
  return ui
end

return PointerPanel
