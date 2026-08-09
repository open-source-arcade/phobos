--[[
  WHAT THE TRAINING STACK DOES WHEN THE MACHINE JUMPS -- the whole policy, in
  one screen, in the order it runs.

  scripts/core/machine-jump.lua is the seam and knows nothing about VSAV or
  about this stack. This is the phobos-side answer to it: every consumer that
  used to be a line inside scripts/hooks/savestate.lua's registerLoad, plus the
  two that were missing, each now attached to the FACT it actually depends on
  rather than to the event that happened to fire.

      lua scripts/tests/run.lua

  PASS: the whole suite green including the `jump-policy:` cases. Two of them
  are named THE CHECK CAN FAIL.

  ---------------------------------------------------------------------------
  WHY THE LIST IS HERE AND NOT SPREAD ACROSS FOURTEEN MODULES.

  Each module subscribing itself is the better-decoupled shape and it is the
  wrong one here, for a reason that is specific rather than stylistic: THE
  ORDER IS LOAD-BEARING and it is not obvious from any single file.
  `snapshot-history` must be cleared before the dummy state is reseeded FROM
  it -- savestate.lua has run those two adjacent since it was written, and a
  reader who found the two `subscribe` calls in two different modules would
  have no way to know that, nor any way to fix it if it broke. Registration
  order is dispatch order (machine-jump.lua), so the list below IS the order,
  and it is the same order registerLoad ran in.

  It also makes the deliverable question answerable by reading one file:
  WHICH CONSUMERS LEARN ABOUT A SCRUB AND WHICH DELIBERATELY DO NOT. The
  `fact` column is that answer.

  ---------------------------------------------------------------------------
  WHAT A SCRUB REACHES, AND WHAT IT DOES NOT.

  A rewind seek declares history_survives = true, anchors_survive = false,
  session_survives = true (machine-jump.lua). So of the NINETEEN entries below,
  a scrub runs exactly the SEVEN gated on `anchors_survive` plus phase-feed's
  `on_kept` branch. (The count said "seventeen entries ... four" until
  2026-08-08 and had been wrong since the margin republish landed; it is
  countable, so count it rather than trusting this line.) It does NOT close the
  menu, reload config, re-enable both
  players, reload a macro slot, or re-read the savestate's carried take --
  which is precisely what firing registerload on a seek would have done, and
  why that was not the fix.

  ---------------------------------------------------------------------------
  TWO CONSUMERS ARE NEW HERE, and both were found by auditing what registerLoad
  does NOT reset rather than what it does:

  * `frameskip-service`'s tick anchor. `[ROM/source]`
    scripts/core/frameskip-service.lua's exec hook drops any sample whose
    logical-frame delta is `0 or > 127` -- a FORWARD-ONLY gate, written to
    absorb rollback. A rewind seek moves that counter backwards by the distance
    scrubbed, which the gate reads as noise and drops, so THE TICK STREAM
    STALLS until the counter counts back up to where it was. Every service
    downstream ticks on that stream. `[OPEN]` the stall is argued from the
    source and has NOT been measured live; scripts/probes/engine/verify_machine_jump_seam.lua
    is the check, and it is written to fail if the stall does not happen.
  * `phase-feed` on the KEPT branch. This is the one consumer the scrub-click
    work already wired by hand (scrub-live.lua called `PhaseFeed.expect_seek`
    directly); it moves here so there is one writer rather than two.

  ---------------------------------------------------------------------------
  ONE LINE WAS DROPPED, DELIBERATELY, AND IT IS NOT A TIDY-UP.

  registerLoad called `configModule.registerBefore()` TWICE -- once assigning
  to `globals.config.options` and once discarding the result four lines later.
  scripts/config.lua's registerBefore is `local m = training_settings; return m`:
  pure, no side effects, so the second call did nothing at all. It is not
  reproduced below. Recorded here rather than removed silently, because "the
  refactor changed behaviour" and "the refactor removed a line that never had
  any" are different findings.
]]

local MachineJump       = require 'scripts.core.machine-jump'
local configModule      = require 'scripts.config'
local gameStateModule   = require 'scripts.state.gameState'
local dummyStateModule  = require 'scripts.state.dummyState'
local frameDataModule   = require 'scripts.trainers.framedata'
local vsavScriptModule  = require 'scripts.legacy.vsavscriptv2'
local cps2HitboxModule  = require 'scripts.state.cps2-hitboxes'
local macroLuaModule    = require 'scripts.vendor.macro'
local takeLiveModule    = require 'scripts.state.savestate-take-live'
local snapshotHistory   = require 'scripts.state.snapshot-history'
local inputStreamModule = require 'scripts.state.input-stream'
local frameskipService  = require 'scripts.core.frameskip-service'
local PhaseFeed         = require 'scripts.state.phase-feed'
local Margin            = require 'scripts.ui.margin'
local videoPublish      = require 'scripts.state.video.publish'

