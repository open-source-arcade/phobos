--[[
  CAN A RECORDING BE RE-RENDERED OFFLINE? Two replays of one macro, compared
  frame by frame on the PICTURE rather than on a state hash.

  WHY THIS EXISTS. A video/GIF export wants to render a take AFTER the fact,
  with no realtime pressure and no cost to the person playing. That is only
  worth building if replaying a recording reproduces the same pixels every
  time. This probe measures exactly that and nothing else.

  WHAT WAS ALREADY SETTLED BY READING, so this probe does not re-ask it:

    spec.rollout CANNOT be the render path. Its steps carry SPEC_RESIM with no
    SPEC_DRAW and no SPEC_RENDER_AUDIO (fbneo-rr spec_rollout.cpp:85-105), it
    restores the machine afterwards, it is capped at 200 steps, and its own
    luadoc says it is "invisible to every observer in the build - Lua hooks,
    frame callbacks, rewind capture and the VSAV recorder all skip it". A
    rollout never draws, so there is no frame to grab and gui.register never
    fires inside one.

    MACRO PLAYBACK IS the render path. macro.play() restores the anchor and
    then runs ONE ORDINARY RunFrame PER ROW (fbneo-rr run.cpp:406-408 ->
    MacroUpdate -> feedFrom, which only stages input into the spec ring; the
    frame is stepped by the normal SpecStep at run.cpp:500). So drawing
    happens, gui callbacks fire, and gui.gdscreenshot has a live XBuf.

  WHY TWO REPLAYS RATHER THAN RECORD-VS-REPLAY. macro.is_recording() and
  macro.is_playing() do not go false at the same point in a frame -- the
  binding's own luadoc says a replay observed that way "has run exactly one
  frame more than the rows account for". Comparing a recording against its
  replay therefore needs frame arithmetic to be fair, and a mismatch reads as
  divergence when it is really two samples taken at different times.
  Replay-vs-replay has no such asymmetry: both runs start from the same
  restored anchor and are observed identically. It is also the exact question a
  render pass asks -- "if I replay this again, do I get the same pictures?"

  XBuf DANGLES OUTSIDE THE GUI CALLBACK. Both FBA_LuaGui call sites hand Lua a
  pointer into a surface that is UnlockRect()ed a few lines later
  (fbneo-rr/TODO.md, capture thread). So every grab happens INSIDE
  gui.register, never from the main body. Copied from verify_hud_is_sprites.

  THE FINGERPRINT. Hashing 344,075 bytes per frame in Lua is too slow to run
  every frame, so each frame is fingerprinted by a djb2 walk at a 257-byte
  stride (~1339 samples). That is a fingerprint, not a proof of equality: it
  can miss a difference, it cannot invent one. So a PASS here means "no
  difference found at 1339 sample points per frame", and the distinct-count
  check below is what stops that from being vacuous.

  RUN IT (the whole line; --alongside is not optional):

    lemalta test vsavj --alongside \
      --lua scripts/probes/video/investigate_render_determinism.lua \
      --log render_determinism.log --marker RENDER_DETERMINISM_DONE --timeout 240

  Log lands beside this script (scripts/probes/video/render_determinism.log).

  PASS is SUMMARY: 7 passed, 0 failed, and a log line reading
  `VERDICT: replay is deterministic -- an offline render pass is sound`.

  The seven checks, and what each one stops:

    1  this build exposes macro.* and gui.gdscreenshot
    2  the take actually recorded rows (>= 24). Zero rows replays nothing and
       every later check would pass by saying nothing.
    3  both replays actually started (macro.is_playing() went true). A deferred
       macro.play() that never took looks exactly like a silent pass.
    4  NON-VACUITY: replay A produced at least 24 frames AND at least 8
       DISTINCT fingerprints. This is the check that matters most -- a capture
       returning the same blank frame forever is perfectly "deterministic" and
       completely useless. Distinct fingerprints prove the picture moved.
    5  the grabbed frame is 384x224 -- the GAME framebuffer, not the 1041x791
       composited window. If this reports the window size, gdscreenshot is
       reading the wrong surface and the clean-frame premise is wrong.
    6  both replays produced the SAME NUMBER of frames
    7  the two fingerprint sequences are identical element-wise

  FAIL LOOKS LIKE, and each means something different:

    check 4 quiet (few distinct fingerprints)  -> the capture is not seeing the
       game move; nothing downstream is trustworthy. Most likely the recording
       drove no input, or every grab returned the same stale XBuf.
    check 5 reporting 1041x791 (or any non-384x224) -> the clean-game-frame
       premise is WRONG and the whole capture design changes.
    check 6/7 failing -> replay is NOT deterministic at the pixel level. The
       log prints the first differing frame index. That kills the "render it
       offline afterwards" design and forces capture at play time instead,
       which is the finding worth having.

  NOT YET RUN LIVE -- written 2026-08-07 against an occupied rig. Replace this
  paragraph with the measured SUMMARY and the distinct-fingerprint count on the
  first clean run.
]]

local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "does replaying a macro reproduce the same frames",
  log = "render_determinism.log", marker = "RENDER_DETERMINISM_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true, inputs = true },
}
if not run then return end
local log = run.log
local KEYS = run.keys

local have = type(macro) == "table"
             and type(macro.record_frames) == "function"
             and type(macro.play) == "function"
             and type(macro.is_playing) == "function"
             and type(macro.row_count) == "function"
             and type(gui.gdscreenshot) == "function"
