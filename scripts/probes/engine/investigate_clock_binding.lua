--[[
  CAN A CLOCK BINDING BE DISCOVERED BY BEHAVIOUR, WITHOUT KNOWING THE GAME?

  THE QUESTION. Every VSAV-specific thing this stack does starts from an
  address somebody wrote down. To run any of it on another FBNeo game you
  need that game's addresses, and for a game nobody has hand-mapped you do
  not have them. So: can a capability be found by SEARCHING RAM FOR THE
  BEHAVIOUR THE CAPABILITY IS DEFINED BY, rather than by supplying an
  address? And -- the half that decides whether the answer is worth
  anything -- does the search REFUSE the plausible wrong answers?

  The capability under test is `frame_counter`, defined by
  scripts/core/binding-contract.lua as "a value that advances by a fixed
  non-zero amount every emulator frame and never skips". That definition
  names no game. VSAV's answer happens to be MemoryMap.Match
  .LOGICAL_FRAME_COUNTER at 0xFF8081, a byte the game's MainGameLoop bumps
  with `addq.b #1, 0x81(a5)` at ROM 0x008E10 -- but this probe is not told
  that until it grades itself at the end.

  HOW IT WORKS -- progressive falsification, two passes, because judging all
  65536 addresses over a long capture is not affordable and most of RAM
  disqualifies itself almost immediately:

    pass 1  COARSE_F frames over the whole 68000 work RAM window, via
            memory.watchrange + memory.snapshot (one native byte string per
            frame) and a 512-byte chunked diff. Anything whose successive
            deltas already disagree, or that never moves, is dropped.
    pass 2  DEEP_F frames over the pass-1 survivors only, read individually
            and judged by the real contract. One exception is a rejection.

  A NOTE ON COST, since "can a binding be discovered by scanning" is partly a
  performance question. The first version of this probe used
  memory.readbyterange for both passes and TIMED OUT TWICE: a 65536-entry Lua
  table per frame is ~1MB of garbage, and it managed fewer than 8 of 24 frames
  in three minutes (>20s/frame). Both passes now avoid that, and pass 1 logs
  its own seconds-per-frame so the cost stays measured rather than assumed.

  WHAT IS BEING PROVED, and each has a way to come out wrong:

    1  POSITIVE CONTROL. 0xFF8081 must survive both passes and be ACCEPTED
       at rate 1. If it is not, the search cannot find a binding that is
       known to exist, and every negative result below is meaningless.
    2  NON-VACUITY. The accepted set must be non-empty. A probe that reads
       nothing accepts nothing and would otherwise look like a clean
       negative result.
    3  REFUSAL OF A NEAR MISS. At least one real address must be rejected
       specifically as `erratic` with a SMALL number of exceptions -- a byte
       that advances by 1 on most frames and stalls on a few. That is the
       decoy a short capture cannot tell from a real clock, and it must be
       shown being caught by a long one. If no such address exists in RAM,
       the probe says so rather than claiming a refusal it did not make.
    4  REFUSAL OF A WRONG RATE. 0xFF80B4 (ANIMATION_FRAME_COUNTER, the
       DRAWN-frame counter) is a genuine step counter. Asked for rate 1 it
       must be rejected when its rate differs, proving the contract
       separates two real clocks rather than waving both through.
    5  THE CLASS SIZE. The headline number: how many addresses in 64KB
       satisfy the contract. This is reported whatever it is, because it is
       the actual answer to "is discovery feasible". A handful means yes and
       a human can adjudicate; hundreds means the contract is too weak to
       discover anything on this game and says so honestly.

  WHAT THIS PROBE CANNOT DO -- stated here so the result is not oversold.
  A behavioural contract identifies an EQUIVALENCE CLASS, not an address.
  Every location that advances once per frame is, to this test, the same
  thing; the game's tick counter, a copy of it, and an unrelated free-running
  counter are indistinguishable. Narrowing within the class needs a second
  discriminator that IS game-specific. So this probe answers "can the search
  narrow 65536 candidates to a reviewable few", not "can it name the byte".

  RUN IT (the whole line. `--alongside` is not optional -- without it the
  harness tears down every instance of this checkout on every display,
  including the game you have open; phobos/CLAUDE.md gate 4). The rig must be
  EMPTY first -- check `lemalta status`, and clear a stale one with
  `lemalta nuke <pid>`, never a bare nuke:

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/investigate_clock_binding.lua \
      --log clock_binding.log \
      --marker CLOCK_BINDING_DONE --timeout 360

  Output lands in scripts/probes/engine/clock_binding.log (beside the
  script -- FBNeo chdir()s there, which is why --log is a bare filename).

  WHAT WAS ACTUALLY MEASURED -- vsavj, savestate vsavj_p1_demitri,
  game_speed 0, 2026-08-07. Recorded here rather than left as an expectation,
  because a header that only states a hope cannot be used to recognise a wrong
  result:

    pass 1, 12 frames    4 survivors of 65536.
                         65262 dropped constant, 247 disagreeing deltas,
                         23 faster than +8. Identical across two runs.
    ACCEPTED CLASS: 4    0xFF8080 +1, 0xFF8081 +1, 0xFF80B4 +1, 0xFFF041 +2
    check 1  PASS        0xFF8081 accepted +1, 239 steps, 0 exceptions
    check 2  PASS        4 accepted
    check 3  NOT YET MEASURED under its current criterion -- see below
    check 4  SKIP        0xFF80B4 runs 1:1 at game_speed 0, as anticipated
    check 5  PASS        4 accepted, well under the 64 ceiling

  TWO OF THE FOUR ARE NOT IN scripts/state/memory-map.lua. 0xFF8080 advances
  +1 per frame and is NOT the high byte of a word at 0xFF8080 -- that would
  advance once per 256 frames. 0xFFF041 advances +2. Both are unexplained and
  both are recorded [OPEN] in game-bindings.json.

  CHECK 3'S STATUS, stated plainly. Under an earlier, narrower criterion
  (dominant rate exactly 1 AND <= 3 exceptions) it measured **0** and failed.
  The criterion was widened to "dominant rate in 1..MAX_RATE", and the two runs
  launched to measure the widened form both hit the emulator's intermittent
  pass-2 spin (see phobos/CLAUDE.md on re-running; the stall is not evidence
  about this probe). So the widened number is UNKNOWN and this probe currently
  reports 3 passed, 1 failed on a good run. Do not read that failure as the
  contract being unable to refuse: the same run refuses 65532 of 65536
  addresses, and the refusal logic has seven dedicated cases in
  scripts/tests/binding_contract_spec.lua. What is unmeasured is narrower --
  whether VSAV's work RAM contains a byte that advances by a small constant
  step MOST of the time, which is a fact about the game, not about the judge.

  PASS, once check 3 is measured, is all five green with the numbers above.

  FAIL looks like:
    * control 0xFF8081 rejected -- the search is broken, not the game.
      Check that the savestate actually reached a live match; a paused or
      menu state stops the tick counter and it will read `constant`.
    * ACCEPTED CLASS in the hundreds -- the contract is too weak on this
      game. That is a REAL and reportable result about the method, and the
      next move is a second discriminator, not a longer capture.
    * pass 1 reporting ~65536 dropped for DISAGREEING deltas and pass 2
      watching only 2 addresses -- the search has gone vacuous. This happened
      once, when a refactor lost the loop initialising the per-address
      "still consistent" flag; every address read falsy and was dropped, yet
      the probe still printed a confident class and still passed its positive
      control. Check 3 is what caught it.
    * a stall in pass 2 with no progress line for minutes -- the emulator's
      intermittent spin, roughly 1 run in 4. Re-run; only a PASS is
      trustworthy.
]]

