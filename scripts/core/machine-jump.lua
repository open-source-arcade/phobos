--[[
  THE MACHINE JUMPED, AND HERE IS WHAT THAT COSTS.

  Two things move the emulated machine out from under everything watching it,
  and until this module existed only one of them told anybody:

    * a savestate FILE load, which runs scripts/hooks/savestate.lua's
      registerLoad and resets thirteen things;
    * a rewind SEEK -- `rewind.seek` (src/burner/lua/lua_rewind.cpp) fires no
      callback of any kind, so a scrub does the same violence to the frame
      counter and announces it to nobody.

  The scrub-click work hit this in ONE consumer and fixed it there:
  scripts/state/scrub-live.lua told scripts/state/phase-feed.lua via
  `expect_seek`, because one `rewind.seek` moves BOTH seats' timelines and the
  un-announced seat read the jump as a load and wiped its history -- half the
  tape blanked on every scrub. That is one consumer of about ten.

      lua scripts/tests/run.lua

  PASS: the whole suite green, including the `machine-jump:` cases. Four of them
  are named THE CHECK CAN FAIL and assert the wrong rule is caught.

  ---------------------------------------------------------------------------
  WHY NOT JUST FIRE `savestate.registerload` ON A SEEK.

  Because that function does two unrelated jobs at once, and only one of them
  belongs to a scrub. Read its body: `globals.ui.show_menu = false`,
  `enable_both_players()`, a config reload, a macro slot reload. Those are
  "A FOREIGN STATE ARRIVED" semantics -- somebody else's session landed on this
  machine and our settings, our input ownership and our menu are no longer
  authoritative. A scrub is "THE TIMELINE BROKE": the same invalidation of
  anything keyed by the frame counter, and none of the consequences. Reusing
  registerload wholesale would close the user's menu every time they dragged
  the scrub ribbon.

  ---------------------------------------------------------------------------
  THE SHAPE: THREE FACTS, NOT A REASON STRING.

  The obvious design is one callback carrying a reason, and every consumer
  switching on it. That is wrong here for a reason this repo has paid for in
  other shapes: a switch statement in ten files means adding an eleventh reason
  SILENTLY skips whichever of the ten did not learn about it, and nothing goes
  red. The failure looks exactly like the feature working.

  So a jump does not carry a name for consumers to interpret. It carries THREE
  INDEPENDENT FACTS about what survived it, and a consumer subscribes to the
  fact it actually depends on:

    history_survives  The ticks already recorded still describe the road that
                      led to where the machine now is. TRUE for a rewind seek:
                      the landing frame is one this session played through, and
                      is the reason the user is looking at the tape at all.
                      FALSE for a savestate file load -- that history is
                      somebody else's timeline.

    anchors_survive   A stored "previous value", or a frame number remembered as
                      "when X last happened", still refers to the frame
                      immediately before this one. FALSE FOR EVERY JUMP,
                      including a seek: the input state after a seek is
                      unrelated to the one before it, so a dedup anchor that
                      survives suppresses the first genuine input after the jump
                      as "unchanged". savestate.lua's own comment says exactly
                      this, about a load; the seek case is identical and nobody
                      had said so.

    session_survives  Configuration, input ownership, menu state and per-slot
                      script state are still ours. TRUE for a seek -- the seek
                      moved a playhead, it did not import a session. FALSE for
                      a file load.

  A REASON MUST DECLARE ALL THREE BEFORE IT CAN BE ANNOUNCED. `announce` on an
  undeclared reason is an error, not a default: the fail-open version of this
  ("unknown reason, assume nothing broke") is a silent wrong answer, and the
  fail-closed version ("assume everything broke") blanks the tape without ever
  saying why. Declaring is one line and it is where the argument goes.

  ---------------------------------------------------------------------------
  ONE WRITER, AND WHY THE DISPATCH IS NOT A Reactive.Stream.

  scripts/core/reactive.lua already has a subscribe/emit bus, and it was read
  before this was written (CLAUDE.md gate 2). It is the wrong instrument here,
  for two properties that are correct for a data bus and wrong for an
  invalidation:

    * `emit` walks subscribers HIGH TO LOW, so the last registered runs first.
      Invalidation order is load-bearing -- savestate.lua resets
      snapshot-history and then reseeds the dummy state FROM it -- and an
      ordering that reads backwards from the registration order is a trap.
    * `emit` wraps every subscriber in `pcall` and routes the error to a
      handler. A swallowed invalidation is the exact failure this module
      exists to prevent: the consumer keeps a `prev` from a timeline that no
      longer exists and manufactures phantom edges, while everything reports
      success.

  So dispatch here is explicit: REGISTRATION ORDER, and every subscriber runs
  even if an earlier one raised -- then the collected errors are raised
  together at the end. One bad subscriber can neither skip the others nor hide.

  ---------------------------------------------------------------------------
  GAME-AGNOSTIC, DELIBERATELY. Nothing here knows about VSAV, about players, or
  about any address. `tools/game_coupling.py --check` holds that; a single
  `require` of a game module here would re-couple every consumer downstream.
]]

