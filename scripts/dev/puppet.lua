--[[
  PUPPET, the record half: one action that records the interaction AND its
  frame data.

  This is the live driver for scripts/state/macro-take.lua. Everything
  decidable lives over there and is specced offline
  (scripts/tests/macro_take_spec.lua); this file is only the four engine calls,
  read and written at the right moments.

  TWO CHECKS, and they test different things on purpose. scripts/tests/puppet_spec.lua
  stubs the macro/vsav/emu namespaces and asserts the ORDER and the MAPPING --
  a call in the wrong order, a getter read from the wrong namespace, or the two
  causes of a false save collapsed into one are all invisible to `luac -p` and
  invisible in a probe log, because each produces a run that completes and
  reports numbers. scripts/probes/macro/verify_macro_take.lua then tests the
  only thing a stub cannot: what the machine actually does. Its header carries
  the command.

  THE FEATURE IT RESTORES. The macro editor records INPUTS; the VSAV timeline
  recorder records OBSERVED FRAME DATA; before Puppet neither knew about the
  other, so "record this interaction" was two actions whose results nobody
  could line up. Puppet was one button on the VSAV Timeline panel, deleted with
  it (fbneo-rr a555bfd8c). The ENGINE survived intact and all four entry points
  are bound to Lua, so restoring it needs no C++ at all:

      MacroRequestRecordBounded(n)     -> macro.record_frames(n)
      VsavTimelineRecordReset()        -> vsav.recordreset()
      VsavTimelineRecordSetEnabled(on) -> vsav.recordenabled(on)
      SaveLastRun() / LoadLastRun()    -> vsav.recordsave() / vsav.recordload()

  RECORD ONLY. Replaying a take by driving the pad is deliberately NOT here.
  scripts/hooks/register-before.lua:132 already makes MacroLua playback
  mutually exclusive with every dummy trainer by if/else, and a C++ macro
  replay is a third writer that if/else cannot express; that needs an input
  arbiter, which is its own thread and not this one. Recording only READS.

  TWO OF PUPPET'S DESIGN POINTS ARE KEPT, because each replaced something that
  was measurably wrong:

  1. ARMING CLEARS THE RING; NOTHING ELSE DOES. Arming starts a new run, so the
     previous exchange must not appear at the head of this one. Replay is the
     case that must NOT clear it -- an early version did, and pressing Play
     emptied the recording of the very interaction being replayed. There is no
     replay here, so the rule survives as: reset in arm(), and nowhere else.
  2. THE TAKE IS THE MACRO EDITOR'S DOCUMENT, not a private copy. macro_data.cpp
     holds ONE macro; anything done to it in the Macro Editor tab -- trimming,
     editing a row, saving -- applies to what was just recorded. document()
     exists so a caller can say so out loud rather than letting a shared
     document look like two unrelated features.

  ONE FACT, ONE WRITER: the take object is the only record of which frames
  belong to this run, and Puppet is the only thing that writes it.
]]

local MacroTake = require 'scripts.state.macro-take'

local Puppet = { Take = MacroTake }

-- --------------------------------------------------------------- capability
--
-- A dead control with no explanation is the failure MacroSystemReady existed to
-- prevent in the panel, and the same applies to a Lua caller: say WHICH half is
-- missing, because "this build predates the binding" and "this is not a VSAV
-- driver" need different responses.
function Puppet.available()
  if type(macro) ~= "table" or type(macro.record_frames) ~= "function" then
    return false, "macro.record_frames is missing -- this build predates the macro bindings"
  end
  for _, fn in ipairs({ "recordreset", "recordenabled", "recordcount", "recordget" }) do
    if type(vsav) ~= "table" or type(vsav[fn]) ~= "function" then
      return false, ("vsav.%s is missing -- this build predates the recorder bindings"):format(fn)
    end
  end
  if type(emu) ~= "table" or type(emu.frame_confirmed) ~= "function" then
    return false, "emu.frame_confirmed is missing -- there is no clock to join on"
  end
  return true
end

-- ------------------------------------------------------------- observation
--
-- EVERY FIELD AT ONE INSTANT. The join compares two counters against each
-- other; reading them a frameadvance apart would manufacture exactly the drift
-- the take exists to detect.
function Puppet.observe()
  return {
    cframe    = emu.frame_confirmed(),
    recording = macro.is_recording(),
    rows      = macro.row_count(),
    mframe    = macro.frame(),
    mbase     = macro.base_frame(),
    ring      = vsav.recordcount(),
  }
