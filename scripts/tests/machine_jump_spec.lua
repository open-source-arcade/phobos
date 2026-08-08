--[[
  scripts/core/machine-jump.lua -- the seam a savestate load and a rewind scrub
  both announce, and the three facts that let one consumer respond to both and
  another respond to only one.

      lua scripts/tests/run.lua

  PASS: every case below green as part of the suite. FOUR ARE NAMED "THE CHECK
  CAN FAIL" and each was perturbed once, by hand, to watch it go red -- the
  perturbation is written above each so it can be repeated:

    1. `a seek keeps history and session` -- flip rewind_seek's
       `session_survives` to false in machine-jump.lua. Red on 1 assertion.
    2. `an undeclared reason is refused` -- make `announce` default an unknown
       reason to an all-false facts table instead of raising. Red.
    3. `every subscriber runs even after one raises` -- change announce's loop
       to `error()` on the first failure. Red on the count.
    4. `a subscription with no handler is refused` -- drop the both-nil check in
       `subscribe`. Red.

  WHY A SPEC AND NOT A PROBE. Everything here is a pure decision about what an
  event COSTS, and CLAUDE.md's own table says offline specs pass while nothing
  is wired -- so scripts/probes/engine/verify_machine_jump_seam.lua is the other
  half and asserts the wiring against a live machine. This half asserts the
  RULE, which a probe log cannot tell apart from a coincidence.
]]

local H = require("harness")
local A = H.assert
local MachineJump = require("scripts.core.machine-jump")

-- Fresh subscriber list per case. `reset` takes no parameters on purpose (see
-- its comment): a test that can request a bespoke subscriber set is a test that
-- can leak one into the next case, which is the defect CLAUDE.md records
-- against scrub_spec.
local function fresh() MachineJump.reset() end

-- ---------------------------------------------------------------------
-- The facts themselves
-- ---------------------------------------------------------------------

H.test("machine-jump: a savestate load loses all three facts", function()
  local f = MachineJump.facts("savestate_load")
  A.eq(f.history_survives, false, "history")
  A.eq(f.anchors_survive, false, "anchors")
  A.eq(f.session_survives, false, "session")
end)

-- THE CHECK CAN FAIL (1). Flip rewind_seek's session_survives to false in
-- machine-jump.lua and this goes red -- which is the whole point of the seam:
-- reusing registerload verbatim would close the user's menu on every scrub.
H.test("machine-jump: a seek keeps history and session, loses anchors", function()
  local f = MachineJump.facts("rewind_seek")
  A.eq(f.history_survives, true,
    "a seek lands on a frame WE played through; forgetting there blanks the tape")
  A.eq(f.session_survives, true,
    "a seek moved a playhead -- it must not close the menu or reload config")
  A.eq(f.anchors_survive, false,
    "the frame counter jumped, so every stored `prev` is from before it")
end)

H.test("machine-jump: the two reasons differ, which IS the finding", function()
  local load = MachineJump.facts("savestate_load")
  local seek = MachineJump.facts("rewind_seek")
  A.eq(load.anchors_survive, seek.anchors_survive,
    "the INVALIDATION is the same for both -- that is why one seam serves both")
  A.ok(load.session_survives ~= seek.session_survives,
    "the CONSEQUENCES differ -- that is why registerload could not just be reused")
end)

-- ---------------------------------------------------------------------
-- Declaring
-- ---------------------------------------------------------------------

H.test("machine-jump: a reason must declare every fact", function()
  local ok = pcall(MachineJump.declare, "half_stated",
                   { history_survives = true, anchors_survive = false })
  A.eq(ok, false, "an omitted fact must not silently default")
end)

H.test("machine-jump: redeclaring identically is allowed", function()
  local ok = pcall(MachineJump.declare, "rewind_seek", {
    history_survives = true, anchors_survive = false, session_survives = true })
  A.eq(ok, true, "two producers may each state the same reason")
end)

H.test("machine-jump: redeclaring differently is refused", function()
  local ok = pcall(MachineJump.declare, "rewind_seek", {
    history_survives = false, anchors_survive = false, session_survives = true })
  A.eq(ok, false,
    "two producers disagreeing under one name is not resolvable by consumers")
end)

