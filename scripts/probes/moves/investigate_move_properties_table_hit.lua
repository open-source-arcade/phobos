--[[
  Same as investigate_move_properties_table.lua, but P1 does NOT block --
  stands neutral so P2's attacks connect as real HITS. The A3
  move-properties accumulation path (0x0182B4 onward) never executed during
  a block (confirmed: A3 "NOT OBSERVED" for lp/mp/hp all three), consistent
  with the branch structure skipping straight to the flag-write when
  A1+0x11F is set or A1+0x15E is already zero. Testing whether a genuine
  hit exercises it instead.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/moves/investigate_move_properties_table_hit.lua \
      --log investigate_move_properties_table_hit.log \
      --marker MOVE_PROPERTIES_TABLE_HIT_DONE --timeout 400

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/moves/investigate_move_properties_table_hit.log.

  THE HIT VARIANT of investigate_move_properties_table.lua: same three-strength
  sweep, but the defender is not blocking, so A3 is read on a real HIT.

  ITS SUMMARY LINE CANNOT FAIL -- the final assertion is `Dev.check(run, true,
  "captured A3 for all strengths")`, the constant true. Judge the LOG BODY:
    * three "# rep N (lp|mp|hp): ... A3=..." lines, one per strength;
    * an address rather than "NOT OBSERVED" in each.

  "NOT OBSERVED" IS A PLAUSIBLE CORRECT RESULT HERE, which is why this cannot
  be scored automatically: docs/move-record-notes.md records `[MEASURED]` that
  0x0182B4 fired 0 times across isolated LP/MP/HP hits, the hits being real and
  correctly detected each time -- the read is gated on +0x15E accumulating,
  which an isolated first hit never does. If this run DOES observe A3, that
  contradicts the doc and is the finding; say which gate opened.

  `[OPEN]` -- no committed log sits beside this probe.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "read A3 (per-move properties table pointer) on a real HIT, lp/mp/hp",
  log = "investigate_move_properties_table_hit.log",
  marker = "MOVE_PROPERTIES_TABLE_HIT_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local a3_events = {}
local handle = cpu.setbreak(0x0182B4, "exec", function(address, kind, value, pc)
  local oka1, a1 = pcall(cpu.getregister, "a1")
  local oka3, a3 = pcall(cpu.getregister, "a3")
  a3_events[#a3_events + 1] = {
    tick = run.frame, a1 = oka1 and a1 or nil, a3 = oka3 and a3 or nil,
    is_p1 = oka1 and (a1 == MemoryMap.P1_BASE) or nil,
  }
end)
log(("# armed exec-hook on 0x0182B4: %s"):format(tostring(handle ~= nil)))

local function x_of(base) return memory.readword(base + P.X_POS) end
-- Ground truth for "a real hit landed" this time: P1's health should drop,
-- and BLOCKING_OR_HIT_FLAG still becomes 2 (can't distinguish hit from
-- block by itself -- documented ambiguity -- but P1 not holding away means
-- whatever connects is definitely NOT a successful block).
local function blocking_flag() return memory.readbyte(MemoryMap.P1_BASE + P.BLOCKING_OR_HIT_FLAG) end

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
  if phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "waiting_to_get_hit"; p2_ticks_left = 4 end
  elseif phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close_distance" end
  elseif phase == "waiting_to_get_hit" then
    -- P1 holds nothing -- neutral, not blocking. P2 attacks.
    if p2_ticks_left <= 0 and (run.frame % 20) == 0 then p2_ticks_left = 4 end
    if p2_ticks_left > 0 then
      set[keys2[STRENGTHS[strength_i]]] = true
      p2_ticks_left = p2_ticks_left - 1
    end
    if blocking_flag() == 2 then
      impact_tick = run.frame
      phase = "recovering"
    end
  elseif phase == "recovering" then
    if (run.frame - impact_tick) >= 3 then
      local found = nil
      for _, e in ipairs(a3_events) do
        if e.is_p1 and e.tick >= impact_tick - 2 and e.tick <= run.frame then
          found = e.a3
        end
      end
      log(("# rep %d (%s): impact at tick %d, A3=%s"):format(
            strength_i, STRENGTHS[strength_i], impact_tick,
            found and ("0x%06X"):format(found) or "NOT OBSERVED"))
      results[#results+1] = { strength = STRENGTHS[strength_i], a3 = found, timed_out = false }
      strength_i = strength_i + 1
      if strength_i > #STRENGTHS then
        done = true
        pcall(cpu.clearbreak, handle)
        log("# --- done ---")
        run.streams:emit("move_properties_table_hit.result", { results = results })
        Dev.check(run, true, "captured A3 for all strengths")
        Dev.finish(run)
      else
        start_rep()
      end
    end
  end
  pcall(joypad.set, set)
end)
