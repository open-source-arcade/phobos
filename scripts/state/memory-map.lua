--[[
  Central, named memory-address map for the VSAV (CPS2) training mode.

  This consolidates addresses that were previously hand-typed as raw hex
  literals across ~27 script files (often the same field re-derived
  independently in each file, sometimes inconsistently -- see
  MemoryMap.KNOWN_ISSUES below). Names and meanings were reverse engineered
  from the existing inline comments and field names in dummyState.lua,
  guardCancel.lua, healthAndMeter.lua, autoguard.lua and timers.lua, which
  already knew what these bytes meant -- they just repeated the knowledge
  by value instead of by name.

  Usage:
    local MemoryMap = require './scripts/state/memory-map'
    local dashing = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_DASHING)) ~= 0
    local dashing2 = memory.readbyte(MemoryMap.addr(P2, MemoryMap.Player.IS_DASHING)) ~= 0
    -- or, if you already have a base address (e.g. from a player object):
    local y = memory.readword(player.base + MemoryMap.Player.Y_POS)

  This file only adds names -- it does not change behavior anywhere yet.
  Callers still need to be migrated over from raw hex literals.
]]

local MemoryMap = {}

-- ---------------------------------------------------------------------
-- Struct bases
-- ---------------------------------------------------------------------

-- P1 and P2 each get an identical, fixed-size copy of the "fighter" struct.
MemoryMap.P1_BASE = 0xFF8400
MemoryMap.P2_BASE = 0xFF8800

-- Confirmed via guardCancel.lua, which reaches P2's struct from a P1 address
-- by adding this stride: memory.readbyte(0xFF8558 + 0x400) reads P2's block
-- stun timer starting from P1's 0xFF8558. P2_BASE - P1_BASE == 0x400.
MemoryMap.PLAYER_STRIDE = MemoryMap.P2_BASE - MemoryMap.P1_BASE

-- Shared/system-level state that is not duplicated per player.
MemoryMap.SYSTEM_BASE = 0xFF8000

-- ---------------------------------------------------------------------
-- Per-player struct offsets (add to P1_BASE / P2_BASE, or use MemoryMap.addr)
-- ---------------------------------------------------------------------

