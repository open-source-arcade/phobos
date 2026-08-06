--[[
  Reproduce the two reported training-mode failures under the REAL stack:
    1. "crossing the axis bugs the script out" -- a reactive subscriber
       throws when the players switch sides (console showed a truncated
       "reactive: subscriber error: ..." spam).
    2. a suspected Lua-heap leak (profiler: +KB climbing between GCs).

  Method: require the actual production master script (full trainer stack,
  all subscribers live), turn on Reactive.capture_tracebacks BEFORE it
  loads so the first error arrives with a full stack, then:
    - use the production char-select driver to start a FRESH match, so
      the stack observes a real match_begun transition;
    - drive P1 with forward walk + forward jumps until the players have
      switched sides several times, streaming X positions and both FACING
      bytes every change (the empirical answer to "does the facing byte
      hold a third value mid-flip");
    - sample collectgarbage("count") every 60 frames the whole run (the
      leak-vs-churn answer: a rising floor is a leak, a sawtooth is not);
    - finish with a full dump of Reactive.error_counts and the first
      captured tracebacks.

  The master script owns emu.registerafter; this probe chains onto it
  (registerafter returns the previous callback) rather than clobbering.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/side_switch_repro.lua \
      --log side_switch_repro.log --marker SIDE_SWITCH_DONE --timeout 300 --follow side

  Output: scripts/probes/engine/side_switch_repro.log, and side.state /
  side.switch / lua.heap records in side_switch_repro.ndjson beside it.

  EXPECT, AND THIS IS THE UNUSUAL PART: A CRASH, NOT A SUMMARY. This probe
  has never been observed to finish. The committed log --
  dev-scripts/side_switch_repro.log, 2026-07-27 (the pre-move location) --
  ends mid-run, with no SUMMARY and no marker:

      # streams: side_switch_repro.ndjson (run side_switch_repro-20260727-002217)
      # loading the production training stack

  and side_switch_repro.ndjson is 0 bytes. Not one probe line after the
  require. Commit f7acf8c records why in its own message: loading the full
  stack on the headless rig killed the emulator with an access violation in
  d3d9.dll (user-captured report 23:48:41, build 22:47:58). The file was kept
  deliberately -- it is the best repro candidate for that C++ crash. Handoff
  note: ~/dev/anita/d3d9-crash-note.md. `[MEASURED 2026-07-27]`

  So today, pasting the command above should be expected to hang until the
  300s timeout with the log ending at "# loading the production training
  stack". THAT IS THE CURRENT RESULT, not a broken run. The same commit also
  records that the side-switch bug report itself was WITHDRAWN before this
  ever got to drive, so the reactive question below is untested rather than
  answered. `[OPEN]`

  A RUN THAT GETS FURTHER (i.e. the d3d9 crash is fixed) should show, in
  order: "# requesting a fresh match via the production char-select driver",
  "# fresh match live; match_begun=true", six "# SIDE SWITCH n/6" lines, the
  "# reactive errors: N distinct, M total" line, the heap triple, and
  `SUMMARY: 2 passed, 0 failed`.

  BUT THAT SUMMARY IS NEARLY EMPTY, AND THE HEADER HAS TO SAY SO. Of the two
  end-of-run checks, one is the literal constant `Dev.check(run, true, ...)`
  -- it reports the subscriber-error count and CANNOT FAIL at any value. So
  `2 passed` is compatible with zero errors and with thousands. The only
  check that can fail on a completed run is the non-vacuity one, switches >=
  6. Judge the two things this probe exists for on the LOG BODY:

    * REACTIVE  "# reactive errors: 0 distinct, 0 total" is the clean
      result. Anything else is the bug reproduced, and the
      "---- first occurrence with stack ----" blocks below it are the
      finding. A "# FACING TRANSIENT:" line anywhere means FACING held a
      value that was neither 0 nor 1 mid-flip, which is the concrete
      mechanism the report guessed at.
    * HEAP  "# heap: first sample A KB, post-1800f floor B KB, final C KB".
      A rising FLOOR is a leak; a sawtooth around a flat floor is churn. The
      cooldown phase is hands-off precisely so growth there is retention
      rather than input allocation. Nothing asserts any of this.

  FAIL LOOKS LIKE, once it runs at all:
    * `SUMMARY: 1 passed, 1 failed` with "achieved side switches by driving
      (got 0)" -- 5400 frames of walk-and-hop never crossed the axis. The
      walk direction is derived from P1's FACING byte, so a FACING read that
      is wrong makes P1 walk away forever and this is what it looks like.
    * `SUMMARY: 0 passed, 1 failed` with "fresh match started" -- the
      char-select driver went idle without producing a match; the preceding
      "# char-select driver idle but no match:" line carries its status.
]]

-- Instrument the error path BEFORE the stack loads, so even subscribe-time
-- errors are captured with stacks.
local Reactive = require 'scripts.core.reactive'
Reactive.capture_tracebacks = true
local first_errors = {}
local base_on_error = Reactive.on_error
Reactive.on_error = function(err)
  local head = tostring(err):match("^[^\n]*")
  if not first_errors[head] then first_errors[head] = tostring(err) end
  base_on_error(err)
end

local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local GamePhase  = require 'scripts.state.game-phase'

local run = Dev.begin{
  title = "side-switch repro under the full training stack",
  log = "side_switch_repro.log",
  marker = "SIDE_SWITCH_DONE",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys

-- Load the whole production stack. This registers its own before/after/gui
-- hooks exactly as a real training session would.
log("# loading the production training stack")
require 'scripts.vsav_training_master_script'
local CharSelect = require 'scripts.state.char-select'

local P1X = MemoryMap.addr(1, MemoryMap.Player.X_POS)
local P2X = MemoryMap.addr(2, MemoryMap.Player.X_POS)
local P1F = MemoryMap.addr(1, MemoryMap.Player.FACING)
local P2F = MemoryMap.addr(2, MemoryMap.Player.FACING)

local WANT_SWITCHES = 6
local switches, last_sign = 0, nil
local phase, pframe = "fresh_match", 0
local jump_cycle = 0
local prev_snap = nil
local heap0, heap_min_late = nil, nil

local function snap_positions()
  local p1x, p2x = memory.readword(P1X), memory.readword(P2X)
  local p1f, p2f = memory.readbyte(P1F), memory.readbyte(P2F)
  local key = string.format("%d/%d/%d/%d", p1x, p2x, p1f, p2f)
  if key ~= prev_snap then
    prev_snap = key
    run.streams:emit("side.state", {p1x = p1x, p2x = p2x, p1f = p1f, p2f = p2f,
                                    sign = p1x < p2x and -1 or 1})
    -- The question under test: does FACING ever hold a value that is
    -- neither 0 nor 1? Log it loudly the instant it does.
    if (p1f > 1) or (p2f > 1) then
      log(string.format("# FACING TRANSIENT: P1F=0x%02X P2F=0x%02X (p1x=%d p2x=%d)",
          p1f, p2f, p1x, p2x))
    end
  end
  local sign = (p1x == p2x) and last_sign or (p1x < p2x)
  if last_sign ~= nil and sign ~= nil and sign ~= last_sign then
    switches = switches + 1
    log(string.format("# SIDE SWITCH %d/%d at frame %d (p1x=%d p2x=%d)",
        switches, WANT_SWITCHES, run.frame, p1x, p2x))
    run.streams:emit("side.switch", {n = switches, p1x = p1x, p2x = p2x})
  end
  last_sign = sign
end

local function heap_sample()
  if run.frame % 60 ~= 0 then return end
  local kb = collectgarbage("count")
  heap0 = heap0 or kb
  if run.frame > 1800 then
    heap_min_late = math.min(heap_min_late or kb, kb)
  end
  run.streams:emit("lua.heap", {kb = kb})
end

local function probe_frame()
  run.frame = run.frame + 1
  pframe = pframe + 1
  heap_sample()

  if phase == "fresh_match" then
    if pframe == 1 then
      log("# requesting a fresh match via the production char-select driver")
      CharSelect.request(0x01, 0x05)   -- Demitri vs Morrigan, the boot pair
    elseif not CharSelect.active() then
      if GamePhase.in_match(1) then
        log("# fresh match live; match_begun=" ..
            tostring(globals and globals.state and globals.state.game_state
                     and globals.state.game_state.match_begun))
        phase, pframe = "drive", 0
      else
        log("# char-select driver idle but no match: " .. CharSelect.status())
        Dev.check(run, false, "fresh match started")
        Dev.finish(run)
        return
      end
    elseif pframe > 3600 then
      Dev.check(run, false, "fresh match within a minute")
      Dev.finish(run)
      return
    end
    return
  end

  if phase == "drive" then
    snap_positions()
    if switches >= WANT_SWITCHES then
      pcall(joypad.set, {})
      phase, pframe = "cooldown", 0
      log("# target switches reached; 20s cooldown for heap trend")
      return
    end
    if pframe > 5400 then
      Dev.check(run, false, "achieved side switches by driving (got "
                .. switches .. ")")
      phase, pframe = "report", 0
      return
    end
    -- Walk toward P2, hopping forward every ~50 frames: close the gap,
    -- then arc over. Facing flips (the game's own turn-around) do the
    -- direction bookkeeping for us: "toward" is whatever P1 faces.
    jump_cycle = (jump_cycle + 1) % 50
    local toward = (memory.readbyte(P1F) == 1) and "P1 Right" or "P1 Left"
    local set = { [toward] = true }
    if jump_cycle < 12 then set["P1 Up"] = true end
    pcall(joypad.set, set)
    return
  end

  if phase == "cooldown" then
    -- Hands off: any heap growth here is retention, not input churn.
    snap_positions()
    if pframe >= 1200 then phase, pframe = "report", 0 end
    return
  end

  if phase == "report" then
    local err_kinds, err_total = 0, 0
    for _, n in pairs(Reactive.error_counts) do
      err_kinds = err_kinds + 1
      err_total = err_total + n
    end
    log(string.format("# reactive errors: %d distinct, %d total", err_kinds, err_total))
    for head, text in pairs(first_errors) do
      log("# ---- first occurrence with stack ----")
      for line in text:gmatch("[^\n]+") do log("#   " .. line) end
    end
    local kb = collectgarbage("count")
    log(string.format("# heap: first sample %.0f KB, post-1800f floor %.0f KB, final %.0f KB",
        heap0 or -1, heap_min_late or -1, kb))

    Dev.check(run, switches >= WANT_SWITCHES,
      string.format("players switched sides %d time(s)", switches))
    -- The bug report is REPRODUCED when errors fired; this check states the
    -- outcome either way rather than asserting a direction.
    Dev.check(run, true, string.format(
      "observed %d subscriber error(s) across the run (see stacks above)", err_total))
    Dev.finish(run)
    phase = "done"
    return
  end
end

-- Chain onto the master's after-hook rather than replacing it.
local prev_after = emu.registerafter(function()
  if prev_after then prev_after() end
  probe_frame()
end)