-- THE CHECK CAN FAIL (2). Make `announce` fall back to an all-false facts table
-- for an unknown reason instead of raising, and this goes red. That fallback is
-- the tempting one and it is a silent wrong answer: a new producer would appear
-- to work while reaching no consumer correctly.
H.test("machine-jump: an undeclared reason is refused", function()
  fresh()
  local ok, err = pcall(MachineJump.announce, { reason = "rollback" })
  A.eq(ok, false, "announcing an undeclared reason must raise")
  A.ok(tostring(err):find("not a declared reason") ~= nil,
    "and must say so, naming what IS declared")
end)

-- ---------------------------------------------------------------------
-- Subscribing and dispatch
-- ---------------------------------------------------------------------

-- THE CHECK CAN FAIL (4). Delete the both-nil guard in `subscribe` and this
-- goes red. A subscription that does nothing reads, in every log and every
-- spec, exactly like one that works.
H.test("machine-jump: a subscription with no handler is refused", function()
  fresh()
  local ok = pcall(MachineJump.subscribe,
                   { name = "silent", fact = "anchors_survive" })
  A.eq(ok, false, "a wired consumer that does nothing must be loud")
end)

H.test("machine-jump: an unknown fact is refused", function()
  fresh()
  local ok = pcall(MachineJump.subscribe, {
    name = "typo", fact = "history_survive", on_lost = function() end })
  A.eq(ok, false, "a misspelt fact must not subscribe to nothing")
end)