MemoryMap.Player = {
  -- Hit/action state. Read as a byte, word or dword depending on caller:
  --   dword == 0x02020400            -> currently hit (actively in hitstun)
  --   word  == 0x0200                -> not actively hurt
  ACTION_STATE          = 0x004,

  FACING                 = 0x00B, -- byte: 1 == facing right, 0 == facing left
  THROW_STATE            = 0x009, -- word: 0x4 == "is throw", 0x6 == "get throw" (dummyState.lua)

  -- Secondary action id, read together with/near ACTION_STATE.
  --   byte == 0x0E -> special move                byte == 0x10 -> ES move
  --   byte == 0x12 -> EX move                      byte == 0x16 -> dark force startup
  --   byte == 0x1A -> dark force recovery           word == 0x0606 -> jump-in attack
  -- Also exposed as bare literals 0xFF8406 (P1) / 0xFF8806 (P2) in dummyState.lua
  -- for the proxy_block / block_state / dashing checks -- same address.
  ACTION_SUB_STATE       = 0x006,

  -- byte: ~= 2 blocking/hit state flag (dummyState.lua's is_blocking_or_hit
  -- reads this as a bare literal: 0xFF8405 for P1, 0xFF8805 for P2).
  BLOCKING_OR_HIT_FLAG   = 0x005,
  CHAR_SEL_CURSOR        = 0x003, -- byte, character-select cursor position (stage-select.lua, P1 only observed)

  -- Written together (both 0x01 to disable, both 0x00 to re-enable) by
  -- controller.lua's set_player_input_lock() -- locks a player out of
  -- giving input.
  INPUT_LOCK_1           = 0x200,
  INPUT_LOCK_2           = 0x3B4,

  HITFREEZE_TIMER        = 0x05C, -- byte ~= 0 (framedata.lua)
  LANDED_STATE           = 0x007, -- byte == 4 on landing (dummyNeutral.lua is_jumping(), adjacent to ACTION_SUB_STATE)
  ROLL_DIRECTION         = 0x00A, -- byte, write-only: 0x01 toward, 0xFF away, 0x00 none (rolling.lua, P2 only observed)

  X_POS                  = 0x010, -- word
  Y_POS                  = 0x014, -- word

  -- Animation pipeline. RE'd in the fbneo-rr fork via the objtap Cps2ObjDraw
  -- sprite tap, not from any training-mode code -- see that repo's
  -- docs/sprite-sheet-correlation-plan.md (Phase 3b-3h) and vsav-knowledge's
  -- data/animation-pipeline.json. Nothing in phobos reads these yet; they're
  -- recorded here because the Ghidra annotation bridge generates its RAM half
  -- from this file, so naming them here is what gets them into the debugger's
  -- annotations. Confirmed on BOTH players at the usual PLAYER_STRIDE.
  --
  -- ANIM_FRAME_PTR is the spine: a pointer into that character's own animation
  -- table that advances by 0x18 (one 24-byte entry) per displayed frame. Each
  -- entry's +0x04 is a longword to a sprite-list block, whose +0x05 is a piece
  -- count followed by 4-byte piece descriptors: [tile#(word)][size][unused],
  -- where size == ((height-1) << 4) | (width-1) in 16x16 tiles.
  ANIM_FRAME_PTR         = 0x01C, -- longword, 219 changes / 217 (99%) lockstep with tile-set changes
  ANIM_TIMER             = 0x020, -- byte, advances ~every displayed frame -- the per-frame driver
  ANIM_NEW_FLAG          = 0x021, -- byte, flips when a new animation begins (36/36, 100%)

  -- NOT the graphics bank, despite an earlier label saying so. The tile page is
  -- two bits of the CPS2 object-table entry ((w1 & 0x6000) << 3), not work RAM,
  -- and it varies per character -- Demitri renders in page 0x30000, Morrigan in
  -- 0x00000. Kept named-but-unknown rather than carrying the disproved name.
  UNKNOWN_018            = 0x018, -- longword, meaning unconfirmed

  CHARSELECT_TIMER       = 0x026, -- only ever referenced commented-out (gameState.lua)
  CHARSELECT_TIME_LIMIT  = 0x027, -- only ever referenced commented-out ("infinite char select time")

  AIR_STATE              = 0x038, -- byte, ~= 0 means airborne

  -- Attack-strength / incoming-move injection pair used by guardCancel.lua
  -- to force a fake attack onto a player's struct (counter-hit / guard
  -- cancel training). Comment in guardCancel.lua calls these "strength" and
  -- "move" respectively.
  INCOMING_MOVE_STRENGTH = 0x102,
  IS_ATTACKING           = 0x105, -- byte ~= 0. NOTE: also read as a bare literal
                                   -- (0xFF8505 / 0xFF8905) under the field
                                   -- name "attack_flag" elsewhere in
                                   -- dummyState.lua -- same address, two names.
  INCOMING_MOVE_VALUE    = 0x106, -- "see tweets per character" per original comment

  IS_DASHING             = 0x115, -- byte ~= 0
  CHAIN_FLAG             = 0x119, -- byte ~= 0, chain-cancel window
  IS_CROUCHING           = 0x121, -- byte ~= 0

  PROJECTILE_ACTIVE      = 0x149, -- word, used by autoguard's incoming-projectile check
  GUARD_CANCEL_MOVE_VALUE_ALT = 0x14E, -- only referenced in commented-out code, unconfirmed

  PUSHBACK_TIMER         = 0x164, -- word, guard-pushback / blockstun countdown
  CANCEL_TIMER           = 0x167, -- byte ~= 0, special/normal cancel window
  MOVE_STRENGTH_RECEIVED = 0x059, -- byte. NOTE (timers.lua draw_move_strength_display): the P1-labeled read
                                   -- (move_strength_p1) actually uses P2_BASE and vice versa -- variable names
                                   -- and addresses are swapped but the display line cross-references them back
                                   -- correctly. Preserved exactly as found; not treated as one of the two
                                   -- flagged KNOWN_ISSUES since the net displayed behavior isn't obviously wrong.
  INVULN_TIMER           = 0x147, -- byte
  THROW_INVULN_TIMER     = 0x143, -- byte
  CURSE_TIMER            = 0x156, -- word
  MASH_TIMER             = 0x15C, -- word
  PUSHBLOCK_COUNTER      = 0x170, -- byte
  IS_TECH_HIT            = 0x171, -- byte ~= 0
  REVERSAL               = 0x174, -- byte
  DASH_ATTACK            = 0x175, -- byte ~= 0
  INFINITE_DARK_FORCE    = 0x176, -- word, write 0x60 to keep dark force meter maxed
  TAUNTS_REMAINING       = 0x179, -- byte, zeroed on match start for start-button behavior
  OTG_RESTRICTION        = 0x18A, -- byte ~= 0
  DARK_FORCE_ON_CRAB     = 0x190, -- byte ~= 0. "on the crab" = Aulbath dark-force mount, name kept from source
  GROUND_SPECIAL_FLAG    = 0x19D, -- write-only, dummyState.lua writes 0x08 here
  TECH_HIT_TIMER         = 0x1AB, -- byte
  PUSH_BLOCK_PUSHBACK_TIMER = 0x1B0, -- word

  CHAR_ACTIVE            = 0x001, -- byte == 1 once a character is locked in (gameState.lua match_begun check)
  CHAR_ID                = 0x382, -- byte, selected character index (get_character() in both dummyState.lua and utilities.lua)

  WHITE_LIFE             = 0x050, -- word, "chip-recoverable" health (healthAndMeter.lua)
  RED_LIFE               = 0x052, -- word, permanent health
  METER                  = 0x10A, -- word. NOTE: healthAndMeter.lua reads this via P2_BASE two lines below a
                                   -- P1_BASE read named "p1_is_hurt" -- double check which side this is really
                                   -- on before assuming it's symmetric; not re-derived here to avoid guessing.
  METER_STOCKS           = 0x109, -- byte, number of full meter stocks banked (0-10). Confirmed via cross-check.
                                   -- RECOVERED (see the recovery note at the foot of this file).
  CROUCH_ATTACK_INDICATOR = 0x100, -- byte == 2 means a crouching normal attack (autoguard.lua)

  -- Packed move-id data written to inject a fake incoming special/attack --
  -- dummyState.lua's per-character "ground special" setup (e.g. "Bulleta
  -- Missile", "Demitri Chaos Flare"). Always written together as a trio;
  -- INJECTED_MOVE_DATA_2 is always 0xFF0A in every call site observed.
  INJECTED_MOVE_DATA_1   = 0x0A6, -- word, varies per character/move
  INJECTED_MOVE_DATA_2   = 0x0A8, -- word, always 0xFF0A
  INJECTED_MOVE_DATA_3   = 0x0AA, -- word, varies per character/move
  PROJECTILE_INITIATING  = 0x0AC, -- byte ~= 0, adjacent to the injected-move-data trio (autoguard.lua)

  PROXY_BLOCK_TRIGGER    = 0x154, -- byte ~= 0: supers that force a proxy-block check (autoguard.lua)
}

