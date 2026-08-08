--[[
  THE TAKE THAT CAME WITH A SAVESTATE -- the live half.

  Two directions, and they attach to two different seams because they are two
  different events:

    SAVE  scripts/hooks/savestate.lua's registerSave calls capture() and RETURNS
          it. Whatever that callback returns is what FBNeo writes into the
          `.luasav` sidecar beside the savestate (luasav.cpp:650-673).

    LOAD  this module subscribes to scripts/core/machine-jump.lua through
          scripts/hooks/machine-jump-policy.lua, on `session_survives`. It is a
          policy entry rather than a fourteenth line in registerLoad, and rather
          than a second notification, because the distinction it needs already
          exists there: A SAVESTATE LOAD LOSES THE SESSION AND A REWIND SEEK
          KEEPS IT. Scrubbing does not change which savestate you are in, so the
          loaded take must survive a scrub -- and `session_survives` says
          exactly that, for free, in the one ordered list that documents it.

  The pure model, the codec, and the whole argument about what a savestate
  should and should not carry are in scripts/state/savestate-take.lua.

      lua scripts/tests/run.lua

  PASS: the whole suite green including the `savestate-take-live:` cases.

  Live check, and it needs a rig:
      scripts/probes/savestate/verify_savestate_take.lua

  ---------------------------------------------------------------------------
  THE DECK'S INTERFACE -- this is the whole contract, and it is READ-ONLY.

      SavestateTakeLive.current()   -> a snapshot table, never nil
      SavestateTakeLive.rows()      -> array of rows, or nil unless `present`
      SavestateTakeLive.row(i)      -> row `i` (0-BASED, as macro.get_row is)

  `current()` returns THE SAME TABLE every call, mutated in place. The deck
  draws every frame and a fresh table per frame is what scripts/
  alloc_profile_run.lua exists to catch. Callers must not keep a reference and
  assume it is a snapshot of an older moment; read the fields you need now.

  Its fields:

      status        one of the six in savestate-take.lua -- unknown /
                    unsupported / none / empty / corrupt / present
      headline      one sentence, never empty, DIFFERENT for each status
      count         rows; 0 unless `present`
      name          the take's name, or nil
      base_frame    the frame row 0 is keyed to, or nil. THIS IS THE JOIN KEY --
                    scripts/state/macro-take.lua matches row `r` to every sample
                    whose frame is base + r, and an index-space join is wrong
                    above game_speed 0.
      drives        { [0] = bool, [1] = bool } -- which players it moves
      anchor        { comparable, diff_bytes, total_bytes, first_offset }
      anchor_note   one sentence about the above; see savestate-take.lua
      timing        { key, live, mismatch = <sentence or nil> }
      slot          the savestate it came from, or nil

  `timing.mismatch` IS RECOMPUTED ON EVERY CALL, deliberately. The take's key is
  fixed when it is loaded; the machine's is not -- the user can change
  game_speed at any moment after the load, and a take that agreed when it
  arrived silently stops agreeing. A value latched at load time would go stale
  and keep reading as a match, which is the failure this field exists to
  prevent.

  ---------------------------------------------------------------------------
  WHAT THIS DOES NOT DO, ON PURPOSE.

  IT DOES NOT REPLAY. Feeding the pad needs an arbiter that does not exist --
  scripts/hooks/register-before.lua:132 is an if/else that cannot express a
  third writer -- and that is the `input arbitration` thread, deliberately not
  started. Loading and showing a take is safe; replaying it is not.

  IT DOES NOT OPEN THE TAKE INTO THE MACRO EDITOR BY ITSELF. `adopt()` exists
  and is explicit, because doing it automatically would silently overwrite
  whatever the user has open in the editor on every single savestate load, and
  a savestate load is a hotkey pressed dozens of times an hour.

  IT NEVER CALLS `macro.load()`. That binding restores the macro's own anchor
  savestate into the running machine -- its doc says so plainly: "like loading
  any savestate, this resets the game to the macro's start point". Calling it in
  response to a savestate load would throw away the state the user just loaded
  and replace it with a different one. `adopt()` uses macro.new()/set_row(),
  which touch no machine state at all.

  ---------------------------------------------------------------------------
  NOTHING HERE MAY THROW. `[ROM/source]` a raised error inside either registered
  callback makes FBNeo nil the callback out of the registry for the rest of the
  session (luasav.cpp:657-659, 707-709), so one bad savestate would end script
  data entirely with only a stderr line. Every emulator-facing entry point runs
  through scripts/core/safe.lua and every pure call already returns `nil, err`
  rather than raising.
]]

