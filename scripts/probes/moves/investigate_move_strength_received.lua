--[[
  What value does MOVE_STRENGTH_RECEIVED (player+0x059) actually take for
  light/medium/heavy punch? Needed to look up the right row in the
  pushback-curve table (0x027DEA-0x27DF8's double-indirect lookup, selected
  by this field) and measure each curve's real length from the ROM, rather
  than assume the 0x00/0x02/0x04 Light/Medium/Heavy convention mentioned in
  guardCancel.lua's comments applies here without checking.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/moves/investigate_move_strength_received.lua \
      --log investigate_move_strength_received.log \
      --marker MOVE_STRENGTH_RECEIVED_DONE --timeout 400

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/moves/investigate_move_strength_received.log.

  SUPERSEDED -- read investigate_move_strength_received_v2.lua first.
  docs/probe-inventory.md names this the only superseded pair in the tree. v2
  exists because this version watched one base; v2 watches P1_BASE+0x059 and
  P2_BASE+0x059 together, which is what distinguishes "the defender records the
  strength it received" from "the attacker records the strength it threw".

  EXPECT: SUMMARY: 1 passed, 0 failed -- "every strength rep completed"
  (lp/mp/hp, savestate reloaded between reps). The early exit reports "no
  timeouts" as a FAILURE when a rep runs out of window.

  READ THE PER-STRENGTH VALUES, and be wary of the trap docs/move-record-
  handoff.md names outright: a strength-ordered sample cannot distinguish a
  strength-ordered field from a coincidence over three points. Three values
  ascending with lp/mp/hp is the expected shape and is NOT by itself evidence
  the field means "strength received".

  `[OPEN]` -- no committed log sits beside this probe.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "read MOVE_STRENGTH_RECEIVED for lp/mp/hp",
  log = "investigate_move_strength_received.log",
  marker = "MOVE_STRENGTH_RECEIVED_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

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
    if strength_i > #STRENGTHS then done = true else start_rep() end
    if done then Dev.check(run, false, "no timeouts"); Dev.finish(run) end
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
      local strength_val = memory.readbyte(MemoryMap.P1_BASE + 0x059)
      log(("# rep %d (%s): impact at tick %d, MOVE_STRENGTH_RECEIVED (0x059) = %d (0x%02X)")
            :format(strength_i, STRENGTHS[strength_i], impact_tick, strength_val, strength_val))
      results[#results+1] = { strength = STRENGTHS[strength_i], value = strength_val, timed_out = false }
      strength_i = strength_i + 1
      if strength_i > #STRENGTHS then
        done = true
      else
        start_rep()
      end
    end
  end
  pcall(joypad.set, set)

  if done and not run.marker_emitted then
    run.marker_emitted = true
    log("# --- summary ---")
    for _, r in ipairs(results) do
      if r.timed_out then
        log(("#   %-4s TIMED OUT"):format(r.strength))
      else
        log(("#   %-4s -> MOVE_STRENGTH_RECEIVED = %d (0x%02X)"):format(r.strength, r.value, r.value))
      end
    end
    run.streams:emit("move_strength_received.result", { results = results })
    local all_ok = true
    for _, r in ipairs(results) do if r.timed_out then all_ok = false end end
    Dev.check(run, all_ok, "every strength rep completed")
    Dev.finish(run)
  end
end)
