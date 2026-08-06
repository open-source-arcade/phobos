--[[
  Can two systems hook one address without deleting each other?

  THE BUG THIS GUARDS. memory.registerexec stores ONE function per address --
  the Lua hook table is registry[type][address] = fn, and the dispatcher fetches
  a single function and stops. So a second registerexec on the same address
  silently replaced the first: no error, no warning, nothing in a log.

  It was not theoretical. phase-feed.lua (then wakeup-feed.lua) was about to hook MainGameLoop's
  post-dispatch point (0x008E26) to publish the wakeup model -- the exact
  address scripts/core/frameskip-service.lua already owns, which is the tick
  clock the whole training stack runs on. Wiring it in would have deleted that
  service, and the visible symptom would have been unrelated features quietly
  not working.

  WHY registerexec WAS NOT MADE TO CHAIN. Callers legitimately re-register at
  one address to REPLACE their own callback with a fresh closure --
  dummyState.set_min_pb_inputs does exactly that whenever the setting changes --
  and chaining would stack a callback on every change. The engine cannot tell
  "re-arming mine" from "stomping yours": both are a new function object. So the
  missing primitive was added instead, and the existing one left alone.

  WHAT IS ASSERTED, on a real address the game executes every tick:

    1. two memory.hookexec hooks on one address BOTH fire
    2. a memory.registerexec owner on that same address ALSO fires
    3. unsubscribing one leaves the others running
    4. and the control: two memory.registerexec calls still replace, so the
       check is measuring the new API rather than a changed emulator

  (4) is what makes the rest evidence. Without it, a build where everything
  fires for some unrelated reason would pass.

    lemalta test --alongside --lua scripts/probes/engine/verify_shared_hooks.lua \
      --log shared_hooks.log --marker SHARED_HOOKS_DONE --timeout 200

  EXPECT: `SUMMARY: 10 passed, 0 failed`. The three lines that carry it:

    # after 30 frames: registerexec owner=30, hookexec a=30 b=30
    # after unhooking a, +20 frames: owner +20, a +0, b +20
    # control: two registerexec calls -> first=0 second=20

  THE CONTROL IS THE POINT, and it is the third line. `first=0` is what proves
  `memory.registerexec` STILL replaces silently -- so the shared behaviour on
  the first two lines is the new `hookexec` API doing something the old one
  could not, rather than a property the emulator always had. If the control
  ever reads `first=20 second=20`, every conclusion above it is measuring the
  emulator instead of the API and must be re-derived.

  [MEASURED 2026-08-02] `shared_hooks.log` beside this file: 10 passed, 0
  failed, with exactly the three lines above.

  FAIL LOOKS LIKE: any of `owner=0` / `a=0` / `b=0` after 30 frames -- a hook
  was stomped, or the address never executed, and the two are not
  distinguishable from the count alone. `a` and `b` differing means the two
  shared hooks are not on the same schedule. After the unhook, `the unhooked
  one stopped (+20)` failing means removal does not remove. And the control
  passing is a failure of a different kind: it does not break this run, it
  invalidates it.

]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "two systems can share one exec hook",
  log = "shared_hooks.log", marker = "SHARED_HOOKS_DONE",
  savestate = "zabel",
  require = { in_match = true },
}
if not run then return end
local log = run.log

if type(memory) ~= "table" or not memory.hookexec then
  Dev.check(run, false, "this build exposes memory.hookexec")
  Dev.finish(run); return
end

-- MainGameLoop's post-dispatch point: executed exactly once per logic tick, so
-- every counter below moves on a clock the game defines rather than one the
-- probe invents.
local TICK = MemoryMap.ExecHooks.MAIN_LOOP_POST_DISPATCH

local function advance(n)
  for _ = 1, n do emu.frameadvance() end
end

-- --- 1 + 2: a single-owner registerexec and two shared hooks, together ------
local a, b, owner = 0, 0, 0
memory.registerexec(TICK, function() owner = owner + 1 end)
local unhook_a = memory.hookexec(TICK, function() a = a + 1 end)
local unhook_b = memory.hookexec(TICK, function() b = b + 1 end)

advance(30)
log(("# after 30 frames: registerexec owner=%d, hookexec a=%d b=%d")
  :format(owner, a, b))

Dev.check(run, owner > 0, ("the registerexec owner still fires (%d)"):format(owner))
Dev.check(run, a > 0, ("the first shared hook fires (%d)"):format(a))
Dev.check(run, b > 0, ("the second shared hook fires (%d)"):format(b))
Dev.check(run, a == b,
  ("both shared hooks fire the same number of times (%d vs %d)"):format(a, b))
Dev.check(run, owner == a,
  ("the owner and the shared hooks fire on the same ticks (%d vs %d)"):format(owner, a))

-- --- 3: unsubscribing one leaves the rest alone ----------------------------
local a0, b0, owner0 = a, b, owner
unhook_a()
advance(20)
log(("# after unhooking a, +20 frames: owner +%d, a +%d, b +%d")
  :format(owner - owner0, a - a0, b - b0))

Dev.check(run, a == a0, ("the unhooked one stopped (+%d)"):format(a - a0))
Dev.check(run, b > b0, ("the other shared hook kept running (+%d)"):format(b - b0))
Dev.check(run, owner > owner0, ("the owner kept running (+%d)"):format(owner - owner0))

unhook_b()
memory.registerexec(TICK, nil)

-- --- 4: THE CONTROL -- registerexec still replaces -------------------------
--
-- If this passed too, the new API would not be what the checks above are
-- measuring. It has to still be broken in the old way.
local first, second = 0, 0
memory.registerexec(TICK, function() first = first + 1 end)
memory.registerexec(TICK, function() second = second + 1 end)
advance(20)
memory.registerexec(TICK, nil)

log(("# control: two registerexec calls -> first=%d second=%d"):format(first, second))
Dev.check(run, second > 0, "the second registerexec fires")
Dev.check(run, first == 0,
  ("registerexec STILL replaces, so the shared behaviour above is the new API (first=%d)")
    :format(first))

Dev.finish(run)