H.test("machine-jump: dispatch is in registration order", function()
  fresh()
  local seen = {}
  for i = 1, 4 do
    MachineJump.subscribe{ name = "s" .. i, fact = "anchors_survive",
      on_lost = function() seen[#seen + 1] = i end }
  end
  MachineJump.announce{ reason = "rewind_seek", cframe = 100 }
  A.eq(table.concat(seen, ","), "1,2,3,4",
    "order is load-bearing: snapshot-history is cleared before the dummy "
    .. "state is reseeded from it")
  fresh()
end)

H.test("machine-jump: a seek runs the anchor consumers and not the session ones", function()
  fresh()
  local ran = {}
  MachineJump.subscribe{ name = "anchors", fact = "anchors_survive",
    on_lost = function() ran.anchors = true end }
  MachineJump.subscribe{ name = "session", fact = "session_survives",
    on_lost = function() ran.session = true end }
  MachineJump.subscribe{ name = "history", fact = "history_survives",
    on_lost = function() ran.history_lost = true end,
    on_kept = function() ran.history_kept = true end }
  MachineJump.announce{ reason = "rewind_seek", cframe = 512 }
  fresh()
  A.eq(ran.anchors, true, "the dedup anchor and the frame stamps go")
  A.eq(ran.session, nil, "the menu, config and input ownership do NOT")
  A.eq(ran.history_lost, nil, "the tape is not wiped")
  A.eq(ran.history_kept, true, "the tape is TOLD, so it does not wipe itself")
end)

H.test("machine-jump: a load runs every consumer", function()
  fresh()
  local n = 0
  for _, f in ipairs(MachineJump.FACTS) do
    MachineJump.subscribe{ name = f, fact = f, on_lost = function() n = n + 1 end }
  end
  MachineJump.announce{ reason = "savestate_load", slot = 3 }
  fresh()
  A.eq(n, 3, "a foreign state invalidates all three")
end)

H.test("machine-jump: the producer's own fields ride along", function()
  fresh()
  local got
  MachineJump.subscribe{ name = "slot reader", fact = "session_survives",
    on_lost = function(ev) got = ev.slot end }
  MachineJump.announce{ reason = "savestate_load", slot = "quicksave" }
  fresh()
  A.eq(got, "quicksave",
    "three policy entries need the slot, and the broker must not have to know "
    .. "what a slot is")
end)

-- THE CHECK CAN FAIL (3). Change announce's loop to raise on the first failing
-- subscriber and this goes red on `ran`. A short-circuit leaves the machine
-- half-invalidated with no red line for the consumers that never got told.
H.test("machine-jump: every subscriber runs even after one raises", function()
  fresh()
  local ran = 0
  MachineJump.subscribe{ name = "first", fact = "anchors_survive",
    on_lost = function() ran = ran + 1 end }
  MachineJump.subscribe{ name = "broken", fact = "anchors_survive",
    on_lost = function() error("boom") end }
  MachineJump.subscribe{ name = "last", fact = "anchors_survive",
    on_lost = function() ran = ran + 1 end }
  local ok, err = pcall(MachineJump.announce, { reason = "rewind_seek" })
  fresh()
  A.eq(ran, 2, "the subscriber after the broken one still ran")
  A.eq(ok, false, "and the failure is still raised, not swallowed")
  A.ok(tostring(err):find("broken") ~= nil, "naming which subscriber failed")
end)

H.test("machine-jump: a retract runs only the retract handlers", function()
  fresh()
  local lost, back = 0, 0
  MachineJump.subscribe{ name = "plain", fact = "anchors_survive",
    on_lost = function() lost = lost + 1 end }
  MachineJump.subscribe{ name = "undoable", fact = "history_survives",
    on_kept = function() back = back + 1 end,
    on_retract = function() back = back - 1 end }
  MachineJump.announce{ reason = "rewind_seek", cframe = 7 }
  A.eq(lost, 1, "the announcement ran")
  A.eq(back, 1, "and armed the one-shot")
  local n = MachineJump.retract()
  fresh()
  A.eq(n, 1, "one handler had something to undo")
  A.eq(back, 0, "the one-shot is disarmed")
  A.eq(lost, 1, "a retract is not a jump -- nothing is invalidated a second time")
end)

H.test("machine-jump: unsubscribe removes exactly one", function()
  fresh()
  local n = 0
  local off = MachineJump.subscribe{ name = "a", fact = "anchors_survive",
    on_lost = function() n = n + 1 end }
  MachineJump.subscribe{ name = "b", fact = "anchors_survive",
    on_lost = function() n = n + 1 end }
  off()
  MachineJump.announce{ reason = "rewind_seek" }
  local left = #MachineJump.subscribers()
  fresh()
  A.eq(n, 1, "the survivor still runs")
  A.eq(left, 1, "and the list agrees")
end)

H.test("machine-jump: subscribers() is the non-vacuity check", function()
  fresh()
  A.eq(#MachineJump.subscribers(), 0,
    "an empty seam must be observable -- announcing into an empty room resets "
    .. "nothing and looks exactly like success")
end)

H.test("machine-jump: describe names what survived and what did not", function()
  fresh()
  local ev = MachineJump.announce{ reason = "rewind_seek", cframe = 1234 }
  local s = MachineJump.describe(ev)
  fresh()
  A.ok(s:find("rewind_seek") ~= nil, "names the reason")
  A.ok(s:find("1234") ~= nil, "names where it landed")
  A.ok(s:find("anchors_survive") ~= nil, "names the fact that was lost")
end)

H.test("machine-jump: install_rewind_hook says WHY it could not", function()
  local real = rawget(_G, "rewind")
  rawset(_G, "rewind", { seek = function() end })   -- a build without the binding
  local ok, why = MachineJump.install_rewind_hook()
  rawset(_G, "rewind", real)
  A.eq(ok, false, "a build predating the binding is a real state, not an error")
  A.ok(tostring(why):find("registerseek") ~= nil,
    "and it must name the missing binding rather than fail silently -- "
    .. "scrub-live.lua's fallback depends on knowing which writer is live")
end)

H.test("machine-jump: install_rewind_hook hands the emulator a function and chains", function()
  local real = rawget(_G, "rewind")
  local was_hooked = MachineJump.rewind_hooked
  local installed, chained = nil, 0
  rawset(_G, "rewind", {
    -- Stand in for a hook another tool already installed. The contract is that
    -- registerseek RETURNS it, and ours must call it rather than unseat it.
    registerseek = function(fn) installed = fn; return function() chained = chained + 1 end end,
  })
  MachineJump.rewind_hooked = false
  fresh()
  local ok = MachineJump.install_rewind_hook()
  -- Fire what the emulator would fire. No subscribers, so this is only about
  -- the chaining; the dispatch itself is covered above.
  if type(installed) == "function" then installed(900, 900, "seek") end
  MachineJump.rewind_hooked = was_hooked
  rawset(_G, "rewind", real)
  fresh()

  A.eq(ok, true, "installed")
  A.ok(type(installed) == "function", "and handed the emulator a function")
  A.eq(chained, 1,
    "the callback that was already registered still runs -- unseating it "
    .. "silently is what the chaining idiom exists to prevent")
end)
