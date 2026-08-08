--[[
  Spec for scripts/state/macro-take.lua -- the RECORD half of Puppet, offline.

      lua scripts/tests/run.lua

  PASS: the whole suite green. A wrong result is recognisable because every
  case names the specific way a plausible implementation goes wrong; four are
  labelled THE CHECK CAN FAIL and assert that the DISCREDITED rule -- "macro
  row r is ring index base + r" -- is caught rather than merely not used.

  The regime that matters is built by hand here rather than measured: at
  game_speed 0 a frame is one game tick and the ring and the macro advance
  together, so a fixture that only ever emits one sample per frame cannot tell
  the frame join from the index join. Every join case therefore has a
  1-tick-per-frame fixture AND a 1-or-2-tick one, and the second is where the
  index rule dies.
]]

local H  = require("harness")
local MT = require("scripts.state.macro-take")

-- ---------------------------------------------------------------- fixtures

-- One observation, as the live half reads it: everything at one instant.
local function obs(cframe, recording, mframe, mbase, rows, ring)
  return { cframe = cframe, recording = recording, mframe = mframe,
           mbase = mbase, rows = rows, ring = ring }
end

-- Arm at cframe 100 with the ring already holding `ring0` samples, then hold
-- for `latency` frames before the deferred arm lands. Returns the take, still
-- in "recording", with base latched.
local function armed_take(frames, latency, ring0)
  ring0 = ring0 or 7
  local t = MT.begin(frames, obs(100, false, 100, -1, 0, ring0))
  for i = 1, latency do
    MT.observe(t, obs(100 + i, false, 100 + i, -1, 0, ring0 + i))
  end
  -- The edge. The poll loop resumes AFTER the step, so row 0 is already
  -- recorded: macro.frame() - macro.base_frame() is 0 on this first sighting
  -- and base_cframe is therefore this frame.
  local edge = 100 + latency + 1
  MT.observe(t, obs(edge, true, edge, edge, 1, ring0 + latency + 1))
  return t, edge
end

