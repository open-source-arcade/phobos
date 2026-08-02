--[[
  What is player +0x23, and who writes it?

  WHY IT MATTERS. It is the exit condition for Q-Bee's roll recovery and for the
  get-ups of Victor, Felicia and Q-Bee -- those phases wait on `tst.b 0x23(a6)`
  rather than on ANIM_NEW_FLAG, so the model can put an exact countdown on
  everyone else and must withhold for them. Decoding this byte completes the
  last five countdowns.

  WHAT IS ALREADY KNOWN: nothing. It is absent from memory-map.lua, from the
  Ghidra annotations, and from the wiki. A static scan of the whole code region
  finds it TESTED 503 times and CLEARED 200 times, but written from a register
  only 18 times and from a literal only 5 -- and those writers sit in
  character-specific move code (Victor's around 0x037xxx, Felicia's around
  0x040Cxx), not in shared engine code.

  So the static picture is "lots of readers, few writers, scattered", which does
  not say what the byte MEANS or which write the get-up is waiting for. That is
  what a live capture answers: hook every write to P1+0x23 during a real get-up,
  record the PC that did it and the tick it happened on, and line that up
  against the phase the handler was in.

  memory.registerwrite fires on CONFIRMED execution only, so the counts here are
  real accesses rather than the emulator's stepping.

    VSAV_ROLL_CHAR=victor lemalta test --alongside \
      --lua scripts/probes/wakeup/investigate_flag_23.lua \
      --log flag23-victor.log --marker FLAG23_DONE --timeout 300
]]
local Dev         = require 'scripts.dev.harness'
local MemoryMap   = require 'scripts.state.memory-map'
local Observers   = require 'scripts.state.observers'
local Recorder    = require 'scripts.dev.recorder'
local Scenario    = require 'scripts.dev.scenario'
local WakeupModel = require 'scripts.state.wakeup-model'

local want = (os.getenv("VSAV_ROLL_CHAR") or "victor"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end
local mode = (os.getenv("VSAV_WAKEUP_MODE") or "getup"):lower()

local run = Dev.begin{
  title = "who writes player +0x23, and when?",
  log = ("flag23-%s-%s.log"):format(slug, mode), marker = "FLAG23_DONE",
  savestate = want,
  require = { in_match = true },
}
if not run then return end
local log = run.log

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player
local FLAG23 = P1 + 0x23

local defender = memory.readbyte(P1 + P.CHAR_ID)
local dec = WakeupModel.decoded_for(defender)
log(("# %s: mode=%s, getup in LANDED_STATE %s, anim-driven=%s")
  :format(slug, mode, dec and tostring(dec.getup_state) or "?",
          dec and tostring(dec.getup_anim_driven) or "?"))

-- Every write to the byte, with the PC that issued it. The PC is the whole
-- point: a value alone says the flag changed, not who decided it should.
local writes = {}
memory.registerwrite(FLAG23, 1, function(addr, size, value)
  writes[#writes + 1] = {
    tick    = memory.readbyte(0xFF8081),
    pc      = (type(cpu) == "table" and cpu.getpc) and cpu.getpc() or nil,
    value   = value,
    landed  = memory.readbyte(P1 + P.LANDED_STATE),
    sub     = memory.readbyte(P1 + P.MOVE_SUBSTATE),
    anim_t  = memory.readbyte(P1 + P.ANIM_TIMER),
    anim    = memory.readdword(P1 + P.ANIM_FRAME_PTR),
  }
end)

local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6
local APPROACH, HORIZON = 30, 160
local plan = {}
for i = 1, APPROACH do plan[i] = Scenario.row{ p2 = { dir = p2_toward } } end
for i = 1, HORIZON do
  local p1 = (mode == "roll" and i > 12)
             and { dir = p2_toward, lp = (i % 2 == 0) } or nil
  plan[APPROACH + i] = Scenario.row{
    p1 = p1, p2 = { dir = i < 4 and 2 or 5, hk = i < 4 },
  }
end

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.WAKEUP, name = slug }
rec:start()
local r = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()
memory.registerwrite(FLAG23, 1, nil)

Dev.check(run, r and r.restored, "the rollout restored the machine")
Dev.check(run, #writes > 0,
  ("+0x23 was written during the run (%d time(s))"):format(#writes))

-- Group by PC: which routines touch it at all, and how often.
local by_pc = {}
for _, w in ipairs(writes) do
  local k = w.pc and ("0x%06X"):format(w.pc) or "unknown"
  by_pc[k] = (by_pc[k] or 0) + 1
end
log("# writers, by PC:")
for pc, n in pairs(by_pc) do log(("#   %s  x%d"):format(pc, n)) end

-- The writes that matter are the ones inside the downed machine, and above all
-- the one the waiting phase is watching for.
log("# writes while MOVE_SUBSTATE == 10 (the downed machine):")
local downed_writes = 0
for _, w in ipairs(writes) do
  if w.sub == 10 then
    downed_writes = downed_writes + 1
    log(("#   tick %3d  pc %s  = 0x%02X  landed=%d anim=0x%06X anim_t=%d")
      :format(w.tick, w.pc and ("0x%06X"):format(w.pc) or "?",
              w.value, w.landed, w.anim or 0, w.anim_t))
  end
end
Dev.check(run, downed_writes > 0,
  ("+0x23 is written while downed (%d), so the wait has something to wait for")
    :format(downed_writes))

-- And what the byte looked like across the whole knockdown, so a reader can see
-- whether it is a flag, a counter, or a countdown.
local seen = {}
for _, row in ipairs(rec.rows) do
  if row.substate == 10 then seen[#seen + 1] = row.landed end
end
log(("# %d downed tick(s) recorded"):format(#seen))

Dev.finish(run)
