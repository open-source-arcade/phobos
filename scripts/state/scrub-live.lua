--[[
  The two lines that bind scripts/state/scrub.lua to the real `rewind.*`, plus
  the one decision that cannot be made offline: what happens to the tape's own
  history when the machine jumps.

  Everything that DECIDES anything is in scrub.lua and is pure. This is the
  adapter, and it is deliberately thin -- the pattern phase-strip/phase-model
  already follow, for the same reason: a rule that can only be checked by
  running the emulator is a rule that will not be checked.
]]

local Scrub     = require 'scripts.state.scrub'
local PhaseFeed = require 'scripts.state.phase-feed'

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
local PLAYERS = { 0, 1 }

local function announce(cframe)
  for _, p in ipairs(PLAYERS) do PhaseFeed.expect_seek(p, cframe) end
end

function ScrubLive.seek(player, off)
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
  announce(plan.frame)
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
    announce(nil)
    return { ok = false, action = "refuse",
             message = "the ring refused that frame" }
  end
  plan.landed = landed
  return plan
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

return ScrubLive