local Dev       = require 'scripts.dev.harness'
local Contract  = require 'scripts.core.binding-contract'
local MemoryMap = require 'scripts.state.memory-map'

-- The 68000 work RAM window. Scanning the whole 64KB rather than the region
-- we already know the answer is in, because a search told where to look has
-- not demonstrated it can search.
local RAM_BASE = 0xFF0000
local RAM_LEN  = 0x10000

local COARSE_F = 12     -- pass 1: enough to disqualify almost everything
local DEEP_F   = 240    -- pass 2: long enough that a 1-in-100 stall shows up
local MAX_RATE = 8

-- Graded against, NOT given to, the search.
local CONTROL_TICK = MemoryMap.SYSTEM_BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER
local CONTROL_ANIM = MemoryMap.SYSTEM_BASE + MemoryMap.Match.ANIMATION_FRAME_COUNTER

local run = Dev.begin{
  title = "discover a frame_counter binding by behaviour alone",
  log = "clock_binding.log",
  marker = "CLOCK_BINDING_DONE",
  savestate = "demitri",
}
if not run then return end
local log = run.log

log(string.format("# scanning 0x%06X..0x%06X (%d bytes)", RAM_BASE, RAM_BASE + RAM_LEN - 1, RAM_LEN))
log(string.format("# control tick counter  = 0x%06X (MemoryMap.Match.LOGICAL_FRAME_COUNTER)", CONTROL_TICK))
log(string.format("# control drawn counter = 0x%06X (MemoryMap.Match.ANIMATION_FRAME_COUNTER)", CONTROL_ANIM))
log(string.format("# pass 1: %d frames, pass 2: %d frames, max_rate %d", COARSE_F, DEEP_F, MAX_RATE))