local Policy = {}

Policy.PLAYERS = { 0, 1 }

--[[ The six `globals.stats.last_*` keys registerLoad nils. Absolute
  emu.framecount() stamps, used only as subtrahends (`now - stamp < 75`) before
  a push into a timing ring.

  WHY A SCRUB BREAKS THEM, STATED CORRECTLY -- because the obvious reason is
  wrong and it would have gone in as fact. `[ROM/source, fbneo-rr
  src/burner/spec/spec_step.cpp:22]` `nSpecConfirmedFrame` is a bare int and
  `SpecLoadFrom` does not restore it; neither is `nCurrentFrame` part of the
  machine state blob. SO emu.framecount() DOES NOT GO BACKWARDS ON A SEEK. It
  keeps counting forward while the machine goes back, which is the same thing
  vsav_timeline_record.h says about the recorder's own stamps.

  So `now - stamp` never goes negative and the "negative difference sails
  through the < 75 gate" story is not what happens. What happens is worse and
  quieter: the stamp names an event the machine has now been rewound to BEFORE.
  The tracker sees that event start a second time, and measures the interval
  between one occurrence and a re-run of the same occurrence -- a plausible
  number for something that never happened. Same fix, different reason, and the
  reason is what a successor needs.
]]
Policy.STAT_STAMPS = {
  "last_dash_ended", "last_dash_started",
  "last_attack_started", "last_attack_ended",
  "p2_hit_or_block_begin", "p2_hit_or_block_end",
}

