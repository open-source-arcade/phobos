--[[
  The macro editor, exercised from the harness.

  Two things this pins, both of which were unreachable until now:

  1. THE MACRO SUBSYSTEM IS AVAILABLE AT ALL. `MacroSystemReady` reported
     "Driver exposes no P1 stick inputs to record" for vsavj, which plainly has
     them. Cause: bgCapture() runs on every emulated frame (background capture
     defaults on) and reached buildMap() before anything had built the driver's
     control-block layout - drv.cpp only does that for a netgame. The empty map
     it produced was then LATCHED, so MacroSystemReady's own NetworkInitInput()
     always arrived after the damage. Offline, that made the macro editor
     permanently unavailable, and it made this whole subsystem untestable.

  2. A CORRUPT ANCHOR IS REFUSED. macro_data.cpp's load path says:

         "Nothing is committed until BurnStateLoad has actually succeeded, so a
          rejected load leaves the machine and whatever macro was already open
          untouched."

     That comment was false until BurnStateLoad stopped returning success for
     files without the "FB1 " header. This is the end-to-end check of the fix,
     through the real deferred request queue, at the one caller that inspects
     the return value and acts on it.

  Run (the rig must be EMPTY first -- `lemalta status`):
    lemalta test vsavj --alongside --lua scripts/probes/macro/verify_macro_anchor.lua \
      --log verify_macro_anchor.log --marker MACRO_ANCHOR_DONE --timeout 200

  `--log` IS A BARE FILENAME ON PURPOSE -- lemalta resolves it beside this
  script, which is where FBNeo's chdir() puts it. This header used to say
  `--log scripts/verify_macro_anchor.log`, the same defect that made
  verify_macro_playback read as a live failure for six days: the poller watches
  a path nothing writes, times out, and reports a hang on a run that finished.

  Log lands at scripts/probes/macro/verify_macro_anchor.log.

  EXPECT: SUMMARY: 0 failed. The load of the corrupt anchor must return FALSE
  and the machine must be unchanged afterwards -- a run where the corrupt load
  reports success is the pre-fix behaviour and the whole point of the check.
  `[OPEN]` -- no committed log sits beside this probe, so there is no measured
  pass/count to cite; the pass condition above is structural.
]]

local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "macro editor: available, and refuses a corrupt anchor",
  log = "verify_macro_anchor.log",
  marker = "MACRO_ANCHOR_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local function frames(n) for _ = 1, n do emu.frameadvance() end end

-- macro.* state-mutating calls are deferred and applied between frames;
-- last_error() is only meaningful a frame or two after the request.
local function apply(fn, ...)
  fn(...)
  frames(3)
  return macro.last_error()
end

-- 1. Availability ------------------------------------------------------------
--
-- Recording is the capability the whole editor is built on, and it is exactly
-- what MacroSystemReady gates. If the map was poisoned, record() reports the
-- "no P1 stick inputs" refusal here.
local rec_err = apply(macro.record)
Dev.check(run, rec_err == nil or rec_err == "",
          "the macro system is available for this driver: " .. tostring(rec_err))
frames(10)
local was_recording = macro.is_recording()
Dev.check(run, was_recording == true, "record() actually started recording")
log("# stop -> " .. tostring(apply(macro.stop)))
Dev.check(run, macro.row_count() > 0,
          ("recording captured rows (%d)"):format(macro.row_count()))
Dev.check(run, macro.has_anchor() == true, "and took an anchor savestate")

-- 2. A corrupt anchor is refused ---------------------------------------------
--
-- ONE STRING, BOTH SIDES. macro.dir() is absolute, so the path handed to
-- macro.save (deferred - applied between frames, where cwd is the app
-- directory) and the path io.open reads here (script-load time, where cwd is
-- this script's own directory) are the same file without the caller having to
-- know which side of that boundary it is on. That is the fix under test as
-- much as anything else here: a relative macro dir made these two spellings
-- differ, and every caller had to get it right by hand.
local dir = macro.dir()
log("# macro.dir() = " .. tostring(dir))
Dev.check(run, dir:find("^%a:[/\\]") ~= nil or dir:find("^/") ~= nil,
          "macro.dir() is absolute, so one spelling works from either cwd")

local path   = dir .. "/_guardtest.fbmacro"
local anchor = dir .. "/_guardtest.fs"

local save_err = apply(macro.save, path)
log(("# save('%s') -> %q"):format(path, tostring(save_err)))
local fh = io.open(anchor, "rb")
if fh then fh:close() end
Dev.check(run, fh ~= nil,
          "the macro saved, anchor and all, at the path macro.dir() named")
Dev.check(run, save_err == nil or save_err == "",
          "and reported no error: " .. tostring(save_err))
if not fh then path = nil end

if path then
  -- Control: the INTACT macro must load. Without this, the refusal below could
  -- pass simply because macro.load is broken for every input.
  local okerr = apply(macro.load, path)
  Dev.check(run, okerr == nil or okerr == "",
            "loading the intact macro succeeds: " .. tostring(okerr))

  local fh = io.open(anchor, "wb")
  if fh then fh:write("GARBAGE not a savestate"); fh:close() end
  log("# anchor overwritten with 22 bytes that are not a savestate")

  local err = apply(macro.load, path)
  log("# load of corrupt-anchor macro -> " .. tostring(err))
  Dev.check(run, err ~= nil and err ~= "",
            "a macro whose anchor is not a savestate is REFUSED")
  Dev.check(run, type(err) == "string" and err:find("anchor", 1, true) ~= nil,
            "and the error names the anchor as the reason")

  os.remove(anchor)
  os.remove(path)
end

Dev.finish(run)