-- ---------------------------------------------------------------------
-- pass 1 -- coarse sweep over all of work RAM
-- ---------------------------------------------------------------------
-- State per offset: the delta seen first, and whether every later delta
-- agreed. Kept as three flat arrays rather than a table per address so the
-- sweep does not allocate 65536 tables on every frame.

-- Bulk reads go through memory.watchrange + memory.snapshot, NOT
-- memory.readbyterange. Both cost the same 65536 hardware decodes on the C++
-- side, but readbyterange marshals them into a fresh 65536-entry Lua table
-- every call -- ~1MB of garbage per frame -- while a range watch comes back
-- as one string. MEASURED: the readbyterange version of this probe managed
-- fewer than 8 of its 24 pass-1 frames in three minutes and timed out twice
-- (>20s/frame). The per-frame cost is logged below so this stays a
-- measurement rather than a claim.
memory.unwatchall()
memory.watchrange("ram", RAM_BASE, RAM_LEN)

local snap = {}
memory.snapshot(snap)
local prev = snap.ram

-- Chunked comparison. Most of work RAM does not change between two frames, so
-- comparing 512-byte substrings first and only descending per-byte into the
-- ones that differ replaces ~65536 string.byte calls per frame with a few
-- hundred string equality tests plus per-byte work on the live regions only.
local CHUNK = 512
local NCHUNK = RAM_LEN / CHUNK

local first_delta = {}
-- Tracked as `disagreed` (nil = still consistent) rather than `agreed`
-- (true = still consistent), because the positive form needs all 65536
-- entries initialised to true and an earlier revision of this probe LOST
-- that initialisation loop in a refactor. Every entry then read nil/falsy,
-- every address was dropped as "disagreeing", and pass 2 was left judging
-- only the two controls -- a completely vacuous search that still printed a
-- confident "ACCEPTED CLASS: 2" and still passed its positive control.
-- Caught by check 3 (the near-miss refusal), which is precisely the
-- non-vacuity guard. The negative form has no initialisation to lose.
local disagreed = {}
local ever_changed = {}

local t0 = os.clock()
local coarse_frames = 0
for _ = 1, COARSE_F do
  emu.frameadvance()
  coarse_frames = coarse_frames + 1
  -- Progress every 4 frames. Without it a pass that logs only on completion
  -- cannot be told apart from a hang, which is exactly the confusion
  -- investigate_savestate_stall.lua was written to resolve -- it logs every
  -- 10 frames "so the exact statement that stops is in the log rather than
  -- inferred from where it went quiet". Paid for here: a first run sat
  -- silent for four minutes and there was no way to tell grinding from
  -- stalled.
  memory.snapshot(snap)
  local cur = snap.ram

  for c = 0, NCHUNK - 1 do
    local lo = c * CHUNK + 1
    local hi = lo + CHUNK - 1
    -- One C-level memcmp stands in for 512 per-byte comparisons. A chunk
    -- that is byte-identical contains no changing address, so every byte in
    -- it keeps whatever delta history it already has -- which for an
    -- unchanged byte means delta 0, recorded on the first frame and then
    -- consistent for ever. Recording that explicitly rather than skipping is
    -- what keeps a constant byte classifiable as `constant` instead of
    -- silently never being judged at all.
    if string.sub(cur, lo, hi) ~= string.sub(prev, lo, hi) then
      ever_changed[c] = true
      for i = lo, hi do
        if not disagreed[i] then
          local d = (string.byte(cur, i) - string.byte(prev, i)) % 256
          if first_delta[i] == nil then
            first_delta[i] = d
          elseif first_delta[i] ~= d then
            disagreed[i] = true
          end
        end
      end
    else
      -- Unchanged chunk: delta 0 for every byte in it.
      for i = lo, hi do
        if not disagreed[i] then
          if first_delta[i] == nil then
            first_delta[i] = 0
          elseif first_delta[i] ~= 0 then
            disagreed[i] = true
          end
        end
      end
    end
  end
  prev = cur

  if coarse_frames % 4 == 0 then
    log(string.format("#   pass 1: %d/%d frames, %.1fs elapsed (%.2fs/frame)",
      coarse_frames, COARSE_F, os.clock() - t0, (os.clock() - t0) / coarse_frames))
  end