--[[ THE POLICY. Read the `fact` column to know what a scrub reaches.

  Each entry is { name, fact, on_lost, on_kept? }. `on_lost` runs when the fact
  is FALSE for this jump; `on_kept` when it is true. See machine-jump.lua for
  what the three facts mean.

  The first fourteen are registerLoad's body, in its order, each re-attached to
  the fact it depends on. Entries 15 and 16 were added with the seam itself.
  Entry 17 ("savestate take") is the prepopulation path, and it sits beside
  "macro slot" because it reads the same sidecar the same way.
]]
function Policy.entries()
  return {
    -- ---- session_survives = false: a FOREIGN state arrived -----------------
    { name = "ui menu", fact = "session_survives", on_lost = function()
        globals.ui.show_menu = false
      end },
    { name = "input ownership", fact = "session_survives", on_lost = function()
        globals.modules.controllerModule.enable_both_players()
      end },
    { name = "config options", fact = "session_survives", on_lost = function()
        globals.config.options = configModule.registerBefore()
      end },
    { name = "game state", fact = "session_survives", on_lost = function()
        gameStateModule.registerBefore()
      end },

    -- ---- history_survives = false: the retained window is somebody else's --
    --
    -- THE NEXT TWO ARE ADJACENT ON PURPOSE. `slot` claims a slot stamped with
    -- the new frame, and it must claim it from a ring that has already been
    -- cleared, or the reseed lands in a slot still stamped from the dead
    -- timeline. They share a fact so they run or skip together.
    { name = "snapshot history", fact = "history_survives", on_lost = function()
        snapshotHistory.reset()
      end },
    { name = "dummy state reseed", fact = "history_survives", on_lost = function()
        globals.state.dummy = dummyStateModule.registerBefore()
          .get_dummy_state(snapshotHistory.slot(emu.framecount()))
      end },

    -- ---- anchors_survive = false: every `prev` is from before the jump -----
    { name = "frame data", fact = "anchors_survive", on_lost = function()
        -- Clears `player_old` (the per-player previous-frame diff basis) and
        -- `last_frame`. The anchor matters more than it looks: framedata
        -- resets its counter on `last_frame < emu.framecount()`, so a
        -- BACKWARDS jump leaves last_frame ahead of the clock and the counter
        -- never resets again.
        frameDataModule.registerLoad()
      end },

    -- ---- session again: these two need a SLOT and a scrub has none ---------
    { name = "vsav script slot", fact = "session_survives", on_lost = function(ev)
        if ev.slot ~= nil then vsavScriptModule.registerLoad(ev.slot) end
      end },
    { name = "hitbox draw pipeline", fact = "history_survives", on_lost = function()
        cps2HitboxModule.registerLoad()
      end },
    { name = "macro slot", fact = "session_survives", on_lost = function(ev)
        if ev.slot ~= nil then macroLuaModule.registerLoad(ev.slot) end
      end },
    --[[ THE TAKE THAT CAME WITH THE SAVESTATE.

      `session_survives` is exactly the right fact and it is worth saying why,
      because `history_survives` looks plausible and is wrong. The loaded take
      is a property of WHICH SAVESTATE YOU ARE IN, not of the retained window: a
      rewind seek moves the machine inside the same savestate, so the take that
      came with it is still the take that came with it and must survive. A
      savestate load replaces the session, so the take is replaced too -- with
      whatever the new state carries, INCLUDING with `none`, which is the common
      case and must overwrite a previously loaded take rather than leave it on
      screen belonging to a state that is no longer loaded.

      Guarded on `ev.slot` like the two above: a jump with no slot cannot be
      read from, and blanking to `none` on one would report "this savestate
      carries no take" about no savestate.
    ]]
    { name = "savestate take", fact = "session_survives", on_lost = function(ev)
        if ev.slot ~= nil then takeLiveModule.adopt_from_slot(ev.slot) end
      end },
    { name = "damage readout", fact = "session_survives", on_lost = function()
        globals.state.dmg_calc.red_life = 0
        globals.state.dmg_calc.white_life = 0
      end },

    -- ---- anchors again ----------------------------------------------------
    { name = "input dedup anchor", fact = "anchors_survive", on_lost = function()
        -- savestate.lua's own comment, which turns out to describe a scrub
        -- exactly as well as a load: a jump "restores an input state unrelated
        -- to the one before it, so the dedup anchor has to be dropped or the
        -- first genuine input after a load is suppressed as 'unchanged'".
        inputStreamModule.reset()
      end },
    { name = "stat frame stamps", fact = "anchors_survive", on_lost = function()
        for _, k in ipairs(Policy.STAT_STAMPS) do globals.stats[k] = nil end
      end },

    -- ---- the two that were missing ----------------------------------------
    { name = "frameskip tick anchor", fact = "anchors_survive", on_lost = function()
        frameskipService.resetTickAnchor()
      end },
    -- BOTH SEATS EITHER WAY, and the fan-out lives in phase-feed rather than
    -- here because it is phase-feed's rule: one seek moves both timelines, so
    -- telling one seat leaves the other to read the backwards jump as a load
    -- and wipe itself. The tape then comes back from a scrub with one player's
    -- past intact and the other's empty, which reads as a rendering bug in the
    -- half that is correct.
    { name = "phase feed", fact = "history_survives",
      on_lost    = function()   PhaseFeed.forget_all() end,
      on_kept    = function(ev) PhaseFeed.expect_seek_all(ev.cframe or ev.frame) end,
      -- Nothing moved, so the one-shot must not stay armed: a stale expectation
      -- suppresses the NEXT genuine backwards jump, which is a savestate load
      -- being silently read as a scrub.
      on_retract = function()   PhaseFeed.expect_seek_all(nil) end },

    --[[ THE ONE ENTRY THAT REBUILDS SOMETHING RATHER THAN DROPPING IT.

      Everything above is suppressive: it tells a consumer to forget a `prev`,
      or not to forget a history. Nothing recomputed the VIEW, and that is why
      "the timeline disappears when you scrub backward" survived two fixes.
      `[MEASURED 2026-08-08]` scripts/probes/engine/investigate_scrub_blanks_the_tape.lua:
      after a 31-tick seek the ring is untouched (recent 100 -> 100, seq 130 ->
      130) and `vsav.publishedlanes(0, 8)` is nil -- the projection is still
      STORED and its own freshness stamp, the game's 0xFF8081 tick byte, has
      gone backwards with the machine (218 -> 187, read as 225 ticks old).

      LAST IN THE LIST, and that is load-bearing. It reads live state and
      publishes what it finds, so every invalidation above must already have
      run -- otherwise it would republish a model built beside anchors that are
      about to be dropped.

      `anchors_survive` because the freshness stamp IS an anchor: a remembered
      frame number that no longer refers to the frame before this one. False for
      every jump, which is right -- a savestate load lands on an unrelated tick
      count and strands the publication exactly as a seek does.

      A NOTE ON THE FALLBACK PRODUCER. With fbneo-rr's `rewind.registerseek`
      installed the announcement arrives AFTER the machine moved, which is what
      this needs. scripts/state/scrub-live.lua's fallback announces BEFORE it
      seeks (the one-shot has to be armed first), so on a build without that
      binding this would stamp the tick it is leaving; scrub-live republishes
      again after it lands to cover that case, and says so there.
    ]]
    { name = "timeline republish", fact = "anchors_survive",
      on_lost = function() PhaseFeed.republish() end },

    --[[ AND THE BAND THE USER IS ACTUALLY LOOKING AT.

      The entry above rebuilds ONE publication -- `vsav.publishlanes`, which
      feeds the C++ timeline panel and the strip's claim -- and that was
      reported as the fix for "the timeline disappears when you scrub". It was
      not. `[MEASURED 2026-08-08]`
      scripts/probes/engine/verify_scrub_keeps_the_band.lua, on the tree with
      only the entry above wired:

          # B/wired: tick=207 cfg=NO band=NO tape=NO cells=0 lanes=yes

      `lanes=yes` is the entry above working. The three NOs are the margin
      band's own publications -- config, chips and tape -- which are stamped
      with the SAME 0xFF8081 clock, refused by the same modular age test, and
      written only by scripts/ui/margin.lua's `tick`, i.e. once per logic tick.
      A scrub pauses on the landing frame, so that tick never comes.

      THE CONFIG ONE IS THE DISAPPEARANCE. A stale config makes the shell fall
      back to `DefaultConfig()` (fbneo-rr src/burner/margin_publish.cpp:458),
      which has no band at all -- so the timeline is not drawn blank, the region
      it lives in stops existing. See Margin.republish for the whole reading.

      LAST, after the timeline republish, for the reason that one is last: both
      read live state and publish what they find, so every invalidation above
      must already have run. This one is last of the two because the tape it
      publishes is built from the feed the entry above rebuilds.
    ]]
    { name = "margin republish", fact = "anchors_survive",
      on_lost = function() Margin.republish() end },

    --[[ AND THE FIFTH PUBLICATION, WHICH BOTH EARLIER FIXES MISSED.

      There are FIVE latches in the shell stamped with 0xFF8081 and refused at
      `((now - stamp) + 256) % 256 > 8`, not four. The morning's fix covered
      one (`vsav.publishlanes`), the afternoon's covered four (those three plus
      the band's config, chips and tape), and `vsav.publishreadout` was in
      neither. The census is exact and re-derivable:

          grep -rn --binary-files=text "256) % 256" src/     # in fbneo-rr
          grep -rn --binary-files=text "GAME_TICK_COUNTER" src/

      both return the same five and nothing else. The readout's pair is
      fbneo-rr src/burner/vsav_timeline_record.cpp:519 (stamp) and :532 (test),
      and its consumer refuses it past 8 ticks (vsav_readout_panel.cpp:53).

      WHY IT WAS MISSED TWICE, and it is not carelessness: the other four are
      written by scripts/ui/margin.lua and scripts/state/phase-feed.lua, which
      an author chasing "the timeline disappeared" reads. This one is written by
      scripts/state/video/publish.lua off scripts/hooks/register-after.lua, on a
      surface nobody was looking at -- the VSAV Readout tab. A design where the
      publications cannot be enumerated is a design where "fix all of them" is a
      list somebody has to remember. See phobos/docs/unified-state-store.md §1.

      IT GETS THE REPUBLISH, NOT THE CLOCK CONVERSION. `margin.publishconfig`
      is the one publication moved to SpecConfirmedFrame() in this change,
      alone, so that conversion is verifiable and revertible in isolation. This
      one is given the same treatment the other four already have.

      THERE IS NO `Publish.republish` TO CALL, and there should not be. Unlike
      Margin and PhaseFeed, the readout holds no model of its own: `tick` samples
      memory and publishes what it read, which IS a republish. Adding a second
      name for the same call would be a seam that can drift. Its own guard is
      the `type(vsav.publishreadout) ~= "function"` early return at the top of
      that file -- an older build simply has no tab to feed.

      LAST, after the two above, for the same reason they are last: it reads
      live state. It has no dependency on either of them (readout.lua reads
      memory-map addresses directly and never touches the feed), so this is
      ordering by rule rather than by need -- stated so a successor moving it
      knows which it is.
    ]]
    { name = "readout republish", fact = "anchors_survive",
      on_lost = function() videoPublish.tick() end },
  }
end

local handles = {}

-- Attach the policy. IDEMPOTENT AND RESET-SAFE: it detaches whatever it
-- attached last before attaching again, so calling it twice does not run the
-- policy twice, and calling it after MachineJump.reset() (which a spec does)
-- re-attaches rather than leaving a stale handle set behind.
function Policy.wire()
  for i = #handles, 1, -1 do handles[i](); handles[i] = nil end
  for _, e in ipairs(Policy.entries()) do
    handles[#handles + 1] = MachineJump.subscribe(e)
  end
  return #handles
end

function Policy.wired()
  return #handles
end

return Policy
