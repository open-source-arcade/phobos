--[[
  Correlate the knockdown SUB-STATES with what is actually on screen.

  WHY THIS IS NOT OPTIONAL. Everything established about knockdown so far is a
  byte ladder: `+0x140` takes 4 then 10, `LANDED_STATE` walks 0-2-4-6-8, and
  those indices select handlers named case_2 and case_5. Not one of those
  claims has been checked against what the player sees. A self-consistent
  numeric story with no independent witness is the exact shape of every
  retraction in docs/move-record-notes.md.

  THE SPRITES CARRY THE ANSWER, and they are a real witness rather than a
  decoration. A knockdown is not one state: the character drops (no hurtbox
  for a stretch), rolls (boxes come back, intermittently), then wakes up. That
  structure is visible in the box IDs frame by frame, so if the sub-states are
  real they should line up with it -- and if they do not, the state model is
  wrong no matter how tidy the ladder looks.

  WHAT IS READ, per tick, on the defender:

    +0x140  recovery sub-state index      (Phase 29/33)
    +0x007  LANDED_STATE, the 0-2-4-6-8 ladder
    +0x01C  animation frame pointer       -- which sprite is up
    +0x094  head box id     +0x095 body   -- 0 == no box
    +0x096  foot box id     +0x097 push
    +0x070  hit-box disarmament flag      -- the game's own "boxes off"

  Printed as a SEQUENCE, not as distinct combinations. The phases are the
  point, and a set loses the order that makes them phases.

    lemalta test --alongside --lua scripts/probes/wakeup/investigate_knockdown_sprites.lua \
      --log investigate_knockdown_sprites.log --marker KD_SPRITES_DONE --timeout 150

  EXPECT: `SUMMARY: 7 passed, 0 failed`, and each one is a separate claim rather
  than a step in a pipeline:

    1  a knockdown sub-state (4 or 10) was actually entered
       -- the non-vacuity gate. Without it every per-sub-state table below is
       empty and every comparison passes by saying nothing.
    2  a knockdown sub-state has ticks with NO hurtbox (the down window)
       -- this is the independent witness the header argues for. If the boxes
       never go away, "you cannot be hit while down" is not what the bytes say.
    3  the attacker really did leave the ground
       -- or the pursuer half of the run is untested and checks 5-6 mean nothing.
    4  the flag alone over-reports vs the real gate
       -- the reported bug, asserted as `flagYes > gateYes`. Equality here means
       the panel's pink band and the real gate agree and there was nothing to fix.
    5  the defender IS pursuable during the knockdown (anim +0x0B negative)
    6  and is NOT pursuable while neutral
       -- 5 and 6 are a matched pair on purpose: 5 alone is satisfied by a flag
       that is always on, and 6 alone by one that is always off.
    7  boxes ARE read as present at some point
       -- the converse of 2. Without it, "no hurtbox while down" is satisfied by
       a probe that never successfully reads a box id at all, which is the exact
       failure this file's own history records.

  READ THE SEQUENCE, NOT THE COUNT. The point of the run is the per-tick table
  of `+0x140 / LANDED_STATE / anim ptr / box ids / +0x070`, printed in ORDER, so
  the drop-roll-wake structure is visible as phases. Two lines are logged and
  deliberately NOT asserted -- `boxless-and-pursuable ticks: flag N, real gate M`
  and the disarmed-tick counts -- because whether the capture contained any
  boxless ticks depends on the capture, and a check that silently passes on a
  capture with none is worse than no check.

  FAIL LOOKS LIKE: check 4 failing (`flagYes <= gateYes`) while checks 5 and 6
  pass -- that says the over-reporting bug is not present in this build and the
  pink band needs no correction, which is a finding and should be written down
  rather than re-run until it passes. Check 2 failing means box ids stay
  populated through the whole knockdown; before concluding the state model is
  wrong, check `+0x070` -- ids are NOT drawn boxes, and the game disarms the
  boxes while leaving the ids in place. That distinction already cost this probe
  one wrong conclusion.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE
  (`investigate_knockdown_sprites.log` does not exist here). The pass condition
  above is structural, derived from the assertions; none of it has been observed.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "knockdown sub-states vs sprites and hitbox presence",
  log = "investigate_knockdown_sprites.log",
  marker = "KD_SPRITES_DONE",
  savestate = SAVESTATE,
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE

-- Defender is P2 (Morrigan): P1 Demitri drives the 2HK sweep, which is the
-- knockdown confirmed in Phase 25.
local DEF = P2

local function rb(o) return memory.readbyte(DEF + o) end
local function x_of(b) return memory.readword(b + P.X_POS) end

local OFF_DISARM   = 0x070
local OFF_HEAD_ID  = 0x094
local OFF_BODY_ID  = 0x095
local OFF_FOOT_ID  = 0x096
local OFF_PUSH_ID  = 0x097

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local phase, reload_wait, atk_left = "settling", 3, 0
local tick, done = 0, false
local rows = {}
local MAX = 320

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  tick = tick + 1

  rows[#rows + 1] = {
    t      = tick,
    st1    = rb(P.BLOCKING_OR_HIT_FLAG),
    st2    = rb(P.ACTION_SUB_STATE),
    landed = rb(P.LANDED_STATE),
    sub    = rb(0x140),
    anim   = memory.readdword(DEF + P.ANIM_FRAME_PTR),
    -- Animation-frame bytes. +0x0B is the PURSUIT-ELIGIBILITY flag, read out
    -- of the Pursuit routine (0x027AF4-0x027B04): it loads the OPPONENT's
    -- animation pointer, tests +0x0B, and bails on `bpl` -- so bit 7 set
    -- means "this frame can be pursued", with 0xFD excluded explicitly.
    -- Undocumented in docs/animation-pipeline-decoded.md, which has +0x09 and
    -- +0x0A but stops there.
    a09    = (memory.readdword(DEF + P.ANIM_FRAME_PTR) ~= 0)
             and memory.readbyte(memory.readdword(DEF + P.ANIM_FRAME_PTR) + 0x09) or 0,
    a0b    = (memory.readdword(DEF + P.ANIM_FRAME_PTR) ~= 0)
             and memory.readbyte(memory.readdword(DEF + P.ANIM_FRAME_PTR) + 0x0B) or 0,
    -- THE REST OF THE PURSUIT GATE, read straight off 0x027ACC. The flag at
    -- anim+0x0B is only condition SIX of nine; treating it as the whole test
    -- is what made a panel light up "pursuable" while the defender had no
    -- hurtbox at all. Defender-side conditions:
    --   +0x11F  K.O. flag          must be 0     (0x027AEE bne -> bail)
    --   +0x1A7  [UNNAMED]          must be <= 4  (0x027B06 bhi -> bail)
    --   +0x117  [UNNAMED]          must be ~= 0  (0x027B0E beq -> bail)
    -- and on the ATTACKER, +0x18A OTG_RESTRICTION must be 0 (0x027ACC bne).
    ko     = rb(0x11F),
    d1a7   = rb(0x1A7),
    d117   = rb(0x117),
    -- THE PURSUER'S HALF. Five of the nine conditions read the attacker, so
    -- pursuit is a relation between the two players and not a state the downed
    -- one is in. canPlayerDoGroundedSpecialMove (0x0290B2) is eligibility, not
    -- input: grounded, not dash-attacking, not teching, not chaining.
    atkotg  = memory.readbyte(P1 + 0x18A),
    atkair  = memory.readbyte(P1 + 0x038),
    atkdash = memory.readbyte(P1 + 0x175),
    atktech = memory.readbyte(P1 + 0x171),
    atkchain= memory.readbyte(P1 + 0x119),
    head   = rb(OFF_HEAD_ID), body = rb(OFF_BODY_ID),
    foot   = rb(OFF_FOOT_ID), push = rb(OFF_PUSH_ID),
    disarm = rb(OFF_DISARM),
  }

  if tick > MAX then
    done = true
    -- Print from the first tick the defender leaves neutral to a little past
    -- the last, so the whole arc is visible in order.
    local first, last
    for i, r in ipairs(rows) do
      if r.st1 ~= 0 and not first then first = i end
      if first and r.st1 ~= 0 then last = i end
    end
    if not first then
      log("#   the defender never left neutral -- no knockdown to correlate")
      Dev.check(run, false, "a knockdown occurred")
      Dev.finish(run)
      return
    end
    last = math.min(last + 4, #rows)

    -- One definition, used by both the per-tick listing and the summary, so
    -- they cannot drift into disagreeing about the same frame.
    local function gate(r)
      local flag = (r.a0b >= 0x80 and r.a0b ~= 0xFD)
      local def  = flag and r.ko == 0 and r.d1a7 <= 4 and r.d117 ~= 0
      local atk  = r.atkotg == 0 and r.atkair == 0 and r.atkdash == 0
                   and r.atktech == 0 and r.atkchain == 0
      return flag, def, (def and atk)
    end

    log("#   the pursuit gate at 0x027ACC, condition by condition")
    log("#   tick  st1 st2 land  sub   anim_ptr   a0B   ko 1A7 117  verdict    boxes")
    local prevAnim, prevSub = nil, nil
    for i = first, last do
      local r = rows[i]
      local boxes = (r.head ~= 0 or r.body ~= 0 or r.foot ~= 0) and "YES" or "-- none --"
      local mark = ""
      if prevSub and r.sub ~= prevSub then mark = mark .. "  <- SUB-STATE CHANGE" end
      if prevAnim and r.anim ~= prevAnim then mark = mark .. "  *new sprite*" end
      -- "pursuable" is the game's own test: negative, and not 0xFD.
      -- Two verdicts side by side: the flag alone, and the game's real gate.
      local flagOnly, defOnly, realGate = gate(r)
      local verdict = realGate and "PURSUABLE"
                      or (defOnly and "def-only" or (flagOnly and "flag-only" or "-"))
      log(("#   %4d  %3d %3d %4d  %3d   0x%08X 0x%02X  %3d %3d %3d  %-10s %-10s%s")
        :format(r.t, r.st1, r.st2, r.landed, r.sub, r.anim,
                r.a0b, r.ko, r.d1a7, r.d117, verdict, boxes, mark))
      prevAnim, prevSub = r.anim, r.sub
    end

    -- Per sub-state: how many ticks, how many distinct sprites, and how often
    -- a hurtbox existed. This is the correlation the phase is for.
    -- THE PATH, IN ORDER. The per-sub-state table below is an AGGREGATE and
    -- carries no sequence, which is what let "+0x140 == 10 is the rising
    -- phase" stand for a week on nothing but sprite counts and the order the
    -- aggregate happened to list. The ROM says 10's only entry point is
    -- Air_Hit. Totals cannot tell you a path; this can.
    --
    -- Dwell is in TICKS, from the frameskip stream, not frames - a state that
    -- lasts one tick is invisible to anything sampling per drawn frame, and at
    -- turbo that is a quarter of them.
    local path = {}
    do
      local prev = nil
      for i = first, last do
        local r = rows[i]
        if prev == nil or r.sub ~= prev then
          path[#path + 1] = { sub = r.sub, ticks = 1, at = i - first,
                              st1 = r.st1, landed = r.landed, anim = r.anim }
          prev = r.sub
        else
          path[#path].ticks = path[#path].ticks + 1
        end
      end
    end
    log("#   --- the PATH, in order ---")
    for i, seg in ipairs(path) do
      log(("#   %2d. +0x140 = %-3d for %4d tick(s)   at +%-4d  st1=%d landed=%d")
        :format(i, seg.sub, seg.ticks, seg.at, seg.st1, seg.landed))
    end
    -- Machine-readable, for tools/substate_graph.py to accumulate across runs.
    -- One line per observed transition; the tool attributes each to a ROM
    -- writer site and reports which of the 28 states remain unseen.
    for i = 2, #path do
      log(("EDGE %d %d %d %d %d"):format(
        path[i - 1].sub, path[i].sub, path[i - 1].ticks,
        path[i].st1, path[i].landed))
    end
    if #path > 0 then
      log(("EDGE_TERMINAL %d %d %d %d"):format(
        path[#path].sub, path[#path].ticks, path[#path].st1, path[#path].landed))
    end

    log("#   --- per sub-state ---")
    log("#   sub  ticks  distinct sprites  ticks with boxes  PURSUABLE ticks")
    local by = {}
    for i = first, last do
      local r = rows[i]
      local b = by[r.sub]
      if not b then b = { ticks = 0, anims = {}, nAnims = 0, boxed = 0, dis = 0 }; by[r.sub] = b end
      b.ticks = b.ticks + 1
      if not b.anims[r.anim] then b.anims[r.anim] = true; b.nAnims = b.nAnims + 1 end
      if r.head ~= 0 or r.body ~= 0 or r.foot ~= 0 then b.boxed = b.boxed + 1 end
      if r.a0b >= 0x80 and r.a0b ~= 0xFD then b.dis = b.dis + 1 end
    end
    local subs = {}
    for k in pairs(by) do subs[#subs + 1] = k end
    table.sort(subs)
    local kdBoxGap = false
    for _, k in ipairs(subs) do
      local b = by[k]
      log(("#   %3d  %5d  %16d  %16d  %12d")
        :format(k, b.ticks, b.nAnims, b.boxed, b.dis))
      -- A knockdown sub-state that spends time with NO hurtbox is the thing
      -- worth confirming: it is what "you cannot be hit while down" means.
      if (k == 4 or k == 10) and b.boxed < b.ticks then kdBoxGap = true end
    end

    Dev.check(run, by[4] ~= nil or by[10] ~= nil,
      "a knockdown sub-state (4 or 10) was actually entered")
    Dev.check(run, kdBoxGap,
      "a knockdown sub-state has ticks with NO hurtbox (the down window)")
    -- THE CORRELATION THIS PHASE IS FOR: is the defender pursuable while
    -- knocked down? If +0x0B is really the pursuit flag, the eligible frames
    -- should sit inside the knockdown sub-states and not in neutral.
    -- THE QUESTION THIS RUN EXISTS TO ANSWER. The panel lights a pink band on
    -- the flag alone and it fires while the defender is boxless, which is what
    -- a human watching a sweep reported. So: how often does the flag say yes
    -- while the REAL gate says no, and does the real gate line up with the
    -- frames that actually have a box?
    local flagYes, gateYes, flagYesNoBox, gateYesNoBox = 0, 0, 0, 0
    local closedBy = { ko = 0, a1a7 = 0, a117 = 0, atkotg = 0 }
    for i = first, last do
      local r = rows[i]
      local boxed = (r.head ~= 0 or r.body ~= 0 or r.foot ~= 0)
      local flagOnly, defOnly, realGate = gate(r)
      if flagOnly then
        flagYes = flagYes + 1
        if not boxed then flagYesNoBox = flagYesNoBox + 1 end
        -- Which condition is doing the work when the flag over-reports?
        if not realGate then
          if r.ko ~= 0 then closedBy.ko = closedBy.ko + 1 end
          if r.d1a7 > 4 then closedBy.a1a7 = closedBy.a1a7 + 1 end
          if r.d117 == 0 then closedBy.a117 = closedBy.a117 + 1 end
          if r.atkotg ~= 0 then closedBy.atkotg = closedBy.atkotg + 1 end
        end
      end
      if realGate then
        gateYes = gateYes + 1
        if not boxed then gateYesNoBox = gateYesNoBox + 1 end
      end
    end
    log(("#   flag alone says pursuable on %d ticks (%d of them with NO box)")
      :format(flagYes, flagYesNoBox))
    log(("#   the real gate says pursuable on %d ticks (%d of them with NO box)")
      :format(gateYes, gateYesNoBox))
    log(("#   when the flag over-reports, closed by: ko=%d  +0x1A7>4=%d  +0x117==0=%d  atk_otg=%d")
      :format(closedBy.ko, closedBy.a1a7, closedBy.a117, closedBy.atkotg))

    -- THE THREE-WAY NARROWING. flag -> defender gate -> both players.
    local nFlag, nDef, nBoth = 0, 0, 0
    local atkClosed = { otg = 0, air = 0, dash = 0, tech = 0, chain = 0 }
    for i = first, last do
      local r = rows[i]
      local f, d, b = gate(r)
      if f then nFlag = nFlag + 1 end
      if d then
        nDef = nDef + 1
        if not b then
          if r.atkotg   ~= 0 then atkClosed.otg   = atkClosed.otg   + 1 end
          if r.atkair   ~= 0 then atkClosed.air   = atkClosed.air   + 1 end
          if r.atkdash  ~= 0 then atkClosed.dash  = atkClosed.dash  + 1 end
          if r.atktech  ~= 0 then atkClosed.tech  = atkClosed.tech  + 1 end
          if r.atkchain ~= 0 then atkClosed.chain = atkClosed.chain + 1 end
        end
      end
      if b then nBoth = nBoth + 1 end
    end
    log(("#   NARROWING: flag %d -> defender gate %d -> both players %d")
      :format(nFlag, nDef, nBoth))
    log(("#   attacker conditions closing it: otg=%d air=%d dash=%d tech=%d chain=%d")
      :format(atkClosed.otg, atkClosed.air, atkClosed.dash,
              atkClosed.tech, atkClosed.chain))
    -- DID THE CONTROL ACTUALLY HAPPEN? "0 ticks closed by the attacker" reads
    -- identically whether the pursuer half is unwired or the attacker simply
    -- never left the ground. Report the raw byte so the two are distinguishable.
    local airTicks, airMax, otgMax = 0, 0, 0
    for i = first, last do
      local r = rows[i]
      if r.atkair ~= 0 then airTicks = airTicks + 1 end
      if r.atkair > airMax then airMax = r.atkair end
      if r.atkotg > otgMax then otgMax = r.atkotg end
    end
    log(("#   control: attacker +0x038 non-zero on %d ticks (max %d); +0x18A max %d")
      :format(airTicks, airMax, otgMax))
    Dev.check(run, airTicks > 0,
      "the attacker really did leave the ground (or the pursuer half is untested)")

    -- BOX IDS ARE NOT DRAWN BOXES, and conflating them is why this probe first
    -- reported "0 pursuable ticks with no box" while a human watching the same
    -- sweep saw a defender with nothing on them. +0x070 is the game's own
    -- hitbox-disarmament flag: the ids stay populated and the boxes are
    -- suppressed. So "has a box id" and "is actually vulnerable" are different
    -- questions, and only the second one is what the pink band claims.
    local disarmed, pursuableWhileDisarmed, gateWhileDisarmed = 0, 0, 0
    for i = first, last do
      local r = rows[i]
      local flagOnly, defOnly, realGate = gate(r)
      if r.disarm ~= 0 then
        disarmed = disarmed + 1
        if flagOnly then pursuableWhileDisarmed = pursuableWhileDisarmed + 1 end
        if realGate then gateWhileDisarmed = gateWhileDisarmed + 1 end
      end
    end
    log(("#   hitboxes DISARMED (+0x070 ~= 0) on %d ticks"):format(disarmed))
    log(("#   flag says pursuable on %d of those; the real gate on %d")
      :format(pursuableWhileDisarmed, gateWhileDisarmed))
    Dev.check(run, flagYes > gateYes,
      "the flag alone over-reports vs the real gate (the reported bug)")
    -- Stated as a measurement, not a pass/fail: whether the real gate removes
    -- boxless ticks depends on whether this capture CONTAINED any, and a check
    -- that silently passes on a capture with none is worse than no check.
    log(("#   boxless-and-pursuable ticks: flag %d, real gate %d")
      :format(flagYesNoBox, gateYesNoBox))

    local kdPursuable, neutralPursuable = 0, 0
    for i = first, last do
      local r = rows[i]
      if r.a0b >= 0x80 and r.a0b ~= 0xFD then
        if r.sub == 4 or r.sub == 10 then kdPursuable = kdPursuable + 1
        elseif r.st1 == 0 then neutralPursuable = neutralPursuable + 1 end
      end
    end
    log(("#   pursuable ticks: %d inside knockdown sub-states, %d while neutral")
      :format(kdPursuable, neutralPursuable))
    Dev.check(run, kdPursuable > 0,
      "the defender IS pursuable during the knockdown (anim +0x0B negative)")
    Dev.check(run, neutralPursuable == 0,
      "and is NOT pursuable while neutral - or the flag means something else")
    -- The converse, or the check above could be satisfied by a probe that
    -- simply never reads a box at all.
    local anyBoxes = false
    for _, k in ipairs(subs) do if by[k].boxed > 0 then anyBoxes = true end end
    Dev.check(run, anyBoxes, "boxes ARE read as present at some point")
    Dev.finish(run)
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close" end
  elseif phase == "close" then
    set[keys1.right] = true; set[keys2.left] = true
    local dx = x_of(P1) - x_of(P2)
    if dx < 0 then dx = -dx end
    if dx <= 34 then phase = "engage"; atk_left = 4 end
  elseif phase == "engage" then
    -- One sweep only: a second one mid-wakeup would overwrite the arc.
    if atk_left > 0 then
      set[keys1.down] = true
      set[keys1.hk] = true
      atk_left = atk_left - 1
    else
      -- THE CONTROL FOR THE PURSUER HALF. Five of the nine gate conditions
      -- read the attacker, and in a plain sweep-and-watch capture not one of
      -- them ever binds - the sweeper recovers and just stands there, so
      -- "attacker conditions closed it 0 times" is a check that cannot fail
      -- rather than a check that passed. Jumping puts +0x038 AIR_STATE
      -- non-zero across part of the defender's knockdown, which is the one
      -- condition cheap to provoke on demand. If the narrowing still reads
      -- 78 -> 78 with the attacker airborne, the pursuer half is not wired up.
      jump_wait = (jump_wait or 0) + 1
      if jump_wait > 8 and jump_wait <= 40 then set[keys1.up] = true end
    end
  end
  joypad.set(set)
end)
