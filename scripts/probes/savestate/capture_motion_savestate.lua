--[[
  Capture a savestate with the fighters IN MOTION, as a fixture for the
  hitbox delay-buffer regression test.

  Why a savestate rather than driving input in the test itself: the
  hitbox test has to load the training stack (it is testing one of the
  stack's modules), and the stack's controller runs later in
  register-before than any hook a probe can get, so it overwrites
  anything the probe sets -- measured: P1's X and action state never
  moved across 400 frames. Patching the global joypad.set to merge
  inputs in breaks stack startup outright.

  This harness does NOT load the stack, so joypad.set works normally.
  A savestate is the handoff between two contexts that cannot otherwise
  cooperate: drive the motion here, freeze it, replay it there.

  Mid-JUMP specifically, not mid-attack: a jump changes Y (and therefore
  every box on the character) on every frame for ~50 frames, where an
  attack gives maybe 30 and is static either side of it. An attack is
  layered on top for extra box variety.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/savestate/capture_motion_savestate.lua \
      --log capture_motion.log --marker CAPTURE_MOTION_DONE --timeout 200

  EXPECT: SUMMARY: 3 passed, 0 failed -- but THE SUMMARY IS NOT THE RESULT.
  The deliverable is a FILE, and one of the three checks cannot fail.

  Three Dev.check calls, plus one early-exit failure branch:

    (early exit)  "P1 left the ground within 2s (input reached the game)",
                  written as Dev.check(run, false, ...) and reached only when
                  120 frames of up-forward produced no AIR_STATE. Seeing this
                  line at all is the run failing.
    1. "P1 was genuinely moving before capture (N distinct Y values)"  -- N > 3
    2. "P1 is airborne at the capture point"
    3. "saved savestates/<file>"

  CHECK 1 IS THE NON-VACUITY CHECK and is the entire reason this fixture
  exists. A savestate captured from a still character passes checks 2 and 3
  and is useless to the hitbox delay-buffer test, which can only detect an
  off-by-one against a scene that is actually moving.

  CHECK 3 CANNOT FAIL, so it carries no information. pcall's first return is
  "did it raise", and savestate.save never raises. Worse: its Lua binding
  calls BurnStateSave(...) and returns 0 unconditionally, discarding the
  error BurnStateSave returns when fopen fails because the parent directory
  does not exist relative to the emulator's actual cwd. That is
  docs/savestate-api-handoff.md "Mystery 1", root-caused by reading
  fbneo-rr/src/burner/lua/lua_savestate.cpp. So "ok   saved
  savestates/vsavj_p1_morrigan_midjump.fs" is exactly what a run that wrote
  nothing at all prints.

  JUDGE THIS PROBE ON THE FILE, NOT ON THE LOG:

    ls -l <dir>/savestates/vsavj_p1_morrigan_midjump.fs   # mtime from THIS run
    head -c 4 <that file>                                 # must read "FB1 "

  "FB1 " is BurnStateSave's real header. A stale file from an earlier run
  reads exactly like a successful capture, which is why the mtime is half the
  check.

  WHERE IT LANDS IS NOT SETTLED, AND THAT IS A LIVE HAZARD. OUT_FILE is saved
  to the bare relative path "savestates/..." with no resolver, while
  Dev.begin's INPUT savestate goes through Harness.state_path, which probes
  dev-scripts/savestates/ at every depth and so resolves from anywhere. The
  output does not. FBNeo chdir()s to the script's own directory, and this
  probe has since MOVED from dev-scripts/ to scripts/probes/savestate/, where
  no savestates/ subdirectory exists -- nor does one exist at the checkout
  root. Combined with the swallowed error above, that is a silent no-op
  wearing a green check. [OPEN] -- reported here, not fixed. If the file does
  not appear, that is why; make_pointblank_savestate.lua already shows the
  answer (resolve through devtools.script_path(), then reopen the file and
  verify its header).

  The last known-good run, from when this probe still lived in dev-scripts/
  -- dev-scripts/capture_motion.log, 2026-07-27 [MEASURED]:

    # loading savestate: savestates/vsavj_p1_morrigan.fs
    # players: P1=Morrigan (MO)  P2=Morrigan (MO)
    # airborne at frame 34 (y=40)
    # capturing at y=112 x=611 air=1 (10 distinct Y so far)
    SUMMARY: 3 passed, 0 failed

  It produced dev-scripts/savestates/vsavj_p1_morrigan_midjump.fs, 22620
  bytes, same date, catalogued in dev-scripts/savestate-library.json. Those
  are the figures to compare against: Y climbing 40 -> 112 across the ~12
  captured frames, air=1, and around 10 distinct Y values -- comfortably
  above the 4 the check demands, not scraping it.

  FAIL LOOKS LIKE: "P1 left the ground within 2s" appearing at all, meaning
  the pad never reached the game (discover the key names through run.keys --
  never invent them); "(4 distinct Y values)" or fewer, i.e. barely over the
  threshold, which means the capture landed at the top of the arc where Y is
  nearly stationary and the fixture is not much better than a still one;
  air=0 in the capturing line; or three green checks with no new .fs file on
  disk, which is check 3 lying.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Library   = require 'scripts.savestate.library'

local OUT_FILE = "vsavj_p1_morrigan_midjump.fs"

local run = Dev.begin{
  title = "capture an in-motion savestate for the hitbox test",
  log = "capture_motion.log",
  marker = "CAPTURE_MOTION_DONE",
  savestate = "savestates/vsavj_p1_morrigan.fs",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys

local AIR   = MemoryMap.addr(1, MemoryMap.Player.AIR_STATE)
local Y_POS = MemoryMap.addr(1, MemoryMap.Player.Y_POS)
local X_POS = MemoryMap.addr(1, MemoryMap.Player.X_POS)

local lib = Library.open{ dir = "." }

local phase, pframe = "settle", 0
local airborne_at = nil
local seen_y = {}

local function key(name) return (KEYS and KEYS[name]) or name end

emu.registerafter(function()
  run.frame = run.frame + 1
  pframe = pframe + 1

  if phase == "settle" then
    if pframe >= 30 then
      log("# jumping forward")
      phase, pframe = "jump", 0
    end
    return
  end

  if phase == "jump" then
    -- Hold up-forward until the game reports P1 airborne.
    pcall(joypad.set, { [key("P1 Up")] = true, [key("P1 Right")] = true })
    if memory.readbyte(AIR) ~= 0 then
      airborne_at = run.frame
      log(("# airborne at frame %d (y=%d)"):format(run.frame, memory.readword(Y_POS)))
      phase, pframe = "rising", 0
    elseif pframe > 120 then
      Dev.check(run, false, "P1 left the ground within 2s (input reached the game)")
      Dev.finish(run)
      emu.registerafter(nil)
    end
    return
  end

  if phase == "rising" then
    -- A few frames into the arc, throw an attack so the capture has
    -- attack boxes appearing as well as the whole body moving.
    if pframe == 8 then
      pcall(joypad.set, { [key("P1 Strong Kick")] = true })
    else
      pcall(joypad.set, {})
    end
    seen_y[memory.readword(Y_POS)] = true

    -- Capture ~12 frames in: airborne, mid-arc, attack active, with
    -- plenty of arc left to play out after the state is loaded.
    if pframe >= 12 then
      local y, x = memory.readword(Y_POS), memory.readword(X_POS)
      local n = 0
      for _ in pairs(seen_y) do n = n + 1 end
      log(("# capturing at y=%d x=%d air=%d (%d distinct Y so far)")
        :format(y, x, memory.readbyte(AIR), n))

      -- The whole point of the fixture: the scene must still be moving.
      Dev.check(run, n > 3,
        ("P1 was genuinely moving before capture (%d distinct Y values)"):format(n))
      Dev.check(run, memory.readbyte(AIR) ~= 0, "P1 is airborne at the capture point")

      local path = "savestates/" .. OUT_FILE
      local ok = pcall(savestate.save, path)
      Dev.check(run, ok, "saved " .. path)
      if ok then
        lib:add(OUT_FILE, {
          char_p1 = { id = 0x05, name = "Morrigan" },
          char_p2 = { id = 0x05, name = "Morrigan" },
          tags = { "motion", "fixture" },
          note = "P1 mid-jump with an attack active; fixture for the hitbox "
              .. "delay-buffer test, which needs a moving scene to detect an off-by-one",
          source = "capture_motion_savestate",
        }, { overwrite = true })
        run.streams:emit("capture.saved", { file = OUT_FILE, y = y, x = x })
      end
      Dev.finish(run)
      emu.registerafter(nil)
    end
    return
  end
end)
