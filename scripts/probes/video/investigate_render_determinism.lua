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

  PASS is SUMMARY: 6 passed, 0 failed, and a log line reading
  `VERDICT: replay is deterministic on every shared row`.

  The six checks, and what each one stops:

    1  this build exposes macro.* (including playhead) and gui.gdscreenshot
    2  the take actually recorded rows (>= 24). Zero rows replays nothing and
       every later check would pass by saying nothing.
    3  both replays actually started (macro.is_playing() went true). A deferred
       macro.play() that never took looks exactly like a silent pass.
    4  NON-VACUITY: at least 8 rows captured in BOTH replays, and at least 6
       DISTINCT fingerprints across them. Two ways to say nothing, both caught
       here -- a thin overlap makes "no mismatch" a claim about a handful of
       frames, and a capture returning the same stale frame forever is
       perfectly "deterministic" and completely useless.
    5  the grabbed frame is 384x224 -- the GAME framebuffer, not the 1041x791
       composited window. If this reports the window size, gdscreenshot is
       reading the wrong surface and the clean-frame premise is wrong.
    6  every row captured in BOTH replays has the same fingerprint

  FAIL LOOKS LIKE, and each means something different:

    check 4 failing -> the run is INCONCLUSIVE and says nothing about
       determinism. Most likely the two lossy captures barely overlapped. This
       is a limit of Lua-side capture, not a finding about the renderer.
    check 5 reporting 1041x791 (or any non-384x224) -> the clean-game-frame
       premise is WRONG and the whole capture design changes.
    check 6 failing (with 4 passing) -> replay is NOT deterministic at the
       pixel level. The log prints the first differing ROW. That kills the
       "render it offline afterwards" design and forces capture at play time
       instead, which is the finding worth having.

  FIRST LIVE RUN, 2026-08-08: `SUMMARY: 4 passed, 3 failed`, and it was WRONG
  in a way worth recording. It compared the two capture sequences element-wise
  while capturing only 13 and 15 frames of 48 -- a different subset each time --
  so index 1 of A and index 1 of B were different moments and divergence was
  guaranteed. It then printed `VERDICT: replay is NOT reproducible` while its
  own non-vacuity check was failing, i.e. drew a conclusion from an instrument
  that had just reported it could not measure. Both are fixed here: the join is
  by macro ROW, and a vacuous run returns INCONCLUSIVE.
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
             -- playhead is what keys every grab to a row; without it the join
             -- this probe is built on cannot be made at all.
             and type(macro.playhead) == "function"
             and type(gui.gdscreenshot) == "function"
Dev.check(run, have,
  "this build exposes macro.* (including playhead) and gui.gdscreenshot")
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

-- KEYED BY MACRO ROW, NOT BY ARRIVAL ORDER, and that is the whole correction.
--
-- `[MEASURED 2026-08-08]` the first live run of this probe compared the two
-- sequences element-wise: `for i = 1, math.min(#A, #B)`. That is only valid if
-- both replays capture the SAME frames, and they do not -- 48 driven frames
-- produced 13 grabs in one replay and 15 in the other, a different subset each
-- time. So A[1] and B[1] were photographs of different moments, and a mismatch
-- at index 1 was GUARANTEED even under perfect determinism. The run reported
-- `FIRST DIVERGENCE at frame 1` and a verdict of "not reproducible"; that
-- verdict was an artefact of the pairing, not a finding about the renderer.
--
-- WHY THE COVERAGE IS PARTIAL, AND WHY IT CANNOT BE FIXED FROM LUA. The grab
-- must happen inside gui.register -- see the XBuf note in the header, the
-- pointer dangles anywhere else. gui.register fires per DRAWN frame, which is a
-- different and smaller population than the frames the emulator computes. So a
-- Lua-side capture is inherently lossy here and the loss is not reproducible.
-- Tagging each grab with the row it belongs to is what makes the two runs
-- comparable ANYWAY: rows captured in both are compared, rows captured in
-- neither or only one are ignored rather than silently misaligned.
local sink, seen_w, seen_h = nil, nil, nil
gui.register(function()
  if not sink then return end
  -- Only while a replay is actually running: playhead() is meaningless
  -- otherwise, and a grab tagged with a stale row would corrupt the join.
  if not macro.is_playing() then return end
  local row = macro.playhead()
  if type(row) ~= "number" then return end
  local gd = gui.gdscreenshot()
  if type(gd) ~= "string" then return end
  if not seen_w then seen_w, seen_h = dims(gd) end
  -- First grab for a row wins. A row drawn twice would otherwise depend on
  -- arrival order, which is the very thing this keying exists to remove.
  if sink.fp[row] == nil then
    sink.fp[row] = fingerprint(gd)
    sink.n = sink.n + 1
  end
end)

local function settle(n) for _ = 1, (n or 8) do Dev.hold(run); emu.frameadvance() end end