-- System-level toggles that aren't part of the per-player struct at all
-- (not P1_BASE/P2_BASE-relative).
MemoryMap.System = {
  AUTOGUARD_TOGGLE_1 = 0xFF8BB2,
  AUTOGUARD_TOGGLE_2 = 0xFF8BE2,
  CAMERA_BASE = 0xFF8280, -- + 0x20 == camera x, + 0x24 == camera y (timers.lua getHeadBoxTopXY)
  PROJECTILE_COUNT_LIMITER = 0xFFF9BE,
}

-- ---------------------------------------------------------------------
-- Confirmed absolute addresses that are NOT a clean P1_BASE/P2_BASE + offset
-- (either genuinely a different region, or the source only ever wrote them
-- as bare literals and the relationship wasn't re-derived here to avoid
-- guessing). Kept side-specific rather than folded into MemoryMap.Player.
-- ---------------------------------------------------------------------

MemoryMap.PlayerAbsolute = {
  P1_GUARDING           = 0xFF8540, -- == P1_BASE + 0x140
  P2_GUARDING           = 0xFF8940, -- == P2_BASE + 0x140

  P1_BLOCK_STUN_TIMER   = 0xFF8558, -- == P1_BASE + 0x158
  -- P2's block stun timer is a KNOWN INCONSISTENCY -- see MemoryMap.KNOWN_ISSUES.
  P2_BLOCK_STUN_TIMER   = 0xFF9558, -- dummyState.lua's literal value (NOT P2_BASE + 0x158)
  P2_BLOCK_STUN_TIMER_ALT = 0xFF8958, -- guardCancel.lua's value: P1_BLOCK_STUN_TIMER + PLAYER_STRIDE (== P2_BASE + 0x158)
}

