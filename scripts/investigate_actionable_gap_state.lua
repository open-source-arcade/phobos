--[[
  WHAT IS THE DEFENDER DOING during the gap between block-stun hitting 0 and
  being able to act again? (8/13/16 ticks for lp/mp/hp -- Phase 26.)

  This is the timeline's only `estimate` segment and the last unexplained
  mechanism in the block sequence. Phase 24 guessed it lived in one of Status
  1's other states; that is disproved -- all ten are named on the wiki (throws,
  win poses, intro, curse, time-up) and none is a recovery state, and Status 1
  demonstrably STAYS at 0x02 through the gap.

  Static approach exhausted first, and it ran out:
    - 0x025FBA RecoverFromHitstun is the EXIT routine, not the countdown. It
      sets THROW_INVULN_TIMER := 5 (independently confirming the wiki's "throw
      invincibility ends 5 frames after recovery"), adds 5 to REVERSAL, clears
      the ground-roll flag, then dispatches to neutral/crouch/recovery.
    - It has ZERO direct callers: a scan of the whole true image below
      0x100000 for jsr.l/jmp.l/bsr.w/bsr.b to it found none. It is a
      jump-table target, and the tables are self-relative 16-bit offsets, so
      the address does not appear in them literally.
  So the caller's guard condition -- the thing that actually encodes the
  duration -- is not reachable by searching for the address.

  HYPOTHESIS, from Phase 21: recovery is not a timer field at all, it is the
  ANIMATION. SetPlayerAnimation (0x015092) loads animation frame +0x00 into
  the per-frame timer, and attack startup/active/recovery were already shown to
  be sums of frame durations rather than any stored constant. If the same is
  true defensively, no field encodes the gap because none needs to: the
  defender is simply playing out a block-recovery animation, and the gap is its
  remaining frames.

  That predicts something specific and falsifiable: ANIM_FRAME_PTR (0x1C)
  should CHANGE at or near the moment block-stun reaches 0, and the gap should
  end when the animation does -- so the number of distinct animation frames
  after that change should scale 8/13/16 with strength, while nothing else
  does.

  Records the full state vector every tick from impact to actionable and prints
  it. No inference in the probe; read the table.

    lemalta test --alongside \
      --lua scripts/investigate_actionable_gap_state.lua \
      --log investigate_actionable_gap_state.log \
      --marker GAP_STATE_DONE --timeout 200
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "what state is the defender in during the post-blockstun gap",
  log = "investigate_actionable_gap_state.log",
  marker = "GAP_STATE_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local P1 = MemoryMap.P1_BASE
local function rb(o) return memory.readbyte(P1 + o) end
local function rl(o) return memory.readdword(P1 + o) end
local function x_of(b) return memory.readword(b + P.X_POS) end
local function facing() return memory.readbyte(P1 + P.FACING) end

local STRENGTHS = { "lp", "mp", "hp" }
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local si, phase, reload_wait = 1, "reload", 0
local tick, rel, p2_left = 0, 0, 0
local rows, done = {}, false
local MAX = 500

local function start_rep()
  pcall(savestate.load, SAVESTATE)
  reload_wait, phase, rel, rows = 3, "settling", tick, {}
  log(("# --- %s ---"):format(STRENGTHS[si]))
end

local function report()
  -- Print from first non-zero blockstun to a few ticks past actionable.
  local first, last
  for i, r in ipairs(rows) do
    if r.bs > 0 and not first then first = i end
    if first and r.st1 ~= 2 and not last then last = i end
  end
  if not first then log("#   never entered blockstun -- nothing to report"); return end
  last = math.min(last and (last + 2) or #rows, #rows)

  log("#   tick  st1  st2  blockstun  animptr     animtimer  action_state")
  local prev_ptr, ptr_changes_after_zero, zero_seen = nil, 0, false
  for i = first, last do
    local r = rows[i]
    local mark = ""
    if r.bs == 0 and not zero_seen then zero_seen = true; mark = "  <- blockstun 0" end
    if r.st1 ~= 2 then mark = mark .. "  <- ACTIONABLE" end
    if prev_ptr and r.ptr ~= prev_ptr then
      mark = mark .. "  *anim frame changed*"
      if zero_seen then ptr_changes_after_zero = ptr_changes_after_zero + 1 end
    end
    log(("#   %4d  %3d  %3d  %9d  0x%08X  %9d  0x%08X%s")
      :format(r.t, r.st1, r.st2, r.bs, r.ptr, r.at, r.as, mark))
    prev_ptr = r.ptr
  end
  log(("#   %s: distinct animation-frame changes AFTER blockstun hit 0: %d")
    :format(STRENGTHS[si], ptr_changes_after_zero))

  -- THE HYPOTHESIS UNDER TEST: actionable happens when the pushback curve is
  -- exhausted, not when a separate timer expires. Report the numbers and let
  -- them disagree if they want; do not compute a verdict from arithmetic.
  local MoveData = require 'scripts.state.move-data'
  local act_i
  for i = first, last do if rows[i].st1 ~= 2 then act_i = i break end end
  if act_i then
    local prev = rows[act_i - 1]
    local curve = MoveData.pushback_curves[prev.str]
    local clen = curve and #curve or -1
    log(("#   %s: at the last stunned tick -- strength=%d  pushback_index=%d  curve_len=%d")
      :format(STRENGTHS[si], prev.str, prev.pbi, clen))
    log(("#   %s: index %s curve length  -> curve %s exhausted at actionable")
      :format(STRENGTHS[si],
              prev.pbi >= clen and ">=" or "<",
              prev.pbi >= clen and "IS" or "is NOT"))
  end
end

start_rep()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  tick = tick + 1
  rows[#rows + 1] = {
    t   = tick - rel,
    st1 = rb(P.BLOCKING_OR_HIT_FLAG),
    st2 = rb(P.ACTION_SUB_STATE),
    bs  = rb(0x158),
    ptr = rl(P.ANIM_FRAME_PTR),
    at  = rb(P.ANIM_TIMER),
    as  = rl(P.ACTION_STATE),
    -- PUSHBACK_TIMER is an ASCENDING INDEX into the per-strength curve at
    -- 0x0285DE, walked by HitState_PushBack/HitStun (0x027DE4). That routine
    -- returns "done" the moment curve[index] is negative, and its caller
    -- (0x024A3A) then does `addq.b #2, 0x7(a6)` -- advancing LANDED_STATE out
    -- of the stun sub-state. So if the gap is really the curve running out,
    -- the index should reach the curve's length exactly at actionable.
    pbi = memory.readword(P1 + P.PUSHBACK_TIMER),
    str = rb(P.MOVE_STRENGTH_RECEIVED),
  }

  if (tick - rel) > MAX then
    report()
    si = si + 1
    if si > #STRENGTHS then
      done = true
      Dev.check(run, #rows > 0, "samples were collected")
      Dev.finish(run)
    else start_rep() end
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close" end
  elseif phase == "close" then
    set[keys1.right] = true; set[keys2.left] = true
    local dx = x_of(P1) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "engage"; p2_left = 4 end
  elseif phase == "engage" then
    local away = (facing() == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_left <= 0 and ((tick - rel) % 24) == 0 then p2_left = 4 end
    if p2_left > 0 then
      set[keys2[STRENGTHS[si]]] = true
      p2_left = p2_left - 1
    end
  end
  joypad.set(set)
end)