-- --- record a short take -----------------------------------------------------
-- A fixed, hand-written pattern rather than anything reactive: the take only
-- has to make the picture MOVE, and a deterministic pattern keeps the two
-- replays comparing like for like.
-- 96 rather than 48. Capture is lossy (see the callback note) and the two
-- replays lose DIFFERENT frames, so the comparable set is the intersection of
-- two ~30% samples -- about 9% of the take. At 48 that was ~4 rows, too few to
-- conclude anything from. Doubling the take doubles the expected overlap.
-- It is not free: run length is what predicts the emulator's intermittent spin
-- (5/6 passes at 60 frames, 0/11 at 756), and this is now ~250 frames.
local TAKE = 96
local PATTERN = {
  { f = 1,  k = "right" }, { f = 8,  k = "right" }, { f = 12, k = "lp" },
  { f = 16, k = "left"  }, { f = 22, k = "mp"    }, { f = 28, k = "down" },
  { f = 32, k = "hk"    }, { f = 38, k = "right" }, { f = 44, k = "hp"   },
}

settle(12)
macro.record_frames(TAKE)
for f = 1, TAKE do
  local press = {}
  -- CYCLED over the pattern's 48-frame span. The pattern is hand-written and
  -- ends at frame 48; without this, every frame past it would drive no input,
  -- the picture would settle to idle, and the distinct-fingerprint count would
  -- collapse -- failing non-vacuity for a reason that has nothing to do with
  -- the question being asked.
  local pf = ((f - 1) % 48) + 1
  for _, p in ipairs(PATTERN) do
    if pf >= p.f and pf < p.f + 4 then press[key(p.k)] = true end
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
  local seq = { fp = {}, n = 0 }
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
  log(string.format("# replay %s: started=%s, %d row(s) captured of %d",
      label, tostring(started), seq.n, rows))
  return seq, started
end

local A, a_started = replay("A")
settle(8)
local B, b_started = replay("B")

Dev.check(run, a_started and b_started,
  "both replays actually started (macro.is_playing went true)")

-- --- the join: rows captured in BOTH replays ---------------------------------
local shared = {}
for row in pairs(A.fp) do
  if B.fp[row] ~= nil then shared[#shared + 1] = row end
end
table.sort(shared)

local distinct, ndistinct = {}, 0
for _, row in ipairs(shared) do
  local v = A.fp[row]
  if not distinct[v] then distinct[v] = true; ndistinct = ndistinct + 1 end
end

log(string.format("# coverage: A %d rows, B %d rows, %d in BOTH (of %d)",
    A.n, B.n, #shared, rows))
log(string.format("# %d distinct fingerprints across the shared rows",
    ndistinct))

-- --- non-vacuity -------------------------------------------------------------
-- Two ways this probe can say nothing, and both have to be caught before the
-- comparison means anything:
--   too few SHARED rows -> the two runs barely overlap, so "no mismatch found"
--     is a statement about a handful of frames, and with zero shared rows the
--     mismatch loop below is empty and passes vacuously.
--   too few DISTINCT fingerprints -> a capture returning the same stale frame
--     forever is perfectly "deterministic" and completely useless.
local vacuous = not (#shared >= 8 and ndistinct >= 6)
Dev.check(run, not vacuous, string.format(
  "NON-VACUITY: enough shared rows, and the picture moved across them "
  .. "(%d shared, %d distinct; want >= 8 and >= 6)", #shared, ndistinct))

Dev.check(run, seen_w == 384 and seen_h == 224, string.format(
  "the grab is the GAME framebuffer, 384x224 (got %sx%s)",
  tostring(seen_w), tostring(seen_h)))

-- --- the actual question -----------------------------------------------------
-- ROW BY ROW. Never index by index -- see the note on the capture callback.
local mismatches, first_diff = 0, nil
for _, row in ipairs(shared) do
  if A.fp[row] ~= B.fp[row] then
    mismatches = mismatches + 1
    if not first_diff then first_diff = row end
  end
end
if first_diff then
  log(string.format("# FIRST DIVERGENCE at ROW %d: A=%d B=%d (%d of %d differ)",
      first_diff, A.fp[first_diff], B.fp[first_diff], mismatches, #shared))
end
-- `#shared > 0` is load-bearing: with no shared rows the loop above never runs
-- and `mismatches == 0` would report agreement that was never tested.
Dev.check(run, #shared > 0 and mismatches == 0,
  "every row captured in both replays has the same fingerprint")

-- --- the verdict, WHICH A VACUOUS RUN IS NOT ENTITLED TO ----------------------
-- The first live run printed "NOT reproducible" while its own non-vacuity check
-- was FAILING. That is the most expensive shape of wrong here: a conclusion
-- drawn from an instrument that had just reported it could not measure. A
-- failed non-vacuity check must SUPPRESS the verdict, not merely accompany it.
if vacuous then
  log("VERDICT: INCONCLUSIVE -- the two replays did not overlap on enough "
      .. "rows to compare. This says NOTHING about determinism. Lua-side "
      .. "capture is limited to drawn frames (see the callback note); "
      .. "answering this needs capture in C++, one grab per RunFrame.")
elseif mismatches == 0 then
  log("VERDICT: replay is deterministic on every shared row -- "
      .. "an offline render pass is sound")
else
  log("VERDICT: replay is NOT reproducible at the pixel level -- "
      .. "an offline render pass cannot be trusted as written")
end

Dev.finish(run)