-- Samples for a run of `frames` frames starting at `from`, `per` ticks each.
-- `per` may be a function(i) so a 1-or-2 cadence can be expressed exactly.
local function ring(from, frames, per, lead)
  local out, tick = {}, 0
  for _ = 1, (lead or 0) do
    out[#out + 1] = { frame = from - (lead or 0) + #out, tick = tick }
    tick = tick + 1
  end
  for i = 0, frames - 1 do
    local n = type(per) == "function" and per(i) or per
    for _ = 1, n do
      out[#out + 1] = { frame = from + i, tick = tick }
      tick = tick + 1
    end
  end
  return out
end

-- ---------------------------------------------------------------- arming

H.test("take: the deferred arm latches a base rather than assuming a latency", function()
  -- The whole reason this module exists. MacroRequestRecordBounded takes an
  -- anchor savestate between frames; the panel measured 4 frames on one run and
  -- 2 on another. A model that assumed either number is wrong on the other.
  local a = armed_take(120, 4)
  local b = armed_take(120, 2)
  H.assert.eq(a.latency, 5, "a 4-frame wait plus the edge frame is 5")
  H.assert.eq(b.latency, 3, "a 2-frame wait plus the edge frame is 3")
  H.assert.ok(a.base_cframe ~= b.base_cframe,
    "the two runs latch different bases -- which is the point")
  H.assert.eq(a.state, "recording", "and both are recording")
  H.assert.eq(b.state, "recording", nil)
end)

H.test("take: an arm that never lands fails loudly instead of hanging", function()
  local t = MT.begin(120, obs(0, false, 0, -1, 0, 0))
  for i = 1, MT.ARM_TIMEOUT_FRAMES do
    MT.observe(t, obs(i, false, i, -1, 0, i))
    H.assert.eq(t.state, "armed", ("still waiting at frame %d"):format(i))
  end
  MT.observe(t, obs(MT.ARM_TIMEOUT_FRAMES + 1, false, 0, -1, 0, 0))
  H.assert.eq(t.state, "failed", "past the timeout it is a failure, not a wait")
  H.assert.ok(t.reason and t.reason:find("never took effect", 1, true),
    "and it says which failure it is")
end)

H.test("take: the base is derived from the macro's own row, not from the edge frame", function()
  -- A caller standing somewhere else in the frame sees the edge with row
  -- already at 1 or 2. Subtracting the row is what makes the two standing
  -- points agree; taking the edge frame as the base does not.
  local t = MT.begin(60, obs(100, false, 100, -1, 0, 0))
  MT.observe(t, obs(103, true, 103, 101, 3, 3))   -- row 2 on first sighting
  H.assert.eq(t.base_cframe, 101, "base is the edge frame minus the row it is on")
  H.assert.eq(t.edge_row, 2, "and the row it was found on is kept")
end)

H.test("take: frames are clamped to what the recorder will accept", function()
  H.assert.eq(MT.clamp_frames(0), 1, "zero is not a take")
  H.assert.eq(MT.clamp_frames(-5), 1, nil)
  H.assert.eq(MT.clamp_frames(99999), MT.MAX_FRAMES, "and a minute is the cap")
  H.assert.eq(MT.clamp_frames(120), 120, "an ordinary value is untouched")
  H.assert.eq(MT.clamp_frames("nonsense"), 1, "junk folds rather than erroring")
end)

H.test("take: stopping records the row count the macro actually reached", function()
  local t = armed_take(120, 2)
  for i = 1, 5 do
    MT.observe(t, obs(t.base_cframe + i, true, t.base_cframe + i, t.base_cframe, i + 1, 0))
  end
  MT.observe(t, obs(t.base_cframe + 6, false, 0, 0, 118, 0))
  H.assert.eq(t.state, "done", nil)
  H.assert.eq(t.rows, 118, "the ENGINE's count, not the count it was armed for")
  H.assert.eq(MT.row_count(t), 118,
    "and that is what the join is judged over -- a bounded take can end short "
    .. "under rollback, and joining over 120 would report two phantom empty rows")
end)

-- ---------------------------------------------------------------- the join

H.test("take: at one tick per frame every row gets exactly one sample", function()
  local t = armed_take(10, 2)
  t.state, t.rows = "done", 10
  local rep = MT.join(t, ring(t.base_cframe, 10, 1, 3))
  H.assert.eq(rep.covered, 10, "every row covered")
  H.assert.eq(#rep.empty, 0, "none empty")
  H.assert.eq(rep.multi, 0, "none doubled")
  H.assert.eq(rep.inside, 10, nil)
  H.assert.eq(rep.before, 3, "the three pre-arm samples land outside, not on row 0")
end)

H.test("take: above speed 0 a row owns ONE OR TWO samples and the join keeps both", function()
  -- 64 frames -> 85 ticks at speed 8 (scripts/state/frameskip.lua). A join
  -- returning one sample per row would silently drop a third of the take's
  -- ticks, and the dropped ones are exactly the undrawn ones.
  local t = armed_take(12, 2)
  t.state, t.rows = "done", 12
  local per = function(i) return (i % 3 == 0) and 2 or 1 end   -- 4 ticks / 3 frames
  local rep = MT.join(t, ring(t.base_cframe, 12, per))
  H.assert.eq(rep.covered, 12, "still every row")
  H.assert.eq(#rep.empty, 0, nil)
  H.assert.eq(rep.multi, 4, "four rows carry two ticks")
  H.assert.eq(rep.max_per_row, 2, "and never more than two")
  H.assert.eq(rep.inside, 16, "16 samples over 12 rows -- the plurality is the take")
end)

H.test("take: a row the recorder missed is reported, not papered over", function()
  local t = armed_take(6, 2)
  t.state, t.rows = "done", 6
  local samples = ring(t.base_cframe, 6, 1)
  table.remove(samples, 4)                        -- row 3 has no sample
  local rep = MT.join(t, samples)
  H.assert.eq(rep.covered, 5, nil)
  H.assert.eq(#rep.empty, 1, "one row is empty")
  H.assert.eq(rep.empty[1], 3, "and it names which")
end)

H.test("take: samples on either side of the window are counted, not swept in", function()
  local t = armed_take(5, 2)
  t.state, t.rows = "done", 5
  local samples = ring(t.base_cframe, 5, 1, 4)
  for i = 0, 2 do samples[#samples + 1] = { frame = t.base_cframe + 5 + i } end
  local rep = MT.join(t, samples)
  H.assert.eq(rep.before, 4, "the pre-arm ring is before the take")
  H.assert.eq(rep.after, 3, "and what capture kept running for is after it")
  H.assert.eq(rep.inside, 5, "only the take's own frames are inside")
end)

-- ------------------------------------------------------- the discredited rule

H.test("take: THE CHECK CAN FAIL -- at speed 0 the index rule agrees, and that is correct", function()
  -- This is the regime every harness pins, and it is why the panel's rule
  -- tested clean for five days. A control asserting "the index rule always
  -- disagrees" would fail here and would be WRONG to.
  local t = armed_take(10, 2, 7)
  t.state, t.rows = "done", 10
  -- One tick per frame, with 7 samples already in the ring before row 0.
  local samples = ring(t.base_cframe, 10, 1, 7)
  local d = MT.index_join_disagrees(t, samples)
  H.assert.eq(d.base_index, 8, "row 0's sample is found rather than assumed")
  H.assert.eq(d.checked, 10, "it did evaluate the rule on all ten rows")
  H.assert.eq(d.disagreements, 0, "and found no disagreement -- at speed 0 there is none")
end)

H.test("take: THE CHECK CAN FAIL -- above speed 0 the index rule names the wrong frame", function()
  local t = armed_take(12, 2, 7)
  t.state, t.rows = "done", 12
  local per = function(i) return (i % 3 == 0) and 2 or 1 end
  local samples = ring(t.base_cframe, 12, per, 7)
  local d = MT.index_join_disagrees(t, samples)
  H.assert.ok(d.disagreements > 0,
    "the rule the deleted panel shipped is wrong here, and this says so -- from "
    .. "the most favourable base it could have had, so no re-latching saves it")
  H.assert.eq(d.first.row, 1,
    "and it goes wrong on the very first row after a doubled frame")
  H.assert.ok(d.first.index_frame ~= d.first.frame_join,
    "the two rules name different frames, which is the whole defect")
end)

H.test("take: THE CHECK CAN FAIL -- the control says so when it cannot find row 0", function()
  -- A ring that does not contain the take's own base -- it wrapped past it, or
  -- capture was never armed. Reading index 1 as row 0 there would produce a
  -- confident, meaningless disagreement, which is worse than no answer.
  local t = armed_take(10, 2, 7)
  t.state, t.rows = "done", 10
  local d = MT.index_join_disagrees(t, ring(t.base_cframe + 500, 10, 1))
  H.assert.eq(d.base_index, nil, "row 0 is not in this ring and it does not pretend")
  H.assert.eq(d.checked, 0, "nothing is checked when there is nothing to check")
  H.assert.eq(d.disagreements, 0, "and it does not invent a disagreement")
end)

H.test("take: THE CHECK CAN FAIL -- the index rule runs out of ring before the rows", function()
  -- The other way it goes wrong in practice: the ring wrapped, or capture was
  -- stopped early, so base + r walks off the end. That must stop the
  -- comparison, not read nil as a disagreement.
  local t = armed_take(20, 2, 7)
  t.state, t.rows = "done", 20
  local d = MT.index_join_disagrees(t, ring(t.base_cframe, 8, 1, 7))
  H.assert.eq(d.checked, 8, "it checked what was there")
  H.assert.ok(d.checked < MT.row_count(t), "and stopped rather than reading past the end")
end)

-- --------------------------------------------------------------- the shift

H.test("take: a constant stamp shift is found and reported, not asserted away", function()
  local t = armed_take(10, 2)
  t.state, t.rows = "done", 10
  -- Every sample stamped one frame earlier than the macro clock: the recorder
  -- samples inside RunFrame, the poll loop resumes after the step.
  local samples = ring(t.base_cframe - 1, 10, 1)
  local d, rep, zero = MT.best_shift(t, samples)
  H.assert.eq(d, -1, "the shift is found")
  H.assert.eq(rep.covered, 10, "and under it every row is covered")
  H.assert.ok(zero.covered < 10,
    "while at shift 0 it is not -- so the shift is a real correction, not noise")
end)

H.test("take: an aligned take reports shift 0 rather than a spurious one", function()
  -- Ties break toward zero. Without that, a take whose rows are all covered at
  -- 0 could still be reported as needing a shift, and a probe asserting the
  -- shift is constant across regimes would be comparing two coin flips.
  local t = armed_take(10, 2)
  t.state, t.rows = "done", 10
  local d, _, zero = MT.best_shift(t, ring(t.base_cframe, 10, 1))
  H.assert.eq(d, 0, "no shift is invented")
  H.assert.eq(zero.covered, 10, nil)
end)

-- ------------------------------------------------------------ clock drift

H.test("take: the two clocks agreeing is a claim the witnesses can refute", function()
  local t = armed_take(10, 2)
  for i = 1, 6 do
    MT.observe(t, obs(t.base_cframe + i, true, t.base_cframe + i, t.base_cframe, i + 1, 0))
  end
  H.assert.eq(#MT.offset_breaks(t), 0, "a run where they advance together has no breaks")

  -- Now a frame where the confirmed counter stood still while nCurrentFrame
  -- moved -- a rollback re-advance, which is exactly what a re-record creates.
  MT.observe(t, obs(t.base_cframe + 6, true, t.base_cframe + 7, t.base_cframe, 8, 0))
  local breaks = MT.offset_breaks(t)
  H.assert.eq(#breaks, 1, "and one where they do not is caught")
  H.assert.eq(breaks[1].offset, t.base_cframe - 1, "with the offset it actually had")
  H.assert.eq(breaks[1].expected, t.base_cframe, "beside the one it should have had")
end)

-- --------------------------------------------------------- shared document

H.test("take: drives is withheld while recording, because it is stale then", function()
  -- The panel watched a live take say "drives P1 P2" at 64/120 rows with nobody
  -- pressing anything: the flag is derived in MacroRecordStop, so mid-take it
  -- still holds the previous take's answer.
  local mid = MT.describe{ name = "t", rows = 64, recording = true, anchor = true,
                           bounded = true, drives = { [0] = true, [1] = true } }
  H.assert.ok(not mid:find("drives", 1, true),
    "no drives clause while the take is still running")
  local done = MT.describe{ name = "t", rows = 120, recording = false, anchor = true,
                            bounded = true, drives = { [0] = true, [1] = true } }
  H.assert.ok(done:find("drives P1 P2", 1, true), "and it appears once it stops")
end)

H.test("take: a take that drives nobody says so out loud", function()
  local s = MT.describe{ name = "t", rows = 120, anchor = true, drives = {} }
  H.assert.ok(s:find("drives nobody", 1, true),
    "'drives' followed by nothing reads as a rendering bug")
  H.assert.ok(s:find("no inputs were pressed", 1, true), "so it says why")
end)

H.test("take: a missing anchor is stated, not omitted", function()
  local s = MT.describe{ name = "t", rows = 5, anchor = false }
  H.assert.ok(s:find("NO ANCHOR", 1, true),
    "an unanchored take cannot be replayed and silence about that is the defect")
  H.assert.ok(MT.describe{ rows = 0 }:find("untitled", 1, true),
    "and an unnamed macro is named untitled rather than blank")
end)

H.test("take: the join description names the numbers a vacuous take would have", function()
  local t = armed_take(4, 2)
  t.state, t.rows = "done", 4
  local s = MT.describe_join(MT.join(t, {}))
  H.assert.ok(s:find("0 covered", 1, true), "a take with no samples reads as 0 covered")
  H.assert.ok(s:find("4 empty", 1, true), "and every row empty")
end)

--[[ ------------------------------------------------------------------
  AND NOTHING PREVENTS A THIRD COPY -- which is what this last case is for.

  The discredited rule is "macro row r is ring index base + r". It was true
  until fbneo-rr 5b72e0994 and is false above `game_speed` 0, and EVERY HARNESS
  PINS SPEED 0 -- the one setting where the two rules agree. So it tested clean
  for five days, in two places independently, and the cases above only prove
  that `MacroTake` itself does not make the mistake.

  This one asserts that nobody ELSE has re-made it. It reads the sources rather
  than the module, because the defect's shape is a line of arithmetic anywhere
  in the tree, not a behaviour of any one function: `samples[base + r]`,
  `ring[base + row]`, `index = base + row` -- a RING INDEX derived from a ROW
  NUMBER by addition.

  THE ALLOWLIST IS TWO FILES AND BOTH ARE DELIBERATE:
    * scripts/state/macro-take.lua implements the rule ON PURPOSE, as the
      negative control (`index_join_disagrees`) that measures how wrong it is.
    * scripts/state/wakeup-model.lua's `HANDLERS[base + 1]` is a different
      `base` entirely -- a ROM handler table, no ring and no rows in sight.

  An unreadable source FAILS rather than skipping: "I could not look" must not
  report as "there are none".

  THE CHECK CAN FAIL: add `local s = samples[base + r]` to any .lua under
  scripts/ outside the allowlist and this goes red naming the file and line.
]]
H.test("take: no new copy of the discredited row-to-index join", function()
  local ALLOWED = {
    ["scripts/state/macro-take.lua"] = true,      -- the negative control
    ["scripts/state/wakeup-model.lua"] = true,    -- a ROM table, not a ring
  }
  -- A ring index built from a row by addition. Narrow on purpose: `base + r`
  -- inside a SUBSCRIPT, or assigned to something named like an index. Prose
  -- about the mistake -- there is a lot of it, and it is the good kind -- lives
  -- in comments, which are skipped.
  local PATTERNS = {
    "%[%s*[%w_]*base[%w_]*%s*%+%s*r[%w_]*%s*%]",
    "%[%s*[%w_]*base[%w_]*%s*%+%s*row[%w_]*%s*%]",
    "index%s*=%s*[%w_]*base[%w_]*%s*%+%s*r",
  }
  local listing = io.popen("find scripts -name '*.lua' -not -path 'scripts/tests/*' 2>/dev/null")
  H.assert.ok(listing ~= nil, "the sources are listable (run the suite from the repo root)")
  if not listing then return end
  local hits, scanned = {}, 0
  for path in listing:lines() do
    local fh = io.open(path, "r")
    if fh then
      scanned = scanned + 1
      local n = 0
      for line in fh:lines() do
        n = n + 1
        local code = line:gsub("%-%-.*$", "")
        if not ALLOWED[path] then
          for _, pat in ipairs(PATTERNS) do
            if code:find(pat) then
              hits[#hits + 1] = ("%s:%d %s"):format(path, n, line:gsub("^%s+", ""))
              break
            end
          end
        end
      end
      fh:close()
    end
  end
  listing:close()
  H.assert.ok(scanned > 100,
    ("the scan really read the tree (%d files) -- a scan that found nothing to "
     .. "read passes this by saying nothing"):format(scanned))
  H.assert.eq(#hits, 0,
    "a ring index derived from a row number by addition: "
    .. table.concat(hits, " | ")
    .. " -- join on the FRAME the row carries (MacroTake.join), not on its "
    .. "position; the two agree only at game_speed 0, which is what every "
    .. "harness pins")
end)
