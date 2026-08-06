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