-- dummyState.lua's "knocked_down" fields are not a distinct flag -- they
-- re-read BLOCKING_OR_HIT_FLAG (P1_BASE/P2_BASE + 0x005) under a different
-- name. Source comment: "our knocked down is actually guard stun". No new
-- addresses here; use MemoryMap.addr(1/2, MemoryMap.Player.BLOCKING_OR_HIT_FLAG)
-- at those call sites.

-- ---------------------------------------------------------------------
-- Addresses whose meaning is genuinely unconfirmed -- kept here (rather
-- than left as an unnamed literal in whatever file happened to use them)
-- so there's still exactly one place to look, and one place to fill in
-- the answer once someone knows it.
-- ---------------------------------------------------------------------

MemoryMap.Unconfirmed = {
  -- guardCancel.lua writes 0x0C here immediately after triggering a guard
  -- cancel; offset from P1_BASE (0x3B5) doesn't match any other known
  -- field. Purpose not re-derived here to avoid guessing.
  GUARD_CANCEL_MYSTERY_FLAG = 0xFF87B5,

  -- dummyState.lua's get_anak_projectile() writes 0x06 here (writebyte)
  -- right before writing INJECTED_MOVE_DATA_1/2/3 for several
  -- character-specific projectile setups. Numerically this equals
  -- P1_BASE + Player.CHAR_ID (0x382), but writing a character-select value
  -- makes no contextual sense for "trigger a projectile" -- almost
  -- certainly a coincidental overlap with an unrelated projectile/object
  -- trigger flag, not actually CHAR_ID. Kept unconfirmed rather than
  -- aliased to CHAR_ID to avoid asserting the wrong meaning.
  PROJECTILE_TRIGGER_FLAG = 0xFF8782,

  -- Player-struct offsets carried over from the peon2 port, never fully
  -- pinned down. RECOVERED (see the recovery note at the foot of this file);
  -- the port's own code is gone, so these are names + offsets only.
  -- Corroboration for two of them in code that IS still here: 0x145 is read
  -- live by cps2-hitboxes.lua:127 (`rb(obj.base + 0x145) > 0 and
  -- rb(obj.base + 0x1A4) == 0`), and 0x120 is the `addr_table_ptr` in the
  -- archived cps2-hitboxes variants -- so at least those two are real
  -- fields, whatever the peon2 names imply about their meaning.
  PEON2_DIRECTION_DISCREPANCY = 0x120,
  PEON2_HITSTUN_FLAG_LOW      = 0x144,
  PEON2_HITSTUN_FLAG_HIGH     = 0x145,
}

-- ---------------------------------------------------------------------
-- Shared / system-level state (SYSTEM_BASE = 0xFF8000). dummyState.lua
-- reads these identically for both p1_* and p2_* fields (see KNOWN_ISSUES) --
-- named here once, without a P1/P2 split, since the underlying address is
-- the same regardless of which player's field reads it.
-- ---------------------------------------------------------------------

