--[[
  DOES THE C++ CLOCK AGREE WITH THE LUA ONE, EXACTLY?

  `vsav.frames` / `vsav.willskip` are the first query of the C++ state service.
  They answer the question `scripts/state/figure.lua` and
  `scripts/state/frameskip.lua` already answer in Lua, and the whole point of
  the port is that Lua's version becomes the PARITY ORACLE the C++ one is graded
  against -- not a thing to delete.

  So this is the check that makes the port safe, and it is the shape every later
  port stage needs: run both implementations over the same inputs and require
  IDENTICAL output. Not "close", not "same at the speeds we tried" -- identical
  across the whole input space, which here is small enough to sweep exhaustively:
  16 speeds x 32 cycle positions.

  WHY BOTH SIDES ARE WORTH HAVING. The C++ one reads the 16-entry pattern table
  out of the program ROM and self-checks three entries against independently
  known values. The Lua one hardcodes the table and is audited separately by
  `tools/frameskip_from_rom.py`. They are two derivations of the same ROM fact,
  so agreement is evidence about the ROM read, and disagreement localises to
  whichever side moved.

  RUN IT:

    lemalta --ws FBNEO_TEST_1 test --alongside \
      --lua scripts/probes/engine/verify_clock_parity.lua \
      --log clock_parity.log --marker PARITY_DONE --timeout 180

  PASS, all five:
    * the build exposes vsav.willskip / vsav.frames / vsav.clockinfo;
    * the ROM pattern table passed its self-check (`trusted`) -- an untrusted
      table makes every later check vacuous, because the C++ side refuses and
      "no disagreement" would mean "no answers";
    * all 16 patterns match phobos's committed table BIT FOR BIT;
    * willskip agrees on every one of the 512 (speed, counter) pairs;
    * frames agrees with Figure.of over a sweep of spans -- 16 speeds x 8 start
      positions x 5 span lengths = 640 comparisons, 0 mismatches.

  FAIL LOOKS LIKE:
    * `trusted = false` -- the ROM read disagreed with speed 0/8/14's known
      patterns. That is a REAL finding about the read (or the driver), not a
      broken probe; check the byte swizzle first, since reading CpsRom without
      `^1` yields plausible-looking shifted masks.
    * a pattern mismatch at one speed -- one side's table is wrong. phobos's is
      audited by tools/frameskip_from_rom.py; run that before assuming the C++
      side moved.
    * willskip agreeing but frames disagreeing -- the per-tick rule matches and
      the SPAN WALK does not, which points at the cycle-position handling
      (`at`), the one parameter that is easy to get off by one.
]]
local Dev       = require 'scripts.dev.harness'
local Frameskip = require 'scripts.state.frameskip'
local Figure    = require 'scripts.state.figure'

local run = Dev.begin{
  title = "the C++ clock agrees with the Lua one, exhaustively",
  log = "clock_parity.log", marker = "PARITY_DONE",
}
if not run then return end
local log = run.log

local have = type(vsav) == "table"
         and type(vsav.willskip) == "function"
         and type(vsav.frames) == "function"
         and type(vsav.clockinfo) == "function"
Dev.check(run, have, "this build exposes vsav.willskip / .frames / .clockinfo")
if not have then Dev.finish(run); return end

-- TRUSTED FIRST. If the C++ table failed its self-check every call below
-- returns nil, and a loop that counts mismatches would find none -- reporting
-- perfect agreement because nothing was compared. This is the non-vacuity gate.
local info = vsav.clockinfo(0)
Dev.check(run, info and info.trusted == true,
  "the ROM pattern table passed its self-check -- without this every later "
  .. "check is vacuous, because C++ refuses and 'no mismatches' means "
  .. "'no answers'")
if not (info and info.trusted) then
  -- NAME WHAT IT ACTUALLY READ. "self-check failed" is the diagnosis; the
  -- bytes are the evidence, and without them the next step is guesswork.
  log("# self-check FAILED -- what C++ read vs what the ROM holds:")
  for _, s in ipairs({ 0, 8, 14 }) do
    log(("  speed %-2d  C++ 0x%08X   expected 0x%08X")
        :format(s, vsav.clockinfo(s).pattern, Frameskip.PATTERNS[s]))
  end
  log("  (tools/frameskip_from_rom.py audits the Lua side against the image)")
  Dev.finish(run); return
