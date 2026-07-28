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
local Candidates    = require 'scripts.state.anim-candidates'
local MemoryMap     = require 'scripts.state.memory-map'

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

--[[ RAW RUNS -- mostly ordinary character data, and now labelled as such.

  The ROM holds 93 anim_table-shaped runs, of which 79 are not a main
  anim_table. This used to call those "unowned" and present them as the
  cutting-room floor. That was wrong, and misleadingly so: a reader went
  hunting for cut content in Bulleta's hurt animations.

  The character data tables settle it. 0xBCE7A and its four siblings --
  Attacks, Hurt, Throw, Projectile -- state which character owns each table,
  so ownership is read, not inferred from adjacency:

    45  are the exact base of some character's secondary table
    29  sit inside one character's table data
     5  belong to no character at all

  They are spread across all sixteen characters, so a raw browse can surface a
  sprite from any of them. Only the last five are a real lead, and they are
  what orphans() returns -- 0x2776CA, 0x27775A, and the 0x2836C0 cluster, all
  well past Jedah.

  Dark Gallon and Oboro still have CHAR_IDs and graphics-bank rows but no
  annotated table, and PalMod lists Anita and Phobos as unused units, so
  unattributed content is still plausible -- there is just far less of it here
  than the old count implied.
]]
local UNOWNED = Candidates.unowned()
-- Counted once: it is a property of the generated table, not of the frame.
local ORPHANS = #Candidates.orphans()
table.sort(UNOWNED, function(a, b) return a.addr < b.addr end)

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

--[[ PALETTE. Everything drew with bank 0, which is not any character's.

  pal is the 5-bit object palette bank (w3 & 0x1F). It is clean per character
  within a match -- Demitri 0x0A, Morrigan 0x10 -- but it is not a stable
  global id, so it cannot be looked up from the character. Hardcoding 0 meant
  every sprite rendered in whatever bank 0 happens to hold.

  Default 1 rather than 0, and steppable, because the right bank is something
  you recognise on sight and cannot compute. When the browsed character is the
  LIVE one, `use live` reads the bank actually in use off the objects on
  screen, which is the only way to get it exactly right.
]]
local ui = {
  ci = 1, index = 0, frame = 1,
  name = "", cat = 1, status = "", pal = 1, pal_live = false,
}
local tags = JsonFile.read_object_from_json_file(TAGS_PATH) or { by_index = {} }
tags.by_index = tags.by_index or {}

local reader = RomAnim.live_reader()

