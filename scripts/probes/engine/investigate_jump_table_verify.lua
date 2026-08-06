--[[
  Verify the per-character jump table at 0x000BDB7A against the running game.

  Jump_StartUp (0x027A34) computes, from the character id at +0x382:

      D0 = id*3         ADD.W D0,D0 / ADD.W D2,D0
      D0 = D0 << 4      LSL.W #4,D0        -> id * 48
      D0 = D0 + D1      + 0x00 / 0x10 / 0x20   (neutral / forward / back)
      A0 = 0x000BDB7A + D0

  then loads four longwords and stores them, NOT in the order they are read:

      MOVE.L (A0)+,D0  -> +0x40   (negated when facing left)
      MOVE.L (A0)+,D1  -> +0x48   (negated when facing left)
      MOVE.L (A0)+,      +0x44
      MOVE.L (A0),       +0x4C

  So the record is {X vel, X accel, Y vel, Y accel} in memory order
  +0x40/+0x48/+0x44/+0x4C. That interleave is the kind of thing that is easy
  to get backwards from a listing, which is exactly why this exists: the ROM
  says Demitri (id 1) neutral jump is Y vel 507904 and Y accel -24576, so the
  running game must show those bytes or the decode is wrong.

  CLAUDE.md's rule is to check every address against the ROM before
  publishing. This is the same rule pointed the other way -- check the ROM
  reading against the machine -- and it is the cheap half, because a wrong
  stride or a wrong char-id mapping still produces a plausible table.

  Driven with spec.rollout so the input is guaranteed to land; the previous
  attempt to observe a jump live failed because it never did (§5.1).

    lemalta test --alongside --lua scripts/probes/engine/investigate_jump_table_verify.lua \
      --log jump_table_verify.log --marker JUMPTAB_DONE --timeout 150

  Log lands at scripts/probes/engine/jump_table_verify.log.

  EXPECT: `SUMMARY: 11 passed, 0 failed` -- one char-id check, then per
  direction one "rollout restored" plus four value comparisons. Committed
  run: scripts/jump_table_verify.log, 2026-07-31 (the pre-move location; a
  fresh run writes beside this file). `[MEASURED]`

      # P1 char_id = 1
      # neutral (dir 8): airborne first at step 4
      #   live  +0x40           0  +0x48        0  +0x44  507904  +0x4C  -24576
      # forward (dir 9): airborne first at step 4
      #   live  +0x40      262144  +0x48    -1280  +0x44  516096  +0x4C  -24576
      SUMMARY: 11 passed, 0 failed

  Every live column equals its ROM column. docs/character-move-data.md
  records the same run as `[VERIFIED]`: 8 of 8 values matched, which
  confirms the base 0x000BDB7A, the 48-byte stride, the 16-byte sub-entry,
  the word->offset interleave and the char-id mapping at once.

  THE NON-VACUITY CHECK is the takeoff search, not a counter: `t` is the
  first rollout step where AIR_STATE goes non-zero, and if no step ever does,
  the run fails on "the player left the ground" instead of comparing a
  grounded row against the table. Without it a jump that never happened
  would silently compare 0/0/0/0 and the ROM row would "disagree" for an
  entirely uninteresting reason.

  DENOMINATOR: rollout STEPS, not frames and not stream emissions. Step 4 is
  four machine steps after the anchor, which is Demitri's prejump window --
  the same figure docs/character-move-data.md's prejump table gives for
  char_id 1. Nothing here is sampled on the frameskip clock, so the 1-to-2
  tick ambiguity does not apply.

  FAIL LOOKS LIKE:
    * "airborne first at step nil" and `SUMMARY: 3 passed, 2 failed`. The
      rollout ran, the input plan did not produce a jump, and the ROM
      comparison never happened -- the §5.1 failure this file was built to
      avoid, back again.
    * a live column reading 4294942720 where the ROM says -24576. That is
      the SIGN trap named above, not a decode error: a size=4 watch returns
      signed on this 32-bit build. Do not "fix" it by converting to
      unsigned; that is what produced two false failures on the first run.
    * "# P1 char_id = 5" with four mismatches. The rig is Morrigan and EXPECT
      holds Demitri's rows. The char-id check catches this at the top, which
      is why it is asserted rather than assumed.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "the jump table at 0x0BDB7A predicts the running game",
  log = "jump_table_verify.log", marker = "JUMPTAB_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end

if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
  Dev.check(run, false, "spec.rollout exists")
  Dev.finish(run) return
end

local P  = MemoryMap.Player
local P1 = MemoryMap.P1_BASE

local WATCH = {
  { addr = P1 + P.AIR_STATE, size = 1 },  -- 1
  { addr = P1 + 0x40,        size = 4 },  -- 2 X velocity
  { addr = P1 + 0x48,        size = 4 },  -- 3 X acceleration
  { addr = P1 + 0x44,        size = 4 },  -- 4 Y velocity
  { addr = P1 + 0x4C,        size = 4 },  -- 5 Y acceleration
}
local STEPS = 40

-- The rig is Demitri. Read the id live rather than assuming it -- CLAUDE.md
-- records a whole run wasted on an inverted char_id table.
local char_id = memory.readbyte(P1 + P.CHAR_ID)
run.log(("# P1 char_id = %d"):format(char_id))
Dev.check(run, char_id == 1, ("P1 is Demitri, char_id 1 (got %d)"):format(char_id))

-- Straight out of the ROM table, rows for id 1.
local EXPECT = {
  neutral = { dir = 8, xv = 0,      xa = 0,     yv = 507904, ya = -24576 },
  forward = { dir = 9, xv = 262144, xa = -1280, yv = 516096, ya = -24576 },
}

-- A size=4 watch comes back SIGNED. FBNeo is a 32-bit build, so lua_Integer
-- is 32-bit and an unsigned 0xFFFFA000 arrives as -24576 rather than
-- 4294942720. Compare against the signed value; converting to unsigned "to be
-- safe" is what made the first run of this file report two false failures
-- while every byte actually matched.
local function col(r, i) local o = {} for s = 1, #r.rows do o[s] = r.rows[s][i] end return o end

local function hold(dir, n)
  local rows = {}
  for i = 1, n do rows[i] = { p1 = { dir = dir } } end
  return rows
end

for name, e in pairs(EXPECT) do
  local r = spec.rollout{ steps = STEPS, watch = WATCH, inputs = hold(e.dir, STEPS) }
  Dev.check(run, r.restored, ("%s: rollout restored"):format(name))

  -- Find the takeoff tick: first step where AIR_STATE is non-zero. The
  -- velocities are written by Jump_StartUp at that moment and then integrated
  -- away, so sampling later would read a decayed value and "disagree" with
  -- the ROM for an entirely uninteresting reason.
  local air = col(r, 1)
  local t
  for i, v in ipairs(air) do if v ~= 0 then t = i break end end
  run.log(("# %s (dir %d): airborne first at step %s"):format(name, e.dir, tostring(t)))
  if not t then
    Dev.check(run, false, ("%s: the player left the ground"):format(name))
  else
    local xv, xa = r.rows[t][2], r.rows[t][3]
    local yv, ya = r.rows[t][4], r.rows[t][5]
    run.log(("#   live  +0x40 %11d  +0x48 %11d  +0x44 %11d  +0x4C %11d")
      :format(xv, xa, yv, ya))
    run.log(("#   ROM   +0x40 %11d  +0x48 %11d  +0x44 %11d  +0x4C %11d")
      :format(e.xv, e.xa, e.yv, e.ya))
    -- Y velocity and Y acceleration are the load-bearing pair: they are not
    -- negated by facing, so they must match the table exactly.
    Dev.check(run, yv == e.yv,
      ("%s: Y velocity matches the ROM table (%d vs %d)"):format(name, yv, e.yv))
    Dev.check(run, ya == e.ya,
      ("%s: Y acceleration matches the ROM table (%d vs %d)"):format(name, ya, e.ya))
    Dev.check(run, xv == e.xv,
      ("%s: X velocity matches the ROM table (%d vs %d)"):format(name, xv, e.xv))
    Dev.check(run, xa == e.xa,
      ("%s: X acceleration matches the ROM table (%d vs %d)"):format(name, xa, e.xa))
  end
end

run.log("# INTERPRETATION")
run.log("#   A match confirms the table base 0x000BDB7A, the 48-byte stride,")
run.log("#   the 16-byte neutral/forward/back sub-entry, the word->offset")
run.log("#   interleave, and the char_id mapping -- all four at once. Any one")
run.log("#   of them wrong would produce a plausible number that is not this")
run.log("#   number.")

Dev.finish(run)
