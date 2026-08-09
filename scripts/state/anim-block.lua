--[[
  An animation block, walked from the game itself.

  ONE RULE LIVES HERE AND NOWHERE ELSE: how an animation block ends, and how
  the terminator frame's own duration counts. Every phase figure this project
  publishes about an attack or a hurt reaction is a sum over that walk, so a
  second copy of the rule is a second thing to get wrong.

  WHY THIS READS THE GAME RATHER THAN A GENERATED TABLE

  The tables that forced scripts/state/move-data.lua into being a generated
  file live BELOW 0x100000, where a live memory.read* returns the opcode view
  and yields plausible garbage. Animation blocks do not: they sit at 0x12D1AE
  (Demitri), 0x17D17C (Morrigan), 0x167398 (Zabel) and upward -- all above
  0x100000 -- so a live read of a frame record is the same bytes the ROM
  extractor sees. Checked, not assumed; tools/box_tables_from_rom.py --phases
  prints the addresses.

  So there is nothing to generate, nothing to keep in agreement, and nothing to
  go stale. tools/box_tables_from_rom.py --check-phases is the INDEPENDENT
  reader that audits this one: two walks of the same bytes, written separately,
  which is a real cross-check rather than a table checking itself.

  THE FRAME RECORD is 0x18 = 24 bytes. Three of its fields matter here:

      +0x00  duration in TICKS
      +0x01  flags -- the terminator
      +0x0A  attack-box slot id; non-zero means this frame is ACTIVE

  THE TERMINATOR, and the asymmetry that is easy to get backwards
  [ROM] docs/move-extent-decoded.md #2, [MEASURED] docs/wakeup-decoded.md #14:

      0x40   END OF ANIMATION.  Its duration COUNTS.
      0x80   GOTO another block.  Its duration does NOT count.

  THE ARITHMETIC ABOVE IS RIGHT AND THE NAMES USED TO BE BACKWARDS. This file
  said 0x40 was "loop back to the block's start" and 0x80 was "stop", and both
  are the wrong way round. The stepper is the UNNAMED copy at 0x01505A --
  Ghidra's `ReduceAnimationTimer` (0x015030) is a byte-identical copy stepping
  8-BYTE records, not the player's 24-byte ones, which is most of why this went
  unnoticed:

      0x01507E  st.b    0x21(a6)       0x40 -> raise ANIM_NEW_FLAG and RETURN.
                                       The cursor does not move; the last frame
                                       is held until something loads a new
                                       animation. This is the real end.
      0x015078  movea.l 0x18(a0),a0    0x80 -> FOLLOW THE LONG stored where the
                                       next record would be, and keep animating.
                                       Emphatically NOT a stop.
      0x015072  lea.l   0x18(a0),a0    flags 0 -> the ordinary advance.

  THE CONTROL, and it is the cheapest one available: an idle animation must
  loop forever. DE_idle (0x12C362) and MO_idle (0x17902E) terminate on 0x80
  with an operand pointing back at their own first record, while DE_crouch
  (0x12C822) -- which HOLDS a pose -- terminates on 0x40. If 0x40 were the
  loop-back, idle would end and crouch would cycle.

  WHY THE OLD ARITHMETIC STILL MEASURED CORRECTLY, which is the part worth
  keeping: `SetPlayerAnimation` (0x015092) does `move.l (a0),0x20(a6)`, copying
  a frame record's FIRST LONG into the player struct. The record's first long
  is {duration, flags, ?, mark} and the struct's is {ANIM_TIMER, ANIM_NEW_FLAG,
  ?, ANIM_FRAME_MARK} -- so a frame's flags byte reaches ANIM_NEW_FLAG THE
  MOMENT IT LOADS. A 0x80 therefore reads negative immediately and a consumer
  watching that flag (docs/dasm/roll.asm:426, `tst.b 0x21(a6) / bmi`) bails
  before the frame is spent; a 0x40 goes negative only when its timer expires.
  Hence: 0x40 counts, 0x80 does not.

  Both branches are anchored against blocks whose length was known from another
  direction: Zabel's roll block 0x16E37A is `4/00 x5` then `4/80`, giving 20 --
  exactly the measured slide -- while Aulbath's 0x1DDFA8 terminates on a 0x40
  at frame 12 and gives 24, also exactly measured. A rule anchored on only one
  branch is a coincidence; this one is anchored on both.

  WHAT DOES NOT FOLLOW, and it is what this file was read as saying for months:
  that the first terminator is where the MOVE ends. ANIM_NEW_FLAG going
  negative is a CUE TO A STATE MACHINE, not an end. On a 0x40 the animation
  really is over. On a 0x80 it is not -- the engine follows the pointer and
  keeps playing, and 369 of the 394 non-terminating attack blocks point back
  INSIDE themselves, which is an infinite loop with no end to compute at all.
  So callers must ask `ends_here`, not `block_end`. 394 of 1141 attack blocks
  (34.5%) are affected, from 6.2% of Sasquatch's to 54.1% of Felicia's.

  +0x17 IS NOT A TERMINATOR. It was used as one and it is not: on Morrigan's
  roll-away block 0x17B60C it reads 0xFF on EVERY frame including the first, so
  the walk stopped at frame 0; on blocks where it is never 0xFF the walk ran to
  its runaway guard instead. Neither outcome errored, and one of them published
  a recovery of 12 for a move whose real recovery is 24.

  PURE, BY INJECTION. Every function takes a `read_byte` rather than calling
  memory.readbyte, so the specs drive it with literal blocks -- including
  malformed ones a running game will not produce on demand. That is the same
  reason scripts/state/wakeup-model.lua is pure.

  USE

    local AnimBlock = require 'scripts.state.anim-block'
    local rb = function(a) return memory.readbyte(a) end

    local b = AnimBlock.walk(rb, memory.readdword(base + P.ANIM_FRAME_PTR))
    local ahead = AnimBlock.ahead(rb, ptr, memory.readbyte(base + P.ANIM_TIMER))
]]