MemoryMap.Match = {
  TIME_OVER_WIN         = 0x08A,
  TIME_OVER_LOSE         = 0x10D,
  DISARMAMENT            = 0x10E,
  DISARMAMENT_INTRO      = 0x15D,
  CURRENT_STAGE          = 0x101, -- stage-data.lua
  RETURN_TO_CSS_TRIGGER  = 0x005, -- write-only, 0x0C forces a return to character select (Lua Hotkey 4)
  ROUND_TIMER            = 0x109, -- RECOVERED (see the recovery note at the foot of this file)

  -- The frameskip group. RECOVERED, but unlike the rest of the recovered
  -- entries these are NOT lost knowledge -- scripts/core/frameskip-service.lua
  -- still carries all four as bare locals (logical_frame_counter_offset,
  -- animation_frame_counter_offset, frameskip_flag_offset,
  -- last_frame_skipped_offset, lines 6-10). What was lost is only the
  -- migration of those literals onto these names, which is this file's whole
  -- job. Migrating frameskip-service.lua onto them is a live TODO.
  LOGICAL_FRAME_COUNTER   = 0x081,
  ANIMATION_FRAME_COUNTER = 0x0B4, -- == 0xFF80B4
  FRAMESKIP_FLAG          = 0x118,
  LAST_FRAME_SKIPPED      = 0x134,
}

-- ---------------------------------------------------------------------
-- Addresses hooked for execution (memory.registerexec) rather than read as
-- data -- a 68k code address, not a work-RAM field, so it doesn't belong in
-- any of the struct tables above.
-- ---------------------------------------------------------------------

MemoryMap.ExecHooks = {
  -- RECOVERED. Still present as a bare local in frameskip-service.lua:11
  -- (frameskip_next_frame_read_addr); migrating it onto this name is part of
  -- the same live TODO as the MemoryMap.Match frameskip group above.
  FRAMESKIP_NEXT_FRAME_READ = 0x8E6A, -- frameskip-service.lua
}

-- ---------------------------------------------------------------------
-- Character-select screen (gameState.lua)
-- ---------------------------------------------------------------------

MemoryMap.CharSelect = {
  P1_CHAR_ACTIVE         = 0xFF8401,
  P2_CHAR_ACTIVE         = 0xFF8801,
  P1_TIMER               = 0xFF8426,
  P2_TIMER               = 0xFF8826,
  P2_CHAR_PALETTE        = 0xFF8BAE, -- only ever referenced commented-out
}

-- ---------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------

