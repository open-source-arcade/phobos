--[[
  THE MACRO ORACLE: which input on frame N would have changed the outcome.

  A recorded macro is a fixed input plan. `spec.rollout` re-simulates from the
  current anchor under an input plan we choose and restores the machine
  afterwards, and "given identical input a re-simulation is bit-exact"
  (fbneo-rr/src/burner/spec/spec_rollout.h). Put those together and a
  counterfactual becomes answerable EXACTLY rather than plausibly: replay the
  take, replay it again with row N changed, and the first step whose watched
  memory disagrees is the answer. Not "it looked different" -- a step index.

  THIS MODULE IS THE PURE HALF and owns no emulator state. The macro document
  and the rollout results are passed IN, so every decision below -- what the
  plan contains, what a variant changes, where two runs first disagree -- is
  specced offline in scripts/tests/macro_oracle_spec.lua with no game running.
  The live half is scripts/probes/macro/verify_macro_oracle.lua.

    lua scripts/tests/run.lua

  PASS: the whole suite green, including 32 `oracle:` cases. A wrong result is
  recognisable: every case names the specific way a plausible implementation
  goes wrong, so a failure line reads as the defect, not as "assert failed".

  ---------------------------------------------------------------------------
  THE ROW SHAPE, READ OUT OF THE BINDING RATHER THAN REMEMBERED.

  `macro.get_row(i)` is 0-BASED and returns nil past the end. pushRow()
  (fbneo-rr/src/burner/lua/lua_macro.cpp:288) emits exactly:

      { p1 = { dir = <numpad 1..9, 5 = neutral>,
               buttons = { LP, MP, HP, LK, MK, HK },   -- 6 booleans, in order
               open = <bool> },
        p2 = { ... },
        drawn = <bool> }

  `macro.set_row(i, t)` and `spec.rollout{inputs = {...}}` both parse it with
  readRow() (:315), whose defaults for missing fields are dir = 5, buttons all
  false, open = false, drawn = true. MacroOracle.normalize reproduces those
  defaults exactly, so a partial row means here what it means there.

  ---------------------------------------------------------------------------
  THREE THINGS THE C++ DOES THAT WILL SILENTLY RUIN A COUNTERFACTUAL.
  All three were read out of the source while building this; each one produces
  a run that completes, reports numbers, and is not the experiment you asked
  for. [ROM/source, fbneo-rr @ 2026-08-06]

  1. A PLAN SHORTER THAN `steps` DOES NOT MEAN NEUTRAL -- IT MEANS UNCONTROLLED.
     lua_spec.cpp's stageCb is `if ((size_t)step < c->rows.size()) MacroInject`
     -- past the end of `inputs` NOTHING is staged, so live input applies for
     the rest of the rollout. The tail of a short plan is therefore whatever
     the pad happened to be doing, which is not reproducible and destroys the
     bit-exactness the whole feature rests on. So MacroOracle.plan ALWAYS
     returns exactly `steps` rows, padding with explicit neutral, and reports
     how many it padded.

  2. AN OPEN ROW IS SKIPPED AT INJECT TIME, PER PLAYER. injectRow()
     (macro_data.cpp): "an OPEN row is the same decision made per row: the
     macro declines to answer here, so whatever is live flows through". A take
     recorded with an open region -- which is the normal shape for a scenario --
     replayed through a rollout takes LIVE input across that region. Same
     failure as (1), and harder to see because the plan looks full. So plan()
     closes open slots by default and reports the count; `close_open = false`
     is available for a caller who genuinely wants the pass-through.

  3. A PLAYER THE MACRO DOES NOT DRIVE IS NOT INJECTED AT ALL. injectRow():
     `if (!s_drives[p]) continue;`. `macro.drives(p)` defaults true but is set
     from what was actually touched when a recording stops (macro_data.cpp:498),
     so after a P1-only take, a variant that presses P2 buttons presses NOTHING
     and the run reports "no divergence" -- a real-sounding, completely wrong
     finding, and exactly the shape of the `hp P2` failure in CLAUDE.md. This
     module cannot see that flag; the live probe MUST gate on it, and
     verify_macro_oracle.lua does.

  ---------------------------------------------------------------------------
  DESIGN DECISION 1 -- A MACRO LONGER THAN THE STEP BUDGET IS TRUNCATED, AND
  SAYS SO.

  Not an error, because "roll out the first 120 rows of a 900-row take" is the
  ordinary case: SPEC_ROLLOUT_MAX_STEPS is 200 and takes are longer than that.
  Not silent either, because lua_spec.cpp ALREADY truncates silently
  (`for (i = 1; i <= n && i <= steps; i++)`) -- handing it the whole document
  would work, discard the tail, and leave no record that it did. `truncated`
  counts the document rows the budget left out, so a caller asking about a row
  past the horizon can refuse instead of measuring the wrong thing.

  What IS an error is a VARIANT outside the window (MacroOracle.variant). A
  variant whose step is out of range changes nothing, so the run compares a
  plan against itself and reports "equal" -- the counterfactual was never
  performed. That is a bug at the call site, not data, so it raises.

  DESIGN DECISION 2 -- A VARIANT THAT CHANGES NOTHING IS A VALID CONTROL, NOT
  AN ERROR.

  This is deliberate and it is the one that catches more. The identity variant
  is the null hypothesis this feature needs: run the plan, run a variant that
  changed nothing, and require the verdict to be `equal`. If THAT comes back
  divergent, the rollout is not deterministic, or the anchor moved, or the
  watch set is reading something that is not state -- and every real verdict
  taken in that session is worthless. Making it an error would delete the only
  check that can detect it, in exchange for catching a typo.

  It is still observable rather than silent: `plan.variant.changed` is false,
  so a caller who MEANT to change something asserts on it and gets the
  non-vacuity gate too. Both readings are available; neither is the default
  behaviour of doing nothing.
]]

