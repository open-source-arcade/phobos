--[[
  Can the operator TEST MENU be entered by holding the TEST switch through a
  RESET -- the way a cabinet does it -- and does the SECRET TEST engine run
  once it is?

  Run (the rig must be EMPTY first -- `lemalta status`):

    lemalta test --alongside \
      --lua scripts/probes/engine/investigate_secret_test_boot.lua \
      --log investigate_secret_test_boot.log \
      --marker SECRET_TEST_BOOT_DONE --timeout 300

    SECRET_TEST_BOOT_FRAMES=2400 ...   # longer, if boot needs it
    SECRET_TEST_BOOT_NORESET=1 ...     # hold TEST, DO NOT reset: the control
                                       # for "did the reset do anything at all"

  Log lands beside this script as investigate_secret_test_boot.log.

  ------------------------------------------------------------------------
  WHY THIS EXISTS AS A SECOND PROBE, AND WHY THE DRIVER SHAPE IS THE POINT
  ------------------------------------------------------------------------

  `investigate_secret_test_reachable.lua` established, over nine runs, that
  pressing Diagnostic MID-MATCH opens neither menu, and that a boot cannot be
  driven from a REGISTERED CALLBACK at all: the joypad `Reset` input ends the
  run after ~11 frames, and `emu.hardreset()` never even returns -- the log
  line after the call never appears, and the callback stops at that frame.

  Both of those probes are driven by the emulator CALLING the script
  (`emu.registerafter`, or the frameskip tick stream). This one uses the other
  architecture in this repo, the one `scripts/probes/engine/bp_prove_move.lua`
  uses: a synchronous `emu.frameadvance()` loop where THE SCRIPT OWNS THE
  LOOP. A reset that destroys a registered callback does not necessarily
  destroy a script that is the driver, and whether it does is the first thing
  this measures -- it is undocumented either way (`emu.hardreset`'s
  fbneo-rr/docs/LUA_API.md entry is a signature with no description).

  That loop is also why `joypad.set` is called unconditionally here: in the
  synchronous architecture it is proven safe at scale -- bp_prove_move.lua
  calls it for 900 frames -- unlike the empty-set-inside-a-callback case whose
  mechanism is still `[OPEN]` (fbneo-rr/docs/harness.md section 7).

  PASS, and all three can fail:
    1. `loop survived the reset` -- frames continued after emu.hardreset().
       If this is red, the synchronous architecture is no better than the
       callback one and the boot route is closed to Lua entirely.
    2. `the machine is executing` -- control (0x008E10) or either operator
       address fired. All-zero means the machine went somewhere unwatched and
       nothing below can be read as being about the menu.
    3. `TEST was held` -- the SERVICE flag 0xFF8065 was seen non-zero, so the
       press reached the game rather than a key name the driver lacks.

  THE RESULT IS THE BODY. `opmenu_page` or `opmenu_text` firing means the
  cabinet menu is running -- then take a savestate (see the tail) so no later
  run has to time inputs again, and photograph it with
  `DISPLAY=:3 import -window root`, never `screenshot --which canvas`, which
  crops silently.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local SYS = MemoryMap.SYSTEM_BASE
local DBG = MemoryMap.Debug

local run = Dev.begin{
  title  = "hold TEST through a reset: does the cabinet menu run?",
  log    = "investigate_secret_test_boot.log",
  marker = "SECRET_TEST_BOOT_DONE",
  -- A known-good start, verified, before anything is reset out of it: a rig
  -- that never loaded the state is a different failure from one that reset.
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local FRAMES  = tonumber(os.getenv("SECRET_TEST_BOOT_FRAMES") or "") or 1200
local NORESET = os.getenv("SECRET_TEST_BOOT_NORESET") == "1"
-- SECRET_TEST_BOOT_TAP=N -- press TEST for N frames and then RELEASE it, rather
-- than holding it for the whole run. Every run so far held it continuously for
-- 600-1800 frames and the machine sat with a UNIFORMLY BLANK screen (measured:
-- 1 unique colour in the game area) and no menu code executing. A switch the
-- ROM reads on RELEASE, or an entry path that waits for it to clear, would look
-- exactly like that -- so this is the variable nobody has moved.
local TAP = tonumber(os.getenv("SECRET_TEST_BOOT_TAP") or "") or 0

local WATCH = {
  { addr = 0x004E8A, name = "engine_dispatch" },
  { addr = 0x005EA6, name = "item_dispatch" },
  { addr = 0x005A46, name = "depth_dispatch" },
  { addr = 0x00E0CA, name = "opmenu_page" },
  { addr = 0x0112FC, name = "opmenu_text" },
  { addr = 0x008E10, name = "control" },
}
local count, handles = {}, {}
for _, w in ipairs(WATCH) do
  count[w.name] = 0
  local h, err = cpu.setbreak(w.addr, "exec", function()
    count[w.name] = count[w.name] + 1
  end)
  handles[#handles + 1] = h
  log(("# armed 0x%06X %-16s%s"):format(w.addr, w.name,
      h and "" or ("  !! FAILED: " .. tostring(err))))
end

-- The TEST switch by its real driver name. joypad.get enumerates the driver's
-- own input list, so "Diagnostic" is the CPS2 test switch and "Service" the
-- operator credit button -- [SOURCE] fbneo-rr src/burn/drv/capcom/d_cps2.cpp,
-- {"Diagnostic", BIT_DIGITAL, CpsInp021+1, "diag"}. Discovered, never guessed.
local DIAG
do
  local ok, t = pcall(joypad.get, 1)
  if ok and type(t) == "table" then
    for k in pairs(t) do if k:lower() == "diagnostic" then DIAG = k end end
  end
  log("# TEST switch key: " .. tostring(DIAG))
end
Dev.check(run, DIAG ~= nil, "the driver exposes a Diagnostic (TEST) input")

local function counts_line(tag, frame)
  log(("#   %s f=%d  control=%d  opmenu=%d/%d  engine=%d/%d/%d  sf=0x%02X")
      :format(tag, frame, count.control, count.opmenu_page, count.opmenu_text,
              count.engine_dispatch, count.item_dispatch, count.depth_dispatch,
              memory.readbyte(SYS + DBG.SERVICE_BUTTON_FLAG)))
end

local reset_frame, frames_after_reset, service_seen = -1, 0, 0
local pc_hist, pc_samples = {}, 0
-- SECRET_TEST_BOOT_TRACE=0 turns tracing off; it is the expensive part and
-- the run is still meaningful without it.
local TRACE = os.getenv("SECRET_TEST_BOOT_TRACE") ~= "0"
if TRACE then
  local okt, err = pcall(cpu.trace, true)
  log("# cpu.trace(true): " .. (okt and "on" or ("FAILED -- " .. tostring(err))))
end
local reset_called, reset_returned = false, false

for f = 1, FRAMES do
  -- HELD, every frame, non-empty by construction.
  local holding = (TAP == 0) or (f <= TAP)
  if DIAG and holding then pcall(joypad.set, { [DIAG] = true }) end
  if DIAG and TAP > 0 and f == TAP + 1 then
    pcall(Dev.release_all)
    log(("# released TEST at f=%d after a %d-frame tap"):format(f, TAP))
  end

  if f == 3 and not NORESET and not reset_called then
    reset_called = true
    log("# calling emu.hardreset() -- if a line appears below it, it RETURNED")
    local ok, err = pcall(function() return emu.hardreset() end)
    reset_returned = true
    reset_frame = f
    log(("# emu.hardreset() returned: %s%s"):format(
        tostring(ok), ok and "" or (" -- " .. tostring(err))))
  end

  emu.frameadvance()
  if reset_called then frames_after_reset = frames_after_reset + 1 end

  -- WHERE THE MACHINE ACTUALLY IS, through the ring buffer built for it.
  -- [MEASURED] calling cpu.getpc() every frame wedged this run before frame
  -- 60 -- zero breadcrumbs, where the identical run without it completed in
  -- ~30s. cpu.trace records every executed PC in C and cpu.tracedrain empties
  -- it, so the Lua cost is one call per DRAIN rather than per frame.
  -- Bucketed to 0x100: a tight loop should read as one bucket with a big
  -- count, not a hundred singletons.
  if TRACE and (f % 30) == 0 then
    local okd, pcs, total = pcall(cpu.tracedrain, 4000)
    if okd and type(pcs) == "table" then
      pc_samples = pc_samples + (tonumber(total) or #pcs)
      for i = 1, #pcs do
        local b = pcs[i] - (pcs[i] % 0x100)
        pc_hist[b] = (pc_hist[b] or 0) + 1
      end
    end
  end

  local sf = memory.readbyte(SYS + DBG.SERVICE_BUTTON_FLAG)
  if sf > service_seen then service_seen = sf end
  if (f % 60) == 0 then counts_line("...", f) end
end
if DIAG then pcall(Dev.release_all) end

counts_line("end", FRAMES)
log(("# reset: called=%s returned=%s at f=%d, %d frames ran after it")
    :format(tostring(reset_called), tostring(reset_returned), reset_frame,
            frames_after_reset))
if TRACE then pcall(cpu.trace, false) end
log(("# service flag high-water: 0x%02X"):format(service_seen))

-- WHERE IT WENT, most-visited first. The operator menu's own loop lives in
-- 0x00DFC8..0x011500 and the SECRET TEST engine in 0x004E00..0x008700, so a
-- bucket inside either names the answer directly; anything else names the
-- routine to decode next with tools/m68k_english.py.
do
  local buckets = {}
  for b in pairs(pc_hist) do buckets[#buckets + 1] = b end
  table.sort(buckets, function(x, y) return pc_hist[x] > pc_hist[y] end)
  log(("# PC sampled %d time(s), %d distinct 0x100-buckets:"):format(pc_samples, #buckets))
  for i = 1, math.min(#buckets, 8) do
    local b = buckets[i]
    local where =
      (b >= 0x004E00 and b < 0x008700) and "  <-- SECRET TEST engine" or
      (b >= 0x00DFC8 and b < 0x011500) and "  <-- operator TEST MENU" or ""
    log(("#   0x%06X..%03X  %d%s"):format(b, b % 0x1000 + 0xFF, pc_hist[b], where))
  end
end

local opmenu = count.opmenu_page + count.opmenu_text
local engine = count.engine_dispatch + count.item_dispatch + count.depth_dispatch
log(("# VERDICT: cabinet menu %s, SECRET TEST engine %s")
    :format(opmenu > 0 and ("RAN (" .. opmenu .. " firings)") or "did not run",
            engine > 0 and ("RAN (" .. engine .. " firings)") or "did not run"))
if opmenu > 0 then
  log("# NEXT: take a savestate here so no later run has to time inputs --")
  log("#       see scripts/probes/css/css_make_savestate.lua for the pattern.")
end

run.streams:emit("secret_test_boot.result", {
  frames = FRAMES, noreset = NORESET, counts = count,
  reset_called = reset_called, reset_returned = reset_returned,
  frames_after_reset = frames_after_reset, service_flag = service_seen,
})
for _, h in ipairs(handles) do pcall(cpu.clearbreak, h) end

Dev.check(run, NORESET or frames_after_reset > 100,
          ("loop survived the reset (%d frames after it)"):format(frames_after_reset))
Dev.check(run, (count.control + opmenu) > 0,
          ("the machine is executing somewhere watched (control=%d opmenu=%d)")
          :format(count.control, opmenu))
Dev.check(run, service_seen ~= 0,
          ("TEST was held -- service flag reached 0x%02X"):format(service_seen))
Dev.finish(run)
