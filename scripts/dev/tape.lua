--[[
  The action tape: what the probe pressed, and what the game did, per tick.

  WHY THIS EXISTS

  Two gaps, both proven the expensive way.

  1. Nothing anywhere records what buttons a probe pressed. There are 36 bare
     `pcall(joypad.set, set)` call sites in this repo and zero of them record
     anything. Drive a motion input and there is no artifact showing whether the
     buttons went down in the intended order -- so "the special never came out"
     and "the special was never asked for" look identical afterwards.
     (state/input-stream.lua records the HUMAN's inputs at frame cadence. It cannot
     see probe-driven input, and it is on the wrong clock -- see below.)

  2. Reasoning blind about per-tick behaviour costs attempts. The box_id capture
     bug took three: a crude one-off trace (MOVE_ADV_TRACE=1, still in
     investigate_move_advantage_sweep.lua) solved it immediately by showing
     box_id going 0x00 -> 0x01 on the *exact* tick p2.hurt flipped. That
     throwaway is this module.

  NOT A MONKEY-PATCH. This is a wrapper the probe calls INSTEAD of joypad.set,
  never a replacement for it. Patching global joypad.set was tried
  (scripts/hitbox_fingerprint.lua:51) and CLAUDE.md repeats the warning:
  patching it before the stack loads breaks startup outright and samples zero
  frames. `tape:press(set)` records and then forwards; the global is untouched.

  TICK CLOCK, NOT FRAME CLOCK. Probes sample the frameskip TICK stream
  (frameskip.get_current_frame_frameskip_data():subscribe). A tape stamped with
  drawn-frame numbers would silently mis-align with the probe's own numbers --
  at turbo 3 one tick in four is computed and never displayed. The caller
  supplies the tick, and it must be the same counter the probe gates on.

  CHANGE-ONLY, like investigate.lua. A 600-tick run emits 600 identical rows
  otherwise, which buries the transitions that are the entire point. The tick of
  each change is preserved, so no timing information is lost -- only repetition.

  USE

    local Tape = require 'scripts.dev.tape'

    local tape = Tape.open{
      name = "move_advantage_sweep",
      streams = run.streams,                     -- optional; nil = record only
      roles = Tape.roles_from_keys(keys[1]),     -- "P1 Weak Punch" -> "lp"
    }

    -- per tick, in the probe's own order:
    tape:row{ tick = t, phase = "attack", rep = "lp",
              values = { p2_hurt = 1, box_id = 0x01 } }
    tape:press(set)          -- records the input, then drives it

  Render with tools/tape.py; diff two runs with
  `tools/correlate.py a.ndjson b.ndjson --diff <name>.tape`.
]]

local Tape = {}
Tape.__index = Tape

-- ---------------------------------------------------------------------
-- Pure helpers -- no emulator globals, so the spec can exercise them
-- ---------------------------------------------------------------------