local MacroOracle = {}

-- The order pushRow writes them in. Named here so nothing downstream indexes a
-- button by a number it remembered.
MacroOracle.BUTTONS = { "LP", "MP", "HP", "LK", "MK", "HK" }

MacroOracle.PLAYERS = { "p1", "p2" }

-- ------------------------------------------------------------------- rows --

-- One player's half of a row, in explicit form. `nil` in means readRow's
-- defaults: centred, nothing pressed, closed.
local function normalize_side(s)
  s = s or {}
  local buttons = {}
  for i = 1, 6 do buttons[i] = (s.buttons and s.buttons[i]) and true or false end
  return {
    dir     = s.dir or 5,
    buttons = buttons,
    -- OPEN DEFAULTS TO FALSE, matching readRow. It is spelled out rather than
    -- omitted because an omitted `open` and an explicit `open = false` mean
    -- the same thing to the C++ and very different things to a reader.
    open    = s.open and true or false,
  }
end

-- A row in full explicit form, with readRow's defaults applied. Total: given
-- any table (or nil) it returns a row that says exactly what it means.
function MacroOracle.normalize(row)
  row = row or {}
  return {
    p1    = normalize_side(row.p1),
    p2    = normalize_side(row.p2),
    -- readRow leaves `drawn` true when the field is absent, so absence here
    -- must mean true as well -- not false, which is what a `and true or false`
    -- on a nil would give.
    drawn = (row.drawn == nil) and true or (row.drawn and true or false),
  }
end

-- A row that presses nothing, for both players, and answers for both.
function MacroOracle.neutral_row()
  return MacroOracle.normalize(nil)
end

-- A deep copy. `variant` copies EVERY row rather than sharing the untouched
-- ones: sharing would be cheaper and would make the baseline plan mutable
-- through the variant's row tables, which is precisely the property the spec
-- exists to guarantee is absent.
function MacroOracle.copy_row(row)
  return MacroOracle.normalize(row)
end

-- Do two rows describe the same input? Normalizes first, so a partial row and
-- its explicit equivalent compare equal -- they inject identically, and a
-- "changed" flag that disagreed with the machine would be worse than none.
function MacroOracle.rows_equal(a, b)
  a, b = MacroOracle.normalize(a), MacroOracle.normalize(b)
  if a.drawn ~= b.drawn then return false end
  for _, p in ipairs(MacroOracle.PLAYERS) do
    local x, y = a[p], b[p]
    if x.dir ~= y.dir or x.open ~= y.open then return false end
    for i = 1, 6 do
      if x.buttons[i] ~= y.buttons[i] then return false end
    end
  end
  return true
end

-- ------------------------------------------------------------------ plans --

