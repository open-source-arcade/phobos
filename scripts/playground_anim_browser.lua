--[[
  PLAYGROUND: browse and TAG every animation in the game.

      lemalta --lua playground_anim_browser training

  This is not a monitor. The sprite explorer shows what the game is doing
  right now, which means you can only study an animation by performing it --
  and you cannot perform another character's at all.

  Everything needed to render an animation is now decoded, so this browses
  instead: pick a character, pick an animation index, step the frames. The
  game does not have to be in that state, or even have that character on
  screen. Q-Bee's index 7 is one click away while Demitri stands idle.

  WHAT MAKES THAT POSSIBLE
    anim-index.lua   every character's animation addresses, by index. The
                     index is stable across the roster, so a name learned on
                     Demitri applies to the same index on all fifteen.
    gfx-banks.lua    every character's tile page, from the CHAR_ID table --
                     so tiles resolve without the character being drawn.
    rom-anim.lua     walks frames out of the mapped program ROM at runtime,
                     so no per-character database has to be generated first.

  TAGGING. The point of browsing is to name things. A tag is (character,
  index) -> name + category, written to scripts/anim-tags.json. Tags are
  recorded against the INDEX, so tagging Demitri's 4 as "walk backward"
  proposes it for every character -- which is the leverage, and also the
  risk, so a tag records who it was observed on and stays TENTATIVE until
  seen on a second character.

  CONTROLS: character/index/frame steppers, and a name field with category
  buttons. Nothing here drives the game or writes to its memory.
]]

local AnimIndex     = require 'scripts.state.anim-index'
local GfxBanks      = require 'scripts.state.gfx-banks'
local RomAnim       = require 'scripts.dev.rom-anim'
local SpriteExplorer = require 'scripts.dev.sprite-explorer'
local JsonFile      = require 'scripts.utilities.json'
local Evidence      = require 'scripts.state.evidence'

local TAGS_PATH = "scripts/anim-tags.json"

-- Categories from vsav-knowledge's own sprite vocabulary, so tags land in a
-- shape that catalog already understands rather than inventing a parallel one.
local CATEGORIES = {
  "idle", "walk", "crouch", "jump", "guard", "attack", "throw",
  "special", "hit_stun", "ko", "effect", "unknown",
}