local SavestateTake = require 'scripts.state.savestate-take'
local MacroTiming   = require 'scripts.state.macro-timing'
local Safe          = require 'scripts.core.safe'

local SavestateTakeLive = {}

-- The one snapshot table handed out by current(). Mutated in place; see above.
local snap = {}
local loaded_rows = nil

local function blank(status_take)
  for k in pairs(snap) do snap[k] = nil end
  snap.status      = status_take.status
  snap.count       = status_take.count or 0
  snap.name        = status_take.name
  snap.description = status_take.description
  snap.base_frame  = status_take.base_frame
  snap.anchor_frame= status_take.anchor_frame
  snap.has_anchor  = status_take.has_anchor and true or false
  snap.drives      = status_take.drives or { [0] = false, [1] = false }
  snap.anchor      = status_take.anchor or { comparable = false }
  snap.error       = status_take.error
  snap.headline    = SavestateTake.headline(status_take)
  snap.anchor_note = SavestateTake.anchor_note(status_take)
  snap.timing      = { key = status_take.timing_key or 0, live = 0, mismatch = nil }
  loaded_rows      = status_take.rows
end

-- Back to "nothing has been asked yet". Takes NO parameters on purpose: a reset
-- that can be handed a size or a status is a reset a spec can use to leak one.
function SavestateTakeLive.reset()
  blank(SavestateTake.pending())
  snap.slot = nil
end

SavestateTakeLive.reset()

-- Whether this build can carry a take at all. Split out so `unsupported` is
-- decided by one readable predicate rather than by a nil check buried in a
-- branch -- and so a spec can drive it both ways.
function SavestateTakeLive.supported()
  return type(macro) == "table"
     and type(macro.row_count) == "function"
     and type(macro.get_row) == "function"
end

--[[ Read the macro system ONCE, at one instant, into the observation
  savestate-take.lua's build() consumes. Pure-in, pure-out from the caller's
  point of view: every field is a binding read, nothing is computed here, so the
  rules stay in the pure module where they are specced.

  `macro.anchor_diff()` returns three values or nil; it is captured as a list so
  the "cannot compare" case stays distinguishable from a zero difference.
]]
function SavestateTakeLive.observe()
  if not SavestateTakeLive.supported() then return { supported = false } end
  local n = macro.row_count() or 0
  local rows = {}
  for i = 0, n - 1 do rows[i + 1] = macro.get_row(i) end
  return {
    supported    = true,
    rows         = rows,
    name         = macro.name and macro.name() or nil,
    description  = macro.description and macro.description() or nil,
    base_frame   = macro.base_frame and macro.base_frame() or nil,
    anchor_frame = macro.anchor_frame and macro.anchor_frame() or nil,
    has_anchor   = macro.has_anchor and macro.has_anchor() or false,
    timing_key   = macro.timing_key and macro.timing_key() or 0,
    drives       = { [0] = macro.drives and macro.drives(0) or false,
                     [1] = macro.drives and macro.drives(1) or false },
    anchor_diff  = macro.anchor_diff and { macro.anchor_diff() } or {},
  }
end