-- Build a rollout input plan from a macro document.
--
--   doc  = { get_row = function(i) -> row | nil,    -- 0-BASED, macro.get_row
--            row_count = function() -> n }          -- optional
--   opts = { steps = <1..spec.max_steps()>,         -- required
--            from = <0-based first row, default 0>,
--            close_open = <default true; see header note 2> }
--
-- Returns a plan:
--   { rows      = { [1..steps] },   -- ALWAYS exactly `steps`; see header (1)
--     steps, from,
--     taken     = rows that came from the document,
--     padded    = neutral rows appended past the document's end,
--     truncated = document rows the budget left out,
--     closed    = open player-slots that were closed }
--
-- `taken` is the non-vacuity number. taken == 0 means the plan is entirely
-- padding: the rollout would run, restore, and report a future that no
-- recording contributed to. A caller must gate on it.
function MacroOracle.plan(doc, opts)
  opts = opts or {}
  local steps = opts.steps
  if type(steps) ~= "number" or steps < 1 or steps % 1 ~= 0 then
    error("MacroOracle.plan: steps must be a positive integer (got "
          .. tostring(steps) .. ")", 2)
  end
  if type(doc) ~= "table" or type(doc.get_row) ~= "function" then
    error("MacroOracle.plan: doc must supply get_row(index)", 2)
  end

  local from = opts.from or 0
  if type(from) ~= "number" or from < 0 or from % 1 ~= 0 then
    error("MacroOracle.plan: from must be a non-negative integer (got "
          .. tostring(from) .. ")", 2)
  end
  local close_open = opts.close_open ~= false

  local rows, taken, padded, closed = {}, 0, 0, 0
  for s = 1, steps do
    local src = doc.get_row(from + s - 1)
    if src == nil then
      rows[s] = MacroOracle.neutral_row()
      padded = padded + 1
    else
      local row = MacroOracle.normalize(src)
      if close_open then
        for _, p in ipairs(MacroOracle.PLAYERS) do
          if row[p].open then row[p].open = false; closed = closed + 1 end
        end
      end
      rows[s] = row
      taken = taken + 1
    end
  end

  -- How much of the document the budget did not reach. Only knowable when the
  -- document says how long it is; nil rather than 0 when it does not, because
  -- "no rows were dropped" and "cannot tell" are different answers and one of
  -- them should not read as reassurance.
  local truncated = nil
  if type(doc.row_count) == "function" then
    local n = doc.row_count() or 0
    local reachable = n - from
    if reachable < 0 then reachable = 0 end
    truncated = reachable > steps and (reachable - steps) or 0
  end

  return {
    rows = rows, steps = steps, from = from,
    taken = taken, padded = padded, truncated = truncated, closed = closed,
  }
end

-- Which plan STEP holds macro row `row_index`, or nil if that row is outside
-- the plan's window.
--
-- THE PLAN IS 1-BASED AND THE MACRO IS 0-BASED, and that conversion lives here
-- once rather than at every call site. `spec.rollout`'s `inputs` is a Lua array
-- indexed 1..steps; `macro.get_row` is indexed 0..count-1. Getting this
-- backwards produces a variant one row away from where it was meant, which
-- still runs and still reports a divergence.
function MacroOracle.step_of(plan, row_index)
  if type(plan) ~= "table" or type(row_index) ~= "number" then return nil end
  local step = row_index - plan.from + 1
  if step < 1 or step > plan.steps then return nil end
  return step
end

-- Apply a candidate variant to a plan, NON-DESTRUCTIVELY.
--
-- Returns a NEW plan whose `rows` is a fresh array of fresh rows; `base` is
-- untouched, including its row tables. Both can then be run, and the baseline
-- can be run again as a control.
--
-- `step` is a PLAN step (1-based). Use MacroOracle.step_of to convert from a
-- macro row index. Out of range raises -- see DESIGN DECISION 1: a variant
-- outside the window changes nothing, so the comparison would be a plan
-- against itself reporting a confident "equal" for an experiment that was
-- never performed.
function MacroOracle.variant(base, step, row)
  if type(base) ~= "table" or type(base.rows) ~= "table" then
    error("MacroOracle.variant: base must be a plan from MacroOracle.plan", 2)
  end
  if type(step) ~= "number" or step % 1 ~= 0 or step < 1 or step > base.steps then
    error(("MacroOracle.variant: step %s is outside the plan's 1..%d window; "
           .. "a variant there changes nothing and the comparison would report "
           .. "'equal' for an experiment that never ran")
          :format(tostring(step), base.steps), 2)
  end

  local rows = {}
  for i = 1, base.steps do rows[i] = MacroOracle.copy_row(base.rows[i]) end

  local before = MacroOracle.copy_row(base.rows[step])
  local after  = MacroOracle.normalize(row)
  rows[step] = after

  local out = {
    rows = rows, steps = base.steps, from = base.from,
    taken = base.taken, padded = base.padded,
    truncated = base.truncated, closed = base.closed,
    variant = {
      step = step,
      row_index = base.from + step - 1,
      before = before,
      after = MacroOracle.copy_row(after),
      -- FALSE IS LEGAL. See DESIGN DECISION 2 in the header: the identity
      -- variant is the control that detects a non-deterministic rollout.
      changed = not MacroOracle.rows_equal(before, after),
    },
  }
  return out
end

-- ------------------------------------------------------------ comparison --

-- The watched addresses, as spec.rollout wants them, plus the names to report
-- divergences under.
--
--   spec = { { key = "sub", addr = ..., size = 1 }, ... }
--
-- Returns (arg, names). Order is the contract: spec.rollout returns each step
-- as an array in watch order, so names[w] must line up with arg[w] or every
-- divergence is reported under the wrong address.
--
-- scripts/dev/scenario.lua has a private fixed version of this for its own
-- eight-address set; this is the general form, for a caller choosing its own.
function MacroOracle.watch(spec)
  local arg, names = {}, {}
  for i, s in ipairs(spec or {}) do
    arg[i] = { addr = s.addr, size = s.size or 1 }
    names[i] = s.key or ("w" .. i)
  end
  return arg, names
