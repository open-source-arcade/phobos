--[[
  Declarative phase timelines for probes.

  ~25 investigate_*.lua files copy-paste the same skeleton and then hand-roll a
  phase machine out of a `phase` string, a counter, and a chain of elseifs.
  Three costs, all paid for real:

    1. Order of operations is only reviewable by reading Lua. Answering "does it
       hold the button before testing for the hit?" means reading the whole
       subscribe callback and simulating it in your head.
    2. Nothing prevents a frame-count settle. CLAUDE.md has an entire section
       ("Don't settle-and-hope") because that silently measured the wrong window
       twice. It is a rule you must remember, not one the harness enforces.
    3. Validating a sequence costs a ~200s emulator run. The 623P motion in
       investigate_special_record_probe.lua could not be checked at all without
       launching the game, and its first four runs failed for unrelated reasons,
       so the sequence went unvalidated for a long time.

  A timeline answers all three: phases are data, so ordering is readable at a
  glance; `until_` is mandatory and a tick-count gate must be spelled
  `Dev.after_ticks(n)`, so settling is a visible deliberate choice; and

      DRY_RUN=1 lua scripts/probes/moves/investigate_move_advantage_sweep.lua

  prints the plan and exits without touching the emulator.

  SHAPE

    Timeline.run{
      name = "move_advantage_sweep",
      savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
      reps = {"lp", "mp", "hp"},
      phases = {
        { name = "settle",
          until_ = Dev.after_ticks(3), timeout = 60 },

        { name = "close_distance",
          hold = {"right"},
          until_ = function(c) return c.cur.dx <= 36 end,
          desc = "|p1.x-p2.x| <= 36",
          gate_value = function(c) return ("|dx| = %d"):format(c.cur.dx) end,
          observe = function() return { dx = ... } end,
          timeout = 300 },

        { name = "attack",
          hold = function(c) return {c.rep} end, hold_desc = "P1:<rep> (4tk)",
          ...
          timeout = 200 },
      },
      reduce = function(results, log, run) ... end,
    }

  PER-TICK ORDER, which is load-bearing. For each tick of the current phase:

    1. compute the hold set (sees the PREVIOUS tick's observations)
    2. phase.observe(ctx) -> ctx.cur, with last tick's kept as ctx.prev
    3. evaluate until_; advance the phase if it fires
    4. joypad.set

  Reads happen before the write, exactly as the hand-rolled probes do it. Step 1
  before step 2 is what lets a budget-gated hold ("press for 4 ticks") count
  against the same tick numbering the observations use. And ctx.prev exists
  because three of the four probes need a one-tick lag -- the box_id capture bug
  was precisely a lag bug: a hit landing on tick N is only observable on N+1, so
  by the time the transition fires the animation has already stepped past the
  frame that connected.
]]

local Dev = require 'scripts.dev.harness'
local Tape = require 'scripts.dev.tape'

local Timeline = {}

-- ---------------------------------------------------------------------
-- Normalisation -- pure, so a dry run can do it with no emulator present
-- ---------------------------------------------------------------------

-- A gate is {pred, desc}. Dev.after_ticks already returns that shape; a bare
-- function gets described from its source location unless the phase gave a
-- `desc`, because an undescribed predicate renders as noise in the plan and the
-- plan is the whole point.
local function normalize_gate(phase, index)
  local u = phase.until_
  local where = ("phase %d (%s)"):format(index, tostring(phase.name))
  assert(u ~= nil, where .. ": until_ is mandatory -- a phase with no exit "
                   .. "condition can only be left by timing out")
  assert(phase.timeout, where .. ": timeout is mandatory -- an ungated phase "
                        .. "that never fires would hang the whole run")

  if type(u) == "table" then
    assert(type(u.pred) == "function", where .. ": gate table has no pred")
    return { pred = u.pred, desc = phase.desc or u.desc or "<gate>",
             described = true }
  end

  assert(type(u) == "function", where .. ": until_ must be a function or a gate")
  if phase.desc then return { pred = u, desc = phase.desc, described = true } end
  local info = debug.getinfo(u, "S")
  return {
    pred = u,
    desc = ("<predicate @%s:%d>"):format(
             info and info.short_src or "?", info and info.linedefined or 0),
    described = false,
  }
end

local function render_hold(phase)
  if phase.hold_desc then return phase.hold_desc end
  local parts = {}
  local function render(spec, who)
    if type(spec) == "table" then
      parts[#parts + 1] = who .. ":" .. table.concat(spec, "+")
    elseif type(spec) == "function" then
      parts[#parts + 1] = who .. ":<computed>"
    end
  end
  render(phase.hold, "P1")
  render(phase.hold2, "P2")
  if #parts == 0 then return "-" end
  return table.concat(parts, " ")
end

function Timeline.normalize(spec)
  assert(type(spec) == "table" and spec.name, "Timeline.run needs a name")
  assert(type(spec.phases) == "table" and #spec.phases > 0,
         "Timeline.run needs at least one phase")
  local phases = {}
  for i, p in ipairs(spec.phases) do
    assert(p.name, ("phase %d has no name"):format(i))
    phases[i] = {
      name = p.name, hold = p.hold, hold2 = p.hold2,
      observe = p.observe, on_enter = p.on_enter,
      timeout = p.timeout, gate_value = p.gate_value,
      gate = normalize_gate(p, i),
      hold_desc = render_hold(p),
    }
  end
  return phases
end

-- ---------------------------------------------------------------------
-- The dry run
-- ---------------------------------------------------------------------

function Timeline.plan(spec, emit)
  emit = emit or print
  local phases = Timeline.normalize(spec)
  local reps = spec.reps or {}

  local head = ("timeline: %d phase%s"):format(#phases, #phases == 1 and "" or "s")
  if #reps > 0 then
    local labels = {}
    for i, r in ipairs(reps) do labels[i] = tostring(r) end
    head = head .. (" x %d reps (%s)"):format(#reps, table.concat(labels, ", "))
  end
  emit(head)

  -- Column widths from content, so the plan lines up whatever it contains.
  local wn, wh, wu = 0, 0, 0
  for _, p in ipairs(phases) do
    wn = math.max(wn, #p.name)
    wh = math.max(wh, #p.hold_desc)
    wu = math.max(wu, #p.gate.desc)
  end

  local undescribed = 0
  for i, p in ipairs(phases) do
    emit(("  %d. %-" .. wn .. "s  hold %-" .. wh .. "s  until %-" .. wu .. "s  timeout %d")
           :format(i, p.name, p.hold_desc, p.gate.desc, p.timeout))
    if not p.gate.described then undescribed = undescribed + 1 end
  end

  -- A plan whose gates read as "<predicate @file:97>" cannot be reviewed, which
  -- defeats the feature. Say so rather than printing it and calling it done.
  if undescribed > 0 then
    emit(("  note: %d gate%s undescribed -- add `desc = \"...\"` to the phase so "
          .. "the plan is reviewable"):format(
            undescribed, undescribed == 1 and " is" or "s are"))
  end
  return phases
end

--[[ The timeout line, as a PURE function -- extracted 2026-08-06 because a
  probe's entire pass condition was a `grep` for text that this format string
  had drifted away from.

  verify_impossible_gate.lua exists to make this message fail on purpose, and
  its pass condition is two `grep -q` in the header. One of them searched for
  "no distance is negative" while the gate emits "no distance is ever negative"
  -- one word, never matched, so the documented pass condition could not be met
  by a correct run OR an incorrect one, which is a check carrying no
  information. The header's own quoted "expected failure" block contained the
  right text and disagreed with the grep three lines above it.

  Nothing could catch that while the string was built inline in the tick driver,
  because a comment cannot be tested. As a pure function it is pinned offline by
  timeline_spec ("the impossible-gate line contains what its header greps for"),
  which fails if either side drifts again.
]]
function Timeline.timeout_line(phase_name, timeout, gate_desc, gate_value)
  return ("# phase '%s' timed out after %d ticks; gate was `%s`%s")
           :format(tostring(phase_name), timeout or 0, tostring(gate_desc),
                   gate_value and (", " .. tostring(gate_value)) or "")
end

-- ---------------------------------------------------------------------
-- Result table rendering
-- ---------------------------------------------------------------------

local function column_order(results, spec)
  if spec.columns then return spec.columns end
  local seen, order = {}, {}
  for _, r in ipairs(results) do
    for k in pairs(r) do
      if not seen[k] and k ~= "timed_out" and k ~= "abort" then
        seen[k] = true; order[#order + 1] = k
      end
    end
  end
  table.sort(order)
  return order
end

function Timeline.render_results(results, spec, log)
  local cols = column_order(results, spec)
  local fmt = spec.fmt or {}

  local function cell(r, k)
    local v = r[k]
    if v == nil then return "-" end
    if fmt[k] then
      local ok, s = pcall(fmt[k], v)
      return ok and tostring(s) or "?"
    end
    return tostring(v)
  end

  local w = {}
  for i, k in ipairs(cols) do
    w[i] = #k
    for _, r in ipairs(results) do
      if not r.timed_out then w[i] = math.max(w[i], #cell(r, k)) end
    end
  end

  local head = {}
  for i, k in ipairs(cols) do
    head[i] = (i == 1) and ("%-" .. w[i] .. "s"):format(k)
                        or ("%" .. w[i] .. "s"):format(k)
  end
  log("#   " .. table.concat(head, "  "))

  for _, r in ipairs(results) do
    if r.timed_out or r.abort then
      local why = r.abort or ("TIMED OUT in '" .. tostring(r.phase) .. "'")
      if r.gate_value then why = why .. " (" .. tostring(r.gate_value) .. ")" end
      log(("#   %-" .. w[1] .. "s  %s"):format(cell(r, cols[1]), why))
    else
      local cells = {}
      for i, k in ipairs(cols) do
        cells[i] = (i == 1) and ("%-" .. w[i] .. "s"):format(cell(r, k))
                             or ("%" .. w[i] .. "s"):format(cell(r, k))
      end
      log("#   " .. table.concat(cells, "  "))
    end
  end
end

-- ---------------------------------------------------------------------
-- The run
-- ---------------------------------------------------------------------

function Timeline.run(spec)
  -- FIRST, before any emulator global is touched: the dry run must work under
  -- plain `lua`, with no FBNeo, no ROM and no window.
  if os.getenv("DRY_RUN") then
    Timeline.plan(spec)
    return nil
  end

  local phases = Timeline.normalize(spec)
  local reps = spec.reps or { false }

  local run = Dev.begin{
    title = spec.title or ("timeline: " .. spec.name),
    log = spec.log or (spec.name .. ".log"),
    marker = spec.marker or (spec.name:upper():gsub("[^%w]", "_") .. "_DONE"),
    savestate = spec.savestate,
    require = spec.require or { in_match = true },
    streams = spec.streams ~= false,
    normal_speed = spec.normal_speed,
  }
  if not run then return nil end
  local log = run.log

  local joypadKeys = require 'scripts.utilities.joypad-keys'
  local keys = { [1] = joypadKeys.discover(log, 1), [2] = joypadKeys.discover(log, 2) }

  -- The action tape (scripts/dev/tape.lua). On by default whenever streams are,
  -- because the gap it fills is that NOTHING records what a probe pressed --
  -- leaving that opt-in would mean the next box_id-style bug is again debugged
  -- blind. Change-only, so the cost of leaving it on is a handful of rows.
  -- `tape = false` opts out.
  local tape = nil
  if run.streams and spec.tape ~= false then
    tape = Tape.open{
      name = spec.name,
      streams = run.streams,
      roles = Tape.roles_from_keys(keys[1]),
    }
  end

  -- Deliberately NOT resolved once here. Dev.begin's load happens at script-load
  -- time, where cwd is the script's directory; every per-rep reload happens
  -- inside the frameskip callback, where cwd is the checkout root. A path that
  -- resolved in the first context does not resolve in the second, and caching
  -- it is exactly how reps 2..N silently loaded nothing and measured the tail
  -- of rep 1. Dev.load_state re-probes at the moment of use. See the two-cwd
  -- note in scripts/dev/harness.lua.

  local results = {}
  local ctx = {
    run = run, log = log, keys = keys, tape = tape,
    tick = 0, rep_tick = 0, phase_tick = 0,
    rep_index = 0, rep_count = #reps,
    cur = {}, prev = {},
  }

  local phase_i, done, rep_over = 1, false, nil

  -- Callbacks end a rep by saying so, rather than by reaching through into the
  -- driver's own state. `rep_over` is read once per tick at a single point, so
  -- a callback aborting mid-observe cannot leave the machine half-advanced.
  function ctx.abort(reason) rep_over = { abort = tostring(reason) } end
  function ctx.complete()    rep_over = { done = true } end
  function ctx.latch(key, value)
    if ctx.result[key] == nil then ctx.result[key] = value end
    return ctx.result[key]
  end

  -- Roles resolve through the discovered key table; anything unknown passes
  -- through as a literal FBNeo key name, because investigate_char_tables.lua
  -- writes raw names ("P1 Up") and both vocabularies have to work.
  local function apply(set, spec_or_fn, player)
    if not spec_or_fn then return end
    local list = spec_or_fn
    if type(list) == "function" then
      local ok, v = pcall(list, ctx)
      if not ok or type(v) ~= "table" then return end
      list = v
    end
    for _, role in ipairs(list) do
      local k = keys[player] and keys[player][role] or role
      if k then set[k] = true end
    end
  end

  local function record(row)
    row.rep = (reps[ctx.rep_index] ~= false) and tostring(reps[ctx.rep_index]) or nil
    results[#results + 1] = row
  end

  -- One tape row per tick, stamped with the input that is ABOUT to be written
  -- and the observations already taken for that tick. Called immediately before
  -- every joypad.set so the tape's input column is what actually went down,
  -- not what was intended a step earlier.
  local function tape_row(phase_name, set)
    if not tape then return end
    tape:row{
      tick = ctx.tick,
      phase = phase_name,
      rep = (ctx.rep ~= nil and ctx.rep ~= false) and tostring(ctx.rep) or nil,
      input = Tape.label(set or {}, tape.roles),
      values = ctx.cur,
    }
  end

  local function finish()
    if run.marker_emitted then return end
    run.marker_emitted = true

    log(("# --- summary (%d rep%s) ---"):format(#results, #results == 1 and "" or "s"))
    Timeline.render_results(results, spec, log)
    if tape then
      log("# tape: " .. tape:summary() .. "  (render: tools/tape.py <log>.ndjson)")
    end
    if run.streams then
      run.streams:emit(spec.name .. ".result", { results = results })
    end

    local completed, reloaded = 0, 0
    for _, r in ipairs(results) do
      if not (r.timed_out or r.abort) then completed = completed + 1 end
      if not r.reload_failed then reloaded = reloaded + 1 end
    end
    Dev.check(run, #results == #reps, "every rep was attempted")
    Dev.check(run, completed == #results, "every rep completed (no timeouts or aborts)")
    -- A rep whose reload failed ran from wherever the previous rep left off. It
    -- produces numbers, and they look exactly like the others -- which is how
    -- three drifted reps once passed for three clean ones. Assert it.
    Dev.check(run, reloaded == #results, "every rep started from a freshly loaded savestate")
    if spec.reduce then
      local ok, err = pcall(spec.reduce, results, log, run)
      if not ok then log("# reduce error: " .. tostring(err)) end
    end
    if spec.on_finish then pcall(spec.on_finish, results, log, run) end
    Dev.finish(run)
  end

  local function enter_phase(i)
    phase_i = i
    ctx.phase_tick = 0
    local p = phases[i]
    if p then
      ctx.phase, ctx.phase_index = p.name, i
      if p.on_enter then p.on_enter(ctx) end
    end
  end

  local function start_rep(i)
    ctx.rep_index = i
    ctx.rep = reps[i]
    ctx.rep_tick = 0
    ctx.cur, ctx.prev = {}, {}
    ctx.result = {}
    rep_over = nil
    if reps[i] ~= false then
      log(("# --- rep %d/%d: %s ---"):format(i, #reps, tostring(reps[i])))
    end
    -- Reload before the phases run, so a rep starts from the same state the
    -- previous one did rather than from wherever the previous one left off.
    if spec.savestate and spec.reload_between_reps ~= false then
      local path, err = Dev.load_state(spec.savestate)
      -- A reload that quietly did nothing leaves the rep measuring the tail of
      -- the previous one. Never silent, and never merely logged: the rows this
      -- rep goes on to produce are not measurements of what they claim to be,
      -- so the rep is marked rather than reported as clean.
      if not path then
        log(("# savestate reload FAILED for rep %d: %s"):format(i, tostring(err)))
        ctx.result.reload_failed = err
      end
    end
    if spec.on_rep_start then spec.on_rep_start(ctx) end
    enter_phase(1)
  end

  local function next_rep()
    if ctx.rep_index >= #reps then
      done = true
      finish()
    else
      start_rep(ctx.rep_index + 1)
    end
  end

  local frameskip = require 'scripts.core.frameskip-service'
  if frameskip.registerStart then frameskip.registerStart() end

  if spec.on_start then spec.on_start(ctx) end
  start_rep(1)

  frameskip.get_current_frame_frameskip_data():subscribe(function()
    if done then return end
    ctx.tick = ctx.tick + 1
    ctx.rep_tick = ctx.rep_tick + 1
    run.frame = ctx.tick

    local p = phases[phase_i]
    if not p then next_rep(); return end

    -- 1. inputs, computed from the previous tick's observations
    local set = {}
    apply(set, p.hold, 1)
    apply(set, p.hold2, 2)

    -- 2. observe
    if p.observe then
      local ok, v = pcall(p.observe, ctx)
      if not ok then
        log(("# observe error in phase '%s': %s"):format(p.name, tostring(v)))
      elseif type(v) == "table" then
        ctx.cur = v
      end
    end

    if rep_over then
      local row = ctx.result
      row.phase = p.name
      if rep_over.abort then row.abort = rep_over.abort end
      record(row)
      tape_row(p.name, {})
      pcall(joypad.set, {})
      next_rep()
      return
    end

    -- 3. gate
    local okg, fired = pcall(p.gate.pred, ctx)
    if not okg then
      log(("# gate error in phase '%s': %s"):format(p.name, tostring(fired)))
      fired = false
    end

    if fired then
      if phase_i >= #phases then
        record(ctx.result)
        tape_row(p.name, {})
        pcall(joypad.set, {})
        next_rep()
        return
      end
      enter_phase(phase_i + 1)
    else
      ctx.phase_tick = ctx.phase_tick + 1
      -- A phase that never fires is the failure this reports BY NAME, with the
      -- gate's current value. "phase close_distance timed out after 300 ticks;
      -- |dx| was 84, needed <= 36" is the message that saves the next session;
      -- "TIMEOUT" is the one that costs it.
      if ctx.phase_tick > p.timeout then
        local gv
        if p.gate_value then
          local okv, v = pcall(p.gate_value, ctx)
          gv = okv and tostring(v) or nil
        end
        log(Timeline.timeout_line(p.name, p.timeout, p.gate.desc, gv))
        local row = ctx.result
        row.timed_out = true
        row.phase = p.name
        row.gate_value = gv
        record(row)
        tape_row(p.name, {})
        pcall(joypad.set, {})
        next_rep()
        return
      end
    end

    -- 4. write inputs, then age the observations
    tape_row(p.name, set)
    pcall(joypad.set, set)
    ctx.prev = ctx.cur
  end)

  return run
end

return Timeline