local AnimBlock = {}

AnimBlock.FRAME_SIZE = 0x18

AnimBlock.OFF = {
  DURATION = 0x00,
  FLAGS    = 0x01,
  SLOT     = 0x0A,   -- attack-box id; non-zero == an active frame
  -- THE GUARD KIND, and it is the guard predicate of the whole game.
  -- [ROM 2026-08-07] `?_Get-Hit` (0x018230) reads it off the DEFENDER's own
  -- ANIM_FRAME_PTR and branches on it before it looks at any state byte:
  --     0x0182F2  movea.l $1C(a1),a0
  --     0x0182F6  move.b  $0B(a0),d0
  --     0x0182FA  ble.w   $01840C     ; <= 0 (SIGNED) -> HIT
  -- 0 not a guard frame, 1 standing, 2 crouching, 3 air. THE TEST IS SIGNED --
  -- scripts/state/guard.lua owns the predicate and the trap; this is only the
  -- offset, kept beside the other frame-entry fields because that is where a
  -- reader looks for one. Also recorded in scripts/state/memory-map.lua.
  GUARD    = 0x0B,
  MARK     = 0x23 - 0x20,  -- byte 3 of the first long; the per-frame cue
}

--[[ Is this ANIM_FRAME_PTR worth dereferencing at all?

  A PURE PREDICATE, and it is pure so that it is CHECKABLE. Every caller that
  reads a field out of a frame entry has to make this judgement, and the two
  that did made it inline inside a `memory.readbyte` wrapper -- where no spec
  can reach it, so an edit to the condition is silent. It was extracted the
  moment a perturbation of one of those inline tests changed nothing in the
  suite: a check that cannot fail reads exactly like a passing one.

  WHY IT MATTERS MORE FOR SOME FIELDS THAN OTHERS. `walk()` reads a duration
  and a terminator and gets a runaway guard for free -- garbage does not
  terminate. A single-byte read like the guard kind (+0x0B) has no such
  backstop: a byte from anywhere on the bus that happens to be 1, 2 or 3 is
  indistinguishable from a real guard frame, and it would paint "you were
  blocking" over a tick nobody blocked on.

  THE FLOOR IS DELIBERATELY LOW AND THIS IS NOT A ROM-EXTENT CHECK. 0x100 only
  rejects zero, small counters and a pointer sampled mid-write; a plausible-
  looking address inside RAM still passes. Claiming more would be inventing a
  memory map here, and the caller's real defence is that a rejected pointer
  yields NIL rather than a byte -- every module downstream treats a non-byte as
  "not readable" instead of as "not guarding".
]]
function AnimBlock.ptr_plausible(ptr)
  return type(ptr) == "number" and ptr == ptr
     and ptr >= 0x000100 and ptr % 1 == 0
end

