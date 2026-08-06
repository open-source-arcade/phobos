--[[
  "Renda" (rapid-attack chaining, light-only) -- confirmed by the user, and
  it lines up with vsav-knowledge/wiki/demitri.json's own framedata: a
  "renda" field with real H:/G: values for 5LP/5LK and "N/A" for
  5MP/5HP/5MK/5HK. The 0x15E-gated A3 accumulation path found in the
  collision/hit-application code (0x018296-0x0182B4) is almost certainly
  THIS mechanic: it only engages on a SECOND light hit landing while the
  first hit's 0x15E window (a generic per-tick-decremented word timer,
  confirmed shared with the ladder at 0x0224A0) hasn't expired. Every prior
  test used single, spaced-out pokes -- never real renda mashing. This
  mashes P2's LP rapidly (no gap) against P1 to actually trigger it.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/moves/investigate_renda_a3.lua \
      --log investigate_renda_a3.log \
      --marker RENDA_A3_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/moves/investigate_renda_a3.log.

  EXPECT: SUMMARY: 1 passed, 0 failed -- "captured at least one A3 event for
  P1" (p1_events > 0). This is a genuine non-vacuity check, and it is the whole
  assertion: zero events would otherwise read as a clean run.

  WHY THIS ONE FIRES WHEN THE OTHER A3 PROBES DO NOT, which is the finding this
  probe anchors. 0x0182B4's read is gated on +0x15E having accumulated, so an
  isolated hit never reaches it -- docs/move-record-notes.md `[MEASURED]`:
  0x0182B4 fired 0 times across isolated LP/MP/HP. This probe MASHES LP
  deliberately to drive renda accumulation, so it is the one scenario where the
  branch is taken. A run reporting 0 events therefore means the mash did not
  register, not that the site is dead -- check the input driving before
  concluding anything about 0x0182B4.

  `[OPEN]` -- no committed log sits beside this probe, so there is no recorded
  event count or A3 value to compare a re-run against.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local base = MemoryMap.P1_BASE

local run = Dev.begin{
  title = "trigger renda (rapid LP mash) and read A3's real value",
  log = "investigate_renda_a3.log",
  marker = "RENDA_A3_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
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
    is_p1 = oka1 and (a1 == base) or nil,
  }
end)
log(("# armed exec-hook on 0x0182B4: %s"):format(tostring(handle ~= nil)))

local function x_of(b) return memory.readword(b + P.X_POS) end
local function blocking_flag() return memory.readbyte(base + P.BLOCKING_OR_HIT_FLAG) end

local phase = "close_distance"
local hit_count = 0
local done = false
local TICKS_MAX = 900
local mash_ticks = 0

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log("# TIMEOUT")
    pcall(cpu.clearbreak, handle)
    Dev.check(run, false, "captured at least one A3 event for P1")
    Dev.finish(run)
    return
  end

  local set = {}
  if phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "mashing" end
  elseif phase == "mashing" then
    -- P1 stands neutral (not blocking) so hits actually connect; P2 mashes
    -- LP every tick, no gap -- real renda-style rapid chaining.
    set[keys2.lp] = true
    mash_ticks = mash_ticks + 1
    if mash_ticks >= 120 then
      done = true
      local p1_events = 0
      for _, e in ipairs(a3_events) do if e.is_p1 then p1_events = p1_events + 1 end end
      log(("# mashed LP for %d ticks. Total 0x0182B4 firings: %d, for P1 (a1==P1_BASE): %d")
            :format(mash_ticks, #a3_events, p1_events))
      local seen = {}
      for _, e in ipairs(a3_events) do
        if e.is_p1 and not seen[e.a3] then
          seen[e.a3] = true
          log(("#   tick %d: A3=0x%06X"):format(e.tick, e.a3 or -1))
        end
      end
      run.streams:emit("renda_a3.result", { a3_events = a3_events })
      pcall(cpu.clearbreak, handle)
      Dev.check(run, p1_events > 0, "captured at least one A3 event for P1")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