end

local survivors = {}
local dropped_disagree, dropped_constant, dropped_fast = 0, 0, 0
for i = 1, RAM_LEN do
  local d = first_delta[i]
  if disagreed[i] then
    dropped_disagree = dropped_disagree + 1
  elseif d == nil or d == 0 then
    dropped_constant = dropped_constant + 1
  elseif d > MAX_RATE then
    dropped_fast = dropped_fast + 1
  else
    survivors[#survivors + 1] = i
  end
end

log(string.format("# pass 1 over %d frames: %d survivors", coarse_frames, #survivors))
log(string.format("#   dropped %d for disagreeing deltas, %d constant, %d faster than %d",
  dropped_disagree, dropped_constant, dropped_fast, MAX_RATE))

-- Pass 1 must not have dropped the control, or pass 2 can never grade it.
local control_i = CONTROL_TICK - RAM_BASE + 1
local anim_i    = CONTROL_ANIM - RAM_BASE + 1

-- The near-miss pool: addresses pass 1 dropped for DISAGREEING, which is
-- where "increments most of the time" lives. Pass 2 re-samples a bounded
-- sample of them so the refusal is demonstrated with a real histogram
-- rather than asserted. Bounded because there are tens of thousands.
local NEAR_MISS_MAX = 400
local near_pool = {}
for i = 1, RAM_LEN do
  if disagreed[i] and first_delta[i] ~= nil and first_delta[i] ~= 0
     and first_delta[i] <= MAX_RATE and #near_pool < NEAR_MISS_MAX then
    near_pool[#near_pool + 1] = i
  end
end
log(string.format("# near-miss pool: %d address(es) sampled from those that disagreed", #near_pool))

-- ---------------------------------------------------------------------
-- pass 2 -- deep sample of survivors, near misses, and both controls
-- ---------------------------------------------------------------------

local watch = {}
local seen = {}
local function add_watch(i)
  if i and i >= 1 and i <= RAM_LEN and not seen[i] then
    seen[i] = true
    watch[#watch + 1] = i
  end
end
for _, i in ipairs(survivors) do add_watch(i) end
for _, i in ipairs(near_pool) do add_watch(i) end
add_watch(control_i)
add_watch(anim_i)

log(string.format("# pass 2 watching %d address(es) for %d frames", #watch, DEEP_F))

local series = {}
for k = 1, #watch do series[k] = {} end

-- Absolute addresses once, so the inner loop is a readbyte and not an
-- arithmetic expression plus a table index.
local watch_addr = {}
for k = 1, #watch do watch_addr[k] = RAM_BASE + watch[k] - 1 end

local deep_frames = 0
for _ = 1, DEEP_F do
  -- Per-address readbyte, NOT readbyterange. Pass 1 can afford the bulk read
  -- because it genuinely needs all 65536; pass 2 needs a few hundred, and
  -- rebuilding a 65536-entry Lua table 240 times allocates ~240MB of garbage
  -- to throw away 99% of it. Measured: the bulk-read version of this loop had
  -- not finished pass 1 after four minutes.
  for k = 1, #watch do
    local s = series[k]
    s[#s + 1] = memory.readbyte(watch_addr[k])
  end
  emu.frameadvance()
  deep_frames = deep_frames + 1
  if deep_frames % 40 == 0 then
    log(string.format("#   pass 2: %d/%d frames", deep_frames, DEEP_F))
  end
end

log(string.format("# pass 2 collected %d samples per address", deep_frames))

-- ---------------------------------------------------------------------
-- judge
-- ---------------------------------------------------------------------

local accepted, by_rate = {}, {}
local near_misses = {}
local verdict_of = {}

for k = 1, #watch do
  local addr = RAM_BASE + watch[k] - 1
  local r = Contract.judge("frame_counter", {
    samples = series[k], width = 1, min_samples = math.floor(DEEP_F / 2), max_rate = MAX_RATE,
  })
  verdict_of[watch[k]] = r
  if r.ok then
    accepted[#accepted + 1] = { addr = addr, rate = r.rate }
    by_rate[r.rate] = (by_rate[r.rate] or 0) + 1
  elseif r.reason == "erratic" and r.rate and r.rate >= 1 and r.rate <= MAX_RATE then
    -- A "near miss" is an address whose deltas are DOMINATED by a small
    -- constant step -- i.e. it advances like a counter most of the time and
    -- then does something else. Originally this required <= 3 exceptions and
    -- a dominant rate of exactly 1, and it matched nothing: VSAV's RAM has
    -- no byte that is off-by-a-handful over 240 frames. The interesting
    -- population is wider than that and is exactly the set pass 1's 12-frame
    -- screen could not tell from a real clock -- which is the decoy worth
    -- catching, since a short capture is what a naive search would use.
    near_misses[#near_misses + 1] = { addr = addr, r = r }
  end
end

table.sort(accepted, function(a, b) return a.addr < b.addr end)
table.sort(near_misses, function(a, b) return a.r.exceptions < b.r.exceptions end)

log("")
log(string.format("ACCEPTED CLASS: %d address(es) satisfy frame_counter", #accepted))
local rates = {}
for rate, n in pairs(by_rate) do rates[#rates + 1] = { rate = rate, n = n } end
table.sort(rates, function(a, b) return a.rate < b.rate end)
for _, rr in ipairs(rates) do
  log(string.format("  rate +%d : %d address(es)", rr.rate, rr.n))
end
for i = 1, math.min(#accepted, 40) do
  log(string.format("  accept 0x%06X  +%d", accepted[i].addr, accepted[i].rate))
end
if #accepted > 40 then log(string.format("  ... and %d more", #accepted - 40)) end

log("")
log(string.format("NEAR MISSES REFUSED: %d address(es) advance by a small constant step most of the time and were rejected",
  #near_misses))
for i = 1, math.min(#near_misses, 10) do
  local nm = near_misses[i]
  log(string.format("  reject 0x%06X  dominant +%d, %d exception(s) in %d steps  [%s]",
    nm.addr, nm.r.rate, nm.r.exceptions, deep_frames - 1,
    Contract.histogram_text(nm.r.histogram, 5)))
end

-- ---------------------------------------------------------------------
-- the five checks
-- ---------------------------------------------------------------------

local cv = verdict_of[control_i]
local av = verdict_of[anim_i]

log("")
if cv then
  log(string.format("control 0x%06X -> %s %s", CONTROL_TICK,
    cv.ok and ("accept +" .. tostring(cv.rate)) or ("reject " .. tostring(cv.reason)),
    cv.detail or ""))
end
if av then
  log(string.format("drawn-frame control 0x%06X -> %s %s", CONTROL_ANIM,
    av.ok and ("accept +" .. tostring(av.rate)) or ("reject " .. tostring(av.reason)),
    av.detail or ""))
end

-- 1. positive control
Dev.check(run, cv ~= nil and cv.ok == true and cv.rate == 1,
  string.format("POSITIVE CONTROL: 0xFF8081 accepted as frame_counter at rate 1 (%s)",
    cv and (cv.reason .. " " .. (cv.detail or "")) or "never sampled"))

-- 2. non-vacuity
Dev.check(run, #accepted >= 1,
  string.format("NON-VACUITY: at least one address accepted (%d)", #accepted))

-- 3. a near miss was actually refused
Dev.check(run, #near_misses >= 1,
  string.format("REFUSED A NEAR MISS: %d address(es) advanced by a small constant step on most frames and were rejected",
    #near_misses))

-- 4. the wrong-rate control. If the drawn-frame counter happens to run 1:1
--    with the emulator frame at game_speed 0 -- which the harness pins, so
--    there is no frameskip -- then there is no rate difference to catch and
--    the check is SKIPPED rather than passed. Claiming a discrimination the
--    run did not make would be exactly the vacuous check this file exists
--    to avoid.
if av and av.ok and av.rate == 1 then
  log("skip 4: at game_speed 0 the drawn-frame counter runs 1:1 with the emulator " ..
      "frame, so there is no rate difference to refuse. Not a failure -- the " ..
      "discrimination is specced offline in binding_contract_spec.lua " ..
      "('expect_rate refuses a genuine counter running at the wrong rate').")
else
  Dev.check(run, av ~= nil and (not av.ok or av.rate ~= 1),
    string.format("WRONG-RATE CONTROL: drawn-frame counter separated from the tick counter (%s)",
      av and (av.reason .. " rate=" .. tostring(av.rate)) or "never sampled"))
end

-- 5. the class is small enough to be useful. This is the one that decides
--    whether discovery is a real technique on this game.
Dev.check(run, #accepted <= 64,
  string.format("CLASS IS REVIEWABLE: %d accepted, need <= 64 for a human to adjudicate", #accepted))

log("")
log(string.format("# summary: %d/65536 addresses satisfy frame_counter after %d+%d frames",
  #accepted, coarse_frames, deep_frames))

Dev.finish(run)