end

-- 1. THE WHOLE TABLE, not spot checks.
local pat_bad, pat_first = 0, nil
for speed = 0, 15 do
  local cpp = vsav.clockinfo(speed).pattern
  local lua = Frameskip.PATTERNS[speed]
  if cpp ~= lua then
    pat_bad = pat_bad + 1
    pat_first = pat_first or ("speed %d: C++ 0x%08X vs Lua 0x%08X"):format(speed, cpp, lua)
  end
end
Dev.check(run, pat_bad == 0,
  ("all 16 ROM patterns match phobos's committed table (%d differ%s)")
  :format(pat_bad, pat_first and (" -- first: " .. pat_first) or ""))

-- 2. THE PER-TICK RULE, exhaustively: every speed x every cycle position.
local skip_bad, skip_first, compared = 0, nil, 0
for speed = 0, 15 do
  for counter = 0, 31 do
    local cpp = vsav.willskip(speed, counter)
    local lua = Frameskip.will_skip(speed, counter)
    compared = compared + 1
    if cpp ~= lua then
      skip_bad = skip_bad + 1
      skip_first = skip_first or ("speed %d counter %d: C++ %s vs Lua %s")
                                 :format(speed, counter, tostring(cpp), tostring(lua))
    end
  end
end
Dev.check(run, skip_bad == 0 and compared == 512,
  ("willskip agrees on all %d (speed, counter) pairs (%d differ%s)")
  :format(compared, skip_bad, skip_first and (" -- first: " .. skip_first) or ""))

-- 3. THE SPAN WALK, which is where an off-by-one in `at` would hide.
local SPANS = { 1, 7, 20, 36, 64 }
local frm_bad, frm_first, frm_n = 0, nil, 0
for speed = 0, 15 do
  for at = 0, 31, 4 do
    for _, ticks in ipairs(SPANS) do
      local cpp = vsav.frames(ticks, speed, at)
      local fig = Figure.of(ticks, speed, at)
      frm_n = frm_n + 1
      local ok = cpp and fig
             and cpp.ticks   == fig.ticks
             and cpp.frames  == fig.frames
             and cpp.skipped == #fig.skipped
      if not ok then
        frm_bad = frm_bad + 1
        frm_first = frm_first or
          ("speed %d at %d ticks %d: C++ %s/%s vs Lua %s/%s")
          :format(speed, at, ticks,
                  tostring(cpp and cpp.frames), tostring(cpp and cpp.skipped),
                  tostring(fig and fig.frames), tostring(fig and #fig.skipped))
      end
    end
  end
end
Dev.check(run, frm_bad == 0,
  ("frames agrees with Figure.of over %d spans (%d differ%s)")
  :format(frm_n, frm_bad, frm_first and (" -- first: " .. frm_first) or ""))

-- The invariant both sides must hold, stated once so a future change to either
-- cannot quietly break it: every tick is drawn or skipped, never both, never
-- neither.
local inv_bad = 0
for speed = 0, 15 do
  local r = vsav.frames(37, speed, 5)
  if not (r and r.frames + r.skipped == r.ticks) then inv_bad = inv_bad + 1 end
end
Dev.check(run, inv_bad == 0,
  ("frames + skipped == ticks holds at all 16 speeds (%d violations)")
  :format(inv_bad))

log(("parity: patterns %d bad | willskip %d/%d bad | frames %d/%d bad")
    :format(pat_bad, skip_bad, compared, frm_bad, frm_n))
log(("speed 8 pattern: C++ 0x%08X  (run 3 skip 1; skips residue 1)")
    :format(vsav.clockinfo(8).pattern))
log(("speed 8 skips/cycle: %d  (expect 8 of 32)"):format(vsav.clockinfo(8).skips_per_cycle))

Dev.finish(run)
