--[[
  The two lines that bind scripts/state/scrub.lua to the real `rewind.*`, plus
  the one decision that cannot be made offline: what happens to the tape's own
  history when the machine jumps.

  Everything that DECIDES anything is in scrub.lua and is pure. This is the
  adapter, and it is deliberately thin -- the pattern phase-strip/phase-model
  already follow, for the same reason: a rule that can only be checked by
  running the emulator is a rule that will not be checked.
]]

local Scrub       = require 'scripts.state.scrub'
local MachineJump = require 'scripts.core.machine-jump'
-- AT THE TOP, and it must stay here. `classify` and `coverage` referenced
-- `PhaseFeed` as a BARE GLOBAL while the only require was a function-local
-- inside `seek`, so both raised `attempt to index global 'PhaseFeed'` the
-- moment they were called. That is not a latent bug: `PhaseStrip.draw()` calls
-- `ScrubLive.classify` on EVERY DRAWN FRAME (phase-strip.lua:1542), so the
-- whole strip stopped drawing -- which is what "the timeline is missing" looked
-- like from the outside. `[MEASURED 2026-08-08]`
--
-- A function-local require is not wrong in itself (it breaks a load-order
-- cycle), but it must not be the ONLY one when other functions in the same file
-- read the same name.
local PhaseFeed   = require 'scripts.state.phase-feed'

local ScrubLive = {}

-- The injected ring, in the shape scrub.lua expects. nil when this build has no
-- rewind surface, which every caller must treat as "cannot scrub" rather than
-- as "nothing is retained" -- they are different facts and only one is a bug.
function ScrubLive.ring()
  if type(rewind) ~= "table" or not rewind.has then return nil end
  return {
    has    = function(f) return rewind.has(f) end,
    oldest = function() return rewind.oldest() end,
    newest = function() return rewind.newest() end,
    count  = function() return rewind.count() end,
  }
end

-- ---------------------------------------------------------------------
-- Performing a scrub
-- ---------------------------------------------------------------------