local MachineJump = {}

-- ---------------------------------------------------------------------
-- Reasons
-- ---------------------------------------------------------------------

MachineJump.FACTS = { "history_survives", "anchors_survive", "session_survives" }

local declared = {}

-- Declare what a kind of jump costs. Idempotent for an identical redeclaration
-- so two modules may each state the reason they produce; a DISAGREEING
-- redeclaration is an error, because the two callers would then be announcing
-- different things under one name and the consumers could not tell.
function MachineJump.declare(reason, facts, why)
  if type(reason) ~= "string" or reason == "" then
    error("machine-jump: a reason must be a non-empty string", 2)
  end
  if type(facts) ~= "table" then
    error(("machine-jump: %s must declare its facts"):format(reason), 2)
  end
  local norm = {}
  for _, f in ipairs(MachineJump.FACTS) do
    if type(facts[f]) ~= "boolean" then
      error(("machine-jump: %s must declare %s as a boolean -- an omitted "
             .. "fact is the silent default this module exists to refuse")
            :format(reason, f), 2)
    end
    norm[f] = facts[f]
  end
  local prev = declared[reason]
  if prev then
    for _, f in ipairs(MachineJump.FACTS) do
      if prev.facts[f] ~= norm[f] then
        error(("machine-jump: %s is already declared with %s = %s; two "
               .. "producers disagreeing under one reason is not resolvable "
               .. "by the consumers")
              :format(reason, f, tostring(prev.facts[f])), 2)
      end
    end
    return prev
  end
  declared[reason] = { reason = reason, facts = norm, why = why }
  return declared[reason]
end

function MachineJump.facts(reason)
  local d = declared[reason]
  return d and d.facts or nil
end

