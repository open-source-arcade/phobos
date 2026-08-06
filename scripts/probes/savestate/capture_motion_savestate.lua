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

  EXPECT: SUMMARY: 3 passed, 0 failed.

  Three Dev.check calls, plus one early-exit failure branch:

    (early exit)  "P1 left the ground within 2s (input reached the game)",
                  written as Dev.check(run, false, ...) and reached only when
                  120 frames of up-forward produced no AIR_STATE. Seeing this
                  line at all is the run failing.
    1. "P1 was genuinely moving before capture (N distinct Y values)"  -- N > 3
    2. "P1 is airborne at the capture point"
    3. "a fresh in-motion savestate landed at <path>"

  CHECK 1 IS THE NON-VACUITY CHECK and is the entire reason this fixture
  exists. A savestate captured from a still character passes checks 2 and 3
  and is useless to the hitbox delay-buffer test, which can only detect an
  off-by-one against a scene that is actually moving.

  CHECK 3 USED TO BE UNABLE TO FAIL, AND THE WRITE UNDER IT WAS GOING NOWHERE.
  [MEASURED 2026-08-06 by inspection and by `ls`; not by a run]

  It read `Dev.check(run, pcall(savestate.save, path), "saved " .. path)`. Two
  independent reasons that could not fail: pcall's first return is "did it
  raise", and savestate.save never raises; and its Lua binding calls
  BurnStateSave(...) then returns 0 unconditionally, discarding the error
  BurnStateSave returns when fopen fails because the parent directory does not
  exist (docs/savestate-api-handoff.md "Mystery 1", root-caused by reading
  fbneo-rr/src/burner/lua/lua_savestate.cpp).

  And the parent directory did not exist. `path` was the bare relative
  "savestates/" .. OUT_FILE with no resolver, while Dev.begin's INPUT savestate
  goes through Harness.state_path and resolves from anywhere. This probe moved
  from dev-scripts/ to scripts/probes/savestate/, where there is no savestates/
  subdirectory -- and there is none at the checkout root either. So the write
  landed nowhere and check 3 said "ok" anyway: a silent no-op wearing a green
  check, next to two checks that were genuinely passing.

  `Library.open{ dir = "." }` was stale in the same way, so the manifest entry
  went to scripts/probes/savestate/savestate-library.json rather than the real
  catalog. Both are now resolved through the shared helpers the load side
  already had -- Dev.library_dir (as a FUNCTION, re-resolving across the cwd
  boundary) and Dev.save_state_file.

  FRESHNESS IS NOW ARRANGED, NOT INSPECTED. This header used to end with
  "judge this probe on the file, not on the log", and ask the reader to run

    ls -l <dir>/savestates/vsavj_p1_morrigan_midjump.fs   # mtime from THIS run
    head -c 4 <that file>                                 # must read "FB1 "

  by hand, because a stale file from an earlier run reads exactly like a
  successful capture and stock Lua 5.1 has no mtime. Dev.save_state_file
  DELETES the destination before saving, then re-opens it and reads the "FB1 "
  header back, so check 3 now fails on a run that wrote nothing. The manual
  steps are no longer the check -- but note the consequence: a failed run leaves
  NO file, having removed the previous one. That is deliberate. The fixture is
  regenerable by this probe and gitignored, and a loud absence is worth more
  than a stale blob being measured for another six days.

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

  THAT LOG AND THAT FILE ARE STILL GOOD. The run predates the move, so its
  "savestates/" and its `dir = "."` both genuinely named dev-scripts/ -- which
  is why the 22620-byte blob and its manifest entry are on disk today with that
  date. It is not evidence about the broken paths, because they did not exist
  yet, and no run between the move and 2026-08-06 could have written anything.
  If that file is still 22620 bytes dated 2026-07-27 after you run this, THE
  RUN DID NOT WRITE IT -- but you will not be guessing, because check 3 will
  have failed.

  FAIL LOOKS LIKE: "P1 left the ground within 2s" appearing at all, meaning
  the pad never reached the game (discover the key names through run.keys --
  never invent them); "(4 distinct Y values)" or fewer, i.e. barely over the
  threshold, which means the capture landed at the top of the arc where Y is
  nearly stationary and the fixture is not much better than a still one;
  air=0 in the capturing line; or "a fresh in-motion savestate landed at ..."
  failing, whose "# on-disk verification:" line names the path it could not
  read back.

  UNRUN SINCE THE FIX. The 3/0 above is structural (three Dev.check calls) and
  the 2026-07-27 figures are from the pre-move run; this session could not
  launch the emulator. `[OPEN]`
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

-- Resolve ONCE here just to fail cleanly -- Lib:base() raises when the resolver
-- finds nothing, and a raise inside emu.registerafter leaves no SUMMARY and no
-- marker, which lemalta reports as a hang after the full timeout.
if not Dev.library_dir() then
  Dev.check(run, false, "found dev-scripts/savestate-library.json (else set VSAV_LIBRARY_DIR)")
  Dev.finish(run)
  return
end

-- THE RESOLVER, NOT ITS RESULT -- see header. Was `dir = "."`, which named
-- scripts/probes/savestate/ at load time and the checkout root inside the
-- callback, neither of which holds the manifest.
local lib = Library.open{ dir = Dev.library_dir }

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

      -- Through the library, so the blob lands beside the manifest that is
      -- about to catalogue it, and through save_state_file, which deletes,
      -- saves, then re-opens and reads the FB1 header back. Was
      -- `pcall(savestate.save, "savestates/" .. OUT_FILE)` -- an unresolved
      -- path whose failure the binding swallowed. See header.
      local path = lib:state_path(OUT_FILE)
      local ok, detail = Dev.save_state_file(path)
      log("# on-disk verification: " .. tostring(detail))
      Dev.check(run, ok, "a fresh in-motion savestate landed at " .. path)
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