-- WHAT HAPPENS TO THE TAPE WHEN THE MACHINE JUMPS -- decided deliberately,
-- because getting it wrong blanks the viewer exactly when it is being used.
--
-- `PhaseFeed.record` calls `PhaseFeed.forget` on a backwards jump in the game's
-- frame counter, and that is RIGHT for a savestate FILE load: the machine has
-- been moved to a state unrelated to anything we recorded, so our history is
-- somebody else's timeline and the edge detector's `prev` would manufacture a
-- burst of phantom events.
--
-- A REWIND SEEK IS THE OPPOSITE CASE. It moves the machine to a tick that is IN
-- our history -- that is the entire premise of scrubbing, and it is why the
-- user is looking at the tape in the first place. Forgetting there would wipe
-- the past half on every scrub, so the tool would go blank at the moment it is
-- being asked a question. The ticks are still ours; only the playhead moved.
--
-- So a seek ANNOUNCES ITSELF, and `record` honours the announcement rather than
-- inferring intent from the counter. Explicit beats clever here: the inference
-- ("was the landing frame one we hold?") is a ring scan per tick and it answers
-- a slightly different question, which is how a subtle wrong answer gets in.
-- THE ANNOUNCEMENT GOES TO BOTH SEATS, and getting that wrong blanks half the
-- tape on every scrub.
--
-- `expected_seek` is per player (phase-feed.lua:76) because `record` is per
-- player, but THE MACHINE IS NOT. One `rewind.seek` moves both players'
-- timelines, so on the landing tick BOTH feeds see the same backwards jump in
-- the game's counter. Announcing to one leaves the other to conclude "the
-- machine was moved under us by something unrelated" and call `forget`, wiping
-- that player's history -- so the tape would come back from a scrub with one
-- player's past intact and the other's empty, which reads as a rendering bug in
-- the half that is actually correct.
--
-- `player` still selects whose cells are CLASSIFIED, and that stays a choice of
-- one seat rather than a merge: reachability is a fact about the machine, so
-- both lists carry the same frame stamps over the same offsets. Inventing a
-- merge here would invent a case where they can disagree.
--
-- ---------------------------------------------------------------------
-- IT IS NO LONGER PHASE-FEED THAT GETS TOLD. IT IS EVERYONE.
--
-- This module used to call `PhaseFeed.expect_seek` for both seats directly,
-- and that was right as far as it went -- but phase-feed was one consumer of
-- about ten. A seek also strands `input-stream`'s dedup anchor, `framedata`'s
-- `last_frame`, the six `globals.stats.last_*` frame stamps and
-- `frameskip-service`'s forward-only tick gate, all of which a savestate load
-- resets and none of which a scrub was telling. So the announcement goes to
-- scripts/core/machine-jump.lua, which carries what a seek COSTS rather than
-- what it IS, and scripts/hooks/machine-jump-policy.lua decides per consumer.
--
-- WHO WRITES IT. With the emulator-side hook installed
-- (`MachineJump.install_rewind_hook`, needing fbneo-rr's `rewind.registerseek`)
-- the emulator is the single writer and EVERY seek announces -- including a
-- bare `rewind.step` from a probe, which this module never sees. Without it
-- only a caller that knows it seeked can say so, and that is this module. One
-- or the other, never both: two writers would announce every scrub twice and
-- reset every anchor twice, which is harmless until the day one of them is a
-- reset that is not idempotent.
local PLAYERS = { 0, 1 }

ScrubLive.PLAYERS = PLAYERS

local function announce(cframe)
  if MachineJump.rewind_hooked then return false end
  MachineJump.announce{ reason = "rewind_seek", cframe = cframe }
  return true
end

function ScrubLive.seek(player, off)
  -- PhaseFeed is required at the top of this file; see the note there.
  local cells = PhaseFeed.recent(player)
  local ring  = ScrubLive.ring()
  if not ring then
    return { ok = false, action = "refuse",
             message = "this build has no rewind ring" }
  end
  local plan = Scrub.plan(cells, off, ring)
  if not plan.ok then return plan end

  -- Announce, then move. In this order, because `record` runs on the tick the
  -- seek lands on and a flag set afterwards would arrive too late.
  local announced = announce(plan.frame)
  local landed
  if plan.action == "seek" then
    landed = rewind.seek(plan.frame) and plan.frame or nil
  else
    -- `seeknearest` is only honest because `plan` already worked out how far
    -- early this lands and said so. Called bare it always succeeds, so the
    -- caller can never tell the user they were moved -- which is the failure
    -- this whole module exists to prevent.
    landed = rewind.seeknearest(plan.frame)
  end
  if not landed then
    -- NOTHING MOVED, so the announcement has to come back. A one-shot
    -- expectation left armed suppresses the NEXT genuine backwards jump, which
    -- is a savestate load being silently read as a scrub.
    if announced then MachineJump.retract() end
    return { ok = false, action = "refuse",
             message = "the ring refused that frame" }
  end
  -- AND REBUILD THE VIEW, but only on the fallback path.
  --
  -- The publication every surface reads is stamped with the game's own tick
  -- byte and a seek moves that byte backwards, so the projection is refused as
  -- ancient the instant the machine jumps -- see PhaseFeed.republish. The
  -- policy entry "timeline republish" handles that for every producer, and with
  -- fbneo-rr's `rewind.registerseek` installed the announcement fires AFTER the
  -- move, which is when a rebuild is worth anything.
  --
  -- This module's own fallback announces BEFORE the seek, because the one-shot
  -- expectation must be armed before the tick the seek lands on. So on a build
  -- without that binding the policy's rebuild ran against the frame we were
  -- LEAVING and stamped the tick we are leaving. One more call, here, where the
  -- machine has demonstrably moved. Publishing twice costs one recomputation
  -- and cannot disagree with itself: it is the same function reading the same
  -- state, which is why this is a republish rather than a second announcement.
  if announced then PhaseFeed.republish() end
  plan.landed = landed
  plan.paused = ScrubLive.pause_after_seek()
  return plan
end

--[[ ---------------------------------------------------------------------
  STOP THE MACHINE ON THE FRAME YOU LANDED ON.

  The user's words, after clicking the tape on a build that did not do this:
  "it should be seamless when i rewind, the player shouldn't be able to input
  new inputs at first" and "maybe it would be easier if you redid it such that
  pauses made the scrobble obvious".

  A PAUSE ANSWERS BOTH, AND IT DISSOLVES THE BLOCKER OVER THIS WHOLE THREAD. A
  paused machine accepts no inputs, so "the player shouldn't be able to input"
  needs no input suppression, no replay of the recorded inputs, and therefore NO
  SECOND WRITER OF THE PAD. `fbneo-rr/TODO.md`'s `input arbitration` thread
  exists because a third writer cannot be expressed by
  scripts/hooks/register-before.lua:132's if/else; a design that STOPS the
  machine rather than feeding it never becomes a writer at all. Scrub-and-watch
  stays inside the scope that was cleared.

  THROUGH GameLoop, NOT emu.pause() DIRECTLY, and the reason is a measured
  correction rather than taste. It was reported that both GameLoop.requestPause
  and GameLoop.tick have zero callers. `tick` HAS ONE AND IT IS THE PROGRAM:
  scripts/app.lua:120 `App.step()` calls `gameLoopService.tick()`, `App.run()`
  is a `while true do App.step() end`, and scripts/vsav_training_master_script.lua
  is a single `require('scripts.app').run()`. Only `requestPause` was uncalled.
  So the deferred flag is consumed at the top of the very next frame, BEFORE
  `emu.frameadvance()` -- a frame boundary, rather than wherever inside a click
  handler or a gui callback the seek happened to be made.

  A DRIVER THAT DOES NOT CALL GameLoop.tick DOES NOT PAUSE, and that is correct
  rather than a gap: scripts/dev/harness.lua drives frames itself, and a probe
  that seeks must not strand itself paused halfway through its own run. It is
  also why `pause_after_seek` returns whether it requested one -- a probe
  asserts on that instead of on a pause it cannot observe.

  HOW YOU GET GOING AGAIN: the emulator's own pause key, which is
  `bRunPause`'s existing toggle (fbneo-rr src/burner/win32/run.cpp:21) and
  FBNeo's existing frame-advance for stepping. NO NEW HOTKEY, deliberately --
  phobos/docs/settings-inventory.md 6.3 already catalogues seven Lua hotkeys
  plus Alt+L, and an eighth undocumented one is the thing CLAUDE.md names.
  `[OPEN]` A paused emulator with nothing on screen saying why reads as a hang;
  the readout belongs on the phase strip beside the playhead and is NOT built.

  ---------------------------------------------------------------------------
  *** A PAUSE ASKED FOR WHILE THE MACHINE IS ALREADY PAUSED WEDGES THE RESUME.
  ---------------------------------------------------------------------------

  `[SOURCE 2026-08-09]` and it is the bug a DRAG turns from rare into certain.

  `GameLoop.requestPause` sets a flag that only `GameLoop.tick` can consume, and
  `tick` cannot run while the machine is stopped: `emu.pause()` yields the
  coroutine (`fba_pause`, lua_fba.cpp:204) and the run loop's paused branch
  takes `RunFrame(1, 1, 1)`'s `if (bPause)` arm, which never reaches a Lua frame
  boundary (run.cpp:223, :629-665). So a flag armed while paused SURVIVES the
  pause -- and the first tick after the user resumes consumes it and stops the
  machine again, one frame in. From the outside the resume key looks broken.

  That was already true of a single click on a paused machine. A drag makes
  dozens of seeks per gesture and every gesture after the first happens while
  paused, so it would arm it every time.

  THE FIX IS TO ASK THE MACHINE, not to count gestures. `config.emulation.paused`
  reads `bRunPause` itself (lua_config.cpp:160), so it is true no matter who
  stopped the machine -- this module's own pause on the previous scrub, or the
  user's pause key, which a flag owned by GameLoop could not see. Already
  stopped is already what the pause was for, so there is nothing to arm.
]]
ScrubLive.pause_on_seek = true

-- IS THE MACHINE STOPPED RIGHT NOW -- `bRunPause`, through the one property
-- that publishes it. Not `GameLoop.pausePending()`, which is "a pause was
-- REQUESTED and not yet consumed" and whose own header says it is for an
-- assertion rather than for control flow; the two differ for exactly the frame
-- that matters here.
--
-- Returns false on a build with no `config` table rather than raising, which
-- restores the old unconditional behaviour instead of silently never pausing.
function ScrubLive.machine_paused()
  if type(config) ~= "table" or type(config.emulation) ~= "table" then
    return false
  end
  return config.emulation.paused and true or false
end

function ScrubLive.pause_after_seek()
  if not ScrubLive.pause_on_seek then return false end
  -- See the block above: a flag armed here would outlive the pause and stop the
  -- machine again one frame after the user resumed.
  if ScrubLive.machine_paused() then return false end
  local ok, GameLoop = pcall(require, 'scripts.core.game-loop')
  if not ok or type(GameLoop) ~= "table"
     or type(GameLoop.requestPause) ~= "function" then
    return false
  end
  GameLoop.requestPause()
  return true
end

-- Per-cell verdicts for the renderer, or nil when there is no ring to ask.
function ScrubLive.classify(player, limit)
  local ring = ScrubLive.ring()
  if not ring then return nil end
  return Scrub.classify_all(PhaseFeed.recent(player), ring, limit)
end

function ScrubLive.coverage(player, limit)
  local ring = ScrubLive.ring()
  if not ring then return nil end
  return Scrub.coverage(PhaseFeed.recent(player), ring, limit)
end

-- ONE cell's verdict, for a caller that has a single offset in hand -- a hover
-- readout, not a renderer. `Scrub.classify_all` is a loop over `Scrub.classify`,
-- so this is THE SAME CLASSIFICATION and not a second one; the only difference
-- is that it does not build 120 tables to answer a question about one of them.
--
-- Deliberately NOT `Scrub.plan`: a plan is what a click WOULD DO and it carries
-- an action the hover is not taking. The wording of a verdict belongs to the
-- surface that draws it (scripts/ui/transport.lua's `hover_text`), and the
-- verdict itself belongs here.
function ScrubLive.classify_one(player, off)
  local ring = ScrubLive.ring()
  if not ring then return nil end
  return Scrub.classify(PhaseFeed.recent(player), off, ring)
end

return ScrubLive
