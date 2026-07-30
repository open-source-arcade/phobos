--[[
  A harness for RAM/CPU investigations: load a state, observe, analyse,
  repeat.

  Every probe written in this repo has re-implemented the same loop by
  hand -- load a savestate, read some addresses each frame, notice when
  they change, stream the result, print a summary -- each time with
  slightly different bugs. (Two examples from one session: a stream emit
  that threw because streams were never enabled, and a sampler that
  silently measured a static scene because a settle delay outlasted the
  motion.) This is that loop, once.

  WHAT IT GIVES YOU
    * declarative RAM watches, sampled on the cadence you choose;
    * CPU-level observation via memory.registerexec, with register reads,
      so you can see values the game computes but never stores;
    * TICK cadence, not frame cadence, by default -- see below;
    * change-only recording, so a 600-frame run does not emit 600
      identical rows;
    * NDJSON out for offline correlation, and a summary in the log.

  TICK vs FRAME, which matters more than it sounds. VSAV computes logic
  on an internal frameskip cadence: at "turbo 3" one tick in four is
  computed but never displayed (see scripts/state/frameskip.lua). Any
  probe hooked to emu.registerbefore samples DISPLAYED frames and is
  therefore blind to those ticks -- a state that exists only inside one
  is invisible. scripts/core/frameskip-service.lua already exposes a
  per-TICK stream via an exec hook at the frameskip routine's return, so
  `cadence = "tick"` (the default) sees inside skipped frames. Use
  `cadence = "frame"` only when you specifically mean what was drawn.

  USE
    local Investigate = require 'scripts.dev.investigate'

    Investigate.run{
      name = "anim-vs-hitbox",
      savestate = "../dev-scripts/savestates/vsavj_p1_morrigan_midjump.fs",
      ticks = 600,
      watch = {
        anim_ptr = function() return memory.readdword(P1 + 0x1C) end,
        box_id   = function() return memory.readbyte(P1 + 0x0A) end,
      },
      exec = {
        [0x008E6A] = function(regs) return { d1 = regs.d1 } end,
      },
      analyze = function(rows, log) ... end,
    }

  It owns Dev.begin/finish, so a caller writes only what is specific to
  the investigation.
]]

local Dev = require 'scripts.dev.harness'
local Tape = require 'scripts.dev.tape'

local Investigate = {}

-- memory.getregister wants a CPU-qualified name: "m68000.d0", not "d0".
-- Bare names return nil silently, which reads as "this hook captured no
-- CPU state" rather than "you asked the wrong question" -- that cost a
-- run. Only the m68000.* registers are wired up in this build (the
-- other-CPU path is present but commented out and falls through to nil).
local REG_NAMES = { "d0", "d1", "d2", "d3", "d4", "d5", "d6", "d7",
                    "a0", "a1", "a2", "a3", "a4", "a5", "a6", "a7" }
local REG_PREFIX = "m68000."

-- Snapshot the m68k registers. memory.getregister's naming differs
-- between builds, so a failed read yields nil rather than throwing --
-- an investigation should degrade to "no CPU state" instead of dying.
local function read_registers()
  local out = {}
  for _, name in ipairs(REG_NAMES) do
    local ok, v = pcall(memory.getregister, REG_PREFIX .. name)
    if ok and v ~= nil then out[name] = v end
  end
  return out
end
Investigate.read_registers = read_registers

-- Stable string form of a watch row, for change detection. Sorted so the
-- key does not depend on pairs() order.
--
-- `input` participates: a tick where the probe started or stopped holding a
-- button is a transition even when every watched address reads the same, and
-- suppressing it would hide exactly the ordering question the tape exists to
-- answer ("did the button go down before the state changed, or after?").
local function row_key(values, order, input)
  local parts = { tostring(input) }
  for i = 1, #order do
    parts[i + 1] = tostring(values[order[i]])
  end
  return table.concat(parts, "\1")
end

