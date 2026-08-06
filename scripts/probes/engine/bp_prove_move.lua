--[[
  Prove the driven input actually produces a special move -- independently of
  the breakpoint being tested.

  bp_isolate.lua showed MO_SoulFist_Attempt fires at 2.55/frame while idle and
  2.56/frame while driving qcf+punch. That establishes the label is the TEST
  (runs every frame), not the trigger. But it does NOT establish that a Soul
  Fist ever came out -- an input program that did nothing at all would produce
  exactly the same two numbers. The breakpoint can't be its own witness.

  So this watches game state that only changes when a special actually executes,
  with no reference to the hook:

    ACTION_SUB_STATE (P+0x006) == 0x0E  -> special move, per memory-map.lua
    ANIM_FRAME_PTR   (P+0x01C)          -> changes as animation advances
    METER            (P+0x10A)          -> a special spends/builds meter

  Idle phase and input phase are compared on those, so "the input worked" is
  evidence about the game, not about the breakpoint.

  RUN:
    lemalta.py --display :3 test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/bp_prove_move.lua \
      --log bp_prove_move.log --marker BP_PROVE_DONE --timeout 220 --needs-render

  EXPECT, IN THE VERDICT BANNER -- THERE IS NO SUMMARY LINE. Bare `io.open`, no
  `Dev.check`, no `SUMMARY: N passed`, no audit by `tools/probe_headers.py`.
  The result is one of three banners, read against the two phase lines:

    # phase 1 (IDLE):  special_entries=N special_frames=N anim_changes=N meter=lo..hi
    # phase 2 (qcf+P): special_entries=N ...
    # INPUT CONFIRMED: N special activations while driving vs M idle.
    # INPUT NOT CONFIRMED: no special ever activated, in either phase.
    # AMBIGUOUS: specials seen in both phases at similar rates.

  `special_entries` IN PHASE 2, GREATER THAN PHASE 1, IS THE PASS. This probe
  exists to be the non-vacuity check for its two siblings: it watches GAME
  STATE (`ACTION_SUB_STATE == 0x0E`, the animation pointer, the meter) rather
  than the breakpoint, so "the input worked" becomes evidence about the game
  instead of about the hook. An input program that did nothing at all produces
  the same two hook counts as one that works.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE. `bp_prove_move.log` does not exist
  in `scripts/probes/engine/`.

  THE 2026-07-26 RUN THAT SURVIVES AT THE PRE-MOVE PATH
  `dev-scripts/bp_prove_move.log` IS A NEGATIVE RESULT, and it is worth more
  than a pass would have been:

    # phase 1 (IDLE):  special_entries=0 special_frames=0 anim_changes=165 meter=0..0 hook_hits=2291
    # phase 2 (qcf+P): special_entries=0 special_frames=0 anim_changes=164 meter=0..0 hook_hits=2301
    # INPUT NOT CONFIRMED: no special ever activated, in either phase.

  The qcf program never produced a special, so phase 2 of `bp_isolate.lua`
  drove nothing and its idle-vs-active comparison is void (its verdict survives
  on phase 1 alone -- see that file). `anim_changes` at 165 vs 164 across the
  two phases is the same fact from the other side: the input changed nothing.

  A RUN REPORTING `INPUT CONFIRMED` WOULD THEREFORE BE THE SURPRISING RESULT
  and needs explaining before it is believed -- most likely a fixed input
  program, which would also mean the sibling probes need re-running.

  `anim_changes=0` or `meter=-1..-1` would mean the state reads themselves were
  dead, and the run measured nothing at all.

]]

local MemoryMap = require 'scripts.state.memory-map'
local BP        = require 'scripts.core.breakpoints'

local PHASE = 900
local P1 = MemoryMap.P1_BASE
local SUB  = MemoryMap.Player.ACTION_SUB_STATE
local APTR = MemoryMap.Player.ANIM_FRAME_PTR
local METER = MemoryMap.Player.METER

local log = io.open("bp_prove_move.log", "w")
local function L(s)
  if log then log:write(s .. "\n"); log:flush() end
  print(s)
end

local SPECIAL = 0x0E