-- NAMED FOR WHAT THE ROM DOES, not for what they were once believed to do.
-- The old names were `FLAG_LOOP = 0x40` and `FLAG_STOP = 0x80` and they were
-- exactly inverted; they are not kept as aliases, because an alias for a name
-- that means the opposite of the truth is worse than a broken require.
AnimBlock.FLAG_END  = 0x40   -- end of animation; this frame's duration counts
AnimBlock.FLAG_GOTO = 0x80   -- jump to GOTO_OPERAND; this frame's does not

-- Where the 0x80 jump operand lives: the longword at the terminator record's
-- own +0x18, i.e. where the NEXT record would have begun. `movea.l 0x18(a0),a0`
-- at 0x015078. [ROM]
AnimBlock.GOTO_OPERAND = 0x18

-- A RUNAWAY GUARD, NOT A LENGTH. A block that does not terminate inside this
-- many frames is a MISREAD POINTER, not a long block, and the difference
-- matters: falling out of the loop and summing 64 frames of whatever followed
-- in ROM produced a clean, plausible, entirely invented answer once already.
-- `walk` reports `terminator = nil` there and callers must treat that as
-- "cannot say", never as a short block.
AnimBlock.MAX_FRAMES = 64

local function band(a, b)
  -- Lua 5.1 has no bitops and the emulator's LuaJIT `bit` is not reliably
  -- present off-emulator. Exact for the byte values here.
  local r, bitv = 0, 1
  while bitv <= a and bitv <= b do
    if (math.floor(a / bitv) % 2 == 1) and (math.floor(b / bitv) % 2 == 1) then
      r = r + bitv
    end
    bitv = bitv * 2
  end
  return r
end

AnimBlock.band = band

-- ---------------------------------------------------------------------
-- The walk
-- ---------------------------------------------------------------------

-- Walk a block from `ptr` (which must be a FRAME BOUNDARY, not a byte inside
-- one) and return every frame up to and including the terminator.
--
--   {
--     frames = { {dur=, slot=, flags=, mark=, addr=, counts=}, ... },
--     terminator = 0x40 | 0x80 | nil,
--     total  = ticks in the block, terminator's duration included only when
--              it is a 0x40,
--     ends   = TRUE ONLY FOR A 0x40. The single most important field here.
--     next_ptr = for a 0x80, the block the engine jumps to. nil otherwise.
--     loops  = true when next_ptr points back inside the frames just walked,
--              which makes the animation an infinite cycle with NO end.
--   }
--
-- `counts` is per frame so a caller never has to re-apply the asymmetry.
-- `terminator = nil` means the guard was hit: cannot say.
--
-- `ends` EXISTS BECAUSE `total` CANNOT CARRY THAT NEWS. Both terminators
-- produce a perfectly good tick count, so a caller reading only the number has
-- no way to tell "the animation is over after this" from "the animation
-- reaches here and then carries on somewhere else". phase-model.lua published
-- the second as the first for every special in the game.
function AnimBlock.walk(read_byte, ptr)
  if type(read_byte) ~= "function" then return nil end
  if type(ptr) ~= "number" or ptr <= 0 then return nil end

  local frames, terminator, total = {}, nil, 0
  local next_ptr = nil
  for i = 0, AnimBlock.MAX_FRAMES - 1 do
    local at    = ptr + i * AnimBlock.FRAME_SIZE
    local dur   = read_byte(at + AnimBlock.OFF.DURATION)
    local flags = read_byte(at + AnimBlock.OFF.FLAGS)
    if type(dur) ~= "number" or type(flags) ~= "number" then return nil end

    local goto_ = band(flags, AnimBlock.FLAG_GOTO) ~= 0
    local end_  = band(flags, AnimBlock.FLAG_END)  ~= 0
    -- GOTO IS TESTED FIRST, and the order is load-bearing rather than
    -- stylistic: a frame carrying both bits jumps, because the ROM's own test
    -- is the byte's SIGN (`bmi` at 0x01506A, before the `btst #6` at 0x01506C)
    -- and 0xC0 is negative. Testing the end bit first would take the wrong arm.
    local counts = not goto_

    frames[#frames + 1] = {
      addr   = at,
      dur    = dur,
      flags  = flags,
      slot   = read_byte(at + AnimBlock.OFF.SLOT),
      mark   = read_byte(at + AnimBlock.OFF.MARK),
      counts = counts,
    }
    if counts then total = total + dur end

    if goto_ then
      terminator = AnimBlock.FLAG_GOTO
      -- The jump operand. Composed from four byte reads rather than a
      -- readdword so this stays pure by injection like everything else here --
      -- a spec drives it with a literal block and no emulator.
      local o = at + AnimBlock.GOTO_OPERAND
      local b0, b1, b2, b3 = read_byte(o), read_byte(o + 1),
                             read_byte(o + 2), read_byte(o + 3)
      if type(b0) == "number" and type(b1) == "number"
         and type(b2) == "number" and type(b3) == "number" then
        next_ptr = b0 * 0x1000000 + b1 * 0x10000 + b2 * 0x100 + b3
      end
      break
    end
    if end_ then terminator = AnimBlock.FLAG_END break end
  end

  -- No terminator inside the guard: a misread pointer. Say nothing rather than
  -- return a sum over 64 frames of unrelated ROM.
  if not terminator then
    return { frames = frames, terminator = nil, total = nil, ends = false }
  end

  -- Does the jump land back inside the frames just walked? Then the animation
  -- is a cycle and has no end at all -- 369 of the 394 non-terminating attack
  -- blocks are this shape, so it is the common case, not the exotic one.
  local loops = false
  if next_ptr then
    local lo = ptr
    local hi = ptr + #frames * AnimBlock.FRAME_SIZE
    loops = next_ptr >= lo and next_ptr < hi
  end

  return { frames = frames, terminator = terminator, total = total,
           ends = terminator == AnimBlock.FLAG_END,
           next_ptr = next_ptr, loops = loops }
