--[[
  VSAV's internal frameskip, decoded from ROM rather than sampled.

  The game decides per tick whether to skip drawing, and the rule is a
  bit-pattern lookup. From the Ghidra annotations plus the actual
  instructions at 0x008E4C (dumped and hand-decoded -- the annotation
  comment is close but not exact, see NOTE below):

      8E4C  MOVE.B (A5+$0116),D0    D0 = game_speed  (0xFF8116)
      8E50  ANDI.W #$000F,D0        masked to 0-15   -> 16 entries
      8E54  LSL.W  #2,D0            x4               -> LONGWORD table
      8E56  MOVE.L (PC,D0.W,$14),D0 base 0x8E58+0x14 =  0x8E6C
      8E5A  MOVE.B (A5+$0081),D1    D1 = frame counter (0xFF8081)
      8E5E  ANDI.W #$001F,D1        masked to 0-31   -> MOD 32
      8E62  BTST   D1,D0
      8E64  BEQ    +4
      8E66  ST     (A5+$0118)       0xFF8118 = 0xFF  -> skip this frame

  So: skip = bit (frame_counter % 32) of PATTERNS[game_speed % 16].

  NOTE, and worth pushing back to vsav-knowledge: the annotation at
  0x008E5E reads "D1 = D1 % (frameskip_pattern.length() - 1) (limits to
  0-31)". The instruction is ANDI.W #$001F, i.e. mod 32, not mod 31.
  The difference matters -- with mod 32 a pattern like 0x22222222 tiles
  the cycle EXACTLY (every 4th tick), whereas mod 31 would make it drift
  and produce an irregular cadence that is not what the hardware does.
  Assuming 31 is what made an earlier analysis compute 8/31 = 0.258 for
  a rate that is really 8/32 = 0.250.

  WHY THIS IS USEFUL, beyond documentation: a skipped tick's state is
  never given a frame of its own. For a training tool that is a real
  blind spot -- a hitbox that exists only during a skipped tick is never
  drawn -- and knowing the pattern means it can be predicted rather than
  discovered by accident.

  THE CONSEQUENCE, MEASURED: the logic clock RUNS FASTER THAN THE FRAME
  CLOCK. A skipped tick is computed in addition to the drawn one inside
  the same emulated frame, so 0xFF8081 advances more than once per frame
  above speed 0. Measured over 64 emulated frames via
  fbneo-rr/dev-scripts/spec_vsav_timeline_stress.lua:

      speed 0:  64 frames -> 64 ticks   (1.000)   skip flag set  0/64
      speed 8:  64 frames -> 85 ticks   (1.328)   skip flag set 22/64

  i.e. 4 ticks per 3 drawn frames at "turbo 3", and `frames +
  skip-flagged` accounts for the tick count exactly. Anything sampling
  once per emulated frame therefore MISSES a quarter of the game's
  ticks at speed 8 -- which is what frameskip-service.lua exists to
  avoid, and what fbneo-rr's C++ timeline recorder currently does not
  (docs/vsav-timeline-recorder-findings.md over there).

  Mind the denominator, per CLAUDE.md: the per-TICK skip rate at speed 8
  is 8/32 = 0.250, but measured per emulated frame it is 22/64 = 0.344.
  Both are right about different things; comparing one to the other is
  what sent an earlier investigation hunting a decoding bug.

  Regenerate/audit with tools/frameskip_from_rom.py.
]]

local Frameskip = {}

-- ROM 0x8E6C, 16 longwords. Bit N set means "skip the tick where
-- frame_counter % 32 == N".
Frameskip.PATTERNS = {
  [0]  = 0x00000000,   -- never skip: every tick is drawn
  [1]  = 0x00008000,   -- run 31 skip 1
  [2]  = 0x02000200,   -- run 15 skip 1
  [3]  = 0x00808080,   -- run 9 skip 1
  [4]  = 0x08080808,   -- run 7 skip 1
  [5]  = 0x08208421,   -- 6 of 32, spread unevenly
  [6]  = 0x10841084,   -- 6 of 32
  [7]  = 0x21108844,   -- 7 of 32
  [8]  = 0x22222222,   -- run 3 skip 1   <- "turbo 3"
  [9]  = 0x44889122,   -- 9 of 32
  [10] = 0x92449244,   -- 10 of 32
  [11] = 0x4924A492,   -- 11 of 32
  [12] = 0x29292929,   -- 12 of 32
  [13] = 0x4A52A529,   -- 13 of 32
  [14] = 0x55555555,   -- run 1 skip 1 (every other tick)
  [15] = 0x55555555,
}

