--[[
  Does VSAV's SECRET TEST engine ever EXECUTE, and if so, who calls it?

  `docs/secret-test-menu-decoded.md` decoded a nine-item developer menu
  (`SECRET TEST`: OBJECT TEST, SCROLL 1-3, CHARACTER TEST, BLOCK 1-3,
  MESSAGE TEST) out of the ROM image. Nothing has ever seen it run. This is
  the first live look, and it is deliberately the CHEAPEST question rather
  than the interesting one: not "how do we open it" but "does the shipped
  program ever go there at all".

  WHY THAT IS THE QUESTION. No dispatch site OUTSIDE the engine targets
  anything inside it -- searched over the whole resolved dispatch index
  (fbneo-rr/annotations/vsavj-dispatch.json) for [0x004A00, 0x008700), and
  the only calls found into 0x005EA6 / 0x005A46 are from 0x00541C / 0x00542E,
  both INSIDE the block. That scan cannot see `jsr (An)`, `jsr (d16,An)`, a
  pointer held in RAM, or a PC-relative table the resolver did not classify
  -- so it is not proof of absence, which is exactly why this runs.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    SECRET_TEST_TICKS=300 lemalta test --alongside \
      --lua scripts/probes/engine/investigate_secret_test_reachable.lua \
      --log investigate_secret_test_reachable.log \
      --marker SECRET_TEST_REACHABLE_DONE --timeout 220

  Env knobs, each of which exists because it settled something:
    SECRET_TEST_TICKS=N       window length. 300 is the measured-good size.
    SECRET_TEST_FORCE_FLAG=1  hold the debug flag 0xFF8085 non-zero, with
                              0xFFF422 bit 1, every frame.
    SECRET_TEST_NO_BREAK=1    arm nothing -- separates "the menu is
                              unreachable" from "the breakpoints did nothing".
    SECRET_TEST_NO_INPUT=1    drive no inputs -- separates the walk from the
                              driver.
    SECRET_TEST_BOOT=1        press Reset, then hold TEST through the boot.
                              DOES NOT WORK -- see MEASURED (4) below.
    VSAV_HOLD=1               longer window, for landing a screenshot.

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name beside
  the script, which is where FBNeo's chdir() puts it. A --log carrying a
  directory is resolved against the checkout root instead -- the poller then
  watches a file nothing writes, times out, and reports a HANG on a run that
  finished.

  Log lands at scripts/probes/engine/investigate_secret_test_reachable.log.
  `VSAV_HOLD=1` lengthens the run so a screenshot can land on it.

  WHAT IT ASSERTS. Two checks, both able to fail, and READ THEM AGAINST THE
  BODY rather than as a verdict on the menu:
    1. `control fired` -- 0x008E10 (MainGameLoop's tick counter,
       docs/game-loop.md section 2) fired more than half the window. THIS
       LEGITIMATELY GOES RED once the walk presses Diagnostic, because that
       press takes the 68k out of MainGameLoop and it never returns -- see
       MEASURED (3). Red here plus zeros everywhere else is the shape of
       "the machine left the loop and went nowhere we are watching".
    2. `service press landed` -- 0xFF8065 seen non-zero, proving the input
       reached the game rather than a key name the driver does not have.
       A probe that presses nothing runs to completion reporting zeros.

  WHAT THIS PROBE HAS ALREADY MEASURED [MEASURED 2026-08-15], all of it on
  fbneo-rr build/debug/fbneods.exe via `lemalta test --alongside`:

    (1) `joypad.set({})` FROM INSIDE THE TICK-STREAM CALLBACK stopped the
        stream after 10-12 ticks here. Four runs, with and without
        breakpoints, with and without a savestate, at wall=1s, no Lua error
        in config/fbneo-active.lua-errors.log, window still mapped, lemalta
        timing out at 120-420s; skipping the call when the set is empty ran
        the whole window.
        THE GENERAL CLAIM IS FALSE and was briefly written into
        docs/harness.md as fact before `bp_prove_move.lua` was read: that
        probe calls joypad.set({}) for 900 frames and completes, from a bare
        emu.frameadvance() loop. And `investigate_0182b4_ever_fires.lua`
        calls joypad.set from THIS stream 600 times holding a NON-empty set.
        So the discriminator in the data is empty-set-inside-the-callback,
        on one probe, and the mechanism is [OPEN]. Press nothing by CALLING
        nothing regardless -- it costs nothing to avoid.

    (2) THE TICK STREAM CANNOT OBSERVE THE TEST MENU. It is an exec hook
        inside MainGameLoop, and the operator menu runs its own loop at
        0x00DFC8..0x011500. A probe driven from the stream dies the instant
        the menu is entered, which from outside is identical to a hang. This
        one is driven from emu.registerafter for that reason.

    (3) PRESSING Diagnostic MID-MATCH DOES NOT OPEN THE MENU. Over 300
        frames: control 30 firings then nothing, opmenu_page 0, opmenu_text
        0, all three engine addresses 0, service flag high-water 0x04 (so
        the press DID land), and four root screenshots 70 seconds apart are
        byte-identical -- a static picture. The 68k leaves MainGameLoop and
        enters neither menu.

    (4) A SOFT Reset ENDS THE PROBE. SECRET_TEST_BOOT=1 presses Reset and
        holds TEST through the boot, the way a cabinet is entered. The frame
        callback fires 11 times with control=0 throughout and then stops
        firing at all -- the reset tears down the Lua registration. Entering
        the menu at boot needs the emulator to START with TEST held, which
        is a launch-time question and not something a running script can do.

  SO THE MENU'S ENTRY PATH IS STILL [OPEN], and what is now ruled out is the
  cheap half: the TEST and SERVICE switches, pressed mid-match, from Lua.
  → docs/secret-test-menu-decoded.md section 9

  A TIMEOUT IS NOT A RESULT -- but do not reach for that excuse first here.
  The emulator does have an intermittent spin (4 passes, 10 spin timeouts, 1
  no-window in 15 launches over an hour), and every timeout this probe has
  produced so far had a specific cause in the list above. The control for it
  is `investigate_0182b4_ever_fires.lua`, which ran 600 ticks green on the
  same rig minutes after these failures.
]]

