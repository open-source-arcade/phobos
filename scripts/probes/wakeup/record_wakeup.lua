--[[
  Record a real knockdown -> wakeup, per TICK, as an artifact to render.

  Produces two takes from one anchor -- Morrigan not rolling, and Morrigan
  rolling -- so the pair can be compared directly. Both run inside
  spec.rollout{hooks = true}, so each is atomic and starts from the identical
  machine state; any difference between them IS the roll.

  TWO STREAMS, DELIBERATELY SEPARATE.

    <take>.tape   RAW per-tick observation, change-only. This is the record.
    <take>.model  what scripts/state/wakeup-model.lua CLAIMS at that tick.

  Keeping them apart is the rule the C++ recorder already learned the hard way:
  "the lane rules have been wrong more than once, so storing conclusions would
  bake a bug into the recording." A corrected rule must be able to reinterpret
  an old capture, which it cannot do if the capture only holds conclusions.
  The model stream is regenerable; the tape is not.

    lemalta test --alongside --lua scripts/probes/wakeup/record_wakeup.lua \
      --log record_wakeup.log --marker RECORD_DONE --timeout 300

  Then render it:

    python3 tools/timeline.py scripts/probes/wakeup/record_wakeup.ndjson

  (The streams land BESIDE THIS SCRIPT, because FBNeo chdir()s to the script's
  own directory. The old `dev-scripts/record_wakeup.ndjson` in this line was
  where they went before the probes moved into `scripts/probes/<subject>/`.)

  EXPECT: `SUMMARY: 6 passed, 0 failed` -- two per take plus the pair check:

    no_roll: the rollout restored the machine
    no_roll: N samples for a N-tick counter span -- every tick captured
    roll:    the rollout restored the machine
    roll:    N samples for a N-tick counter span -- every tick captured
    the second take actually rolled (ROLL_DIRECTION went non-zero)
    the first take did NOT roll -- so the pair is a real comparison

  THE LAST TWO ARE THE ONES THAT MATTER, and they are a matched pair for the
  same reason a control always is: without them two IDENTICAL strips get
  rendered and read as a result. `roll` failing means the mash never landed;
  `no_roll` failing means the dummy rolled on its own, and then the difference
  between the takes is not the roll.

  `N samples for a N-tick counter span` is the recorder's own coverage check --
  the sample count against the game's tick counter over the same span. Unequal
  means ticks were computed and not sampled, and every duration read off the
  tape afterwards is short. It is the check that makes this a TICK-clock
  recording rather than a frame-clock one.

  ALSO WORTH READING, though not asserted:

    # launch observed at row N                  -- the mash offset is DERIVED
                                                   from this, not guessed
    # <take>: N ticks, M with a claim, first exact claim at row R

  A `first exact claim at row nil` means the model never committed to a number
  anywhere in the take, which is legitimate for characters that wait on +0x23
  but not for Morrigan.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE (`record_wakeup.log` does not exist
  here), so the pass condition above is structural and has never been observed
  in this form. Note the probe IS cited as `[MEASURED]` evidence elsewhere:
  `verify_knockdown_prediction.lua`'s retraction quotes its per-tick separation
  of the two air arcs (tick 144..188 = 45 ticks, 196..206 = 11 ticks, 7 ticks of
  ground contact between them, real airborne total 56). Those figures come from
  docs/wakeup-decoded.md §12, not from a log on disk here.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'
local Model     = require 'scripts.state.wakeup-model'
local Scenario  = require 'scripts.dev.scenario'

local run = Dev.begin{
  title = "record a knockdown and a tech roll, per tick",
  log = "record_wakeup.log", marker = "RECORD_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  streams = true,
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs fbneo-rr's observable-rollout support")
  Dev.finish(run); return
end

local approach, dir = Scenario.measure_approach(36, 120, log)
if not approach then Dev.check(run, false, "closed to range"); Dev.finish(run); return end

local HORIZON = math.min(spec.max_steps() - approach, 150)
log(("# approach %d ticks (dir %d), horizon %d"):format(approach, dir, HORIZON))

-- P1 walks in, sweeps, then idles. P2 optionally mashes to force a roll --
-- only ever AFTER the launch, since holding a direction into the sweep would
-- block it and there would be no knockdown to record.
local function plan_for(mash_from)
  local plan = {}
  for i = 1, approach do plan[i] = Scenario.row{ p1 = { dir = dir } } end
  for i = 1, HORIZON do
    local p2 = nil
    if mash_from and i >= mash_from then
      p2 = { dir = dir, lp = (i % 2 == 0) }
    end
    plan[approach + i] = Scenario.row{
      p1 = { dir = i < 4 and 2 or 5, hk = i < 4 }, p2 = p2,
    }
  end
  return plan
end

local function take(name, mash_from)
  local rec = Recorder.open{
    run = run, base = MemoryMap.P2_BASE,
    observers = Observers.WAKEUP, name = name,
  }
  rec:start()
  local r, ticks = rec:rollout{ steps = approach + HORIZON, inputs = plan_for(mash_from) }
  rec:stop()

  local n, expected = rec:coverage()
  Dev.check(run, r and r.restored, name .. ": the rollout restored the machine")
  Dev.check(run, expected ~= nil and n == expected,
    ("%s: %d samples for a %s-tick counter span -- every tick captured")
      :format(name, n, tostring(expected)))

  -- The derived stream, emitted from the SAME rows, clearly tagged.
  local claims, first_exact = 0, nil
  for i, row in ipairs(rec.rows) do
    local m = Model.lanes(row)
    if m.actionable then
      claims = claims + 1
      if m.actionable.exact and not first_exact then first_exact = i end
    end
    if run.streams then
      -- THE LANES THEMSELVES, not `#m.lanes`.
      --
      -- This emitted the COUNT. The model computes named, offset,
      -- possibly-exact segments for every tick -- which is the entire thing a
      -- timeline graph would draw -- and the recorder kept an integer. Two
      -- lossy reductions stood between the data and any picture of it, and this
      -- was the first one.
      --
      -- Flattened to parallel arrays rather than an array of tables: the tape
      -- and stream format is one flat record per line (streams.lua sorts keys
      -- so identical records serialise identically), and a nested list makes
      -- every consumer -- tools/*.py, jq -- unwrap it again.
      local labels, starts, lens, pend = {}, {}, {}, {}
      for li, l in ipairs(m.lanes) do
        labels[li] = l.label
        starts[li] = l.start or 0
        -- `false` rather than a number when the length is not known. It must
        -- not become 0, which reads as "over already".
        lens[li]   = l.frames or false
        pend[li]   = l.pending and true or false
      end
      run.streams:emit(name .. ".model", {
        tick = row.tick, tick_abs = row.tick_abs,
        phase = m.phase, span = m.span,
        handler_known = m.handler_known,
        actionable = m.actionable and m.actionable.frames or nil,
        exact = m.actionable and m.actionable.exact or false,
        lanes = #m.lanes,
        lane_labels = labels, lane_starts = starts,
        lane_frames = lens,   lane_pending = pend,
      })
    end
  end
  log(("# %s: %d ticks, %d with a claim, first exact claim at row %s")
    :format(name, ticks, claims, tostring(first_exact)))
  return rec
end

local no_roll = take("no_roll", nil)

-- Mash from just after the launch. Derived from the first take rather than
-- guessed: the tick AIR_STATE first goes non-zero.
local launch_row
for i, row in ipairs(no_roll.rows) do
  if (row.air or 0) ~= 0 then launch_row = i break end
end
log(("# launch observed at row %s"):format(tostring(launch_row)))
local mash_from = (launch_row or 1) - approach + 2
if mash_from < 1 then mash_from = 1 end

local rolled = take("roll", mash_from)

-- The takes must actually differ, or two identical strips would be rendered
-- and read as a result.
local saw_roll = false
for _, row in ipairs(rolled.rows) do
  if (row.roll_dir or 0) ~= 0 then saw_roll = true break end
end
Dev.check(run, saw_roll,
  "the second take actually rolled (ROLL_DIRECTION went non-zero)")

local no_roll_rolled = false
for _, row in ipairs(no_roll.rows) do
  if (row.roll_dir or 0) ~= 0 then no_roll_rolled = true break end
end
Dev.check(run, not no_roll_rolled,
  "the first take did NOT roll -- so the pair is a real comparison")

log(("# streams: %s"):format(tostring(run.streams and run.streams.path or "none")))
Dev.finish(run)
