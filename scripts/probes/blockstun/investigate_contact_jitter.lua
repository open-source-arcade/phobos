--[[
  Test for genuine engine nondeterminism vs. a bug in this session's own
  test scripts (an earlier version had one: no input held once "close
  enough", so the characters drifted apart between attack windows).

  Sidesteps the file-based savestate.save() API entirely -- it reported
  success but never actually wrote a file anywhere findable on disk (three
  candidate directories checked, none had it). Per the user's hint, there's
  a separate in-RAM API (savestate.save_mem(int)/load_mem(int), frame-
  indexed slots, no file I/O) meant for exactly this kind of fast, repeated
  rewind. One self-contained script: load the base file savestate once,
  close distance to point-blank, snapshot to RAM slot 1, then for each of 5
  reps: load_mem(1) (instant rewind to point-blank, fully settled, no drift
  possible since there's no distance-closing step to repeat), wait 20
  frames, punch identically, measure. The only way results could differ
  between reps is genuine engine nondeterminism, not a scripting bug.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/blockstun/investigate_contact_jitter.lua \
      --log investigate_contact_jitter.log \
      --marker CONTACT_JITTER_DONE --timeout 400

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/blockstun/investigate_contact_jitter.log.

  EXPECT: SUMMARY: 1 passed, 0 failed -- "all reps completed" (#results == 5).
  The three early-exit branches all report a FAILURE by design and each names
  what went wrong: "point-blank distance reached" (the walk-in never closed),
  "settled before timeout" (the neutral settle never quiesced), and
  "savestate.save_mem succeeded" (the in-RAM snapshot the whole method rests on
  did not take).

  THE MEASUREMENT IS THE SPREAD ACROSS THE 5 REPS, not the pass line. The
  method is: snapshot point-blank to RAM once, then restore and punch
  identically five times. Identical inputs from an identical machine state must
  give identical results -- so any variation between the five is the jitter
  being hunted, and ZERO variation is the expected, informative outcome. Five
  identical reps is the pass; a spread is the finding.

  `[OPEN]` -- no committed log sits beside this probe, so there is no recorded
  spread to compare against.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local base = MemoryMap.P1_BASE

local run = Dev.begin{
  title = "contact-jitter test: snapshot point-blank to RAM, punch identically 5x",
  log = "investigate_contact_jitter.log",
  marker = "CONTACT_JITTER_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local function x_of(b) return memory.readword(b + P.X_POS) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end

local RAM_SLOT = 1
local REPS = 5
local WAIT_FRAMES = 20
local PUNCH_TICKS = 4

local phase = "close_distance"
local settle_ticks = 0
local snapshot_taken = false
local rep_i = 0
local rel_start_tick = nil
local impact_tick = nil
local blockstun_at_impact = nil
local punch_ticks_done = 0
local results = {}
local done = false
local TICKS_MAX_SETUP = 600
local TICKS_PER_REP_MAX = 200

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local function start_rep()
  rep_i = rep_i + 1
  local ok, err = pcall(savestate.load_mem, RAM_SLOT)
  if not ok then log(("# savestate.load_mem failed: %s"):format(tostring(err))) end
  rel_start_tick = run.frame
  impact_tick = nil
  blockstun_at_impact = nil
  punch_ticks_done = 0
  log(("# --- rep %d/%d ---"):format(rep_i, REPS))
end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1

  local set = {}

  if phase == "close_distance" then
    if run.frame > TICKS_MAX_SETUP then
      done = true
      log("# TIMEOUT during setup -- distance never closed")
      Dev.check(run, false, "point-blank distance reached")
      Dev.finish(run)
      return
    end
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then
      phase = "settle"
      log(("# tick %d: reached point-blank (dx=%d), settling before snapshot"):format(run.frame, dx))
    end
    pcall(joypad.set, set)
    return
  elseif phase == "settle" then
    if run.frame > TICKS_MAX_SETUP then
      done = true
      Dev.check(run, false, "settled before timeout")
      Dev.finish(run)
      return
    end
    settle_ticks = settle_ticks + 1
    pcall(joypad.set, {})
    if settle_ticks >= 30 then
      local ok, err = pcall(savestate.save_mem, RAM_SLOT)
      log(("# snapshot to RAM slot %d: %s"):format(RAM_SLOT, tostring(ok and "ok" or err)))
      if not ok then
        done = true
        Dev.check(run, false, "savestate.save_mem succeeded")
        Dev.finish(run)
        return
      end
      phase = "reps"
      start_rep()
    end
    return
  end

  -- phase == "reps"
  local rel = run.frame - rel_start_tick
  if rel > TICKS_PER_REP_MAX then
    log(("# rep %d: TIMED OUT without impact"):format(rep_i))
    results[#results+1] = { rep = rep_i, impact_rel = nil, blockstun = nil }
    if rep_i >= REPS then
      done = true
    else
      start_rep()
    end
  else
    if rel >= WAIT_FRAMES and punch_ticks_done < PUNCH_TICKS then
      set[keys2.hp] = true
      punch_ticks_done = punch_ticks_done + 1
    end
    pcall(joypad.set, set)

    if not impact_tick and blockstun() ~= 0 then
      impact_tick = rel
      blockstun_at_impact = blockstun()
      log(("# rep %d: impact at rel=%d, blockstun=%d"):format(rep_i, impact_tick, blockstun_at_impact))
      results[#results+1] = { rep = rep_i, impact_rel = impact_tick, blockstun = blockstun_at_impact }
      if rep_i >= REPS then
        done = true
      else
        start_rep()
      end
    end
  end

  if done then
    log("# --- summary: impact_rel, blockstun-at-impact per rep ---")
    for _, r in ipairs(results) do
      log(("#   rep %d: impact_rel=%s blockstun=%s"):format(r.rep, tostring(r.impact_rel), tostring(r.blockstun)))
    end
    local all_same = true
    for _, r in ipairs(results) do
      if r.impact_rel ~= results[1].impact_rel or r.blockstun ~= results[1].blockstun then
        all_same = false
      end
    end
    log(all_same
        and "# -> IDENTICAL across all reps -- deterministic, no jitter"
        or "# -> DIFFERS across reps despite byte-identical scripted input -- genuine nondeterminism")
    run.streams:emit("contact_jitter.result", { results = results, deterministic = all_same })
    Dev.check(run, #results == REPS, "all reps completed")
    Dev.finish(run)
  end
end)
