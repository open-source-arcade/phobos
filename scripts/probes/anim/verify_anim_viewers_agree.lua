--[[
  DO THE TWO ANIMATION VIEWERS SHOW THE SAME FRAME?

  There are two of them and they were built a long way apart.

    playground_sprite_explorer.lua  the LIVE one. Reads the animation cursor
      (Player.ANIM_FRAME_PTR) every tick and names it through
      scripts/state/anim-names.lua -- a database GENERATED OFFLINE from ROM by
      tools/anim_names_from_rom.py.
    playground_anim_browser.lua     the BROWSER. Picks any character and index
      and walks the frames out of the mapped program ROM at runtime through
      scripts/dev/rom-anim.lua -- no database at all.

  So the same 24-byte frame record is decoded twice, by two implementations,
  written months apart, in two languages. Nothing has ever compared them. If
  they disagree, one of the two viewers has been showing a confident wrong
  sprite and neither would say so -- the browser has no oracle and the live
  one only checks its pieces against the screen, which cannot catch a frame
  that is internally consistent and simply the wrong frame.

  THE FOUR THINGS THIS COMPARES, all on Demitri because he is the only
  character anim-names.lua covers (111 blocks, 643 frames):

    1. CONTENT.  RomAnim.frame(live ROM, addr, n) against AnimNames seq[n]:
       the sprite-list address, the tile numbers, the size bytes and the
       +0x06 arrangement. These must be byte-identical -- they are two reads
       of the same ROM.
    2. LENGTH.   How many frames the animation HAS. Three rules exist for
       this and the repo says only one of them is allowed to:
         * the annotation's block size / 24               (anim-names.lua)
         * the 0x40/0x80 terminator flag at record +0x01  (anim-block.lua,
           which CLAUDE.md's inventory names as the owner of this question)
         * "walk until +0x04 stops looking like a sprite-list pointer"
           (rom-anim.lua, which is the browser's rule and is nobody's)
    3. INDEX.    AnimIndex.addr_for("DE", i) -- what the browser's index
       stepper lands on -- must be a block BASE in anim-names.lua, never a
       byte partway into one. An index that lands mid-block means the browser
       starts a move three frames in and calls it frame 1.
    4. PAGE.     GfxBanks.page_for(char_id), which is how the browser resolves
       tiles, against SpriteExplorer.page_from_struct(player+GFX_BANK), which
       is how the live one does. Same page or the two draw different pixels.

  PLUS ONE THING NEITHER VIEWER CHECKED: where a relative path resolves.
  FBNeo chdir()s to the SCRIPT's own directory, so a bare filename lands
  beside the script -- which is why every harness `--log` is bare. Both
  playgrounds wrote their JSON to "scripts/anim-observations.json" and
  "scripts/anim-tags.json" while already running from scripts/, i.e. to
  scripts/scripts/. This probe proves the resolution rule from where it is
  standing rather than asserting it: its own filename must open bare and must
  NOT open with its directory glued on the front.

  THE PREDICTION, written before the first run, because a pass condition
  decided afterwards is not evidence -- and kept here with what it got wrong,
  because that is the part worth reading:

    * content: 0 mismatches over ~640 frames.   -> 641 of 643. The 2 are
      below, and they are the DATABASE's fault.
    * anim-block's terminator matches the annotation on essentially all 111.
      -> WRONG. It matched 91. They are not asking the same question, which
      is why the assertion is now containment. See below.
    * rom-anim's structural walk OVERRUNS on most blocks.   -> right, 77 of
      111. DE_crouch is 3 frames and it reported 60.
    * index: 0 land mid-block.   -> right.
    * page: equal.               -> right, 0x30000 both ways.

  WHAT THE FIRST RUN SETTLED [MEASURED 2026-08-07, Demitri]

  1. THE TWO VIEWERS AGREE ON CONTENT, 641 frames of 643. On the other two --
     Demon_Billion_2 (0x12FF4A) and Dash_Disappear? (0x13333C) -- the frame
     record's +0x04 reads 0x00134B08, which is two bytes INSIDE another
     animation's frame record and whose header word is 0x000A, not 0x0002.
     rom-anim.lua refuses it. The generator behind anim-names.lua has no
     header test, took the byte at +0x05 anyway, and recorded 33 pieces of
     nothing. The browser is right and the live viewer's database has two
     fabricated frames. ROM bytes: `tools/ghidra_rom.py 134b00 134b20`.

  2. THE ANNOTATION EXTENT IS NOT THE ANIMATION'S LENGTH, and neither is a
     bug. The annotator sometimes splits one terminator-bounded run into two
     labelled halves: LP_Demon_Cradle is annotated 3 frames and its run is 7,
     with 0x12EA42 labelled separately for the other 4. That is the same
     thing as the ten duplicated labels in anim-names.lua -- six of them
     (5LP, 5MP, 5HP, 5LK, 5MK, 5HK) are one animation labelled twice, back to
     back. The terminator run was >= the annotated extent on 111 of 111, so
     containment is what this asserts.

  3. rom-anim.lua NOW DELEGATES the terminator to anim-block.lua. Before it
     did, its structural walk and the terminator agreed on only 50 of 111.

  RUN IT

    lemalta test --alongside \
      --lua scripts/probes/anim/verify_anim_viewers_agree.lua \
      --log anim_viewers_agree.log --marker VIEWERS_DONE --timeout 180

    VSAV_VIEWERS_CHAR=<slug>   savestate to load (default demitri). Only
                               demitri exercises checks 1-6; any character
                               exercises the page and cwd checks.

  PASS is `SUMMARY: 10 passed, 0 failed` with, in the body:

    blocks walked 111, frames compared 643 (638 with pieces)
    content: 0 mismatch(es), 2 fabricated frame(s) refused by the header test
    length relationship: terminator >= annotation on 111, shorter/absent on 0;
                         rom-anim == terminator on 109 of 111
                         (the other 2 are the fabricated blocks, where
                          rom-anim correctly answers 0 frames and anim-block
                          still reads a flags byte)
    index: 49 checked, 15 block bases, 0 MID-BLOCK, 34 unnamed
    page: char_id 0x01  browser(gfx-banks) 0x30000  live(player+0x18) 0x30000
    cwd: bare OPENS, prefixed FAILS

  FAIL looks like: fewer than 100 blocks or 600 pieced frames, which is a
  probe measuring nothing and reads exactly like success; any content
  mismatch, which means the two viewers genuinely draw different sprites;
  `fabricated` moving off 2 in EITHER direction -- up means the database grew
  another invented frame, down means the header test stopped working; a
  terminator run shorter than its own annotation; rom-anim disagreeing with
  anim-block, which is the browser walking past the end of the move again; or
  a mid-block index, which is the browser starting a move partway through.

  Output lands beside this script as anim_viewers_agree.log.
]]

local Dev            = require 'scripts.dev.harness'
local MemoryMap      = require 'scripts.state.memory-map'
local AnimNames      = require 'scripts.state.anim-names'
local AnimIndex      = require 'scripts.state.anim-index'
local AnimBlock      = require 'scripts.state.anim-block'
local RomAnim        = require 'scripts.dev.rom-anim'
local GfxBanks       = require 'scripts.state.gfx-banks'
local SpriteExplorer = require 'scripts.dev.sprite-explorer'

local want = (os.getenv("VSAV_VIEWERS_CHAR") or "demitri"):lower()

local run = Dev.begin{
  title = "the live sprite explorer and the anim browser decode the same frame",
  log = "anim_viewers_agree.log", marker = "VIEWERS_DONE",
  savestate = want,
  require = { in_match = true },
}
if not run then return end
local log = run.log

local P  = MemoryMap.Player
local P1 = MemoryMap.P1_BASE

local reader = RomAnim.live_reader()
local function read_byte(a)
  local ok, v = pcall(memory.readbyte, a)
  return ok and v or nil
end

-- ---------------------------------------------------------------------
-- 1 + 2. Content and length, over every block anim-names.lua carries
-- ---------------------------------------------------------------------

local function same_list(a, b)
  a, b = a or {}, b or {}
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end

local function same_at(a, b)
  a, b = a or {}, b or {}
  if #a ~= #b then return false end
  for i = 1, #a do
    if a[i][1] ~= b[i][1] or a[i][2] ~= b[i][2] then return false end
  end
  return true
end

local blocks_walked, frames_compared = 0, 0
local content_bad, first_content = 0, nil
local rom_len_eq, rom_len_over, rom_len_under = 0, 0, 0
local blk_len_eq, blk_len_bad = 0, 0
local first_len, first_blk = nil, nil
local nonempty_frames = 0
-- The relationship BETWEEN the two length rules, which is the finding rather
-- than a pass/fail: the annotation is a human's label extent and the
-- terminator is the game's own run, so they answer different questions.
local blk_ge_ann, blk_lt_ann, rom_eq_blk = 0, 0, 0
-- Frames the header test rejects: the database has them, rom-anim refuses
-- them, and refusing is the correct behaviour. Counted, not scored.
local fabricated = 0
-- Blocks whose very FIRST record is not a frame record. rom-anim answers 0
-- frames -- correctly, there is nothing to draw -- while anim-block still
-- reads a flags byte and finds a terminator, because it is answering a
-- different question and was handed an address that is not an animation.
local no_first_record, first_len_nonzero = 0, nil
local detail, cdetail = {}, {}
local function note(s) if #detail < 12 then detail[#detail + 1] = s end end
local function cnote(s) if #cdetail < 12 then cdetail[#cdetail + 1] = s end end

for _, b in ipairs(AnimNames.BLOCKS) do
  blocks_walked = blocks_walked + 1

  -- LENGTH, the browser's rule.
  local rlen = RomAnim.length(reader, b.addr)
  local drawable = RomAnim.is_frame_record(reader, b.addr)
  if not drawable then
    no_first_record = no_first_record + 1
    if rlen ~= 0 then
      first_len_nonzero = first_len_nonzero or
        ("%s @0x%06X claimed %d frames from a non-record"):format(b.label, b.addr, rlen)
    end
  end
  if rlen == b.frames then
    rom_len_eq = rom_len_eq + 1
  else
    if rlen > b.frames then rom_len_over = rom_len_over + 1
    else rom_len_under = rom_len_under + 1 end
    first_len = first_len or
      ("%s @0x%06X: rom-anim %d vs annotation %d"):format(b.label, b.addr, rlen, b.frames)
  end

  -- LENGTH, the rule anim-block.lua owns.
  local walk = AnimBlock.walk(read_byte, b.addr)
  local blen = (walk and walk.terminator) and #walk.frames or nil
  if blen == b.frames then
    blk_len_eq = blk_len_eq + 1
  else
    blk_len_bad = blk_len_bad + 1
    first_blk = first_blk or
      ("%s @0x%06X: anim-block %s vs annotation %d")
        :format(b.label, b.addr, blen and tostring(blen) or "no terminator", b.frames)
    note(("LEN %-22s @0x%06X  ann %2d  term %-4s  rom %d")
           :format(b.label, b.addr, b.frames,
                   blen and tostring(blen) or "none", rlen))
  end
  if blen == nil then blk_lt_ann = blk_lt_ann + 1
  elseif blen >= b.frames then blk_ge_ann = blk_ge_ann + 1
  else blk_lt_ann = blk_lt_ann + 1 end
  if drawable and blen ~= nil and rlen == blen then rom_eq_blk = rom_eq_blk + 1 end

  -- CONTENT, frame by frame, only within the annotated extent.
  for i, want_frame in ipairs(b.seq) do
    local got = RomAnim.frame(reader, b.addr, i)
    frames_compared = frames_compared + 1
    if #(want_frame.tiles or {}) > 0 then nonempty_frames = nonempty_frames + 1 end
    --[[ A FRAME THE HEADER TEST REJECTS IS NOT A DISAGREEMENT ABOUT PIXELS.

      rom-anim.lua requires the sprite-list block to start with the word
      0x0002; the generator behind anim-names.lua does not. When the two part
      company over that, one of them has a FABRICATED frame and it is not the
      one that refused. Counted separately, and the count is asserted exactly,
      so a third one appearing is a failure rather than a rounding.
    ]]
    local rejected = (got == nil) and not RomAnim.is_frame_record(
      reader, b.addr + (i - 1) * RomAnim.FRAME)
    local ok = got ~= nil
             and got.list == want_frame.list
             and same_list(got.tiles, want_frame.tiles)
             and same_list(got.sizes, want_frame.sizes)
             and same_at(got.at, want_frame.at)
    if rejected then
      fabricated = fabricated + 1
      cnote(("FABRICATED %s frame %d @0x%06X -> list 0x%06X is not 0x0002-headed; "
             .. "the database recorded %d piece(s) from it")
              :format(b.label, i, b.addr, want_frame.list or 0,
                      #(want_frame.tiles or {})))
    elseif not ok then
      content_bad = content_bad + 1
      local msg = ("%s frame %d @0x%06X: list %s vs %s, %d vs %d piece(s)")
          :format(b.label, i, b.addr,
                  got and ("0x%06X"):format(got.list or 0) or "nil",
                  ("0x%06X"):format(want_frame.list or 0),
                  got and #(got.tiles or {}) or -1, #(want_frame.tiles or {}))
      first_content = first_content or msg
      cnote(msg)
    end
  end
end

log(("# blocks walked %d, frames compared %d (%d with pieces)")
      :format(blocks_walked, frames_compared, nonempty_frames))
log(("# content: %d mismatch(es), %d fabricated frame(s) refused by the header test")
      :format(content_bad, fabricated))
for _, d in ipairs(cdetail) do log("#   CONTENT " .. d) end
log(("# length rom-anim: %d == annotation, %d OVER, %d under%s")
      :format(rom_len_eq, rom_len_over, rom_len_under,
              first_len and ("; first: " .. first_len) or ""))
log(("# length anim-block: %d == annotation, %d disagree%s")
      :format(blk_len_eq, blk_len_bad, first_blk and ("; first: " .. first_blk) or ""))
log(("# length relationship: terminator >= annotation on %d, shorter/absent on %d;"
     .. " rom-anim == terminator on %d of %d")
      :format(blk_ge_ann, blk_lt_ann, rom_eq_blk, blocks_walked))
for _, d in ipairs(detail) do log("#   " .. d) end

-- ---------------------------------------------------------------------
-- 3. The browser's index stepper against the live one's names
-- ---------------------------------------------------------------------

local idx_checked, idx_base, idx_mid, idx_unnamed = 0, 0, 0, 0
local first_mid = nil
do
  local c = AnimIndex.BY_CHAR["DE"]
  for i = 0, (c and c.count or 0) - 1 do
    local addr = AnimIndex.addr_for("DE", i)
    if addr then
      idx_checked = idx_checked + 1
      local blk, frame_i = AnimNames.lookup(addr)
      if not blk then
        idx_unnamed = idx_unnamed + 1
      elseif frame_i == 1 then
        idx_base = idx_base + 1
      else
        idx_mid = idx_mid + 1
        first_mid = first_mid or
          ("index %d -> 0x%06X is frame %d of %s"):format(i, addr, frame_i, blk.label)
      end
    end
  end
end
log(("# index: %d checked, %d block bases, %d MID-BLOCK, %d unnamed%s")
      :format(idx_checked, idx_base, idx_mid, idx_unnamed,
              first_mid and ("; first: " .. first_mid) or ""))

-- ---------------------------------------------------------------------
-- 4. The tile page, browser's source against the live one's
-- ---------------------------------------------------------------------

local char_id = read_byte(P1 + P.CHAR_ID)
local browser_page = char_id and GfxBanks.page_for(char_id) or nil
local ok_bank, bank = pcall(memory.readword, P1 + P.GFX_BANK)
local live_page = ok_bank and SpriteExplorer.page_from_struct(bank) or nil
log(("# page: char_id 0x%02X  browser(gfx-banks) %s  live(player+0x%02X) %s")
      :format(char_id or 0xFF,
              browser_page and ("0x%05X"):format(browser_page) or "nil",
              P.GFX_BANK,
              live_page and ("0x%05X"):format(live_page) or "nil"))

-- ---------------------------------------------------------------------
-- 5. Where a relative path actually resolves
-- ---------------------------------------------------------------------

local MY_NAME = "verify_anim_viewers_agree.lua"
local MY_DIR  = "scripts/probes/anim/"
local function opens(path)
  local f = io.open(path, "r")
  if f then f:close() return true end
  return false
end
local bare_opens   = opens(MY_NAME)
local prefix_opens = opens(MY_DIR .. MY_NAME)
log(("# cwd: bare %q %s, prefixed %q %s")
      :format(MY_NAME, bare_opens and "OPENS" or "fails",
              MY_DIR .. MY_NAME, prefix_opens and "opens" or "FAILS"))

-- ---------------------------------------------------------------------
-- The assertions
-- ---------------------------------------------------------------------

-- NON-VACUITY FIRST. Every "0 wrong" below is worthless if nothing was
-- walked, and a run where anim-names.lua failed to load looks exactly like a
-- clean pass.
Dev.check(run, blocks_walked >= 100,
  ("walked at least 100 annotated blocks (got %d) -- 0 mismatches over 0 "
   .. "blocks is not a pass"):format(blocks_walked))

Dev.check(run, frames_compared >= 600 and nonempty_frames >= 600,
  ("compared at least 600 frames and at least 600 of them actually carry "
   .. "pieces (got %d / %d) -- a run of empty frames agrees trivially")
    :format(frames_compared, nonempty_frames))

Dev.check(run, content_bad == 0,
  ("every frame's sprite-list, tiles, sizes and arrangement matched between "
   .. "the browser's live ROM walk and the live viewer's generated database "
   .. "(%d mismatch of %d)%s"):format(content_bad, frames_compared,
                                      first_content and ("; " .. first_content) or ""))

-- EXACTLY TWO, not "at most two". A floor would let a regression in the
-- header test hide, and a ceiling would let the database grow more of them.
Dev.check(run, fabricated == 2,
  ("exactly the 2 known fabricated frames -- Demon_Billion_2 0x12FF4A and "
   .. "Dash_Disappear? 0x13333C, both pointing at 0x134B08, which is two "
   .. "bytes inside another frame record and reads header 0x000A -- were "
   .. "refused (%d were)"):format(fabricated))

--[[ THE ANNOTATION IS A LABEL EXTENT; THE TERMINATOR IS THE GAME'S RUN.

  These were expected to be the same number and they are not, and the reason
  is worth more than the expectation was. The annotator sometimes splits one
  terminator-bounded run into two labelled halves -- LP_Demon_Cradle is
  annotated 3 frames and the run is 7, with 0x12EA42 carrying the label for
  the other 4. Same shape as the six duplicated normal labels (5LP is
  0x12D272 and 0x12D2BA, three frames each, back to back).

  So the honest invariant is CONTAINMENT, not equality: the terminator run is
  never SHORTER than the label that names its start. A run shorter than its
  own annotation would mean one of the two is reading the wrong bytes.
]]
Dev.check(run, blk_lt_ann == 0,
  ("the terminator run is never shorter than the annotated extent that names "
   .. "its start (%d of %d were, %d were >=) -- the annotation is a label "
   .. "extent and the terminator is the game's own run, so containment is the "
   .. "claim, not equality")
    :format(blk_lt_ann, blocks_walked, blk_ge_ann))

Dev.check(run, rom_eq_blk == blocks_walked - no_first_record,
  ("rom-anim.lua's length equals anim-block.lua's terminator walk on every "
   .. "block that IS an animation (%d of %d, with %d whose first record is "
   .. "not a record)%s -- two implementations of the ONE rule that owns how a "
   .. "block ends. Before rom-anim delegated it, its structural walk agreed "
   .. "on 50 of 111 and overran 77 into the next animation")
    :format(rom_eq_blk, blocks_walked - no_first_record, no_first_record,
            first_len and ("; ann-vs-rom " .. first_len) or ""))

-- And those blocks must answer ZERO, not a plausible small number. A
-- terminator bit in garbage is exactly how a short invented animation gets
-- published, which is why the validity test runs first.
Dev.check(run, no_first_record == fabricated and first_len_nonzero == nil,
  ("the %d block(s) whose first record is not a record are exactly the %d "
   .. "fabricated ones, and rom-anim reports 0 frames for each%s")
    :format(no_first_record, fabricated,
            first_len_nonzero and ("; " .. first_len_nonzero) or ""))

Dev.check(run, idx_checked >= 40 and idx_mid == 0,
  ("every animation index the browser can step to is a block BASE, not a "
   .. "byte partway into one (%d checked, %d mid-block, %d unnamed)%s")
    :format(idx_checked, idx_mid, idx_unnamed,
            first_mid and ("; " .. first_mid) or ""))

Dev.check(run, browser_page ~= nil and browser_page == live_page,
  ("the browser's tile page (gfx-banks, by CHAR_ID) equals the live viewer's "
   .. "(player+0x%02X): %s vs %s"):format(P.GFX_BANK,
      browser_page and ("0x%05X"):format(browser_page) or "nil",
      live_page and ("0x%05X"):format(live_page) or "nil"))

Dev.check(run, bare_opens and not prefix_opens,
  ("a relative path resolves against the SCRIPT's directory, not the repo "
   .. "root (bare %s, prefixed %s) -- this is what decides where the "
   .. "playgrounds' JSON goes")
    :format(bare_opens and "opens" or "FAILS",
            prefix_opens and "OPENS" or "fails"))

Dev.finish(run)
