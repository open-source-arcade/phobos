--[[
  BINDING CONTRACTS -- what a candidate address has to DO to be believed.

  The problem this exists for. Everything in this stack is pinned to VSAV
  through addresses somebody wrote down. To run any of it on another FBNeo
  game you need that game's addresses, and for a game nobody has hand-mapped
  you do not have them. Hand-mapping is also not obviously trustworthy: this
  repo already cross-checked its map against peon2's fbneo-training-mode
  (which ships per-game modules for 86 games) and found two DISAGREEMENTS
  that are still unresolved -- P1_BASE+0x120 called "facing direction" by
  peon2 and +0x144/0x145 called "hitstun", where this codebase's RE says
  0x144/0x145 are COMBO_HITS_RECEIVED. Two hand-mappings of the same bytes,
  contradictory semantics, both shipped. See MemoryMap.Unconfirmed.

  So a binding is not "an address someone wrote down". A binding is a CLAIM,
  and this module holds the experiments that can REFUSE one.

  THE SHAPE. A contract is a pure function from a series of observations to a
  verdict. It takes no emulator, reads no memory, and knows no game. The live
  probe collects samples; this judges them. That split is deliberate and it is
  the repo's standing lesson (cf. PhaseStrip.advantage_text): a judge that can
  only run on a live rig cannot be made to fail on demand, and a check that has
  never failed is indistinguishable from a check that cannot.

  WHAT A CONTRACT MUST NOT BE. A test that accepts everything is worse than no
  test, because it launders a guess into a "verified" row. Every contract here
  states, in its own comment, what it REFUSES -- and each has a spec case that
  feeds it a plausible wrong answer and requires a rejection.
  -> scripts/tests/binding_contract_spec.lua

  WHAT A CONTRACT CANNOT DO, and this is the honest limit. These contracts
  identify an EQUIVALENCE CLASS -- every address whose behaviour fits. They do
  not single out "the" address, because two locations that behave identically
  are, to a behavioural test, the same thing. `step_counter` accepts VSAV's
  LOGICAL_FRAME_COUNTER and it will equally accept any other byte that happens
  to advance once per frame. Narrowing within the class needs a second,
  game-specific discriminator or a human. Reporting class SIZE is therefore
  part of the result, not a footnote: a class of 3 is a finding, a class of
  300 means the contract is too weak to be used for discovery on this game.
]]

local Contract = {}

-- ---------------------------------------------------------------------
-- helpers
-- ---------------------------------------------------------------------

local function modulus(width)
  -- width in BYTES. A byte counter wrapping 0xFF -> 0x00 must read as +1,
  -- not -255, or every wrap looks like an exception and a real counter is
  -- rejected once every 256 samples.
  return 2 ^ (8 * (width or 1))
end

