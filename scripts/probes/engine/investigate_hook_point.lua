--[[
  WHICH point in MainGameLoop should a per-tick recorder hook?

  MainGameLoop is nine instructions (docs/game-loop.md §2), so every one of
  them executes once per logical tick BY CONSTRUCTION. Rate alone therefore
  cannot choose between them, and rate is what the last probe measured. The
  question that actually matters is WHERE IN THE TICK the state is sampled:

      008E0C  ST.B   $84(A5)          loop begin
      008E10  ADDQ.B #1,$81(A5)       logic tick counter++
      008E14  BSR.B  $8E32            frameskip decision
      008E16  JSR    $14E52.L         BufferInput        <- what we hook TODAY
      008E1C  JSR    $91564.L
      008E22  BSR.W  $8F3C            game-mode dispatch <- ALL logic is in here
      008E26  JSR    $14B2.L                             <- first post-logic point
      008E2C  BSR.W  $8EB2            frame gate / vblank wait
      008E30  BRA.B  $8E0C            loop end

  0x8E16 runs BEFORE the dispatch, so a recorder on it samples state that this
  tick's handlers have not yet touched - every transition would be reported one
  tick late, and a one-tick state could be missed entirely. That is a testable
  claim, not a reading of the listing, so this measures it.

  THE EXPERIMENT. Hook 0x8E16 (pre-logic) and 0x8E26 / 0x8E2C / 0x8E30 (all
  post-logic) at once. Each records the tick counter and a byte that CHANGES
  under logic. If the pre/post reading is right, the pre-logic hook's sample
  for tick N equals the post-logic hook's sample for tick N-1.

  Deduped on 0xFF8081 moving FORWARD, not merely changing: run-ahead steps
  every displayed frame twice and the rollback runs the counter BACKWARDS, so
  "changed" would count the speculative pass (memory-map.lua ExecHooks).

    lemalta --target desktop test --alongside \
      --lua scripts/probes/engine/investigate_hook_point.lua \
      --log investigate_hook_point.log --marker HOOK_POINT_DONE --timeout 120

  EXPECT, in the log body -- `SUMMARY: 4 passed, 0 failed` says only that the
  run was measurable, not what it found. The answer is one line:

    #   VERDICT: 0x8E16 is ONE TICK STALE - use a post-dispatch hook

  and it is reached from this comparison:

    #   over N comparable ticks: PRE matches POST(same tick) 171,
    #                            POST(previous tick) 199

  PRE MATCHING THE PREVIOUS TICK MORE OFTEN THAN THE CURRENT ONE IS THE
  FINDING. 0x8E16 is BufferInput, before the dispatch runs, so a sample taken
  there is last tick's state wearing this tick's number. The other verdict --
  `0x8E16 is in step with post-dispatch` -- would mean the pre/post distinction
  does not matter and any of the four points would do.

  The two guards decide whether the verdict is allowed to print at all, and
  both must pass first: `enough comparable ticks to say anything` (n > 20) and
  `the watched byte actually changed` (more than one distinct value). If the
  byte never moved, PRE and POST cannot differ and both match rates would read
  100%.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE. `investigate_hook_point.log` does
  not exist in `scripts/probes/engine/`. A healthy 2026-07-31 run survives at
  the PRE-MOVE path `scripts/investigate_hook_point.log` -- 4 passed, 0 failed,
  `ONE TICK STALE`, 171 vs 199 over 199 ticks, 12 distinct watched values, and
  `post-logic points agree on 200 of 200 ticks`. That file predates this probe
  moving into `probes/engine/` on 2026-08-01, so it is a run of a relocated
  copy and NOT evidence that this file has been run since. lemalta resolves
  `--log` beside the script, so a run today writes into `probes/engine/` and
  will not read that orphan -- it cannot be mistaken for a live result, but it
  is not a current one either.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "which MainGameLoop instruction to hook for a per-tick recorder",
  log = "investigate_hook_point.log",
  marker = "HOOK_POINT_DONE",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local TICK  = MemoryMap.SYSTEM_BASE + 0x081   -- logic tick counter
local SKIP  = MemoryMap.SYSTEM_BASE + 0x118   -- this tick is not drawn
local SPEED = MemoryMap.SYSTEM_BASE + 0x116

-- The byte we watch has to CHANGE under the game-mode dispatch, or pre and
-- post look identical and the run proves nothing. P1's animation-frame
-- pointer low byte moves constantly while anything is animating.
local WATCH = MemoryMap.P1_BASE + 0x01C + 3

local POINTS = {
  { addr = 0x8E16, name = "0x8E16 BufferInput   (PRE-logic)" },
  { addr = 0x8E26, name = "0x8E26 post-dispatch (POST-logic)" },
  { addr = 0x8E2C, name = "0x8E2C frame gate    (POST-logic)" },
  { addr = 0x8E30, name = "0x8E30 loop bra      (POST-logic)" },
}

local state = {}
for _, p in ipairs(POINTS) do
  state[p.addr] = { raw = 0, kept = 0, last_tick = nil, samples = {} }
end

local function forward(prev, now)
  if prev == nil then return true end
  local d = (now - prev) % 256
  return d >= 1 and d <= 8        -- forward, and not a rollback's 255-ish step
end

for _, p in ipairs(POINTS) do
  local st = state[p.addr]
  memory.registerexec(p.addr, function()
    st.raw = st.raw + 1
    local t = memory.readbyte(TICK)
    if not forward(st.last_tick, t) then return end
    st.last_tick = t
    st.kept = st.kept + 1
    -- Keyed by the tick so the two hooks can be compared per tick rather than
    -- by position in a list, which would drift if either ever skipped one.
    st.samples[t] = { w = memory.readbyte(WATCH), skip = memory.readbyte(SKIP) }
  end)
end

local prior_speed = memory.readbyte(SPEED)
local t0 = memory.readbyte(TICK)
local increments, last = 0, t0

local frames = 0
emu.registerafter(function()
  local t = memory.readbyte(TICK)
  if forward(last, t) then increments = increments + ((t - last) % 256) end
  last = t
  frames = frames + 1

  if frames == 200 then
    log(("# game_speed %d, %d logical ticks over %d emulated frames")
      :format(prior_speed, increments, frames))
    log("#   hook                                  raw   deduped   per tick")
    local ok_rate = true
    for _, p in ipairs(POINTS) do
      local st = state[p.addr]
      local per = increments > 0 and (st.kept / increments) or 0
      log(("#   %-38s %5d %9d %10.3f"):format(p.name, st.raw, st.kept, per))
      -- Every instruction in a nine-instruction loop fires once per tick, so
      -- anything other than 1.000 after dedupe means the dedupe is wrong, not
      -- the address.
      if per < 0.95 or per > 1.05 then ok_rate = false end
    end
    Dev.check(run, ok_rate, "every candidate dedupes to 1.000 hits per logical tick")

    -- THE ACTUAL QUESTION: is 0x8E16 sampling stale state?
    local pre  = state[0x8E16].samples
    local post = state[0x8E26].samples
    local agree_same, agree_lag, n = 0, 0, 0
    for t, a in pairs(pre) do
      local b_same = post[t]
      local b_prev = post[(t - 1) % 256]
      if b_same and b_prev then
        n = n + 1
        if a.w == b_same.w then agree_same = agree_same + 1 end
        if a.w == b_prev.w then agree_lag = agree_lag + 1 end
      end
    end
    log(("#   over %d comparable ticks: PRE matches POST(same tick) %d, "
         .. "POST(previous tick) %d"):format(n, agree_same, agree_lag))
    Dev.check(run, n > 20, "enough comparable ticks to say anything")
    -- If the byte never moved, both counts are 100% and the run is vacuous.
    local distinct = {}
    for _, s in pairs(post) do distinct[s.w] = true end
    local nd = 0
    for _ in pairs(distinct) do nd = nd + 1 end
    log(("#   the watched byte took %d distinct values"):format(nd))
    Dev.check(run, nd > 1,
      "the watched byte actually changed - or pre and post cannot differ")

    if nd > 1 and n > 20 then
      log(("#   VERDICT: 0x8E16 is %s"):format(
        agree_lag > agree_same and "ONE TICK STALE - use a post-dispatch hook"
                                or "in step with post-dispatch"))
    end

    -- Post-logic candidates must agree with each other; if they do not, one of
    -- them is not where the listing says it is.
    local p26, p2C, p30 = state[0x8E26].samples, state[0x8E2C].samples, state[0x8E30].samples
    local same, tot = 0, 0
    for t, a in pairs(p26) do
      if p2C[t] and p30[t] then
        tot = tot + 1
        if a.w == p2C[t].w and a.w == p30[t].w then same = same + 1 end
      end
    end
    log(("#   post-logic points agree on %d of %d ticks"):format(same, tot))
    Dev.check(run, tot > 0 and same == tot,
      "0x8E26, 0x8E2C and 0x8E30 sample identical state")

    Dev.finish(run)
  end
end)