Frameskip.ROM_BASE = 0x8E6C
Frameskip.SPEED_ADDR = 0xFF8116     -- masked to 0-15 by the game
Frameskip.COUNTER_ADDR = 0xFF8081   -- masked to 0-31 by the game
Frameskip.FLAG_ADDR = 0xFF8118      -- 0xFF once the decision is "skip"

local function bit_at(pattern, n)
  -- Lua 5.1 has no bitops and the emulator's LuaJIT `bit` is not always
  -- present off-emulator, so do it arithmetically: exact for the 32-bit
  -- values here.
  return math.floor(pattern / 2 ^ n) % 2 == 1
end

-- Will the tick with this frame counter be skipped at this speed?
-- Pure: give it the two numbers, no memory reads, so it is testable and
-- can answer questions about ticks other than the current one.
function Frameskip.will_skip(speed, frame_counter)
  local pattern = Frameskip.PATTERNS[speed % 16]
  if not pattern then return nil end
  return bit_at(pattern, frame_counter % 32)
end

-- WHICH OF THE NEXT `n` TICKS WILL NOT BE DRAWN.
--
-- Offsets from now: 0 is this tick, 1 the next. Returns a list, empty at speeds
-- that skip nothing, and nil when the speed has no known pattern -- nil and
-- empty mean different things and a caller must not collapse them, since an
-- empty list claims "all of these are drawn".
--
-- WHY THIS IS ANSWERABLE AT ALL: the pattern is a fixed 32-bit mask indexed by
-- the frame counter, so a future tick's fate is a lookup, not a prediction. It
-- is what lets the timeline shade the ticks a player will never be shown --
-- during which a reversal window can open and close with nothing on screen.
--
-- The counter is the GAME's (0xFF8081), which advances once per logic tick, so
-- the caller must pass a tick counter and not a frame count. Those differ by
-- up to a factor of two at turbo, which is the entire reason this exists.
function Frameskip.upcoming_skips(speed, frame_counter, n)
  if not Frameskip.PATTERNS[speed % 16] then return nil end
  local out = {}
  for i = 0, (n or 0) - 1 do
    if Frameskip.will_skip(speed, frame_counter + i) then
      out[#out + 1] = i
    end
  end
  return out
end

-- How many of the 32 ticks are skipped at this speed.
function Frameskip.skips_per_cycle(speed)
  local pattern = Frameskip.PATTERNS[speed % 16]
  if not pattern then return nil end
  local n = 0
  for i = 0, 31 do if bit_at(pattern, i) then n = n + 1 end end
  return n
end

-- Skip rate per TICK, and the rate at which a DRAWN frame will see the
-- logic counter jump by 2. These are different numbers and confusing
-- them is easy: at "turbo 3" the per-tick skip rate is 1/4 = 0.250,
-- while 1 in 3 DRAWN frames follows a skipped tick, so a probe sampling
-- once per drawn frame sees 0.333. Both are correct; they have
-- different denominators.
function Frameskip.rates(speed)
  local skips = Frameskip.skips_per_cycle(speed)
  if not skips then return nil end
  local drawn = 32 - skips
  return {
    skips = skips,
    drawn = drawn,
    per_tick = skips / 32,
    per_drawn_frame = drawn > 0 and (skips / drawn) or nil,
  }
end

-- The ticks skipped in one 32-tick cycle, in order -- for anyone asking
-- "which states never get shown".
function Frameskip.skipped_ticks(speed)
  local pattern = Frameskip.PATTERNS[speed % 16]
  if not pattern then return nil end
  local out = {}
  for i = 0, 31 do if bit_at(pattern, i) then out[#out + 1] = i end end
  return out
end

return Frameskip
