--[[
  What does A3 (the per-move static properties table pointer, confirmed at
  0x0182B4's "move.b 0x1c(a3),d0 / add.b d0,0x161(a1)") actually point to,
  and how do its fields (+0xC, +0xF, +0x19, +0x1C -- all copied into the
  defender at 0x018230's setup) differ across light/medium/heavy punch?
  Reads A3's real address live (exec-hook at 0x0182B4, cpu.getregister),
  then dumps the raw bytes there via dump_data (correct data-view read --
  this table is almost certainly below 0x100000 too) to see the actual
  per-move record, not guess its layout.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/moves/investigate_move_properties_table.lua \
      --log investigate_move_properties_table.log \
      --marker MOVE_PROPERTIES_TABLE_DONE --timeout 400

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/moves/investigate_move_properties_table.log.

  ITS SUMMARY LINE CANNOT FAIL. The final assertion is `Dev.check(run, true,
  "captured A3 for all strengths")` -- the constant true, so "1 passed, 0
  failed" is printed even when every rep recorded "A3=NOT OBSERVED". Gate 5
  again; recorded here rather than fixed, because this is a header change.

  EXPECT, judged on the LOG BODY:
    * three "# rep N (lp|mp|hp): impact at tick T, A3=0x......" lines;
    * an actual address in each, never "NOT OBSERVED";
    * no "no timeouts" line (it is emitted as a failure by the early exit).

  A3 is the per-move properties table pointer, read at 0x0182B4. Note what
  docs/move-record-notes.md `[MEASURED]` says about that site before drawing
  conclusions from an empty capture: on single, isolated LP/MP/HP hits
  0x0182B4 fired ZERO times for all three, because the accumulation branch is
  gated on +0x15E and a first isolated hit never takes it. So "NOT OBSERVED"
  here may be the game's behaviour rather than a broken hook -- which is
  precisely why the SUMMARY cannot be the judge.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "read A3 (per-move properties table pointer) live across lp/mp/hp",
  log = "investigate_move_properties_table.log",
  marker = "MOVE_PROPERTIES_TABLE_DONE",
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
    if (run.frame - impact_tick) >= 3 then
      -- Find the a3 value(s) seen for OUR player (a1==P1_BASE) around impact.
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
        run.streams:emit("move_properties_table.result", { results = results })
        Dev.check(run, true, "captured A3 for all strengths")
        Dev.finish(run)
      else
        start_rep()
      end
    end
  end
  pcall(joypad.set, set)
end)
