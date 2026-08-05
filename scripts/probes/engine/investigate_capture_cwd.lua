--[[
  WHERE IS THE EMULATOR'S CWD, ACTUALLY, at the moment a probe asks?

  harness.lua's two-cwd note says the load-time cwd is the script's own
  directory and the callback cwd is the checkout root, and that
  "../"-prefixed spellings fail in one of them. Harness.capture_path was
  written against that description and could not find captures/README.md from
  ANY depth 0..6 -- while the identical loop, run under host lua from the same
  directory, finds it at depth 3.

  So the description and the behaviour disagree, and rather than pick one this
  reports what the emulator can actually open. An `investigate_` probe: the
  answer may be surprising and is not asserted.

  RUN IT:

    lemalta --ws FBNEO_TEST_1 test --alongside \
      --lua scripts/probes/engine/investigate_capture_cwd.lua \
      --log capture_cwd.log --marker CWD_DONE --timeout 120

  There is no pass condition. Read the log: the first `LOAD ok` line names the
  spelling that works at load time, the first `CALL ok` line names the one that
  works inside a frame callback, and a WROTE line says where a plain relative
  open actually lands.
]]
local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "which relative spellings can the emulator actually open, and when",
  log = "capture_cwd.log", marker = "CWD_DONE",
}
if not run then return end
local log = run.log

-- Markers at known places, each unique so a hit is unambiguous about WHICH
-- root answered rather than just that something did.
local PROBES = {
  { "captures/README.md",                    "captures at depth 0" },
  { "../captures/README.md",                 "captures at depth 1" },
  { "../../captures/README.md",              "captures at depth 2" },
  { "../../../captures/README.md",           "captures at depth 3" },
  { "../../../../captures/README.md",        "captures at depth 4" },
  { "scripts/dev/harness.lua",               "checkout root (no ../)" },
  { "../../../scripts/dev/harness.lua",      "checkout root via ../x3" },
  { "harness.lua",                           "cwd IS scripts/dev" },
  { "verify_composited_readback.lua",        "cwd IS this probe's dir" },
  { "dev-scripts/savestates/",               "the spelling STATE_ROOTS relies on" },
}

local function readable(p)
  local f = io.open(p, "rb")
  if not f then return false end
  f:close()
  return true
end

local function sweep(phase)
  for _, t in ipairs(PROBES) do
    local path, what = t[1], t[2]
    log(("%s %-4s %-38s %s"):format(phase, readable(path) and "ok" or "--", path, what))
  end
end

log("# LOAD-TIME cwd (script chunk is executing)")
sweep("LOAD")

-- Where does a plain relative write actually go? This is the question that
-- matters for captures, and it is not answerable by reading.
local probe_name = "cwd-probe-marker.txt"
local fh = io.open(probe_name, "wb")
if fh then
  fh:write("written at load time\n")
  fh:close()
  log("WROTE " .. probe_name .. " -- find it on the host to learn the real cwd")
else
  log("WROTE failed: could not create " .. probe_name)
end

-- And again from inside a frame callback, which the note says is a DIFFERENT
-- cwd. If these two sweeps disagree, that is the finding.
local done = false
emu.registerafter(function()
  if done then return end
  done = true
  log("# CALLBACK cwd (inside emu.registerafter)")
  sweep("CALL")
end)

local n = 0
while not done and n < 300 do emu.frameadvance(); n = n + 1 end

Dev.check(run, done, "the callback sweep ran (non-vacuity: without it only "
                  .. "half the question is answered)")
Dev.finish(run)
