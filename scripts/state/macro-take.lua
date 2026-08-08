--[[
  A TAKE: one action that records the inputs AND the frame data they produced,
  and knows which rows and which samples belong to it.

  This is the pure half of the RECORD side of "Puppet" -- the control deleted
  with the VSAV Timeline panel (fbneo-rr a555bfd8c, salvaged in
  docs/panel-cannibalisation.md §4.2). Puppet's point, in its own words, was
  that "the macro editor records INPUTS" and the state recorder records
  observed frame data and "neither knew about the other". A take is the join.

  Nothing here touches the emulator. The live half -- the one action, the poll
  loop, the two buffers -- is scripts/dev/puppet.lua; the check is
  scripts/probes/macro/verify_macro_take.lua.

      lua scripts/tests/run.lua

  PASS: the whole suite green including the `take:` cases. Several of them are
  named "THE CHECK CAN FAIL" and assert the wrong rule is caught.

  ---------------------------------------------------------------------------
  THE RULE, AND THE ONE IT REPLACES.

  `[ROM/source, read 2026-08-07]` The deleted panel latched `s_takeRingBase =
  VsavTimelineRecordCount()` on the recording edge and said "macro row r is
  ring index s_takeRingBase + r". THAT IS FALSE, and it tested clean for five
  days because every harness pins game_speed 0:

    - the macro gains exactly ONE ROW PER EMULATED FRAME. MacroUpdate is called
      from RunFrame with nCurrentFrame and appends at `pos = frame - baseFrame`
      (fbneo-rr src/burner/win32/run.cpp:407, macro_data.cpp:917-940).
    - the recording ring gains ONE SAMPLE PER GAME TICK. Since fbneo-rr
      5b72e0994 (2026-08-02) VsavTimelineNoteTick samples off the exec hook on
      the game's own clock and dedupes on 0xFF8081.
    - above game_speed 0 a frame computes ONE OR TWO ticks
      (scripts/state/frameskip.lua: 64 frames -> 85 ticks at speed 8), so the
      ring outruns the macro and every index past the first disagreement names
      the wrong frame. At speed 0 they coincide exactly, which is why nothing
      caught it.

  So: JOIN ON THE FRAME NUMBER. Row `r` is every sample whose
  `frame == base_cframe + r` -- one sample at speed 0, one or two above it. The
  plurality is the truth of the matter, not an inconvenience, and a join that
  returns a single sample per row has thrown away half the take's ticks. It is
  also robust to the ring wrapping, which an index-space base is not.

  ---------------------------------------------------------------------------
  WHERE base_cframe COMES FROM, AND WHY IT IS NOT `the frame you asked on`.

  `[MEASURED]` Arming is DEFERRED: MacroRequestRecordBounded takes an anchor
  savestate, which must happen between frames, so row 0 lands some frames after
  the caller asked -- 4 frames on one run and 2 on another, per the panel's own
  comment. No fixed offset is safe.

  This module never assumes one. On the frame the recording edge is first
  observed it reads the macro's own answer to "which row is this frame":

      row_now   = obs.mframe - obs.mbase        -- MacroUpdate's own `pos`
      base_cframe = obs.cframe - row_now

  which is correct whatever the latency and whatever point in the frame the
  caller stands at, PROVIDED the two counters advance together. They are not
  the same counter -- the macro is stamped nCurrentFrame (run.cpp:407) and both
  rings SpecConfirmedFrame() (run.cpp:253,266,312,325) -- and they diverge under
  run-ahead speculation and rollback re-advance, which is exactly what a
  re-record feature creates. So the relation is not assumed either: every polled
  frame is kept as a witness and `offset_breaks` reports each frame where
  `cframe - row` is not `base_cframe`. That is the divergence, measured rather
  than hoped for.

  ---------------------------------------------------------------------------
  THE STAMP SHIFT IS REPORTED, NOT ASSERTED AWAY.

  The two stamps can also sit a constant frame apart -- the recorder samples
  from inside RunFrame and the poll loop resumes after the step. A constant
  shift is a fact about where each clock is read, NOT a broken join, and a
  probe that asserted `shift == 0` would be asserting an implementation detail
  it never measured. `best_shift` finds the shift that covers the most rows and
  reports it alongside the coverage at shift 0; the caller asserts that the
  shift is SMALL and CONSTANT ACROSS REGIMES, which is the property that
  actually matters, and that coverage under it is COMPLETE, which is the
  property that can fail.
]]

local MacroTake = {}