-- THIS SHOULD BE BUILT ON `scripts/dev/investigate.lua`, AND IS NOT YET.
-- That harness already owns every wheel re-cut below: declarative `watch`
-- tables, `exec` hooks with register capture, `cadence = "frame"` (the exact
-- thing MEASURED (2) forced by hand here), change-only rows, NDJSON, and
-- `run.press` -- the tape-recording input wrapper a probe is supposed to call
-- INSTEAD of joypad.set. It also ships the two non-vacuity checks this file
-- hand-rolls, including "watched values actually varied", which is the check
-- that catches a static scene.
--
-- Left as-is for one turn only because the results in the header were measured
-- against THIS code, and a rewrite has to be re-run before its numbers can be
-- quoted. → fbneo-rr/TODO.md, this thread's Next.
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local SYS = MemoryMap.SYSTEM_BASE
local DBG = MemoryMap.Debug

-- SAVESTATE AND PRECONDITION COPIED FROM A PROBE THAT DEMONSTRABLY RUNS.
-- Without them this asked lemalta's default rig state for 120 ticks and the
-- tick stream stopped dead at tick 12 -- three times, with and without
-- breakpoints armed, at wall=1s, while
-- `scripts/probes/engine/investigate_0182b4_ever_fires.lua` completed 600
-- ticks on the same rig minutes earlier. Copying its Dev.begin is the
-- one-variable bisection: the rest of this file did not change with it.
local run = Dev.begin{
  title  = "does the SECRET TEST engine ever execute, and who calls it?",
  log    = "investigate_secret_test_reachable.log",
  marker = "SECRET_TEST_REACHABLE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

-- ---------------------------------------------------------------------
-- WHAT WE ARE WATCHING
-- ---------------------------------------------------------------------
-- Three addresses in the engine, and one control that MUST fire. The
-- control is not decoration: without it, "the menu is unreachable" and
-- "cpu.setbreak did nothing" produce identical output.
local WATCH = {
  { addr = 0x004E8A, name = "engine_dispatch", note = "the engine's own jsr table (0x004E9E)" },
  { addr = 0x005EA6, name = "item_dispatch",   note = "SECRET TEST's 10-entry item table (0x005ED4)" },
  { addr = 0x005A46, name = "depth_dispatch",  note = "the depth dispatcher (0xFF8008)" },
  -- THE OPERATOR MENU, watched so that "the machine froze" and "the machine
  -- is in the cabinet test menu drawing nothing I can see" stop being the
  -- same observation. Pressing Diagnostic takes the 68k out of MainGameLoop
  -- and the screen goes static -- if THESE fire while the control does not,
  -- the machine is fine and running the menu's own loop.
  { addr = 0x00E0CA, name = "opmenu_page",     note = "operator TEST MENU page dispatch (cursor 0xFF8004)" },
  { addr = 0x0112FC, name = "opmenu_text",     note = "Test-LoadMenuText" },
  { addr = 0x008E10, name = "control",         note = "MainGameLoop tick counter -- stops when the game leaves the loop" },
}

-- ATTRIBUTION SWITCH, and it earned its place on the first two runs. Both
-- wedged -- one before any breadcrumb existed, the second at tick 12 of 120
-- with `clock=0.8s`, so it is not slowness. Four armed exec breakpoints put
-- the 68k into hooked dispatch while run-ahead (nVidRunahead = 2) is
-- re-simulating, and this repo already has an intermittent stall of its own
-- (`scripts/probes/engine/investigate_savestate_stall.lua`). Those two
-- explanations look identical from outside, so:
--   SECRET_TEST_NO_BREAK=1  arms NOTHING and runs the same walk.
-- Completing that way while the armed run wedges implicates the
-- breakpoints; wedging both ways implicates the rig. Either answer is
-- worth having before a third guess.
local NO_BREAK = os.getenv("SECRET_TEST_NO_BREAK") == "1"
-- SECRET_TEST_BOOT=1 -- hold the TEST switch through a RESET, which is how a
-- cabinet enters the operator menu. See the walk below for what measured that.
local BOOT = os.getenv("SECRET_TEST_BOOT") == "1"
local hardreset_done = false

local count, first_pc = {}, {}
local handles = {}
for _, w in ipairs(WATCH) do
  count[w.name] = 0
  local h, err
  if not NO_BREAK then
  h, err = cpu.setbreak(w.addr, "exec", function(address, kind, value, pc)
    count[w.name] = count[w.name] + 1
    -- ONLY THE FIRST. `pc == address` for an exec break (the cpu.* luadoc
    -- says so), so the caller is not in `pc` -- it is what a7 points at.
    -- Recorded once because reading a7 on every hit of the control would
    -- cost thousands of reads for a number we do not want.
    if first_pc[w.name] == nil then
      local ok, sp = pcall(cpu.getregister, "a7")
      if ok and sp then
        local okr, ret = pcall(cpu.readlong, sp)
        first_pc[w.name] = (okr and ret) or -1
      else
        first_pc[w.name] = -1
      end
    end
  end)
  handles[#handles + 1] = h
  end
  if NO_BREAK then
    log(("# NOT armed 0x%06X %-16s -- SECRET_TEST_NO_BREAK=1"):format(w.addr, w.name))
  else
    log(("# armed 0x%06X %-16s %s%s"):format(
        w.addr, w.name, w.note, h and "" or ("  !! FAILED: " .. tostring(err))))
  end
end

-- ---------------------------------------------------------------------
-- THE INPUTS, DISCOVERED AND NOT INVENTED
-- ---------------------------------------------------------------------
-- joypad.get enumerates the DRIVER's own input list (lua_joypad.cpp walks
-- BurnDrvGetInputInfo), so for a CPS2 fighter it carries "Diagnostic" and
-- "Service" alongside the pads -- [SOURCE] fbneo-rr
-- src/burn/drv/capcom/d_cps2.cpp, the Cps2Fighting input block:
--   {"Diagnostic", BIT_DIGITAL, CpsInp021+1, "diag"}
--   {"Service",    BIT_DIGITAL, CpsInp021+2, "service"}
-- DIAGNOSTIC IS THE TEST SWITCH -- the one that puts a CPS2 board into its
-- test menu. Service is the operator's credit button. Both are pressed
-- here because which one opens the menu in this fork is not something this
-- probe should assume.
--
-- The whole table is logged: a key name this probe guessed wrong is a
-- press that lands nowhere and reports zero, and the table is the only
-- thing that can show which.
local keyname = {}
do
  local ok, t = pcall(joypad.get, 1)
  if not ok or type(t) ~= "table" then
    log("# WARNING joypad.get unavailable: " .. tostring(t))
  else
    local names = {}
    for k in pairs(t) do names[#names + 1] = k end
    table.sort(names)
    log(("# joypad.get(1) carries %d keys:"):format(#names))
    for _, n in ipairs(names) do log("#   " .. n) end
    for _, n in ipairs(names) do
      local l = n:lower()
      if l == "diagnostic"          then keyname.diag    = n end
      if l == "reset"               then keyname.reset   = n end
      if l == "service"             then keyname.service = n end
      if l:find("start", 1, true) and l:find("p1", 1, true) then keyname.start = n end
      if l:sub(-2) == "Up"   or l == "p1 up"   then keyname.up   = keyname.up   or n end
      if l:sub(-4) == "down" or l == "p1 down" then keyname.down = keyname.down or n end
    end
  end
end
log(("# resolved: diag=%s service=%s start=%s down=%s reset=%s"):format(
    tostring(keyname.diag), tostring(keyname.service),
    tostring(keyname.start), tostring(keyname.down), tostring(keyname.reset)))

-- ---------------------------------------------------------------------
-- THE DEBUG FLAG, only when asked
-- ---------------------------------------------------------------------
-- Forced every tick rather than once: 0x00175A clears it and we do not
-- know when that runs, so a single write can be undone before anything
-- reads it. The palette dip travels with it -- 0x008170 needs BOTH before
-- it will point the palette at 0x90C000, and a secret-test screen drawn
-- with that gate shut is unreadable rather than absent, which would read
-- as "the menu is broken".
local FORCE = os.getenv("SECRET_TEST_FORCE_FLAG") == "1"
log(("# debug flag 0xFF%04X: %s"):format(
    SYS + DBG.FLAG - 0xFF0000,
    FORCE and "FORCED non-zero every tick, with 0xFFF422 bit 1" or "left alone"))

-- ---------------------------------------------------------------------
-- THE WALK
-- ---------------------------------------------------------------------
-- TUNABLE, and it starts SMALL for a reason. The first run of this probe
-- used 1800 and timed out at 420s having logged nothing after setup, which
-- is indistinguishable from a wedge -- four armed exec breakpoints put the
-- 68k into hooked dispatch and the tick rate is nothing like real time.
-- Measure the rate with a short run before asking for a long one.
local TICKS_MAX = tonumber(os.getenv("SECRET_TEST_TICKS") or "")
    or (os.getenv("VSAV_HOLD") == "1" and 1800 or 600)
local T0 = os.clock()
local W0 = os.time()
-- BREADCRUMBS SCALE WITH THE RUN -- ten of them whatever the length, so the
-- last line names the tick it reached and the wall clock it took to get
-- there. A fixed interval emits none at all on a short run, which is how
-- the first failure here read as "the callback never fired".
local STEP = math.max(1, math.floor(TICKS_MAX / 10))
local service_flag_seen = 0
local visited = {}          -- a note of what the walk actually did
local done = false

-- THE DRIVER IS THE FRAME CLOCK, NOT THE TICK STREAM -- a deliberate
-- exception to this repo's "sample on the TICK clock" rule, and the reason is
-- the whole point of this probe.
--
-- [MEASURED 2026-08-15] the tick stream is an exec hook INSIDE MainGameLoop
-- (MemoryMap.ExecHooks / MAIN_LOOP_POST_DISPATCH), and the cabinet's TEST
-- MENU runs its own loop at 0x00DFC8..0x011500. So pressing Diagnostic takes
-- the 68k out of the loop the stream is built on: five runs driven from the
-- stream stopped logging on the FIRST TICK OF THE PRESS (t=31/32 of a
-- 120-tick window) and timed out, while the emulator stayed up with a
-- byte-identical picture across four screenshots 70 seconds apart.
--
-- A DRIVER THAT DIES EXACTLY WHEN THE THING IT MEASURES BEGINS CANNOT
-- MEASURE IT, and from outside it is indistinguishable from a hang -- which
-- is how this read as "the probe wedges" for five runs.
--
-- emu.registerafter fires per DISPLAYED FRAME, which the menu still
-- produces. Nothing here times game logic, so the frame/tick distinction
-- costs this probe nothing.
emu.registerafter(function()
  if done then return end
  run.frame = run.frame + 1
  local t = run.frame

  if FORCE then
    memory.writebyte(SYS + DBG.FLAG, 0x01)
    local dip = memory.readbyte(SYS + DBG.DIP_SECRET_PALETTE)
    if dip % 4 < 2 then memory.writebyte(SYS + DBG.DIP_SECRET_PALETTE, dip + 2) end
  end

  -- Did the press reach the game? The flag the ROM sets from the SERVICE
  -- input, per the Mizuumi RAM map's `Service Button Flag`.
  local sf = memory.readbyte(SYS + DBG.SERVICE_BUTTON_FLAG)
  if sf ~= 0 and sf > service_flag_seen then service_flag_seen = sf end

  -- Hold the TEST switch early, then walk with Down/Start, re-pressing the
  -- switch periodically in case this fork treats it as a toggle. Pressed in
  -- windows rather than every tick: a switch held forever is a switch the
  -- menu's own edge detection never sees change.
  local set = {}
  local function press(k) if k then set[k] = true end end

  -- BOOT MODE -- how a real cabinet actually enters the operator menu: the
  -- TEST switch is read AT BOOT, held through the reset, not pressed
  -- mid-game. [MEASURED 2026-08-15] pressing Diagnostic during a match took
  -- the 68k out of MainGameLoop (control stopped at 30 firings of 300
  -- frames) and into NEITHER menu -- opmenu_page and opmenu_text both 0 --
  -- with a frozen picture. So mid-match is not the way in, and this is.
  --
  -- The savestate Dev.begin loaded is DISCARDED by the reset, deliberately:
  -- a boot is the state under test. Preconditions were still worth checking
  -- first, because a rig that never loaded the state at all is a different
  -- failure from one that reset out of it.
  -- BOOT MODE, second attempt: HOLD TEST AND HARD-RESET FROM LUA.
  --
  -- The first attempt pressed the driver's `Reset` INPUT and died -- 11 frames
  -- then the callback stopped firing. `emu.hardreset()` is a different route
  -- and its LUA_API.md entry has a signature and NO description, so whether a
  -- registered callback survives it is undocumented and is the first thing
  -- this measures: if the log continues past the "hardreset" line, it does.
  --
  -- TEST is held from frame 1, BEFORE the reset, and kept held through boot,
  -- because that is the sequence on a cabinet -- the ROM reads the switch
  -- during its own init, and a press that arrives after init has already run
  -- is a press at the wrong moment (which is what every mid-match run was).
  if BOOT then
    press(keyname.diag); visited.diag = true
    if t == 3 and not hardreset_done then
      hardreset_done = true
      local ok, err = pcall(function() return emu.hardreset() end)
      log(("# hardreset at t=%d: %s%s"):format(
          t, ok and "called" or "FAILED", ok and "" or (" -- " .. tostring(err))))
      log("#   (if frames continue below, a registered callback survives it)")
    end
  end

  -- -1 in boot mode: the windows below are the mid-match walk, and boot mode
  -- has already decided this frame's inputs.
  local win = BOOT and -1 or (t % 600)
  if     win >= 30  and win < 45  then press(keyname.diag);    visited.diag = true
  elseif win >= 90  and win < 105 then press(keyname.service); visited.service = true
  elseif win >= 150 and win < 480 and (t % 30) < 3 then
    -- walk the pages: Down to move the cursor, Start to enter one
    if (t % 60) < 3 then press(keyname.down); visited.down = true
    else                 press(keyname.start); visited.start = true end
  end
  -- SECRET_TEST_NO_INPUT=1 drops the input half, so the walk and the tick
  -- stream can be bisected separately. An empty joypad.set every tick is
  -- one of the few things this probe does that the working template does
  -- not, and it is cheaper to rule out than to argue about.
  -- NEVER CALL joypad.set WITH AN EMPTY TABLE. [MEASURED 2026-08-15] this
  -- probe called `pcall(joypad.set, {})` on every tick it did not want a
  -- button, and the tick stream STOPPED DEAD after 10-12 ticks -- four runs,
  -- with and without breakpoints armed, with and without a savestate, at
  -- wall=1s, no Lua error in config/fbneo-active.lua-errors.log, the window
  -- still mapped, lemalta timing out at 120-420s. The same file with the
  -- call skipped ran its full window and reached its marker.
  --
  -- It reads exactly like a hang in the probe, and it is not: the working
  -- probe this was copied from (investigate_0182b4_ever_fires.lua) never
  -- passes an empty table, because it holds a direction every tick, which
  -- is why 600 ticks there and 12 here.
  --
  -- So: press nothing by CALLING NOTHING.
  if next(set) ~= nil and os.getenv("SECRET_TEST_NO_INPUT") ~= "1" then
    pcall(joypad.set, set)
  end

  -- EVERY TICK FOR THE FIRST 40, and both clocks. Three runs all stopped
  -- reporting between tick 12 and tick 24, and `os.clock` alone cannot say
  -- whether that is a STOP or a slowdown: it measures CPU time, so a tick
  -- blocked on the video path advances wall time and not clock. os.time()
  -- is the wall clock, and the pair separates the two.
  if t <= 40 then
    log(("#   t=%d clock=%.2fs wall=%ds control=%d"):format(
        t, os.clock() - T0, os.time() - W0, count.control))
  end

  if (t % STEP) == 0 then
    log(("#   ... %d/%d ticks  clock=%.1fs  control=%d engine=%d/%d/%d  sf=0x%02X")
        :format(t, TICKS_MAX, os.clock() - T0, count.control,
                count.engine_dispatch, count.item_dispatch, count.depth_dispatch,
                service_flag_seen))
  end

  if t >= TICKS_MAX then
    done = true
    log(("# --- %d ticks ---"):format(TICKS_MAX))
    for _, w in ipairs(WATCH) do
      local c = count[w.name]
      if c > 0 then
        -- `% 0x1000000`, not a bitwise mask: FBNeo runs LuaJIT/5.1, where
        -- `&` is a syntax error rather than an operator.
        log(("# %-16s (0x%06X): %d firings, first return address on stack = 0x%06X")
            :format(w.name, w.addr, c, (first_pc[w.name] or 0) % 0x1000000))
      else
        log(("# %-16s (0x%06X): 0 firings"):format(w.name, w.addr))
      end
    end
    log(("# service flag high-water: 0x%02X   walk pressed: diag=%s service=%s down=%s start=%s")
        :format(service_flag_seen, tostring(visited.diag ~= nil),
                tostring(visited.service ~= nil), tostring(visited.down ~= nil),
                tostring(visited.start ~= nil)))
    local engine_total = count.engine_dispatch + count.item_dispatch + count.depth_dispatch
    log(("# VERDICT: the SECRET TEST engine executed %d time(s) this run%s")
        :format(engine_total, engine_total == 0 and " -- see the header for what that does and does not prove" or ""))

    run.streams:emit("secret_test_reachable.result", {
      forced = FORCE, ticks = TICKS_MAX, counts = count, first_pc = first_pc,
      service_flag = service_flag_seen, engine_total = engine_total,
    })
    for _, h in ipairs(handles) do pcall(cpu.clearbreak, h) end

    -- The two that CAN fail. Neither is about reachability: a zero there is
    -- the result, not an error.
    -- Skipped under SECRET_TEST_NO_BREAK, where zero is what "armed nothing"
    -- means. Asserting it there would fail by construction and teach the
    -- reader to ignore a red line.
    -- SCALED TO THE RUN, not a constant. It was `> 100`, which a 40-tick
    -- bisection run fails by arithmetic rather than by fault -- a red line
    -- that means nothing is worse than no line, because the next reader
    -- learns to skip it. One firing per tick is the measured rate (control
    -- == t-1 in every run), so half the window is a wide, honest floor.
    if not NO_BREAK then
      Dev.check(run, count.control > (TICKS_MAX / 2),
                ("control fired -- breakpoints work at all (%d over %d ticks)")
                :format(count.control, TICKS_MAX))
    end
    Dev.check(run, service_flag_seen ~= 0, "service press landed -- input reached the game")
    Dev.finish(run)
  end
end)