function MachineJump.reasons()
  local out = {}
  for r in pairs(declared) do out[#out + 1] = r end
  table.sort(out)
  return out
end

-- THE TWO THIS REPO ACTUALLY PRODUCES, declared here rather than at the call
-- sites so the difference between them is readable in one place. That
-- difference IS the finding: same invalidation, different consequences.
MachineJump.declare("savestate_load", {
  history_survives = false,   -- a foreign timeline arrived
  anchors_survive  = false,
  session_survives = false,   -- settings, input ownership and the menu are not ours
}, "a savestate FILE load: scripts/hooks/savestate.lua's registerLoad")

MachineJump.declare("rewind_seek", {
  history_survives = true,    -- the landing frame is one WE played through
  anchors_survive  = false,   -- the frame counter jumped; every `prev` is stale
  session_survives = true,    -- a playhead moved; no session was imported
}, "a rewind scrub: rewind.seek/seeknearest/step/seekoldest/seeknewest")

-- ---------------------------------------------------------------------
-- Subscribers
-- ---------------------------------------------------------------------

local subs = {}

--[[ Subscribe to ONE fact.

    MachineJump.subscribe{
      name    = "phase-feed history",     -- shows up in an error, so name it well
      fact    = "history_survives",
      on_lost = function(ev) ... end,     -- the fact is false for this jump
      on_kept = function(ev) ... end,     -- optional; the fact is true
    }

  `ev` is { reason, facts, frame, cframe } -- `frame` is whatever clock the
  producer counts in and `cframe` is the rewind ring's confirmed-frame number
  when the producer knows it. Both may be nil; a consumer that needs one must
  say so itself rather than assume.

  A SUBSCRIPTION WITH NEITHER HANDLER IS AN ERROR. A wired-up consumer that
  does nothing reads, in every log and every spec, exactly like a wired-up
  consumer that works.

  Returns an unsubscribe function.
]]
function MachineJump.subscribe(opts)
  if type(opts) ~= "table" then error("machine-jump: subscribe takes a table", 2) end
  local ok = false
  for _, f in ipairs(MachineJump.FACTS) do if opts.fact == f then ok = true end end
  if not ok then
    error(("machine-jump: %s is not a fact (%s)")
          :format(tostring(opts.fact), table.concat(MachineJump.FACTS, ", ")), 2)
  end
  if type(opts.on_lost) ~= "function" and type(opts.on_kept) ~= "function" then
    error(("machine-jump: subscription %q has no handler")
          :format(tostring(opts.name or "?")), 2)
  end
  local s = { name = opts.name or "?", fact = opts.fact,
              on_lost = opts.on_lost, on_kept = opts.on_kept,
              on_retract = opts.on_retract }
  subs[#subs + 1] = s
  return function()
    for i = #subs, 1, -1 do if subs[i] == s then table.remove(subs, i) end end
  end
end

-- What is listening, in dispatch order. For a probe's non-vacuity check: a
-- run where this is empty proves nothing about the seam.
function MachineJump.subscribers()
  local out = {}
  for i = 1, #subs do out[i] = { name = subs[i].name, fact = subs[i].fact } end
  return out
end

-- ---------------------------------------------------------------------
-- The announcement
-- ---------------------------------------------------------------------

MachineJump.last = nil          -- the most recent event, for a readout or a probe
MachineJump.count = 0

--[[ Announce a jump. Returns the event.

  SYNCHRONOUS AND COMPLETE BEFORE THIS RETURNS. The producer calls this at the
  moment the machine has moved and before anything else can read state; a
  deferred dispatch would let one tick run against stale anchors, which is the
  whole defect.
]]
function MachineJump.announce(ev)
  if type(ev) ~= "table" then error("machine-jump: announce takes a table", 2) end
  local d = declared[ev.reason]
  if not d then
    error(("machine-jump: %s is not a declared reason -- declare what it costs "
           .. "before announcing it (known: %s)")
          :format(tostring(ev.reason), table.concat(MachineJump.reasons(), ", ")), 2)
  end
  -- THE PRODUCER'S OWN FIELDS RIDE ALONG. `frame` and `cframe` are the two
  -- every producer sets, but a producer may carry whatever its consumers need
  -- -- a savestate load carries `slot`, which two of the policy's entries
  -- require and a scrub has no equivalent of. Copying rather than enumerating
  -- keeps this module from having to know what a slot is, which is the whole
  -- point of it being game- and producer-agnostic.
  local out = {}
  for k, v in pairs(ev) do out[k] = v end
  out.reason, out.facts, out.why = d.reason, d.facts, d.why
  MachineJump.last  = out
  MachineJump.count = MachineJump.count + 1

  -- EVERY SUBSCRIBER RUNS. See the header: a raise here that short-circuits
  -- the rest leaves the machine half-invalidated with no red line for the
  -- consumers that never got told.
  local errs = nil
  for i = 1, #subs do
    local s = subs[i]
    -- NOT `facts[fact] and on_kept or on_lost`. That idiom collapses when
    -- `on_kept` is nil -- `true and nil or on_lost` yields on_lost -- so every
    -- subscriber that only cares about LOSING a fact would run on the jump
    -- that KEEPS it. A scrub would have closed the user's menu, which is the
    -- exact bug this module was written to prevent, reintroduced one line
    -- below the paragraph explaining it. Caught by
    -- `a seek runs the anchor consumers and not the session ones`.
    local fn
    if out.facts[s.fact] then fn = s.on_kept else fn = s.on_lost end
    if fn then
      local ok, err = pcall(fn, out)
      if not ok then
        errs = errs or {}
        errs[#errs + 1] = ("%s (%s): %s"):format(s.name, s.fact, tostring(err))
      end
    end
  end
  if errs then
    error("machine-jump: " .. #errs .. " subscriber(s) failed on "
          .. out.reason .. " -- " .. table.concat(errs, " | "), 0)
  end
  return out
end

--[[ TAKE IT BACK -- for a producer that must announce BEFORE it acts.

  scripts/state/scrub-live.lua is that producer when the emulator-side hook is
  absent: it sets phase-feed's one-shot expectation and only then calls
  `rewind.seek`, because the expectation has to be in place before the tick the
  seek lands on. If the ring then refuses the frame, nothing moved and the
  expectation must not be left armed -- a stale one-shot suppresses the NEXT
  genuine backwards jump, which is a savestate load being read as a scrub.

  Only `on_retract` handlers run. A retract is not a jump: nothing to
  invalidate, only an announcement to undo. A subscriber with no `on_retract`
  is simply one whose work does not need undoing, which is most of them --
  resetting an anchor twice costs nothing.

  Returns the number of handlers that ran, so a caller can tell "retracted" from
  "nobody was listening".
]]
function MachineJump.retract(ev)
  local n = 0
  local errs = nil
  for i = 1, #subs do
    local s = subs[i]
    if s.on_retract then
      n = n + 1
      local ok, err = pcall(s.on_retract, ev or MachineJump.last)
      if not ok then
        errs = errs or {}
        errs[#errs + 1] = ("%s: %s"):format(s.name, tostring(err))
      end
    end
  end
  MachineJump.last = nil
  if errs then
    error("machine-jump: " .. #errs .. " subscriber(s) failed on retract -- "
          .. table.concat(errs, " | "), 0)
  end
  return n
end

-- ---------------------------------------------------------------------
-- The emulator-side producer
-- ---------------------------------------------------------------------

-- True once install_rewind_hook() has succeeded. THE POINT OF EXPOSING IT is
-- that it decides who announces a scrub: with the hook installed the emulator
-- is the single writer and every seek announces, however it was made; without
-- it, only the Lua caller that knows it seeked can say so, and
-- scripts/state/scrub-live.lua falls back to announcing for itself. Two
-- writers is the failure to avoid, so exactly one of those is ever active.
MachineJump.rewind_hooked = false

--[[ Install the emulator-side producer.

  `rewind.registerseek(fn)` fires fn(landed, requested, how) after any seek
  binding actually moves the machine -- seek / seeknearest / step / seekoldest /
  seeknewest. It deliberately does NOT fire for rewind.inspect or rewind.scan,
  which seek internally and then put everything back; see lua_rewind.cpp.

  CHAINS, because savestate.registerload's binding does (it returns the previous
  callback) and a second tool installing its own hook must not silently unseat
  this one.

  Returns true, or false plus why -- "this build predates the binding" is a real
  state and not an error: the fallback in scrub-live.lua covers it.
]]
function MachineJump.install_rewind_hook()
  if type(rewind) ~= "table" or type(rewind.registerseek) ~= "function" then
    return false, "rewind.registerseek is missing -- this build predates the binding"
  end
  if MachineJump.rewind_hooked then return true end
  local prev
  prev = rewind.registerseek(function(landed, requested, how)
    MachineJump.announce{ reason = "rewind_seek", cframe = landed,
                          requested = requested, how = how }
    if prev then prev(landed, requested, how) end
  end)
  MachineJump.rewind_hooked = true
  return true
end

-- One sentence, for a log line or a readout. Names the facts a reader would
-- otherwise have to look up, and says the counts a vacuous seam would have.
function MachineJump.describe(ev)
  ev = ev or MachineJump.last
  if not ev then return "no machine jump has been announced" end
  local kept, lost = {}, {}
  for _, f in ipairs(MachineJump.FACTS) do
    local t = ev.facts[f] and kept or lost
    t[#t + 1] = f
  end
  return ("%s at frame %s: keeps %s; loses %s")
    :format(ev.reason, tostring(ev.cframe or ev.frame or "?"),
            #kept > 0 and table.concat(kept, ", ") or "nothing",
            #lost > 0 and table.concat(lost, ", ") or "nothing")
end

-- Clean state for a spec. NO SIZE OR CONTENT PARAMETER, on purpose: a test that
-- can ask for a bespoke subscriber set is a test that can leak one into the
-- next spec (CLAUDE.md, the scrub_spec leak). Declared reasons are NOT dropped
-- -- they are module-level facts, not per-test state.
--
-- `rewind_hooked` is DELIBERATELY NOT CLEARED. It records a callback that lives
-- in the emulator's registry, not in this table; clearing it here would let a
-- second install_rewind_hook() chain a second announcer onto the first, and
-- every scrub would then announce twice. A spec that needs the flag flipped
-- flips it and puts it back.
function MachineJump.reset()
  subs = {}
  MachineJump.last  = nil
  MachineJump.count = 0
end

return MachineJump