-- Puppet's own bounds and presets, kept because they encode game knowledge:
-- these are frame counts rather than seconds because above game_speed 0 the
-- same count is a different amount of wall time.
MacroTake.MIN_FRAMES = 1
MacroTake.MAX_FRAMES = 3600          -- a minute; past that use an unbounded record
MacroTake.PRESETS = {
  { frames = 60,  label = "60",  why = "one second - a single normal and its recovery" },
  { frames = 120, label = "120", why = "two seconds - a blockstring, or a knockdown into wakeup" },
  { frames = 300, label = "300", why = "five seconds - a whole exchange with neutral either side" },
}

-- Frames to wait for a deferred arm before calling it dead. Generous next to
-- the 2-4 measured, because a wrong number here turns a slow frame boundary
-- into a reported failure -- and "it never armed" and "it armed late" are
-- different findings that must not be able to masquerade as each other.
MacroTake.ARM_TIMEOUT_FRAMES = 60

function MacroTake.clamp_frames(n)
  if type(n) ~= "number" then return MacroTake.MIN_FRAMES end
  n = math.floor(n)
  if n < MacroTake.MIN_FRAMES then return MacroTake.MIN_FRAMES end
  if n > MacroTake.MAX_FRAMES then return MacroTake.MAX_FRAMES end
  return n
end

--[[ An observation is one frame's worth of what the two systems say about
  themselves, read at ONE instant so the fields are comparable:

    { cframe    = emu.frame_confirmed(),
      recording = macro.is_recording(),
      rows      = macro.row_count(),
      mframe    = macro.frame(),
      mbase     = macro.base_frame(),
      ring      = vsav.recordcount() }     -- index only, for the negative control

  `ring` is carried ONLY so the discredited index rule can be evaluated and
  shown to be wrong. Nothing in the real join reads it.
]]

--[[ THE JOIN'S TWO HALVES, NAMED, so nothing derives them a third time.

  `row_of` is MacroUpdate's own `pos` (fbneo-rr src/burner/macro_data.cpp:917-940,
  and lua_macro.cpp's macro.base_frame() doc says so in as many words:
  "`macro.frame() - macro.base_frame()` is the index of the row the frame in
  flight belongs to"). `base_cframe_of` carries that row index back into the
  CONFIRMED clock, which is the clock the rewind ring and every recorder sample
  are keyed in.

  THE TWO CLOCKS ARE NOT THE SAME COUNTER and that is the whole reason this
  subtraction exists rather than `obs.mbase` being used directly: the macro is
  stamped nCurrentFrame (run.cpp:407) and the rings SpecConfirmedFrame
  (run.cpp:253,266,312,325). They agree outside speculation and diverge under
  run-ahead and rollback re-advance. Re-deriving from one instant's readings
  absorbs whatever shift is live at that instant; a latched base does not, which
  is what `offset_breaks` measures.

  These were inline in `observe` and are now called by it AND by the tape deck's
  row list (scripts/ui/transport-rows.lua). Two call sites, one formula -- the
  index rule survived five days precisely because its arithmetic was written out
  wherever it was needed.
]]
function MacroTake.row_of(obs)
  obs = obs or {}
  return (obs.mframe or 0) - (obs.mbase or 0)
end

function MacroTake.base_cframe_of(obs)
  obs = obs or {}
  return (obs.cframe or 0) - MacroTake.row_of(obs)
end

-- states: "armed" -> "recording" -> "done", or "armed" -> "failed"
function MacroTake.begin(frames, obs)
  return {
    state       = "armed",
    frames      = MacroTake.clamp_frames(frames),
    armed_at    = obs and obs.cframe or 0,
    armed_ring  = obs and obs.ring or 0,
    base_cframe = nil,
    base_ring   = nil,
    latency     = nil,      -- frames between the request and the observed edge
    rows        = nil,      -- filled when the take stops
    end_cframe  = nil,
    reason      = nil,
    witnesses   = {},       -- { {cframe=, row=}, ... }, one per polled frame
  }
end

