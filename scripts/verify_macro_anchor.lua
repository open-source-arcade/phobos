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

  Run:
    lemalta test vsavj --lua scripts/verify_macro_anchor.lua \
      --log scripts/verify_macro_anchor.log --marker MACRO_ANCHOR_DONE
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
-- MacroDir() is relative to the PROCESS cwd (the checkout root) while a script
-- runs with cwd = its own directory, so the path is probed rather than assumed
-- -- the same rule the savestate roots follow.
-- THE PATH AND THE CHECK RESOLVE FROM DIFFERENT DIRECTORIES. macro.save is
-- DEFERRED - it is applied between frames, where the process cwd is the
-- checkout root - so it takes MacroDir()-relative "macros/...". Lua's io.open
-- here runs at script-load time, where cwd is this script's own directory, so
-- the very same file is "../macros/...". Measured, not assumed: the C++ side
-- created <checkout>/macros while io.open("macros/...") looked in
-- phobos/scripts/macros and found nothing.
local dir = macro.dir()
log("# macro.dir() = " .. tostring(dir))

local path   = dir .. "/_guardtest.fbmacro"   -- as the C++ will resolve it
local anchor = "../" .. dir .. "/_guardtest.fs"   -- as Lua resolves the same file
local seen   = "../" .. path

local save_err = apply(macro.save, path)
log(("# save('%s') -> %q"):format(path, tostring(save_err)))
local fh = io.open(anchor, "rb")
if fh then fh:close() end
Dev.check(run, fh ~= nil,
          "the macro saved, anchor and all (setup for what follows)")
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
  os.remove(seen)
end

Dev.finish(run)