end

-- ---------------------------------------------------------------------- arm
--
-- THE ONE ACTION. Returns a take, or nil plus why.
--
-- Order matters and is not arbitrary: reset and enable the ring FIRST, so the
-- deferred macro arm -- which lands some frames later, 2 to 4 measured -- has
-- capture already running underneath it. Erring this way means the recording
-- COVERS the macro rather than starting after it, which is the direction that
-- loses nothing; those extra head samples are reported by the join as `before`.
function Puppet.arm(frames)
  local ok, why = Puppet.available()
  if not ok then return nil, why end
  vsav.recordreset()
  vsav.recordenabled(true)
  local n = MacroTake.clamp_frames(frames)
  macro.record_frames(n)
  return MacroTake.begin(n, Puppet.observe())
end

-- One polled frame. Call once per frameadvance, from the same standing point
-- every time -- the take's base is derived from where you stand, and two
-- samples are comparable only when the standing point matches.
function Puppet.poll(take)
  return MacroTake.observe(take, Puppet.observe())
end

-- Stop capture at the end of a take. NOT part of stopping the macro (the engine
-- ends a bounded take itself, on the frames actually recorded); this is the
-- separate decision to stop the ring growing, so the counts a report quotes are
-- the counts that were joined.
function Puppet.hold_ring()
  vsav.recordenabled(false)
end

-- ------------------------------------------------------------------ samples
--
-- The whole buffer as a plain array, oldest first -- the shape MacroTake.join
-- takes. `which` is "ring" (default, the live capture) or "loaded" (what
-- vsav.recordload() read back). Both buffers return the identical sample shape,
-- so one call site walks either.
function Puppet.samples(which)
  local count, get
  if which == "loaded" then
    count, get = vsav.loadedcount, vsav.loadedget
  else
    count, get = vsav.recordcount, vsav.recordget
  end
  if type(count) ~= "function" or type(get) ~= "function" then return {} end
  local out = {}
  for i = 1, count() do out[i] = get(i) end
  return out
end

-- ---------------------------------------------------------------- the document
--
-- What MacroTake.describe renders. `drives` is read but the describe side
-- withholds it while recording, because it is derived in MacroRecordStop and
-- mid-take still holds the PREVIOUS take's answer.
function Puppet.document()
  if type(macro) ~= "table" then return {} end
  return {
    name      = macro.name and macro.name() or nil,
    rows      = macro.row_count and macro.row_count() or 0,
    bounded   = macro.record_limit and macro.record_limit() > 0 or false,
    anchor    = macro.has_anchor and macro.has_anchor() or false,
    recording = macro.is_recording and macro.is_recording() or false,
    drives    = { [0] = macro.drives and macro.drives(0) or false,
                  [1] = macro.drives and macro.drives(1) or false },
  }
end

function Puppet.describe()
  return MacroTake.describe(Puppet.document())
end

-- ------------------------------------------------------------ carry it across
--
-- FALSE HAS TWO CAUSES and the engine's bool cannot tell them apart: an empty
-- ring, or a failed write. The path is RELATIVE -- logs/vsav-timeline-lastrun.bin
-- resolved against the process working directory, which during a Lua callback
-- is the running SCRIPT's directory because FBNeo chdir()s there -- so a script
-- in scripts/probes/macro/ writes scripts/probes/macro/logs/, and if that
-- directory does not exist fopen fails silently. Disambiguating here means no
-- caller has to remember, and none of them would.
function Puppet.save()
  if type(vsav) ~= "table" or type(vsav.recordsave) ~= "function" then
    return false, "vsav.recordsave is missing -- this build predates the binding"
  end
  local n = vsav.recordcount()
  if n == 0 then return false, "the ring is empty -- there is nothing to save" end
  if vsav.recordsave() then return true, nil, n end
  return false, ("the write failed with %d samples in the ring -- the logs/ "
                 .. "directory beside the running script does not exist"):format(n)
end

-- A file this build cannot read is REFUSED rather than reinterpreted, so false
-- means "no file, or not a file this build can read" and never "read it wrong".
function Puppet.load()
  if type(vsav) ~= "table" or type(vsav.recordload) ~= "function" then
    return false, "vsav.recordload is missing -- this build predates the binding"
  end
  if vsav.recordload() then return true, nil, vsav.loadedcount() end
  return false, "no file at logs/vsav-timeline-lastrun.bin beside this script, "
                .. "or its magic/version/stride does not match this build"
end

return Puppet
