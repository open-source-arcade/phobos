--[[
  THE MOVE JOIN: character -> move -> {breakpoint, animation, input motion}.
  GENERATED FILE -- do not edit by hand. Regenerate with:

      python3 tools/move_index.py --write
      python3 tools/move_index.py --check    # audits this file against its sources

  WHAT THIS IS FOR. Four committed datasets describe the same moves and each
  keys differently -- numeric char_id, two-letter prefix, char-moves file
  basename; move value, ROM address, animation label -- so they only met in a
  human's head. This carries the BRIDGES between those keys and nothing else.

  IT DELIBERATELY DOES NOT COPY ITS SOURCES. Names, motions, handler
  addresses, verification state and animation addresses are all resolved at
  load time from the modules that own them:

      scripts/state/input-checks.lua       motion + handler, per char_id/move
      scripts/core/breakpoints.lua         handler address -> catalogue entry
      scripts/state/char-moves/*.lua       move name, isEX, isReversalMove
      scripts/state/anim-names.lua         animation label for a block address
      scripts/state/anim-{index,attacks,throw,projectile}.lua   index -> address

  A hand-written char_id table shipped here once with Demitri and Morrigan
  inverted, and a whole run armed one character's breakpoints while driving
  the other's inputs. That is what copying costs, so this stores keys.

  *** STRENGTH IS A PARAMETER OF A MOVE, NEVER A KEY. *** [ROM] The
  special-attempt index is the HANDLER, and L/M/H and ES share one entry;
  strength is resolved inside the handler by CHAR_SPCL_StrengthAllocation
  (0x02904A / 0x029062). There is no "Soul Fist -> Heavy" row in the game and
  there is none here. Strength appears only on the ANIMATION side, as the
  `strength` field of a block -- Demitri's LP_/MP_/HP_/ES_Chaos_Flare are four
  blocks of ONE move.

  *** EVERY ROW CARRIES A CONFIDENCE, AND YOU CANNOT GET AN ADDRESS WITHOUT
  IT. *** 5 of 141 joined moves rest on a breakpoint that has actually
  been watched firing; the rest are inferred from a Ghidra label. Browsing an
  inferred address is fine. Arming one as "if Anakaris does this, then that"
  is not -- a wrong address there fires on the wrong thing, silently. So
  MoveIndex.trigger() refuses anything outside the confidence set you pass and
  returns the reason instead of an address.

  COVERAGE IS UNEVEN AND THAT IS NOT A BUG. anim-names.lua covers DE
  ONLY, so every animation row here is that character's. Per-character
  denominators are in docs/move-index.md; the generator prints them.
]]

local MoveIndex = {}

MoveIndex.meta = {
  generated_by = "tools/move_index.py",
  -- Denominators, so a partial join can never read as a complete one.
  rows = 141,                 -- (character, move) pairs, canonical char_ids only
  alias_rows = 132,           -- the same moves again under a mirrored char_id
  characters = 15,           -- canonical characters
  char_ids = 29,             -- CHARACTERS entries, mirrors included
  with_motion = 141,
  with_handler = 141,
  catalogued = 141,
  verified = 5,
  with_animation = 9,
  anim_blocks_total = 111,
  anim_blocks_claimed = 44,
  anim_characters = { "DE" },
}

--[[ char_id -> the other two character keys.

  `prefix` is DERIVED, not transcribed: every handler this char_id's moves
  reach is looked up in the breakpoint catalogue and its `char` field
  collected. All 29 char_ids come back unanimous, which is what makes this a
  bridge rather than a guess -- a split would be a finding, and --check fails
  on one.

  `canonical` is the low char_id for characters the dispatch table lists
  twice (0x10..0x1F mirror 0x00..0x0F, with exceptions). It is derived by
  comparing move sets and handler addresses, not by assuming the +0x10 rule.

  `moves` is the char-moves module, reached through charMoves.lua's own
  moves_lookup -- which keys on character NAME, so this is the missing
  char_id -> file step.
]]
MoveIndex.CHARACTERS = {
  [0x00] = { prefix = "BU", name = "Bulleta", moves = "scripts.state.char-moves.bulleta", canonical = 0x00 },
  [0x01] = { prefix = "DE", name = "Demitri", moves = "scripts.state.char-moves.demitri", canonical = 0x01 },
  [0x02] = { prefix = "GA", name = "Gallon", moves = "scripts.state.char-moves.gallon", canonical = 0x02 },
  [0x03] = { prefix = "VI", name = "Victor", moves = "scripts.state.char-moves.victor", canonical = 0x03 },
  [0x04] = { prefix = "ZA", name = "Zabel", moves = "scripts.state.char-moves.zabel", canonical = 0x04 },
  [0x05] = { prefix = "MO", name = "Morrigan", moves = "scripts.state.char-moves.morrigan", canonical = 0x05 },
  [0x06] = { prefix = "AN", name = "Anakaris", moves = "scripts.state.char-moves.anakaris", canonical = 0x06 },
  [0x07] = { prefix = "FE", name = "Felicia", moves = "scripts.state.char-moves.felicia", canonical = 0x07 },
  [0x08] = { prefix = "BI", name = "Bishamon", moves = "scripts.state.char-moves.bishamon", canonical = 0x08 },
  [0x09] = { prefix = "AU", name = "Aulbath", moves = "scripts.state.char-moves.aulbath", canonical = 0x09 },
  [0x0A] = { prefix = "SA", name = "Sasquatch", moves = "scripts.state.char-moves.sasquatch", canonical = 0x0A },
  [0x0C] = { prefix = "QB", name = "Q-Bee", moves = "scripts.state.char-moves.qbee", canonical = 0x0C },
  [0x0D] = { prefix = "LE", name = "Lei-Lei", moves = "scripts.state.char-moves.leilei", canonical = 0x0D },
  [0x0E] = { prefix = "LI", name = "Lilith", moves = "scripts.state.char-moves.lilith", canonical = 0x0E },
  [0x0F] = { prefix = "JE", name = "Jedah", moves = "scripts.state.char-moves.jedah", canonical = 0x0F },
  [0x10] = { prefix = "BU", name = "Bulleta", moves = "scripts.state.char-moves.bulleta", canonical = 0x00 },
  [0x11] = { prefix = "DE", name = "Demitri", moves = "scripts.state.char-moves.demitri", canonical = 0x01 },
  [0x12] = { prefix = "GA", name = "Dark Gallon", moves = "scripts.state.char-moves.gallon", canonical = 0x02 },
  [0x13] = { prefix = "VI", name = "Victor", moves = "scripts.state.char-moves.victor", canonical = 0x03 },
  [0x14] = { prefix = "ZA", name = "Zabel", moves = "scripts.state.char-moves.zabel", canonical = 0x04 },
  [0x15] = { prefix = "MO", name = "Morrigan", moves = "scripts.state.char-moves.morrigan", canonical = 0x05 },
  [0x16] = { prefix = "AN", name = "Anakaris", moves = "scripts.state.char-moves.anakaris", canonical = 0x06 },
  [0x17] = { prefix = "FE", name = "Felicia", moves = "scripts.state.char-moves.felicia", canonical = 0x07 },
  [0x19] = { prefix = "AU", name = "Aulbath", moves = "scripts.state.char-moves.aulbath", canonical = 0x09 },
  [0x1A] = { prefix = "SA", name = "Sasquatch", moves = "scripts.state.char-moves.sasquatch", canonical = 0x0A },
  [0x1C] = { prefix = "QB", name = "Q-Bee", moves = "scripts.state.char-moves.qbee", canonical = 0x0C },
  [0x1D] = { prefix = "LE", name = "Lei-Lei", moves = "scripts.state.char-moves.leilei", canonical = 0x0D },
  [0x1E] = { prefix = "LI", name = "Lilith", moves = "scripts.state.char-moves.lilith", canonical = 0x0E },
  [0x1F] = { prefix = "JE", name = "Jedah", moves = "scripts.state.char-moves.jedah", canonical = 0x0F },
}

--[[ prefix -> move value -> the animation blocks that move owns.

  `addr` is the KEY into anim-names.lua (which owns the label and the frame
  data) and, where the block is reachable by index, `tbl`/`index` are the
  table and index a picker would click. A block present here with tbl = nil
  is one that no per-character animation table reaches by index -- 14 of the
  111 annotated blocks are like that, and they are carried rather than dropped.

  `strength` is LP/MP/HP/LK/MK/HK/ES or nil. It is a PROPERTY of the block,
  never a key: one handler serves all of them.

  `match` records HOW the block was attached to the move -- "exact" when the
  label's name tokens equal the move name's, "token" when the move name is a
  superset. Nothing else is joined; a move whose best candidate scored below
  that is left with no animation and listed by the generator, because a
  plausible wrong animation in a picker is worse than an empty one.
]]
MoveIndex.MOVE_ANIM = {
  ["DE"] = {
    [0x00] = { match = "token", blocks = {
      { addr = 0x12E75A, strength = "ES", tbl = "attacks", index = 33 },
      { addr = 0x133980, strength = "ES", tbl = "projectile", index = 3 },
      { addr = 0x12E69A, strength = "HP", tbl = "attacks", index = 32 },
      { addr = 0x13379C, strength = "HP", tbl = "projectile", index = 2 },
      { addr = 0x12E51A, strength = "LP", tbl = "attacks", index = 30 },
      { addr = 0x1333D4, strength = "LP", tbl = "projectile", index = 0 },
      { addr = 0x12E5DA, strength = "MP", tbl = "attacks", index = 31 },
      { addr = 0x1335B8, strength = "MP", tbl = "projectile", index = 1 },
    } },  -- Ground Chaos Flare
    [0x02] = { match = "exact", blocks = {
      { addr = 0x12E982, strength = "ES", tbl = "attacks", index = 37 },
      { addr = 0x12E90A, strength = "HP", tbl = "attacks", index = 36 },
      { addr = 0x12E81A, strength = "LP", tbl = "attacks", index = 34 },
      { addr = 0x12E892, strength = "MP", tbl = "attacks", index = 35 },
    } },  -- Air Chaos Flare
    [0x04] = { match = "exact", blocks = {
      { addr = 0x12EBFE, strength = "ES", tbl = "attacks", index = 41 },
      { addr = 0x12ECA6, strength = "ES", tbl = nil, index = nil },
      { addr = 0x12EB52, strength = "HP", tbl = "attacks", index = 40 },
      { addr = 0x12EB9A, strength = "HP", tbl = nil, index = nil },
      { addr = 0x12E9FA, strength = "LP", tbl = "attacks", index = 38 },
      { addr = 0x12EA42, strength = "LP", tbl = nil, index = nil },
      { addr = 0x12EAA6, strength = "MP", tbl = "attacks", index = 39 },
      { addr = 0x12EAEE, strength = "MP", tbl = nil, index = nil },
    } },  -- Demon Cradle
    [0x08] = { match = "exact", blocks = {
      { addr = 0x12F2AE, strength = nil, tbl = "attacks", index = 54 },
      { addr = 0x12F3CE, strength = nil, tbl = nil, index = nil },
      { addr = 0x12F50A, strength = nil, tbl = "attacks", index = 95 },
    } },  -- Negative Stolen
    [0x0C] = { match = "exact", blocks = {
      { addr = 0x12FA7E, strength = nil, tbl = "attacks", index = 64 },
      { addr = 0x12FB26, strength = nil, tbl = nil, index = nil },
      { addr = 0x12FB5A, strength = nil, tbl = "attacks", index = 65 },
      { addr = 0x12FB8E, strength = "ES", tbl = "attacks", index = 84 },
    } },  -- Bat Spin
    [0x0E] = { match = "exact", blocks = {
      { addr = 0x12FE56, strength = nil, tbl = "attacks", index = 58 },
      { addr = 0x12FEB6, strength = nil, tbl = "attacks", index = 90 },
      { addr = 0x12FF02, strength = nil, tbl = "attacks", index = 59 },
      { addr = 0x12FF4A, strength = nil, tbl = "attacks", index = 89 },
    } },  -- Demon Billion
    [0x10] = { match = "exact", blocks = {
      { addr = 0x12FF62, strength = nil, tbl = "attacks", index = 69 },
      { addr = 0x12FFAA, strength = nil, tbl = "attacks", index = 70 },
      { addr = 0x12FFDA, strength = nil, tbl = "attacks", index = 71 },
      { addr = 0x13003A, strength = nil, tbl = "attacks", index = 72 },
      { addr = 0x130172, strength = nil, tbl = "attacks", index = 73 },
      { addr = 0x1301A6, strength = nil, tbl = "attacks", index = 74 },
      { addr = 0x1301DA, strength = nil, tbl = "attacks", index = 75 },
      { addr = 0x1301F2, strength = nil, tbl = "attacks", index = 76 },
      { addr = 0x130222, strength = nil, tbl = nil, index = nil },
      { addr = 0x130256, strength = nil, tbl = "attacks", index = 77 },
    } },  -- Midnight Bliss
    [0x12] = { match = "exact", blocks = {
      { addr = 0x13271C, strength = nil, tbl = "attacks", index = 92 },
    } },  -- Taunt
    [0x14] = { match = "exact", blocks = {
      { addr = 0x13029E, strength = nil, tbl = "attacks", index = 93 },
      { addr = 0x1302EA, strength = nil, tbl = "attacks", index = 94 },
    } },  -- Midnight Pleasure
  },
}

-- ---------------------------------------------------------------------
-- The sources this joins. Required lazily so a spec can stub one, and so
-- requiring MoveIndex never costs more than the query being asked.
-- ---------------------------------------------------------------------

local InputChecks = require 'scripts.state.input-checks'
local Breakpoints = require 'scripts.core.breakpoints'
local AnimNames   = require 'scripts.state.anim-names'
local ANIM_TABLE  = {
  index      = require 'scripts.state.anim-index',
  attacks    = require 'scripts.state.anim-attacks',
  throw      = require 'scripts.state.anim-throw',
  projectile = require 'scripts.state.anim-projectile',
}

local block_by_addr = {}
for _, b in ipairs(AnimNames.BLOCKS or {}) do
  if block_by_addr[b.addr] == nil then block_by_addr[b.addr] = b end
end

local moves_cache = {}
local function moves_module(path)
  if path == nil then return nil end
  if moves_cache[path] == nil then moves_cache[path] = require(path) end
  return moves_cache[path]
end

-- The char-moves row for one move value, or nil. char-moves is a LIST keyed by
-- a `value` field, not a map, and anakaris.lua uses 0x1C twice -- so this
-- returns the first match and never assumes uniqueness.
local function char_moves_row(path, value)
  local t = moves_module(path)
  if not t then return nil end
  for _, m in ipairs(t) do
    if m.value == value then return m end
  end
  return nil
end

-- ---------------------------------------------------------------------
-- Characters
-- ---------------------------------------------------------------------

-- Accepts a char_id (number) or a two-letter prefix (string). Returns the
-- CHARACTERS row plus the char_id it resolved to, or nil.
local function resolve_char(who)
  if type(who) == "number" then
    local c = MoveIndex.CHARACTERS[who]
    return c, who
  end
  if type(who) == "string" then
    local best, best_id
    for cid, c in pairs(MoveIndex.CHARACTERS) do
      if c.prefix == who and c.canonical == cid then return c, cid end
      if c.prefix == who and (best_id == nil or cid < best_id) then
        best, best_id = c, cid
      end
    end
    return best, best_id
  end
  return nil
end

function MoveIndex.character(who)
  local c, cid = resolve_char(who)
  if not c then return nil end
  return { char_id = cid, prefix = c.prefix, name = c.name,
           canonical = c.canonical, moves = c.moves }
end

-- Every character the join covers, canonical ids only, in char_id order.
function MoveIndex.characters()
  local out = {}
  for cid, c in pairs(MoveIndex.CHARACTERS) do
    if c.canonical == cid then
      out[#out + 1] = { char_id = cid, prefix = c.prefix, name = c.name,
                        canonical = cid, moves = c.moves }
    end
  end
  table.sort(out, function(a, b) return a.char_id < b.char_id end)
  return out
end

-- ---------------------------------------------------------------------
-- Moves
-- ---------------------------------------------------------------------

--[[ One joined row, assembled from the modules that own each field.

  `confidence` is the field a consumer must not be able to skip:

    verified     the handler was watched firing for this move and no other
    unverified   inferred from its Ghidra label; nothing has watched it
    ambiguous    it fired in a leg that was not its own
    disproved    it fired when the move was NOT performed
    uncatalogued the catalogue carries no entry for this address at all

  Only `verified` means the address is known to be this move's initiation
  event. -> docs/move-breakpoints.md
]]
local function build_row(cid, value)
  local c = MoveIndex.CHARACTERS[cid]
  if not c then return nil end
  local ic = InputChecks.for_move(cid, value)
  if not ic then return nil end

  local bp = Breakpoints.at(ic.handler)
  local confidence
  if bp == nil then
    confidence = "uncatalogued"
  elseif bp.verified then
    confidence = "verified"
  elseif bp.result then
    confidence = bp.result
  else
    confidence = "unverified"
  end

  local cm = char_moves_row(c.moves, value)
  local anim = MoveIndex.animation(c.prefix, value)

  return {
    char_id = cid, prefix = c.prefix, character = c.name,
    value = value,
    name = cm and cm.name or nil,
    is_ex = cm and cm.isEX == true or false,
    is_reversal = cm and cm.isReversalMove == true or false,
    conditions = cm and cm.conditions or nil,
    motion = ic.motion, display = ic.display,
    handler = ic.handler,
    breakpoint = bp and bp.name or nil,
    kind = bp and bp.kind or nil,
    confidence = confidence,
    anim = anim,
  }
end

-- Every move a character has, in move-value order.
-- Workflow: "what moves does Anakaris have, and what fires when he does one".
function MoveIndex.moves(who)
  local _, cid = resolve_char(who)
  if cid == nil then return {} end
  local rows = InputChecks.MOVE_MOTION[cid]
  if not rows then return {} end
  local values = {}
  for v in pairs(rows) do values[#values + 1] = v end
  table.sort(values)
  local out = {}
  for _, v in ipairs(values) do
    local r = build_row(cid, v)
    if r then out[#out + 1] = r end
  end
  return out
end

-- One move. Workflow: "if Anakaris does move M, then ...".
function MoveIndex.move(who, value)
  local _, cid = resolve_char(who)
  if cid == nil then return nil end
  return build_row(cid, value)
end

-- ---------------------------------------------------------------------
-- Animation
-- ---------------------------------------------------------------------

--[[ The animation blocks a move owns, each resolved through anim-names.lua.

  Returns nil when the move has none -- which is the common case, and honest:
  anim-names.lua covers one character. `strength` is a property of the BLOCK.
]]
function MoveIndex.animation(prefix, value)
  local per = MoveIndex.MOVE_ANIM[prefix]
  local e = per and per[value]
  if not e then return nil end
  local out = { match = e.match, blocks = {} }
  for _, b in ipairs(e.blocks) do
    local block = block_by_addr[b.addr]
    out.blocks[#out.blocks + 1] = {
      addr = b.addr, strength = b.strength, tbl = b.tbl, index = b.index,
      label = block and block.label or nil,
      frames = block and block.frames or nil,
    }
  end
  return out
end

--[[ The reverse direction, for a picker: the user clicked index N of one of a
  character's animation tables -- what move is that, and what would go into a
  macro?

  `tbl` is "index" | "attacks" | "throw" | "projectile" (the four tables
  anim-{index,attacks,throw,projectile}.lua carry). Returns nil when the index
  is out of range, when nothing names that block, or when no move claims it --
  three different answers, so `reason` says which.
]]
function MoveIndex.at_animation(prefix, tbl, index)
  local t = ANIM_TABLE[tbl]
  local per = t and t.BY_CHAR and t.BY_CHAR[prefix]
  if not per then return nil, "no such table for this character" end
  local addr = per.addrs and per.addrs[index + 1]
  if not addr then return nil, "index out of range" end

  local block = block_by_addr[addr]
  local claim, strength
  for value, e in pairs(MoveIndex.MOVE_ANIM[prefix] or {}) do
    for _, b in ipairs(e.blocks) do
      if b.addr == addr then claim, strength = value, b.strength end
    end
  end

  if claim == nil then
    return { addr = addr, label = block and block.label or nil, move = nil },
           block and "block is named but no move claims it"
            or "no annotation names this block"
  end

  local _, cid = resolve_char(prefix)
  local row = build_row(cid, claim)
  return { addr = addr, label = block and block.label or nil,
           strength = strength, move = row }, nil
end

-- ---------------------------------------------------------------------
-- Arming, which is where a wrong address costs the most
-- ---------------------------------------------------------------------

--[[ The address to arm for "if <character> does <move>, then ..." -- and the
  confidence it rests on, which cannot be dropped on the floor.

  Returns  address, row        when the move's confidence is accepted
           nil, reason, row    when it is not

  `accept` is a set of confidence names and DEFAULTS TO `{verified = true}`.
  That default fails for almost the whole cast today (5 of 585 catalogue
  entries have been watched firing), and that is the intended behaviour: a trigger
  built on an inferred address fires on the wrong thing silently, so opting
  into one has to be written down at the call site.

      local addr = MoveIndex.trigger("AN", 0x00)                       -- nil
      local addr = MoveIndex.trigger("AN", 0x00, {unverified = true})  -- 0x03B910
]]
function MoveIndex.trigger(who, value, accept)
  local row = MoveIndex.move(who, value)
  if not row then return nil, "no such move" end
  accept = accept or { verified = true }
  if not accept[row.confidence] then
    return nil, string.format(
      "%s is %s -- pass accept = {%s = true} to arm it anyway",
      row.breakpoint or string.format("0x%06X", row.handler),
      row.confidence, row.confidence), row
  end
  return row.handler, row
end

return MoveIndex
