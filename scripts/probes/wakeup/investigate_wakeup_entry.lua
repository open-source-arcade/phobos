--[[
  What enters MOVE_SUBSTATE 48? Hook 0x024996 and find out.

  0x024996 ("Wake-Up Status") is the only writer of MOVE_SUBSTATE = 48
  (0x0249BA). A sweep knockdown never reaches it -- measured, 0 -> 4 -> 10 -> 0
  (docs/wakeup-decoded.md §4). So something else does, and the standing lead is
  throws: 0x026E30 is annotated "Get Thrown = Knockdown State".

  WHY THIS CANNOT USE spec.rollout. A rollout steps with SPEC_RESIM, and every
  Lua hook in the build is gated on !SpecIsResim() -- that is the property that
  makes a rollout invisible. So exec hooks DO NOT FIRE inside one. This probe
  drives input live through the tick stream instead. Stated because the
  opposite assumption would produce a silent zero.

  THE CONTROL, without which this probe is worthless. "0x024996 never fired"
  and "exec hooks are not working here" are indistinguishable from a zero. So
  a second hook goes on 0x0247FA -- the sub-state dispatch, which runs
  constantly during a match -- and the run FAILS if that one is silent. Only
  then does a zero at 0x024996 mean anything.

    lemalta test --alongside --lua scripts/probes/wakeup/investigate_wakeup_entry.lua \
      --log wakeup_entry.log --marker WAKEUP_ENTRY_DONE --timeout 300

  EXPECT: SUMMARY: 2 passed, 0 failed -- and the result worth reading is in the
  log body, not in that line.

    * THE CONTROL, and the only check here that can actually fail: the
      sub-state dispatch 0x0247FA fired MORE THAN 100 times. It doubles as the
      non-vacuity check, in the awkward direction -- this probe's headline
      result is a ZERO, so the control is the only thing separating "0x024996
      is never entered" from "exec hooks are not wired in this rig".
    * `recorded N Wake-Up Status firings` is `Dev.check(run, true, ...)` and
      CANNOT FAIL. It is a log line wearing a check's clothes. Do not read it
      as evidence; a run that pressed nothing passes it identically.

  [MEASURED] docs/wakeup-decoded.md §7 ("What enters sub-state 48: nothing
  does"), from this probe: 0 firings at 0x024996 across all five knockdown
  candidates, while 0x0247FA fired 157 times in the same run.

  So the expected body is:

    # control hook 0x0247FA fired 157 times      (any count > 100 qualifies)
    # 0x024996 Wake-Up Status fired 0 time(s)
    # NOT REACHED by any attempt here. That is now a real negative ...

  FAIL LOOKS LIKE: the control at or under 100 -- then the zero beneath it
  means nothing and must not be reported as a negative. A NON-zero firing
  count is not a failure of this probe, it is the finding §7 and §18 say
  cannot happen: 0x024996 is gated on +0x17A, and nothing in the ROM writes
  that byte non-zero, which is why sub-state 48 is called dead code. One
  firing overturns both -- capture the per-hit table (tick, who, sub, landed,
  hittype, foe_box) and say so loudly.

  NO LOG IS COMMITTED BESIDE THIS PROBE (`wakeup_entry.log` does not exist
  here); the two figures above come from the doc.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local run = Dev.begin{
  title = "what enters MOVE_SUBSTATE 48",
  log = "wakeup_entry.log", marker = "WAKEUP_ENTRY_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true, inputs = true },
}
if not run then return end
local log = run.log

local P  = MemoryMap.Player
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local k1 = joypadKeys.discover(log, 1)

local WAKEUP_STATUS = 0x024996
local SUBSTATE_DISP = 0x0247FA   -- the control: fires every tick in a match

local hits, control_hits = {}, 0
local tick = 0

-- Capture the context at the moment Wake-Up Status runs, BEFORE its own
-- writes land (the hook is on its first instruction).
memory.registerexec(WAKEUP_STATUS, function()
  local a6 = memory.getregister("m68000.a6") or 0
  local who = (a6 == P1 and "P1") or (a6 == P2 and "P2") or ("?" .. string.format("%X", a6))
  local foe = (a6 == P1) and P2 or P1
  hits[#hits + 1] = {
    tick = tick, who = who,
    sub    = memory.readbyte(a6 + P.MOVE_SUBSTATE),
    landed = memory.readbyte(a6 + P.LANDED_STATE),
    st1    = memory.readbyte(a6 + P.BLOCKING_OR_HIT_FLAG),
    air    = memory.readbyte(a6 + P.AIR_STATE),
    hittype= memory.readbyte(a6 + 0x54),
    str    = memory.readbyte(a6 + 0x59),
    -- what the OPPONENT was doing: the attack box id off their live
    -- animation pointer is how this repo identifies a move.
    foe_anim = memory.readdword(foe + 0x1C),
    foe_box  = 0,
  }
  local ap = hits[#hits].foe_anim
  if ap and ap > 0x100000 and ap < 0x400000 then
    hits[#hits].foe_box = memory.readbyte(ap + 0x0A)
  end
end)

memory.registerexec(SUBSTATE_DISP, function() control_hits = control_hits + 1 end)

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

-- Phases: close the distance, then cycle through knockdown candidates. Each
-- gets a window, and the whole thing repeats so a missed timing is not fatal.
local function gap()
  return math.abs(memory.readword(P1 + P.X_POS) - memory.readword(P2 + P.X_POS))
end
local function toward()
  return (memory.readword(P1 + P.X_POS) <= memory.readword(P2 + P.X_POS)) and k1.right or k1.left
end

-- name, ticks, input builder. Throw first: it is the standing hypothesis.
local ATTEMPTS = {
  { name = "throw (toward + HP, point blank)", ticks = 30,
    f = function(t) local s = {}
        if t < 6 then s[toward()] = true; s[k1.hp] = true end
        return s end },
  { name = "throw (toward + HK, point blank)", ticks = 30,
    f = function(t) local s = {}
        if t < 6 then s[toward()] = true; s[k1.hk] = true end
        return s end },
  { name = "sweep 2HK (known control: does NOT enter 48)", ticks = 60,
    f = function(t) local s = {}
        if t < 4 then s[k1.down] = true; s[k1.hk] = true end
        return s end },
  { name = "standing HP", ticks = 40,
    f = function(t) local s = {}
        if t < 4 then s[k1.hp] = true end
        return s end },
  { name = "crouching HK repeat", ticks = 40,
    f = function(t) local s = {}
        if t % 20 < 4 then s[k1.down] = true; s[k1.hk] = true end
        return s end },
}

local phase, idx, ptick, closing = "close", 1, 0, 0
local MAX = 900
local done = false
local per_attempt = {}

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  tick = tick + 1

  if tick > MAX then
    done = true
    return
  end

  if phase == "close" then
    closing = closing + 1
    if gap() <= 34 or closing > 200 then
      phase = "attempt"; ptick = 0
      log(("# tick %d: at gap %d, starting attempts"):format(tick, gap()))
    else
      joypad.set({ [toward()] = true })
      return
    end
  end

  if phase == "attempt" then
    local a = ATTEMPTS[idx]
    if not a then done = true return end
    ptick = ptick + 1
    if ptick == 1 then
      per_attempt[idx] = #hits
      log(("# tick %d: attempt %d -- %s (gap %d)"):format(tick, idx, a.name, gap()))
    end
    joypad.set(a.f(ptick))
    if ptick >= a.ticks then
      local gained = #hits - (per_attempt[idx] or 0)
      log(("#   -> %d Wake-Up Status firing(s) during this attempt"):format(gained))
      idx = idx + 1; ptick = 0
      -- Re-close between attempts; a knockdown pushes the players apart.
      phase = "close"; closing = 0
    end
  end
end)

-- Drive to completion.
local spun = 0
while not done and spun < MAX + 200 do emu.frameadvance(); spun = spun + 1 end

log("#")
log(("# control hook 0x0247FA fired %d times"):format(control_hits))
Dev.check(run, control_hits > 100,
  ("CONTROL: exec hooks fire in this rig (%d hits on the sub-state dispatch). "
   .. "Without this, a zero at 0x024996 would be meaningless"):format(control_hits))

log(("# 0x024996 Wake-Up Status fired %d time(s)"):format(#hits))
for i, h in ipairs(hits) do
  log(("#   [%d] tick %d  %s  sub=%d landed=%d st1=%d air=%d hittype=%d str=%d "
       .. "foe_box=0x%02X")
    :format(i, h.tick, h.who, h.sub, h.landed, h.st1, h.air, h.hittype, h.str, h.foe_box))
end

if #hits == 0 then
  log("# NOT REACHED by any attempt here. That is now a real negative -- the")
  log("#   control proves the hook mechanism works. Candidates not yet tried:")
  log("#   supers, air throws, specific character moves, and the reversal-")
  log("#   capable wakeups at 0x024F0A / the nine per-character sites.")
end
Dev.check(run, true, ("recorded %d Wake-Up Status firings"):format(#hits))

Dev.finish(run)