end

-- Memoised by pointer. A block's bytes are ROM and do not change, so walking
-- the same address twice is pure waste on a per-tick hook.
--
-- ONLY SUCCESSFUL WALKS ARE CACHED. Caching a nil-terminator result would
-- freeze a transient bad pointer -- a cursor sampled mid-write, say -- into a
-- permanent "cannot say" for that address.
local cache = {}

function AnimBlock.cached(read_byte, ptr)
  local hit = cache[ptr]
  if hit then return hit end
  local b = AnimBlock.walk(read_byte, ptr)
  if b and b.terminator then cache[ptr] = b end
  return b
end

function AnimBlock.forget() cache = {} end

-- ---------------------------------------------------------------------
-- What is AHEAD of the cursor
-- ---------------------------------------------------------------------

-- The live question is never "how long is this move" -- it is "what is left".
-- `ptr` is the CURRENT frame record (ANIM_FRAME_PTR) and `timer` is
-- ANIM_TIMER, the ticks left in that frame.
--
--   {
--     active_now  = the current frame carries an attack box,
--     slot        = its box id, or nil,
--     startup     = ticks until the next active frame begins, nil if none
--                   is ahead and none is running,
--     windows     = { {start=, ticks=, boxes={id,...}}, ... } from NOW,
--     recovery    = ticks after the last active frame ends,
--     remaining   = ticks left in the block from now, by the DURATION SUM,
--     block_end   = ticks until the cursor LEAVES THIS BLOCK. NOT the end of
--                   the move, and not the end of the animation unless
--                   `ends_here` -- see below,
--     ends_here   = the animation is genuinely OVER at `block_end` (a 0x40),
--     next_ptr    = for a 0x80, the block the engine jumps to,
--     loops       = that jump lands back inside this block: no end exists,
--     truncated   = the walk hit its guard; every figure above is nil,
--   }
--
-- `block_end` WITHOUT `ends_here` IS A TRAP, and it is the one this module
-- shipped. `block_end` is when ANIM_NEW_FLAG first goes negative, which is a
-- CUE to whichever state machine is watching -- the roll handler answers it by
-- leaving, an attack handler may answer it by loading the next animation of the
-- same move, and a looping animation just carries on. Only a 0x40 means the
-- animation is over. Read `ends_here` before you believe `block_end`.
--
-- `remaining` AND `block_end` ARE TWO NUMBERS AND NEED TWO NAMES.
--
-- [MEASURED 2026-08-04] A frame whose flags carry 0x40 dwells its duration
-- PLUS ONE. Seen two independent ways: verify_anim_dwell.lua scored 17 of 17
-- loop-back terminators at exactly +1 across Morrigan, Demitri and Zabel, and
-- verify_phase_lanes.lua then found every attack projection short by exactly
-- one against the observed length of the move.
--
-- The mechanism is visible in the stream. An interior frame's ANIM_TIMER counts
-- 3, 2, 1 and the cursor moves -- three ticks, never reaching 0. A 0x40
-- terminator counts 5, 4, 3, 2, 1, 0 -- six ticks for a duration of five. The
-- loop-back handling costs the tick where the timer reads 0.
--
-- So `block_end` is what an ATTACKER wants (when does this move stop being a
-- move) and `remaining` is the duration sum, which is what the wakeup phase
-- constants are anchored on. Collapsing them is the mistake wakeup-model.lua
-- already made once and had to undo by splitting `recovery_ticks` from
-- `recovery_phase_ticks`: a phase that tests its exit BEFORE animating can
-- leave before that extra tick is ever spent, so the same frame legitimately
-- costs a different number of ticks to two different consumers.
--
-- No +1 for a 0x80 terminator: that frame is never spent at all.
--
-- Offsets are from the current tick, which is what a lane wants: `start` is
-- how many ticks from now the window opens.
--
-- THE CURRENT FRAME CONTRIBUTES `timer`, NOT ITS FULL DURATION. Using the full
-- duration over-states everything ahead by however much of the frame has
-- already been spent, and the error is invisible on a 1-tick frame and up to
-- 23 ticks on Bishamon's roll.
function AnimBlock.ahead(read_byte, ptr, timer)
  local b = AnimBlock.cached(read_byte, ptr)
  if not b then return nil end
  if not b.terminator then
    return { truncated = true }
  end

  -- The cache is keyed on the cursor, so frames[1] IS the current frame.
  local cur = b.frames[1]
  if not cur then return nil end

  -- A timer larger than the frame's own duration means the two were sampled
  -- across a write, or the pointer is not a frame boundary. Clamp rather than
  -- project a window that starts in the past.
  local left = timer
  if type(left) ~= "number" or left < 0 or left > cur.dur then left = cur.dur end

  local out = {
    active_now = (cur.slot or 0) ~= 0,
    slot       = ((cur.slot or 0) ~= 0) and cur.slot or nil,
    windows    = {},
    remaining  = nil,
    block_end  = nil,
    startup    = nil,
    recovery   = nil,
    truncated  = false,
    -- Carried straight out of the walk. These are the fields a caller must
    -- consult before treating `block_end` as an end.
    ends_here  = b.ends or false,
    next_ptr   = b.next_ptr,
    loops      = b.loops or false,
  }

  -- Elapsed time from NOW to the start of frame i (1-based), where frame 1
  -- contributes `left` and the rest their full duration.
  local at, spans = 0, {}
  for i, f in ipairs(b.frames) do
    local d = (i == 1) and left or f.dur
    spans[i] = { start = at, ticks = f.counts and d or 0, slot = f.slot or 0 }
    if f.counts then at = at + d end
  end
  out.remaining = at
  -- The END terminator's extra tick. UNIFORM -- it applies whether that frame
  -- is still ahead or is the one under the cursor.
  --
  -- A `#b.frames > 1` guard was here first, on the theory that sitting ON the
  -- terminator meant `left` already carried the tick. It does not, and the live
  -- run said so: 11 of 77 ticks came out one short and every one of them was
  -- late in the move, which is exactly the stretch spent on the terminator.
  --
  -- ANIM_TIMER on a 0x40 frame counts 5, 4, 3, 2, 1, 0 -- so when it reads t
  -- there are t+1 ticks left on that frame, not t. The +1 is the tick where it
  -- reads 0, and that tick exists no matter where the cursor is when you ask.
  out.block_end = at
  if b.terminator == AnimBlock.FLAG_END then out.block_end = at + 1 end

  local i = 1
  while i <= #spans do
    if spans[i].slot == 0 or spans[i].ticks == 0 then
      i = i + 1
    else
      local j, boxes, ticks = i, {}, 0
      while j <= #spans and spans[j].slot ~= 0 and spans[j].ticks > 0 do
        if boxes[#boxes] ~= spans[j].slot then boxes[#boxes + 1] = spans[j].slot end
        ticks = ticks + spans[j].ticks
        j = j + 1
      end
      out.windows[#out.windows + 1] =
        { start = spans[i].start, ticks = ticks, boxes = boxes }
      i = j
    end
  end

  if #out.windows > 0 then
    local first, last = out.windows[1], out.windows[#out.windows]
    -- Startup is only meaningful while nothing is active yet. Mid-window it is
    -- zero by definition, and reporting the gap to the NEXT window under the
    -- name "startup" is how a multi-hit move would claim to be starting up in
    -- the middle of itself.
    if not out.active_now and first.start > 0 then out.startup = first.start end
    out.recovery = out.remaining - (last.start + last.ticks)
  else
    -- No attack box ahead. For a hurt or movement block that is the normal
    -- case and `remaining` is the whole answer; there is no recovery to name
    -- because there was no active window to recover from.
    out.recovery = nil
  end

  return out
end

return AnimBlock