-- MemoryMap.addr(1, MemoryMap.Player.IS_DASHING) / MemoryMap.addr(2, ...)
-- Also accepts a raw base address directly (e.g. a player object's .base).
function MemoryMap.addr(player, offset)
  local base = player
  if player == 1 then
    base = MemoryMap.P1_BASE
  elseif player == 2 then
    base = MemoryMap.P2_BASE
  end
  return base + offset
end

-- ---------------------------------------------------------------------
-- Known issues found while consolidating this map. These are pre-existing
-- behaviors/bugs in the original scattered-literal code, reproduced here
-- rather than silently "fixed" -- flagging them for a deliberate decision
-- rather than an accidental behavior change during the address migration.
-- ---------------------------------------------------------------------

MemoryMap.KNOWN_ISSUES = [[
1. RESOLVED (removed, not fixed): dummyState.lua's parsed_dummy_state()
   built a "p2_reversal" entry as memory.readbyte(0xFF8400 + 0x174) --
   that's P1_BASE, not P2_BASE. This function and its only consumer,
   last_dummy_config (fed to the debug-graph overlay, which was already
   dead -- commented out), were both deleted outright once the debug
   graph feature was confirmed legacy, rather than fixing the address in
   code nothing calls anymore. last_dummy_dict (the separate, live
   snapshot history playerObject.lua/guardCancel.lua actually depend on)
   was kept.

2. RESOLVED: P2's block-stun timer used to be read as two different
   absolute addresses in two different files -- dummyState.lua used the
   bare literal 0xFF9558, guardCancel.lua derived 0xFF8558 (P1's
   address) + 0x400 (PLAYER_STRIDE) = 0xFF8958. Confirmed live
   (2026-07-21) that the stride-based address (0xFF8958,
   .P2_BLOCK_STUN_TIMER_ALT) is correct -- consistent with every other
   P1/P2 field, which all sit exactly PLAYER_STRIDE apart; 0xFF9558 was
   the odd one out. dummyState.lua's p2_block_stun_timer field (which
   had zero consumers at the time -- pure dead weight using the wrong
   address) now reads .P2_BLOCK_STUN_TIMER_ALT, and guardCancel.lua's
   wasJustGuarding logic consumes it via state-events.lua instead of its
   own bespoke local read. Both named constants (.P2_BLOCK_STUN_TIMER,
   the unconfirmed/likely-wrong 0xFF9558, and .P2_BLOCK_STUN_TIMER_ALT)
   are kept in MemoryMap for the historical record, but nothing reads
   the plain .P2_BLOCK_STUN_TIMER anymore.

3. The same address is read under two different field names in
   dummyState.lua's main get_dummy_state() table: IS_ATTACKING
   (0x105 offset, named "p1_is_attacking"/"p2_is_attacking") is the exact
   same read as "p1_attack_flag"/"p2_attack_flag" via the bare literals
   0xFF8505/0xFF8905. Not a bug, but worth collapsing to one name during
   migration so callers aren't guessing which one is canonical.

4. dummyState.lua's p1_disarmament/p2_disarmament (and time_over_win,
   time_over_lose, disarmament_intro) all read from 0xFF8000 + the same
   offset for BOTH p1_ and p2_ fields -- i.e. there is only one
   DISARMAMENT address, not a per-player pair, despite the p1_/p2_
   naming in the source. Modeled here as MemoryMap.Match (no P1/P2
   split) rather than duplicated -- if these ever do need to differ per
   player, that's a real gap to fill in, not a naming cleanup.
]]

-- ---------------------------------------------------------------------
-- Recovery note: the entries marked RECOVERED above
-- ---------------------------------------------------------------------

MemoryMap.RECOVERY_NOTE = [[
Ten entries in this file are marked RECOVERED: Player.METER_STOCKS, the three
Unconfirmed.PEON2_* offsets, Match.ROUND_TIMER, the four Match frameskip and
frame-counter entries, and the whole ExecHooks table. None of them were
re-derived here. They were restored from vsav-knowledge's
data/memory-map.json, which is the only surviving record of them.

What happened: a phobos session on 2026-07-24 added these (per that repo's
commit becb3be, "new MemoryMap.Match entries ... and a new ExecHooks table
... from this session's frameskip-service.lua mislabeling fix and the
peon2-port roundTimer.lua integration"). vsav-knowledge regenerated its JSON
from that working tree at 13:39 that day. The phobos work itself was never
committed or pushed -- origin/main's tip is 1a5e2c9, dated 2026-07-23 16:49 --
and the checkout it lived in is gone. This directory is a fresh clone (its
reflog has exactly one entry), so it never had the work. A filesystem-wide
search for these field names found them only in the vsav-knowledge JSON.

So the JSON was AHEAD of this file, not derived from it, and running
vsav-knowledge's tools/gen_memory_map.py would have deleted all ten (it did:
23 insertions / 55 deletions, reverted). Restoring them here puts phobos back
in front, which is what that generator assumes.

Genuinely lost, and not recoverable from the JSON: scripts/trainers/
roundTimer.lua (the peon2 port -- absent from this checkout), the
frameskip-service.lua "mislabeling fix", and whatever code read METER_STOCKS
and the PEON2_* fields. The addresses survive; the code that used them does
not. Anything below MemoryMap.Match's frameskip group is still live in
frameskip-service.lua as bare literals, so that part is a migration TODO
rather than a re-RE job.
]]

return MemoryMap
