-- Feed the "VSAV Readout" tab.
--
-- The tab renders whatever Lua hands it and reads no memory of its own, which
-- is the point of the seam -- but it means an unfed tab shows "No script has
-- called vsav.publishreadout() since the emulator started". Correct, and
-- useless. This is the caller that makes it a feature rather than a surface.
--
-- WHY IT LIVES ON register-after AND NOT register-before: the readout covers
-- the character-select screen as well as a match, and register-before returns
-- early before a match begins. This must tick on both sides of that gate, for
-- the same reason char-select.lua and the test menu do.
--
-- COST: one Readout.sample() per frame -- a few dozen memory reads. It is not
-- gated on the tab being open because Lua cannot see whether it is; the C++
-- side stores one publication and the panel reads it when it draws. Publishing
-- into a tab nobody is looking at costs the sample and nothing else.

local Readout = require 'scripts.state.video.readout'
local WakeupScenario = require 'scripts.state.wakeup-scenario'
local MarksLive = require 'scripts.state.tape-marks-live'

local Publish = {}

-- Report a loss ONCE rather than every frame. A row that is silently dropped is
-- the failure this seam was built to avoid, so it must be visible -- but at 60
-- publications a second, visible must not mean 60 identical lines a second.
local warned_dropped, warned_truncated = false, false

function Publish.tick()
  if type(vsav) ~= "table" or type(vsav.publishreadout) ~= "function" then
    return  -- older build; the tab does not exist either
  end

  local ok, sample = pcall(Readout.sample)
  if not ok or type(sample) ~= "table" then return end

  local rows
  ok, rows = pcall(Readout.rows, sample)
  if not ok or type(rows) ~= "table" then return end

  -- THE SCENARIO FEATURE'S SURFACE. Appended here rather than inside
  -- Readout.rows because readout.lua is about the video hardware and the HUD,
  -- and its sample() would then have to sample something that is not memory.
  --
  -- It appends a row even when nothing is armed -- that row is how a user finds
  -- out the feature exists and which hotkey reaches it. Row-building is a pure
  -- function specced in scripts/tests/wakeup_scenario_spec.lua, so a wording or
  -- kind bug is catchable offline; only the values are live.
  --
  -- THIS FUNCTION RUNS EVERY FRAME, so readout_rows() must stay free:
  -- NO spec.*, NO macro.*, NO memory.*, and nothing that walks a structure some
  -- other per-frame call grows. One 60-step rollout is 1.78 frames of wall
  -- clock, and an accumulating walk is superlinear -- ten frames look healthy
  -- and forty do not. Two spec cases enforce both (search that file for "the
  -- readout path CANNOT reach"); the rule and its cost model are stated in full
  -- at the top of scripts/state/wakeup-scenario.lua. Anything expensive is
  -- computed once behind an explicit action and cached, and read from here.
  --
  -- Measured offline 2026-08-06: 1.3 us idle, 9.1 us worst case, flat from 10
  -- calls to 100,000, against a 16,667 us frame.
  local ok_s, srows = pcall(WakeupScenario.readout_rows)
  if ok_s and type(srows) == "table" then
    for _, r in ipairs(srows) do rows[#rows + 1] = r end
  end

  -- THE TAPE'S TRANSITIONS, and which of them the machine can be put back on.
  -- Appended here for the same reason the scenario's rows are: the list is not
  -- about the video hardware, and readout.lua's sample() would otherwise have
  -- to sample something that is not memory.
  --
  -- THE SAME PER-FRAME RULE APPLIES AND IS OBEYED: no spec.*, no macro.*, no
  -- memory.*. `MarksLive.build` reads two ~100-entry rings, one `rewind.current`
  -- and one `rewind.has` per mark -- bounded by TapeMarks.MAX_ROWS's list length
  -- rather than by anything that grows.
  --
  -- LAST, so a mark row is what the panel drops first if the 64-row cap is ever
  -- reached. The video readout and the scenario's arming line both answer
  -- questions this list cannot, and the loss is reported on the tab's banner
  -- either way.
  local ok_m, mrows = pcall(MarksLive.readout_rows)
  if ok_m and type(mrows) == "table" then
    for _, r in ipairs(mrows) do rows[#rows + 1] = r end
  end

  local published, res = pcall(vsav.publishreadout, { rows = rows })
  if not published or type(res) ~= "table" then return end

  if (res.dropped or 0) > 0 and not warned_dropped then
    warned_dropped = true
    print(("VSAV Readout: %d row(s) DROPPED -- the publication exceeds the "
           .. "panel's row cap, so the tab is showing an incomplete readout")
          :format(res.dropped))
  end
  if (res.truncated or 0) > 0 and not warned_truncated then
    warned_truncated = true
    print(("VSAV Readout: %d field(s) truncated to fit -- the tab marks them, "
           .. "and the full value is in the source, not on screen")
          :format(res.truncated))
  end
end

return Publish