function Investigate.run(spec)
  assert(type(spec) == "table" and spec.name, "Investigate.run needs a name")
  local ticks_wanted = spec.ticks or 600
  local cadence = spec.cadence or "tick"

  local run = Dev.begin{
    title = spec.title or ("investigation: " .. spec.name),
    log = spec.log or (spec.name .. ".log"),
    marker = spec.marker or (spec.name:upper():gsub("[^%w]", "_") .. "_DONE"),
    savestate = spec.savestate,
    require = spec.require or { in_match = true },
    streams = true,
  }
  if not run then return end
  local log = run.log

  -- Stable watch order: report columns should not shuffle between runs.
  local order = {}
  for k in pairs(spec.watch or {}) do order[#order + 1] = k end
  table.sort(order)

  local rows, seen_key, ticks, changes = {}, nil, 0, 0
  local values = {}          -- reused; a fresh table per tick is garbage

  -- Input recording. Investigate has no phase machine, so probes drive their
  -- own input; the wrapper is handed back on the run for them to call INSTEAD
  -- of joypad.set. Never a global patch -- patching joypad.set before the stack
  -- loads breaks startup outright (scripts/hitbox_fingerprint.lua:51, and
  -- CLAUDE.md repeats it), so this is opt-in at the call site by construction.
  local tape = Tape.open{ name = spec.name, roles = spec.roles }
  run.tape = tape
  run.press = function(set) return tape:press(set) end
  run.release = function() return tape:release() end

  local function sample(extra)
    ticks = ticks + 1
    for _, k in ipairs(order) do
      local ok, v = pcall(spec.watch[k])
      values[k] = ok and v or nil
    end
    -- Consumed, not merely read: an input label describes the tick it was
    -- pressed on. Leaving it set would smear one press across every later tick
    -- and make the tape claim a button was held when it was tapped.
    local input = tape.pending_input or "-"
    tape.pending_input = nil
    local key = row_key(values, order, input)
    -- Change-only: identical consecutive samples say nothing, and a
    -- 600-tick run of them buries the transitions that do.
    if key ~= seen_key then
      seen_key = key
      changes = changes + 1
      local row = { tick = ticks, input = input }
      for _, k in ipairs(order) do row[k] = values[k] end
      if extra then for k, v in pairs(extra) do row[k] = v end end
      rows[#rows + 1] = row
      run.streams:emit(spec.name .. ".change", row)
    end
    if ticks >= ticks_wanted then return true end
    return false
  end

  local function finish()
    log(("# %d ticks observed, %d distinct states"):format(ticks, changes))
    if spec.analyze then
      local ok, err = pcall(spec.analyze, rows, log, run)
      if not ok then log("# analyze error: " .. tostring(err)) end
    end
    Dev.check(run, ticks > 0, ("observed %d ticks"):format(ticks))
    -- A run where nothing ever changed is almost always a broken setup
    -- (wrong savestate, frozen scene, watches reading a dead address),
    -- not a finding. Fail loudly rather than reporting one row.
    Dev.check(run, changes > 1,
      ("watched values actually varied (%d distinct states; 1 means the "
       .. "scene was static or the watches are wrong)"):format(changes))
    Dev.finish(run)
  end

  -- CPU-level observation. Each exec hook may return a table, which is
  -- merged into the next recorded row -- this is how you capture a value
  -- the game computes in a register and never writes to RAM.
  local pending = nil
  for addr, fn in pairs(spec.exec or {}) do
    memory.registerexec(addr, function()
      local ok, extra = pcall(fn, read_registers())
      if ok and type(extra) == "table" then pending = extra end
    end)
  end

  local done = false
  if cadence == "tick" then
    -- Per-TICK: the frameskip service's exec-hook stream fires once per
    -- logic tick including skipped ones. Subscribed rather than
    -- re-registering the exec ourselves, so there is one owner of that
    -- hook.
    local frameskip = require 'scripts.core.frameskip-service'
    -- The service registers its exec hook in ITS registerStart, which
    -- normally runs as part of the full app boot. An investigation
    -- deliberately does not boot the app (that is the point -- it is
    -- lightweight and does not fight the trainer's own hooks), so start
    -- the service here or the stream never fires and the run times out
    -- with no samples and no error.
    if frameskip.registerStart then frameskip.registerStart() end
    log("# cadence: tick (sees inside skipped frames)")
    frameskip.get_current_frame_frameskip_data():subscribe(function(d)
      if done then return end
      local extra = pending; pending = nil
      if d then
        extra = extra or {}
        extra.skipped = d.last_frame_was_skipped and 1 or 0
        extra.anim_counter = d.animation_frame_counter
      end
      if sample(extra) then done = true; finish() end
    end)
  else
    log("# cadence: frame (displayed frames only -- blind to skipped ticks)")
    -- Declared on its own line FIRST. `local prev = emu.registerafter(fn)`
    -- does not bring `prev` into scope inside `fn` -- the name there resolves
    -- to a global, which is always nil, so the chain-to-previous never ran and
    -- whatever was registered before this was silently dropped. That is
    -- exactly the failure CLAUDE.md warns about ("registerbefore/after REPLACE
    -- rather than chain"), quietly present in the code meant to avoid it.
    local prev
    prev = emu.registerafter(function()
      if prev then prev() end
      if done then return end
      local extra = pending; pending = nil
      if sample(extra) then done = true; finish() end
    end)
  end

  return run
end

return Investigate
