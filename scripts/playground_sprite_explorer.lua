--[[
  PLAYGROUND: explore sprites against the animation database, live.

      lemalta --lua playground_sprite_explorer training

  (--lua takes a path or a fuzzy substring of scripts/ + dev-scripts/, and is
  a TOP-LEVEL option, so it precedes the subcommand.)

  Not a test. There is no marker, no pass/fail, and it never finishes -- it
  loads the normal trainer and adds a panel you can sit in front of while
  playing.

  WHAT IT SHOWS. Every tick it reads the live animation cursor
  (0xFF841C / 0xFF8C1C), names it against scripts/state/anim-names.lua, and
  shows the move, the frame within it, the sprite-list block that frame draws,
  and every piece in that block.

  WHAT MAKES IT A CHECK. The database comes from ROM; cps_obj_tap reports what
  the hardware was actually handed. Two independent sources for the same
  frame, so the panel colours each piece by whether it is genuinely on screen
  -- green agree, red missing. A move whose pieces are all red is not being
  drawn by this player, which usually means the tile page was misresolved or
  the pointer belongs to somebody else.

  DEMITRI. The ANIMATION database (AnimNames, scripts/state/anim-names.lua)
  currently covers Demitri only, because he is the character the Ghidra
  annotations name most densely (111 blocks). On anyone else every animation
  pointer reads UNNAMED -- that is honest, not broken. Regenerate wider with
  `tools/anim_names_from_rom.py --write` once more characters are annotated,
  or see anim-index.lua/anim-attacks.lua/anim-throw.lua/anim-projectile.lua
  for addresses across all 16 characters even where a name isn't attached.

  THE MOVE ID, by contrast, is NOT Demitri-only: scripts/state/charMoves.lua
  already has a move table per character (moves_for(base_addr), reading live
  CHAR_ID) and this panel now uses it, so the move-id readout tracks
  whichever character is actually live at P1/P2 -- not always Demitri's.

  CONTROLS: [F] freeze, [P] swap player.
]]

local MemoryMap     = require 'scripts.state.memory-map'
local SpriteExplorer = require 'scripts.dev.sprite-explorer'
local AnimNames     = require 'scripts.state.anim-names'
local Obs           = require 'scripts.dev.anim-observations'
local JsonFile      = require 'scripts.utilities.json'
local InputChecks   = require 'scripts.state.input-checks'
local Tagger        = require 'scripts.dev.anim-tagger'
local Breakpoints   = require 'scripts.core.breakpoints'
local Evidence      = require 'scripts.state.evidence'
local Frameskip     = require 'scripts.state.frameskip'
-- CharMoves.moves_for(base) reads live CHAR_ID and returns the matching
-- character's move table -- was a hardcoded require of Demitri's alone; see
-- the module docstring above for what that did and didn't limit.
local CharMoves     = require 'scripts.state.charMoves'

