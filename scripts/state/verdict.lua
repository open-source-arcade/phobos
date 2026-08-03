--[[
  Was the input on time?

  This is what the whole wakeup chain was decoded for. The model says which tick
  the defender becomes actionable; a scenario leaves that region OPEN so a human
  plays it; this compares the two and says "reversal 3 ticks early".

  IN TICKS, NOT FRAMES, and that is not a detail. Above game_speed 0 an emulated
  frame is one or two logic ticks, so a verdict counted in frames would be a
  different answer at a different speed -- and would flatter the player at
  turbo, where two ticks can hide inside one frame.

  WHAT IT REFUSES TO SAY. If the model withheld its actionable figure, there is
  no verdict: rule 2, and a "0 ticks early" against an unknown boundary is the
  worst possible answer because it looks like a pass. If no input arrived, that
  is reported as its own outcome rather than as an infinitely late one.

  IT DOES NOT CLAIM AN EARLY INPUT IS WASTED. Reversals have input buffers, and
  this project has not decoded VSAV's. So "3 ticks early" is a measurement, and
  whether the move still came out is a separate observation the caller has --
  `landed` carries it when known. Saying "too early, it won't come out" without
  the buffer would be a confident guess about the thing the player most wants to
  know.
]]

--[[
  WHO FILLS AN OPEN REGION -- the four policies, one interface.

  An open row is one the macro declines to answer for. Something has to, and the
  architecture is that "something" is a policy: given the row index and the
  recorded row, it either writes input for that frame or does nothing.

  All four are implemented in scripts/state/fill-policy.lua.

    live human    NOTHING TO DO. injectRow builds the block from live inputs
                  and skips open players, so live input already flows. The
                  policy DECLINES, which is not the same as writing neutral.
    dummy         holds a direction and taps, which is what makes a character
                  tech-roll. NOT a wrapper around scripts/trainers/rolling.lua:
                  that drives the roll by writing ROLL_DIRECTION in RAM and
                  never presses anything, so it bypasses the input region
                  entirely -- the region would look filled while no input ever
                  went through it.
    second take   fill from another macro's rows at the same index -- the
                  "replay my good attempt against my bad one" case.
    neutral       write nothing pressed, so the region is a hole rather than a
                  handover. Measured: identical to nobody pressing at all, and
                  it OVERRIDES a human who is pressing.

  OBSERVABLE IS THE REQUIREMENT, not a nicety: the viewer has to be able to say
  which region was open and what filled it, per repetition, or a run cannot be
  read afterwards. So a policy is named, and the name travels with the verdict
  rather than being implied by whatever was configured at the time.
]]

local Verdict = {}

Verdict.POLICY = {
  live    = "live",       -- decline; the pass-through injectRow already does
  dummy   = "dummy",      -- hold a direction and tap, to tech-roll
  take    = "take",       -- fill from a second recorded macro
  neutral = "neutral",    -- nothing pressed, overriding whoever is
}

Verdict.OUTCOME = {
  exact   = "exact",     -- the first actionable tick
  early   = "early",     -- pressed before being free
  late    = "late",      -- pressed after being free
  none    = "none",      -- nothing was pressed in the window
  unknown = "unknown",   -- the model would not say when actionable was
}

-- actionable_tick : the tick the defender becomes free, in the same clock as
--                   input_tick. nil when the model withheld it.
-- input_tick      : the tick the input arrived. nil when none did.
-- opts.landed     : true/false if the caller observed whether the move came
--                   out. Optional -- omitted means not observed, which is
--                   different from observed-false.
function Verdict.judge(actionable_tick, input_tick, opts)
  opts = opts or {}

  -- THE POLICY TRAVELS ON EVERY VERDICT, including these two.
  --
  -- It was dropped on both early returns, which is precisely backwards: "nothing
  -- was pressed" matters MORE when a policy was supposed to be pressing, and an
  -- unattributed "no verdict" cannot be told apart from a human who did nothing.
  if type(actionable_tick) ~= "number" then
    return { outcome = Verdict.OUTCOME.unknown, delta = nil, policy = opts.policy,
             text = "no verdict: the model would not say when actionable was" }
  end
  if type(input_tick) ~= "number" then
    return { outcome = Verdict.OUTCOME.none, delta = nil, policy = opts.policy,
             text = "nothing was pressed" }
  end

  local delta = input_tick - actionable_tick
  local out, text

  if delta == 0 then
    out  = Verdict.OUTCOME.exact
    text = "on the first actionable tick"
  elseif delta < 0 then
    out  = Verdict.OUTCOME.early
    text = ("%d tick%s early"):format(-delta, -delta == 1 and "" or "s")
  else
    out  = Verdict.OUTCOME.late
    text = ("%d tick%s late"):format(delta, delta == 1 and "" or "s")
  end

  -- Only when the caller actually observed it. `landed == nil` means nobody
  -- looked, and reporting that as "it did not come out" would invent an
  -- observation.
  if opts.landed == true then
    text = text .. ", and it came out"
  elseif opts.landed == false then
    text = text .. ", and it did not come out"
  end

  return { outcome = out, delta = delta, text = text,
           policy = opts.policy }
end

-- The first tick in `rows` at or after `from` where the player pressed anything
-- they were not already holding. Returns nil when nothing new was pressed.
--
-- EDGE, NOT LEVEL. A player holding a button from before the window would
-- otherwise register on its first tick and score a perfect reversal for having
-- mashed early -- which is exactly the habit a trainer exists to expose.
--
-- `rows` is a list of { tick = n, buttons = { bool x6 } } oldest first.
function Verdict.first_press(rows, from)
  if type(rows) ~= "table" then return nil end
  local held = nil
  for _, r in ipairs(rows) do
    local b = r.buttons or {}
    if held ~= nil and (from == nil or r.tick >= from) then
      for i = 1, 6 do
        if b[i] and not held[i] then return r.tick end
      end
    end
    held = {}
    for i = 1, 6 do held[i] = b[i] and true or false end
  end
  return nil
end

return Verdict