local function current()
  if ui.raw then
    -- Browsing an unowned run. There is no character, so no CHAR_ID and no
    -- page of its own: fall back to whichever page the live player is using,
    -- and say so, rather than refusing to draw anything at all.
    local r = UNOWNED[ui.ri]
    if not r then return "?", nil, nil end
    local addr = RomAnim.length(reader, r.addr) and nil
    -- The run holds OFFSETS; resolve the selected index the same way
    -- AnimIndex does, from the table's own base.
    local ok, off = pcall(reader.u16, r.addr + ui.index * 2)
    addr = (ok and off and off > 0) and (r.addr + off) or nil
    --[[ THE PAGE FOR A RAW RUN, which is not the live player's.

      This used the LIVE player's bank, which was right only by coincidence:
      browsing Bulleta's Hurt table while Demitri is live renders correctly
      because they share page 0x30000. Two thirds of these runs belong to
      characters on a different page, and a wrong page draws real art from
      the wrong 64K -- a plausible sprite, not an obvious failure.

      The owner is now a FACT rather than a guess. The character data tables
      at 0xBCE7A and its siblings say which character each run belongs to, so
      `table_char` (an exact table base) and `inside_char` (inside that
      character's data) beat proximity outright. `nearest` remains only as a
      last resort for the five runs that belong to nobody.
    ]]
    local page
    local code = r.table_char or r.inside_char or r.nearest
    if ui.page_override then
      page = ui.page_override
    else
      local id = CHAR_ID_BY_CODE[code]
      page = id and GfxBanks.page_for(id) or nil
      if not page then
        local okb, bank = pcall(memory.readword, MemoryMap.P1_BASE + 0x18)
        if okb then page = SpriteExplorer.page_from_struct(bank) end
      end
    end
    local what
    if r.table_char then
      what = ("%s %s"):format(r.table_char, r.table_kind)
    elseif r.inside_char then
      what = ("in %s %s"):format(r.inside_char, r.inside_kind)
    else
      what = "unattributed"
    end
    return ("raw 0x%06X (%s)"):format(r.addr, what), addr, page
  end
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
  local changed0
  changed0, ui.raw = imgui.Checkbox("raw / unowned tables", ui.raw or false)
  if ui.raw then
    if imgui.Button and imgui.Button("< run") then
      ui.ri = ((ui.ri or 1) - 2) % #UNOWNED + 1; ui.index, ui.frame = 0, 1
    end
    imgui.SameLine()
    if imgui.Button and imgui.Button("run >") then
      ui.ri = ((ui.ri or 1)) % #UNOWNED + 1; ui.index, ui.frame = 0, 1
    end
    -- Page stepper, since the nearest character is only a guess at ownership.
    if imgui.Button and imgui.Button("page >") then
      local order = { [0] = 0x10000, [0x10000] = 0x20000,
                      [0x20000] = 0x30000, [0x30000] = false }
      local cur = ui.page_override
      if cur == nil then ui.page_override = 0
      else ui.page_override = order[cur] end
      if ui.page_override == false then ui.page_override = nil end
    end
    imgui.SameLine()
    imgui.TextColored(150, 155, 160, 255,
      ui.page_override and ("page forced 0x%05X"):format(ui.page_override)
                        or "page from nearest char")

    local r = UNOWNED[ui.ri or 1]
    imgui.SameLine()
    if r then
      --[[ "Unowned" means NOT A MAIN anim_table -- not unclaimed content.

        A character has several tables and only the main one is called
        <XX>_anim_table. 0x114366 is annotated `Hurt` and holds Bulleta's hurt
        animations: real, owned, and simply not the table the index tracks.
        Reading that as cut content sends you looking for ghosts in a
        labelled table, so the label is shown when there is one.
      ]]
      --[[ Three tiers, and they are now about OWNERSHIP rather than labels.

        The old tiers keyed off the Ghidra annotation and the distance to the
        nearest character, both of which are weaker than what the character
        data tables state outright. Distance in particular said nothing: the
        five genuinely unattributed runs are found by having no owner, not by
        being far from one.
      ]]
      if r.table_char then
        imgui.TextColored(143, 227, 136, 255,
          ("run %d/%d  0x%06X  %d entries  -- %s's %s table (owned)")
            :format(ui.ri or 1, #UNOWNED, r.addr, r.entries,
                    r.table_char, r.table_kind))
      elseif r.inside_char then
        imgui.TextColored(150, 155, 160, 255,
          ("run %d/%d  0x%06X  %d entries  -- inside %s's %s data")
            :format(ui.ri or 1, #UNOWNED, r.addr, r.entries,
                    r.inside_char, r.inside_kind))
      else
        imgui.TextColored(255, 200, 87, 255,
          ("run %d/%d  0x%06X  %d entries  -- NO OWNER: one of only %d real leads")
            :format(ui.ri or 1, #UNOWNED, r.addr, r.entries,
                    ORPHANS))
      end
    end
  end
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

  local count = ui.raw and ((UNOWNED[ui.ri or 1] or {}).entries or 0)
                       or ((AnimIndex.BY_CHAR[ch] or {}).count or 0)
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
  -- ---- palette ----
  if imgui.Button and imgui.Button("< pal") then ui.pal = (ui.pal - 1) % 32 end
  imgui.SameLine()
  if imgui.Button and imgui.Button("pal >") then ui.pal = (ui.pal + 1) % 32 end
  imgui.SameLine()
  local pc
  pc, ui.pal_live = imgui.Checkbox("use live", ui.pal_live or false)
  imgui.SameLine()
  imgui.TextColored(220, 220, 220, 255, ("palette %d (0x%02X)"):format(ui.pal, ui.pal))

  if ui.pal_live and page then
    -- Read the bank off the objects actually on screen for this frame's
    -- tiles. Only correct when the browsed character is the live one; the
    -- resolver returns nil rather than guessing when nothing matches.
    local objs = {}
    if objtap and objtap.count then
      for i = 0, (objtap.count() or 0) - 1 do
        local o = objtap.get(i); if o then objs[#objs + 1] = o end
      end
    end
    local live_pal = SpriteExplorer.pal_for(f.tiles, page, objs)
    if live_pal then ui.pal = live_pal end
  end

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

    --[[ THE RECTANGLES, resolved only when they can honestly be resolved.

      A box id becomes a rectangle through a table the PLAYER STRUCT points
      at: player+0x8C for attack, +0x80/0x84/0x88 vulnerability, +0x90
      pushbox, with box = table + (id << shift) and the box itself four
      signed words (centre x, centre y, radius x, radius y).

      Those pointers are live per-character state. Resolving a BROWSED
      character's id through the LIVE character's table would produce a
      confident, wrong rectangle -- so it only resolves when the two match,
      and says which character the tables belong to either way.

      Boxes are CENTRE + RADII, so the drawn extent is twice the radius.
      Reading a radius as a width is an easy and silent mistake.
    ]]
    local live_id = nil
    local okc, cid = pcall(memory.readbyte, MemoryMap.P1_BASE + 0x382)
    if okc then live_id = cid end
    local browsing_id = CHAR_ID_BY_CODE[ch]
    if not ui.raw and live_id and browsing_id and live_id == browsing_id then
      local CHAIN = {
        { name = "attack",   off = 0x8C, id = f.attack_id, shift = 5 },
        { name = "vuln 1",   off = 0x80, id = f.vuln_id,   shift = 3 },
        { name = "vuln 2",   off = 0x84, id = f.vuln_id,   shift = 3 },
        { name = "vuln 3",   off = 0x88, id = f.vuln_id,   shift = 3 },
        { name = "pushbox",  off = 0x90, id = f.vuln_id,   shift = 3 },
      }
      for _, c in ipairs(CHAIN) do
        local okt, tbl = pcall(memory.readdword, MemoryMap.P1_BASE + c.off)
        if okt and tbl and tbl ~= 0 and (c.id or 0) > 0 then
          local box = tbl + c.id * (2 ^ c.shift)
          local vals = {}
          for k = 0, 3 do
            local okv, v = pcall(memory.readwordsigned, box + k * 2)
            vals[k + 1] = okv and v or 0
          end
          imgui.TextColored(255, 200, 87, 255,
            ("  %-8s id %-3d @0x%06X  centre %d,%d  radii %d,%d  -> %dx%d px")
              :format(c.name, c.id, box, vals[1], vals[2], vals[3], vals[4],
                      vals[3] * 2, vals[4] * 2))
        end
      end
    else
      imgui.TextColored(150, 155, 160, 255,
        ("  rectangles need the LIVE character to match (live 0x%02X, browsing %s)")
          :format(live_id or 0, browsing_id and ("0x%02X"):format(browsing_id) or "raw"))
    end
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
        SpriteExplorer.composite(f, page, ui.pal or 1, pos)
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