--[[ THE MOVE ID -- the causal signal the polled handlers could never be.

  The game writes the special it is performing to player + 0x106 (0xFF8506
  for P1), and scripts/state/char-moves/*.lua already decodes those values to
  names: 0x00 Ground Chaos Flare, 0x04 Demon Cradle, 0x0C Bat Spin.

  This is what the breakpoint tagging was reaching for and missed. Those
  handlers fire every frame for every move -- measured at 0.51 fires per
  handler per tick -- so "the last one before the animation changed" is just
  poll order. A write to +0x106 is an EVENT: it happens when a move actually
  starts, and it names which.

  So when the id changes and an animation block goes live shortly after, the
  game has told us the move's name and we can check the Ghidra label against
  it. Agreement is confirmation from two independent sources; disagreement
  means one of them is wrong and is worth more than a silent pass.
]]
-- memory-map.lua owns the offset; it is INCOMING_MOVE_VALUE there, and a
-- second literal here is a second thing to keep in step.
local P = MemoryMap.Player
local MOVE_ID_OFF = P.INCOMING_MOVE_VALUE
local move_id = { value = nil, name = nil, age = 99 }

--[[ THE TAGGER. The game names the move; we check the label against it.

  breakpoint-catalog.lua has per-move code addresses (DE_ChaosFlare_Attempt,
  DE_BatSpin_Attempt, ...). When one fires the game has said which move is
  being attempted, BY NAME, so whatever animation block goes live next is that
  move. Agreement with the block's own label is confirmation from two
  independent annotation efforts; disagreement means one of them is wrong and
  is recorded rather than dropped.

  Only code addresses are armed. Four of Demitri's catalog entries are
  animation DATA mislabelled "handler" (DE_idle, DE_walk_forward, ...), and an
  exec hook there fires never -- which is indistinguishable from the move
  never happening. Tagger.armable() drops them and reports what it dropped, so
  a silent zero is never mistaken for a negative result.
]]
local TAG_CHAR = os.getenv("ANIM_CHAR_PREFIX") or "DE"
local tagger = { fired = nil, age = 99, count = 0, armed = 0, dropped = 0 }

do
  local candidates = {}
  for _, kind in ipairs({ "attempt", "handler" }) do
    for _, e in ipairs(Breakpoints.find({ char = TAG_CHAR, kind = kind })) do
      candidates[#candidates + 1] = e
    end
  end
  local armable, dropped = Tagger.armable(candidates, AnimNames.BLOCKS)
  tagger.dropped = #dropped
  tagger.armed = Breakpoints.arm(armable, function(entry)
    tagger.fired, tagger.age = entry.name, 0
    tagger.count = tagger.count + 1
  end)
end

--[[ Which motion the GAME matched, rather than which buttons were held.

  anim-observations already tallies held inputs, but holding HP while 5HP
  plays is correlation and can be coincidence. This is the game's own answer.

  THIS USED TO ARM ALL 48 RECOGNISERS AND REPORT THE LAST ONE TO FIRE, AND
  THAT WAS POLL ORDER, NOT A MATCH. [ROM] A character's special-attempt block
  is straight-line code that `jsr`s a recogniser per move until one branches
  away, so on an actionable tick most of them run -- the same objection this
  file already states two blocks up about the per-character `_Attempt` sites
  (HANDLERS_ARE_POLLED, measured at 0.51 fires per handler per tick). The
  recognisers are worse, not better: they are SHARED, so one firing does not
  even say which move was under test.

  The match is the BRANCH being taken, and the branch target is the move's
  handler -- which the game publishes as the move id it writes to +0x106, the
  witness this file already calls the trustworthy one. So the motion is read
  off that instead, through the ROM join in input-checks.lua. No hooks: the
  panel now reports whatever motion the ROM says produced the live move id,
  and "-" for a move (or a character) the decode has no row for.
]]
local TRIGGER_WINDOW = 8      -- ticks a recognised motion stays attributable
local CATCHUP_TICKS  = 4      -- ticks the screen may keep updating after a break
local trigger = { motion = nil, age = 99, resolved = 0 }

-- Evidence accumulates ACROSS sessions. A single sitting rarely exercises a
-- character's whole move list, so starting blind each time would mean the
-- database never fills in. Prior observations are merged on load and the file
-- is rewritten as play continues.
--
-- A BARE FILENAME. FBNeo chdir()s to the script's own directory, which for a
-- playground at scripts/ IS scripts/ -- so "scripts/anim-observations.json"
-- resolved to scripts/scripts/, a directory that does not exist. io.open
-- returned nil, the panel said SAVE FAILED, and the read at startup found
-- nothing to merge, so the accumulate-across-sessions design this comment
-- describes had quietly stopped working. Same rule as every harness `--log`.
-- [MEASURED 2026-08-07] scripts/probes/anim/verify_anim_viewers_agree.lua
-- checks the resolution rule from inside the emulator rather than asserting it.
local OBS_PATH  = "anim-observations.json"
local FLUSH_EVERY = 600          -- ticks; ~10s of drawn play, cheap enough

--[[ SPRITE WORK RUNS AT NORMAL SPEED.

  The game skips drawing on a schedule set by the speed byte at 0xFF8116
  (frameskip.lua decodes it: skip = bit (counter % 32) of PATTERNS[speed % 16],
  and speed 0 is the all-zero pattern -- never skip). Every complication in
  this panel about stale objects, held comparisons and catch-up windows
  exists only because a skipped tick has nothing freshly drawn to compare
  against.

  Now that the arrangement is read from ROM, none of that is needed to DRAW.
  It is still needed to CHECK, and the honest way to check is to stop
  skipping: at speed 0 every tick is drawn, so what is on screen always
  corresponds to the current frame and no compensation is required at all.

  The previous value is restored on exit, so this does not quietly leave the
  game in a state the user did not choose.
]]
-- frameskip.lua already names this address and this panel already requires
-- it; SYSTEM_BASE + 0x116 was a third copy of the same number.
local SPEED_ADDR = Frameskip.SPEED_ADDR
local saved_speed = nil

local function force_normal_speed()
  local ok, v = pcall(memory.readbyte, SPEED_ADDR)
  if not ok then return end
  if saved_speed == nil then saved_speed = v end
  if v ~= 0 then pcall(memory.writebyte, SPEED_ADDR, 0) end
end

local function restore_speed()
  if saved_speed ~= nil then pcall(memory.writebyte, SPEED_ADDR, saved_speed) end
end
if emu and emu.registerexit then pcall(emu.registerexit, restore_speed) end

local store = Obs.merge(Obs.new(), JsonFile.read_object_from_json_file(OBS_PATH))
local since_flush = 0

local ui = { frozen = false, show_p2 = false, seen = {}, triggers = {},
             break_on = nil,
             also_pause = false, catchup = 0, layout = {},
             focus = nil, offset_conflicts = 0,
             move_tags = {}, move_disagreements = {} }

--[[ THE HANDLERS ARE POLLED, NOT EVENTS -- measured, not assumed.

  A live run reported 77402 move-handler fires over 3124 drawn ticks with 21
  handlers armed: ~1.2 fires per handler per tick. The motion checks are the
  same shape (212910 over 48 hooks). So these addresses are evaluated EVERY
  FRAME for EVERY move -- they are "did the player just input this?" tests,
  not "this move started" events.

  That invalidates the original attribution. "The last handler to fire before
  the animation changed" is just whichever ran last in poll order, which is
  why DE_Taunt_Attempt was recorded disagreeing with DE_walk_forward and why
  the motion readout showed a meaningless "44".

  Kept armed because the FIRE COUNTS are still worth seeing (they are what
  revealed this), but the verdicts are no longer recorded as evidence. The
  real causal signal is the move-id byte the game writes at +0x106, which
  scripts/state/char-moves/*.lua already decodes -- that is the fix, and it is
  not wired up yet.
]]
--  THE VERDICTS ARE GONE, THE COUNTS STAY. This used to be a
--  `HANDLERS_ARE_POLLED = true` constant guarding `if v and not
--  HANDLERS_ARE_POLLED then`, which is a branch that cannot run. It kept
--  three displays on screen -- a per-block tag table, a disagreement count
--  and a green/red verdict line -- that were fed only from inside it, so all
--  three were permanently empty and read as "nothing disagreed" rather than
--  "nothing was measured". `snap.tags` and `snap.tag_disagreements` went into
--  anim-observations.json the same way; the committed file has both at zero
--  after 3600 ticks, which is what an always-false branch looks like from the
--  outside. The move-id verdict below is the one that is real.
local state = { player = "P1", ptr = 0, prev_ptr = nil, screen = {} }

-- objtap is the whole point of the cross-check; without it the panel can
-- still name the animation but cannot verify a single piece.
-- The walk lives in sprite-explorer.lua, so the browser and this panel cannot
-- drift apart on it. Enabling the tap is still this panel's business: the
-- browser reads ROM and only wants the objects for the live-palette button.
local tap_ok = SpriteExplorer.enable_tap()

local function objects()
  if not tap_ok then return {} end
  return SpriteExplorer.objects()
end

-- What gets written. The motion attributions ride alongside the observation
-- summary rather than inside it, because they come from a different source --
-- input-checks.lua's ROM join off the move id, not this session's sightings.
-- Keeping them separate means a character the join has no rows for shows up
-- as an empty section, not as a move with no motion; those are different
-- facts, and the resolved count is what tells them apart.
local function snapshot()
  local snap = Obs.summary(store)
  snap.triggers = ui.triggers
  snap.motions_resolved = trigger.resolved
  -- `tags` and `tag_disagreements` used to ride here and were ALWAYS empty --
  -- see the note above `state`. An empty list in an evidence file reads as
  -- "nothing disagreed", so they are not written at all rather than written
  -- as zero.
  snap.move_id_tags = ui.move_tags
  snap.move_id_disagreements = ui.move_disagreements
  snap.tag_hooks = { armed = tagger.armed, dropped = tagger.dropped,
                     fired = tagger.count }
  -- Observed piece offsets per sprite-list block: the +0x06 decode dataset.
  snap.layout = ui.layout
  return snap
end

--[[ Sample on the TICK clock, cross-check on the FRAME clock.

  The animation pointer advances per logic tick, so it must be read every
  tick or transitions are missed. cps_obj_tap, though, only reflects frames
  that were actually DRAWN -- on a skipped tick its contents belong to the
  previous drawn frame. Comparing the current frame's pieces against a stale
  object list marks every piece missing, which reads as "the database is
  wrong" when the truth is "nothing was drawn to compare against".

  So the screen snapshot is refreshed only on drawn ticks, and the panel is
  told the comparison is held over rather than silently showing red. This is
  the same tick-vs-frame trap documented in docs/frameskip-and-hitboxes.md.
]]
local function sample(data)
  -- Held every tick rather than set once: the game rewrites the speed byte
  -- on round start, character select and menu transitions, so a one-shot
  -- write silently lapses exactly when a new match begins.
  if ui.normal_speed ~= false then force_normal_speed() end

  if ui.frozen then
    -- Frozen holds the POINTER, not the picture: the screen is still catching
    -- up to the frame we stopped on. Refresh only the object list.
    if ui.catchup > 0 and not (data and data.last_frame_was_skipped) then
      ui.catchup = ui.catchup - 1
      if ui.catchup == 0 and ui.pause_when_caught_up then
        ui.pause_when_caught_up = false
        if emu and emu.pause then pcall(emu.pause) end
      end
      local objs = objects()
      state.objects, state.screen = objs, SpriteExplorer.screen_tiles(objs)
      state.stale = false
      if state.frame and state.frame.tiles then
        local page = SpriteExplorer.resolve_page(state.frame.tiles, state.screen)
        state.pal = SpriteExplorer.pal_for(state.frame.tiles, page, objs) or state.pal
      end
    end
    return
  end
  ui.catchup = 0
  local base = ui.show_p2 and MemoryMap.P2_BASE or MemoryMap.P1_BASE
  -- Re-derived every tick (cheap: one memory.readbyte inside moves_for),
  -- since the viewed player -- and therefore the live character -- can
  -- change on a [P] swap or a character select without this panel
  -- restarting.
  local MoveIds = CharMoves.moves_for(base) or {}
  local ok, ptr = pcall(memory.readdword, base + P.ANIM_FRAME_PTR)
  if not ok then return end

  state.prev_ptr = state.ptr
  state.ptr = ptr
  state.player = ui.show_p2 and "P2" or "P1"

  --[[ THE FACING, which the composite has been asking for and never getting.

    The ROM composite is drawn through SpriteExplorer.rom_positions(frame,
    flip), and this file passed `state.facing` -- a field NOTHING in it ever
    wrote. It was nil on every tick, rom_positions defaulted to flip 0, and a
    character standing on the left of the screen was drawn mirrored from the
    truth with no sign that anything was wrong. The browser passes 0 and says
    so, which is honest; this one asked for the right thing and silently got
    the same answer.

    memory-map: FACING is 1 for right, 0 for left, and rom_positions takes
    the object-table flip encoding where bit 0 is X. Facing LEFT is the
    mirrored one.
  ]]
  local ok_face, face = pcall(memory.readbyte, base + P.FACING)
  state.facing = ok_face and ((face == 0) and 1 or 0) or 0

  local drawn = not (data and data.last_frame_was_skipped)
  state.stale = not drawn
  if drawn then
    local objs = objects()
    state.objects = objs
    state.screen = SpriteExplorer.screen_tiles(objs)
    ui.drawn_ticks = (ui.drawn_ticks or 0) + 1
  else
    ui.skipped_ticks = (ui.skipped_ticks or 0) + 1
  end

  local block, index = AnimNames.lookup(ptr)
  local prev_block = state.block
  state.prev_frame = state.frame
  state.block, state.index = block, index
  state.frame = block and block.seq[index] or nil

  trigger.age = trigger.age + 1
  tagger.age = tagger.age + 1
  move_id.age = move_id.age + 1

  -- A CHANGE is the event; the value merely being set is not.
  local ok_id, id = pcall(memory.readbyte, base + MOVE_ID_OFF)
  if ok_id and id ~= move_id.value then
    move_id.value, move_id.age = id, 0
    move_id.name = nil
    for _, m in ipairs(MoveIds or {}) do
      if m.value == id then move_id.name = m.name break end
    end
    -- The motion the ROM matched to produce this move id, same event.
    local ok_char, char_id = pcall(memory.readbyte, base + P.CHAR_ID)
    local motion = ok_char and InputChecks.motion_text(char_id, id) or nil
    trigger.motion, trigger.age = motion, 0
    if motion then trigger.resolved = trigger.resolved + 1 end
  end

  -- BREAK ON MOVE. Freezing the moment a chosen move goes live is the only
  -- way to inspect a 4-frame startup: by the time you see it and reach for
  -- the freeze box it is several animations ago. Fires on the TRANSITION into
  -- the move, not every tick it stays live, or it would re-freeze instantly
  -- after every unfreeze.
  local entered = block and (not prev_block or prev_block.label ~= block.label)
  if entered and ui.break_on and block.label == ui.break_on then
    ui.frozen = true
    -- The drawn image lags the logic state, so at the instant a move starts
    -- the screen still shows the PREVIOUS animation -- which is why breaking
    -- used to freeze on "page UNRESOLVED" with no sprite to look at. Hold the
    -- frame but keep refreshing the screen for a few ticks so the pixels
    -- catch up to the frame we stopped on.
    ui.catchup = CATCHUP_TICKS
    ui.broke_on = block.label
    -- Pause AFTER the catch-up, not now. Pausing stops the very ticks the
    -- screen needs to catch up to this frame, so pausing immediately freezes
    -- on "page UNRESOLVED / screen shows the PREVIOUS frame" every time --
    -- the two features cancelled each other out.
    ui.pause_when_caught_up = ui.also_pause or false
  end

  -- The MOVE ID is the trustworthy witness; the polled handlers are not.
  if entered and block and move_id.name then
    local v = Tagger.verdict(move_id.name, block.label, move_id.age)
    if v then
      state.move_verdict = v
      ui.move_tags[block.label] = ui.move_tags[block.label] or {}
      local slot = ui.move_tags[block.label]
      slot[move_id.name] = (slot[move_id.name] or 0) + 1
      if v.agree then
        block.ev = Evidence.observe(block.ev or Evidence.new())
      else
        ui.move_disagreements[#ui.move_disagreements + 1] =
          ("%s went live while the game said %s"):format(block.label, move_id.name)
      end
    end
  end

  -- The polled handlers are ARMED but never scored. See the note above
  -- state: they fire ~0.5 times per handler per tick, so "the last one before
  -- the animation changed" is poll order and not attribution. The fire counts
  -- are what revealed that and are still shown; the verdicts are not
  -- recorded, and there is no longer a branch pretending they might be.

  -- Attribute the recognised motion to the animation it triggered.
  if entered and block and trigger.motion and trigger.age <= TRIGGER_WINDOW then
    ui.triggers[block.label] = ui.triggers[block.label] or {}
    ui.triggers[block.label][trigger.motion] =
      (ui.triggers[block.label][trigger.motion] or 0) + 1
  end
  state.trigger = (trigger.age <= TRIGGER_WINDOW) and trigger.motion or nil

  if block then ui.seen[block.label] = (ui.seen[block.label] or 0) + 1 end

  -- Only DRAWN ticks are evidence. On a skipped tick there is no fresh object
  -- list, so "verified" would be measuring the previous frame -- the same
  -- mistake that made the panel show red before.
  if not drawn then return end

  local pad = {}
  pcall(function() pad = joypad.get() or {} end)

  local verified = false
  if state.frame and state.frame.tiles then
    -- The page comes from the PLAYER STRUCT now: player+0x18 is the
    -- per-character graphics bank, written by SetPlayerGraphicsBank from a
    -- CHAR_ID-indexed table. Reading it needs nothing to be on screen and
    -- cannot be fooled by another character's tiles.
    local page
    local ok_b, bank = pcall(memory.readword, base + P.GFX_BANK)
    if ok_b then page = SpriteExplorer.page_from_struct(bank) end
    state.page_source = page and "struct" or nil
    page = page or SpriteExplorer.page_from_objects(state.frame.tiles, state.objects)
    local hits
    if not page then
      page, hits = SpriteExplorer.resolve_page(state.frame.tiles, state.screen)
    else
      _, hits = SpriteExplorer.resolve_page(state.frame.tiles, state.screen)
    end
    verified = page ~= nil and (hits or 0) > 0
    -- HELD HERE, not inside the focus branch below. The composite needs a
    -- page and the ROM arrangement needs nothing else, so a page that only
    -- got recorded while a move was focused meant the ROM sprite could not be
    -- drawn at all the rest of the time.
    state.page = page or state.page
    state.pal = SpriteExplorer.pal_for(state.frame.tiles, page, state.objects) or state.pal

    -- ARRANGEMENT DATA. Where each piece actually sat, keyed by the frame's
    -- sprite-list block. This is the ground truth for decoding the +0x06
    -- pointer: the ROM says which tiles, the hardware was told where, and
    -- this records the answer so the format can be matched against it later
    -- instead of parsed blind.
    -- FOCUS. Accumulating every animation at once mixes a session's worth of
    -- half-seen frames. Locking to one move means the offsets for THAT move
    -- fill in quickly and nothing else competes for attention.
    local focused = (ui.focus == nil) or (state.block and state.block.label == ui.focus)
    if page and state.block and focused then
      local pos, _ax, _ay, _seen, _rej, anchor_used =
        SpriteExplorer.positions(state.frame.tiles, page, state.objects)
      -- Hold the last good values. positions() returns nil on any tick where
      -- the anchor piece is not on screen, and overwriting with nil made the
      -- panel alternate between drawing and not drawing -- read as flicker,
      -- at the frameskip cadence because skipped ticks never update either.
      state.positions = pos or state.positions
      state.page = page or state.page
      if pos then
        -- Keyed by FACING as well as block. A flipped sprite's offsets are
        -- mirrored, so merging observations taken while facing left with ones
        -- taken facing right places pieces on the wrong side of the anchor.
        local facing = 0
        for _, q in pairs(pos) do facing = q.flip or 0 break end
        -- Keyed by anchor too: offsets from different anchors are in
        -- different frames of reference and must never be merged.
        local key = ("0x%06X:f%d:a%d"):format(state.frame.list or 0, facing,
                                              anchor_used or 1)
        local rec = ui.layout[key]
        if not rec then
          rec = { label = state.block.label, frame = index, pieces = {} }
          ui.layout[key] = rec
        end
        for i, q in pairs(pos) do
          local k = tostring(i)
          local was = rec.pieces[k]
          if was == nil then
            rec.pieces[k] = { dx = q.dx, dy = q.dy, flip = q.flip,
                              tile = state.frame.tiles[i],
                              ev = Evidence.observe(Evidence.new()) }
          elseif was.dx == q.dx and was.dy == q.dy then
            -- Agreement is what promotes OBSERVED to MEASURED.
            was.ev = Evidence.observe(was.ev)
          else
            -- DISAGREEMENT. A frame-relative offset is identical every time
            -- by definition, so a differing one means the piece was matched
            -- to the wrong object. First-observation-wins hid exactly this,
            -- and it is what made the same frame report different offsets
            -- across two runs. Count it and keep the stronger claim.
            was.ev = Evidence.observe(was.ev, false)
            ui.offset_conflicts = ui.offset_conflicts + 1
            if (was.ev.level or 0) <= Evidence.OBSERVED then
              was.dx, was.dy, was.flip = q.dx, q.dy, q.flip
            end
          end
        end

        -- The composite draws from the ACCUMULATED record, not this tick's
        -- observations. A piece can be absent from any single tick -- occluded,
        -- not yet spawned, or simply not matched -- and rebuilding from the
        -- current tick alone threw away everything already learned about this
        -- frame. Merged, the sprite fills in as you revisit the animation.
        local merged = {}
        for k, q in pairs(rec.pieces) do
          merged[tonumber(k)] = { dx = q.dx, dy = q.dy, flip = q.flip }
        end
        state.merged_positions = merged
      end
    end
  end

  Obs.record(store, block and block.label or nil, index, pad, verified, ptr)

  since_flush = since_flush + 1
  if since_flush >= FLUSH_EVERY then
    since_flush = 0
    -- Write failures are reported, not swallowed: silently losing a session's
    -- evidence is exactly the failure this file exists to prevent.
    local ok_write = JsonFile.write_object_to_json_file(snapshot(), OBS_PATH)
    ui.last_write = ok_write and "saved" or "SAVE FAILED"
  end
end

local frameskip = require 'scripts.core.frameskip-service'
local app = require 'scripts.app'
frameskip.get_current_frame_frameskip_data():subscribe(function(data) sample(data) end)

imgui.register(function()
  -- The binding returns (changed, value) and nothing here reads `changed` --
  -- the state IS the value, and acting on the transition would double-handle
  -- it. Discarded explicitly rather than through a variable that is assigned
  -- four times and never read.
  local _
  _, ui.frozen = imgui.Checkbox("freeze", ui.frozen)
  imgui.SameLine()
  _, ui.show_p2 = imgui.Checkbox("P2", ui.show_p2)
  imgui.SameLine()
  _, ui.also_pause = imgui.Checkbox("also pause", ui.also_pause)
  imgui.SameLine()
  local was = ui.normal_speed ~= false
  _, ui.normal_speed = imgui.Checkbox("normal speed", was)
  if was and ui.normal_speed == false then restore_speed() end
  if ui.also_pause and imgui.Button and imgui.Button("resume") then
    ui.frozen = false
    if emu and emu.unpause then pcall(emu.unpause) end
  end

  --[[ FRAMESKIP, stated rather than assumed.

    The panel forces the speed byte to 0 so every tick is drawn, but until
    now it never showed whether that was actually holding. The game rewrites
    that byte on round start and menu transitions, so "normal speed is on"
    and "the game is not skipping" are different claims -- and every
    stale-object symptom this panel ever had traces back to skipping.

    Shows the live speed byte, how many of the 32 ticks that pattern skips,
    and the running drawn/skipped tally. If the tally moves while this says
    0/32, something is rewriting the byte behind us.
  ]]
  do
    local ok_s, speed = pcall(memory.readbyte, SPEED_ADDR)
    speed = ok_s and speed or -1
    local skips = (speed >= 0) and Frameskip.skips_per_cycle(speed) or nil
    local clean = (skips == 0)
    imgui.TextColored(clean and 143 or 255, clean and 227 or 200,
                      clean and 136 or 87, 255,
      ("frameskip: speed %d -> %s of 32 ticks skipped   %d drawn / %d skipped")
        :format(speed, skips and tostring(skips) or "?",
                ui.drawn_ticks or 0, ui.skipped_ticks or 0))
  end

  if not tap_ok then
    imgui.TextColored(255, 107, 107, 255,
      "objtap unavailable - names still work, pieces cannot be verified")
  end

  SpriteExplorer.draw(state)

  imgui.Separator()
  local n, unnamed = 0, 0
  for _ in pairs(store.labels) do n = n + 1 end
  for _ in pairs(store.unnamed) do unnamed = unnamed + 1 end
  imgui.TextColored(150, 155, 160, 255,
    ("%d move(s) recorded, %d unnamed ptr(s)   %d drawn / %d skipped ticks   %s")
      :format(n, unnamed, ui.drawn_ticks or 0, ui.skipped_ticks or 0,
              ui.last_write or "not yet saved"))

  -- Break-on-move: pick from what has actually been seen this session, so
  -- the list is always reachable moves rather than 111 mostly-unreachable ones.
  imgui.TextColored(220, 220, 220, 255,
    ("break on: %s"):format(ui.break_on or "(off)"))
  if ui.break_on and imgui.Button and imgui.Button("clear break") then
    ui.break_on = nil
  end
  if ui.broke_on then
    imgui.TextColored(255, 200, 87, 255, ("BROKE ON  %s"):format(ui.broke_on))
  end
  local shown = 0
  for label in pairs(ui.seen) do
    if shown < 8 and label ~= ui.break_on then
      if imgui.Button and imgui.Button("brk " .. label) then
        ui.break_on, ui.broke_on = label, nil
      end
      shown = shown + 1
    end
  end

  imgui.TextColored(150, 155, 160, 255,
    ("motions resolved: %d   last: %s"):format(
      trigger.resolved, state.trigger or "-"))
  imgui.TextColored(150, 155, 160, 255,
    ("move handlers: %d armed (%d data, dropped)   fired: %d")
      :format(tagger.armed, tagger.dropped, tagger.count))
  if state.move_verdict then
    local v = state.move_verdict
    imgui.TextColored(v.agree and 143 or 255, v.agree and 227 or 107,
                      v.agree and 136 or 107, 255,
      ("game says %s  %s  %s"):format(v.handler, v.agree and "==" or "=/=", v.label))
  end
  if #ui.move_disagreements > 0 then
    imgui.TextColored(255, 200, 87, 255,
      ("%d move-id disagreement(s)"):format(#ui.move_disagreements))
  end
  imgui.TextColored(255, 200, 87, 255,
    "handlers/motions are POLLED every frame - fire counts only, not events")

  -- FOCUS + CLEAR. Both exist because accumulated data goes stale the moment
  -- the rules for collecting it change, and because studying one move is far
  -- more productive than sampling everything at once.
  imgui.TextColored(220, 220, 220, 255,
    ("focus: %s   offset conflicts: %d"):format(ui.focus or "(all moves)",
                                                ui.offset_conflicts))
  if imgui.Button and imgui.Button("clear data") then
    store = Obs.merge(Obs.new(), nil)
    ui.layout, ui.seen, ui.offset_conflicts = {}, {}, 0
    ui.move_tags, ui.move_disagreements = {}, {}
    state.merged_positions, state.last_composite = nil, nil
    SpriteExplorer.forget()
    ui.last_write = JsonFile.write_object_to_json_file(snapshot(), OBS_PATH)
      and "cleared" or "CLEAR FAILED"
  end
  if state.block and imgui.Button
     and imgui.Button(ui.focus and "unfocus" or ("focus " .. state.block.label)) then
    ui.focus = ui.focus and nil or state.block.label
  end

  -- The assembled sprite, from OBSERVED offsets. Above the table because it
  -- is the answer and the table is the working.
  --[[ THE GATE USED TO REQUIRE state.positions, WHICH IS AN OBSERVATION.

    The ROM arrangement needs no observation at all -- that is the whole point
    of rom_positions -- yet nothing was drawn until positions() had succeeded,
    and positions() refuses on any tick where fewer than 75% of the frame's
    pieces are on screen. So the frames hardest to observe were exactly the
    ones the panel would not draw, while the browser drew them from the same
    bytes without complaint. Two viewers, same frame, one blank.

    Now: ROM arrangement OR observations, whichever exists.
  ]]
  local rom_src = SpriteExplorer.rom_positions(state.frame, state.facing)
  if SpriteExplorer.can_draw_tiles() and state.frame and state.page
     and (rom_src or state.positions) then
    -- ROM FIRST. The arrangement is decoded, so the sprite can be assembled
    -- without having observed it. Observations remain as a fallback for any
    -- block whose arrangement failed to decode, and as an independent check.
    local src = rom_src
    state.source = src and "ROM" or "observed"
    src = src or state.merged_positions or state.positions
    -- The table must show the SAME offsets the picture was drawn from, or its
    -- numbers explain a different measurement from the image above them.
    state.shown_positions = src
    local img, w, h, placed, total = SpriteExplorer.composite(
      state.frame, state.page, state.pal, src)
    if img then
      state.last_composite = { img = img, w = w, h = h,
                               placed = placed, total = total }
    elseif state.last_composite then
      -- A frame we have not accumulated yet must not blank the panel. Showing
      -- the previous assembled sprite, labelled as held, is steadier and more
      -- honest than flashing an empty box once per animation frame.
      local L = state.last_composite
      img, w, h, placed, total = L.img, L.w, L.h, L.placed, L.total
      imgui.TextColored(150, 155, 160, 255, "(held - this frame not assembled yet)")
    end
    if img then
      local complete = (placed or 0) >= (total or 0)
      imgui.TextColored(complete and 143 or 255, complete and 227 or 200,
                        complete and 136 or 87, 255,
        ("composite %dx%d   %d/%d pieces placed  [%s]%s")
          :format(w, h, placed or 0, total or 0, state.source or "?",
                  complete and "" or "  (keep playing to fill in)"))
      local dw, dh = SpriteExplorer.draw_size(w, h)
      pcall(imgui.Image, img, dw, dh)
    else
      imgui.TextColored(150, 155, 160, 255,
        ("composite: %d/%d pieces placed - not enough yet")
          :format(placed or 0, total or 0))
    end
  end

  -- The piece table goes LAST. Its height follows the current frame's piece
  -- count, so anything drawn after it gets shoved around as the animation
  -- advances. At the bottom, it can only move the panel's own bottom edge.
  -- Hand the table the SAME offsets the composite used, so the numbers on a
  -- row explain the picture above rather than a different measurement.
  SpriteExplorer.draw_pieces(state)

  if imgui.Button and imgui.Button("save now") then
    ui.last_write = JsonFile.write_object_to_json_file(snapshot(), OBS_PATH)
      and "saved" or "SAVE FAILED"
    since_flush = 0
  end
end)

print(("[sprite-explorer] loaded -- %d animations in the database")
  :format(#AnimNames.BLOCKS))
app.run()