-- A joypad set is {["P1 Weak Punch"] = true, ...}. Render it as a stable,
-- readable label. Sorted because pairs() order is not stable and a tape whose
-- input column reshuffles between runs cannot be diffed.
--
-- `roles` maps a raw FBNeo key name back to the short role the probe asked for,
-- so the tape reads "lp" rather than "P1 Weak Punch". Anything unmapped falls
-- through as its raw name: an unrecognised key must still be visible, because
-- "the probe pressed something I don't recognise" is a finding.
function Tape.label(set, roles)
  if type(set) ~= "table" then return "-" end
  local parts = {}
  for key in pairs(set) do
    if set[key] then
      parts[#parts + 1] = (roles and roles[key]) or key
    end
  end
  if #parts == 0 then return "-" end
  table.sort(parts)
  return table.concat(parts, "+")
end

-- Invert a role->keyname table (what joypad-keys.discover returns) into the
-- keyname->role form `label` wants.
function Tape.roles_from_keys(keys)
  local out = {}
  for role, keyname in pairs(keys or {}) do
    if type(keyname) == "string" then out[keyname] = role end
  end
  return out
end

-- Canonical serialisation of a row's OBSERVABLE content -- deliberately
-- excluding tick, which changes every time and would defeat change detection.
-- Keys sorted so two rows with the same content always produce the same key
-- regardless of insertion order.
function Tape.signature(row)
  local parts = { tostring(row.phase), tostring(row.rep), tostring(row.input) }
  local values = row.values or {}
  local keys = {}
  for k in pairs(values) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  for _, k in ipairs(keys) do
    parts[#parts + 1] = k .. "=" .. tostring(values[k])
  end
  return table.concat(parts, "\1")
end

-- ---------------------------------------------------------------------
-- The tape
-- ---------------------------------------------------------------------

-- Tape.open{name=, streams=, roles=, tick_fn=}
--   name     tag prefix; records land as "<name>.tape"
--   streams  a scripts/dev/streams.lua object, or nil to record in memory only
--            (which is what the spec does, and what a probe wanting to reduce
--            its own tape can use)
--   roles    keyname -> role, from Tape.roles_from_keys
--   tick_fn  supplies the tick for press() when the caller does not pass a row
--            first; defaults to the last tick seen
function Tape.open(opts)
  opts = opts or {}
  return setmetatable({
    name = opts.name or "tape",
    streams = opts.streams,
    roles = opts.roles or {},
    tick_fn = opts.tick_fn,
    rows = {},
    last_sig = nil,
    tick = 0,
    -- Input for the tick currently being assembled. press() sets it; the next
    -- row() consumes it. This is what lets a probe call press() and row() in
    -- either order without the tape caring.
    pending_input = nil,
    ticks = 0,
    dropped = 0,
  }, Tape)
end

-- Record one tick. Change-only: an identical row is counted and discarded.
-- Returns true when the row was kept.
function Tape:row(row)
  row = row or {}
  self.ticks = self.ticks + 1
  if row.tick then self.tick = row.tick end

  local rec = {
    tick = row.tick or self.tick,
    phase = row.phase,
    rep = row.rep,
    input = row.input or self.pending_input or "-",
    values = row.values or {},
    -- STRUCTURAL COLUMNS, emitted but NOT part of the signature.
    --
    -- The distinction is load-bearing for a change-only tape. `tick` is already
    -- excluded from the signature because it moves every tick and would make
    -- every row "changed", collapsing the compression to nothing. Anything else
    -- that counts -- an unwrapped tick, the engine frame, an animation counter
    -- -- has exactly the same problem, and putting it in `values` would turn a
    -- 190-row tape into one row per tick.
    --
    -- So `meta` is for things that DESCRIBE the row rather than being observed
    -- state. They reach the ndjson; they never decide whether it is written.
    meta = row.meta,
  }
  self.pending_input = nil

  local sig = Tape.signature(rec)
  if sig == self.last_sig then
    self.dropped = self.dropped + 1
    return false
  end
  self.last_sig = sig

  self.rows[#self.rows + 1] = rec
  if self.streams then
    -- Flatten values into the record: a tape row is read as a table of
    -- columns, and nesting them one level deeper only makes every consumer
    -- (tools/tape.py, correlate.py --diff, jq) unwrap it again.
    local out = { tick = rec.tick, phase = rec.phase, rep = rec.rep,
                  input = rec.input }
    -- Meta first, so the same no-overwrite rule protects it from a watch that
    -- happens to share a name.
    for k, v in pairs(rec.meta or {}) do
      if out[k] == nil then out[k] = v end
    end
    for k, v in pairs(rec.values) do
      -- Never let an observation silently overwrite a structural column;
      -- a watch named "tick" would otherwise make the tape unreadable.
      if out[k] == nil then out[k] = v end
    end
    self.streams:emit(self.name .. ".tape", out)
  end
  return true
end

-- The wrapper probes call INSTEAD of joypad.set. Records what is about to be
-- pressed, then presses it.
--
-- pcall'd exactly as every existing call site does: an input write that raises
-- must not take the run down, and on a host with no joypad global at all (the
-- spec) recording still works.
function Tape:press(set)
  self.pending_input = Tape.label(set, self.roles)
  if rawget(_G, "joypad") and joypad.set then
    pcall(joypad.set, set)
  end
  return self.pending_input
end

-- Convenience for the release-everything case, so a probe never has to decide
-- whether an empty press should be recorded (it should -- "stopped holding" is
-- a transition).
function Tape:release()
  return self:press({})
end

function Tape:summary()
  return string.format("%d tick(s), %d recorded, %d unchanged",
    self.ticks, #self.rows, self.dropped)
end

return Tape