--[[ THE SAVE SIDE. Returns the payload for the sidecar, or nil to write none.

  nil rather than an empty payload when there is nothing to carry, because an
  empty payload and no payload are different on the way back in -- `empty` means
  somebody saved with an empty macro open, `none` means the savestate has
  nothing to do with any take. Writing a payload unconditionally would collapse
  those two into one, and `none` is by far the more common truth.
]]
function SavestateTakeLive.capture()
  return Safe.call("savestate-take capture", function()
    local o = SavestateTakeLive.observe()
    if not o.supported then return nil end
    -- No macro open at all: nothing to say, and saying nothing is the honest
    -- answer. A zero-row macro that has a name or an anchor IS a document the
    -- user is working in, so that one travels and arrives as `empty`.
    if #o.rows == 0 and not o.has_anchor
       and (o.name == nil or o.name == "" or o.name == "untitled") then
      return nil
    end
    return SavestateTake.build(o)
  end)
end

--[[ THE LOAD SIDE. `slot` is the savestate filename registerload was given.

  It re-reads the sidecar with savestate.loadscriptdata(slot) rather than taking
  registerload's own extra arguments, for the same reason
  scripts/vendor/macro.lua does: the machine-jump seam carries the slot and
  nothing else, and threading a payload through it would make a
  savestate-specific field part of an interface that a rewind seek also fires.
  The sidecar is the same bytes either way -- loadscriptdata reads exactly the
  file luasav_load reads (lua_savestate.cpp:314-341).
]]
function SavestateTakeLive.adopt_from_slot(slot)
  return Safe.call("savestate-take adopt", function()
    if not SavestateTakeLive.supported() then
      blank(SavestateTake.read(nil, false))
      snap.slot = slot
      return snap.status
    end
    local payload = nil
    if type(savestate) == "table" and type(savestate.loadscriptdata) == "function"
       and slot ~= nil then
      payload = SavestateTake.find(savestate.loadscriptdata(slot))
    end
    blank(SavestateTake.read(payload, true))
    snap.slot = slot
    return snap.status
  end)
end

--[[ THE DECK'S READ. Never nil, never a fresh table, always with a headline.
]]
function SavestateTakeLive.current()
  local live = 0
  if type(macro) == "table" and type(macro.live_timing_key) == "function" then
    live = macro.live_timing_key() or 0
  end
  snap.timing.live     = live
  snap.timing.mismatch = MacroTiming.describe(snap.timing.key, live)
  return snap
end

-- The rows, or nil. nil rather than an empty array when there are none, so a
-- caller that forgets to check the status still cannot render an empty grid and
-- call it a take -- it gets a nil and has to say something.
function SavestateTakeLive.rows()
  if snap.status ~= "present" then return nil end
  return loaded_rows
end

-- Row `i`, 0-BASED to match macro.get_row(index).
function SavestateTakeLive.row(i)
  local r = SavestateTakeLive.rows()
  if not r or type(i) ~= "number" then return nil end
  return r[i + 1]
end

--[[ EXPLICIT, and never automatic: write the loaded take into the macro editor
  as the open document.

  macro.new() + macro.set_row() and NOT macro.load(): set_row touches no machine
  state (lua_macro.cpp -- it is not deferred and takes no SpecLuaRequire), while
  macro.load() would restore the take's own anchor savestate over the state the
  user just loaded.

  The adopted macro has NO ANCHOR, and that is correct rather than a gap: the
  savestate that carried it is the anchor, and it is already loaded. Returns
  the number of rows written, or nil and a reason.
]]
function SavestateTakeLive.adopt_into_macro()
  local r = SavestateTakeLive.rows()
  if not r then
    return nil, "there is no loaded take to adopt: " .. tostring(snap.headline)
  end
  if type(macro) ~= "table" or type(macro.new) ~= "function"
     or type(macro.set_row) ~= "function" then
    return nil, "this build has no macro.new/macro.set_row"
  end
  return Safe.call("savestate-take adopt_into_macro", function()
    macro.new()
    for i = 1, #r do macro.set_row(i - 1, r[i]) end
    if macro.set_name and snap.name then macro.set_name(snap.name) end
    if macro.set_drives and snap.drives then
      macro.set_drives(0, snap.drives[0] and true or false)
      macro.set_drives(1, snap.drives[1] and true or false)
    end
    return #r
  end)
end

return SavestateTakeLive