local CHARS = {}
for ch in pairs(AnimIndex.BY_CHAR) do CHARS[#CHARS + 1] = ch end
table.sort(CHARS)

-- CHAR_ID per code, so the tile page can be looked up. Derived from the
-- gfx-bank table's own names rather than hardcoded a second time.
local CHAR_ID_BY_CODE = {}
do
  local code = {
    Bulleta = "BU", Demitri = "DE", Gallon = "GA", Victor = "VI",
    Zabel = "ZA", Morrigan = "MO", Anakaris = "AN", Felicia = "FE",
    Bishamon = "BI", Aulbath = "AU", Sasquatch = "SA", ["Q-Bee"] = "QB",
    ["Lei-Lei"] = "LE", Lilith = "LI", Jedah = "JE",
  }
  for id, e in pairs(GfxBanks.BY_CHAR_ID) do
    local c = code[e.name]
    if c then CHAR_ID_BY_CODE[c] = id end
  end

  --[[ HZ has an anim_table but no CHAR_ID of its own.

    Hyper Zabel is a boss variant: the annotations give it HZ_anim_table, but
    the graphics-bank table is indexed by CHAR_ID and has no Hyper Zabel
    entry. Left unmapped it resolves to NO PAGE, and the browser then refuses
    to draw every one of its animations -- which looks exactly like the data
    being broken rather than a missing row in a lookup.

    Falls back to Zabel's page. That is an ASSUMPTION, not a measurement: a
    variant almost certainly draws from the same tile page as the character
    it is a variant of, but nothing here has confirmed it. If HZ renders as
    another character's sprites, this is the line that is wrong.
  ]]
  if not CHAR_ID_BY_CODE["HZ"] and CHAR_ID_BY_CODE["ZA"] then
    CHAR_ID_BY_CODE["HZ"] = CHAR_ID_BY_CODE["ZA"]
  end
end

local ui = {
  ci = 1, index = 0, frame = 1,
  name = "", cat = 1, status = "",
}
local tags = JsonFile.read_object_from_json_file(TAGS_PATH) or { by_index = {} }
tags.by_index = tags.by_index or {}

local reader = RomAnim.live_reader()

local function current()
  local ch = CHARS[ui.ci]
  local addr = AnimIndex.addr_for(ch, ui.index)
  local id = CHAR_ID_BY_CODE[ch]
  local page = id and GfxBanks.page_for(id) or nil
  return ch, addr, page
end

local function tag_key(ch, index) return ("%s:%d"):format(ch, index) end

local function save_tag(ch, index, name, cat)
  local k = tostring(index)
  local e = tags.by_index[k]
  if not e then
    e = { name = name, category = cat, seen_on = {}, ev = Evidence.new() }
    tags.by_index[k] = e
  end
  -- A tag is proposed for the INDEX, but recorded against the character it
  -- was actually seen on. Observing the same index on a second character is
  -- what promotes it -- one sighting is that character's label, not the id's.
  local already = false
  for _, c in ipairs(e.seen_on) do if c == ch then already = true end end
  if not already then
    e.seen_on[#e.seen_on + 1] = ch
    e.ev = Evidence.observe(e.ev or Evidence.new())
  end
  if name ~= "" then e.name = name end
  e.category = cat
  local ok = JsonFile.write_object_to_json_file(tags, TAGS_PATH)
  ui.status = ok and ("saved " .. tag_key(ch, index)) or "SAVE FAILED"
end

imgui.register(function()
  local ch, addr, page = current()

  -- ---- selectors ----
  if imgui.Button and imgui.Button("< char") then
    ui.ci = ((ui.ci - 2) % #CHARS) + 1; ui.frame = 1
  end
  imgui.SameLine()
  if imgui.Button and imgui.Button("char >") then
    ui.ci = (ui.ci % #CHARS) + 1; ui.frame = 1
  end
  imgui.SameLine()
  imgui.TextColored(220, 220, 220, 255,
    ("%s   page %s"):format(ch, page and ("0x%05X"):format(page) or "?"))

  local count = (AnimIndex.BY_CHAR[ch] or {}).count or 0
  if imgui.Button and imgui.Button("< anim") then
    ui.index = (ui.index - 1) % count; ui.frame = 1
  end
  imgui.SameLine()
  if imgui.Button and imgui.Button("anim >") then
    ui.index = (ui.index + 1) % count; ui.frame = 1
  end
  imgui.SameLine()
  imgui.TextColored(220, 220, 220, 255,
    ("index %d / %d    addr %s"):format(ui.index, count - 1,
      addr and ("0x%06X"):format(addr) or "-"))

  if not addr then
    imgui.TextColored(255, 107, 107, 255, "no animation at this index")
    return
  end

  local len, capped = RomAnim.length(reader, addr)
  if ui.frame > math.max(len, 1) then ui.frame = 1 end
  if imgui.Button and imgui.Button("< frame") then
    ui.frame = ((ui.frame - 2) % math.max(len, 1)) + 1
  end
  imgui.SameLine()
  if imgui.Button and imgui.Button("frame >") then
    ui.frame = (ui.frame % math.max(len, 1)) + 1
  end
  imgui.SameLine()
  imgui.TextColored(220, 220, 220, 255,
    ("frame %d / %d%s"):format(ui.frame, len, capped and " (capped)" or ""))

  -- ---- the sprite ----
  local f = RomAnim.frame(reader, addr, ui.frame)
  if not f then
    imgui.TextColored(255, 107, 107, 255,
      "frame did not decode -- the index may not be an animation")
    return
  end
  if f.empty then
    imgui.TextColored(150, 155, 160, 255, "this frame draws nothing (0 pieces)")
  end

  imgui.TextColored(150, 155, 160, 255,
    ("sprite-list 0x%06X   %d piece(s)"):format(f.list or 0, #f.tiles))

  --[[ HITBOX OVERLAY -- a toggle, because it is a different question.

    The frame record carries the box ids: +0x0A is the attack box (the same
    offset cps2-hitboxes reads from player+0x0A), +0x09 appears to be a
    vulnerability id. They are 00/01 on every movement frame and vary only on
    attacks, which is what identifies them.

    Shown as data rather than drawn geometry: resolving an id to a rectangle
    needs the box TABLES, which are reached through player+0x8C/0x80/0x84/
    0x88/0x90 and are per-character live state. The browser reads ROM and has
    no player, so it can honestly report WHICH box a frame uses and not yet
    where that box is. Drawing an unresolved id as a guessed rectangle would
    be worse than not drawing it.
  ]]
  local changed
  changed, ui.show_boxes = imgui.Checkbox("hitbox data", ui.show_boxes or false)
  if ui.show_boxes then
    local atk = f.attack_id or 0
    local c = atk > 0 and { 255, 107, 107 } or { 150, 155, 160 }
    imgui.TextColored(c[1], c[2], c[3], 255,
      ("attack id %d   vuln id %d   state 0x%02X%s"):format(
        atk, f.vuln_id or 0, f.state_flag or 0,
        atk > 0 and "   <- ACTIVE" or ""))

    -- The whole animation's active window, which is the useful view: it is
    -- startup / active / recovery without performing the move.
    local strip = {}
    for i = 1, math.min(len, RomAnim.MAX_FRAMES) do
      local ff = RomAnim.frame(reader, addr, i)
      strip[#strip + 1] = (ff and (ff.attack_id or 0) > 0) and "#" or "."
      if i == ui.frame then strip[#strip] = "[" .. strip[#strip] .. "]" end
    end
    imgui.TextColored(220, 220, 220, 255, "frames: " .. table.concat(strip))
  end

  --[[ WHY IT DID NOT DRAW, when it does not.

    A blank panel is the least useful failure: "Anakaris did not load" could
    be a missing page, a frame that would not decode, a refused composite or
    an absent binding, and they need different fixes. Each is now named.
  ]]
  if not SpriteExplorer.can_draw_tiles() then
    imgui.TextColored(255, 107, 107, 255,
      "no tilegfx/imgui.Image binding -- emulator too old to draw tiles")
  elseif not page then
    imgui.TextColored(255, 107, 107, 255,
      ("no tile page for %s -- CHAR_ID not resolved from gfx-banks"):format(ch))
  elseif #f.tiles == 0 then
    imgui.TextColored(150, 155, 160, 255, "no pieces in this frame")
  else
    -- Pin the canvas to the WHOLE animation's extent so every frame renders
    -- at one scale. Measured once per (character, index) and cached.
    local key = ("%s:%d"):format(ch, ui.index)
    if ui.extent_key ~= key then
      local mw, mh = 0, 0
      for i = 1, math.min(len, RomAnim.MAX_FRAMES) do
        local ff = RomAnim.frame(reader, addr, i)
        local pp = ff and SpriteExplorer.rom_positions(ff, 0)
        if pp then
          for j, q in pairs(pp) do
            local w = ((ff.sizes[j] or 0) % 16 + 1) * 16
            local h = (math.floor((ff.sizes[j] or 0) / 16) % 16 + 1) * 16
            if q.dx + w > mw then mw = q.dx + w end
            if q.dy + h > mh then mh = q.dy + h end
          end
        end
      end
      ui.extent_key, ui.extent_w, ui.extent_h = key, mw, mh
    end
    SpriteExplorer.pin_canvas(ui.extent_w, ui.extent_h)

    local pos = SpriteExplorer.rom_positions(f, 0)
    if not pos then
      imgui.TextColored(255, 107, 107, 255,
        "no arrangement for this frame -- +0x06 missing or out of range")
    else
      local img, w, h, placed, total =
        SpriteExplorer.composite(f, page, ui.pal or 0, pos)
      if img then
        local dw, dh = SpriteExplorer.draw_size(w, h)
        imgui.TextColored(143, 227, 136, 255,
          ("composite %dx%d   %d/%d pieces  [ROM]"):format(w, h, placed, total))
        pcall(imgui.Image, img, dw, dh)
      else
        imgui.TextColored(255, 107, 107, 255,
          ("composite refused -- extent beyond the 512px guard, or 0 placed"))
      end
    end
  end

  -- ---- tagging ----
  imgui.Separator()
  local existing = tags.by_index[tostring(ui.index)]
  if existing then
    local lvl = existing.ev and existing.ev.level or Evidence.TENTATIVE
    local c = Evidence.colour(lvl)
    imgui.TextColored(c[1], c[2], c[3], c[4],
      ("index %d: %s [%s]  %s  seen on %s"):format(
        ui.index, existing.name or "?", existing.category or "?",
        Evidence.name(lvl), table.concat(existing.seen_on or {}, ",")))
  else
    imgui.TextColored(150, 155, 160, 255,
      ("index %d is untagged"):format(ui.index))
  end

  if imgui.InputText then
    local changed
    changed, ui.name = imgui.InputText("name", ui.name or "", 64)
  end
  for i, cat in ipairs(CATEGORIES) do
    if imgui.Button and imgui.Button(cat) then
      ui.cat = i
      save_tag(ch, ui.index, ui.name or "", cat)
    end
    if i % 4 ~= 0 and i < #CATEGORIES then imgui.SameLine() end
  end
  if ui.status ~= "" then
    imgui.TextColored(150, 155, 160, 255, ui.status)
  end
end)

print(("[anim-browser] %d characters, tags at %s"):format(#CHARS, TAGS_PATH))
require('scripts.app').run()