Dev.check(run, have, "this build exposes macro.* and gui.gdscreenshot")
if not have then Dev.finish(run); return end

local function key(n) return (KEYS and KEYS[n]) or n end

-- gd v1 truecolor: 2 bytes magic, 2 width, 2 height, 1 truecolor flag,
-- 4 bytes transparent colour, then width*height*4 (alpha, r, g, b).
local HEADER = 11
local function dims(gd)
  if type(gd) ~= "string" or #gd < HEADER then return nil end
  local b = { gd:byte(1, HEADER) }
  return b[3] * 256 + b[4], b[5] * 256 + b[6]
end

-- djb2 over a strided sample of the pixel payload. See the header: this is a
-- fingerprint, deliberately cheap enough to run on every frame.
local STRIDE = 257
local function fingerprint(gd)
  local h, n = 5381, #gd
  for i = HEADER + 1, n, STRIDE do
    h = (h * 33 + gd:byte(i)) % 4294967296
  end
  return h
end

-- One grab per drawn frame, appended to whichever sequence is armed. Armed by
-- assignment rather than by registering/unregistering, so the callback itself
-- is registered exactly once and cannot race a replay boundary.
local sink, seen_w, seen_h = nil, nil, nil
gui.register(function()
  if not sink then return end
  local gd = gui.gdscreenshot()
  if type(gd) ~= "string" then return end
  if not seen_w then seen_w, seen_h = dims(gd) end
  sink[#sink + 1] = fingerprint(gd)
end)

local function settle(n) for _ = 1, (n or 8) do Dev.hold(run); emu.frameadvance() end end

-- --- record a short take -----------------------------------------------------
-- A fixed, hand-written pattern rather than anything reactive: the take only
-- has to make the picture MOVE, and a deterministic pattern keeps the two
-- replays comparing like for like.
local TAKE = 48
local PATTERN = {
  { f = 1,  k = "right" }, { f = 8,  k = "right" }, { f = 12, k = "lp" },
  { f = 16, k = "left"  }, { f = 22, k = "mp"    }, { f = 28, k = "down" },
  { f = 32, k = "hk"    }, { f = 38, k = "right" }, { f = 44, k = "hp"   },
}

settle(12)
macro.record_frames(TAKE)
for f = 1, TAKE do
  local press = {}
  for _, p in ipairs(PATTERN) do
    if f >= p.f and f < p.f + 4 then press[key(p.k)] = true end
  end
  joypad.set(press)
  Dev.hold(run)
  emu.frameadvance()
end
settle(4)

local rows = macro.row_count()
log(string.format("# recorded %d row(s) over %d driven frames", rows, TAKE))
Dev.check(run, rows >= 24,
  string.format("the take recorded rows (%d, want >= 24)", rows))

-- --- replay twice, capturing each frame --------------------------------------
local function replay(label)
  local seq = {}
  macro.play(false)
  -- macro.play is DEFERRED (applied between frames by MacroProcessPending), so
  -- poll for it to take rather than assuming the next frame is row 0.
  local g = 0
  while (not macro.is_playing()) and g < 120 do
    Dev.hold(run); emu.frameadvance(); g = g + 1
  end
  local started = macro.is_playing()
  sink = seq
  local h = 0
  while macro.is_playing() and h < 900 do
    Dev.hold(run); emu.frameadvance(); h = h + 1
  end
  sink = nil
  log(string.format("# replay %s: started=%s, %d frame(s) captured",
      label, tostring(started), #seq))
  return seq, started
end

local A, a_started = replay("A")
settle(8)
local B, b_started = replay("B")

Dev.check(run, a_started and b_started,
  "both replays actually started (macro.is_playing went true)")

-- --- non-vacuity -------------------------------------------------------------
local distinct = {}
local ndistinct = 0
for _, v in ipairs(A) do
  if not distinct[v] then distinct[v] = true; ndistinct = ndistinct + 1 end
end
log(string.format("# replay A: %d frames, %d distinct fingerprints",
    #A, ndistinct))
Dev.check(run, #A >= 24 and ndistinct >= 8, string.format(
  "NON-VACUITY: replay A produced frames that actually differ "
  .. "(%d frames, %d distinct; want >= 24 and >= 8)", #A, ndistinct))

Dev.check(run, seen_w == 384 and seen_h == 224, string.format(
  "the grab is the GAME framebuffer, 384x224 (got %sx%s)",
  tostring(seen_w), tostring(seen_h)))

-- --- the actual question -----------------------------------------------------
Dev.check(run, #A == #B, string.format(
  "both replays produced the same frame count (%d vs %d)", #A, #B))

local first_diff = nil
for i = 1, math.min(#A, #B) do
  if A[i] ~= B[i] then first_diff = i; break end
end
if first_diff then
  log(string.format("# FIRST DIVERGENCE at frame %d: A=%d B=%d",
      first_diff, A[first_diff], B[first_diff]))
end
Dev.check(run, first_diff == nil and #A == #B,
  "the two replays are identical frame for frame")

if first_diff == nil and #A == #B and #A >= 24 and ndistinct >= 8 then
  log("VERDICT: replay is deterministic -- an offline render pass is sound")
else
  log("VERDICT: replay is NOT reproducible at the pixel level -- "
      .. "an offline render pass cannot be trusted as written")
end

Dev.finish(run)