local function deltas(samples, width)
  local m = modulus(width)
  local out = {}
  for i = 2, #samples do
    out[#out + 1] = (samples[i] - samples[i - 1]) % m
  end
  return out
end

local function histogram(list)
  local h, distinct = {}, 0
  for _, v in ipairs(list) do
    if h[v] == nil then h[v] = 0; distinct = distinct + 1 end
    h[v] = h[v] + 1
  end
  return h, distinct
end

local function dominant(h)
  local best, bestn = nil, -1
  for v, n in pairs(h) do
    -- ties broken by the smaller value so the result is deterministic;
    -- a nondeterministic verdict makes two identical runs disagree, which
    -- is the cheapest bug this repo knows how to catch and it would be a
    -- shame to introduce one here.
    if n > bestn or (n == bestn and v < best) then best, bestn = v, n end
  end
  return best, bestn
end

-- Sort a histogram into a stable printable list, commonest first.
function Contract.histogram_text(h, limit)
  local rows = {}
  for v, n in pairs(h) do rows[#rows + 1] = { v = v, n = n } end
  table.sort(rows, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.v < b.v
  end)
  local parts = {}
  for i = 1, math.min(#rows, limit or 6) do
    parts[#parts + 1] = string.format("%dx%d", rows[i].n, rows[i].v)
  end
  if #rows > (limit or 6) then parts[#parts + 1] = string.format("(+%d more)", #rows - (limit or 6)) end
  return table.concat(parts, " ")
end

-- ---------------------------------------------------------------------
-- CONTRACT: step_counter
-- ---------------------------------------------------------------------
--[[
  CLAIM  "this location is a counter driven by the machine's step"
  WHERE  samples[i] is the value read once per emulator frame, in order.

  ACCEPTS  a location whose successive differences are ALL the same non-zero
           value d, modulo its width. Reports d as the rate.

  REFUSES, each with its own reason so a rejection is diagnosable:

    constant      d == 0 throughout. Most of RAM. Says nothing, so it must
                  not be allowed to say "yes" by never disagreeing.

    erratic       more than one distinct delta. THIS IS THE IMPORTANT ONE.
                  A byte that increments on most frames and stalls on a few
                  is the single most plausible wrong answer -- it looks
                  right in a short capture and drifts in a long one. One
                  exception in a thousand samples is a rejection here, not
                  a rounding error, because a clock that skips is not a
                  clock. The exception count is reported so the caller can
                  see HOW near-miss it was.

    too_fast      a single delta larger than max_rate. Bounded because at
                  large d "constant difference" stops being evidence of
                  counting: with a byte, d=128 is satisfied by a value that
                  merely alternates between two numbers.

    insufficient  fewer than min_samples. A short capture accepts far too
                  much -- 3 samples of almost anything look monotone. This
                  is the non-vacuity guard, and it returns a REJECTION
                  rather than an accept-with-caveat so it can never be read
                  as a pass.

  NOTE ON expect_rate. Passing it turns the contract from "is this a counter"
  into "is this a counter at THIS rate", which is what separates a game's
  logic-tick counter from its drawn-frame counter when the two run at
  different ratios. Without it, both are accepted -- correctly, since both
  ARE step counters.
]]
function Contract.step_counter(opts)
  local samples = opts.samples or {}
  local width = opts.width or 1
  local min_samples = opts.min_samples or 32
  local max_rate = opts.max_rate or 8

  local r = {
    contract = "step_counter",
    n = #samples,
    width = width,
    min_samples = min_samples,
  }

  if #samples < min_samples then
    r.ok = false
    r.reason = "insufficient"
    r.detail = string.format("%d samples, need %d", #samples, min_samples)
    return r
  end

  local d = deltas(samples, width)

  -- N samples yield N-1 deltas, so a 1-sample capture yields none and there
  -- is nothing to judge. Caught by the spec, which crashed here on a nil
  -- dominant delta: with min_samples set to 1 the guard above lets a single
  -- sample through. Refuse it as insufficient -- a step counter cannot be
  -- established from one observation, and returning "constant" would have
  -- been a wrong reason for a right answer.
  if #d == 0 then
    r.ok = false
    r.reason = "insufficient"
    r.detail = "1 sample yields no deltas; a step needs at least two"
    return r
  end

  local h, distinct = histogram(d)
  local dom, domn = dominant(h)

  r.distinct_deltas = distinct
  r.histogram = h
  r.rate = dom
  r.exceptions = #d - domn

  if distinct > 1 then
    r.ok = false
    r.reason = "erratic"
    r.detail = string.format("%d distinct deltas over %d steps, %d exception(s) to the dominant %d [%s]",
      distinct, #d, r.exceptions, dom, Contract.histogram_text(h))
    return r
  end

  if dom == 0 then
    r.ok = false
    r.reason = "constant"
    r.detail = string.format("never changed over %d steps", #d)
    return r
  end

  if dom > max_rate then
    r.ok = false
    r.reason = "too_fast"
    r.detail = string.format("delta %d exceeds max_rate %d", dom, max_rate)
    return r
  end

  if opts.expect_rate and dom ~= opts.expect_rate then
    r.ok = false
    r.reason = "wrong_rate"
    r.detail = string.format("advances %d per step, expected %d", dom, opts.expect_rate)
    return r
  end

  r.ok = true
  r.reason = "accept"
  r.detail = string.format("+%d per step, %d steps, 0 exceptions", dom, #d)
  return r
end

-- ---------------------------------------------------------------------
-- The registry
-- ---------------------------------------------------------------------
--[[
  A capability name maps to the contract that can refuse it. `proven` records
  whether the contract has actually been run end to end against live RAM and
  shown to both accept a true binding and reject a false one -- because a
  contract that has only ever been reasoned about is a design, not a test,
  and the difference must be visible from here rather than inferred from a
  doc. Only `frame_counter` is proven today; see the probe named beside it.
]]
Contract.CAPABILITIES = {
  frame_counter = {
    contract = "step_counter",
    judge = Contract.step_counter,
    describes = "a value that advances by a fixed non-zero amount every emulator frame and never skips",
    defaults = { width = 1, min_samples = 120, max_rate = 8 },
    proven = true,
    probe = "scripts/probes/engine/investigate_clock_binding.lua",
  },
}

function Contract.judge(capability, opts)
  local cap = Contract.CAPABILITIES[capability]
  if not cap then
    return { ok = false, reason = "unknown_capability", detail = tostring(capability) }
  end
  local merged = {}
  for k, v in pairs(cap.defaults or {}) do merged[k] = v end
  for k, v in pairs(opts or {}) do merged[k] = v end
  local r = cap.judge(merged)
  r.capability = capability
  return r
end

return Contract
