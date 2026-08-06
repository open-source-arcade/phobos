--[[
  Does the reversal-list marking work against REAL RAM?

      lemalta test --alongside \
        --lua scripts/probes/moves/verify_move_eligibility.lua \
        --log verify_move_eligibility.log \
        --marker MOVE_ELIGIBILITY_DONE --timeout 180

  WHY THIS EXISTS. `scripts/state/move-conditions.lua` had zero callers until
  the reversal lists in `scripts/ui/menu/tree.lua` started marking their
  entries, and `MoveConditions.context()` -- the one function in it that
  touches the emulator -- has never executed against a running game. Every
  spec, old and new, stubs `memory`. So the offline suite proves the decision
  logic transforms a table correctly and proves NOTHING about whether the
  table is built from the right bytes. That is exactly the gap
  `scripts/dev/moves-state.lua`'s own header describes for the moves panel.

  A wrong offset here is invisible in the menu: a move that should mark `!`
  simply does not, which looks identical to a move with nothing to declare.

  WHAT IS ASSERTED, and what a wrong result looks like.

  1. context() reads plausibly. Meter stocks in 0..10 (memory-map.lua's own
     stated range for +0x109), taunts in 0..255, distance a non-negative
     number, and the four booleans actually booleans. A garbage offset shows
     up here as an out-of-range stock count.

  2. THE CONTROLLED FLIP, which is the check that can actually fail. Sasquatch
     declares `min_meter_stocks = 1` on Big Banana and nothing at all on Big
     Typhoon. With METER_STOCKS written to 0, Big Banana must mark `!` and Big
     Typhoon must mark `""`. With it written to 3, Big Banana must fall to
     `*` (its remaining `self_airborne = false` is situational) and Big
     Typhoon must STILL mark `""`.

     Big Typhoon is the control and it is what makes the rest interpretable:
     if both moves flip together, the marking is tracking something other
     than the declared condition, and if neither flips the probe has read a
     byte the write never reached.

  3. Non-vacuity. At least 6 of Sasquatch's reversal moves must carry
     conditions at all. A require that resolved to an empty table would sail
     through every assertion above by testing nothing, and that is what a
     probe pressing nothing looks like.

  Writing METER_STOCKS is a harness setup, not a simulated input -- the
  training mode already offers `p1_instant_meter_refill`, which writes the
  same bank. The original byte is put back before the run finishes.

  MEASURED 2026-08-06, first run, clean rig: SUMMARY: 10 passed, 0 failed.
  METER_STOCKS 0 -> 3 flips Big Banana ! -> * while Big Typhoon (no conditions)
  stays unmarked throughout, and the byte is restored.

  A PASS IS EXACTLY THIS, in scripts/probes/moves/verify_move_eligibility.log:

      # ok   meter stocks read in range
      # ok   taunts remaining read in range
      # ok   distance is a non-negative number
      # ok   context booleans are booleans
      # ok   at least 6 Sasquatch reversal moves declare conditions
      # ok   0 meter: Big Banana marks !
      # ok   0 meter: Big Typhoon (control, no conditions) is unmarked
      # ok   3 meter: Big Banana falls back to *
      # ok   3 meter: Big Typhoon (control) is still unmarked
      # ok   METER_STOCKS restored
      SUMMARY: 10 passed, 0 failed
      MOVE_ELIGIBILITY_DONE

  Anything else is a real result. In particular "0 meter: Big Banana marks !"
  passing while "3 meter: Big Banana falls back to *" fails means the write
  did not land or the read is cached, NOT that the model is wrong -- check
  the `# meter now` lines the run logs on either side of each write first.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local MoveConditions = require 'scripts.state.move-conditions'
local MoveEligibility = require 'scripts.state.move-eligibility'
local CharMoves = require 'scripts.state.charMoves'

local P = MemoryMap.Player
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE

local run = Dev.begin{
  title = "move-conditions/move-eligibility against live RAM (Sasquatch)",
  log = "verify_move_eligibility.log",
  marker = "MOVE_ELIGIBILITY_DONE",
  -- Dev.begin derives "P1 must be Sasquatch" from this filename, which is the
  -- guard against measuring another character's move table entirely.
  savestate = "../dev-scripts/savestates/vsavj_p1_sasquatch.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local METER_ADDR = P1 + P.METER_STOCKS
local original_meter = memory.readbyte(METER_ADDR)
log(("# METER_STOCKS @ 0x%06X reads %d before any write"):format(
  METER_ADDR, original_meter))

-- ---------------------------------------------------------------------
-- 1. Does context() read plausible bytes at all?
-- ---------------------------------------------------------------------

local ctx = MoveConditions.context(P1, P2)
log(("# context: stocks=%s taunts=%s distance=%s airborne=%s blocking=%s " ..
     "dashing=%s opp_airborne=%s"):format(
  tostring(ctx.self_meter_stocks), tostring(ctx.self_taunts_remaining),
  tostring(ctx.distance), tostring(ctx.self_airborne),
  tostring(ctx.self_blocking), tostring(ctx.self_dashing),
  tostring(ctx.opponent_airborne)))

Dev.check(run,
  type(ctx.self_meter_stocks) == "number"
    and ctx.self_meter_stocks >= 0 and ctx.self_meter_stocks <= 10,
  "meter stocks read in range")
Dev.check(run,
  type(ctx.self_taunts_remaining) == "number"
    and ctx.self_taunts_remaining >= 0 and ctx.self_taunts_remaining <= 255,
  "taunts remaining read in range")
Dev.check(run,
  type(ctx.distance) == "number" and ctx.distance >= 0,
  "distance is a non-negative number")
Dev.check(run,
  type(ctx.self_airborne) == "boolean" and type(ctx.self_blocking) == "boolean"
    and type(ctx.self_dashing) == "boolean"
    and type(ctx.opponent_airborne) == "boolean",
  "context booleans are booleans")

-- ---------------------------------------------------------------------
-- 2/3. The controlled flip, plus the non-vacuity guard
-- ---------------------------------------------------------------------

-- Read the move table the way a caller with a base address should, rather
-- than requiring one character's file: charMoves owns which character is
-- loaded, and a hardcoded require would keep passing on the wrong savestate.
local moves = CharMoves.moves_for(P1) or {}
local by_name, conditioned = {}, 0
for _, move in ipairs(moves) do
  if move.isReversalMove then
    by_name[move.name] = move
    local n = 0
    for _ in pairs(move.conditions or {}) do n = n + 1 end
    if n > 0 then conditioned = conditioned + 1 end
  end
end
log(("# %d reversal moves, %d of them conditioned"):format(
  (function() local c = 0 for _ in pairs(by_name) do c = c + 1 end return c end)(),
  conditioned))
Dev.check(run, conditioned >= 6,
  "at least 6 Sasquatch reversal moves declare conditions")

local GATED, CONTROL = "Big Banana", "Big Typhoon"

local function mark_of(name)
  local move = by_name[name]
  if not move then return nil end
  return MoveEligibility.mark(move.conditions, MoveConditions.context(P1, P2))
end

local function set_meter(n)
  memory.writebyte(METER_ADDR, n)
  -- Let the write settle before reading back through context(): a read on the
  -- same frame as the write is the classic way to measure the old value and
  -- conclude the model is wrong.
  emu.frameadvance()
  log(("# meter now %d (wrote %d)"):format(memory.readbyte(METER_ADDR), n))
end

set_meter(0)
Dev.check(run, mark_of(GATED) == MoveEligibility.MARK_UNMET,
  "0 meter: " .. GATED .. " marks " .. MoveEligibility.MARK_UNMET)
Dev.check(run, mark_of(CONTROL) == "",
  "0 meter: " .. CONTROL .. " (control, no conditions) is unmarked")

set_meter(3)
Dev.check(run, mark_of(GATED) == MoveEligibility.MARK_SITUATIONAL,
  "3 meter: " .. GATED .. " falls back to " .. MoveEligibility.MARK_SITUATIONAL)
Dev.check(run, mark_of(CONTROL) == "",
  "3 meter: " .. CONTROL .. " (control) is still unmarked")

memory.writebyte(METER_ADDR, original_meter)
emu.frameadvance()
Dev.check(run, memory.readbyte(METER_ADDR) == original_meter,
  "METER_STOCKS restored")

Dev.finish(run)
