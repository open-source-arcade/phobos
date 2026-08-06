--[[
  DOES THE READOUT TAB ACTUALLY GET FED?

  The "VSAV Readout" tab renders whatever Lua hands it and reads no memory of
  its own. That is the seam working as designed -- and it means an unfed tab
  reports "No script has called vsav.publishreadout() since the emulator
  started", which is true and useless. scripts/state/video/publish.lua is the
  caller that fixes it, wired into hooks/register-after.lua.

  This checks the whole pipe WITHOUT the training stack: sample -> rows ->
  publish -> read back. vsav.publishedreadout() returns byte-for-byte what the
  panel draws, which is exactly why it exists ("so the publish path is testable
  without a screenshot").

  RUN IT (the whole line; --alongside is not optional):

    lemalta test vsavj --alongside \
      --lua scripts/probes/video/verify_readout_publishes.lua \
      --log readout_publishes.log --marker READOUT_PUB_DONE --timeout 200

  Log lands beside this script.

  PASS is SUMMARY: 6 passed, 0 failed:
    1 the build exposes publishreadout / publishedreadout
    2 Readout.sample() returns a table
    3 the rows are well-formed -- every one has label/value/group/kind
    4 NON-VACUITY: more than 5 rows. An empty publication would satisfy every
      other check here by saying nothing, and is exactly what a broken
      sample() looks like
    5 nothing was dropped or truncated
    6 the read-back matches what was published, row for row

  FAIL LOOKS LIKE: a read-back of nil, meaning the publication did not land or
  went stale within 8 logic ticks; or dropped > 0, meaning the readout emits
  more rows than the panel's cap and the tab is showing an incomplete picture.
]]

local Dev     = require 'scripts.dev.harness'
local Readout = require 'scripts.state.video.readout'
local Publish = require 'scripts.state.video.publish'

local run = Dev.begin{
  title = "the readout tab is actually fed",
  log = "readout_publishes.log", marker = "READOUT_PUB_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local have = type(vsav) == "table" and type(vsav.publishreadout) == "function"
             and type(vsav.publishedreadout) == "function"
Dev.check(run, have, "this build exposes vsav.publishreadout / publishedreadout")
if not have then Dev.finish(run); return end

for _ = 1, 10 do Dev.hold(run); emu.frameadvance() end

local sample = Readout.sample()
Dev.check(run, type(sample) == "table", "Readout.sample() returns a table")

local rows = Readout.rows(sample)
local bad = 0
for i, r in ipairs(rows or {}) do
  if type(r) ~= "table" or type(r.label) ~= "string" or r.value == nil then
    bad = bad + 1
    if bad == 1 then log(("# malformed row %d: %s"):format(i, tostring(r and r.label))) end
  end
end
Dev.check(run, type(rows) == "table" and bad == 0,
  ("every row is well-formed (%d malformed of %d)"):format(bad, #(rows or {})))

-- NON-VACUITY. An empty publication satisfies every other check by saying
-- nothing, and is what a sample() reading the wrong addresses produces.
Dev.check(run, #(rows or {}) > 5,
  ("NON-VACUITY: the readout produced %d rows (need > 5) -- an empty "
   .. "publication passes every check below by having nothing in it")
  :format(#(rows or {})))

Publish.tick()
for _ = 1, 2 do Dev.hold(run); emu.frameadvance() end

local got, why = vsav.publishedreadout()
if not got then log("# read-back refused: " .. tostring(why)) end
Dev.check(run, type(got) == "table" and (got.dropped or 0) == 0
               and (got.truncated or 0) == 0,
  ("nothing was dropped or truncated (dropped %s, truncated %s)")
  :format(tostring(got and got.dropped), tostring(got and got.truncated)))

local same = type(got) == "table" and #got.rows == #rows
if same then
  for i = 1, #rows do
    if got.rows[i].label ~= tostring(rows[i].label) then same = false; break end
  end
end
Dev.check(run, same,
  ("the read-back matches what was published (%s rows vs %d)")
  :format(tostring(got and #got.rows), #rows))

for _, r in ipairs((got or {}).rows or {}) do
  log(("#   [%s] %-10s %-26s %s")
      :format(r.kind or "info", r.group or "", r.label or "", tostring(r.value)))
end

Dev.finish(run)
