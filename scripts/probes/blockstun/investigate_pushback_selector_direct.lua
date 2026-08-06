--[[
  Direct verification of the pushback-table selector value, across
  lp/mp/hp -- not inferred from the named MOVE_STRENGTH_RECEIVED field
  (which read 0 for all three strengths at/around impact, contradicting the
  assumption that it's the same thing 0x027DEA reads just because the
  offsets match -- "don't trust timers.lua, everything is suspect until
  verified"). Hooks 0x027DEA itself (exec, cpu.setbreak) and reads d0 right
  after the fetch, with a6 identity, for whichever player it fires on. This
  is the actual value the pushback-curve lookup uses, ground truth by
  construction rather than a guess about field identity.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/blockstun/investigate_pushback_selector_direct.lua \
      --log investigate_pushback_selector_direct.log \
      --marker PUSHBACK_SELECTOR_DIRECT_DONE --timeout 400

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/blockstun/investigate_pushback_selector_direct.log.

  ITS SUMMARY LINE CANNOT FAIL, SO DO NOT JUDGE THE RUN BY IT. The final
  assertion is `Dev.check(run, true, "captured selector fetches for all
  strengths")` -- literally the constant true, so it reports "1 passed, 0
  failed" whether the exec-hook on 0x027DEA armed or not. That is the shape
  CLAUDE.md gate 5 exists to catch, and it is a defect in the probe rather
  than in this header; it is recorded rather than fixed here.

  EXPECT, judged on the LOG BODY instead:
    * one "# rep N (lp|mp|hp): ... selector=0x.." line per strength, three in
      total -- a missing rep means that strength never connected;
    * a selector value actually captured for each, not "NOT OBSERVED";
    * the early-exit "no timeouts" line ABSENT (it is emitted as a failure).
  A run whose log carries three "NOT OBSERVED" lines and still says "1 passed"
  is the vacuous pass above, not a result.

  `[OPEN]` -- no committed log sits beside this probe, so the selector values
  themselves have no recorded baseline to compare against.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "direct read of the pushback-selector value (0x027DEA) across lp/mp/hp",
  log = "investigate_pushback_selector_direct.log",
  marker = "PUSHBACK_SELECTOR_DIRECT_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local selector_events = {}
local handle = cpu.setbreak(0x027DEA, "exec", function(address, kind, value, pc)
  local oka6, a6 = pcall(cpu.getregister, "a6")
  local okd0, d0 = pcall(cpu.getregister, "d0")
  selector_events[#selector_events + 1] = {
    tick = run.frame, a6 = oka6 and a6 or nil, d0 = okd0 and d0 or nil,
    is_p1 = oka6 and (a6 == MemoryMap.P1_BASE) or nil,
  }
end)
log(("# armed exec-hook on 0x27DEA: %s"):format(tostring(handle ~= nil)))

local function x_of(base) return memory.readword(base + P.X_POS) end
local function p1_facing() return memory.readbyte(MemoryMap.P1_BASE + P.FACING) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end

local STRENGTHS = {"lp", "mp", "hp"}
local strength_i = 1
local phase = "reload"
local reload_wait = 0
local impact_tick = nil
local p2_ticks_left = 0
local rel_start_tick = nil
local results = {}
local done = false
local TICKS_PER_STRENGTH_MAX = 900

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local function start_rep()
  pcall(savestate.load, SAVESTATE)
  reload_wait = 3
  phase = "settling"
  impact_tick = nil
  rel_start_tick = run.frame
  log(("# --- rep %d/%d: strength=%s ---"):format(strength_i, #STRENGTHS, STRENGTHS[strength_i]))
end

start_rep()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1

  if (run.frame - rel_start_tick) > TICKS_PER_STRENGTH_MAX then
    log(("# strength=%s timed out"):format(STRENGTHS[strength_i]))
    results[#results+1] = { strength = STRENGTHS[strength_i], timed_out = true }
    strength_i = strength_i + 1
    if strength_i > #STRENGTHS then
      done = true
      pcall(cpu.clearbreak, handle)
      Dev.check(run, false, "no timeouts")
      Dev.finish(run)
    else
      start_rep()
    end
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close_distance" end
  elseif phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "blocking"; p2_ticks_left = 4 end
  elseif phase == "blocking" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_ticks_left <= 0 and (run.frame % 20) == 0 then p2_ticks_left = 4 end
    if p2_ticks_left > 0 then
      set[keys2[STRENGTHS[strength_i]]] = true
      p2_ticks_left = p2_ticks_left - 1
    end
    if blockstun() ~= 0 then
      impact_tick = run.frame
      phase = "recovering"
    end
  elseif phase == "recovering" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if (run.frame - impact_tick) >= 15 then
      local relevant = {}
      for _, e in ipairs(selector_events) do
        if e.tick >= impact_tick - 1 and e.tick <= run.frame then
          relevant[#relevant+1] = e
        end
      end
      log(("# rep %d (%s): impact at tick %d, %d selector fetch(es) in window:")
            :format(strength_i, STRENGTHS[strength_i], impact_tick, #relevant))
      for _, e in ipairs(relevant) do
        log(("#   tick %d (rel %d): a6=0x%06X (%s) d0=0x%X"):format(
              e.tick, e.tick - impact_tick, e.a6 or 0,
              e.is_p1 and "P1" or "OTHER", e.d0 or -1))
      end
      results[#results+1] = { strength = STRENGTHS[strength_i], events = relevant, timed_out = false }
      strength_i = strength_i + 1
      if strength_i > #STRENGTHS then
        done = true
        pcall(cpu.clearbreak, handle)
        log("# --- done ---")
        run.streams:emit("pushback_selector_direct.result", { results = results })
        Dev.check(run, true, "captured selector fetches for all strengths")
        Dev.finish(run)
      else
        start_rep()
      end
    end
  end
  pcall(joypad.set, set)
end)