-- Advance the take by one observation. Returns the take (mutated in place, so
-- the live half holds one object) -- and the state it moved TO, so a caller can
-- react to an edge without diffing.
function MacroTake.observe(take, obs)
  if take.state == "armed" then
    if obs.recording then
      local row_now = MacroTake.row_of(obs)
      take.state       = "recording"
      take.latency     = obs.cframe - take.armed_at
      take.base_cframe = MacroTake.base_cframe_of(obs)
      -- Reported only. The deleted panel latched exactly this
      -- (`s_takeRingBase = VsavTimelineRecordCount()` on the edge) and built
      -- its join on it; index_join_disagrees deliberately does NOT use it, for
      -- the reason given there.
      take.edge_ring   = obs.ring
      take.edge_row    = row_now
      take.witnesses[#take.witnesses + 1] = { cframe = obs.cframe, row = row_now }
    elseif (obs.cframe - take.armed_at) > MacroTake.ARM_TIMEOUT_FRAMES then
      take.state  = "failed"
      take.reason = ("the deferred arm never took effect within %d frames")
        :format(MacroTake.ARM_TIMEOUT_FRAMES)
    end
    return take, take.state
  end

  if take.state == "recording" then
    take.witnesses[#take.witnesses + 1] = {
      cframe = obs.cframe, row = MacroTake.row_of(obs),
    }
    if not obs.recording then
      take.state      = "done"
      take.rows       = obs.rows
      take.end_cframe = obs.cframe
    end
    return take, take.state
  end

  return take, take.state
end

-- Every polled frame where `cframe - row` is not the latched base. Empty is the
-- claim "the macro's frame counter and the confirmed-frame counter advanced
-- together for the whole take"; non-empty IS the divergence, located.
function MacroTake.offset_breaks(take)
  local out = {}
  if not take.base_cframe then return out end
  for i = 1, #take.witnesses do
    local w = take.witnesses[i]
    if (w.cframe - w.row) ~= take.base_cframe then
      out[#out + 1] = {
        cframe = w.cframe, row = w.row,
        offset = w.cframe - w.row, expected = take.base_cframe,
      }
    end
  end
  return out
end

-- The number of rows the take is judged over: what the macro reported when it
-- stopped, falling back to what it was armed for. nil-safe on purpose -- a take
-- still running has no final row count and must not be joined as if it did.
function MacroTake.row_count(take)
  return take.rows or take.frames
end

--[[ THE JOIN. `samples` is an array of { frame = , ... } in ring order, oldest
  first -- exactly what vsav.recordget(1..n) yields, and exactly what
  vsav.loadedget does, so the same call walks a live ring or a loaded file.

  `shift` (default 0) is added to base_cframe before matching; see best_shift.

  Returns a report rather than a bare table, because every one of these numbers
  is a way the join can be wrong and silence about them is how a take that
  recorded nothing passes:

    by_row      [0..rows-1] -> array of samples (possibly empty)
    covered     rows with at least one sample
    empty       array of row indices with none
    multi       rows with more than one
    max_per_row largest bucket
    inside      samples that landed on a row
    before      samples older than row 0
    after       samples newer than the last row
]]
function MacroTake.join(take, samples, shift)
  local rows = MacroTake.row_count(take) or 0
  local base = (take.base_cframe or 0) + (shift or 0)
  local rep = {
    by_row = {}, covered = 0, empty = {}, multi = 0, max_per_row = 0,
    inside = 0, before = 0, after = 0, rows = rows, base = base,
  }
  for r = 0, rows - 1 do rep.by_row[r] = {} end

  for i = 1, #samples do
    local s = samples[i]
    local r = (s.frame or 0) - base
    if r < 0 then
      rep.before = rep.before + 1
    elseif r >= rows then
      rep.after = rep.after + 1
    else
      local b = rep.by_row[r]
      b[#b + 1] = s
      rep.inside = rep.inside + 1
    end
  end

  for r = 0, rows - 1 do
    local n = #rep.by_row[r]
    if n == 0 then rep.empty[#rep.empty + 1] = r
    else
      rep.covered = rep.covered + 1
      if n > 1 then rep.multi = rep.multi + 1 end
    end
    if n > rep.max_per_row then rep.max_per_row = n end
  end
  return rep
end

-- The shift in [-max..max] that covers the most rows, with ties broken toward
-- zero so a genuinely aligned take never reports a spurious shift. Returns
-- shift, its report, and the report at shift 0 -- both, because "the join needs
-- a shift of 1" and "the join is aligned" are different findings and the caller
-- must be able to say which it got.
function MacroTake.best_shift(take, samples, max)
  max = max or 4
  local best_d, best_rep = 0, MacroTake.join(take, samples, 0)
  local zero_rep = best_rep
  for d = 1, max do
    for _, cand in ipairs({ d, -d }) do
      local rep = MacroTake.join(take, samples, cand)
      if rep.covered > best_rep.covered then best_d, best_rep = cand, rep end
    end
  end
  return best_d, best_rep, zero_rep
end

--[[ THE NEGATIVE CONTROL: evaluate the DISCREDITED rule -- "macro row r is ring
  index base + r" -- and report where it names the wrong frame.

  IT IS GIVEN THE MOST FAVOURABLE BASE THERE IS, and that is the point. The
  panel latched `s_takeRingBase = VsavTimelineRecordCount()` on the recording
  edge, read from the video path; a Lua poll loop resumes after the step and
  cannot stand where that call stood, so reproducing its base literally would
  test a standing point rather than a rule, and any disagreement could be
  written off as an off-by-one. So the base used here is DERIVED FROM THE
  SAMPLES: the index of the first sample that really is row 0's. If index
  arithmetic fails even from the row-0 sample itself, it fails for every base,
  and no re-latching saves it.

  Returns { checked, disagreements, first, base_index }, where `first` is the
  lowest row whose index-named sample is not the frame-named one.

  AT game_speed 0 THIS RETURNS 0 DISAGREEMENTS AND THAT IS CORRECT, not a
  failed control: one tick per frame makes the two rules genuinely coincide. It
  is the regime every harness pins, which is why the panel's rule tested clean
  for five days. A probe that never leaves speed 0 has not tested the rule.
]]
function MacroTake.index_join_disagrees(take, samples, shift)
  local rows = MacroTake.row_count(take) or 0
  local base = (take.base_cframe or 0) + (shift or 0)
  local out = { checked = 0, disagreements = 0, first = nil, base_index = nil }

  -- The charitable base: where row 0 actually is.
  for i = 1, #samples do
    if (samples[i].frame or 0) == base then out.base_index = i; break end
  end
  if not out.base_index then return out end     -- vacuous, and it says so

  for r = 0, rows - 1 do
    local s = samples[out.base_index + r]       -- 1-based array, 0-based row
    if s == nil then break end
    out.checked = out.checked + 1
    if (s.frame or 0) ~= (base + r) then
      out.disagreements = out.disagreements + 1
      if out.first == nil then
        out.first = { row = r, index_frame = s.frame, frame_join = base + r }
      end
    end
  end
  return out
end

--[[ THE SHARED DOCUMENT, stated plainly. Puppet's second design point: the take
  is the macro open in the editor, not a private copy, and the panel said so out
  loud because a shared document that looks like two features gets edited twice.

  `doc` is { name=, rows=, bounded=, anchor=, drives={[0]=,[1]=}, recording= }.

  NOT WHILE RECORDING for `drives`. It is derived in MacroRecordStop from what
  was actually touched, so mid-take it still holds the PREVIOUS take's answer --
  the panel watched a real take read "drives P1 P2" at 64/120 rows with nobody
  pressing anything, then correctly say "drives nobody" once it stopped. A stale
  derived value shown as a live one is the failure this exists to prevent, so
  during a recording the drives clause is omitted entirely rather than hedged.
]]
function MacroTake.describe(doc)
  doc = doc or {}
  local rows = doc.rows or 0
  local parts = ('macro "%s": %d row%s'):format(
    doc.name and doc.name ~= "" and doc.name or "untitled",
    rows, rows == 1 and "" or "s")
  if doc.bounded then parts = parts .. ", bounded take" end
  parts = parts .. (doc.anchor and ", anchored" or ", NO ANCHOR")
  if rows > 0 and not doc.recording then
    local d = doc.drives or {}
    if not d[0] and not d[1] then
      -- Say the empty case OUT LOUD. "drives" followed by nothing reads as a
      -- rendering bug, when it means this take will move nobody.
      parts = parts .. "; drives nobody - no inputs were pressed during the take"
    else
      parts = parts .. "; drives "
        .. (d[0] and "P1" or "") .. (d[0] and d[1] and " " or "") .. (d[1] and "P2" or "")
    end
  end
  return parts
end

-- One sentence about a join, for a log line or a future readout. Deliberately
-- names the counts a vacuous take would have, so a wrong result is
-- recognisable in a scrollback rather than only in an assertion.
function MacroTake.describe_join(rep)
  return ("%d row%s: %d covered, %d empty, %d with >1 sample (max %d); "
          .. "%d samples inside, %d before, %d after")
    :format(rep.rows, rep.rows == 1 and "" or "s", rep.covered, #rep.empty,
            rep.multi, rep.max_per_row, rep.inside, rep.before, rep.after)
end

return MacroTake
