--[[
  WHO WRITES THE MENU STATE WORDS? Archaeology by breakpoint, not by scan.

    lemalta test --alongside \
      --lua scripts/probes/engine/investigate_menu_state_writers.lua \
      --log investigate_menu_state_writers.log \
      --marker MENU_WRITERS_DONE --timeout 60

    MENU_WRITERS_FRAMES=1200 ...   # longer window
    MENU_WRITERS_DIAG=1 ...        # also hold the TEST switch throughout

  Log lands beside this script as investigate_menu_state_writers.log.

  ------------------------------------------------------------------------
  WHY WRITES, AND WHY THIS IS THE RIGHT INSTRUMENT
  ------------------------------------------------------------------------

  Both menus in this game are dispatched from RAM state, and NEITHER has a
  statically visible caller:

    * the operator TEST MENU's own region [0x00DE00, 0x00E100) is reached by
      NO jsr/jmp/bsr/bra from outside it, and by no entry in the resolved
      dispatch index -- searched over the whole 4MB image;
    * the same is true of the SECRET TEST engine [0x004A00, 0x008700), whose
      only inbound calls (0x00541C, 0x00542E) are internal.

  So the entry is not a call. Both dispatchers read a WORD and index a
  PC-relative table with it -- 0x00E0CA and 0x005EA6 both do
  `move.w 0x4(a5),d0` (docs/secret-test-menu-decoded.md section 1) -- which
  means the thing that decides "we are in a menu now" is whatever WRITES
  0xFF8004 and 0xFF8008. A write breakpoint names that instruction directly,
  where a pointer scan over a 4MB image returns thousands of unaligned matches
  in graphics data.

  Searching for the writers also answers the deader question honestly: if
  nothing writes either word across a long window of normal play, then no code
  path in the shipped program moves the game into either menu, which is the
  strongest form of "orphaned" available without a patch.

  DRIVER SHAPE: a synchronous emu.frameadvance() loop, deliberately. A
  registered callback cannot survive what this probe may provoke -- see
  fbneo-rr/docs/harness.md section 3, and investigate_secret_test_boot.lua's
  header for `emu.hardreset()` never returning.

  PASS, all three able to fail:
    1. `the machine ran` -- the control at 0x008E10 fired more than half the
       window, so the game was actually executing and not parked.
    2. `write breakpoints armed` -- every handle came back non-nil. A nil
       handle is the difference between "nothing wrote it" and "nothing was
       watching", and those must never be confused.
    3. `watched words were written OR the run is honest about it` -- always
       true by construction; the COUNT is the finding, and the body prints
       each distinct writing PC.

  READ THE BODY:
    # cursor_w (0xFF8004): N writes from PC 0x...... x M
      -> that PC is the entry path. Decode it with tools/m68k_english.py.
    # cursor_w (0xFF8004): 0 writes
      -> across this window, nothing moved the menu state at all.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local SYS = MemoryMap.SYSTEM_BASE
local DBG = MemoryMap.Debug

local run = Dev.begin{
  title  = "who writes the menu state words 0xFF8004 / 0xFF8008?",
  log    = "investigate_menu_state_writers.log",
  marker = "MENU_WRITERS_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local FRAMES = tonumber(os.getenv("MENU_WRITERS_FRAMES") or "") or 600
local HOLD_DIAG = os.getenv("MENU_WRITERS_DIAG") == "1"

-- The two words both menu engines dispatch on, plus the debug flag -- which
-- has exactly one writer in the whole image (0x00175A, writing ZERO), so a
-- write here from anywhere else would be a genuine discovery on its own.
local WATCH = {
  { addr = SYS + 0x004, kind = "write", name = "cursor_w  (0xFF8004)" },
  { addr = SYS + 0x008, kind = "write", name = "depth_w   (0xFF8008)" },
  { addr = SYS + DBG.FLAG, kind = "write", name = "debugflag (0xFF8085)" },
  { addr = 0x008E10, kind = "exec",  name = "control   (MainGameLoop)" },
}

local count, writers, armed_all = {}, {}, true
local handles = {}
for _, w in ipairs(WATCH) do
  count[w.name] = 0
  writers[w.name] = {}
  local h, err = cpu.setbreak(w.addr, w.kind, function(address, kind, value, pc)
    count[w.name] = count[w.name] + 1
    -- The WRITING INSTRUCTION, which is the whole point. Bucketed by PC so a
    -- loop writing every frame reads as one PC with a big count.
    if pc then writers[w.name][pc] = (writers[w.name][pc] or 0) + 1 end
  end)
  handles[#handles + 1] = h
  if not h then armed_all = false end
  log(("# armed %-22s %-5s at 0x%06X%s"):format(
      w.name, w.kind, w.addr, h and "" or ("  !! FAILED: " .. tostring(err))))
end

local DIAG
if HOLD_DIAG then
  local ok, t = pcall(joypad.get, 1)
  if ok and type(t) == "table" then
    for k in pairs(t) do if k:lower() == "diagnostic" then DIAG = k end end
  end
  log("# holding TEST switch: " .. tostring(DIAG))
end

for f = 1, FRAMES do
  if DIAG then pcall(joypad.set, { [DIAG] = true }) end
  emu.frameadvance()
  if (f % 100) == 0 then
    log(("#   ... f=%d  cursor=%d depth=%d flag=%d control=%d"):format(
        f, count["cursor_w  (0xFF8004)"], count["depth_w   (0xFF8008)"],
        count["debugflag (0xFF8085)"], count["control   (MainGameLoop)"]))
  end
end
if DIAG then pcall(Dev.release_all) end

for _, w in ipairs(WATCH) do
  local n = count[w.name]
  if n == 0 then
    log(("# %-22s 0 %ss"):format(w.name, w.kind))
  else
    local pcs = {}
    for pc in pairs(writers[w.name]) do pcs[#pcs + 1] = pc end
    table.sort(pcs, function(x, y) return writers[w.name][x] > writers[w.name][y] end)
    log(("# %-22s %d %ss from %d distinct PC(s):"):format(w.name, n, w.kind, #pcs))
    for i = 1, math.min(#pcs, 6) do
      log(("#     PC 0x%06X  x%d"):format(pcs[i] % 0x1000000, writers[w.name][pcs[i]]))
    end
  end
end

run.streams:emit("menu_state_writers.result", { frames = FRAMES, counts = count })
for _, h in ipairs(handles) do pcall(cpu.clearbreak, h) end

Dev.check(run, count["control   (MainGameLoop)"] > (FRAMES / 2),
          ("the machine ran (control %d over %d frames)")
          :format(count["control   (MainGameLoop)"], FRAMES))
Dev.check(run, armed_all, "every breakpoint armed -- a nil handle is not a null result")
Dev.finish(run)