local stat = {
  [1] = {special_frames = 0, special_entries = 0, anim_changes = 0, meter_lo = nil, meter_hi = nil},
  [2] = {special_frames = 0, special_entries = 0, anim_changes = 0, meter_lo = nil, meter_hi = nil},
}
local hook_hits = {0, 0}
local frame, prev_sub, prev_ptr = 0, nil, nil

L("# proving the driven input actually produces a special move")
L("# phase 1 = no input, phase 2 = qcf+punch; both watched via GAME STATE,")
L("# independently of the breakpoint.")

BP.on("MO_SoulFist_Attempt", function()
  local ph = (frame <= PHASE) and 1 or 2
  hook_hits[ph] = hook_hits[ph] + 1
end)

local KEYS = {}
do
  local ok, t = pcall(joypad.get, 1)
  if ok and type(t) == "table" then
    local names = {}
    for k in pairs(t) do names[#names + 1] = k end
    table.sort(names)
    for role, suffix in pairs({down = "Down", right = "Right", lp = "Weak Punch"}) do
      for _, n in ipairs(names) do
        if n:sub(-#suffix) == suffix and n:find("p1") then KEYS[role] = n; break end
      end
    end
  end
end

local QCF = {
  {4, {"down"}}, {4, {"down", "right"}}, {4, {"right"}}, {4, {"right", "lp"}},
  {30, {}},
}
local step, step_frame = 1, 0
local function drive()
  local s = QCF[step]
  if not s then step, step_frame = 1, 0; s = QCF[1] end
  local set = {}
  for _, r in ipairs(s[2]) do if KEYS[r] then set[KEYS[r]] = true end end
  pcall(joypad.set, set)
  step_frame = step_frame + 1
  if step_frame >= s[1] then step, step_frame = step + 1, 0 end
end

emu.registerafter(function()
  frame = frame + 1
  local ph = (frame <= PHASE) and 1 or 2
  if ph == 1 then pcall(joypad.set, {}) else drive() end

  local s = stat[ph]
  local sub = memory.readbyte(P1 + SUB)
  local ptr = memory.readdword(P1 + APTR)
  local meter = memory.readword(P1 + METER)

  if sub == SPECIAL then
    s.special_frames = s.special_frames + 1
    if prev_sub ~= SPECIAL then s.special_entries = s.special_entries + 1 end
  end
  if prev_ptr and ptr ~= prev_ptr then s.anim_changes = s.anim_changes + 1 end
  if not s.meter_lo or meter < s.meter_lo then s.meter_lo = meter end
  if not s.meter_hi or meter > s.meter_hi then s.meter_hi = meter end
  prev_sub, prev_ptr = sub, ptr

  if frame == PHASE or frame >= PHASE * 2 then
    local tag = (frame == PHASE) and "phase 1 (IDLE)" or "phase 2 (qcf+P)"
    L(string.format("# %s: special_entries=%d special_frames=%d anim_changes=%d meter=%d..%d hook_hits=%d",
      tag, s.special_entries, s.special_frames, s.anim_changes,
      s.meter_lo or -1, s.meter_hi or -1, hook_hits[ph]))
  end

  if frame >= PHASE * 2 then
    L("# ---- VERDICT ----")
    local idle, act = stat[1], stat[2]
    if act.special_entries > idle.special_entries then
      L(string.format("# INPUT CONFIRMED: %d special activations while driving vs %d idle.",
        act.special_entries, idle.special_entries))
      L("# So phase 2 really did perform specials, and the hook firing at the")
      L("# SAME rate in both phases is a property of the address, not a dead input.")
    elseif act.special_entries == 0 and idle.special_entries == 0 then
      L("# INPUT NOT CONFIRMED: no special ever activated, in either phase.")
      L("# The qcf program did nothing -- so nothing about the hook's behaviour")
      L("# during phase 2 can be concluded. Earlier verdicts stand only for idle.")
    else
      L("# AMBIGUOUS: specials seen in both phases at similar rates.")
    end
    L("BP_PROVE_DONE")
    BP.disarm_all()
    emu.registerafter(nil)
  end
end)