end

local function rows_of(result)
  if type(result) ~= "table" then return nil end
  if type(result.rows) == "table" then return result.rows end
  -- A bare array of steps is accepted so a spec can compare literals without
  -- wrapping them in a fake rollout result.
  if type(result[1]) == "table" then return result end
  return nil
end

-- WHERE DO TWO ROLLOUTS FIRST DISAGREE?
--
--   a, b = spec.rollout results (or bare arrays of per-step watch arrays)
--   opts = { names = <from MacroOracle.watch> }
--
-- Returns a VERDICT, structured rather than printed:
--
--   { ok, reason,          -- was the comparison structurally possible at all
--     equal,               -- nil unless ok
--     steps, watches,
--     first = { step, watch, name, a, b } | nil,
--     per_watch = { [w] = { step, name, a, b } | nil },   -- first per address
--     differing_steps }
--
-- `ok` IS THE GATE AND `equal` IS THE ANSWER, and conflating them is the
-- mistake this shape prevents. A comparison of zero steps, or of zero watched
-- addresses, or of two runs of different lengths, has no answer -- and the
-- convenient lie is `equal = true`, which is what a naive loop over an empty
-- list returns. That reads as "the input made no difference": a real-sounding
-- finding produced by comparing nothing. So those cases come back ok = false
-- with a reason, and `equal` is nil rather than either boolean.
--
-- Different STEP COUNTS are refused rather than compared on the common prefix.
-- The claim this module makes is bit-exactness; "they first differ at step 41"
-- computed from a 60-step run and a 40-step run is fabricated, because step 41
-- of the shorter run does not exist.
function MacroOracle.diverge(a, b, opts)
  opts = opts or {}
  local names = opts.names or {}

  local ra, rb = rows_of(a), rows_of(b)
  local function bad(reason)
    return { ok = false, reason = reason, equal = nil,
             steps = 0, watches = 0, per_watch = {}, differing_steps = 0 }
  end

  if not ra then return bad("the baseline result has no rows") end
  if not rb then return bad("the variant result has no rows") end
  if #ra ~= #rb then
    return bad(("step count differs (%d vs %d) -- these are not two runs of "
                .. "the same experiment"):format(#ra, #rb))
  end
  if #ra == 0 then
    return bad("zero steps compared -- there is no answer here, and 'equal' "
               .. "would be one invented by an empty loop")
  end

  local watches = #(ra[1] or {})
  if watches == 0 then
    return bad("zero watched addresses -- every step would agree by having "
               .. "nothing to disagree about")
  end

  -- A ragged step is a defect in the caller's watch set, not a divergence.
  for s = 1, #ra do
    if #(ra[s] or {}) ~= watches or #(rb[s] or {}) ~= watches then
      return bad(("watch count is ragged at step %d (%d / %d, expected %d)")
                 :format(s, #(ra[s] or {}), #(rb[s] or {}), watches))
    end
  end

  local first, per_watch, differing = nil, {}, 0
  for s = 1, #ra do
    local any = false
    for w = 1, watches do
      local va, vb = ra[s][w], rb[s][w]
      if va ~= vb then
        any = true
        local hit = { step = s, watch = w, name = names[w], a = va, b = vb }
        if not per_watch[w] then per_watch[w] = hit end
        if not first then first = hit end
      end
    end
    if any then differing = differing + 1 end
  end

  return {
    ok = true, reason = nil,
    equal = (first == nil),
    steps = #ra, watches = watches,
    first = first, per_watch = per_watch,
    differing_steps = differing,
  }
end

-- A verdict as one line, for a log. Pure and specced, for the same reason
-- PhaseStrip.advantage_text is: a formatting bug found offline costs nothing,
-- and one found in a log is found by someone who then has to rerun the game.
function MacroOracle.describe(v)
  if type(v) ~= "table" then return "UNCOMPARABLE: no verdict" end
  if not v.ok then
    return "UNCOMPARABLE: " .. tostring(v.reason)
  end
  if v.equal then
    return ("EQUAL over %d step(s) x %d watch(es) -- the variant changed nothing "
            .. "that was watched"):format(v.steps, v.watches)
  end
  local f = v.first
  return ("DIVERGE at step %d, watch %d (%s): %s -> %s | %d of %d step(s) differ")
         :format(f.step, f.watch, tostring(f.name), tostring(f.a), tostring(f.b),
                 v.differing_steps, v.steps)
end

return MacroOracle
